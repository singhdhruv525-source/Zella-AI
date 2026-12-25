import { useEffect, useRef, useState } from "react";
import { supabase } from "../supabase";
import PaymentsPanel from "../billing/PaymentsPanel";
import { loadPaymentStop } from "../paymentStop";
import { getBillingApi } from "../billing/billingApi";
import { payPageAddress } from "../billing/payRedirect.js";
import "../onboarding/onboarding.css";
import { friendly } from "../BusinessShared";
import { Banner, Card, Confirm, Facts, Field, LoadState, Pill, SaveBar, Table, useAsync, useForm } from "./SettingsKit";
import "../billing.css";
import { autoReloadCapCheck, autoReloadCapRead, autoReloadChoices } from "./autoReload";
import { SPEND_CAP_WARNING, spendCapCheck, spendCapNeedsConfirm, spendCapInput, spendCapSaved, spendCapSettable, spendCapView } from "./spendCap";
import { formatInstant, screenZone } from "../lib/time.js";
import { EMPTY } from "../lib/format.js";
import { tierLabel } from "../lib/tiers.js";
import { PACK_LIFETIME, PAYMENTS_OFF, documentTitle, invoiceDocuments, newMonthlyTotal, ownerLineView, refusalWords, usdCents, zonedText } from "../lib/extraLines.js";
import { INVOICE_STATUS } from "../admin/billingRecords";

// Billing & Subscription for the business owner (REQ-BIL-05). Everything comes from zella_billing_overview, which the
// database answers only for the owner (and billing admins): staff and other businesses are refused there, not here.
// Nothing on these pages charges money: buying packs, invoices and the payment method arrive with online payments.

const RES = { minutes: ["Minutes", "AI call minutes"], texts: ["Texts", "texts"], emails: ["Emails", "emails"] };
const KIND = { rollover: "Rolled over", plan: "Plan", pack: "Pack", buffer: "Reminder buffer" };
const money = (cents) => (cents == null ? "None" : `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`);
const num = (n) => (n == null ? "None" : Number(n).toLocaleString("en-US", { maximumFractionDigits: 1 }));
// ["English", "Spanish", "French"] -> "English, Spanish and French"
const andList = (items) => (items.length > 1 ? `${items.slice(0, -1).join(", ")} and ${items[items.length - 1]}` : items.join(""));
const LANG = { en: "English", es: "Spanish" };

async function overview(businessId) {
  const { data, error } = await supabase.rpc("zella_billing_overview", { p_business_id: businessId });
  if (error) throw error;
  return data;
}

function ownerOnly(err) {
  return /NOT_ALLOWED/.test(err?.message ?? String(err));
}

export function useBillingOverview(w) {
  return useAsync(() => overview(w.id).catch((err) => { if (ownerOnly(err)) return { notOwner: true }; throw new Error(friendly(err)); }), [w.id]);
}

function NotOwner() {
  return <Card title="Billing is for the business owner" sub="Only the owner can see the plan, prices and usage balances. Ask them, or contact Zella Voice support." />;
}

// the business's date (the screen's zone while a business is open), as its billing emails say it (F3, F14)
const day = (iso) => (iso ? formatInstant(iso, screenZone(), { style: "date" }) : "None");

function Meter({ used, included, over }) {
  const pct = included > 0 ? Math.min(100, Math.round((used / included) * 100)) : 0;
  const tone = used >= included && included > 0 ? "danger" : pct >= 80 ? "warning" : "ok";
  return (
    <div className={`zs-meter ${tone}`} role="meter" aria-valuemin={0} aria-valuemax={included || 0} aria-valuenow={Math.min(used, included || 0)}
      aria-label={`${num(used)} of ${num(included)} used${over > 0 ? `, ${num(over)} over` : ""}`}>
      <span style={{ width: `${pct}%` }} />
    </div>
  );
}

function UsageTile({ resource, u }) {
  const [label, unit] = RES[resource];
  if (!u?.configured) {
    return <div className="bp-tile"><div className="bp-tile-top">{label}</div><div className="bp-tile-note">Starts with your first billing period.</div></div>;
  }
  const used = Number(u.used), inc = Number(u.included), over = Number(u.over);
  const out = used >= inc && inc > 0;
  return (
    <div className="bp-tile">
      <div className="bp-tile-top"><span>{label}</span>
        {out ? <Pill tone="danger">Used up</Pill> : u.percent_used >= 80 ? <Pill tone="warning">Over 80%</Pill> : <Pill tone="success">{num(u.percent_used)}% used</Pill>}</div>
      <div className="bp-tile-value">{num(used)} <small>/ {num(inc)}</small></div>
      <Meter used={used} included={inc} over={over} />
      <div className="bp-tile-note">
        {num(u.remaining)} {unit} left{Number(u.buffer) > 0 ? `, reminder buffer ${num(u.buffer_remaining)} of ${num(u.buffer)}` : ""}{over > 0 ? `, ${num(over)} over` : ""}
      </div>
    </div>
  );
}

// Settings > Billing and subscription > Current plan
export function BillingPlanPanel({ w }) {
  const state = useBillingOverview(w);
  const extras = useOwnerExtras(w);
  return (
    <LoadState state={state}>{(o) => {
      if (o.notOwner) return <NotOwner />;
      if (!o.plan) return <Card title="Your plan" sub="Your plan hasn't been set up yet. The Zella Voice team sets it with you before your first payment." />;
      const p = o.plan, s = o.subscription, period = o.period;
      const status = !s ? ["", "Not started"] : s.status === "trial" ? ["accent", `Free trial until ${day(s.trial_end_at)}`]
        : s.status === "active" ? ["success", "Active"] : ["warning", (s.status.charAt(0).toUpperCase() + s.status.slice(1)).replace(/_/g, " ")];
      return (
        <>
          <ConfirmCharges w={w} extras={extras} o={o} />
          <section className="zs-card"><div className="zs-card-body bp-pad">
            <div className="bp-hero">
              <div>
                <div className="bp-hero-name"><h3>{tierLabel(p.tier) || "Your"} plan</h3><Pill tone={status[0]}>{status[1]}</Pill></div>
                <div className="bp-price" style={{ marginTop: 6 }}><strong>{money(p.price_cents)}</strong><span>{p.billing_interval === "yearly" ? "per year" : "per month"}, USD</span></div>
                {p.setup_fee_cents > 0 && <p className="bp-sub">One time setup fee {money(p.setup_fee_cents)}</p>}
              </div>
              {s?.current_period_end && s.status !== "trial" && <div style={{ textAlign: "right" }}><p className="bp-muted">Current period ends</p><strong>{day(s.current_period_end)}</strong></div>}
            </div>
            <div className="bp-chips">
              <span className="bp-chip">{p.minutes == null ? "AI minutes not set" : `${num(p.minutes)} AI minutes a month`}</span>
              <span className="bp-chip">{p.texts == null ? "Texts not set" : `${num(p.texts)} texts / month`}</span>
              <span className="bp-chip">{p.emails == null ? "Emails not set" : `${num(p.emails)} emails / month`}</span>
              <span className="bp-chip">{p.team_seats} {p.team_seats === 1 ? "user" : "users"}</span>
              <span className="bp-chip">{p.phone_numbers} phone {p.phone_numbers === 1 ? "number" : "numbers"}</span>
              <span className="bp-chip">{andList(p.languages.map((l) => LANG[l] ?? l))}</span>
              {p.overage_cents_per_minute != null && <span className="bp-chip">Pay as you go: {money(p.overage_cents_per_minute)} / extra minute</span>}
            </div>
            <ExtrasOnPlan extras={extras.data} w={w} />
          </div></section>
          <section className="zs-card">
            <div className="zs-card-head bp-pad-head"><div><h3>This month</h3>
              <p>{period ? `${day(period.from)} to ${day(period.to)}, ${period.days_left} ${period.days_left === 1 ? "day" : "days"} left${period.trial ? ", trial allowance" : ""}` : "Your first billing period hasn't started."}</p></div></div>
            <div className="zs-card-body bp-pad">
            <div className="bp-tiles">{["minutes", "texts", "emails"].map((r) => <UsageTile key={r} resource={r} u={o.usage?.[r]} />)}</div>
            <p className="zs-muted" style={{ margin: "14px 0 0" }}>We tell you at 80% and 100%. A call in progress is never cut. For now, nothing is stopped at 100%: texts and emails keep sending and anything over your allowance is recorded. When limits are switched on, routine texts and emails will pause at 100% while appointment confirmations and reminders keep a small 5% buffer.</p>
            </div>
          </section>
          <ExtrasCard w={w} extras={extras} />
          <DocumentsCard w={w} extras={extras.data} />
        </>
      );
    }}</LoadState>
  );
}

// Settings > Billing and subscription > Invoices and payments (owner, 27 Nov 2026: "auto charge plus Pay now"): the
// renewal line with the saved card, Update card, open invoices with Pay now and buying packs, all through the glass
// checkout (web/src/billing/PaymentsPanel.jsx). Owner only, enforced by the database and billing-api.
// A payment page is opened as a full page load, so it arrives with its own ENFORCING Content Security Policy (web/public/
// _headers; owner decision, 27 Nov 2026: a go live gate for Stripe's card fields in our pages). The preview keeps the
// address's stand in scenario.
// The workspace goes with it (?business=, payRedirect.js), so the page opens in the same business for an owner of several (review).
function openPayPage(path, businessId) {
  window.location.assign(payPageAddress(path, businessId, window.location.search));
}

export function PaymentsSettingsPanel({ w }) {
  const [api, setApi] = useState(null);
  useEffect(() => { let alive = true; getBillingApi().then((a) => { if (alive) setApi(a); }); return () => { alive = false; }; }, []);
  const [cardReturned] = useState(() => new URLSearchParams(window.location.search).get("card") === "updated");   // read once: the panel tidies the address
  const base = window.location.pathname.startsWith("/app/preview") ? "/app/preview" : "/app";
  if (!api) return <Card title="Invoices and payments" sub="Loading…" />;
  // the server's payment stop (zella_payment_stop_state, #683): the one answer to "is service paused?" (NN-6)
  return <PaymentsPanel api={api} businessId={w.id} cardReturned={cardReturned} loadStop={() => loadPaymentStop(supabase, w.id)}
    onOpenInvoice={(id) => openPayPage(`${base}/settings/billing/pay/${encodeURIComponent(id)}`, w.id)}
    onOpenPack={(code) => openPayPage(`${base}/settings/billing/pack/${encodeURIComponent(code)}`, w.id)} />;
}

// Settings > Billing and subscription > Balances and packs
export function BillingBalancesPanel({ w }) {
  const state = useBillingOverview(w);
  return (
    <LoadState state={state}>{(o) => {
      if (o.notOwner) return <NotOwner />;
      return (
        <>
          <Card title="What you have this month" sub="Used in this order: rolled over minutes, your plan, then packs (oldest first).">
            <Table rows={o.balances} rowKey={(b) => `${b.resource}-${b.kind}-${b.pack ?? ""}-${b.expires_at}`} empty="No balances yet: your first billing period hasn't started."
              columns={[["What", (b) => `${RES[b.resource][0]}: ${KIND[b.kind]}${b.pack ? ` (${b.pack.replace("_", " ")})` : ""}`],
                ["Included", (b) => num(b.granted)], ["Used", (b) => num(b.used)], ["Left", (b) => num(b.remaining)], ["Expires", (b) => day(b.expires_at)]]} />
          </Card>
          <Card title="How rollover works">
            <Facts rows={[["Minutes", "Unused minutes roll over for one month, up to 20% of your plan's minutes, then expire"],
              ["Texts and emails", "Don't roll over; they refresh every month"],
              ["Yearly plans", "Charged once a year; minutes, texts and emails still refresh every month"]]} />
          </Card>
          <Card title="Add on packs" sub={PACK_LIFETIME}>
            <Table rows={o.packs} rowKey={(p) => p.code} columns={[["Pack", (p) => `${num(p.quantity)} ${RES[p.resource][1]}`], ["Price", (p) => money(p.price_cents)],
              ["Rolls over if unused", (p) => (p.rollover_if_unused > 0 ? `up to ${num(p.rollover_if_unused)} minutes` : "No")]]} />
            <Banner>Buy a pack in Billing and subscription, Invoices and payments. It's charged to your saved card.</Banner>
          </Card>
        </>
      );
    }}</LoadState>
  );
}

// Settings > Billing and subscription > Auto-reload (owner only; stored, not active until payments)
export function AutoReloadPanel({ w }) {
  const state = useBillingOverview(w);
  return (
    <LoadState state={state}>{(o) => (o.notOwner ? <NotOwner /> : <AutoReloadForms w={w} o={o} reload={state.reload} />)}</LoadState>
  );
}

// The monthly spend cap (sql/zella_auto_reload_cap_max.sql, D-106; the owner sets it since D-277,
// sql/zella_spend_cap_owner.sql). Before that update the read doesn't exist: the form then adds no rule of its own,
// and the database keeps its earlier check.
function useCapMax(w) {
  return useAsync(() => supabase.rpc("zella_auto_reload_cap_max", { p_business_id: w.id }).then(({ data, error }) => {
    if (error) { if (/does not exist|schema cache|Could not find the|PGRST202/i.test(String(error.message ?? ""))) return { missing: true }; throw new Error(friendly(error)); }
    return data;
  }), [w.id]);
}

function AutoReloadForms({ w, o, reload }) {
  const capMax = useCapMax(w);
  return ["minutes", "texts", "emails"].map((r) => {
    const { packs, current } = autoReloadChoices(o, r);
    if (!packs.length) return <Card key={r} title={`Auto reload: ${RES[r][0].toLowerCase()}`} sub={`No packs of ${RES[r][1]} are on offer right now, so there is nothing to reload with. Ask Zella Voice support.`} />;
    return <AutoReloadForm key={r} w={w} resource={r} packs={packs} current={current} capMax={capMax} onSaved={reload} />;
  });
}

function AutoReloadForm({ w, resource, packs, current, capMax, onSaved }) {
  const form = useForm({ enabled: current?.enabled ?? false, threshold: String(current?.threshold ?? (resource === "minutes" ? 10 : resource === "texts" ? 50 : 500)),
    pack: current?.pack ?? packs[0]?.code ?? "", cap: current ? String(current.monthly_cap_cents / 100) : String((packs[0]?.price_cents ?? 0) / 100 * 2) });
  const v = form.values;
  const pack = packs.find((p) => p.code === v.pack);
  const capCents = Math.round(Number(v.cap) * 100);
  const threshold = Number(v.threshold);
  // the spend cap (D-277); a failed read is said, never shown as "no limit" (UX-1)
  const cap = autoReloadCapCheck(capCents, pack?.price_cents ?? 0, capMax.data, current?.monthly_cap_cents ?? null);
  const capRead = autoReloadCapRead(capMax);
  const capProblem = capRead.problem || cap.problem;
  const problem = !(Number.isInteger(threshold) && threshold >= 0) ? "Enter a whole number, 0 or more" : capProblem;
  const save = () => form.save(async (x) => {
    const { error: e } = await supabase.rpc("zella_auto_reload_save", { p_business_id: w.id, p_resource: resource, p_enabled: x.enabled,
      p_threshold: Number(x.threshold), p_pack_code: x.pack, p_monthly_cap_cents: Math.round(Number(x.cap) * 100) });
    if (e) throw new Error(friendly(e));   // plain words in the save bar, never the server's code (UX-10)
    onSaved?.();
  }, "Saved. Automatic reloads start once online payments are switched on.");
  return (
    <Card title={`Auto reload: ${RES[resource][0].toLowerCase()}`} sub="Off unless you switch it on. A reload never goes over your monthly limit.">
      <div className="zs-grid">
        <label className="zs-check full"><input type="checkbox" checked={v.enabled} onChange={(e) => form.set("enabled")(e.target.checked)} /><span>Buy a pack automatically when I'm running low</span></label>
        <Field label={`When ${RES[resource][1]} left reach`} error={problem.startsWith("Enter") ? problem : ""}><input inputMode="numeric" value={v.threshold} onChange={form.set("threshold")} /></Field>
        <Field label="Buy this pack"><select value={v.pack} onChange={form.set("pack")}>{packs.map((p) => <option key={p.code} value={p.code}>{num(p.quantity)} for {money(p.price_cents)}</option>)}</select></Field>
        <Field label="Monthly limit (USD)" hint={cap.hint} error={problem.startsWith("Enter") || problem === capRead.problem ? "" : problem}><input inputMode="decimal" value={v.cap} onChange={form.set("cap")} /></Field>
      </div>
      {capRead.problem && <Banner tone={capRead.retry ? "error" : ""}>{capRead.problem} {capRead.retry && <button type="button" className="zs-link" onClick={capMax.reload}>Try again</button>}</Banner>}
      <Banner tone="warn">{cap.savedAbove}</Banner>
      <Banner>This saves your preference only. Nothing is bought automatically until online payments are switched on.</Banner>
      <SaveBar form={form} disabled={Boolean(problem)} onSave={save} />
    </Card>
  );
}

// Settings > Billing and subscription > Spend cap (owner decision D-277, 9 Dec 2026): the business owner raises or
// lowers their own monthly spend cap, with no maximum; it starts at the plan's default. zella_auto_reload_cap_max
// answers only the business's active owner, so admins, managers, staff and viewers see the owner-only card and no
// amount (TEN-9); zella_owner_spend_cap_set refuses them too. Raising it shows the owner's warning and asks first.
export function SpendCapPanel({ w }) {
  const [done, setDone] = useState("");   // kept here, above the form
  const state = useAsync(() => supabase.rpc("zella_auto_reload_cap_max", { p_business_id: w.id }).then(({ data, error }) => {
    if (error) { if (ownerOnly(error)) return { notOwner: true }; if (missingFn(error)) return { missing: true }; throw new Error(friendly(error)); }
    return data;
  }), [w.id]);
  return (
    <LoadState state={state}>{(m) => (m.notOwner ? <NotOwner />
      : m.missing || !spendCapSettable(m) ? <Card title="Monthly spend cap" sub="Changing your spend cap isn't available on this workspace yet. Ask Zella Voice support." />
        : <>
          {done && <Banner tone="success">{done}</Banner>}
          {/* not remounted when the saved cap comes back: what the owner typed while saving is kept (useForm) */}
          <SpendCapForm key={w.id} w={w} max={m} onEdit={() => setDone("")} onSaved={(text) => { setDone(text); state.reload(); }} />
        </>)}</LoadState>
  );
}

function SpendCapForm({ w, max, onEdit, onSaved }) {
  const view = spendCapView(max);
  const form = useForm({ cap: spendCapInput(view.cents) });
  const [confirm, setConfirm] = useState(false);
  const check = spendCapCheck(form.values.cap, max);
  const save = () => form.save(async () => {
    const { data, error: e } = await supabase.rpc("zella_owner_spend_cap_set", { p_business_id: w.id, p_cap_cents: check.cents });
    // plain words in the save bar, never the server's code (UX-10); before the database update, it says so
    if (e) throw new Error(missingFn(e) ? "Changing your spend cap isn't available on this workspace yet. Nothing changed." : friendly(e));
    onSaved?.(spendCapSaved(data));
    return { cap: spendCapInput(spendCapView(data).cents ?? check.cents) };
  }, "Saved.");
  // raising asks first, decided on the cap read again now: another tab may have lowered it since this page loaded.
  // One at a time: while that read is pending the amount can't be edited and Save starts nothing more, so an earlier
  // choice never reaches the setter after a newer one (CodeAnt on #758).
  const deciding = useRef(false);
  const [checking, setChecking] = useState(false);
  const capNow = useRef(form.values.cap);
  useEffect(() => { capNow.current = form.values.cap; });
  const decide = async () => {
    if (deciding.current) return;
    deciding.current = true;
    setChecking(true);
    const asked = form.values.cap;
    try {
      const { data, error } = await supabase.rpc("zella_auto_reload_cap_max", { p_business_id: w.id });
      setChecking(false);
      if (capNow.current !== asked) return;   // changed (Cancel) while reading: save nothing
      if (spendCapNeedsConfirm(form.values.cap, data, Boolean(error) || !spendCapSettable(data))) setConfirm(true); else await save();
    } finally {
      setChecking(false);
      deciding.current = false;
    }
  };
  return (
    <Card title="Monthly spend cap" sub="The most your automatic pack reloads can add to your bill in a month, above your plan. Pay as you go keeps its own monthly limit, in AI usage protection. Fixed add-on fees don't count.">
      <Facts rows={[["Your cap now", view.amount], ["Set by", view.setBy], ["Your plan's default", view.planDefault]]} />
      <div className="zs-grid">
        <Field label="New monthly spend cap (USD)" hint="Any amount, $0 or more. There's no maximum." error={form.values.cap === "" ? "" : check.problem}>
          <input inputMode="decimal" value={form.values.cap} disabled={checking} onChange={(e) => { onEdit?.(); form.set("cap")(e); }} />
        </Field>
      </div>
      {check.raising && <Banner tone="warn">{SPEND_CAP_WARNING}</Banner>}
      {!check.raising && check.cents != null && view.cents != null && check.cents < view.cents && <Banner>Auto reload limits above the new cap come down to it. A cap of $0 turns auto reload off.</Banner>}
      <Banner>Nothing is bought or charged automatically until online payments are switched on.</Banner>
      <SaveBar form={form} disabled={check.cents == null || checking} onSave={decide} label="Save spend cap" />
      {confirm && <Confirm title="Raise your monthly spend cap?" confirmLabel="Raise cap" onClose={() => setConfirm(false)} onConfirm={save}>
        {SPEND_CAP_WARNING} Your new cap: {money(check.cents)} a month.
      </Confirm>}
    </Card>
  );
}

// ---------- Paid extra locations and numbers (owner decisions AA3, AA24; docs/PAYMENTS_ARCHITECTURE.md §6.6a) ----------
// Everything comes from zella_owner_extra_lines, which the database answers only to the business's active owner. The
// owner confirms Stripe's exact amount, pays again, gets a new amount or doesn't add it; the database checks each again.

const missingFn = (err) => /does not exist|schema cache|Could not find the|PGRST202/i.test(String(err?.message ?? err ?? ""));

async function ownerRpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw error;
  return data;
}

// the server's refusal in words, saying nothing changed (UX-10)
const refused = (err) => refusalWords(err?.message) ?? `${friendly(err)} Nothing changed.`;

function useOwnerExtras(w) {
  // not built on this database yet: said as unavailable, never shown as an empty list
  return useAsync(() => ownerRpc("zella_owner_extra_lines", { p_business_id: w.id }).catch((err) => {
    if (missingFn(err)) return { missing: true };
    if (ownerOnly(err)) return { notOwner: true, items: [] };
    throw new Error(friendly(err));
  }), [w.id]);
}

const extrasCtx = (x, w) => ({ zone: x?.time_zone ?? w?.timezone ?? null, paymentsLive: x?.payments_live, planMinor: x?.plan_monthly_minor, extrasMinor: x?.extras_monthly_minor });
const views = (x, w) => (Array.isArray(x?.items) ? x.items.map((it) => ({ it, v: ownerLineView(it, extrasCtx(x, w)) })) : []);

// A line needing the owner's next step (pay again, finish with the bank, get a new amount) gets its own card, so the
// action is never hidden in a table's sideways scroll on a phone.
const needsOwner = (v) => !v.confirm && (v.actions.retry || Boolean(v.actions.payUrl) || v.actions.refresh);

// One card per charge waiting for the owner, at the top of Current plan (E10's words for a confirmation).
function ConfirmCharges({ w, extras, o }) {
  const list = views(extras.data, w);
  return <>
    {list.filter(({ v }) => v.confirm).map(({ v }) => <ConfirmCharge key={v.id} w={w} v={v} zone={extrasCtx(extras.data, w).zone} o={o} onDone={extras.reload} />)}
    {list.filter(({ v }) => needsOwner(v)).map(({ it, v }) => <ActionCharge key={v.id} w={w} it={it} v={v} onDone={extras.reload} />)}
  </>;
}

function ActionCharge({ w, it, v, onDone }) {
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState({ tone: "", text: "" });
  const [ask, setAsk] = useState(false);
  async function act(kind) {
    if (busy) return;
    setBusy(kind); setMsg({ tone: "", text: "" });
    try {
      await ownerRpc(kind === "retry" ? "zella_owner_extra_line_retry" : "zella_owner_extra_line_refresh", { p_business_id: w.id, p_line_id: v.id });
      setMsg({ tone: "success", text: kind === "retry" ? "Sent. We'll add it when the payment goes through." : "Asked for a new amount. It appears here to confirm." });
      onDone?.();
    } catch (err) { setMsg({ tone: "error", text: refused(err) }); }
    finally { setBusy(""); }
  }
  async function cancel() {
    try { await ownerRpc("zella_owner_extra_line_cancel", { p_business_id: w.id, p_line_id: v.id }); }
    catch (err) { throw new Error(refused(err)); }
    onDone?.();
  }
  return (
    <Card title={v.label} sub={v.next}>
      <Facts rows={[["For", v.what], it.amount_today_minor != null ? ["Charged today", `${v.amountToday} for the rest of this billing period`] : null,
        ["Then", v.monthly], ["Last day to pay", v.payBy]]} />
      <Banner tone={msg.tone}>{msg.text}</Banner>
      <div className="zs-savebar">
        {v.actions.cancel && <button type="button" className="zs-btn" onClick={() => setAsk(true)} disabled={Boolean(busy)}>Don&apos;t add it</button>}
        {v.actions.refresh && <button type="button" className="zs-btn primary" disabled={Boolean(busy)} onClick={() => act("refresh")}>{busy === "refresh" ? "Asking…" : "Get a new amount"}</button>}
        {v.actions.retry && <button type="button" className={`zs-btn${v.actions.payUrl ? "" : " primary"}`} disabled={Boolean(busy)} onClick={() => act("retry")}>{busy === "retry" ? "Sending…" : "Pay again"}</button>}
        {v.actions.payUrl && <a className="zs-btn primary" href={v.actions.payUrl} target="_blank" rel="noreferrer">Finish with your bank</a>}
      </div>
      {ask && <Confirm title={`Don't add ${v.what}?`} confirmLabel="Don't add it" onClose={() => setAsk(false)} onConfirm={cancel}>
        Nothing is added and nothing is charged. You can ask for it again at any time.
      </Confirm>}
    </Card>
  );
}

function ConfirmCharge({ w, v, zone, o, onDone }) {
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState({ tone: "", text: "" });
  const [ask, setAsk] = useState(false);
  const periodEnd = zonedText(o?.subscription?.current_period_end, zone);
  // the business owner's own card, brand and last 4 only (zella_owner_billing_card): "Visa ending 4242" or "No card on file"
  const cardState = useAsync(() => ownerRpc("zella_owner_billing_card", { p_business_id: w.id }), [w.id]);
  const card = cardState.data?.words ?? (cardState.loading ? "Loading…" : "Not available");
  async function confirm() {
    if (busy) return;
    setBusy(true); setMsg({ tone: "", text: "" });
    try {
      // the quote shown here (R3): a changed amount is refused (QUOTE_CHANGED) and nothing is charged
      await ownerRpc("zella_owner_extra_line_confirm", { p_business_id: w.id, p_line_id: v.id, p_quote: v.quoteId });
      setMsg({ tone: "success", text: "Confirmed. We'll add it when the payment goes through." });
      onDone?.();
    } catch (err) { setMsg({ tone: "error", text: refused(err) }); }
    finally { setBusy(false); }
  }
  async function cancel() {
    try { await ownerRpc("zella_owner_extra_line_cancel", { p_business_id: w.id, p_line_id: v.id }); }
    catch (err) { throw new Error(refused(err)); }
    onDone?.();
  }
  return (
    <Card title="Please confirm a charge" sub={`${v.what} was approved by a person at Zella Voice. To add it, confirm the charge. Nothing is charged until you confirm.`}>
      <Facts rows={[["For", v.what], ["Charged today", `${v.amountToday} for the rest of this billing period${periodEnd ? `, to ${periodEnd}` : ""}`],
        ["Then", v.monthly], ["New monthly total", v.newTotal], ["Charged to", card], ["Confirm by", v.confirmBy], ["Last day to pay", v.payBy]]} />
      <p className="zs-muted" style={{ margin: "12px 0 0" }}>Only the business owner can confirm. After the confirm by time, get a new amount here first. If you don&apos;t add it, nothing changes and nothing is charged.</p>
      <Banner tone={msg.tone}>{msg.text}</Banner>
      <div className="zs-savebar">
        {v.actions.cancel && <button type="button" className="zs-btn" onClick={() => setAsk(true)} disabled={busy}>Don&apos;t add it</button>}
        <button type="button" className="zs-btn primary" onClick={confirm} disabled={busy}>{busy ? "Confirming…" : `Confirm ${v.amountToday}`}</button>
      </div>
      {ask && <Confirm title={`Don't add ${v.what}?`} confirmLabel="Don't add it" onClose={() => setAsk(false)} onConfirm={cancel}>
        Nothing is added and nothing is charged. You can ask for it again at any time.
      </Confirm>}
    </Card>
  );
}

// The extra lines on the plan card: each one on the bill, and the monthly total from the server's own amounts.
function ExtrasOnPlan({ extras, w }) {
  const on = views(extras, w).filter(({ it }) => it.stage === "active" || it.stage === "ending");
  if (!on.length) return null;
  const total = newMonthlyTotal(extras.plan_monthly_minor, extras.extras_monthly_minor, 0);
  return (
    <dl className="bp-lines" style={{ marginTop: 14 }} aria-label="On each monthly bill">
      {on.map(({ it, v }) => <div key={v.id}><dt>{v.what}{it.stage === "ending" ? `, ${v.label.replace(/^Ends/, "ends")}` : ""}</dt><dd>{usdCents(it.monthly_price_minor)} a month</dd></div>)}
      <div><dt>Monthly total, before any pay as you go minutes</dt><dd>{total === null ? "Not available" : `${usdCents(total)} a month`}</dd></div>
    </dl>
  );
}

// Every other extra line: its state in words, what happens next, and the owner's next action.
function ExtrasCard({ w, extras }) {
  const x = extras.data;
  const [ask, setAsk] = useState(null);
  if (extras.error && !x) return <Card title="Extra locations and numbers"><LoadState state={extras}>{() => null}</LoadState></Card>;
  if (x?.missing) return <Card title="Extra locations and numbers"><Banner>Extra locations and numbers can&apos;t be shown yet: this part of billing is still being set up.</Banner></Card>;
  if (!x || x.notOwner) return null;
  const rows = views(x, w).filter(({ v, it }) => !v.confirm && !needsOwner(v) && it.stage !== "active");
  if (!rows.length && !extras.error) return null;
  async function cancel() {
    try { await ownerRpc("zella_owner_extra_line_cancel", { p_business_id: w.id, p_line_id: ask.id }); }
    catch (err) { throw new Error(refused(err)); }
    extras.reload();
  }
  return (
    <Card title="Extra locations and numbers" sub="Approved by a person at Zella Voice; added only after you confirm the exact charge and it is paid.">
      {x.payments_live === false && <Banner>{PAYMENTS_OFF}</Banner>}
      {extras.error && <Banner tone="warn">Couldn&apos;t refresh this list, so it may be out of date. <button type="button" className="zs-link" onClick={extras.reload}>Try again</button></Banner>}
      <Table rows={rows} rowKey={({ v }) => v.id} empty="Nothing waiting."
        columns={[["What", ({ v }) => v.what], ["Status", ({ v }) => <Pill tone={v.tone}>{v.label}</Pill>], ["What happens next", ({ v }) => v.next],
          ["Price", ({ it }) => `${usdCents(it.monthly_price_minor)} a month`],
          ["", ({ v }) => (
            v.actions.cancel ? <button type="button" className="zs-btn sm" onClick={() => setAsk(v)}>Don&apos;t add it</button> : null)]]} />
      {ask && <Confirm title={`Don't add ${ask.what}?`} confirmLabel="Don't add it" onClose={() => setAsk(null)} onConfirm={cancel}>
        Nothing is added and nothing is charged. You can ask for it again at any time.
      </Confirm>}
    </Card>
  );
}

// Documents: each invoice with Stripe's PDF (MA4); our receipt and confirmation page isn't built yet, and says so.
// Our own receipts and confirmations (sql/zella_email_documents.sql; MA4): read by the business's owners, opened through
// a fresh signed link to the printable page (zella_document_link_new, 7 days).
function DocLink({ id, label = "Open" }) {
  const [state, setState] = useState("");
  async function open() {
    if (state === "busy") return;
    setState("busy");
    const win = window.open("", "_blank");
    try {
      const url = await ownerRpc("zella_document_link_new", { p_document: id });
      if (typeof url === "string" && /^https:\/\//.test(url)) { if (win) win.location.href = url; else window.location.href = url; setState(""); }
      else { win?.close(); setState("The document page's address isn't set up yet. Nothing was opened."); }
    } catch (err) { win?.close(); setState(refused(err)); }
  }
  return <>
    <button type="button" className="zs-link" onClick={open} disabled={state === "busy"}>{state === "busy" ? "Opening…" : label}</button>
    {state && state !== "busy" && <small className="zs-error-text" role="alert" style={{ display: "block" }}>{state}</small>}
  </>;
}

function DocumentsCard({ w, extras }) {
  const ours = useAsync(async () => {
    const { data, error } = await supabase.from("business_documents").select("id, kind, ref, created_at, facts").eq("business_id", w.id)
      .order("created_at", { ascending: false }).limit(50);
    if (error) { if (missingFn(error)) return { missing: true }; throw new Error(friendly(error)); }
    if (!Array.isArray(data)) throw new Error("Our receipts and confirmations didn't load.");
    return data;
  }, [w.id]);
  const docs = useAsync(() => ownerRpc("zella_owner_invoices", { p_business_id: w.id }).then((v) => {
    if (!Array.isArray(v)) throw new Error("The list didn't load. Try again.");
    return v;
  }).catch((err) => {
    if (missingFn(err)) return { missing: true };
    throw new Error(err?.message === "The list didn't load. Try again." ? err.message : friendly(err));
  }), [w.id]);
  const zone = extrasCtx(extras, w).zone;
  // our documents only once their read has answered: loading or failed is never shown as none (a failure has its banner)
  const own = Array.isArray(ours.data) ? ours.data : [];
  const ownSettled = Array.isArray(ours.data) || Boolean(ours.data?.missing) || Boolean(ours.error);
  const invoices = Array.isArray(docs.data) && ownSettled ? docs.data : null;
  // each invoice with its confirmation when one was made for it; our other documents as their own rows
  const forInvoice = (n) => own.find((d) => n && d.facts?.invoice === n);
  const rows = invoices && [...invoices.map((d) => ({ type: "invoice", d, doc: forInvoice(d.number) })),
    ...own.filter((d) => !invoices.some((i) => i.number && d.facts?.invoice === i.number)).map((doc) => ({ type: "ours", d: { created_at: doc.created_at, total_minor: doc.facts?.chargedCents }, doc }))]
    .sort((a, b) => String(b.d.created_at ?? "").localeCompare(String(a.d.created_at ?? "")));
  return (
    <Card title="Documents" sub="Your invoices from our payment provider, Stripe, with their PDFs, and the receipts and confirmations from Zella Voice. A confirmation opens as a printable page; its link works for 7 days.">
      {extras?.payments_live === false && <Banner>{PAYMENTS_OFF}</Banner>}
      {docs.data?.missing ? <Banner>Invoices can&apos;t be shown here yet.</Banner>
        : docs.error && !rows ? <LoadState state={docs}>{() => null}</LoadState>
        : !rows ? <LoadState state={ownSettled ? docs : ours}>{() => null}</LoadState>
        : <>
          {docs.error && <Banner tone="warn">Couldn&apos;t refresh the documents, so they may be out of date. <button type="button" className="zs-link" onClick={docs.reload}>Try again</button></Banner>}
          {ours.error && <Banner tone="warn">Our receipts and confirmations didn&apos;t load. <button type="button" className="zs-link" onClick={ours.reload}>Try again</button></Banner>}
          <Table rows={rows} rowKey={(r) => (r.type === "ours" ? r.doc.id : `${r.d.number}-${r.d.created_at}`)} empty={extras?.payments_live === false ? "No invoices yet. They appear here once payments are switched on." : "No invoices yet."}
            columns={[["Document", ({ type, d, doc }) => (type === "ours" ? documentTitle(doc) : `Invoice ${d.number ?? ""}`.trim())],
              ["Status", ({ type, d }) => { if (type === "ours") return <Pill tone="">Issued</Pill>; const [label, tone] = INVOICE_STATUS[d.status] ?? [String(d.status ?? "Unknown"), ""]; return <Pill tone={{ success: "success", danger: "danger", warning: "warning", info: "accent" }[tone] ?? ""}>{label}</Pill>; }],
              ["Total", ({ d }) => usdCents(d.total_minor)], ["Date", ({ d }) => zonedText(d.created_at, zone) || day(d.created_at)],
              ["Invoice PDF", ({ type, d }) => { if (type === "ours") return EMPTY; const l = invoiceDocuments(d); return l.pdf ? <a href={l.pdf} target="_blank" rel="noreferrer">Invoice PDF</a> : EMPTY; }],
              ["Receipt", ({ doc }) => (doc ? <DocLink id={doc.id} label={doc.kind === "receipt" ? "Open receipt" : "Open confirmation"} /> : "None")]]} />
        </>}
    </Card>
  );
}
