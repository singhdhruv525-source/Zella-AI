// One business's page, Billing tab (owner decisions MA5 and AA37; the approved mock-up): one page for the business's
// money, in this order: the standing band, Needs attention, the monthly bill, usage, invoices and payments, extras and
// the billing timeline. Everything comes from the server's reads (NN-6): zella_billing_overview (status, period, usage,
// packs, auto reload), zella_admin_business_billing (plan, lines, total, card, every paid extra with can_decide) and
// zella_admin_billing_payments (invoices and paid extras for this business, filtered and paged by the server). The page
// adds no money of its own (DB-11); a fact no read gives yet says "Not built yet" (NN-11). Every section has its own
// loading and error state, and an error never shows the server's text (SEC-14). On phones everything below the band and
// Needs attention opens as collapsible sections (MA5). Only billing viewers see it (billing.view; the server checks again).
// The content is one column of sections, so it drops into this page shell or the top tabs shell alike.
import { useEffect, useState } from "react";
import "./billingTab.css";
import { loadPlanInfo } from "../PlanStep";
import { navigate } from "../router";
import { Icon } from "../BusinessUI";
import { GrantPack } from "./OverviewCards";
import { Empty } from "./shared";
import BusinessAddons from "../admin/BusinessAddons";
import { Decide } from "./BillingExtras";
import { rpc, useLoad } from "../admin/adminOps";
import { PAYMENTS_OFF, usdCents } from "../lib/extraLines.js";
import {
  NOT_BUILT, SECTION_ERROR, STAGES, attentionView, autoReloadText, billView, extrasSplit, invoiceRow, packRows, standingView, usageView,
} from "./billingTab.js";

function PlanAction({ businessId, edit }) {
  const [info, setInfo] = useState(null);
  useEffect(() => {
    let current = true;
    loadPlanInfo(businessId).then(
      (result) => { if (current) setInfo(result); },
      () => { if (current) setInfo({ unavailable: true }); },
    );
    return () => { current = false; };
  }, [businessId]);

  if (!info || info.denied) return null;
  if (info.stripe_managed) return <span className="bt-muted">Managed through Stripe</span>;
  if (info.stripe_managed !== false) return null;
  return info.can_edit ? edit("plan", "Change plan") : null;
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

function Section({ icon, title, meta = null, action = null, collapsible = false, narrow = false, className = "", label, children }) {
  const head = <>
    <span className="bt-si"><Icon name={icon} /></span><h3>{title}</h3>{meta && <span className="bt-meta">{meta}</span>}
    <span className="bt-sp" />{!narrow && action}
  </>;
  if (collapsible && narrow) {
    return (
      <details className={`bt-sect ${className}`}>
        <summary className="bt-sh" aria-label={label ?? title}>{head}</summary>
        <div className="bt-sbody">{action && <div>{action}</div>}{children}</div>
      </details>
    );
  }
  return (
    <section className={`bt-sect ${className}`} aria-label={label ?? title}>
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
const NotBuilt = ({ children }) => <span className="bt-notbuilt">{NOT_BUILT}{children ? `: ${children}` : ""}</span>;
const Tag = ({ tone = "", children }) => <span className={`bt-tag ${tone}`}>{children}</span>;

export default function BillingTab({ data, businessId, can, load, edit }) {
  const narrow = useNarrow();
  const zone = data?.business?.timezone ?? null;
  const viewer = Boolean(can?.("billing.view"));
  const manager = Boolean(can?.("billing.manage"));
  if (!viewer) return <div className="bt"><Empty>Billing is shown to admins who can see billing.</Empty></div>;
  return <BillingPage businessId={businessId} zone={zone} manager={manager} can={can} load={load} edit={edit} narrow={narrow} />;
}

function BillingPage({ businessId, zone, manager, can, load, edit, narrow }) {
  const ov = useLoad(() => rpc("zella_billing_overview", { p_business_id: businessId }), [businessId]);
  const bill = useLoad(() => rpc("zella_admin_business_billing", { p_business_id: businessId }), [businessId]);
  const live = useLoad(() => rpc("zella_payments_live"), []);
  // unpaid bills for Needs attention: the server filters by business and state
  const failed = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "payment_failed", p_limit: 20, p_offset: 0 }), [businessId]);
  const open = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "open", p_limit: 20, p_offset: 0 }), [businessId]);
  const [deciding, setDeciding] = useState(null);
  const paymentsOff = live.data === false;
  const reloadAll = () => { ov.reload(); bill.reload(); failed.reload(); open.reload(); };
  return (
    <div className="bt">
      <Standing ov={ov} bill={bill} zone={zone} />
      {paymentsOff && <div className="bt-strip" role="note"><Icon name="power_settings_new" /><span>{PAYMENTS_OFF} Approvals are recorded as dry runs.</span></div>}
      <Attention bill={bill} failed={failed} open={open} zone={zone} paymentsOff={paymentsOff} onDecide={setDeciding} />
      <div className="bt-two">
        <div className="bt-col">
          <MonthlyBill bill={bill} narrow={narrow} action={manager && <PlanAction key={businessId} businessId={businessId} edit={edit} />} />
          <BusinessAddons businessId={businessId} canManage={manager} canTelephony={Boolean(can?.("telephony.manage"))} />
        </div>
        <div className="bt-col">
          <Usage ov={ov} zone={zone} narrow={narrow} action={manager && <GrantPack businessId={businessId} onGranted={() => { load?.(); ov.reload(); }} />} />
          <Section icon="lock" title="Owner only: cost and margin" meta="Owner and partner" className="bt-own" collapsible narrow={narrow}>
            <NotBuilt>cost and margin per period need a cost read for the owner and the partner</NotBuilt>
          </Section>
        </div>
      </div>
      <Payments businessId={businessId} zone={zone} narrow={narrow} />
      <div className="bt-two">
        <Extras bill={bill} zone={zone} narrow={narrow} />
        <Section icon="history" title="Billing timeline" meta="Newest first" collapsible narrow={narrow}>
          <div className="bt-empty"><b>{NOT_BUILT}</b><span className="bt-muted">Plan changes, payments, failures, refunds, disputes, packs and decisions, with who acted, need a timeline read for one business.</span></div>
        </Section>
      </div>
      {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsOff ? false : live.data === true ? true : null}
        onClose={() => setDeciding(null)} onDone={() => { setDeciding(null); reloadAll(); }} />}
    </div>
  );
}

// ---------- the standing band: the word, what happens next, the stage bar and four mini cards ----------
function Standing({ ov, bill, zone }) {
  if ((ov.loading && !ov.data) || (bill.loading && !bill.data)) {
    return <section className="bt-hero" aria-label="Billing standing"><Skeleton rows={3} /></section>;
  }
  if (ov.error && !ov.data) return <Failed what="The billing standing didn't load." onRetry={ov.reload} />;
  const s = standingView(ov.data, zone);
  const b = bill.data;
  const plan = b?.plan;
  const icon = { danger: "warning", success: "check_circle", info: "hourglass_top" }[s.tone] ?? "info";
  return (
    <section className={`bt-hero ${s.tone}`} aria-label="Billing standing">
      <div className="bt-htop">
        <span className="bt-mark"><Icon name={icon} /></span>
        <span className="bt-eb">Billing standing{plan && <Tag tone="nova">{`${plan.tier ? plan.tier.charAt(0).toUpperCase() + plan.tier.slice(1) : "Plan"}, ${plan.interval === "yearly" ? "yearly" : "monthly"}`}</Tag>}</span>
        <h2>{s.word}</h2>
        <span className="bt-hacts"><button type="button" className="bt-link" onClick={() => navigate("/plans")}><Icon name="open_in_new" />Plan and offers</button></span>
      </div>
      <p className="bt-htext">{s.text}</p>
      {s.stage >= 0 && (
        <ol className="bt-stages" aria-label={`Stage: ${s.word}`}>
          {STAGES.map((w, i) => <li key={w} className={i < s.stage ? "past" : i === s.stage ? "now" : ""} aria-current={i === s.stage ? "step" : undefined}><i />{w}</li>)}
        </ol>
      )}
      <div className="bt-minis">
        <div className="bt-mini"><span>Owed now</span><b className="sm"><NotBuilt /></b><small>The server's owed total</small></div>
        <div className="bt-mini"><span>Next bill</span><b className="sm"><NotBuilt /></b><small>Stripe's preview</small></div>
        <div className="bt-mini"><span>Card</span>{bill.error && !b ? <small>{SECTION_ERROR}</small> : <><b className="sm">{b?.card?.words ?? "Not available"}</b><small>Expiry: {NOT_BUILT.toLowerCase()}</small></>}</div>
        <div className="bt-mini"><span>Plan</span>{plan ? <><b>{usdCents(plan.price_minor)}<small> {plan.interval === "yearly" ? "a year" : "a month"}</small></b><small>Version {plan.version}</small></> : bill.error ? <small>{SECTION_ERROR}</small> : <b className="sm">No plan saved yet</b>}</div>
      </div>
    </section>
  );
}

// ---------- Needs attention: problems, decisions (AA1) and what waits on the business ----------
function Attention({ bill, failed, open, zone, paymentsOff, onDecide }) {
  const loading = (bill.loading && !bill.data) || (failed.loading && !failed.data) || (open.loading && !open.data);
  const owed = [...(Array.isArray(failed.data?.items) ? failed.data.items : []), ...(Array.isArray(open.data?.items) ? open.data.items : [])];
  const a = attentionView({ bill: bill.data, owed, zone });
  return (
    <section className="bt-sect" aria-label="Needs attention">
      <div className="bt-sh"><span className="bt-si"><Icon name="priority_high" /></span><h3>Needs attention</h3>{!loading && <span className="bt-meta">{a.count} {a.count === 1 ? "item" : "items"}</span>}</div>
      <div className="bt-sbody">
        {loading ? <Skeleton rows={2} /> : <>
          {bill.error && !bill.data && <Failed what="The plan, extras and card didn't load." onRetry={bill.reload} />}
          {((failed.error && !failed.data) || (open.error && !open.data)) && <Failed what="Unpaid bills didn't load." onRetry={() => { failed.reload(); open.reload(); }} />}
          {a.count === 0 && !bill.error && <div className="bt-calm"><Icon name="check_circle" />Nothing needs you.</div>}
          {a.problems.length > 0 && <div className="bt-ngrp">Problems</div>}
          {a.problems.map((p) => (
            <div key={p.key} className={`bt-nrow ${p.tone}`}><span className="bt-ii"><Icon name={p.icon} /></span><b>{p.title}</b><p>{p.text}</p></div>
          ))}
          {a.decide.length > 0 && <div className="bt-ngrp">To decide</div>}
          {a.decide.map((d) => (
            <div key={d.key} className="bt-nrow decide">
              <span className="bt-ii"><Icon name={d.kind === "extra_location" ? "location_on" : "call"} /></span>
              <b>{d.title}</b><p>{d.asked}.</p>
              <span className="bt-na">{d.canDecide ? <>
                <button type="button" className="bt-btn ghost sm" onClick={() => onDecide({ row: { kind: d.kind === "extra_location" && !d.raw.line_id ? "location" : "number", raw: d.raw, view: { what: d.raw.what } }, approve: false })}>Decline</button>
                <button type="button" className="bt-btn sm" onClick={() => onDecide({ row: { kind: d.kind === "extra_location" && !d.raw.line_id ? "location" : "number", raw: d.raw, view: { what: d.raw.what } }, approve: true })}>{paymentsOff ? "Approve as dry run" : "Approve"}</button>
              </> : <span className="bt-muted">{d.who}</span>}</span>
              <div className="bt-extra bt-apprs" role="list" aria-label="Who decides">
                <div className="bt-appr yes" role="listitem"><span className={`bt-av ${d.raw.requested_as === "business_owner" ? "r" : "b"}`}>{d.raw.requested_as === "business_owner" ? "BO" : "PA"}</span><b>Asked</b><small>{d.asked.replace(/^Asked /, "")}</small></div>
                <div className="bt-appr now" role="listitem"><span className="bt-av">OP</span><b>Owner or partner</b><small>{d.canDecide ? "Waiting for you" : "Waiting for the owner or partner"}</small></div>
                <div className="bt-appr empty" role="listitem"><span className="bt-av r">BO</span><b>Business owner confirms</b><small>Then only a paid invoice adds it</small></div>
              </div>
            </div>
          ))}
          {a.waiting.length > 0 && <div className="bt-ngrp">Waiting on the business</div>}
          {a.waiting.map((w) => (
            <div key={w.key} className="bt-nrow"><span className="bt-ii"><Icon name="schedule" /></span><b>{w.title}</b><p>{w.text}</p><span className="bt-na"><Tag tone={w.tone}>{w.label}</Tag></span></div>
          ))}
          <p className="bt-muted" style={{ margin: 0 }}>{NOT_BUILT} here: disputes with their respond by date, the card&apos;s expiry and the card reminder.</p>
        </>}
      </div>
    </section>
  );
}

// ---------- the monthly bill: a receipt with Now and After ----------
function MonthlyBill({ bill, narrow, action }) {
  const b = bill.data;
  const v = b ? billView(b) : null;
  return (
    <Section icon="receipt_long" title="Monthly bill" action={action} collapsible narrow={narrow}>
      {bill.loading && !b ? <Skeleton rows={4} /> : bill.error && !b ? <Failed what="The monthly bill didn't load." onRetry={bill.reload} /> : (
        <div className="bt-rcpt">
          <div className="bt-rh"><div className="bt-rlab">On each monthly bill</div><div className="bt-big">{v.total}<small> a month</small></div></div>
          <div className="bt-rl">
            {v.lines.map((l) => (
              <div key={`${l.title}-${l.note}`} className="bt-rline"><span className="bt-ii"><Icon name={l.icon} /></span><span>{l.title}</span><b>{l.amount}</b><small>{l.note}</small></div>
            ))}
            <div className="bt-rline tot"><span className="bt-ii"><Icon name="functions" /></span><span>Total</span><b>{v.total}</b><small>Before usage above the plan</small></div>
          </div>
          <div className="bt-ba">
            <div className="now"><span className="cap">Now</span><b>{v.total}</b><span>{v.lines.length} {v.lines.length === 1 ? "line" : "lines"}</span></div>
            <div className="arr"><Icon name="arrow_forward" /></div>
            <div className="aft"><span className="cap">After, from the next bill</span><b className="bt-notbuilt">{NOT_BUILT}</b><span>{v.endingNote || "Stripe's preview gives the next amount."}</span></div>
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
  return (
    <Section icon="speed" title="Usage this period" meta={u?.period} action={action} collapsible narrow={narrow}>
      {ov.loading && !o ? <Skeleton rows={4} /> : ov.error && !o ? <Failed what="Usage didn't load." onRetry={ov.reload} /> : <>
        {u.resources.map((r) => (
          <div key={r.key} className="bt-ugrp">
            <h4>{r.name}{r.key !== "minutes" && <span className="bt-muted">Never carried over</span>}</h4>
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
          <div><span>Above the plan</span><b className="bt-notbuilt">{NOT_BUILT}</b></div>
          <div><span>Spend cap</span><b className="bt-notbuilt">{NOT_BUILT}</b></div>
          <div><span>Auto reload, minutes</span><b>{autoReloadText(o, "minutes") === "Off" ? "Off" : "On"}</b>{autoReloadText(o, "minutes") !== "Off" && <small>{autoReloadText(o, "minutes").replace(/^On: /, "")}</small>}</div>
        </div>
        <div className="bt-xh"><span>Packs</span><span>Each lasts 90 days from purchase</span></div>
        {packs.length === 0 ? <span className="bt-muted">No packs this period.</span> : packs.map((p, i) => (
          <div key={`${p.label}-${i}`} className="bt-pack"><span className="bt-ii"><Icon name="schedule" /></span><b>{p.label}</b><small>{p.note}</small><Tag tone="warning">{p.expires}</Tag></div>
        ))}
      </>}
    </Section>
  );
}

// ---------- invoices and payments: one list for this business, filtered and paged by the server ----------
const FILTERS = [[null, "All"], ["payment_failed", "Payment failed"], ["open", "Open"], ["paid", "Paid"], ["waiting_for_payment", "Waiting for payment"], ["expired_nothing_added", "Expired, nothing added"]];
const PAGE = 5;
function Payments({ businessId, zone, narrow }) {
  const [state, setState] = useState(null);
  const [offset, setOffset] = useState(0);
  const r = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: state, p_limit: PAGE, p_offset: offset }), [businessId, state, offset]);
  const items = Array.isArray(r.data?.items) ? r.data.items : null;
  const total = Number(r.data?.total ?? 0);
  return (
    <Section icon="list_alt" title="Invoices and payments" collapsible narrow={narrow}
      action={<button type="button" className="bt-link" onClick={() => navigate("/plans")}><Icon name="open_in_new" />All payments</button>}>
      <div className="bt-filt">
        <div className="bt-seg" role="group" aria-label="Show">
          {FILTERS.map(([k, l]) => <button key={l} type="button" aria-pressed={state === k} onClick={() => { setState(k); setOffset(0); }}>{l}</button>)}
        </div>
        <span className="bt-muted">Owed and in dispute totals: {NOT_BUILT.toLowerCase()}</span>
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
                <span className="docs">{v.docs.map((d) => <a key={d.url} className="bt-link" href={d.url} target="_blank" rel="noreferrer"><Icon name="description" />{d.label}</a>)}</span>
              </div>); })}
          </div>
          <div className="bt-pg"><span>{offset + 1} to {Math.min(offset + PAGE, total)} of {total}</span>
            <div><button type="button" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))}>Previous</button>
              <button type="button" disabled={offset + PAGE >= total} onClick={() => setOffset(offset + PAGE)}>Next</button></div></div>
          <span className="bt-muted">Stripe&apos;s PDFs and our receipts and confirmations on each row: {NOT_BUILT.toLowerCase()} (the payments read gives Stripe&apos;s invoice page only).</span>
        </>}
    </Section>
  );
}

// ---------- extras: open and closed; decisions are in Needs attention ----------
function Extras({ bill, zone, narrow }) {
  const [shown, setShown] = useState(4);
  const b = bill.data;
  const { open, closed } = extrasSplit(b?.requests, zone);
  const row = (x) => (
    <div key={x.key} className="bt-xrow"><span className="bt-ii"><Icon name={x.kind === "extra_location" ? "location_on" : "call"} /></span>
      <b>{x.what}</b><small>{x.next}</small><Tag tone={x.tone}>{x.label}</Tag></div>
  );
  return (
    <Section icon="add_location_alt" title="Extra locations and numbers" collapsible narrow={narrow}>
      {bill.loading && !b ? <Skeleton rows={3} /> : bill.error && !b ? <Failed what="Extra locations and numbers didn't load." onRetry={bill.reload} /> : <>
        <div className="bt-xh"><span>Open {open.length}</span><span>Decisions are in Needs attention</span></div>
        {open.length ? open.map(row) : <span className="bt-muted">Nothing open.</span>}
        <div className="bt-xh"><span>Closed {closed.length}</span></div>
        {closed.length ? closed.slice(0, shown).map(row) : <span className="bt-muted">Nothing closed yet.</span>}
        {closed.length > shown && <div className="bt-pg"><span>{shown} of {closed.length}</span><div><button type="button" onClick={() => setShown(shown + 4)}>Show more</button></div></div>}
      </>}
    </Section>
  );
}
