// One business's page, Billing tab (owner decisions MA5 and AA37), in the kit's layout (owner-approved mock-up
// KitBusinessTabs3.jsx, the kit's Payment dashboard): one page for the business's money, in this order: the standing
// band with four number cards, Needs attention, the monthly bill and add ons, usage and the owner only costs, invoices
// and payments, extras and the billing timeline. Everything comes from the server's reads (NN-6;
// sql/zella_billing_tab_reads.sql): zella_admin_business_billing (the standing word, owed, plan, discount, lines, total,
// card, open and closed extras), zella_admin_billing_next_bill (Stripe's preview), zella_admin_billing_payments
// (invoices with documents, owed and in dispute totals), zella_admin_disputes, zella_admin_billing_timeline,
// zella_billing_overview (period, usage, packs, rollover, spend) and zella_owner_billing_costs (the owner and the partner
// only, O3). The page adds no money of its own (DB-11), never derives the standing word, and names plans only from the
// one list (lib/tiers.js tierLabel, BIZ-7). Every section has its own loading and error state, and an error never shows
// the server's text (UX-10, SEC-14). On phones everything below the band and Needs attention folds (MA5). Before live a
// strip says nothing is charged yet, from the server's payment check.
import { useEffect, useState } from "react";
import { loadPlanInfo } from "../PlanStep";
import { navigate } from "../router";
import { supabase } from "../supabase";
import { GrantPack } from "./OverviewCards";
import BusinessAddons from "../admin/BusinessAddons";
import { Decide } from "./BillingExtras";
import { rpc, useLoad } from "../admin/adminOps";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { PlanChangeAction } from "./PlanChangeDialog";
import { usdCents } from "../lib/extraLines.js";
import { tierLabel } from "../lib/tiers.js";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { cn } from "@/lib/utils";
import { BodyState, Details, EmptyBlock, Pager, Section, StatCard, Timeline as KitTimeline } from "./kit";
import { pagerView, usageStat, wentLive } from "./sectionKit.js";
import {
  PAYMENT_FILTERS, SECTION_ERROR, attentionView, autoReloadText, billView, costRows, extrasPageArgs, extrasPaging, extrasRows, invoiceRow, nextBillView, packRows,
  planInfoView, reminderText, rolloverText, spendView, standingView, timelineRow, usageView,
} from "./billingTab.js";

// the views' tones as the kit's badge tones ("" and the timeline's good and bad included)
const TONES = new Set(["success", "warning", "danger", "info", "neutral"]);
const badge = (t) => (TONES.has(t) ? t : t === "good" ? "success" : t === "bad" ? "danger" : "neutral");

// Change plan opens the setup wizard's Plan and pricing step; a business on Stripe gets the owner verified phone change (D-290)
function PlanAction({ businessId, edit, hasPlan, zone, choose = null }) {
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
    return <span className="tw:text-sm tw:text-muted-foreground">Plan details didn&apos;t load. <Button type="button" variant="link" size="sm" className="tw:h-auto tw:px-0" onClick={() => { setInfo(null); setAttempt((n) => n + 1); }}>Try again</Button></span>;
  }
  if (view.kind === "stripe") return <PlanChangeAction businessId={businessId} zone={zone} />;
  if (view.kind !== "edit") return null;
  // before setup is finished, edit() offers nothing (setup resumes in order); the plan step opens itself
  return edit("plan", hasPlan ? "Change plan" : "Choose a plan", true)
    ?? (choose ? <Button type="button" variant="outline" size="sm" onClick={choose}>{hasPlan ? "Change plan" : "Choose a plan"}</Button> : null);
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

// One section: the kit's card, or on a phone (collapsible) a card that folds, its title the summary (MA5)
function Part({ icon, title, meta = null, action = null, collapsible = false, narrow = false, flush = false, children }) {
  if (collapsible && narrow) {
    return (
      <Card className="tw:min-w-0 tw:gap-0 tw:py-0">
        <details className="tw:group">
          <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:px-6 tw:py-4 tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
            <Icon name={icon} size="sm" className="tw:text-muted-foreground" />
            <span className="tw:min-w-0 tw:flex-1">
              <h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2>
              {meta && <span className="tw:block tw:text-sm tw:text-muted-foreground">{meta}</span>}
            </span>
            <Icon name="expand_more" size="sm" className="tw:shrink-0 tw:motion-safe:transition-transform tw:group-open:rotate-180" />
          </summary>
          {action && <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:px-6 tw:py-3">{action}</div>}
          <div className={cn("tw:min-w-0 tw:border-t", !flush && "tw:flex tw:flex-col tw:gap-3 tw:px-6 tw:py-4")}>{children}</div>
        </details>
      </Card>
    );
  }
  return <Section title={title} description={meta} action={action} flush={flush}>{flush ? children : <div className="tw:flex tw:flex-col tw:gap-3">{children}</div>}</Section>;
}

// a failed part says what failed and that nothing changed, with Try again; never the server's text (UX-10, SEC-14)
const Failed = ({ what, onRetry }) => <BodyState state="error" title={what} detail={SECTION_ERROR} onRetry={onRetry} />;
const Loading = ({ rows = 3 }) => <BodyState state="loading" rows={rows} />;
const Muted = ({ children, role }) => <p role={role} className="tw:m-0 tw:text-sm tw:text-muted-foreground">{children}</p>;
const Sub = ({ children, aside }) => (
  <div className="tw:flex tw:flex-wrap tw:items-baseline tw:justify-between tw:gap-2 tw:border-t tw:pt-3 tw:first:border-t-0 tw:first:pt-0">
    <h3 className="tw:m-0 tw:text-sm tw:font-semibold">{children}</h3>{aside && <span className="tw:text-xs tw:text-muted-foreground">{aside}</span>}
  </div>
);
// a row of a list: an icon square, words, a badge or actions on the right
function ListRow({ icon, tone, title, text, side, children }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0">
      <span className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)]",
        tone === "danger" ? "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]" : tone === "warning" ? "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]" : "tw:bg-[var(--zella-subtle)]")} aria-hidden="true">
        <Icon name={icon} size="sm" />
      </span>
      <div className="tw:min-w-0 tw:flex-[1_1_220px] tw:text-sm">
        <div className="tw:font-medium tw:break-words tw:text-foreground">{title}</div>
        {text && <p className="tw:m-0 tw:break-words tw:text-muted-foreground">{text}</p>}
        {children}
      </div>
      {side && <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">{side}</div>}
    </div>
  );
}
// a server code kept for words (the pop-ups say why something was refused)
async function act(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(error.message ?? "That didn't work.");
  return data;
}
const REFUSED = { NOT_ALLOWED: "Only billing admins and the two Zella Voice owners can do this.", NO_SUBSCRIPTION: "This business has no Stripe subscription yet.",
  REASON_REQUIRED: "Give a short reason (at least 3 characters).", NOT_FOUND: "That document wasn't found." };
const refusedWords = (e) => `${REFUSED[String(e?.message ?? "").trim()] ?? "That didn't work."} Nothing changed.`;

export default function BillingTab({ data, b, businessId, can, load, edit = () => null, setupDone, canManage, isCancelled, onOpenSetup }) {
  const narrow = useNarrow();
  const zone = data?.business?.timezone ?? null;
  const viewer = Boolean(can?.("billing.view"));
  const manager = Boolean(can?.("billing.manage"));
  if (!viewer) return <Section flush title="Billing"><EmptyBlock icon="lock" title="Billing is shown to admins who can see billing.">Ask a Zella Voice owner if you need it.</EmptyBlock></Section>;
  return <BillingPage businessId={businessId} refresh={data} zone={zone} manager={manager} can={can} load={load} edit={edit} narrow={narrow}
    afterLive={wentLive(b ?? data?.business)}
    // before setup is finished the plan is chosen in the setup's plan step itself (as Verification's Upload opens its step)
    choosePlan={canManage && !isCancelled && !(b ?? data?.business)?.suspended_at && !setupDone ? () => onOpenSetup?.(businessId, "plan") : null} />;
}

function BillingPage({ businessId, refresh, zone, manager, can, load, edit, narrow, afterLive, choosePlan }) {
  // refresh: each business_detail answer, so the header's Refresh reads the bill again too
  // the first page of each extras list comes with the bill; Extras asks for the next pages by offset (SCL-1)
  const bill = useLoad(() => rpc("zella_admin_business_billing", { p_business_id: businessId, p_limit: 20, p_offset: 0 }), [businessId, refresh]);
  const ov = useLoad(() => rpc("zella_billing_overview", { p_business_id: businessId }), [businessId, refresh]);
  const next = useLoad(() => rpc("zella_admin_billing_next_bill", { p_business_id: businessId }), [businessId, refresh]);
  const live = useLoad(() => rpc("zella_payments_live"), []);
  const disputes = useLoad(() => rpc("zella_admin_disputes", { p_business_id: businessId, p_limit: 20 }), [businessId, refresh]);
  // unpaid bills for Needs attention: the server filters by business and state
  const failed = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "payment_failed", p_limit: 20, p_offset: 0 }), [businessId, refresh]);
  const open = useLoad(() => rpc("zella_admin_billing_payments", { p_business_id: businessId, p_state: "open", p_limit: 20, p_offset: 0 }), [businessId, refresh]);
  const [deciding, setDeciding] = useState(null);
  const paymentsOff = live.data === false || bill.data?.payments_live === false;
  // a decision also refreshes the timeline, where it is recorded
  const [timelineRefresh, setTimelineRefresh] = useState(0);
  const reloadAll = () => { ov.reload(); bill.reload(); failed.reload(); open.reload(); disputes.reload(); setTimelineRefresh((n) => n + 1); };
  const hasPlan = Boolean(bill.data?.plan);
  const extrasAny = Number(bill.data?.extras_open?.total ?? bill.data?.extras_open?.items?.length ?? 0) + Number(bill.data?.extras_closed?.total ?? bill.data?.extras_closed?.items?.length ?? 0) > 0;
  const detailsNote = [hasPlan && "Monthly bill, add ons and usage", Boolean(bill.data) && "card", extrasAny && "extra locations and numbers"].filter(Boolean).join(", ");
  // owner-approved density (compare/differences.md, 13 Dec 2026): one band, three number cards, Needs attention only
  // when it has something, invoices, then the timeline and the owner only costs; the rest is kept in Details
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Standing bill={bill} next={next} ov={ov} zone={zone} businessId={businessId} paymentsOff={paymentsOff}
        action={manager && <PlanAction key={businessId} businessId={businessId} edit={edit} hasPlan={hasPlan} zone={zone} choose={choosePlan} />} />
      <Attention bill={bill} failed={failed} open={open} disputes={disputes} zone={zone} paymentsOff={paymentsOff} manager={manager} businessId={businessId} onDecide={setDeciding} afterLive={afterLive} />
      <Payments businessId={businessId} zone={zone} narrow={narrow} />
      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-2 tw:[&>*]:min-w-0">
        <Timeline businessId={businessId} zone={zone} narrow={narrow} refresh={timelineRefresh} page={refresh} />
        <OwnerCosts businessId={businessId} zone={zone} narrow={narrow} />
      </div>
      <Details title="Details" note={detailsNote} lazy>
        {hasPlan && <MonthlyBill bill={bill} next={next} zone={zone} narrow={false} />}
        {hasPlan && <BusinessAddons businessId={businessId} refresh={refresh} canManage={manager} canTelephony={Boolean(can?.("telephony.manage"))} />}
        {hasPlan && <Usage ov={ov} zone={zone} narrow={false} action={manager && <GrantPack businessId={businessId} onGranted={() => { load?.(); ov.reload(); }} />} />}
        <CardOnFile bill={bill} />
        {(extrasAny || (bill.error && !bill.data)) && <Extras bill={bill} businessId={businessId} zone={zone} narrow={false} onDecide={setDeciding} paymentsOff={paymentsOff} />}
      </Details>
      {deciding && <Decide row={deciding.row} approve={deciding.approve} paymentsLive={paymentsOff ? false : live.data === true ? true : null}
        onClose={() => setDeciding(null)} onDone={() => { setDeciding(null); reloadAll(); }} />}
    </div>
  );
}

// the card on file (brand and last 4 only, NN-9), kept in Details
function CardOnFile({ bill }) {
  const b = bill.data;
  if (!b) return null;
  return (
    <Section title="Card" description={b.card?.has_card ? "On file with Stripe" : "The business owner adds one in Billing settings"}>
      <p className="tw:m-0 tw:text-sm">{b.card?.words ?? "Not available"}</p>
    </Section>
  );
}

// ---------- the standing band: the server's word, its dates, the stage bar and four number cards ----------
const BAND = {
  danger: ["tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]", "warning"],
  success: ["tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", "check_circle"],
  warning: ["tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", "gavel"],
  neutral: ["tw:bg-[var(--zella-subtle)] tw:text-foreground", "info"],
};
function Standing({ bill, next, ov, zone, businessId, action, paymentsOff }) {
  const [asking, setAsking] = useState(false);
  const [askError, setAskError] = useState("");
  if (bill.loading && !bill.data) return <Card className="tw:px-6" aria-label="Billing standing"><Loading rows={3} /></Card>;
  if (bill.error && !bill.data) return <Card className="tw:gap-0 tw:py-0" aria-label="Billing standing"><Failed what="The billing standing didn't load." onRetry={bill.reload} /></Card>;
  const b = bill.data;
  const s = standingView(b, zone);
  const plan = b?.plan;
  const hasPlan = Boolean(plan);
  const nb = next.data ? nextBillView(next.data, zone) : null;
  const [mark, icon] = hasPlan ? BAND[s.tone] ?? BAND.neutral : BAND.warning;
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
  const owed = Number(b.owed_minor) > 0;
  // the server's standing word always shows; with no plan saved the band leads with that (the mock-up's "No plan yet")
  const text = `${hasPlan ? s.text : "Choose a plan before go live. Nothing is charged until the business goes live and payments are switched on."}${paymentsOff ? " Payments are off, so approvals are recorded as dry runs." : ""}`;
  const usage = ov.loading && !ov.data ? null : ov.error && !ov.data ? false : ov.data;
  const stat = (key) => (usage === null ? { value: "Loading…", pct: null, note: "" } : usage === false ? { value: "Not available", pct: null, note: SECTION_ERROR } : usageStat(usage, key));
  const minutes = stat("minutes"), texts = stat("texts");
  return (
    <>
      <Card className="tw:gap-4 tw:px-6" role="region" aria-label="Billing standing">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
          <span className={cn("tw:flex tw:size-10 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full", mark)} aria-hidden="true"><Icon name={hasPlan ? icon : "pending_actions"} /></span>
          <div className="tw:min-w-0 tw:flex-[1_1_240px]">
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
              <h2 className="tw:m-0 tw:text-base tw:font-semibold">{hasPlan ? s.word : "No plan yet"}</h2>
              {plan && <StatusBadge tone="neutral">{`${tierLabel(plan.tier) || "Plan"}, ${plan.interval === "yearly" ? "yearly" : "monthly"}`}</StatusBadge>}
              {!hasPlan && <StatusBadge tone="neutral">{s.word}</StatusBadge>}
            </div>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p>
          </div>
          <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
            {action}
            <Button type="button" variant="ghost" size="sm" onClick={() => navigate("/plans")}><Icon name="open_in_new" size="sm" />Plan and offers</Button>
          </div>
        </div>
        {s.stages.length > 0 && (
          <ol className="tw:m-0 tw:grid tw:list-none tw:gap-2 tw:p-0 tw:text-sm tw:sm:grid-cols-4" aria-label={`Stage: ${s.word}`}>
            {s.stages.map((x) => (
              <li key={x.key} aria-current={x.state === "now" ? "step" : undefined}
                className={cn("tw:flex tw:flex-col tw:gap-0.5 tw:border-t-2 tw:pt-2", x.state === "now" ? "tw:border-foreground tw:font-semibold tw:text-foreground" : x.state === "past" ? "tw:border-[var(--zella-border-strong)] tw:text-muted-foreground" : "tw:border-border tw:text-muted-foreground")}>
                <span>{x.state === "past" && <span className="tw:sr-only">Passed: </span>}{x.word}</span>
                {x.date && <span className="tw:text-xs tw:font-normal tw:text-muted-foreground">{x.date}</span>}
              </li>
            ))}
          </ol>
        )}
      </Card>
      <div className={cn("tw:grid tw:gap-4 tw:sm:grid-cols-2", owed ? "tw:xl:grid-cols-4" : "tw:xl:grid-cols-3")}>
        {owed && <StatCard label="Owed now" value={usdCents(b.owed_minor)} tone="danger"
          note={owedDays != null ? `${owedDays} ${owedDays === 1 ? "day" : "days"} unpaid` : "Unpaid"} />}
        <StatCard label="Next bill" value={!hasPlan ? "None yet" : next.loading && !next.data ? "Loading…" : next.error && !next.data ? "Not available" : nb.amount}
          note={!hasPlan ? "The first bill follows go live" : next.error && !next.data ? SECTION_ERROR : nb?.note}>
          {hasPlan && nb?.canFetch && <Button type="button" variant="outline" size="sm" className="tw:self-start" onClick={ask} disabled={asking}>{asking ? "Asking Stripe…" : "Ask Stripe for the preview"}</Button>}
          {askError && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{askError}</p>}
        </StatCard>
        <StatCard label="AI minutes this period" value={minutes.value}>
          {minutes.pct !== null && <Progress value={minutes.pct} aria-label="AI minutes used" aria-valuetext={minutes.value} />}
          {minutes.note && <span className="tw:text-xs tw:text-muted-foreground">{minutes.note}</span>}
        </StatCard>
        <StatCard label="Texts this period" value={texts.value}>
          {texts.pct !== null && <Progress value={texts.pct} aria-label="Texts used" aria-valuetext={texts.value} />}
          {texts.note && texts.pct === null && <span className="tw:text-xs tw:text-muted-foreground">{texts.note}</span>}
        </StatCard>
      </div>
    </>
  );
}

// ---------- Needs attention: problems, decisions (AA1) and what waits on the business ----------
function Attention({ bill, failed, open, disputes, zone, paymentsOff, manager, businessId, onDecide, afterLive = true }) {
  const [remind, setRemind] = useState(false);
  const [reminded, setReminded] = useState(null);
  const loading = (bill.loading && !bill.data) || (failed.loading && !failed.data) || (open.loading && !open.data) || (disputes.loading && !disputes.data);
  const owed = [...(Array.isArray(failed.data?.items) ? failed.data.items : []), ...(Array.isArray(open.data?.items) ? open.data.items : [])];
  const v = attentionView({ bill: bill.data, owed, disputes: Array.isArray(disputes.data) ? disputes.data : [], zone });
  // before go live the owner can't add a card yet, so "No card on file" waits for go live
  const a = { ...v, problems: afterLive ? v.problems : v.problems.filter((p) => p.key !== "card") };
  a.count = a.problems.length + a.decide.length + a.waiting.length;
  const anyError = Boolean((bill.error && !bill.data) || (failed.error && !failed.data) || (open.error && !open.data) || (disputes.error && !disputes.data));
  // only when it has something to say (the mock-up has no empty Needs attention)
  if (!loading && a.count === 0 && !anyError) return null;
  const row = (d) => ({ kind: d.kind === "extra_location" && !d.raw.line_id ? "location" : "number", raw: d.raw, view: { what: d.raw.what } });
  return (
    <Section title="Needs attention" description={loading ? "Loading…" : anyError ? `${a.count} found, and some of it didn't load` : `${a.count} ${a.count === 1 ? "item" : "items"}`}>
      {loading ? <Loading rows={2} /> : (
        <div className="tw:flex tw:flex-col tw:gap-3">
          {bill.error && !bill.data && <Failed what="The plan, extras and card didn't load." onRetry={bill.reload} />}
          {((failed.error && !failed.data) || (open.error && !open.data)) && <Failed what="Unpaid bills didn't load." onRetry={() => { failed.reload(); open.reload(); }} />}
          {disputes.error && !disputes.data && <Failed what="Disputes didn't load." onRetry={disputes.reload} />}
          {a.count === 0 && !bill.error && !failed.error && !open.error && !disputes.error && (
            <p className="tw:m-0 tw:inline-flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="check_circle" size="sm" className="tw:text-[var(--zella-success)]" />Nothing needs you.</p>
          )}
          {a.problems.length > 0 && <Sub>Problems</Sub>}
          {a.problems.length > 0 && (
            <div className="tw:flex tw:flex-col tw:divide-y">
              {a.problems.map((p) => (
                <ListRow key={p.key} icon={p.icon} tone={p.tone} title={p.title} text={p.text}
                  side={p.reminder && manager && <Button type="button" size="sm" variant="outline" onClick={() => setRemind(true)}>Queue card reminder</Button>}>
                  {p.reminder && <p className="tw:m-0 tw:mt-1 tw:text-xs tw:text-muted-foreground">{reminderText(reminded)}</p>}
                </ListRow>
              ))}
            </div>
          )}
          {a.decide.length > 0 && <Sub>To decide</Sub>}
          {a.decide.length > 0 && (
            <div className="tw:flex tw:flex-col tw:divide-y">
              {a.decide.map((d) => (
                <ListRow key={d.key} icon={d.kind === "extra_location" ? "location_on" : "call"} title={d.title} text={`${d.asked}.`}
                  side={d.canDecide ? <>
                    <Button type="button" variant="ghost" size="sm" onClick={() => onDecide({ row: row(d), approve: false })}>Decline</Button>
                    <Button type="button" variant="outline" size="sm" onClick={() => onDecide({ row: row(d), approve: true })}>{paymentsOff ? "Approve as dry run" : "Approve"}</Button>
                  </> : <span className="tw:text-sm tw:text-muted-foreground">{d.who}</span>}>
                  <ol className="tw:m-0 tw:mt-2 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0 tw:text-xs tw:text-muted-foreground" aria-label="Who decides">
                    <li><span className="tw:font-medium tw:text-foreground">Asked</span>, {d.asked.replace(/^Asked /, "")}</li>
                    <li><span className="tw:font-medium tw:text-foreground">Either Zella Voice owner</span>, {d.canDecide ? "waiting for you" : "waiting for either Zella Voice owner"}</li>
                    <li><span className="tw:font-medium tw:text-foreground">Business owner confirms</span>, then only a paid invoice adds it</li>
                  </ol>
                </ListRow>
              ))}
            </div>
          )}
          {a.waiting.length > 0 && <Sub>Waiting on the business</Sub>}
          {a.waiting.length > 0 && (
            <div className="tw:flex tw:flex-col tw:divide-y">
              {a.waiting.map((w) => <ListRow key={w.key} icon="schedule" title={w.title} text={w.text} side={w.label && <StatusBadge tone={badge(w.tone)}>{w.label}</StatusBadge>} />)}
            </div>
          )}
        </div>
      )}
      {remind && <ConfirmPopup title="Queue the card reminder?" icon="mail" tint="calm" confirmLabel="Queue reminder" busyLabel="Queuing"
        what={[["mail", "The existing \"update your card\" email is queued for the business owner and sent from the email queue."], ["schedule", "At most one a day. It is recorded in the timeline."]]}
        reason={{ label: "Reason (optional)", min: 0, max: 300, rows: 1, required: false, placeholder: "Why you're queuing it" }}
        errorText={refusedWords}
        onConfirm={({ reason }) => act("zella_admin_card_reminder", { p_business_id: businessId, p_reason: reason || null })}
        after={(r) => { setReminded(r); return null; }} onClose={() => setRemind(false)} />}
    </Section>
  );
}

// ---------- the monthly bill: a receipt with Now and After (Stripe's preview) ----------
function MonthlyBill({ bill, next, zone, narrow }) {
  const b = bill.data;
  const v = b ? billView(b, zone) : null;
  const nb = next.data ? nextBillView(next.data, zone) : null;
  // "a month" only after an amount the server sent; no total is said as it is ("Not available")
  const hasTotal = b?.monthly_total_minor !== null && b?.monthly_total_minor !== undefined && Number.isFinite(Number(b.monthly_total_minor));
  return (
    <Part icon="receipt_long" title="Monthly bill" meta={v ? (hasTotal ? `${v.total} a month` : "No monthly total yet") : null} collapsible narrow={narrow}>
      {bill.loading && !b ? <Loading rows={4} /> : bill.error && !b ? <Failed what="The monthly bill didn't load." onRetry={bill.reload} /> : <>
        <div>
          <span className="tw:text-sm tw:text-muted-foreground">On each monthly bill</span>
          <div className="tw:text-2xl tw:font-semibold tw:tabular-nums">{v.total}{hasTotal && <span className="tw:text-sm tw:font-normal tw:text-muted-foreground"> a month</span>}</div>
        </div>
        <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:p-0">
          {v.lines.map((l) => (
            <li key={`${l.title}-${l.note}`} className="tw:flex tw:items-start tw:gap-3 tw:py-2 tw:text-sm">
              <Icon name={l.icon} size="sm" className="tw:mt-0.5 tw:text-muted-foreground" />
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-foreground">{l.title}</span><span className="tw:block tw:text-muted-foreground">{l.note}</span></span>
              <span className={cn("tw:tabular-nums", l.tone === "discount" && "tw:text-[var(--zella-success)]")}>{l.amount}</span>
            </li>
          ))}
          <li className="tw:flex tw:items-start tw:gap-3 tw:py-2 tw:text-sm tw:font-semibold">
            <Icon name="functions" size="sm" className="tw:mt-0.5 tw:text-muted-foreground" />
            <span className="tw:min-w-0 tw:flex-1">Total<span className="tw:block tw:font-normal tw:text-muted-foreground">Before usage above the plan</span></span>
            <span className="tw:tabular-nums">{v.total}</span>
          </li>
        </ul>
        <div className="tw:grid tw:grid-cols-[1fr_auto_1fr] tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:border tw:bg-[var(--zella-alt)] tw:p-3 tw:text-sm">
          <div><span className="tw:block tw:text-xs tw:text-muted-foreground">Now</span><b className="tw:tabular-nums">{v.total}</b><span className="tw:block tw:text-muted-foreground">{v.lines.length} {v.lines.length === 1 ? "line" : "lines"}</span></div>
          <Icon name="arrow_forward" size="sm" className="tw:text-muted-foreground" />
          <div><span className="tw:block tw:text-xs tw:text-muted-foreground">Next bill</span>
            {next.error && !next.data ? <span>{SECTION_ERROR}</span> : nb ? <><b className="tw:tabular-nums">{nb.amount}</b><span className="tw:block tw:text-muted-foreground">{nb.note}</span></> : <span className="tw:text-muted-foreground">Loading…</span>}</div>
        </div>
        {v.stripe && <StatusBadge tone={v.stripeTone === "ok" ? "success" : "warning"} className="tw:self-start tw:whitespace-normal">{v.stripe}</StatusBadge>}
      </>}
    </Part>
  );
}

// a usage bar: the kit's progress with the 80% mark, when the owner gets a usage alert
function UsageBar({ bar, name }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-1.5 tw:text-sm">
      <div className="tw:flex tw:flex-wrap tw:justify-between tw:gap-2"><span>{bar.label}</span><span className="tw:text-muted-foreground tw:tabular-nums">{bar.note}</span></div>
      <div className="tw:relative">
        <Progress value={bar.pct} aria-label={`${name}, ${bar.label}`} aria-valuetext={bar.note} />
        {bar.mark && <span className="tw:absolute tw:-top-1 tw:h-4 tw:w-0.5 tw:bg-foreground" style={{ left: `${bar.mark}%` }} title="80%, when the owner gets a usage alert" aria-hidden="true" />}
      </div>
    </div>
  );
}

// ---------- usage this period ----------
function Usage({ ov, zone, narrow, action }) {
  const o = ov.data;
  const u = o ? usageView(o, zone) : null;
  const packs = o ? packRows(o, zone) : [];
  const sp = o ? spendView(o) : null;
  const reload = o ? autoReloadText(o, "minutes") : "Off";
  return (
    <Part icon="speed" title="Usage this period" meta={u?.period} action={action} collapsible narrow={narrow}>
      {ov.loading && !o ? <Loading rows={4} /> : ov.error && !o ? <Failed what="Usage didn't load." onRetry={ov.reload} /> : <>
        {u.resources.map((r) => (
          <div key={r.key} className="tw:flex tw:flex-col tw:gap-2">
            <Sub aside={r.key !== "minutes" ? "Never carried over" : o.rollover ? rolloverText(o) : null}>{r.name}</Sub>
            {r.bars.length === 0 ? <Muted>No allowance this period.</Muted> : r.bars.map((bar) => <UsageBar key={bar.label} bar={bar} name={r.name} />)}
          </div>
        ))}
        <Muted>Used in this order: carried over minutes, the plan, then packs. The thin line marks 80% of the plan, when the owner gets a usage alert.</Muted>
        <dl className="tw:m-0 tw:grid tw:gap-3 tw:text-sm tw:sm:grid-cols-3">
          <div><dt className="tw:text-muted-foreground">Above the plan</dt><dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{sp.above}</dd><dd className="tw:m-0 tw:text-xs tw:text-muted-foreground">{sp.aboveNote}</dd></div>
          <div><dt className="tw:text-muted-foreground">Spend cap</dt><dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{sp.cap}</dd><dd className="tw:m-0 tw:text-xs tw:text-muted-foreground">{sp.capNote}</dd></div>
          <div><dt className="tw:text-muted-foreground">Auto reload, minutes</dt><dd className="tw:m-0 tw:font-semibold">{reload === "Off" ? "Off" : "On"}</dd>{reload !== "Off" && <dd className="tw:m-0 tw:text-xs tw:text-muted-foreground">{reload.replace(/^On: /, "")}</dd>}</div>
        </dl>
        <Sub aside="Each lasts 90 days from purchase">Packs</Sub>
        {packs.length === 0 ? <Muted>No packs bought or granted.</Muted> : (
          <div className="tw:flex tw:flex-col tw:divide-y">
            {packs.map((p, i) => <ListRow key={`${p.label}-${i}`} icon="schedule" title={p.label} text={p.note} side={<StatusBadge tone={badge(p.tone)}>{p.tag}</StatusBadge>} />)}
          </div>
        )}
      </>}
    </Part>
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
    <Part icon="lock" title="Cost and margin" meta="Zella Voice owners only. The business never sees this." collapsible narrow={narrow}>
      {c.loading && !c.data ? <Loading rows={2} /> : c.error && !c.data ? <Failed what="Cost and margin didn't load." onRetry={c.reload} /> : <>
        {v.rows.length === 0 ? <Muted>No billing periods yet.</Muted> : v.rows.map((r) => (
          <dl key={r.period} className="tw:m-0 tw:grid tw:gap-3 tw:border-t tw:pt-3 tw:text-sm tw:first:border-t-0 tw:first:pt-0 tw:sm:grid-cols-3">
            <div><dt className="tw:text-muted-foreground">Paid, {r.period}</dt><dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{r.paid}</dd></div>
            <div><dt className="tw:text-muted-foreground">Cost</dt><dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{r.cost}</dd></div>
            <div><dt className="tw:text-muted-foreground">Margin</dt><dd className="tw:m-0 tw:font-semibold tw:tabular-nums">{r.margin}</dd></div>
          </dl>
        ))}
        {v.note && <Muted>{v.note}</Muted>}
        <Muted>From the usage ledger at the costs the owner set. Other admins see prices only.</Muted>
      </>}
    </Part>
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
    <Part icon="list_alt" title="Invoices and payments" meta="Paid through the payment provider. No card details are kept here." collapsible narrow={narrow} flush
      action={r.data && <><StatusBadge tone={owed > 0 ? "danger" : "neutral"}>{`Owed ${usdCents(r.data.owed_minor)}`}</StatusBadge>{disputed > 0 && <StatusBadge tone="warning">{`In dispute ${usdCents(r.data.in_dispute_minor)}`}</StatusBadge>}</>}>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-6 tw:py-3">
        {(total > 0 || state) && <div role="group" aria-label="Show" className="tw:inline-flex tw:max-w-full tw:flex-wrap tw:gap-1 tw:rounded-[var(--zella-radius-control)] tw:bg-muted tw:p-1">
          {PAYMENT_FILTERS.map(([k, l]) => (
            <button key={l} type="button" aria-pressed={state === k} onClick={() => { setState(k); setOffset(0); }}
              className={cn("tw:h-8 tw:rounded-[var(--zella-radius-control)] tw:px-3 tw:text-sm tw:outline-none tw:pointer-coarse:min-h-[var(--zella-tap-min)] tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring",
                state === k ? "tw:bg-card tw:font-semibold tw:text-foreground tw:shadow-sm" : "tw:text-muted-foreground tw:hover:text-foreground")}>{l}</button>
          ))}
        </div>}
        <Button type="button" variant="ghost" size="sm" className="tw:ms-auto" onClick={() => navigate("/plans")}><Icon name="open_in_new" size="sm" />All payments</Button>
      </div>
      {r.loading && !r.data ? <Loading rows={3} /> : r.error && !r.data ? <Failed what="Invoices and payments didn't load." onRetry={r.reload} /> : !items.length
        ? <EmptyBlock icon="receipt_long" title={state ? "Nothing in this state." : "No invoices or payments yet."}>Stripe's invoices for this business appear here once payments are switched on.</EmptyBlock>
        : <>
          <Table aria-label="Invoices and payments">
            <TableHeader>
              <TableRow><TableHead className="tw:ps-6">What</TableHead><TableHead className="tw:hidden tw:md:table-cell">Date</TableHead><TableHead>Status</TableHead>
                <TableHead className="tw:text-end">Amount</TableHead><TableHead className="tw:pe-6">Documents</TableHead></TableRow>
            </TableHeader>
            <TableBody>
              {items.map((x) => { const v = invoiceRow(x, zone); return (
                <TableRow key={v.key}>
                  <TableCell className="tw:ps-6 tw:py-3 tw:whitespace-normal">
                    <div className="tw:font-medium">{v.what}</div>
                    <div className="tw:text-sm tw:text-muted-foreground">{v.ref && `${v.ref}, `}<span className="tw:md:hidden">{v.date}</span></div>
                  </TableCell>
                  <TableCell className="tw:hidden tw:md:table-cell">{v.date}</TableCell>
                  <TableCell><StatusBadge tone={badge(v.tone)}>{v.status}</StatusBadge></TableCell>
                  <TableCell className="tw:text-end tw:tabular-nums">{v.amount}{v.paid && <div className="tw:text-xs tw:text-muted-foreground">{v.paid}</div>}</TableCell>
                  <TableCell className="tw:pe-6">
                    <div className="tw:flex tw:flex-wrap tw:gap-1">
                      {v.docs.length === 0 && <span className="tw:text-muted-foreground">None</span>}
                      {v.docs.map((d) => (d.url
                        ? <Button key={d.url} asChild variant="link" size="sm" className="tw:h-auto tw:px-0"><a href={d.url} target="_blank" rel="noreferrer"><Icon name="description" size="sm" />{d.label}</a></Button>
                        : links[d.documentId] ? <Button key={d.documentId} asChild variant="link" size="sm" className="tw:h-auto tw:px-0"><a href={links[d.documentId]} target="_blank" rel="noreferrer"><Icon name="open_in_new" size="sm" />Open {d.ref}</a></Button>
                        : <Button key={d.documentId} type="button" variant="link" size="sm" className="tw:h-auto tw:px-0" onClick={() => setDoc(d)}><Icon name="description" size="sm" />{d.label}</Button>))}
                    </div>
                  </TableCell>
                </TableRow>); })}
            </TableBody>
          </Table>
          <Pager view={pagerView(total, offset, PAGE)} busy={r.loading} onPrev={() => setOffset(Math.max(0, offset - PAGE))} onNext={() => setOffset(offset + PAGE)} />
        </>}
      {doc && <ConfirmPopup title={`Open ${doc.label.toLowerCase()} ${doc.ref}?`} icon="description" tint="calm" confirmLabel="Make a link" busyLabel="Making the link"
        what={[["link", "A fresh signed link to the printable page, for 7 days."], ["history", "Opening it is recorded with your reason."]]}
        reason={{ label: "Reason", min: 3, max: 300, rows: 1, placeholder: "Why you're opening it" }} errorText={refusedWords}
        onConfirm={({ reason }) => act("zella_admin_document_link", { p_document: doc.documentId, p_reason: reason })}
        after={(res) => {
          if (res?.link_ready && typeof res.url === "string" && /^https:\/\//.test(res.url)) { setLinks((m) => ({ ...m, [doc.documentId]: res.url })); return null; }
          return { stay: true, message: "The document page's address isn't set up yet, so no link was made." };
        }} onClose={() => setDoc(null)} />}
    </Part>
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
    <ListRow key={x.key} icon={x.kind === "extra_location" ? "location_on" : "call"} title={x.what} text={x.next}
      side={<>
        <StatusBadge tone={badge(x.tone)}>{x.label}</StatusBadge>
        {x.decide && (x.decide.canDecide ? <>
          <Button type="button" variant="ghost" size="sm" onClick={() => onDecide({ row: x.decide.row, approve: false })}>Decline</Button>
          <Button type="button" variant="outline" size="sm" onClick={() => onDecide({ row: x.decide.row, approve: true })}>{paymentsOff ? "Approve as dry run" : "Approve"}</Button>
        </> : <span className="tw:text-sm tw:text-muted-foreground">{x.decide.who}</span>)}
      </>} />
  );
  const pg = extrasPaging(b, added);
  const more = (which) => pg[which].more && (
    <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm tw:text-muted-foreground"><span>{pg[which].shown} of {pg[which].total}</span>
      <Button type="button" variant="outline" size="sm" onClick={() => onMore(which)} disabled={Boolean(paging.busy)}>{paging.busy === which ? "Loading…" : "Show more"}</Button></div>
  );
  return (
    <Part icon="add_location_alt" title="Extra locations and numbers" collapsible narrow={narrow}>
      {bill.loading && !b ? <Loading rows={3} /> : bill.error && !b ? <Failed what="Extra locations and numbers didn't load." onRetry={bill.reload} /> : <>
        <Sub aside="Requests can be decided here or in Needs attention">Open {pg.open.total}</Sub>
        {open.length ? <div className="tw:flex tw:flex-col tw:divide-y">{open.map(row)}</div> : <Muted>Nothing open.</Muted>}
        {more("open")}
        <Sub>Closed {pg.closed.total}</Sub>
        {closed.length ? <div className="tw:flex tw:flex-col tw:divide-y">{closed.map(row)}</div> : <Muted>Nothing closed yet.</Muted>}
        {more("closed")}
        {paging.error && <Muted role="alert">{paging.error}</Muted>}
      </>}
    </Part>
  );
}

// ---------- the billing timeline: newest first, who acted as a role (B4) ----------
// refresh: a decision on this tab; page: the business page's own read, so its Refresh reads the timeline again too
function Timeline({ businessId, zone, narrow, refresh = 0, page = null }) {
  const [limit, setLimit] = useState(6);
  const t = useLoad(() => rpc("zella_admin_billing_timeline", { p_business_id: businessId, p_limit: limit, p_offset: 0 }), [businessId, limit, refresh, page]);
  const items = Array.isArray(t.data?.items) ? t.data.items : null;
  const total = Number(t.data?.total ?? 0);
  return (
    <Part icon="history" title="Billing timeline" meta="Newest first" collapsible narrow={narrow}>
      {t.loading && !t.data ? <Loading rows={3} /> : t.error && !t.data ? <Failed what="The timeline didn't load." onRetry={t.reload} /> : !items.length
        ? <Muted>Nothing yet. Payments, plan changes, decisions and reminders appear here with who acted.</Muted>
        : <>
          <KitTimeline items={items.map((e, i) => { const v = timelineRow(e, zone); return { key: `${e.at}-${i}`, title: v.what, meta: [v.by, v.when].filter(Boolean).join(", "), tone: v.tone }; })} />
          <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:text-sm tw:text-muted-foreground"><span>{items.length} of {total}</span>
            {total > items.length && <Button type="button" variant="outline" size="sm" onClick={() => setLimit(limit + 6)}>Show older</Button>}</div>
        </>}
    </Part>
  );
}
