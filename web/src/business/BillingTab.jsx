// One business's page, Billing tab (owner decisions MA5 and AA37; the approved mock-up): one page for the business's
// money, in this order: the standing band, Needs attention, the monthly bill, usage and the owner-only costs, invoices and
// payments, extras and the billing timeline. Everything comes from the server's reads (NN-6; sql/zella_billing_tab_reads.sql):
// zella_admin_business_billing (the standing word, owed, plan, discount, lines, total, card, open and closed extras),
// zella_admin_billing_next_bill (Stripe's preview), zella_admin_billing_payments (invoices with documents, owed and in
// dispute totals), zella_admin_disputes, zella_admin_billing_timeline, zella_billing_overview (period, usage, packs,
// rollover, spend) and zella_owner_billing_costs (the owner and the partner only, O3). The page adds no money of its own
// (DB-11) and never derives the standing word. Every section has its own loading and error state, and an error never shows
// the server's text (UX-10, SEC-14). On phones everything below the band and Needs attention opens as collapsible sections
// (MA5). The content is one column of sections, so it drops into this page shell or the top tabs shell alike.
import { useEffect, useState } from "react";
import "./billingTab.css";
import { loadPlanInfo } from "../PlanStep";
import { navigate } from "../router";
import { Icon } from "../BusinessUI";
import { supabase } from "../supabase";
import { GrantPack } from "./OverviewCards";
import { Empty } from "./shared";
import BusinessAddons from "../admin/BusinessAddons";
import { Decide } from "./BillingExtras";
import { rpc, useLoad } from "../admin/adminOps";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { PlanChangeAction } from "./PlanChangeDialog";
import { PAYMENTS_OFF, usdCents } from "../lib/extraLines.js";
import {
  PAYMENT_FILTERS, SECTION_ERROR, attentionView, autoReloadText, billView, costRows, extrasPageArgs, extrasPaging, extrasRows, invoiceRow, nextBillView, packRows,
  planInfoView, reminderText, rolloverText, spendView, standingView, timelineRow, usageView,
} from "./billingTab.js";

function PlanAction({ businessId, edit, zone }) {
  const [info, setInfo] = useState(null);
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let current = true;
    loadPlanInfo(businessId).then(
      (result) => { if (current) setInfo(result); },
      () => { if (current) setInfo({ unavailable: true }); },
    );
    return () => { current = false; };
  }, [businessId, attempt]);

  // a failed read is said with a retry; an unknown permission shows nothing (fail closed)
  const view = planInfoView(info);
  if (view.kind === "unavailable") {
    return <span className="bt-muted">Plan details didn&apos;t load. <button type="button" className="bt-link" onClick={() => { setInfo(null); setAttempt((n) => n + 1); }}>Try again</button></span>;
  }
  // D-290 (owner, 20 Dec 2026): only the business owner changes the plan, in their CRM or by phone. The phone path is
  // the owner calling Zella Voice: verified by a code, they pay on their own page. Before a subscription, the plan is
  // chosen in setup (Edit setup in the header); this tab offers no admin plan change.
  if (view.kind === "stripe") return <PlanChangeAction businessId={businessId} zone={zone} />;
  return view.kind === "setup" ? <span className="bt-muted">Chosen in setup. Once the owner pays, only the owner changes it, in their CRM or by phone.</span> : null;
}

// phones: the sections below the band and Needs attention are collapsible (MA5)
function useNarrow() {
  const q = "(max-width: 640px)";
  const [narrow, setNarrow] = useState(() => typeof window !== "undefined" && window.matchMedia?.(q).matches);
  useEffect(() => {
    const m = window.matchMedia?.(q);
    if (!m) return undefined;
    const on = () => setNarrow(m.matches);
    m.addEventListener?.("change", on);
    return () => m.removeEventListener?.("change", on);
  }, []);
  return Boolean(narrow);
}

function Section({ icon, title, meta = null, action = null, collapsible = false, narrow = false, className = "", children }) {
  const head = <>
    <span className="bt-si"><Icon name={icon} /></span><h3>{title}</h3>{meta && <span className="bt-meta">{meta}</span>}
    <span className="bt-sp" />{!narrow && action}
  </>;
  if (collapsible && narrow) {
    return (
      <details className={`bt-sect ${className}`}>
        <summary className="bt-sh">{head}</summary>
        <div className="bt-sbody">{action && <div>{action}</div>}{children}</div>
      </details>
    );
  }
  return (
    <section className={`bt-sect ${className}`} aria-label={title}>
      <div className="bt-sh">{head}</div>
      <div className="bt-sbody">{children}</div>
    </section>
  );
}

const Skeleton = ({ rows = 3 }) => <div aria-busy="true" aria-label="Loading">{Array.from({ length: rows }, (_, i) => <span key={i} className="bt-sk" style={{ width: `${90 - i * 15}%` }} />)}</div>;
// a failed part says what failed and that nothing changed, with Try again; never the server's text (UX-10, SEC-14)
const Failed = ({ what, onRetry }) => (
  <div className="bt-err" role="alert">
    <Icon name="error" /><b>{what}</b><span>{SECTION_ERROR}</span>
    <button type="button" className="bt-btn ghost sm" onClick={onRetry}>Try again</button>
  </div>
);
const Tag = ({ tone = "", children }) => <span className={`bt-tag ${tone}`}>{children}</span>;
// a server code kept for words (the pop-ups say why something was refused)
async function act(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(error.message ?? "That didn't work.");
  return data;
}
const REFUSED = { NOT_ALLOWED: "Only billing admins and the two Zella Voice owners can do this.", NO_SUBSCRIPTION: "This business has no Stripe subscription yet.",
  REASON_REQUIRED: "Give a short reason (at least 3 characters).", NOT_FOUND: "That document wasn't found." };
const refusedWords = (e) => `${REFUSED[String(e?.message ?? "").trim()] ?? "That didn't work."} Nothing changed.`;

export default function BillingTab({ data, businessId, can, load, edit }) {
  const narrow = useNarrow();
  const zone = data?.business?.timezone ?? null;
  const viewer = Boolean(can?.("billing.view"));
  const manager = Boolean(can?.("billing.manage"));
  if (!viewer) return <div className="bt"><Empty>Billing is shown to admins who can see billing.</Empty></div>;
  return <BillingPage businessId={businessId} zone={zone} manager={manager} can={can} load={load} edit={edit} narrow={narrow} />;
}

function BillingPage({ businessId, zone, manager, can, load, edit, narrow }) {
  // the first page of each extras list comes with the bill; Extras asks for the next pages by offset (SCL-1)
  const bill = useLoad(() => rpc("zella_admin_business_billing", { p_business_id: businessId, p_limit: 20, p_offset: 0 }), [businessId]);
  const ov = useLoad(() => rpc("zella_billing_overview", { p_business_id: businessId }), [businessId]);
  const next = useLoad(() => rpc("zella_admin_billing_next_bill", { p_business_id: businessId }), [businessId]);
  const live = useLoad(() => rpc("zella_payments_live"), []);
  const disputes = useLoad(() => rpc("zella_admin_disputes", { p_business_id: businessId, p_limit: 20 }), [businessId]);
  // unpaid bills for Needs attention: the server filters by business and state
  const failed = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "payment_failed", p_limit: 20, p_offset: 0 }), [businessId]);
  const open = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "open", p_limit: 20, p_offset: 0 }), [businessId]);
  const [deciding, setDeciding] = useState(null);
  const paymentsOff = live.data === false || bill.data?.payments_live === false;
  // a decision also refreshes the timeline, where it is recorded
  const [timelineRefresh, setTimelineRefresh] = useState(0);
  const reloadAll = () => { ov.reload(); bill.reload(); failed.reload(); open.reload(); disputes.reload(); setTimelineRefresh((n) => n + 1); };
  return (
    <div className="bt">
      <Standing bill={bill} next={next} zone={zone} businessId={businessId} />
      {paymentsOff && <div className="bt-strip" role="note"><Icon name="power_settings_new" /><span>{PAYMENTS_OFF} Approvals are recorded as dry runs.</span></div>}
      <Attention bill={bill} failed={failed} open={open} disputes={disputes} zone={zone} paymentsOff={paymentsOff} manager={manager} businessId={businessId} onDecide={setDeciding} />
      <div className="bt-two">
        <div className="bt-col">
          <MonthlyBill bill={bill} next={next} zone={zone} narrow={narrow} action={manager && <PlanAction key={businessId} businessId={businessId} edit={edit} zone={zone} />} />
          <BusinessAddons businessId={businessId} canManage={manager} canTelephony={Boolean(can?.("telephony.manage"))} />
        </div>
        <div className="bt-col">
          <Usage ov={ov} zone={zone} narrow={narrow} action={manager && <GrantPack businessId={businessId} onGranted={() => { load?.(); ov.reload(); }} />} />
          <OwnerCosts businessId={businessId} zone={zone} narrow={narrow} />
        </div>
      </div>
      <Payments businessId={businessId} zone={zone} narrow={narrow} />
      <div className="bt-two">
        <Extras bill={bill} businessId={businessId} zone={zone} narrow={narrow} onDecide={setDeciding} paymentsOff={paymentsOff} />
        <Timeline businessId={businessId} zone={zone} narrow={narrow} refresh={timelineRefresh} />
      </div>
      {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsOff ? false : live.data === true ? true : null}
        onClose={() => setDeciding(null)} onDone={() => { setDeciding(null); reloadAll(); }} />}
    </div>
  );
}

// ---------- the standing band: the server's word, its dates, the stage bar and four mini cards ----------
function Standing({ bill, next, zone, businessId }) {
  const [asking, setAsking] = useState(false);
  const [askError, setAskError] = useState("");
  if (bill.loading && !bill.data) return <section className="bt-hero" aria-label="Billing standing"><Skeleton rows={3} /></section>;
  if (bill.error && !bill.data) return <Failed what="The billing standing didn't load." onRetry={bill.reload} />;
  const b = bill.data;
  const s = standingView(b, zone);
  const plan = b?.plan;
  const nb = next.data ? nextBillView(next.data, zone) : null;
  const icon = { danger: "warning", success: "check_circle", warning: "gavel" }[s.tone] ?? "info";
  // Stripe's preview is a provider read (no money moves), behind payments_live on the server (ARC-8)
  async function ask() {
    setAsking(true); setAskError("");
    try {
      const { error } = await supabase.functions.invoke("billing-api", { body: { action: "next_bill_preview", business_id: businessId } });
      if (error) throw error;
      next.reload();
    } catch { setAskError("Stripe's preview didn't load. Nothing changed."); }
    finally { setAsking(false); }
  }
  const owedDays = b.standing?.days_unpaid;
  return (
    <section className={`bt-hero ${s.tone}`} aria-label="Billing standing">
      <div className="bt-htop">
        <span className="bt-mark"><Icon name={icon} /></span>
        <span className="bt-eb">Billing standing{plan && <Tag tone="nova">{`${plan.tier ? plan.tier.charAt(0).toUpperCase() + plan.tier.slice(1) : "Plan"}, ${plan.interval === "yearly" ? "yearly" : "monthly"}`}</Tag>}</span>
        <h2>{s.word}</h2>
        <span className="bt-hacts"><button type="button" className="bt-link" onClick={() => navigate("/plans")}><Icon name="open_in_new" />Plan and offers</button></span>
      </div>
      <p className="bt-htext">{s.text}</p>
      {s.stages.length > 0 && (
        <ol className="bt-stages" aria-label={`Stage: ${s.word}`}>
          {s.stages.map((x) => <li key={x.key} className={x.state} aria-current={x.state === "now" ? "step" : undefined}><i /><span>{x.word}</span>{x.date && <em>{x.date}</em>}</li>)}
        </ol>
      )}
      <div className="bt-minis">
        <div className={`bt-mini${Number(b.owed_minor) > 0 ? " bad" : ""}`}><span>Owed now</span><b>{usdCents(b.owed_minor)}</b><small>{Number(b.owed_minor) > 0 && owedDays != null ? `${owedDays} ${owedDays === 1 ? "day" : "days"} unpaid` : "Nothing unpaid"}</small></div>
        <div className="bt-mini"><span>Next bill</span>
          {next.loading && !next.data ? <Skeleton rows={1} /> : next.error && !next.data ? <small>{SECTION_ERROR}</small> : <>
            <b className={/^\$/.test(nb.amount) ? "" : "sm"}>{nb.amount}</b><small>{nb.note}</small>
            {nb.canFetch && <button type="button" className="bt-link" onClick={ask} disabled={asking}>{asking ? "Asking Stripe…" : "Ask Stripe for the preview"}</button>}
            {askError && <small role="alert">{askError}</small>}
          </>}
        </div>
        <div className="bt-mini"><span>Card</span><b className="sm">{b.card?.words ?? "Not available"}</b><small>{b.card?.has_card ? "On file with Stripe" : "The business owner adds one"}</small></div>
        <div className="bt-mini"><span>Plan</span>{plan ? <><b>{usdCents(plan.price_after_discount_minor ?? plan.price_minor)}<small> {plan.interval === "yearly" ? "a year" : "a month"}</small></b>
          <small>{plan.discount_percent_bp ? `${usdCents(plan.price_minor)}, less the ${Number(plan.discount_percent_bp) / 100}% discount` : `Version ${plan.version}`}</small></> : <b className="sm">No plan saved yet</b>}</div>
      </div>
    </section>
  );
}

// ---------- Needs attention: problems, decisions (AA1) and what waits on the business ----------
function Attention({ bill, failed, open, disputes, zone, paymentsOff, manager, businessId, onDecide }) {
  const [remind, setRemind] = useState(false);
  const [reminded, setReminded] = useState(null);
  const loading = (bill.loading && !bill.data) || (failed.loading && !failed.data) || (open.loading && !open.data) || (disputes.loading && !disputes.data);
  const owed = [...(Array.isArray(failed.data?.items) ? failed.data.items : []), ...(Array.isArray(open.data?.items) ? open.data.items : [])];
  const a = attentionView({ bill: bill.data, owed, disputes: Array.isArray(disputes.data) ? disputes.data : [], zone });
  const row = (d) => ({ kind: d.kind === "extra_location" && !d.raw.line_id ? "location" : "number", raw: d.raw, view: { what: d.raw.what } });
  return (
    <section className="bt-sect" aria-label="Needs attention">
      <div className="bt-sh"><span className="bt-si"><Icon name="priority_high" /></span><h3>Needs attention</h3>{!loading && <span className="bt-meta">{a.count} {a.count === 1 ? "item" : "items"}</span>}</div>
      <div className="bt-sbody">
        {loading ? <Skeleton rows={2} /> : <>
          {bill.error && !bill.data && <Failed what="The plan, extras and card didn't load." onRetry={bill.reload} />}
          {((failed.error && !failed.data) || (open.error && !open.data)) && <Failed what="Unpaid bills didn't load." onRetry={() => { failed.reload(); open.reload(); }} />}
          {disputes.error && !disputes.data && <Failed what="Disputes didn't load." onRetry={disputes.reload} />}
          {a.count === 0 && !bill.error && !failed.error && !disputes.error && <div className="bt-calm"><Icon name="check_circle" />Nothing needs you.</div>}
          {a.problems.length > 0 && <div className="bt-ngrp">Problems</div>}
          {a.problems.map((p) => (
            <div key={p.key} className={`bt-nrow ${p.tone}`}><span className="bt-ii"><Icon name={p.icon} /></span><b>{p.title}</b><p>{p.text}</p>
              {p.reminder && manager && <span className="bt-na"><button type="button" className="bt-btn sm" onClick={() => setRemind(true)}>Queue card reminder</button></span>}
              {p.reminder && <p className="bt-extra bt-muted" style={{ fontSize: 12 }}>{reminderText(reminded)}</p>}
            </div>
          ))}
          {a.decide.length > 0 && <div className="bt-ngrp">To decide</div>}
          {a.decide.map((d) => (
            <div key={d.key} className="bt-nrow decide">
              <span className="bt-ii"><Icon name={d.kind === "extra_location" ? "location_on" : "call"} /></span>
              <b>{d.title}</b><p>{d.asked}.</p>
              <span className="bt-na">{d.canDecide ? <>
                <button type="button" className="bt-btn ghost sm" onClick={() => onDecide({ row: row(d), approve: false })}>Decline</button>
                <button type="button" className="bt-btn sm" onClick={() => onDecide({ row: row(d), approve: true })}>{paymentsOff ? "Approve as dry run" : "Approve"}</button>
              </> : <span className="bt-muted">{d.who}</span>}</span>
              <div className="bt-extra bt-apprs" role="list" aria-label="Who decides">
                <div className="bt-appr yes" role="listitem"><span className={`bt-av ${d.raw.requested_as === "business_owner" ? "r" : "b"}`}>{d.raw.requested_as === "business_owner" ? "BO" : "PA"}</span><b>Asked</b><small>{d.asked.replace(/^Asked /, "")}</small></div>
                <div className="bt-appr now" role="listitem"><span className="bt-av">OP</span><b>Either Zella Voice owner</b><small>{d.canDecide ? "Waiting for you" : "Waiting for either Zella Voice owner"}</small></div>
                <div className="bt-appr empty" role="listitem"><span className="bt-av r">BO</span><b>Business owner confirms</b><small>Then only a paid invoice adds it</small></div>
              </div>
            </div>
          ))}
          {a.waiting.length > 0 && <div className="bt-ngrp">Waiting on the business</div>}
          {a.waiting.map((w) => (
            <div key={w.key} className="bt-nrow"><span className="bt-ii"><Icon name="schedule" /></span><b>{w.title}</b><p>{w.text}</p><span className="bt-na"><Tag tone={w.tone}>{w.label}</Tag></span></div>
          ))}
        </>}
      </div>
      {remind && <ConfirmPopup title="Queue the card reminder?" icon="mail" tint="calm" confirmLabel="Queue reminder" busyLabel="Queuing"
        what={[["mail", "The existing \"update your card\" email is queued for the business owner and sent from the email queue."], ["schedule", "At most one a day. It is recorded in the timeline."]]}
        reason={{ label: "Reason (optional)", min: 0, max: 300, rows: 1, required: false, placeholder: "Why you're queuing it" }}
        errorText={refusedWords}
        onConfirm={({ reason }) => act("zella_admin_card_reminder", { p_business_id: businessId, p_reason: reason || null })}
        after={(r) => { setReminded(r); return null; }} onClose={() => setRemind(false)} />}
    </section>
  );
}

// ---------- the monthly bill: a receipt with Now and After (Stripe's preview) ----------
function MonthlyBill({ bill, next, zone, narrow, action }) {
  const b = bill.data;
  const v = b ? billView(b, zone) : null;
  const nb = next.data ? nextBillView(next.data, zone) : null;
  return (
    <Section icon="receipt_long" title="Monthly bill" action={action} collapsible narrow={narrow}>
      {bill.loading && !b ? <Skeleton rows={4} /> : bill.error && !b ? <Failed what="The monthly bill didn't load." onRetry={bill.reload} /> : (
        <div className="bt-rcpt">
          <div className="bt-rh"><div className="bt-rlab">On each monthly bill</div><div className="bt-big">{v.total}<small> a month</small></div></div>
          <div className="bt-rl">
            {v.lines.map((l) => (
              <div key={`${l.title}-${l.note}`} className={`bt-rline ${l.tone}`}><span className="bt-ii"><Icon name={l.icon} /></span><span>{l.title}</span><b>{l.amount}</b><small>{l.note}</small></div>
            ))}
            <div className="bt-rline tot"><span className="bt-ii"><Icon name="functions" /></span><span>Total</span><b>{v.total}</b><small>Before usage above the plan</small></div>
          </div>
          <div className="bt-ba">
            <div className="now"><span className="cap">Now</span><b>{v.total}</b><span>{v.lines.length} {v.lines.length === 1 ? "line" : "lines"}</span></div>
            <div className="arr"><Icon name="arrow_forward" /></div>
            <div className="aft"><span className="cap">Next bill</span>{next.error && !next.data ? <span>{SECTION_ERROR}</span> : nb ? <><b className={/^\$/.test(nb.amount) ? "" : "bt-notbuilt"}>{nb.amount}</b><span>{nb.note}</span></> : <Skeleton rows={1} />}</div>
          </div>
          {v.stripe && <div className={`bt-stamp ${v.stripeTone}`}><Icon name={v.stripeTone === "ok" ? "check" : "sync_problem"} />{v.stripe}</div>}
        </div>
      )}
    </Section>
  );
}

// ---------- usage this period ----------
function Usage({ ov, zone, narrow, action }) {
  const o = ov.data;
  const u = o ? usageView(o, zone) : null;
  const packs = o ? packRows(o, zone) : [];
  const sp = o ? spendView(o) : null;
  return (
    <Section icon="speed" title="Usage this period" meta={u?.period} action={action} collapsible narrow={narrow}>
      {ov.loading && !o ? <Skeleton rows={4} /> : ov.error && !o ? <Failed what="Usage didn't load." onRetry={ov.reload} /> : <>
        {u.resources.map((r) => (
          <div key={r.key} className="bt-ugrp">
            <h4>{r.name}{r.key !== "minutes" ? <span className="bt-muted">Never carried over</span> : o.rollover ? <span className="bt-muted">{rolloverText(o)}</span> : null}</h4>
            {r.bars.length === 0 ? <span className="bt-muted">No allowance this period.</span> : r.bars.map((bar) => (
              <div key={bar.label} className="bt-fill">
                <div className="lbl"><span>{bar.label}</span><em>{bar.note}</em></div>
                <div className="bt-bar2" role="meter" aria-label={`${r.name}, ${bar.label}: ${bar.note}`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={bar.pct}>
                  <i className={bar.kind} style={{ width: `${bar.pct}%` }} />{bar.mark && <span className="m80" title="80%, when the owner gets a usage alert" />}
                </div>
              </div>
            ))}
          </div>
        ))}
        <p className="bt-muted" style={{ margin: 0 }}>Used in this order: carried over minutes, the plan, then packs. The thin line marks 80% of the plan, when the owner gets a usage alert.</p>
        <div className="bt-kv">
          <div><span>Above the plan</span><b>{sp.above}</b><small>{sp.aboveNote}</small></div>
          <div><span>Spend cap</span><b>{sp.cap}</b><small>{sp.capNote}</small></div>
          <div><span>Auto reload, minutes</span><b>{autoReloadText(o, "minutes") === "Off" ? "Off" : "On"}</b>{autoReloadText(o, "minutes") !== "Off" && <small>{autoReloadText(o, "minutes").replace(/^On: /, "")}</small>}</div>
        </div>
        <div className="bt-xh"><span>Packs</span><span>Each lasts 90 days from purchase</span></div>
        {packs.length === 0 ? <span className="bt-muted">No packs bought or granted.</span> : packs.map((p, i) => (
          <div key={`${p.label}-${i}`} className="bt-pack"><span className="bt-ii"><Icon name="schedule" /></span><b>{p.label}</b><small>{p.note}</small><Tag tone={p.tone}>{p.tag}</Tag></div>
        ))}
      </>}
    </Section>
  );
}

// ---------- cost and margin: the owner and the partner only (O3); anyone else gets no box at all ----------
function OwnerCosts({ businessId, zone, narrow }) {
  // the server refuses everyone but the owner and the partner: then there is no box at all (O3)
  const c = useLoad(() => act("zella_owner_billing_costs", { p_business_id: businessId, p_periods: 3 })
    .catch((e) => { if (/NOT_ALLOWED|APPROVER_REQUIRED/.test(String(e?.message))) return { notAllowed: true }; throw new Error("not loaded"); }), [businessId]);
  if (c.data?.notAllowed) return null;
  const v = c.data ? costRows(c.data, zone) : null;
  return (
    <Section icon="lock" title="Zella Voice owners only: cost and margin" meta="The two owners" className="bt-own" collapsible narrow={narrow}>
      {c.loading && !c.data ? <Skeleton rows={2} /> : c.error && !c.data ? <Failed what="Cost and margin didn't load." onRetry={c.reload} /> : <>
        {v.rows.length === 0 ? <span className="bt-muted">No billing periods yet.</span> : v.rows.map((r) => (
          <div key={r.period} className="bt-kv">
            <div><span>Paid, {r.period}</span><b>{r.paid}</b></div><div><span>Cost</span><b>{r.cost}</b></div><div><span>Margin</span><b>{r.margin}</b></div>
          </div>
        ))}
        {v.note && <p className="bt-muted" style={{ margin: 0 }}>{v.note}</p>}
        <p className="bt-muted" style={{ margin: 0 }}>From the usage ledger at the costs the owner set. Other admins see prices only.</p>
      </>}
    </Section>
  );
}

// ---------- invoices and payments: one list for this business, filtered and paged by the server ----------
const PAGE = 5;
function Payments({ businessId, zone, narrow }) {
  const [state, setState] = useState(null);
  const [offset, setOffset] = useState(0);
  const [doc, setDoc] = useState(null);
  const [links, setLinks] = useState({});
  const r = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: state, p_limit: PAGE, p_offset: offset }), [businessId, state, offset]);
  const items = Array.isArray(r.data?.items) ? r.data.items : null;
  const total = Number(r.data?.total ?? 0);
  const owed = Number(r.data?.owed_minor ?? 0), disputed = Number(r.data?.in_dispute_minor ?? 0);
  return (
    <Section icon="list_alt" title="Invoices and payments" collapsible narrow={narrow}
      action={<span className="bt-owed">{r.data && <><Tag tone={owed > 0 ? "danger" : ""}>{`Owed ${usdCents(r.data.owed_minor)}`}</Tag>{disputed > 0 && <Tag tone="warning">{`In dispute ${usdCents(r.data.in_dispute_minor)}`}</Tag>}</>}</span>}>
      <div className="bt-filt">
        <div className="bt-seg" role="group" aria-label="Show">
          {PAYMENT_FILTERS.map(([k, l]) => <button key={l} type="button" aria-pressed={state === k} onClick={() => { setState(k); setOffset(0); }}>{l}</button>)}
        </div>
        <button type="button" className="bt-link" onClick={() => navigate("/plans")}><Icon name="open_in_new" />All payments</button>
      </div>
      {r.loading && !r.data ? <Skeleton rows={3} /> : r.error && !r.data ? <Failed what="Invoices and payments didn't load." onRetry={r.reload} /> : !items.length
        ? <div className="bt-empty"><b>{state ? "Nothing in this state." : "No invoices or payments yet."}</b><span className="bt-muted">Stripe's invoices for this business appear here once payments are switched on.</span></div>
        : <>
          <div className="bt-ihead" aria-hidden="true"><span /><span>What</span><span>Date</span><span>Status</span><span className="r">Amount</span><span className="r dh">Documents</span></div>
          <div role="list" aria-label="Invoices and payments">
            {items.map((x) => { const v = invoiceRow(x, zone); return (
              <div key={v.key} role="listitem" className={`bt-irow ${v.tone === "danger" ? "danger" : ""}`}>
                <span className="bt-ii"><Icon name={x.kind === "extra_line" ? "location_on" : "description"} /></span>
                <span className="what"><b>{v.what}</b>{v.ref && <small>{v.ref}</small>}</span>
                <span className="dt bt-nb">{v.date}</span>
                <span className="st"><Tag tone={v.tone}>{v.status}</Tag></span>
                <span className="amt">{v.amount}{v.paid && <small>{v.paid}</small>}</span>
                <span className="docs">{v.docs.map((d) => (d.url
                  ? <a key={d.url} className="bt-link" href={d.url} target="_blank" rel="noreferrer"><Icon name="description" />{d.label}</a>
                  : links[d.documentId] ? <a key={d.documentId} className="bt-link" href={links[d.documentId]} target="_blank" rel="noreferrer"><Icon name="open_in_new" />Open {d.ref}</a>
                  : <button key={d.documentId} type="button" className="bt-link" onClick={() => setDoc(d)}><Icon name="description" />{d.label}</button>))}</span>
              </div>); })}
          </div>
          <div className="bt-pg"><span>{offset + 1} to {Math.min(offset + PAGE, total)} of {total}</span>
            <div><button type="button" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))}>Previous</button>
              <button type="button" disabled={offset + PAGE >= total} onClick={() => setOffset(offset + PAGE)}>Next</button></div></div>
        </>}
      {doc && <ConfirmPopup title={`Open ${doc.label.toLowerCase()} ${doc.ref}?`} icon="description" tint="calm" confirmLabel="Make a link" busyLabel="Making the link"
        what={[["link", "A fresh signed link to the printable page, for 7 days."], ["history", "Opening it is recorded with your reason."]]}
        reason={{ label: "Reason", min: 3, max: 300, rows: 1, placeholder: "Why you're opening it" }} errorText={refusedWords}
        onConfirm={({ reason }) => act("zella_admin_document_link", { p_document: doc.documentId, p_reason: reason })}
        after={(res) => {
          if (res?.link_ready && typeof res.url === "string" && /^https:\/\//.test(res.url)) { setLinks((m) => ({ ...m, [doc.documentId]: res.url })); return null; }
          return { stay: true, message: "The document page's address isn't set up yet, so no link was made." };
        }} onClose={() => setDoc(null)} />}
    </Section>
  );
}

// ---------- extras: open and closed, paged by the server; decisions are in Needs attention ----------
function Extras({ bill, businessId, zone, narrow, onDecide, paymentsOff }) {
  const b = bill.data;
  // later pages of each list, added below the first; a fresh bill starts again from its own first page
  const [added, setAdded] = useState({ open: [], closed: [] });
  const [paging, setPaging] = useState({ busy: "", error: "" });
  useEffect(() => { setAdded({ open: [], closed: [] }); setPaging({ busy: "", error: "" }); }, [b]);
  async function onMore(which) {
    if (paging.busy) return;
    setPaging({ busy: which, error: "" });
    try {
      const r = await rpc("zella_admin_business_billing", extrasPageArgs(businessId, which, b, added));
      const items = r?.[which === "open" ? "extras_open" : "extras_closed"]?.items;
      if (!Array.isArray(items)) throw new Error("bad answer");
      setAdded((a) => ({ ...a, [which]: [...a[which], ...items] }));
      setPaging({ busy: "", error: "" });
    } catch { setPaging({ busy: "", error: "More extras didn't load. Nothing changed. Try again." }); }
  }
  // every row of both lists, later pages included; a requested extra carries its own decision (any page)
  const { open, closed } = extrasRows(b, added, zone);
  const row = (x) => (
    <div key={x.key} className="bt-xrow"><span className="bt-ii"><Icon name={x.kind === "extra_location" ? "location_on" : "call"} /></span>
      <b>{x.what}</b><small>{x.next}</small><Tag tone={x.tone}>{x.label}</Tag>
      {x.decide && <span className="bt-na">{x.decide.canDecide ? <>
        <button type="button" className="bt-btn ghost sm" onClick={() => onDecide({ row: x.decide.row, approve: false })}>Decline</button>
        <button type="button" className="bt-btn sm" onClick={() => onDecide({ row: x.decide.row, approve: true })}>{paymentsOff ? "Approve as dry run" : "Approve"}</button>
      </> : <span className="bt-muted">{x.decide.who}</span>}</span>}</div>
  );
  const pg = extrasPaging(b, added);
  const more = (which) => pg[which].more && <div className="bt-pg"><span>{pg[which].shown} of {pg[which].total}</span><div>
    <button type="button" onClick={() => onMore(which)} disabled={Boolean(paging.busy)}>{paging.busy === which ? "Loading…" : "Show more"}</button></div></div>;
  return (
    <Section icon="add_location_alt" title="Extra locations and numbers" collapsible narrow={narrow}>
      {bill.loading && !b ? <Skeleton rows={3} /> : bill.error && !b ? <Failed what="Extra locations and numbers didn't load." onRetry={bill.reload} /> : <>
        <div className="bt-xh"><span>Open {pg.open.total}</span><span>Requests can be decided here or in Needs attention</span></div>
        {open.length ? open.map(row) : <span className="bt-muted">Nothing open.</span>}
        {more("open")}
        <div className="bt-xh"><span>Closed {pg.closed.total}</span></div>
        {closed.length ? closed.map(row) : <span className="bt-muted">Nothing closed yet.</span>}
        {more("closed")}
        {paging.error && <span className="bt-muted" role="alert">{paging.error}</span>}
      </>}
    </Section>
  );
}

// ---------- the billing timeline: newest first, who acted as a role (B4) ----------
function Timeline({ businessId, zone, narrow, refresh = 0 }) {
  const [limit, setLimit] = useState(6);
  const t = useLoad(() => rpc("zella_admin_billing_timeline", { p_business_id: businessId, p_limit: limit, p_offset: 0 }), [businessId, limit, refresh]);
  const items = Array.isArray(t.data?.items) ? t.data.items : null;
  const total = Number(t.data?.total ?? 0);
  return (
    <Section icon="history" title="Billing timeline" meta="Newest first" collapsible narrow={narrow}>
      {t.loading && !t.data ? <Skeleton rows={3} /> : t.error && !t.data ? <Failed what="The timeline didn't load." onRetry={t.reload} /> : !items.length
        ? <div className="bt-empty"><b>Nothing yet.</b><span className="bt-muted">Payments, plan changes, decisions and reminders appear here with who acted.</span></div>
        : <>
          <ol className="bt-tl">
            {items.map((e, i) => { const v = timelineRow(e, zone); return (
              <li key={`${e.at}-${i}`} className={v.tone}><span className="bt-dot"><Icon name={v.tone === "bad" ? "warning" : v.tone === "good" ? "check" : "schedule"} /></span>
                <b>{v.what}</b><span>{v.by}</span><time>{v.when}</time></li>); })}
          </ol>
          <div className="bt-pg"><span>{items.length} of {total}</span>{total > items.length && <div><button type="button" onClick={() => setLimit(limit + 6)}>Show older</button></div>}</div>
        </>}
    </Section>
  );
}
