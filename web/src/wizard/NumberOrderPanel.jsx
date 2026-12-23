// A business's own Zella Voice number, from Create Business (Phone and integrations) and the business's Phone tab (owner,
// 14 Dec 2026: "everything should be approved from the admin dashboard"; mock-ups /dev/mockups/create-phone-new and
// number-new). Search the area code at Telnyx, pick a number, ask to buy it for this business; a second Zella Voice owner
// approves on AI and phone, Numbers; the database then buys, links and assigns it (sql/zella_number_order_assign.sql).
// Every step is the existing number order flow (owner-provision-business providers.ts, sql/zella_number_orders.sql):
// the server checks telephony.manage, the switch and the keys again, whatever this shows (UX-3).
import { useEffect, useRef, useState } from "react";
import { callOwnerFunction } from "./api";
import { businessNumberProgress, forwardingSteps, ordersBlocked, panelNumbers, searchFailedWords } from "../admin/numberOrders";
import { formatPhone } from "../lib/format.js";
import { areaCodeProblem } from "./usPhone.js";
import { isPlatformOwner } from "../lib/platformOwner.js";
import { KitField as Field } from "./kitField";
import ForwardingGuide from "./ForwardingGuide";
import "./NumberOrderPanel.css";
import { Input } from "@/components/ui/input";
import { Icon } from "@/Icon";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);
// Telnyx's own price for the number, as it sent it (never computed here); dollars shown as $1.00
const price = (n) => (!n.monthly ? "Price shown at approval" : n.currency === "USD" ? `$${Number(n.monthly).toFixed(2)} a month` : `${n.monthly} ${n.currency ?? ""} a month`);
const WORD = { done: "Done", current: "Now", attention: "Needs a person", todo: "Not yet" };
const TONE = { done: "success", current: "info", attention: "warning", todo: "neutral" };

export function NumberSteps({ steps }) {
  return (
    // numbered steps joined by a line (approved mock-ups): a tick when done, a coral ring now, and a word on each (UX-14)
    <ol className="nop-steps">
      {steps.map(([title, detail, state], i) => (
        <li key={title} className={`nop-step nop-${state}`}>
          <span className="nop-mark" aria-hidden="true">{state === "done" ? <Icon name="check" size="sm" /> : state === "attention" ? "!" : i + 1}</span>
          <span className="nop-text">
            <span className="nop-title"><strong>{title}</strong> <StatusBadge tone={TONE[state]}>{WORD[state]}</StatusBadge></span>
            <span className="op-muted">{detail}</span>
          </span>
        </li>
      ))}
    </ol>
  );
}

// rows: Create Business's label-left rows (owner-approved mock-ups create-phone-new and create-phone-forward, 14 Dec
// 2026): the pick and the status are each their own row; onArea saves the area code with the step
export default function NumberOrderPanel({ businessId, areaCode = "", numbers, forwarding = false, rows = false, onArea, forwardWhen = "always", theirNumber = "" }) {
  const [load, setLoad] = useState({ loading: true });
  // follows the setup field until the admin types here (then their own entry stays)
  const [typed, setArea] = useState(null);
  const area = typed ?? String(areaCode ?? "");
  // a search reply for an earlier area code is dropped, and results show only under the code they were searched for
  const areaNow = useRef(area);
  useEffect(() => { areaNow.current = area; }, [area]);
  const [found, setFound] = useState(null);
  const [searching, setSearching] = useState("");
  const [pick, setPick] = useState("");
  const [reason, setReason] = useState("New business, number chosen in setup");
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState({ text: "", tone: "" });
  const [key, setKey] = useState(newKey);

  const [tick, setTick] = useState(0);
  // searching and asking need telephony.manage (providers.ts), which setup's own permission doesn't imply (CodeAnt on #829)
  const [canOrder, setCanOrder] = useState(null);
  // in setup no numbers are given: the business's own are read here, so a number assigned by hand is seen (CodeAnt on
  // #829). Each read is marked with the business and reread it answers; until one has succeeded, no main number is
  // offered, and a failed read says so (CodeAnt 4921430245)
  const at = `${businessId}:${tick}`;
  const [readNumbers, setReadNumbers] = useState(null);
  useEffect(() => {
    if (!businessId || numbers !== undefined) return undefined;
    let off = false;
    callOwnerFunction("business_detail", { businessId }).then((d) => { if (!off) setReadNumbers(d?.numbers?.available && Array.isArray(d.numbers.rows) ? { at, rows: d.numbers.rows } : { at, failed: true }); },
      () => { if (!off) setReadNumbers({ at, failed: true }); });
    return () => { off = true; };
  }, [businessId, numbers, tick, at]);
  useEffect(() => {
    let off = false;
    callOwnerFunction("me_admin").then((m) => { if (!off) setCanOrder(isPlatformOwner(m) || Boolean(m?.permissions?.includes("telephony.manage"))); }, () => { if (!off) setCanOrder(false); });
    return () => { off = true; };
  }, []);
  // read once, and again after an action; a reply for an earlier business or tick is dropped. Only this business's
  // orders, so its open purchase never drops out behind newer orders of other businesses (owner, 14 Dec 2026)
  useEffect(() => {
    if (!businessId) return undefined;
    let off = false;
    callOwnerFunction("provider_overview", { businessId }).then((d) => { if (!off) setLoad({ data: d }); }, (e) => { if (!off) setLoad({ error: e.message }); });
    return () => { off = true; };
  }, [businessId, tick]);
  const reload = () => { setLoad((l) => ({ ...l, loading: true, error: "" })); setTick((t) => t + 1); };

  // in rows, a state before the number is known still sits in its own row
  const one = (el) => (rows ? <Field label={forwarding ? "Zella Voice number to forward to" : "Pick a number"} bare>{el}</Field> : el);
  if (!businessId) return one(<p className="op-muted">Save this step first. Then a number can be picked and asked for here.</p>);
  if (load.loading && !load.data) return one(<p className="op-muted" role="status">Checking this business's number…</p>);
  if (load.error) {
    return one(<p className="op-error" role="alert">This business's number couldn't be checked: {load.error} Nothing was changed. <button type="button" className="owner-secondary-button" onClick={reload}>Try again</button></p>);
  }
  const o = load.data;
  const blocked = ordersBlocked(o);
  const nums = panelNumbers({ given: numbers, read: readNumbers, at });
  const p = businessNumberProgress({ businessId, orders: o?.orders, numbers: nums.rows });
  // a main number is offered only once the business's own numbers are known (one assigned by hand is never bought twice)
  const askable = p.canAsk && nums.known;
  const shown = found && found.area === area ? found.rows : null;

  async function search() {
    const asked = area;
    setSearching("Searching…"); setFound(null); setPick("");
    try {
      const r = await callOwnerFunction("number_search", { areaCode: asked });
      if (areaNow.current !== asked) { setSearching(""); return; }
      setFound({ area: asked, rows: r.rows }); setSearching(r.rows.length ? "" : "No free numbers in that area code. Try a nearby one.");
      if (r.rows[0]) setPick(r.rows[0].e164);
    } catch (e) { setSearching(areaNow.current === asked ? searchFailedWords(e) : ""); }
  }
  async function ask() {
    setBusy(true); setSaid({ text: "", tone: "" });
    try {
      await callOwnerFunction("number_order_request", { kind: "purchase", e164: pick, businessId, reason, confirm: "BUY", key });
      setSaid({ text: `Asked. A second Zella Voice owner approves ${formatPhone(pick)} before anything is bought.`, tone: "ok" });
      setKey(newKey()); setFound(null); reload();
    } catch (e) {
      setSaid({ text: `Not asked: ${e.message} Nothing was bought.`, tone: "error" });
    } finally { setBusy(false); }
  }

  const status = (
    <>
      <NumberSteps steps={rows && forwarding ? forwardingSteps(p) : p.steps} />
      {p.note && <p className="op-muted">{p.note}</p>}
      {rows && forwarding
        ? <p className="op-muted">Setup can be finished meanwhile; going live waits for the Zella Voice number. Steps 2 to 4 come with the forwarding check.</p>
        : !p.canAsk && p.stage !== "assigned" && <p className="op-muted">Setup can carry on meanwhile.</p>}
    </>
  );
  const picker = (
    <>
      {askable && blocked && (
        <p className="op-muted" role="note">{blocked} The choice is saved; the number can be asked for here once ordering is on.</p>
      )}
      {askable && !blocked && canOrder === false && (
        <p className="op-muted" role="note">An admin who can manage phone numbers asks for the number here. Setup can carry on meanwhile.</p>
      )}
      {nums.failed
        ? <p className="op-error" role="alert">This business's numbers couldn't be read, so its number can't be confirmed here and no new one is offered. Nothing was asked. <button type="button" className="owner-secondary-button" onClick={reload}>Try again</button></p>
        : p.canAsk && !nums.known && <p className="op-muted" role="status">Checking this business's numbers…</p>}
      {askable && !blocked && !load.loading && canOrder && (
        <div className="nop-pick">
          <div className="ao-actions">
            <label className="owner-field nop-area"><span>Area code</span>
              <Input value={area} onChange={(e) => { const v = e.target.value.replace(/\D/g, "").slice(0, 3); setArea(v); onArea?.(v); }} inputMode="numeric" maxLength={3} placeholder="415" /></label>
            <button type="button" className="owner-secondary-button" onClick={search} disabled={area.length !== 3 || Boolean(areaCodeProblem(area)) || searching === "Searching…"}>Search area code</button>
          </div>
          {area.length === 3 && areaCodeProblem(area) && <p className="op-error" role="alert">{areaCodeProblem(area)}</p>}
          {searching && <p className="op-muted" role="status">{searching}</p>}
          {shown?.length > 0 && (
            <fieldset className="nop-list">
              <legend>Free numbers at Telnyx</legend>
              {shown.map((n) => (
                <label key={n.e164} className={`nop-option ${pick === n.e164 ? "selected" : ""}`}>
                  <input type="radio" name={`nop-${businessId}`} checked={pick === n.e164} onChange={() => setPick(n.e164)} />
                  <span><strong>{formatPhone(n.e164)}</strong>{n.region ? <><br /><span className="op-muted">{n.region}</span></> : null}</span>
                  <span className="op-muted">{price(n)}</span>
                </label>
              ))}
            </fieldset>
          )}
          {shown?.length > 0 && (
            <>
              <label className="owner-field"><span>Reason</span><Input value={reason} onChange={(e) => setReason(e.target.value)} maxLength={300} /></label>
              <button type="button" className="owner-primary-button nop-ask" onClick={ask} disabled={busy || !pick || reason.trim().length < 3}>
                {busy ? "Asking…" : `Ask to buy ${formatPhone(pick)}`}
              </button>
            </>
          )}
        </div>
      )}
      {!p.canAsk && <p className="op-muted">{p.stage === "assigned" ? "This business has its number." : "Asked for; see where it is below."}</p>}
      {said.text && <p className={said.tone === "error" ? "op-error" : "nop-said-ok"} role={said.tone === "error" ? "alert" : "status"}>{said.text}</p>}
    </>
  );

  if (rows) {
    return (
      <>
        <Field label={forwarding ? "Zella Voice number to forward to" : "Pick a number"} bare
          hint="Free numbers at Telnyx that take calls and texts. Nothing is bought until a second Zella Voice owner approves.">
          <div className="nop">{picker}</div>
        </Field>
        <Field label={forwarding ? "Forwarding" : "Number status"} bare
          hint={forwarding ? "Go live waits until a test call proves it works" : "Each step is recorded with who did it"}>
          <div className="nop">{status}</div>
        </Field>
        {forwarding && (
          <Field label="How to turn on forwarding" hint="The code for their phone company, with this business's Zella Voice number" bare>
            {/* the number is shown only once it is bought: assigned, or bought and waiting for its assignment */}
            <ForwardingGuide e164={p.stage === "assigned" ? p.number?.e164 : p.stage === "bought" ? p.order?.e164 : ""} when={forwardWhen} theirNumber={theirNumber} />
          </Field>
        )}
      </>
    );
  }

  return (
    <div className="nop">
      {forwarding && <p className="op-muted">The business keeps its own number and forwards its calls to this Zella Voice number.</p>}
      <NumberSteps steps={p.steps} />
      {p.note && <p className="op-muted">{p.note}</p>}
      {askable && blocked && (
        <p className="op-muted" role="note">{blocked} The choice is saved; the number can be asked for here once ordering is on.</p>
      )}
      {askable && !blocked && canOrder === false && (
        <p className="op-muted" role="note">An admin who can manage phone numbers asks for the number here. Setup can carry on meanwhile.</p>
      )}
      {nums.failed
        ? <p className="op-error" role="alert">This business's numbers couldn't be read, so its number can't be confirmed here and no new one is offered. Nothing was asked. <button type="button" className="owner-secondary-button" onClick={reload}>Try again</button></p>
        : p.canAsk && !nums.known && <p className="op-muted" role="status">Checking this business's numbers…</p>}
      {askable && !blocked && !load.loading && canOrder && (
        <div className="nop-pick">
          <div className="ao-actions">
            <label className="owner-field nop-area"><span>Area code</span>
              <Input value={area} onChange={(e) => { const v = e.target.value.replace(/\D/g, "").slice(0, 3); setArea(v); onArea?.(v); }} inputMode="numeric" maxLength={3} placeholder="415" /></label>
            <button type="button" className="owner-secondary-button" onClick={search} disabled={area.length !== 3 || Boolean(areaCodeProblem(area)) || searching === "Searching…"}>Search area code</button>
          </div>
          {area.length === 3 && areaCodeProblem(area) && <p className="op-error" role="alert">{areaCodeProblem(area)}</p>}
          {searching && <p className="op-muted" role="status">{searching}</p>}
          {shown?.length > 0 && (
            <fieldset className="nop-list">
              <legend>Free numbers at Telnyx</legend>
              {shown.map((n) => (
                <label key={n.e164} className={`nop-option ${pick === n.e164 ? "selected" : ""}`}>
                  <input type="radio" name={`nop-${businessId}`} checked={pick === n.e164} onChange={() => setPick(n.e164)} />
                  <span><strong>{formatPhone(n.e164)}</strong>{n.region ? <><br /><span className="op-muted">{n.region}</span></> : null}</span>
                  <span className="op-muted">{price(n)}</span>
                </label>
              ))}
            </fieldset>
          )}
          {shown?.length > 0 && (
            <>
              <label className="owner-field"><span>Reason</span><Input value={reason} onChange={(e) => setReason(e.target.value)} maxLength={300} /></label>
              <button type="button" className="owner-primary-button nop-ask" onClick={ask} disabled={busy || !pick || reason.trim().length < 3}>
                {busy ? "Asking…" : `Ask to buy ${formatPhone(pick)}`}
              </button>
            </>
          )}
        </div>
      )}
      {!p.canAsk && p.stage !== "assigned" && <p className="op-muted">Setup can carry on meanwhile.</p>}
      {said.text && <p className={said.tone === "error" ? "op-error" : "nop-said-ok"} role={said.tone === "error" ? "alert" : "status"}>{said.text}</p>}
    </div>
  );
}
