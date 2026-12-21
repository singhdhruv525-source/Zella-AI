import { useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { ORDER_KIND as KIND, ORDER_STATUS as STATUS, orderActions, orderDoneWords, ordersBlocked, replacementFields, capReason, testLineView } from "./numberOrders";
import { DataTable, EmptyValue, ErrorNote, Facts, NotAvailable, Panel, Pill, can, useLoad, useOptions, when } from "./adminOps";
import { GuardConfirm, ReasonConfirm } from "../ui/ConfirmPopup";
import { isPlatformOwner } from "../lib/platformOwner.js";

// AI and phone > Numbers, Orders and moves: buying and releasing numbers through Telnyx and Vapi, one approved order
// at a time; and the providers' own error logs, shown on Providers (owner-provision-business providers.ts,
// sql/zella_number_orders.sql, sql/zella_number_order_approvers.sql). An admin with telephony.manage asks; the owner or
// the partner, never the one who asked, approves (AA1), and only then is the provider called. Off until both keys are set and an owner switches number orders on; the server refuses everything until
// then, whatever this page shows.

const newKey = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);

export default function ProviderOrders({ me, say = () => {}, errors = true }) {
  const data = useLoad(() => callOwnerFunction("provider_overview"), []);
  const line = useLoad(() => callOwnerFunction("test_line_get"), []);
  const [finding, setFinding] = useState(false);
  const [dialog, setDialog] = useState(null);
  const manage = can(me, "telephony.manage");
  const owner = isPlatformOwner(me);
  const o = data.data;
  const blocked = ordersBlocked(o);
  const done = (m) => { say(m); data.reload(); };
  return (
    <>
      <Panel title="Buy and release numbers" description="An admin asks, either Zella Voice owner approves, and only then is Telnyx or Vapi called. If no one decides within 48 hours, both are reminded again; nothing approves itself. Every step is in the audit log."
        action={manage && o && <span className="ao-actions">
          <button type="button" className="owner-secondary-button" disabled={Boolean(blocked)} onClick={() => setDialog({ kind: "purchase", key: newKey() })}>Buy a number</button>
          <button type="button" className="owner-secondary-button" disabled={Boolean(blocked)} onClick={() => setDialog({ kind: "release", key: newKey() })}>Release a number</button>
        </span>}>
        <ErrorNote error={data.error} onRetry={data.reload} />
        {o && (
          <>
            <Facts rows={[["Telnyx key", o.telnyx ? "Added" : "Not added"], ["Vapi key", o.vapi ? "Added" : "Not added"],
              ["Number orders", o.enabled ? "On" : "Off"], ["Bought numbers added to Vapi", o.vapiImport ? "Yes" : "No, the Vapi credential for Telnyx isn't set"]]} />
            {line.loading ? <p className="op-muted" role="status">Checking the Zella Voice test line…</p> : <TestLine view={testLineView(line.error ? null : line.data, { owner })} busy={finding}
              onFind={async () => {
                setFinding(true);
                try { await callOwnerFunction("test_line_find"); say("Found. The test line is recorded."); line.reload(); data.reload(); }
                catch (e) { say(e.message); }
                finally { setFinding(false); }
              }} />}
            {blocked && <NotAvailable title="Not connected yet" tip="Number ordering switch (number_orders_enabled)">{blocked} Until then nothing is bought, released or sent to a provider.</NotAvailable>}
            <DataTable rows={o.orders} empty="No number orders yet." columns={[
              ["Number", (r) => r.e164], ["Order", (r) => KIND[r.kind]], ["For", (r) => r.business_name ?? <EmptyValue label="No business" />],
              ["Status", (r) => <Pill tone={STATUS[r.status]?.[1]}>{STATUS[r.status]?.[0] ?? r.status}</Pill>],
              ["Asked by", (r) => <span title={r.request_reason}>{r.requested_by_email ?? "Unknown"}<br /><span className="op-muted">{r.request_reason}</span></span>],
              ["Decided", (r) => (r.decided_at ? <span title={r.decision_reason ?? ""}>{r.decided_by_email ?? "Unknown"}, {when(r.decided_at)}</span> : "Not yet")],
              ["Provider", (r) => r.error ?? (r.provider_order_id || r.provider_number_id ? [r.provider_order_id, r.vapi_phone_number_id].filter(Boolean).join(", ") : <EmptyValue label="None" />)],
              ["", (r) => { const a = orderActions(r, { you: o.you, owner, manage, blocked }); return (a.approve || a.reject || a.cancel || a.resolve) && <span className="ao-actions">
                {a.reject && <button type="button" className="owner-secondary-button" disabled={!a.approve} title={a.approve ? undefined : blocked} onClick={() => setDialog({ decide: r, approve: true })}>Approve</button>}
                {a.reject && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ decide: r, approve: false })}>Reject</button>}
                {a.cancel && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ cancel: r })}>Cancel</button>}
                {a.resolve && <button type="button" className="owner-secondary-button" onClick={() => setDialog({ resolve: r, outcome: "" })}>Record outcome</button>}
              </span>; }],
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
            const r = await callOwnerFunction("number_order_decide", { id: dialog.decide.id, approve: dialog.approve, reason, confirm: dialog.decide.e164 });
            done(dialog.approve ? orderDoneWords(r, r.order?.status === "completed" ? "Done at the provider." : "Recorded. Check the order's status.") : "Order rejected.");
          }}>
          <p>Asked by {dialog.decide.requested_by_email ?? "another admin"}: {dialog.decide.request_reason}</p>
          {dialog.approve && (dialog.decide.kind === "purchase"
            ? <p>Telnyx is asked to buy this number now, which costs money every month until it is released. It is then added to Vapi. Assign it to a business on Numbers afterwards.</p>
            : <p>The number is removed from Vapi and released at Telnyx. It can't be got back.</p>)}
        </GuardConfirm>
      )}
      {dialog?.resolve && <ResolveDialog order={dialog.resolve} onClose={() => setDialog(null)} onDone={done} />}
      {dialog?.cancel && (
        <ReasonConfirm title={`Cancel the order for ${dialog.cancel.e164}?`} icon="close" confirmLabel="Cancel the order" onClose={() => setDialog(null)}
          onConfirm={async (reason) => { await callOwnerFunction("number_order_cancel", { id: dialog.cancel.id, reason }); done("Order canceled."); }}>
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
        const r = await callOwnerFunction("number_order_resolve", { id: order.id, outcome: f.outcome, reason, numberId: f.numberId || null, vapiPhoneNumberId: f.vapiPhoneNumberId || null });
        onDone(orderDoneWords(r, "Outcome recorded."));
      }}>
      <p>{order.error ?? "The provider's answer never came back."} The order is never sent again from here.{order.kind === "purchase" && order.business_id ? " If the number was bought, this business's messaging profile is then made at Telnyx, or its numbers are put on it." : ""}</p>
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

// Zella Voice's own setup test line (owner, 14 Dec 2026): found in Vapi by its name; never a business's number.
function TestLine({ view, busy, onFind }) {
  return (
    <div className="ao-actions" style={{ alignItems: "center", margin: "var(--zella-space-3) 0" }}>
      <span><strong>Zella Voice test line</strong> <Pill tone={view.tone}>{view.word}</Pill><br /><span className="op-muted">{view.detail}</span></span>
      {view.action && <button type="button" className="owner-secondary-button" onClick={onFind} disabled={busy}>{busy ? "Finding…" : view.action}</button>}
    </div>
  );
}

export function OrderDialog({ dialog, onClose, onDone }) {
  const options = useOptions();
  const [f, setF] = useState({ e164: "", businessId: "", areaCode: "", vapiPhoneNumberId: "", replace: false, replaceReason: "" });
  const [found, setFound] = useState(null);
  const [searching, setSearching] = useState("");
  const buy = dialog.kind === "purchase";
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  async function search() {
    setSearching("Searching…");
    try { const r = await callOwnerFunction("number_search", { areaCode: f.areaCode }); setFound(r.rows); setSearching(r.rows.length ? "" : "No numbers found for that area code."); }
    catch (e) { setSearching(e.message); }
  }
  return (
    <ReasonConfirm title={buy ? "Ask to buy a number" : "Ask to release a number"} icon={buy ? "add_call" : "phone_disabled"} word={buy ? "BUY" : "RELEASE"} danger={!buy}
      confirmLabel="Send for approval" onClose={onClose}
      onConfirm={async (reason) => {
        const e164 = f.e164.replace(/[\s()-]/g, "");
        if (!/^\+[1-9]\d{7,14}$/.test(e164)) throw new Error(buy ? "Search and choose a number first." : "Enter the number with its country code, like +15551234567.");
        // a replacement of the business's own number carries its reason (owner, 15 Dec 2026)
        const replacing = replacementFields(f, buy);
        await callOwnerFunction("number_order_request", { kind: dialog.kind, e164, businessId: f.businessId || null, vapiPhoneNumberId: f.vapiPhoneNumberId || null, reason, confirm: buy ? "BUY" : "RELEASE", key: dialog.key, ...replacing });
        onDone("Sent. Either Zella Voice owner approves it before anything is bought or released.");
      }}>
      <div className="ao-form">
        {buy ? (
          <>
            <label className="owner-field"><span>Area code</span>
              <span className="ao-actions"><input value={f.areaCode} onChange={set("areaCode")} inputMode="numeric" maxLength={3} placeholder="415" />
                <button type="button" className="owner-secondary-button" onClick={search}>Search</button></span></label>
            {searching && <p className="op-muted" role="status">{searching}</p>}
            {found?.length > 0 && <label className="owner-field"><span>Number</span>
              <select value={f.e164} onChange={set("e164")}><option value="">Choose…</option>
                {found.map((n) => <option key={n.e164} value={n.e164}>{n.e164}{n.region ? `, ${n.region}` : ""}{n.monthly ? `, ${n.monthly} ${n.currency ?? ""} a month` : ""}</option>)}</select></label>}
            <label className="owner-field"><span>For business (optional)</span>
              <select value={f.businessId} onChange={set("businessId")}><option value="">None yet</option>
                {(options.data?.businesses ?? []).map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}</select></label>
            {/* a business that already has its own number gets another main number only as a replacement, with the reason
                (owner, 15 Dec 2026); an extra number is ordered with the extra phone number add-on */}
            {buy && f.businessId && (
              <>
                <label className="owner-field"><span><input type="checkbox" checked={f.replace} onChange={(e) => setF({ ...f, replace: e.target.checked })} /> Replace this business's number</span></label>
                {f.replace && <label className="owner-field"><span>Why it is replaced</span><textarea value={f.replaceReason} onChange={(e) => setF({ ...f, replaceReason: capReason(e.target.value) })} rows={2} placeholder="For example: the old number gets spam calls" /></label>}
              </>
            )}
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
      ["When", (r) => when(r.at)], ["What", (r) => r.code ?? "Unknown"], ["Detail", (r) => r.detail ?? r.number ?? <EmptyValue label="None" />], ["Reference", (r) => r.ref ? <code>{r.ref}</code> : <EmptyValue label="None" />]]} /></>;
  return (
    <Panel title="Provider error logs" description="Read from Telnyx and Vapi when you ask; nothing is stored. Caller numbers are shortened."
      action={manage && <button type="button" className="owner-secondary-button" onClick={load} disabled={state?.loading}>{state?.data ? "Refresh" : "Load errors"}</button>}>
      {!manage && <p className="op-muted">Reading provider errors needs telephony.manage.</p>}
      {state?.loading && <p className="op-muted">Loading…</p>}
      <ErrorNote error={state?.error} onRetry={load} />
      {state?.data?.off && <NotAvailable title="Number orders are switched off">Provider errors are read only once a Zella Voice owner switches number orders on, so no provider was asked.</NotAvailable>}
      {state?.data && !state.data.off && <>{part("Vapi", state.data.vapi)}{part("Telnyx", state.data.telnyx)}</>}
    </Panel>
  );
}
