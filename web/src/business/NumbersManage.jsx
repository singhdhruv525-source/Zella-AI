// Phone tab: numbers on the plan (business_limits), asking for a new number through the order flow
// (number_order_request: a request a Zella Voice owner who didn't ask decides on, never a purchase; NN-3), and moving a
// number from another business, its own flow with a transfer reason (number_assign; docs/admin/MANAGE_BACKEND.md §1).
import { useRef, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Pill } from "../OwnerOverview";
import { rpc } from "../admin/adminOps";
import { formatPhone } from "../lib/format";
import ActionDialog from "./ActionDialog";
import { ManageState, Outcome, StaleNote } from "./ManageParts";
import { shows, useManageRead } from "./useManageRead";
import { assignAnswer, changeWords, limitLine, lookupGate, newKey, numberToRequest, orderAnswer, requestOutcome, searchRows } from "./manage";
import { Card } from "./shared";

const clean = (v) => v.replace(/[\s().-]/g, "");

function AddNumberDialog({ businessId, onClose, onDone }) {
  const [key] = useState(newKey);   // one per dialog; a retry from this dialog sends the same key
  const [area, setArea] = useState("");
  const [search, setSearch] = useState({ busy: false, rows: null, text: "" });
  // typed, or chosen from a search; the search needs ordering on, a request doesn't (A4)
  const [number, setNumber] = useState("");
  const e164 = numberToRequest(number);
  const [typed, setTyped] = useState("");
  async function find() {
    setSearch({ busy: true, rows: null, text: "" });
    try {
      const r = await callOwnerFunction("number_search", { areaCode: area });
      setSearch({ busy: false, ...searchRows(r) });
    } catch (err) {
      setSearch({ busy: false, rows: null, text: changeWords(err).replace(" Nothing was changed.", "") });
    }
  }
  return (
    <ActionDialog title="Ask for a new number" button="Send the request"
      body="This sends a request. A Zella Voice owner who didn't ask decides on it, and nothing is bought until they approve. Enter the number, or search an area code to choose one while number ordering is on."
      reason={{ min: 5, max: 300, label: "The business's request" }} ready={Boolean(e164) && typed.trim() === "REQUEST"}
      sayError={changeWords}
      onRun={async (reason) => orderAnswer(await callOwnerFunction("number_order_request", { kind: "purchase", confirm: "REQUEST", e164, businessId, reason, key }))}
      onDone={(r) => onDone({ tone: "ok", text: requestOutcome(r, e164) })}
      onClose={onClose}>
      <div className="bd-form">
        <label className="owner-field"><span>Number, with its country code</span>
          <input value={number} onChange={(e) => setNumber(e.target.value)} inputMode="tel" maxLength={20} placeholder="+15551234567" autoComplete="off" />
        </label>
        {number.trim() && !e164 && <p className="op-muted" role="status">Enter the number with its country code, like +15551234567.</p>}
        <label className="owner-field"><span>Or search an area code (needs number ordering on)</span>
          <span className="bd-inline">
            <input value={area} onChange={(e) => setArea(e.target.value.replace(/\D/g, ""))} inputMode="numeric" maxLength={3} />
            <button type="button" className="owner-secondary-button" onClick={find} disabled={search.busy || area.length !== 3}>{search.busy ? "Searching…" : "Search"}</button>
          </span>
        </label>
        {search.text && <p className="op-muted" role="status">{search.text}</p>}
        {search.rows?.length > 0 && (
          <label className="owner-field"><span>Choose a number from the search</span>
            <select value={search.rows.some((n) => n.e164 === e164) ? e164 : ""} onChange={(e) => setNumber(e.target.value)}>
              <option value="">Choose a number</option>
              {search.rows.map((n) => <option key={n.e164} value={n.e164}>{formatPhone(n.e164)}{n.region ? `, ${n.region}` : ""}</option>)}
            </select>
          </label>
        )}
        <label className="owner-field"><span>Type REQUEST to confirm the request</span>
          <input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" />
        </label>
      </div>
    </ActionDialog>
  );
}

function MoveNumberDialog({ businessId, businessName, onClose, onDone }) {
  const [number, setNumber] = useState("");
  const [look, setLook] = useState({ busy: false, row: null, text: "" });
  const gate = useRef(null);
  gate.current ??= lookupGate();   // only the latest lookup counts: an edit drops any answer still on its way
  const found = look.row && look.row.business_id !== businessId ? look.row : null;
  async function find() {
    const e164 = clean(number);
    const asked = gate.current.next();
    setLook({ busy: true, row: null, text: "" });
    if (!/^\+[1-9]\d{7,14}$/.test(e164)) return setLook({ busy: false, row: null, text: "Enter the number with its country code, like +15551234567." });
    try {
      const r = await rpc("zella_admin_numbers", { p_q: e164, p_status: null, p_business: null, p_limit: 5, p_offset: 0 });
      if (!gate.current.current(asked)) return;
      if (!Array.isArray(r?.rows)) return setLook({ busy: false, row: null, text: "The number couldn't be looked up. The answer couldn't be read. Try again." });
      const row = r.rows.find((x) => x.e164 === e164) ?? null;
      setLook({ busy: false, row, text: !row ? "This number isn't in Zella Voice. Use Add a number to ask for it instead."
        : row.business_id === businessId ? "This business already has this number." : "" });
    } catch (err) {
      if (!gate.current.current(asked)) return;
      setLook({ busy: false, row: null, text: `The number couldn't be looked up. ${err?.message ?? ""}`.trim() });
    }
  }
  return (
    <ActionDialog title="Move a number from another business" button="Move the number" danger
      body="Use this only when both businesses asked for it. The number stops answering for the other business."
      reason={{ min: 10, max: 300, label: "Transfer reason" }} ready={Boolean(found)} sayError={changeWords}
      onRun={async (transferReason) => assignAnswer(await callOwnerFunction("number_assign", { businessId, e164: found.e164, transferReason,
        id: found.id, vapiPhoneNumberId: found.vapi_phone_number_id ?? null, label: found.label ?? null, expectedBusinessId: found.business_id }), { id: found.id, businessId })}
      onDone={(r) => onDone({ tone: "ok", text: r.transferred
        ? `${formatPhone(found.e164)} moved from ${found.business_name} to ${businessName}. Both businesses' activity shows the move.`
        : `${formatPhone(found.e164)} saved for ${businessName}.` })}
      onClose={onClose}>
      <div className="bd-form">
        <label className="owner-field"><span>Number, with its country code</span>
          <span className="bd-inline">
            <input value={number} onChange={(e) => { setNumber(e.target.value); gate.current.cancel(); setLook({ busy: false, row: null, text: "" }); }} inputMode="tel" maxLength={20} />
            <button type="button" className="owner-secondary-button" onClick={find} disabled={look.busy || !number.trim()}>{look.busy ? "Looking…" : "Find"}</button>
          </span>
        </label>
        {look.text && <p className="op-muted" role="status">{look.text}</p>}
        {found && (
          <div className="ic-warning" role="status">
            <span>{formatPhone(found.e164)} now belongs to <strong>{found.business_name}</strong>. As soon as you move it, its calls come to {businessName} instead.</span>
          </div>
        )}
      </div>
    </ActionDialog>
  );
}

// can: the page's permission check; telephony.manage offers the two flows (the server checks it again).
export default function PlanNumbersCard({ businessId, businessName, can, onChanged }) {
  const read = useManageRead("business_limits", businessId);
  const [dialog, setDialog] = useState(null);
  const [outcome, setOutcome] = useState(null);
  const manage = Boolean(can?.("telephony.manage"));
  const line = shows(read) ? limitLine(read.data?.numbers, "number") : null;
  const done = async (o) => { setDialog(null); setOutcome(o); read.reload(); await onChanged?.(); };
  return (
    <Card title="Numbers on the plan" description="Every business has its own Zella Voice number. New numbers are asked for, then approved by a Zella Voice owner."
      action={manage && <button type="button" className="owner-primary-button op-small bd-act" onClick={() => { setOutcome(null); setDialog("add"); }}>Add a number</button>}>
      <Outcome outcome={outcome} />
      <ManageState read={read} what="Numbers on the plan" />
      {shows(read) && (
        <>
          <StaleNote read={read} />
          {line ? (
            <div className="bd-limit">
              <strong>{line.text}</strong>
              {line.limit && <span className="op-muted">{line.limit}</span>}
              {line.state && <Pill tone="warning">{line.state}</Pill>}
              {line.notes.map((n) => <span key={n} className="bd-limit-note">{n}</span>)}
            </div>
          ) : <div className="op-empty">The plan's number count isn't in this answer. Refresh the page to try again.</div>}
        </>
      )}
      {manage && (
        <div className="bd-move">
          <button type="button" className="ao-link bd-act" onClick={() => { setOutcome(null); setDialog("move"); }}>Move a number from another business</button>
          <span className="op-muted">Only when both businesses asked. Needs a transfer reason.</span>
        </div>
      )}
      {dialog === "add" && <AddNumberDialog businessId={businessId} onClose={() => setDialog(null)} onDone={done} />}
      {dialog === "move" && <MoveNumberDialog businessId={businessId} businessName={businessName} onClose={() => setDialog(null)} onDone={done} />}
    </Card>
  );
}
