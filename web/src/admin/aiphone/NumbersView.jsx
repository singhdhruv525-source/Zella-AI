// Numbers (design 2.5, 3.2; owner decisions AP3, AP4, AA6, AA8, AA14, AA15): every number with one main status in
// words, found by search and paged on the server (SCL-1), with the chosen number in a side panel (full screen on a
// phone). Reads zella_admin_numbers and zella_admin_voice_overview (counts), provider_overview (orders) and
// number_moves_list. Pausing, releasing, linking, moves and setup test calls are asked of the server, which decides.
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { can, rpc, since } from "../adminOps.jsx";
import GuardDialog from "../GuardDialog";
import ProviderOrders, { OrderDialog } from "../ProviderOrders";
import BusinessPicker from "../../settings/panels/BusinessPicker";
import { formatPhone } from "../voiceView.js";
import { moveCanCancel, numberChips, numberPanelActions, numberStatus } from "../aiPhone.js";
import { useRead, useRegister } from "./useRead";
import { Chips, KV, NotBuilt, ReadState, Skel, St } from "./parts";

const PAGE = 25;
const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);
const fmtDay = (v) => (v ? new Date(v).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Never");

export default function NumbersView({ ctx }) {
  const { me } = ctx;
  const manage = can(me, "telephony.manage");
  const [chip, setChip] = useState("all");
  const [q, setQ] = useState(ctx.intent?.q ?? "");
  const [offset, setOffset] = useState(0);
  const [picked, setPicked] = useState(ctx.itemId ?? null);
  const [dialog, setDialog] = useState(() => {
    // /ai-phone/numbers?assign=<business id>: opened from a business page's "Assign a number"
    const b = new URLSearchParams(window.location.search).get("assign");
    return b && /^[0-9a-f-]{36}$/i.test(b) ? { kind: "assign", row: { business_id: b, e164: "" } } : null;
  });
  const [orderDialog, setOrderDialog] = useState(null);
  const overview = useRead(() => rpc("zella_admin_voice_overview", { p_from: since(1), p_to: null }), []);
  const orders = useRead(() => callOwnerFunction("provider_overview"), []);
  const status = chip === "active" || chip === "paused" ? chip : null;
  const list = useRead(() => rpc("zella_admin_numbers", { p_q: q.trim() || null, p_status: status, p_business: null, p_limit: PAGE, p_offset: offset }), [q.trim(), status, offset]);
  useRegister(ctx.register, overview.reload);
  useRegister(ctx.register, list.reload);
  useRegister(ctx.register, orders.reload);
  const o = overview.data;
  const openOrders = (orders.data?.orders ?? []).filter((x) => x.status === "requested" || x.status === "approved" || x.status === "placing" || x.status === "needs_check").length;
  const rows = list.data?.rows ?? [];
  const row = rows.find((r) => r.id === picked) ?? null;
  const done = (text) => { ctx.say(text); list.reload(); overview.reload(); };

  return (
    <>
      <div className="ap-vhead">
        <div><h1 tabIndex={-1}>Numbers</h1>
          <p>{o ? `${(o.numbers_active + o.numbers_paused).toLocaleString("en-US")} numbers, ${o.numbers_active.toLocaleString("en-US")} active. ${o.numbers_without_vapi ? `${o.numbers_without_vapi.toLocaleString("en-US")} active ${o.numbers_without_vapi === 1 ? "number isn't" : "numbers aren't"} linked to voice.` : "Every active number is linked to voice."}` : "Every number, its health and its orders."}</p></div>
        {manage && <span className="ap-acts"><button type="button" className="ap-btn ghost" onClick={() => setDialog({ kind: "assign", row: { business_id: "", e164: "" } })}>Assign a number</button>
          <button type="button" className="ap-btn" onClick={() => setOrderDialog({ kind: "purchase", key: newKey() })}>Ask to buy a number</button></span>}
      </div>
      <Chips label="Show numbers" items={numberChips(o, orders.data ? openOrders : null)} value={chip} onChange={(k) => { setChip(k); setOffset(0); setPicked(null); }} />
      <NotBuilt title="Texting registration is per business, covering every number it has.">Its status isn&apos;t on this server yet, so it isn&apos;t shown here. Texts stay off for a business until it is approved.</NotBuilt>
      {chip === "orders" ? <OrdersAndMoves ctx={ctx} /> : (
        <div className={`ap-ld ap-core${row ? " open" : ""}`}>
          <div className="ap-lcol">
            <label className="ap-inp"><span className="ap-sr">Search numbers</span>
              <input type="search" value={q} onChange={(e) => { setQ(e.target.value); setOffset(0); }} placeholder="Number, business or label" maxLength={60} /></label>
            <ReadState r={list} what="numbers" skeleton={<>{[0, 1, 2, 3, 4].map((i) => <Skel key={i} h={64} label="Loading a number" />)}</>}>
              {(d) => d.rows.length ? (
                <>
                  <div className="ap-lfoot"><span>{d.total.toLocaleString("en-US")} {d.total === 1 ? "number matches" : "numbers match"}</span></div>
                  <div role="list">
                    {d.rows.map((r) => {
                      const s = numberStatus(r);
                      return (
                        <button key={r.id} type="button" role="listitem" className="ap-lrow" aria-current={r.id === picked ? "true" : undefined} onClick={() => setPicked(r.id)}>
                          <St tone={s.tone}>{s.word}</St>
                          <span className="r">{r.calls_30d} calls, 30 days</span>
                          <b>{formatPhone(r.e164)}</b>
                          <small>{r.business_name}. {s.sentence}</small>
                        </button>
                      );
                    })}
                  </div>
                  <Pages total={d.total} offset={offset} onChange={setOffset} />
                </>
              ) : q.trim() || status ? (
                <div className="ap-nb" data-state="empty"><b>No numbers match.</b><span className="ap-muted">Try another search, or show all numbers.</span>
                  <button type="button" className="ap-link" onClick={() => { setQ(""); setChip("all"); }}>Clear the search</button></div>
              ) : (
                <div className="ap-nb" data-state="empty"><b>No numbers yet.</b><span className="ap-muted">Numbers bought or assigned to a business show here. Until then no calls can reach Zella Voice.</span></div>
              )}
            </ReadState>
          </div>
          {row ? <NumberPanel row={row} ctx={ctx} manage={manage} onBack={() => setPicked(null)} onAction={setDialog} /> : (
            <div className="ap-panel"><div className="ap-pbody"><p className="ap-muted">Choose a number to see where it reaches, its calls and what you can do with it.</p></div></div>
          )}
        </div>
      )}
      {dialog && <NumberDialog dialog={dialog} onClose={() => setDialog(null)} done={done} />}
      {orderDialog && <OrderDialog dialog={orderDialog} onClose={() => setOrderDialog(null)} onDone={(t) => { ctx.say(t); orders.reload(); ctx.refreshToday(); }} />}
    </>
  );
}

function Pages({ total, offset, onChange }) {
  const page = Math.floor(offset / PAGE) + 1, pages = Math.max(1, Math.ceil(total / PAGE));
  return (
    <div className="ap-lfoot">
      <span>Showing {total ? offset + 1 : 0} to {Math.min(offset + PAGE, total)} of {total.toLocaleString("en-US")}</span>
      <span className="ap-acts">
        <button type="button" className="ap-link" disabled={page <= 1} onClick={() => onChange(offset - PAGE)}>Previous</button>
        <span>Page {page} of {pages}</span>
        <button type="button" className="ap-link" disabled={page >= pages} onClick={() => onChange(offset + PAGE)}>Next</button>
      </span>
    </div>
  );
}

function NumberPanel({ row, ctx, manage, onBack, onAction }) {
  const s = numberStatus(row);
  const setup = row.business_state === "setup";
  const tests = useRead(() => (setup ? callOwnerFunction("setup_test_calls", { businessId: row.business_id }) : Promise.resolve({})), [row.business_id, setup]);
  // on only when the server says so now; a failed or old read is never shown as "off" (UX-1)
  const testOn = tests.status === "ok" && tests.data?.switch_on === true;
  return (
    <div className="ap-panel" aria-label={`Number ${formatPhone(row.e164)}`}>
      <div className="ap-phead">
        <button type="button" className="ap-link ap-back" onClick={onBack}>Back to numbers</button>
        <span>{row.business_name}</span>
        <h3>{formatPhone(row.e164)}</h3>
        <span><St tone={s.tone}>{s.word}</St> {s.sentence}</span>
      </div>
      <div className="ap-pbody">
        {s.word === "Not linked to voice" && manage && <div><button type="button" className="ap-btn" onClick={() => onAction({ kind: "link", row })}>Link to voice</button></div>}
        <KV rows={[
          ["Reaches", row.agent ? `${row.agent.name ?? "Receptionist"}, ${row.agent.status === "active" ? "on" : "off"}` : "No receptionist"],
          ["Last call", fmtDay(row.last_call_at)],
          ["Calls, 30 days", (row.calls_30d ?? 0).toLocaleString("en-US")],
          ["Carrier status", <St key="c" tone="grey">Unknown, carrier checks aren&apos;t built</St>],
          ["Label", row.label || "None"],
          ["Added", fmtDay(row.created_at)],
        ]} />
        <NotBuilt title="Spam reports and monthly cost per number">A manual spam flag and the number&apos;s monthly cost have no server read yet.</NotBuilt>
        {setup && (
          <div className="ap-acts">
            <button type="button" className="ap-btn ghost" aria-disabled={!testOn} disabled={!testOn} onClick={() => onAction({ kind: "test", row })}>Place a setup test call</button>
            {!testOn && (tests.status === "loading" ? <span className="ap-muted">Checking the switch…</span>
              : tests.status === "ok" && tests.data?.switch_on === false ? <span className="ap-muted">Setup test calls is off. The owner and the partner switch it on.</span>
              : <span className="ap-muted" role="status">Couldn&apos;t check the Setup test calls switch, so the button stays off. <button type="button" className="ap-link" onClick={tests.reload}>Try again</button></span>)}
          </div>
        )}
        <div className="ap-acts">
          {numberPanelActions(row, { manage }).map((a) => (
            <button key={a.key} type="button" className="ap-btn ghost" disabled={Boolean(a.disabled)} title={a.disabled || undefined} onClick={() => onAction({ kind: a.key, row })}>{a.label}</button>
          ))}
        </div>
        {numberPanelActions(row, { manage }).find((a) => a.disabled) && <p className="ap-muted">{numberPanelActions(row, { manage }).find((a) => a.disabled).disabled}</p>}
        {!manage && <p className="ap-muted">Your admin role can see numbers. Pausing, moves and releasing need telephony.manage.</p>}
        {ctx.onOpenBusiness && <button type="button" className="ap-link" onClick={() => ctx.onOpenBusiness(row.business_id)}>Open business ›</button>}
      </div>
    </div>
  );
}

function NumberDialog({ dialog, onClose, done }) {
  const { row } = dialog;
  const phone = formatPhone(row.e164);
  const [to, setTo] = useState("");
  const [consent, setConsent] = useState({ note: "", at: "" });
  const [vapi, setVapi] = useState("");
  const [assign, setAssign] = useState({ e164: "", businessId: row.business_id ?? "", vapi: "", label: "" });
  if (dialog.kind === "pause" || dialog.kind === "resume") {
    const pause = dialog.kind === "pause";
    return (
      <GuardDialog tone={pause ? "danger" : ""} icon="pause_circle" title={pause ? `Pause ${phone}` : `Resume ${phone}`} confirmLabel={pause ? "Pause" : "Resume"} onClose={onClose}
        onConfirm={async ({ reason }) => {
          await callOwnerFunction("number_set_status", { id: row.id, status: pause ? "paused" : "active", reason });
          done(pause ? `${phone} is paused.` : `${phone} is active again.`);
        }}>
        <p>{pause ? `Callers to ${row.business_name} on this number go to its fallback number, else hear a short "can't take calls right now" message. The number stays with the carrier.` : "The business's plan must include another number."}</p>
      </GuardDialog>
    );
  }
  if (dialog.kind === "release") {
    return (
      <GuardDialog tone="danger" icon="delete" word="RELEASE" title={`Release ${phone} from Zella Voice`} confirmLabel="Release" onClose={onClose}
        onConfirm={async ({ reason }) => { await rpc("zella_admin_number_release", { p_id: row.id, p_reason: reason }); done(`${phone} was released from Zella Voice.`); }}>
        <p>The number is removed from {row.business_name}. Its past calls are kept. This doesn&apos;t cancel it at the carrier, so it keeps costing money until a release order is approved.</p>
      </GuardDialog>
    );
  }
  if (dialog.kind === "link") {
    return (
      <GuardDialog icon="link" title={`Link ${phone} to voice`} confirmLabel="Link" onClose={onClose}
        onConfirm={async ({ reason }) => {
          if (!vapi.trim()) throw new Error("Enter the voice provider's id for this number.");
          await callOwnerFunction("number_assign", { id: row.id, businessId: row.business_id, e164: row.e164, vapiPhoneNumberId: vapi.trim(), label: row.label ?? "", reason });
          done(`${phone} is linked to voice.`);
        }}>
        <div className="ap-dlg-fields"><label className="owner-field"><span>Voice provider phone number id</span><input value={vapi} onChange={(e) => setVapi(e.target.value)} maxLength={100} /></label></div>
      </GuardDialog>
    );
  }
  if (dialog.kind === "assign") {
    return (
      <GuardDialog icon="add_call" title="Assign a number to a business" confirmLabel="Assign" onClose={onClose}
        onConfirm={async ({ reason }) => {
          const e164 = assign.e164.replace(/[\s()-]/g, "");
          if (!/^\+[1-9]\d{7,14}$/.test(e164)) throw new Error("Enter the number with its country code, like +15555550100.");
          if (!assign.businessId) throw new Error("Choose a business.");
          await callOwnerFunction("number_assign", { e164, businessId: assign.businessId, vapiPhoneNumberId: assign.vapi.trim() || null, label: assign.label.trim(), reason });
          done(`${formatPhone(e164)} is assigned.`);
        }}>
        <p>A number Zella Voice already has with the carrier. Each business and location has its own number.</p>
        <div className="ap-dlg-fields">
          <label className="owner-field"><span>Number, with its country code</span><input value={assign.e164} onChange={(e) => setAssign({ ...assign, e164: e.target.value })} placeholder="+15555550100" /></label>
          <BusinessPicker value={assign.businessId} onChange={(v) => setAssign({ ...assign, businessId: v })} />
          <label className="owner-field"><span>Voice provider phone number id (optional)</span><input value={assign.vapi} onChange={(e) => setAssign({ ...assign, vapi: e.target.value })} maxLength={100} /></label>
          <label className="owner-field"><span>Label (optional)</span><input value={assign.label} onChange={(e) => setAssign({ ...assign, label: e.target.value })} maxLength={60} placeholder="Front desk" /></label>
        </div>
      </GuardDialog>
    );
  }
  if (dialog.kind === "test") {
    return (
      <GuardDialog icon="call" title={`Place a setup test call to ${row.business_name}`} confirmLabel="Ask for the test call" onClose={onClose}
        onConfirm={async ({ reason }) => {
          const r = await callOwnerFunction("setup_test_call_request", { businessId: row.business_id, numberId: row.id, reason });
          done(r?.mode === "dry_run" ? "Recorded as a dry run. No call was placed because the switch is off." : `Recorded. The test call to the number ending ${String(r?.to ?? "").replace(/\D/g, "")} is logged.`);
        }}>
        <p>Only the business&apos;s own number during setup, at most 5 a day. Every test call is logged.</p>
      </GuardDialog>
    );
  }
  return (
    <GuardDialog icon="swap_horiz" title={`Prepare a move for ${phone}`} confirmLabel="Prepare the move" onClose={onClose}
      onConfirm={async ({ reason }) => {
        if (!to) throw new Error("Choose the business it moves to.");
        await callOwnerFunction("number_move_prepare", { numberId: row.id, toBusinessId: to, consentNote: consent.note, consentAt: consent.at ? new Date(consent.at).toISOString() : null, reason });
        done("Prepared. The owner or the partner approves it, then it waits for a 24 hour hold. Nothing has moved yet.");
      }}>
      <p>From {row.business_name}. The owner or the partner approves, after the business&apos;s consent and a 24 hour hold.</p>
      <div className="ap-dlg-fields">
        <BusinessPicker value={to} onChange={setTo} label="Business it moves to" />
        <label className="owner-field"><span>Consent: who agreed and how</span><input value={consent.note} onChange={(e) => setConsent({ ...consent, note: e.target.value })} maxLength={300} placeholder="Owner agreed by email" /></label>
        <label className="owner-field"><span>When they agreed</span><input type="datetime-local" value={consent.at} onChange={(e) => setConsent({ ...consent, at: e.target.value })} /></label>
      </div>
    </GuardDialog>
  );
}

const MOVE_WORD = { prepared: ["Waiting for approval", "amb"], approved: ["Approved, in the 24 hour hold", "grey"], completed: ["Done", "ok"], rejected: ["Rejected", "grey"], cancelled: ["Canceled", "grey"] };

function OrdersAndMoves({ ctx }) {
  const moves = useRead(() => callOwnerFunction("number_moves_list", { limit: 50 }), []);
  useRegister(ctx.register, moves.reload);
  const [dialog, setDialog] = useState(null);
  const done = (t) => { ctx.say(t); moves.reload(); ctx.refreshToday(); };
  const who = { approver: Boolean(ctx.viewer), email: ctx.me?.email ?? "" };
  return (
    <>
      <ProviderOrders me={ctx.me} say={(t) => { ctx.say(t); ctx.refreshToday(); }} errors={false} />
      <div className="ap-card">
        <h3>Number moves</h3>
        <p className="ap-muted">Any admin prepares a move with the business&apos;s consent. The owner or the partner approves, then it waits 24 hours before it can be completed.</p>
        <ReadState r={moves} what="number moves">
          {(rows) => (Array.isArray(rows) && rows.length ? (
            <div className="ap-tablewrap">
              <table className="ap-table">
                <thead><tr><th>Number</th><th>From</th><th>To</th><th>Status</th><th>Prepared by</th><th aria-label="Actions" /></tr></thead>
                <tbody>{rows.map((m) => (
                  <tr key={m.id}>
                    <td>Ending {String(m.number).replace(/\D/g, "")}</td><td>{m.from_business_name}</td><td>{m.to_business_name}</td>
                    <td><St tone={MOVE_WORD[m.status]?.[1] ?? "grey"}>{MOVE_WORD[m.status]?.[0] ?? "Unknown"}</St></td>
                    <td>{m.prepared_by_email ?? "A former admin"}</td>
                    <td className="ap-acts">
                      {m.can_decide && <><button type="button" className="ap-btn ghost" onClick={() => setDialog({ m, approve: false })}>Decline</button><button type="button" className="ap-btn" onClick={() => setDialog({ m, approve: true })}>Approve</button></>}
                      {m.can_complete && <button type="button" className="ap-btn" onClick={() => setDialog({ m, complete: true })}>Complete the move</button>}
                      {moveCanCancel(m, who) && <button type="button" className="ap-btn ghost" onClick={() => setDialog({ m, cancel: true })}>Cancel the move</button>}
                    </td>
                  </tr>))}</tbody>
              </table>
            </div>
          ) : <p className="ap-muted" data-state="empty">No number moves yet.</p>)}
        </ReadState>
      </div>
      {dialog && (
        <GuardDialog title={dialog.cancel ? "Cancel the move" : dialog.complete ? "Complete the move" : dialog.approve ? "Approve the move" : "Decline the move"} tone={dialog.approve === false || dialog.cancel ? "danger" : ""}
          reasonRequired={!dialog.complete} confirmLabel={dialog.cancel ? "Cancel the move" : dialog.complete ? "Complete" : dialog.approve ? "Approve" : "Decline"} onClose={() => setDialog(null)}
          onConfirm={async ({ reason }) => {
            if (dialog.cancel) { await callOwnerFunction("number_move_cancel", { id: dialog.m.id, reason }); done("Move canceled. The number stays where it is."); return; }
            if (dialog.complete) { await callOwnerFunction("number_move_complete", { id: dialog.m.id }); done("Moved. The number is paused at the new business until it is set up there."); return; }
            const r = await callOwnerFunction("number_move_decide", { id: dialog.m.id, approve: dialog.approve, reason });
            done(dialog.approve ? `Approved. It can be completed after ${fmtDay(r?.hold_until)}.` : "Declined. Nothing moved.");
          }}>
          <p>The number ending {String(dialog.m.number).replace(/\D/g, "")}, from {dialog.m.from_business_name} to {dialog.m.to_business_name}. Consent: {dialog.m.consent_note || "not recorded"}.</p>
        </GuardDialog>
      )}
    </>
  );
}
