// Billing, Plan and usage (D-379; owner approved 25 Dec 2026): what the business pays Zella Voice. For the business's owner only: every read and change here is answered
// by the database or billing-api to the owner alone (TEN-9), and money only ever moves on Stripe's pages or the payment pages under Settings, with their own agreement.
import { useEffect, useRef, useState } from "react";
import { AlertDialog, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle } from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StateView } from "@/components/zv/StateView.jsx";
import { cn } from "@/lib/utils";
import { Icon } from "@/Icon";
import { autopayConsentText } from "../../../supabase/functions/_shared/paymentConsent.js";
import { useLoad } from "../../BusinessShared";
import { useUsage } from "../../UsageLive";
import { formatDate, formatMonthDay } from "../../lib/format";
import { zoneDay } from "../../lib/time.js";
import { useStopped } from "../../paymentStopContext";
import { navigate } from "../../router";
import { call } from "../../siva/useDraft";
import { getBillingApi } from "../billingApi";
import { autopayOffRule, autopayWords } from "../payState.js";
import { payPageAddress } from "../payRedirect.js";
import { useCardUpdate } from "../useCardUpdate";
import { BuyMore, TopUpPanel } from "./Panels";
import { RESOURCES, count, failedInvoice, invoiceRows, pace, planCard, sources, topUps, usageCard, usd } from "./billingModel";
import { Act, BIG, Bars, Box, Dot, H, Line, MUTED, NOTE, Part, Pill, Ring, Rows3, Small, Split, Tile, Tip } from "./parts";

const newKey = () => (globalThis.crypto?.randomUUID?.() ?? `${Date.now()}-${Math.random().toString(36).slice(2)}`).replace(/[^A-Za-z0-9_-]/g, "");
const said = (err) => err?.words ?? err?.message ?? "Something went wrong. Please try again.";
const BRAND = { visa: "Visa", mastercard: "Mastercard", amex: "American Express", discover: "Discover", diners: "Diners Club", jcb: "JCB", unionpay: "UnionPay" };
const cardName = (card) => (card ? `${BRAND[card.brand] ?? "Card"} ending in ${card.last4}` : "");
const KIND_TINT = { plan: "info", addons: "success", packs: "coral", setup: "warning", other: "ink" };

// The plan, its price and what can be done about it. Changing and canceling keep their own pages, with their own steps and words (Settings, Billing)
function PlanTile({ overview, tz, base }) {
  const p = planCard(overview, (v) => formatDate(v, tz));
  if (!p) return <Card className="tw:gap-4 tw:py-5"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:px-5"><span className="tw:text-sm">Your plan</span><p className={cn("tw:m-0 tw:text-sm", MUTED)}>Your plan hasn&apos;t been set up yet. The Zella Voice team sets it with you before your first payment.</p></CardContent></Card>;
  return (
    <Card className="tw:gap-4 tw:py-5"><CardContent className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:px-5">
      <span className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-sm">{p.name}<Pill t={p.tone}>{p.label}</Pill></span>
      <p className={BIG}>{p.price}<Small>{p.per}</Small></p><p className={NOTE}>{p.line}</p>
      <div className="tw:mt-auto tw:flex tw:gap-2 tw:pt-1 tw:[&>*]:flex-1 tw:[&>*]:px-3"><Button type="button" className={H} onClick={() => navigate(`${base}/settings/billing/changes`)}>Change plan</Button><Button type="button" variant="outline" className={H} onClick={() => navigate(`${base}/settings/billing/cancellation`)}>Cancel plan</Button></div>
    </CardContent></Card>
  );
}

function UsageTiles({ overview, tz }) {
  const renews = overview?.period?.to ? `, renews ${formatMonthDay(zoneDay(overview.period.to, tz))}` : "";
  return RESOURCES.map((r) => { const u = usageCard(r, overview?.usage?.[r]);
    if (!u.ready) return <Tile key={r} icon={u.icon} tint={u.tint} label={u.title} value="–" note={u.note} />;
    return <Tile key={r} icon={u.icon} tint={u.tint === "danger" ? "danger" : u.tint} label={u.title} value={count(u.left)} unit={`left of ${count(u.included)}`} badge={u.badge && <Pill t={u.badge[0]}>{u.badge[1]}</Pill>}
      note={`${count(u.used)} used${u.over > 0 ? `, ${count(u.over)} over` : ""}${renews}`}><Line v={u.percent} t={u.tint} label={`${u.percent}% of ${u.title.toLowerCase()} used`} /></Tile>; });
}

function MinutesBySource({ overview, days, tz, onBuy }) {
  const u = usageCard("minutes", overview?.usage?.minutes), rows = sources(overview, "minutes", (v) => formatMonthDay(zoneDay(v, tz)));
  const tip = u.ready ? pace(days.data?.days, u.left, overview?.period?.days_left) : null;
  return (
    <Box title="Minutes by source" sub="Used in this order" action={onBuy && <Act onClick={() => onBuy("minutes")}>Buy more</Act>}>
      {!u.ready ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>{u.note}</p> : <>
        <p className={BIG}>{count(u.left)}<Small>minutes left</Small></p>
        <Split parts={[...rows.map((r) => [r.left, r.tint]), [u.used, "plain"]]} />
        <Rows3 items={[...rows.map((r) => [r.label, r.note, count(r.left), r.tint]), ["Used", "This period", count(u.used), "plain"]]} />
        {tip && <Tip icon="trending_up" tint={tip.short ? "warning" : "info"}>{tip.text}</Tip>}
      </>}
    </Box>
  );
}

function MinutesByDay({ days, tz }) {
  return (
    <Box title="Minutes used" sub="By day, this period"><Part state={days} what="Your minutes by day" rows={5}>{(d) => {
      const list = Array.isArray(d.days) ? d.days : [];
      if (!list.length) return <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Starts with your first billing period.</p>;
      const today = list[list.length - 1], before = list[list.length - 2], isToday = today.day === zoneDay(new Date(), tz), diff = before ? today.minutes - before.minutes : null;
      return <>
        <p className={BIG}>{count(today.minutes)}<Small>{isToday ? "today" : `on ${formatMonthDay(today.day)}`}{diff == null ? "" : diff === 0 ? ", the same as the day before" : `, ${count(Math.abs(diff))} ${diff > 0 ? "more" : "fewer"} than the day before`}</Small></p>
        <Bars data={list.map((x) => [String(Number(x.day.slice(8))), x.minutes])} every={Math.max(0, Math.ceil(list.length / 8) - 1)} label={`Minutes used each day from ${formatMonthDay(list[0].day)} to ${formatMonthDay(today.day)}: ${list.map((x) => `${formatMonthDay(x.day)}, ${count(x.minutes)}`).join("; ")}`} />
      </>;
    }}</Part></Box>
  );
}

function PeriodCharges({ charges }) {
  return (
    <Box title="Charges this period" sub="Invoiced by Zella Voice"><Part state={charges} what="Your charges" rows={5}>{(c) => {
      const items = (Array.isArray(c.items) ? c.items : []).filter((i) => i.minor > 0), total = Number(c.total_minor) || 0;
      if (!items.length) return <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Nothing invoiced in this period yet.</p>;
      return <><Ring value={usd(total)} label="so far" parts={items.map((i) => [i.label, i.minor, KIND_TINT[i.kind] ?? "ink"])} />
        <Rows3 items={items.map((i) => [i.label, total ? `${Math.round((i.minor / total) * 100)}%` : "", usd(i.minor), KIND_TINT[i.kind] ?? "ink"])} /></>;
    }}</Part></Box>
  );
}

function Invoices({ invoices, charges, tz, onPay }) {
  const [all, setAll] = useState(false);
  return (
    <Card className="tw:gap-0 tw:pb-2"><div className="tw:px-6 tw:pb-4"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Invoices</h2><p className={cn(NOTE, "tw:pt-1.5")}>From Zella Voice, newest first</p></div>
      <div className={invoices.data ? "" : "tw:px-6 tw:pb-4"}><Part state={invoices} what="Your invoices" rows={4}>{(list) => {
        const rows = invoiceRows(list, charges.data?.invoices, (v) => formatDate(v, tz)), shown = all ? rows : rows.slice(0, 6);
        if (!rows.length) return <p className={cn("tw:m-0 tw:px-6 tw:pb-4 tw:text-sm", MUTED)}>No invoices yet.</p>;
        const Get = ({ r }) => (r.pdf ? <Button asChild variant="ghost" size="icon" className="tw:size-11"><a href={r.pdf} target="_blank" rel="noopener noreferrer" aria-label={`Download invoice ${r.number}`}><Icon name="download" size="sm" /></a></Button> : null);
        return <>
          <Table className="tw:max-md:hidden"><TableHeader><TableRow className="tw:border-y tw:bg-[var(--zella-alt)] tw:hover:bg-[var(--zella-alt)]">{["Invoice", "Date", "Description", "Status", "Amount"].map((h, i) => <TableHead key={h} className={cn("tw:h-11 tw:text-xs", MUTED, !i && "tw:ps-6", i === 4 && "tw:text-end")}>{h}</TableHead>)}<TableHead><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
            <TableBody>{shown.map((r) => <TableRow key={r.id}><TableCell className="tw:py-2 tw:ps-6 tw:font-medium">{r.number}</TableCell><TableCell className={MUTED}>{r.date}</TableCell><TableCell>{r.description}</TableCell><TableCell><Pill t={r.tone}>{r.label}</Pill></TableCell><TableCell className="tw:text-end tw:font-medium tw:tabular-nums">{r.amount}</TableCell>
              <TableCell className="tw:w-0 tw:pe-4"><span className="tw:flex tw:min-h-11 tw:items-center tw:justify-end tw:gap-1">{r.payable && <Button type="button" variant="outline" className={H} onClick={() => onPay(r.id)}>Pay now</Button>}<Get r={r} /></span></TableCell></TableRow>)}</TableBody></Table>
          <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:px-6 tw:py-0 tw:md:hidden">{shown.map((r) => <li key={r.id} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:text-sm"><span><span className="tw:block tw:font-medium">{r.description === "–" ? `Invoice ${r.number}` : r.description}</span><span className={NOTE}>{r.date}, {r.label.toLowerCase()}</span></span>
            <span className="tw:flex tw:items-center tw:gap-1 tw:tabular-nums">{r.amount}{r.payable && <Button type="button" variant="outline" className={H} onClick={() => onPay(r.id)}>Pay now</Button>}<Get r={r} /></span></li>)}</ul>
          {rows.length > 6 && <div className="tw:px-6 tw:pt-2"><Button type="button" variant="ghost" className={H} onClick={() => setAll((v) => !v)}>{all ? "Show fewer" : `Show all ${rows.length}`}</Button></div>}
        </>;
      }}</Part></div>
    </Card>
  );
}

// The saved card, as Stripe has it (brand, last four digits and its end date; nothing else is ever stored or shown), and Auto pay with the words the owner agrees to (D-329)
function PaymentMethod({ api, workspace, overview, card, autopay, update, onNotice, stopped }) {
  const [ask, setAsk] = useState(null), [busy, setBusy] = useState(false), [error, setError] = useState(""), key = useRef(null);
  const ap = autopay.data, known = typeof ap?.on === "boolean", canSwitch = known && ap.subscribed !== false && ap.payments_live !== false && !ap.pending && !stopped, needCard = ask?.on && (ap?.has_card === false || !card.data);
  async function set(on) {
    if (busy) return; setBusy(true); setError(""); key.current = key.current ?? newKey();
    try {
      let last = await api.autopaySet(workspace.id, on, key.current); key.current = null; setAsk(null);
      // Stripe's own event makes the change, so the page looks again until it is through
      for (let i = 0; i < 6 && last?.pending; i++) { await new Promise((r) => setTimeout(r, 600 * (i + 1))); last = (await api.autopayStatus(workspace.id).catch(() => null)) ?? last; }
      await autopay.reload(); onNotice(last?.pending ? "Saved. The change shows here in a moment." : on ? "Automatic payment is on." : "Automatic payment is off.");
    } catch (err) { key.current = null; setError(said(err)); } finally { setBusy(false); }
  }
  return (
    <Box title="Payment method" action={!stopped && <Act disabled={update.busy} onClick={update.run}>{update.busy ? "Opening Stripe…" : card.data ? "Change" : "Add card"}</Act>}>
      <Part state={{ ...card, data: card.error ? null : card.data === null && !card.loading ? false : card.data }} what="Your saved card" rows={3}>{(c) => (c
        ? <div className="tw:relative tw:flex tw:h-40 tw:flex-col tw:justify-between tw:overflow-hidden tw:rounded-xl tw:bg-primary tw:p-5 tw:text-primary-foreground tw:[&>div]:relative"><span aria-hidden="true" className="tw:absolute tw:-top-20 tw:-right-16 tw:size-56 tw:rounded-full tw:bg-[var(--zella-live)] tw:opacity-70 tw:blur-3xl" />
          <div className="tw:flex tw:items-start tw:justify-between"><span className="tw:text-sm">Card on file</span><span className="tw:rounded tw:border tw:border-current tw:px-1.5 tw:text-xs tw:font-semibold tw:uppercase">{BRAND[c.brand] ?? "Card"}</span></div>
          <div className="tw:flex tw:items-end tw:justify-between"><span className="tw:text-lg tw:tracking-widest tw:tabular-nums"><span aria-hidden="true">•••• •••• •••• </span><span className="tw:sr-only">Ending in </span>{c.last4}</span>{c.exp_month && c.exp_year && <span className="tw:text-sm tw:tabular-nums"><span className="tw:sr-only">Expires </span>{String(c.exp_month).padStart(2, "0")}/{String(c.exp_year).slice(-2)}</span>}</div></div>
        : <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No card saved yet. Your card is added with your first payment.</p>)}</Part>
      {update.error && <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{update.error}</p>}
      <p className={NOTE}>Cards are added and changed on Stripe&apos;s secure page.</p>
      <Label className="tw:cursor-pointer tw:font-normal"><span className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-4"><span>Automatic payment<span className={cn(NOTE, "tw:block tw:pt-1")}>{autopay.error ? "We couldn't check this. Try again in a moment." : !known ? "Checking…" : ap.pending ? "Changing…" : ap.payments_live === false ? "Payments aren't switched on yet." : ap.on ? autopayWords(ap.email_live === true, cardName(card.data) || "your saved card").onText : "You pay each bill yourself."}</span></span>
        <Switch checked={known && ap.on} disabled={!canSwitch || busy} onCheckedChange={(on) => { setError(""); setAsk({ on }); }} /></span></Label>
      {ask && <AlertDialog open onOpenChange={(o) => !o && !busy && setAsk(null)}><AlertDialogContent className="zv"><AlertDialogHeader><AlertDialogTitle>{ask.on ? "Turn automatic payment on?" : "Turn automatic payment off?"}</AlertDialogTitle>
        <AlertDialogDescription asChild><div className="tw:flex tw:flex-col tw:gap-3 tw:text-sm">{ask.on ? <p className="tw:m-0">{needCard ? "Automatic payment needs a saved card that works. Update your card first." : `We'll charge ${cardName(card.data) ? `your ${cardName(card.data)}` : "your saved card"} on each renewal date.`}</p>
          : <><p className="tw:m-0">{autopayWords(ap?.email_live === true).offText}</p><p className="tw:m-0">{autopayOffRule(overview?.plan?.billing_interval)}</p></>}
          {!needCard && <p className="tw:m-0 tw:rounded-lg tw:bg-[var(--zella-alt)] tw:p-3 tw:text-foreground">{autopayConsentText(ask.on)}</p>}{error && <p role="alert" className="tw:m-0 tw:text-[var(--zella-danger)]">{error}</p>}</div></AlertDialogDescription></AlertDialogHeader>
        <AlertDialogFooter><AlertDialogCancel className={H} disabled={busy}>{ask.on ? "Keep it off" : "Keep it on"}</AlertDialogCancel>{needCard ? <Button type="button" className={H} disabled={update.busy} onClick={() => { setAsk(null); update.run(); }}>Update card</Button>
          : <Button type="button" className={H} disabled={busy} onClick={() => set(ask.on)}>{busy ? "Saving…" : ask.on ? "Turn on" : "Turn off"}</Button>}</AlertDialogFooter></AlertDialogContent></AlertDialog>}
    </Box>
  );
}

function TopUps({ overview, tz, onEdit }) {
  const rows = topUps(overview, { monthOf: (v) => zoneDay(v, tz).slice(0, 7), now: new Date() });
  return (
    <Box title="Automatic top up" sub="Buys a pack before you run out" action={onEdit && <Act onClick={() => onEdit()}>Edit</Act>}>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0 tw:text-sm">{rows.map((r) => <li key={r.resource} className="tw:flex tw:flex-col tw:gap-3"><span className="tw:flex tw:items-center tw:gap-3"><Dot icon={r.icon} tint={r.tint} /><span className="tw:min-w-0 tw:flex-1">{r.title}<span className={cn(NOTE, "tw:block tw:pt-0.5")}>{r.note}</span></span><Pill t={r.on ? "success" : "plain"}>{r.on ? "On" : "Off"}</Pill></span>
        {r.on && r.cap != null && <span className="tw:flex tw:flex-col tw:gap-2 tw:ps-12">{r.spent != null && <Line v={r.cap ? (r.spent / r.cap) * 100 : 0} t={r.tint} label={`${usd(r.spent)} of the ${usd(r.cap)} monthly limit used`} />}<span className={cn("tw:flex tw:justify-between tw:text-xs", MUTED)}><span>Monthly limit</span><span className="tw:tabular-nums">{r.spent != null ? <><b className="tw:font-semibold tw:text-foreground">{usd(r.spent)}</b> of {usd(r.cap)}</> : usd(r.cap)}</span></span></span>}</li>)}</ul>
    </Box>
  );
}

export function PlanUsage({ workspace, base, refreshKey, onNotice, panel, setPanel }) {
  const tz = workspace.timezone, stopped = useStopped(), [api, setApi] = useState(null), [bump, setBump] = useState(0), k = `${refreshKey}:${bump}`;
  useEffect(() => { let alive = true; getBillingApi().then((a) => { if (alive) setApi(a); }); return () => { alive = false; }; }, []);
  const usage = useUsage(workspace, k), overview = usage.data;
  const ask = (work) => async () => { if (!api) return undefined; return work(api); };   // undefined while the client loads: the part keeps its loading look
  const invoices = useLoad(ask((a) => a.invoices(workspace.id)), [workspace.id, k, api]);
  const card = useLoad(ask((a) => a.cardSummary(workspace.id)), [workspace.id, k, api]);
  const autopay = useLoad(ask((a) => a.autopayStatus(workspace.id)), [workspace.id, k, api]);
  const days = useLoad(() => call("zella_billing_usage_days", { p_business_id: workspace.id }), [workspace.id, k, overview?.usage?.minutes?.used]);
  const charges = useLoad(() => call("zella_billing_period_charges", { p_business_id: workspace.id }), [workspace.id, k]);
  const update = useCardUpdate(api, workspace.id);
  const pay = (path) => window.location.assign(payPageAddress(`${base}/settings/billing/${path}`, workspace.id, window.location.search));

  if (usage.state === "hidden") return <StateView state="denied" title="Plan and usage are for the business owner" detail="Only the owner can see the plan, prices and usage. Ask them, or contact Zella Voice support." />;
  if (!overview) return usage.state === "failed" ? <StateView state="error" title="Your plan and usage didn't load" /> : <StateView state="loading" rows={6} />;
  const failed = !stopped && failedInvoice(invoices.data), live = autopay.data?.payments_live !== false;
  return (
    <>
      {usage.state === "failed" && <div role="alert" className="tw:rounded-xl tw:border tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)] tw:p-4 tw:text-sm">Showing the last usage we loaded. We couldn&apos;t refresh it.</div>}
      {failed && <div role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-xl tw:border tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)] tw:p-5"><Icon name="credit_card_off" className="tw:text-[var(--zella-danger)]" />
        <p className="tw:m-0 tw:min-w-60 tw:flex-1 tw:text-sm"><b className="tw:block tw:font-semibold">Your payment of {usd(failed.amount_due_minor, { always: true })} didn&apos;t go through</b><span className="tw:block tw:pt-1">{failed.payable ? "Pay it now or update your card to keep your plan active." : "Update your card to keep your plan active."}</span></p>
        <div className="tw:flex tw:flex-wrap tw:gap-2"><Button type="button" variant="outline" className={cn(H, "tw:bg-card")} disabled={update.busy} onClick={update.run}>Update card</Button>{failed.payable && <Button type="button" className={H} onClick={() => pay(`pay/${encodeURIComponent(failed.id)}`)}>Pay now</Button>}</div></div>}
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:md:gap-6 tw:xl:grid-cols-4"><PlanTile overview={overview} tz={tz} base={base} /><UsageTiles overview={overview} tz={tz} /></div>
      <div className="tw:grid tw:items-stretch tw:gap-6 tw:lg:grid-cols-3"><MinutesBySource overview={overview} days={days} tz={tz} onBuy={stopped ? null : (r) => setPanel({ kind: "buy", resource: r })} /><MinutesByDay days={days} tz={tz} /><PeriodCharges charges={charges} /></div>
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]"><Invoices invoices={invoices} charges={charges} tz={tz} onPay={(id) => pay(`pay/${encodeURIComponent(id)}`)} />
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">{api && <PaymentMethod api={api} workspace={workspace} overview={overview} card={card} autopay={autopay} update={update} onNotice={onNotice} stopped={stopped} />}<TopUps overview={overview} tz={tz} onEdit={stopped ? null : () => setPanel({ kind: "topup" })} /></div></div>
      {panel?.kind === "buy" && <BuyMore overview={overview} card={cardName(card.data)} live={live} first={panel.resource} tz={tz} onClose={() => setPanel(null)} onPay={(code) => pay(`pack/${encodeURIComponent(code)}`)} />}
      {panel?.kind === "topup" && <TopUpPanel workspace={workspace} overview={overview} onClose={() => setPanel(null)} onSaved={(m) => { setPanel(null); onNotice(m); setBump((n) => n + 1); }} />}
    </>
  );
}
