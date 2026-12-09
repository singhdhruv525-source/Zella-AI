import { useId, useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { ORDER_KIND as KIND, REQUEST_WORD, canCancelApproved, cancelReasonProblem, cancelledOrder, decidedBy, expiredNote, orderActions, orderStatus, ordersBlocked, requestOutcome, staleOrder, typedNumber } from "./numberOrders";
import { DataTable, ErrorNote, Facts, NotAvailable, Panel, Pill, can, useLoad, useOptions, when } from "./adminOps";
import { GuardConfirm, ReasonConfirm } from "../ui/ConfirmPopup";
import { isPlatformOwner } from "../lib/platformOwner.js";
import { navigate } from "../router";
import { clock } from "./aiphone/useRead";

// AI and phone > Numbers, Orders and moves: buying and releasing numbers through Telnyx and Vapi, one approved order
// at a time; and the providers' own error logs, shown on Providers (owner-provision-business providers.ts,
// sql/zella_number_orders.sql, sql/zella_number_order_approvers.sql). An admin with telephony.manage asks; the owner or
// the partner, never the one who asked, approves (AA1), and only then is the provider called. Asking is recorded while ordering is off (owner decision A4);
// approving, buying and releasing stay off until both keys are set and an owner switches number orders on, and the
// database refuses to place an order until then, whatever this page shows.

// the action cell's class: DataTable puts it full width under the facts on a phone (owner-table--cards)
const ACTION_CELL = "col-actions";
// canceling an approved order: the database's rule (sql/zella_number_order_cancel_approved.sql, REASON_LENGTH), said in
// the field itself, so the button never lets a shorter reason through to be refused (UX-10)
const CANCEL_REASON = { min: 10, max: 300, hint: "10 to 300 characters. Kept in the audit log.", tooShort: "Give a reason of at least 10 characters." };

const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);

// read: the caller's own provider_overview read ({ data, error, reload }), when it shows a count of these orders, so
// the table and the count come from one answer and one Refresh (CodeAnt on #401, UX-1); else this loads its own
export default function ProviderOrders({ me, say = () => {}, errors = true, read = null }) {
  const own = useLoad(() => (read ? Promise.resolve(null) : callOwnerFunction("provider_overview")), [Boolean(read)]);
  const data = read ?? own;
  const [dialog, setDialog] = useState(null);
  const manage = can(me, "telephony.manage");
  const owner = isPlatformOwner(me);
  const o = data.data;
  const blocked = ordersBlocked(o);
  const done = (m) => { say(m); data.reload(); };
  return (
    <>
      <Panel title="Buy and release numbers" description="An admin asks, a Zella Voice owner who didn't ask approves, and only then are Telnyx or Vapi called. If no one decides within 48 hours, both owners are reminded. Nothing approves itself. Every step is in the audit log."
        action={manage && o && <span className="ao-actions po-actions">
          {/* one Ask to buy a number on the page: the page head's (UX-7, #401 design N2) */}
          <button type="button" className="owner-secondary-button" onClick={() => setDialog({ kind: "release", key: newKey() })}>Ask to release a number</button>
        </span>}>
        <ErrorNote error={data.error} onRetry={data.reload} />
        {/* the page's own read keeps the last rows after a failed refresh: said, with when they are from (CodeAnt on #401) */}
        {data.status === "stale" && <p className="ap-stale" role="status" data-state="stale">The latest refresh failed. These orders are from {clock(data.okAt)} and may be out of date.</p>}
        {o && (
          <>
            <Facts rows={[["Telnyx key", o.telnyx ? "Added" : "Not added"], ["Vapi key", o.vapi ? "Added" : "Not added"],
              ["Number ordering", o.enabled ? "On" : "Off"], ["Vapi credential for Telnyx", o.vapiImport ? "Set, so bought numbers are added to Vapi" : "Not set, so bought numbers aren't added to Vapi"]]} />
            {blocked && (o.telnyx && o.vapi
              ? <NotAvailable title="Number ordering is off">A Zella Voice owner switches it on in <button type="button" className="ap-link ap-link--tap" onClick={() => navigate("/ai-phone/switches")}>AI and phone, Switches</button>. Until then nothing is bought, released or sent to Telnyx or Vapi. You can still ask; a Zella Voice owner decides once it is on.</NotAvailable>
              : <NotAvailable title="Not connected yet">{blocked} Until then nothing is bought, released or sent to Telnyx or Vapi. You can still ask; a Zella Voice owner decides once it is on.</NotAvailable>)}
            <DataTable rows={o.orders} cards empty="No number orders yet." columns={[
              ["Number", (r) => r.e164], ["Order", (r) => KIND[r.kind]], ["For", (r) => r.business_name ?? "None"],
              ["Status", (r) => { const [word, tone] = orderStatus(r), note = expiredNote(r); return <><Pill tone={tone}>{word}</Pill>{note && <><br /><span className="op-muted">{note}</span></>}</>; }],
              ["Asked by", (r) => <span title={r.request_reason}>{r.requested_by_email ?? "Unknown"}<br /><span className="op-muted">{r.request_reason}</span></span>],
              ["Decided", (r) => (r.decided_at ? <span title={r.decision_reason ?? ""}>{decidedBy(r)}, {when(r.decided_at)}</span> : "Not yet")],
              ["Provider", (r) => r.error ?? (r.provider_order_id || r.provider_number_id ? [r.provider_order_id, r.vapi_phone_number_id].filter(Boolean).join(", ") : "None")],
              ["", (r) => { const a = orderActions(r, { you: o.you, owner, manage, blocked }); const stop = canCancelApproved(r, { owner });
                return (a.approve || a.reject || a.cancel || a.resolve || stop) && <span className="ao-actions po-actions">
                {a.reject && <button type="button" className="owner-secondary-button" disabled={!a.approve} title={a.approve ? undefined : blocked} onClick={() => setDialog({ decide: r, approve: true })}>Approve</button>}
                {a.reject && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ decide: r, approve: false })}>Reject</button>}
                {a.cancel && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ cancel: r })} aria-label={`Cancel order for ${r.e164}`}>Cancel order</button>}
                {a.resolve && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ resolve: r, outcome: "" })}>Record outcome</button>}
                {stop && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ cancelApproved: r })} aria-label={`Cancel order for ${r.e164}, approved`}>Cancel order</button>}
              </span>; }, ACTION_CELL],
            ]} />
          </>
        )}
      </Panel>
      {errors && <ProviderErrors manage={manage} />}
      {dialog?.kind && <OrderDialog dialog={dialog} onClose={() => setDialog(null)} onDone={done} />}
      {/* GuardConfirm: deciding needs an authenticator code entered in the last 5 minutes (mfa_gate.ts); it asks for one */}
      {dialog?.decide && (
        <GuardConfirm title={dialog.approve ? `${KIND[dialog.decide.kind]} ${dialog.decide.e164}?` : `Reject the order for ${dialog.decide.e164}?`} icon={dialog.approve ? "shopping_cart" : "block"}
          tone={dialog.approve ? "danger" : ""} word={dialog.approve ? dialog.decide.e164 : ""} confirmLabel={dialog.approve ? (dialog.decide.kind === "purchase" ? "Approve and buy" : "Approve and release") : "Reject"}
          onClose={() => setDialog(null)} onConfirm={async ({ reason }) => {
            let r;
            try { r = await callOwnerFunction("number_order_decide", { id: dialog.decide.id, approve: dialog.approve, reason, confirm: dialog.decide.e164 }); }
            catch (e) { const stale = staleOrder(e); if (stale) { done(stale); return; } throw e; }
            done(dialog.approve ? (r.order?.status === "completed" ? "Done at the provider." : "Recorded. Check the order's status.") : "Order rejected.");
          }}>
          <p>Asked by {dialog.decide.requested_by_email ?? "another admin"}: {dialog.decide.request_reason}</p>
          {dialog.approve && (dialog.decide.kind === "purchase"
            ? <p>Telnyx is asked to buy this number now, which costs money every month until it is released. It is then added to Vapi. Assign it to a business on Numbers afterwards.</p>
            : <p>The number is removed from Vapi and released at Telnyx. It can't be recovered.</p>)}
        </GuardConfirm>
      )}
      {dialog?.cancelApproved && (
        <ReasonConfirm title={`Cancel the approved order for ${dialog.cancelApproved.e164}?`} icon="block" danger confirmLabel="Cancel the order" cancelLabel="Keep the order"
          reason={CANCEL_REASON} onClose={() => setDialog(null)}
          onConfirm={async (reason) => {
            if (cancelReasonProblem(reason)) throw new Error(cancelReasonProblem(reason));
            cancelledOrder(await callOwnerFunction("number_order_cancel_approved", { id: dialog.cancelApproved.id, reason }), dialog.cancelApproved.id);
            done("Approved order canceled. Nothing was sent to a provider.");
          }}>
          <p>{dialog.cancelApproved.decided_by_email ?? "A Zella Voice owner"} {dialog.cancelApproved.kind === "release"
            ? "approved releasing this number. It hasn't been released yet. If you cancel it, nothing is sent to Telnyx or Vapi and the number stays."
            : "approved buying this number. It hasn't been placed yet. If you cancel it, nothing is sent to Telnyx or Vapi. You can ask for the number again later."}</p>
          <p className="op-muted">An order already being placed or sent can't be canceled.</p>
        </ReasonConfirm>
      )}
      {dialog?.resolve && <ResolveDialog order={dialog.resolve} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.cancel && (
        <ReasonConfirm title={`Cancel the order for ${dialog.cancel.e164}?`} icon="close" confirmLabel="Cancel the order" cancelLabel="Keep the order" onClose={() => setDialog(null)}
          onConfirm={async (reason) => {
            try { await callOwnerFunction("number_order_cancel", { id: dialog.cancel.id, reason }); }
            catch (e) { const stale = staleOrder(e); if (stale) { done(stale); return; } throw e; }
            done("Order canceled.");
          }}>
          <p>Nothing has been sent to a provider for this order.</p>
        </ReasonConfirm>
      )}
    </>
  );
}

// What the owner saw in the Telnyx and Vapi dashboards for an order whose answer never came back; nothing is sent.
function ResolveDialog({ order, onClose, onDone }) {
  const [f, setF] = useState({ outcome: "", numberId: "", vapiPhoneNumberId: "" });
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return (
    <ReasonConfirm title={`Record what the providers show for ${order.e164}`} icon="fact_check" confirmLabel="Record the outcome" onClose={onClose}
      onConfirm={async (reason) => {
        if (!f.outcome) throw new Error("Choose what the provider shows.");
        await callOwnerFunction("number_order_resolve", { id: order.id, outcome: f.outcome, reason, numberId: f.numberId || null, vapiPhoneNumberId: f.vapiPhoneNumberId || null });
        onDone("Outcome recorded.");
      }}>
      <p>{order.error ?? "The provider's answer never came back."} Nothing is sent to a provider from here.</p>
      <div className="ao-form">
        <label className="owner-field"><span>What the provider shows</span>
          <select value={f.outcome} onChange={set("outcome")}><option value="">Choose…</option>
            <option value="completed">{order.kind === "purchase" ? "The number was bought" : "The number was released"}</option>
            <option value="failed">{order.kind === "purchase" ? "The number was not bought" : "The number was not released"}</option></select></label>
        {order.kind === "purchase" && <>
          <label className="owner-field"><span>Telnyx number id (optional)</span><input value={f.numberId} onChange={set("numberId")} /></label>
          <label className="owner-field"><span>Vapi phone number id (optional)</span><input value={f.vapiPhoneNumberId} onChange={set("vapiPhoneNumberId")} /></label>
        </>}
      </div>
    </ReasonConfirm>
  );
}

export function OrderDialog({ dialog, onClose, onDone }) {
  const options = useOptions();
  const [f, setF] = useState({ e164: "", businessId: "", areaCode: "", vapiPhoneNumberId: "" });
  const [found, setFound] = useState(null);
  const [searching, setSearching] = useState("");
  const areaId = useId();
  const buy = dialog.kind === "purchase";
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  async function search() {
    setSearching("Searching…");
    try { const r = await callOwnerFunction("number_search", { areaCode: f.areaCode }); setFound(r.rows); setSearching(r.rows.length ? "" : "No numbers found for that area code."); }
    catch (e) { setSearching(e.message); }
  }
  return (
    <ReasonConfirm title={buy ? "Ask to buy a number" : "Ask to release a number"} icon={buy ? "add_call" : "phone_disabled"} word={REQUEST_WORD[dialog.kind]} danger={!buy}
      confirmLabel="Send for approval" onClose={onClose}
      onConfirm={async (reason) => {
        const e164 = typedNumber(f.e164);
        if (!e164) throw new Error(buy ? "Enter the number with its country code, or search and choose one." : "Enter the number with its country code, like +15551234567.");
        onDone(requestOutcome(await callOwnerFunction("number_order_request", { kind: dialog.kind, e164, businessId: f.businessId || null, vapiPhoneNumberId: f.vapiPhoneNumberId || null, reason, confirm: REQUEST_WORD[dialog.kind], key: dialog.key })));
      }}>
      <div className="ao-form">
        {buy ? (
          <>
            <div className="owner-field"><label htmlFor={areaId}>Area code</label>
              <span className="ao-actions po-actions"><input id={areaId} value={f.areaCode} onChange={set("areaCode")} inputMode="numeric" maxLength={3} placeholder="415" />
                <button type="button" className="owner-secondary-button" onClick={search}>Search</button></span></div>
            {searching && <p className="op-muted" role="status">{searching}</p>}
            {found?.length > 0 && <label className="owner-field"><span>Number from the search</span>
              <select value={found.some((n) => n.e164 === f.e164) ? f.e164 : ""} onChange={set("e164")}><option value="">Choose…</option>
                {found.map((n) => <option key={n.e164} value={n.e164}>{n.e164}{n.region ? `, ${n.region}` : ""}{n.monthly ? `, ${n.monthly} ${n.currency ?? ""} a month` : ""}</option>)}</select></label>}
            {/* a request doesn't need ordering on (A4): the number can be typed when searching isn't available */}
            <label className="owner-field"><span>Or type the number, with its country code (like +15551234567)</span>
              <input value={f.e164} onChange={set("e164")} inputMode="tel" maxLength={20} placeholder="+15551234567" autoComplete="off" /></label>
            <p className="op-muted">Searching needs number ordering on. Nothing is bought until a Zella Voice owner who didn't ask approves it.</p>
            <label className="owner-field"><span>For business (optional)</span>
              <select value={f.businessId} onChange={set("businessId")}><option value="">None yet</option>
                {(options.data?.businesses ?? []).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></label>
          </>
        ) : (
          <>
            <label className="owner-field"><span>Number</span><input value={f.e164} onChange={set("e164")} placeholder="+15551234567" /></label>
            <label className="owner-field"><span>Vapi phone number id (if it is in Vapi)</span><input value={f.vapiPhoneNumberId} onChange={set("vapiPhoneNumberId")} /></label>
            <p className="op-muted">Release it from Zella Voice on Numbers first. A number still assigned to a business is refused.</p>
          </>
        )}
      </div>
    </ReasonConfirm>
  );
}

export function ProviderErrors({ manage }) {
  const [state, setState] = useState(null);
  async function load() {
    setState({ loading: true });
    try { setState({ data: await callOwnerFunction("provider_errors") }); } catch (e) { setState({ error: e.message }); }
  }
  const part = (name, p) => !p.connected ? <NotAvailable title={`${name} isn't connected yet`}>Its key isn't added on the server, so its errors can't be read.</NotAvailable>
    : <>{p.error && <ErrorNote error={`${name}: ${p.error}`} />}<DataTable rows={p.rows} error={p.error} rowKey={(r) => r.ref ?? r.at} empty={`No recent errors at ${name}.`} columns={[
      ["When", (r) => when(r.at)], ["What", (r) => r.code ?? "Unknown"], ["Detail", (r) => r.detail ?? r.number ?? "None"], ["Reference", (r) => r.ref ? <code>{r.ref}</code> : "None"]]} /></>;
  return (
    <Panel title="Provider error logs" description="Read from Telnyx and Vapi when you ask; nothing is stored. Caller numbers are shortened."
      action={manage && <button type="button" className="owner-secondary-button" onClick={load} disabled={state?.loading}>{state?.data ? "Refresh" : "Load errors"}</button>}>
      {!manage && <p className="op-muted">Reading provider errors needs telephony.manage.</p>}
      {state?.loading && <p className="op-muted">Loading…</p>}
      <ErrorNote error={state?.error} onRetry={load} />
      {state?.data?.off && <NotAvailable title="Number ordering is off">Provider errors are read only once a Zella Voice owner switches number ordering on, so no provider was asked.</NotAvailable>}
      {state?.data && !state.data.off && <>{part("Vapi", state.data.vapi)}{part("Telnyx", state.data.telnyx)}</>}
    </Panel>
  );
}
