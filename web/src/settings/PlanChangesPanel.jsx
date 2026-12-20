// Settings, Billing, Plan changes (owner decisions, 13 Dec 2026): the owner picks Core, Nova or Apex; an upgrade shows
// the payment provider's own prorated amount and "Pay $X and upgrade, charged to your saved card"; a smaller plan
// starts at the end of the billing period and can be cancelled before then. Everyone else sees the plans with
// "Only the owner can change the plan". Custom is "Talk to Zella Voice". Every price, amount, date and right comes from
// the database (zella_owner_plan_options and the owner's plan change functions, sql/zella_owner_plan_change.sql);
// this page only asks and says the answer (NN-6, UX-2, UX-3). Replaces the old "Request this plan" support ticket.
import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { Banner, Card, Confirm, Facts, LoadState, Pill, useAsync } from "./SettingsKit";
import { NO_SUBSCRIPTION, ONLY_OWNER, PAYMENTS_OFF_WORDS, openChangeView, planCards, refusedWords, switchConfirmView } from "../lib/planChange.js";

async function call(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(refusedWords(error));
  return data;
}

export default function PlanChangesPanel({ w, onGo }) {
  const state = useAsync(() => call("zella_owner_plan_options", { p_business_id: w.id }), [w.id]);
  return <LoadState state={state}>{(o) => <PlanChanges w={w} o={o} reload={state.reload} onGo={onGo} />}</LoadState>;
}

function PlanChanges({ w, o, reload, onGo }) {
  const [ask, setAsk] = useState(null);     // the card whose confirm is open
  const [done, setDone] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const zone = w.timezone ?? null;
  const cards = planCards(o);
  const open = openChangeView(o.open, zone);

  // while the payment provider works out the amount (or takes the payment), look again every few seconds, a while only
  const waiting = o.open && (o.open.status === "preparing" || o.open.status === "confirmed");
  useEffect(() => {
    if (!waiting) return undefined;
    let n = 0;
    const t = setInterval(() => { n += 1; if (n > 20) clearInterval(t); else reload(); }, 4000);
    return () => clearInterval(t);
  }, [waiting, reload]);

  async function act(fn, args, success) {
    setBusy(true); setError(""); setDone("");
    try {
      const r = await call(fn, args);
      if (r?.dry_run) setDone(PAYMENTS_OFF_WORDS); else if (success) setDone(success);
      reload();
      return r;
    } catch (err) { setError(err.message); return false; } finally { setBusy(false); }
  }

  return (
    <>
      <Banner tone="success">{done}</Banner>
      <Banner tone="error">{error}</Banner>
      {!o.payments_live && <Banner>Payments aren&apos;t switched on yet. A change you choose is recorded as a test and nothing is charged.</Banner>}
      {open && o.can_change && (
        <Card title={open.title} sub={open.text}>
          {open.rows && <Facts rows={open.rows} />}
          {open.note && <p className="zs-muted">{open.note}</p>}
          {open.bankText && <Banner tone="warn">{open.bankText} <button type="button" className="zs-link" onClick={() => onGo?.("settings/billing/invoices")}>Open Invoices and payments</button></Banner>}
          {o.auto_pay_on === false && open.payLabel && <Banner tone="warn">Automatic payment is off. Turn it on in Invoices and payments to pay with your saved card.</Banner>}
          <div className="zs-actions">
            {open.canCancel && <button type="button" className="zs-btn" disabled={busy}
              onClick={() => act("zella_owner_plan_change_cancel", { p_business_id: w.id, p_change_id: o.open.change_id }, o.open.status === "scheduled" ? "Asked the payment provider to cancel the switch. Your plan stays as it is." : "Cancelled. Nothing was charged.")}>{open.cancelLabel}</button>}
            {open.refresh && <button type="button" className="zs-btn primary" disabled={busy}
              onClick={() => act("zella_owner_plan_change_refresh", { p_business_id: w.id, p_change_id: o.open.change_id }, "")}>Get the new amount</button>}
            {open.payLabel && <button type="button" className="zs-btn primary" disabled={busy || o.auto_pay_on === false}
              onClick={() => act("zella_owner_plan_change_pay", { p_business_id: w.id, p_change_id: o.open.change_id, p_amount_minor: open.amountMinor }, "Payment started. It is charged to your saved card; your plan changes as soon as it goes through.")}>
              {busy ? "Working" : `${open.payLabel}, charged to your saved card`}</button>}
          </div>
        </Card>
      )}
      <Card title="Plans" sub="Every plan has the AI receptionist and the full CRM. They differ by included usage, locations and support.">
        {!o.can_change && <Banner>{ONLY_OWNER}</Banner>}
        {o.can_change && o.change_available === false && <Banner>{NO_SUBSCRIPTION}</Banner>}
        <div className="zs-grid">
          {cards.map((c) => (
            <section key={c.tier} className="zs-card" aria-label={c.name}>
              <div className="zs-card-body">
                <h3>{c.name} {c.current && <Pill tone="accent">Your plan</Pill>}</h3>
                {c.price && <p><b>{c.price}</b></p>}
                <p className="zs-muted">{c.facts}</p>
                {c.action && c.action.kind === "talk" && <button type="button" className="zs-btn" onClick={() => onGo?.("settings/help/tickets")}>{c.action.label}</button>}
                {c.action && c.action.kind !== "talk" && (
                  <button type="button" className={`zs-btn ${c.action.kind === "upgrade" ? "primary" : ""}`} disabled={c.action.disabled || busy}
                    title={c.action.why} onClick={() => setAsk(c)}>{c.action.label}</button>
                )}
              </div>
            </section>
          ))}
        </div>
      </Card>
      {ask && ask.action.kind === "upgrade" && (
        <Confirm title={`Upgrade to ${ask.name}?`} confirmLabel="See the amount due now" onClose={() => setAsk(null)}
          onConfirm={async () => { await act("zella_owner_plan_change_start", { p_business_id: w.id, p_tier: ask.tier }, ""); }}>
          The payment provider works out what you pay now for the rest of this billing period. You see the exact amount before anything is charged.
        </Confirm>
      )}
      {ask && ask.action.kind === "switch" && (() => {
        const v = switchConfirmView(ask, o, zone);
        return (
          <Confirm title={v.title} confirmLabel={v.confirmLabel} onClose={() => setAsk(null)}
            onConfirm={async () => { await act("zella_owner_plan_change_start", { p_business_id: w.id, p_tier: ask.tier }, `Switch asked for. You keep your plan until then; nothing is due now.`); }}>
            <p>{v.sub}</p><Facts rows={v.rows} /><p className="zs-muted">{v.note}</p>
          </Confirm>
        );
      })()}
    </>
  );
}
