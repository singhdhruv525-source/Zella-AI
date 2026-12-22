// Renew plan (settings/billing/renew), the business owner's prepaid renewal in the CRM (D-217, D-218). The owner
// approved the mock-up on 21 Dec 2026, with the add-ons as a compact list (a switch per row, the price on the right,
// what the plan includes on one line). Built from the owner's shadcn UI Kit (Pricing 2: Monthly and Yearly tabs above
// plan cards; an order summary card), with Zella Voice tokens only.
//   Automatic payment is on for everyone by default, so there is nothing to pay here then; an owner who turned it off
//   renews from 7 days before the renewal date; a paused business pays here to turn everything back on at once.
//   Every price comes from the server (billing-api renewal_checkout); the page sends codes only and the server prices
//   the choice again, rebuilds the "I agree" words and refuses anything else. Paying opens the same glass checkout as
//   every other payment (Stripe's own card fields; "Payment confirmed" only when our server says so).
//   Only the business's owner renews and pays (TEN-9, D-271); anyone else reads a short note.
import { lazy, Suspense, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatDate } from "../lib/format.js";
import { getBillingApi } from "./billingApi.js";
import { consentHash } from "./addons.js";
import { addonCodes, addonRows, billedWords, canRenew, choiceProblem, choiceSignature, daysWords, firstChoice, focusPriceAlert, intervalNote, priceAlertShown, priceChangedWords, priceOf, quoteView, readCheckout, renewalAsPayment, renewalConsent, summaryOf, usd, yearlySaving } from "./renewalModel.js";
import { autopayConsentText } from "../../supabase/functions/_shared/paymentConsent.js";

const GlassCheckout = lazy(() => import("./GlassCheckout.jsx"));

const TAP = "tw:min-h-[var(--zella-tap-min)]";
// literal class names, so Tailwind sees each one
const TINT = {
  core: "tw:bg-[var(--zella-plan-core-tint)] tw:text-[var(--zella-plan-core-ink)]",
  nova: "tw:bg-[var(--zella-plan-nova-tint)] tw:text-[var(--zella-plan-nova-ink)]",
  apex: "tw:bg-[var(--zella-plan-apex-tint)] tw:text-[var(--zella-plan-apex-ink)]",
  custom: "tw:bg-[var(--zella-plan-custom-tint)] tw:text-[var(--zella-plan-custom-ink)]",
};
const day = (v) => (v ? formatDate(v) : "");
const newKey = () => `renew-${(globalThis.crypto?.randomUUID?.() ?? `${Date.now()}${Math.random().toString(36).slice(2)}`).replace(/[^A-Za-z0-9_-]/g, "")}`.slice(0, 100);
const REPLACE_TRIES = 3;
const REPLACE_WAIT_MS = 2000;
const SERVER_WORDS = (err) => (typeof err?.words === "string" && err.words ? err.words : "Something went wrong. Please try again.");

// "$499" then a small "/mo" (or "/yr"); never "a month" on this screen
function Price({ cents, unit, size = "lg" }) {
  const big = size === "lg" ? "tw:text-[length:var(--zella-text-xl)] tw:font-semibold" : "tw:font-medium";
  return <span className="tw:whitespace-nowrap tw:tabular-nums"><span className={big}>{usd(cents)}</span><span className="tw:text-sm tw:text-muted-foreground">{unit}</span></span>;
}

function PlanCard({ plan, interval, selected, current, onSelect, disabled }) {
  const cents = priceOf(plan, interval);
  const unit = interval === "yearly" ? "/yr" : "/mo";
  const saving = interval === "yearly" && plan.monthly && plan.yearly ? plan.monthly * 12 - plan.yearly : 0;
  const offered = Number.isSafeInteger(cents) && cents > 0;
  return (
    <button type="button" disabled={disabled || !offered} onClick={onSelect} aria-pressed={selected}
      className={`tw:flex tw:h-full tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:bg-card tw:p-5 tw:text-left tw:transition-shadow ${selected ? "tw:border-[var(--zella-live)] tw:ring-2 tw:ring-[var(--zella-live)]" : "tw:border-border tw:hover:shadow-[var(--zella-shadow-sm)]"} tw:disabled:opacity-60`}>
      <span className="tw:flex tw:items-center tw:justify-between tw:gap-2">
        <span className={`tw:inline-flex tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-full)] tw:px-2.5 tw:py-0.5 tw:text-sm tw:font-semibold ${TINT[plan.tier] ?? TINT.custom}`}>{plan.tier === "custom" ? "Custom" : plan.name}</span>
        {current && <StatusBadge tone="info">Your plan</StatusBadge>}
      </span>
      <span className="tw:grid tw:gap-0.5">
        {offered ? <Price cents={cents} unit={unit} /> : <span className="tw:text-sm tw:text-muted-foreground">Not offered {interval === "yearly" ? "yearly" : "monthly"}</span>}
        <span className="tw:min-h-5 tw:text-sm tw:text-muted-foreground">
          {plan.agreed ? "Agreed with Zella Voice" : interval === "yearly" ? <>Billed yearly{saving > 0 && <>, <span className="tw:text-[var(--zella-success)]">save {usd(saving)}</span></>}</> : "Billed monthly"}
        </span>
      </span>
      {plan.lines.length > 0 && (
        <ul className="tw:grid tw:gap-1.5 tw:text-sm tw:text-muted-foreground">
          {plan.lines.map((l) => <li key={l} className="tw:flex tw:gap-2"><Icon name="check" size="sm" />{l}</li>)}
        </ul>
      )}
      <span className={`tw:mt-auto tw:inline-flex ${TAP} tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border tw:text-sm tw:font-medium ${selected ? "tw:border-transparent tw:bg-primary tw:text-primary-foreground" : "tw:border-border"}`}>
        {selected ? "Chosen" : `Choose ${plan.name}`}
      </span>
    </button>
  );
}

function EnterpriseCard({ onContact }) {
  return (
    <div className="tw:flex tw:h-full tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:bg-[var(--zella-subtle)] tw:p-5">
      <span className={`tw:inline-flex tw:w-fit tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-full)] tw:px-2.5 tw:py-0.5 tw:text-sm tw:font-semibold ${TINT.custom}`}>Enterprise</span>
      <p className="tw:text-base tw:font-medium">For enterprise needs, contact Zella Voice</p>
      <p className="tw:text-sm tw:text-muted-foreground">Many locations, large teams or high call volume. We agree a plan with you; there is nothing to pay here.</p>
      <Button variant="outline" className={`tw:mt-auto ${TAP}`} onClick={onContact}><Icon name="mail" size="sm" />Contact Zella Voice</Button>
    </div>
  );
}

// the compact add-on list (owner, 21 Dec 2026): icon, name, one line, the price on the right, a switch
// D-331: an add-on that keeps running starts on and is charged in the renewal; switched off, it says when it stops
function AddonRow({ addon, interval, on, onToggle, disabled }) {
  const id = `renew-addon-${addon.code}`;
  const cents = (interval === "yearly" ? addon.monthly * 12 : addon.monthly) * (addon.quantity ?? 1);
  return (
    <div className={`tw:flex tw:min-h-[64px] tw:items-center tw:gap-3 tw:px-4 tw:py-3 ${on ? "tw:bg-[var(--zella-primary-soft)]/40" : ""}`}>
      <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={addon.icon} size="sm" /></span>
      <label htmlFor={id} className="tw:grid tw:min-w-0 tw:flex-1 tw:cursor-pointer tw:gap-0.5">
        <span className="tw:text-base tw:font-medium">{addon.name}{addon.quantity > 1 ? ` (${addon.quantity})` : ""}</span>
        {addon.desc && <span className="tw:text-sm tw:text-muted-foreground">{addon.desc}</span>}
        {addon.running && on && <span className="tw:text-sm tw:text-muted-foreground">You have this now. It renews with your plan.</span>}
        {addon.running && !on && <span className="tw:text-sm tw:text-[var(--zella-warning)]">Stops on {day(addon.stopsAt)}</span>}
      </label>
      <span className="tw:shrink-0 tw:text-sm tw:font-medium tw:tabular-nums">+{usd(cents)}{interval === "yearly" ? "/yr" : "/mo"}</span>
      <span className={`tw:grid ${TAP} tw:shrink-0 tw:place-items-center`}>
        <Switch id={id} checked={on} disabled={disabled} onCheckedChange={onToggle} aria-label={`${addon.name}, ${on ? "added" : "not added"}`} />
      </span>
    </div>
  );
}

// what Stripe already bills with the plan: a row that says how many, with no switch (it isn't chosen here)
function BilledRow({ item, interval }) {
  return (
    <div className="tw:flex tw:min-h-[64px] tw:items-center tw:gap-3 tw:bg-[var(--zella-primary-soft)]/40 tw:px-4 tw:py-3">
      <span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={item.icon} size="sm" /></span>
      <div className="tw:grid tw:min-w-0 tw:flex-1 tw:gap-0.5">
        <span className="tw:text-base tw:font-medium">{item.name}</span>
        <span className="tw:text-sm tw:text-muted-foreground">{billedWords(item)}</span>
      </div>
      <span className="tw:shrink-0 tw:text-sm tw:font-medium tw:tabular-nums">+{usd(item.minor)}{interval === "yearly" ? "/yr" : "/mo"}</span>
    </div>
  );
}

function PackCard({ pack, onBuy }) {
  return (
    <div className={`tw:flex ${TAP} tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:p-3`}>
      <span aria-hidden="true" className="tw:grid tw:size-9 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={pack.resource === "texts" ? "sms" : pack.resource === "emails" ? "mail" : "timer"} size="sm" /></span>
      <span className="tw:grid tw:flex-1"><span className="tw:text-base tw:font-medium">{pack.label}</span><span className="tw:text-sm tw:text-muted-foreground tw:tabular-nums">{usd(pack.price_cents)}, one time</span></span>
      <Button size="sm" variant="outline" className={TAP} onClick={onBuy}>Buy</Button>
    </div>
  );
}

// when the choice starts, from the server's answer for it (starts, starts_at, due_at, the unused days credited)
function ChangeNote({ c, summary }) {
  const { plan, change, starts, startsAt, dueAt, creditDays, currentName } = summary;
  const now = starts === "now";
  const words = now
    ? c.kind === "resume" ? `${plan.name} starts as soon as you pay. Next due date ${day(dueAt)}.`
      : `${plan.name} starts today. Next due date ${day(dueAt)}.${summary.creditMinor ? ` The unused time of ${currentName} is taken off${creditDays ? ` (${daysWords(creditDays)})` : ""}.` : ""}`
    : change === "same" ? `${plan.name} renews ${day(startsAt)}. Next due date ${day(dueAt)}.`
      : change === "downgrade" ? `Your current plan stays until ${day(startsAt)}. ${plan.name} starts then.`
        : `${plan.name} starts ${day(startsAt)}. Next due date ${day(dueAt)}.`;
  return <p className={`tw:flex tw:gap-2 tw:rounded-[var(--zella-radius-note)] tw:p-3 tw:text-sm ${now ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : "tw:bg-[var(--zella-subtle)] tw:text-foreground"}`}><Icon name={change === "downgrade" ? "schedule" : "bolt"} size="sm" />{words}</p>;
}

// D-350, CodeAnt on #934: Stripe's exact total while it is asked for (a polite status) or after it failed (an alert, with
// Try again); shown in the Summary and in the phone and tablet bar, each tied to its disabled Pay
// CodeAnt on #934 (5006248708): the compact one, in the phone and tablet bar, is short, so the bar stays low; when the
// exact total failed it is the alert, with Try again. The page note above the bar has the long words and no live role.
// Try again stays mounted, disabled, while asking again, so focus stays on it.
// live: the note is announced (status while asking, alert when it failed); the long words above the phone bar are
// plain text, because the bar's note with Try again is the one announced (CodeAnt nitpick on #934)
function QuoteNote({ id, summary, onRetry, compact = false, live = true }) {
  const failed = summary.quoteFailed;
  const words = failed ? (compact ? "Exact total unavailable." : summary.quoteWords)
    : (compact ? "Getting the exact total" : "Getting the exact total from Stripe, the payment service.");
  return (
    <div id={id} role={!live ? undefined : failed ? "alert" : "status"} className={`tw:text-sm ${compact ? "tw:flex tw:flex-wrap tw:items-center tw:gap-x-3" : "tw:grid tw:gap-2"} ${failed ? "tw:text-destructive" : "tw:text-muted-foreground"}`}>
      <p>{words}</p>
      {failed && onRetry && <Button variant="outline" className={TAP} disabled={summary.quoteRetrying} aria-busy={summary.quoteRetrying || undefined} onClick={onRetry}>Try again</Button>}
    </div>
  );
}

function Summary({ c, summary, interval, onPay, onAutopay, paying, onRetryQuote }) {
  const { plan, planMinor, lines, stops, totalMinor, unit, creditMinor, creditDays, currentName } = summary;
  const now = summary.starts === "now";
  const starts = now ? (c.kind === "resume" ? "As soon as you pay" : "Today") : day(summary.startsAt);
  return (
    <Card className="tw:sticky tw:top-4">
      <CardHeader>
        <CardTitle>Summary</CardTitle>
        <CardDescription>{now ? (c.kind === "resume" ? "From the day you pay" : "From today") : `From ${day(summary.startsAt)}`}, one {interval === "yearly" ? "year" : "month"}</CardDescription>
      </CardHeader>
      <CardContent className="tw:grid tw:gap-3">
        <div className="tw:flex tw:justify-between tw:gap-3 tw:text-base"><span>{plan.name}, {interval}</span><Price cents={planMinor} unit={unit} size="sm" /></div>
        {lines.map((l) => <div key={l.code} className="tw:flex tw:justify-between tw:gap-3 tw:text-sm tw:text-muted-foreground"><span>{l.name}</span><span className="tw:tabular-nums">+{usd(l.minor)}{unit}</span></div>)}
        {stops.map((l) => <div key={l.code} className="tw:flex tw:justify-between tw:gap-3 tw:text-sm tw:text-muted-foreground"><span>{l.name}</span><span>Stops {day(l.stopsAt)}</span></div>)}
        {creditMinor > 0 && (
          <div className="tw:flex tw:justify-between tw:gap-3 tw:text-sm tw:text-[var(--zella-success)]">
            <span>Unused time of {currentName}{creditDays ? ` (${daysWords(creditDays)})` : ""}</span><span className="tw:tabular-nums">{summary.exact ? `minus ${usd(creditMinor)}` : summary.quoteFailed ? "Exact amount unavailable" : "Getting the exact amount"}</span>
          </div>
        )}
        <Separator />
        <div className="tw:flex tw:items-baseline tw:justify-between tw:gap-3"><span className="tw:text-base tw:font-semibold">Total today</span><span className="tw:text-[length:var(--zella-text-xl)] tw:font-semibold tw:tabular-nums">{summary.exact ? usd(totalMinor) : "–"}</span></div>
        {!summary.exact && <QuoteNote id="renew-quote-summary" summary={summary} onRetry={onRetryQuote} />}
        <ChangeNote c={c} summary={summary} />
        <dl className="tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-3 tw:gap-y-1 tw:text-sm">
          <dt className="tw:text-muted-foreground">Starts</dt><dd className="tw:text-right">{starts}</dd>
          {summary.dueAt && <><dt className="tw:text-muted-foreground">Next due date</dt><dd className="tw:text-right">{day(summary.dueAt)}</dd></>}
        </dl>
      </CardContent>
      <CardFooter className="tw:grid tw:gap-3">
        <Button className={`tw:w-full ${TAP}`} disabled={paying || !c.paymentsLive || !summary.exact} aria-describedby={summary.exact ? undefined : "renew-quote-summary"} onClick={onPay}>{summary.exact ? `Pay ${usd(totalMinor)}` : "Pay"}</Button>
        {!c.paymentsLive && <p className="tw:text-sm tw:text-muted-foreground">Paying online isn&apos;t on yet. Nothing is charged here.</p>}
        <div className="tw:flex tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-note)] tw:border tw:border-border tw:p-3">
          <span className={`tw:grid ${TAP} tw:place-items-center`}><Switch id="renew-autopay" checked={false} onCheckedChange={onAutopay} aria-label="Automatic payment" /></span>
          <label htmlFor="renew-autopay" className="tw:grid tw:gap-0.5 tw:pt-2.5 tw:text-sm">
            <span className="tw:font-medium">Turn automatic payment back on</span>
            <span className="tw:text-muted-foreground">Your card is charged at each renewal from then on, so you never need to come back here.</span>
          </label>
        </div>
        <p className="tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" /> Paid securely with Stripe, the payment service. Card details never reach Zella Voice.</p>
      </CardFooter>
    </Card>
  );
}

// a phone gets a bottom sheet, wider screens a dialog
function usePhone() {
  const q = "(max-width: 640px)";
  const [phone, setPhone] = useState(() => typeof window !== "undefined" && !!window.matchMedia?.(q).matches);
  useEffect(() => {
    const m = window.matchMedia?.(q);
    if (!m) return undefined;
    const on = () => setPhone(m.matches);
    m.addEventListener("change", on);
    return () => m.removeEventListener("change", on);
  }, []);
  return phone;
}

// Changing automatic payment either way asks for consent in a pop-up (owner, 20 Dec 2026; D-329). The words the owner
// ticks are exactly autopayConsentText(on); the server rebuilds them, checks their sha256 and records them. One key per
// value, so a retry never changes it twice.
export function AutopayConsent({ kind, open, onClose, api, businessId, card, renewsAt }) {
  const phone = usePhone();
  const [ok, setOk] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const keys = useRef({});
  const on = kind !== "off";
  // closing forgets the tick and any answer, so the next open asks again from the start
  const close = (changed) => { setOk(false); setError(null); onClose(changed); };
  const which = card ? `Your card ending ${card}` : "Your saved card";
  const title = on ? "Turn automatic payment back on?" : "Turn off automatic payment?";
  const lead = on ? `${which} is charged automatically at each renewal${renewsAt ? `, starting ${day(renewsAt)}` : ""}.` : "Your card will no longer be charged by itself.";
  const points = on
    ? [["event_repeat", "Charged on each renewal date for your plan and add-ons."], ["toggle_off", "You can turn it off again at any time in Billing."]]
    : [["event", "You pay before each renewal, from 7 days before your renewal date."], ["phone_disabled", "If it isn't paid by the renewal date, your AI receptionist stops answering until you pay."], ["mail", "We remind you 7 days before each renewal."]];
  async function go() {
    setBusy(true); setError(null);
    keys.current[kind] ??= newKey().replace("renew-", "autopay-");
    try {
      await api.autopayChangeWithConsent(businessId, { on, key: keys.current[kind] });
      close(true);
    } catch (err) {
      setError(err?.code === "NO_SAVED_CARD" ? "Automatic payment needs a working saved card. Update your card first. Nothing was changed." : `${SERVER_WORDS(err)} Nothing was changed.`.replace(/Nothing was changed\. Nothing was changed\./, "Nothing was changed."));
    } finally { setBusy(false); }
  }
  const content = (
    <div className="tw:grid tw:gap-4">
      <ul className="tw:m-0 tw:grid tw:list-none tw:gap-3 tw:p-0">
        {points.map(([icon, text]) => <li key={text} className="tw:flex tw:gap-3 tw:text-base"><span aria-hidden="true" className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span><span className="tw:pt-1.5">{text}</span></li>)}
      </ul>
      <label className={`tw:flex ${TAP} tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-note)] tw:border tw:border-border tw:p-3 tw:text-sm`}>
        <Checkbox checked={ok} onCheckedChange={(v) => setOk(Boolean(v))} className="tw:mt-0.5 tw:size-5" /><span>{autopayConsentText(on)}</span>
      </label>
      {error && <p role="alert" className="tw:rounded-[var(--zella-radius-note)] tw:bg-[var(--zella-danger-bg)] tw:p-3 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>}
    </div>
  );
  // the safe choice comes first and keeps focus; the change needs the tick
  const buttons = (
    <>
      <Button variant={on ? "outline" : "default"} className={`${TAP} tw:w-full tw:sm:w-auto`} onClick={() => close(false)} autoFocus>{on ? "Cancel" : "Keep it on"}</Button>
      <Button variant={on ? "default" : "outline"} className={`${TAP} tw:w-full tw:sm:w-auto`} disabled={!ok || busy} onClick={go}>{on ? "Turn on" : "Turn off automatic payment"}</Button>
    </>
  );
  if (phone) {
    return (
      <Sheet open={open} onOpenChange={(v) => !v && close(false)}>
        <SheetContent side="bottom" className="tw:rounded-t-[var(--zella-radius-card)] tw:p-5">
          <SheetHeader className="tw:p-0"><SheetTitle>{title}</SheetTitle><SheetDescription>{lead}</SheetDescription></SheetHeader>
          {content}
          <SheetFooter className="tw:flex-col-reverse tw:gap-2 tw:p-0">{buttons}</SheetFooter>
        </SheetContent>
      </Sheet>
    );
  }
  return (
    <Dialog open={open} onOpenChange={(v) => !v && close(false)}>
      <DialogContent className="tw:sm:max-w-[520px]">
        <DialogHeader><DialogTitle>{title}</DialogTitle><DialogDescription>{lead}</DialogDescription></DialogHeader>
        {content}
        <DialogFooter className="tw:gap-2">{buttons}</DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

function Note({ icon, title, body, children }) {
  return (
    <Card className="tw:mx-auto tw:w-full tw:max-w-[560px]">
      <CardHeader>
        <span aria-hidden="true" className="tw:grid tw:size-10 tw:place-items-center tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
        <CardTitle>{title}</CardTitle>
        {body && <CardDescription>{body}</CardDescription>}
      </CardHeader>
      {children}
    </Card>
  );
}

function Loading() {
  return (
    <div className="tw:grid tw:gap-4" role="status" aria-label="Loading your renewal">
      <Skeleton className="tw:h-8 tw:w-64" />
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">{[0, 1, 2, 3].map((i) => <Skeleton key={i} className="tw:h-72" />)}</div>
    </div>
  );
}

// Paid: the server's own figures for the period paid for
function Paid({ renewal, plan, onGo, headingRef }) {
  return (
    <Card className="tw:mx-auto tw:w-full tw:max-w-[560px]">
      <CardHeader className="tw:items-center tw:text-center">
        <span className="tw:mx-auto tw:inline-flex tw:size-12 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-full)] tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]"><Icon name="check_circle" /></span>
        <CardTitle><h1 ref={headingRef} tabIndex={-1} className="tw:outline-none">Paid. Thank you</h1></CardTitle>
        <CardDescription>{plan ? `${plan.name}, billed ${renewal?.interval === "yearly" ? "yearly" : "monthly"}.` : "Your plan is renewed."} Your AI receptionist keeps answering.</CardDescription>
      </CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-base">
        {Number.isSafeInteger(renewal?.amount_minor) && <div className="tw:flex tw:justify-between"><span>Paid</span><span className="tw:tabular-nums">{usd(renewal.amount_minor)}</span></div>}
        {renewal?.period_start && <div className="tw:flex tw:justify-between"><span>From</span><span>{day(renewal.period_start)}</span></div>}
        {renewal?.period_end && <div className="tw:flex tw:justify-between"><span>Next due date</span><span>{day(renewal.period_end)}</span></div>}
      </CardContent>
      <CardFooter className="tw:flex-wrap tw:justify-center tw:gap-2">
        <Button variant="outline" className={TAP} onClick={() => onGo?.("settings/billing/invoices")}>See invoices and payments</Button>
        <Button className={TAP} onClick={() => onGo?.("today")}>Back to Today</Button>
      </CardFooter>
    </Card>
  );
}

const PACK_UNIT = { minutes: "minutes", texts: "texts", emails: "emails" };

export default function RenewPlanPage({ workspace, onGo, api: given = null }) {
  const businessId = workspace?.id ?? null;
  const owner = canRenew(workspace?.role);
  const [api, setApi] = useState(given);
  const [load, setLoad] = useState({ status: "loading" });
  const [tries, setTries] = useState(0);
  const [choice, setChoice] = useState(null);
  const [packs, setPacks] = useState([]);
  const [card, setCard] = useState(null);
  const [dialog, setDialog] = useState(null);
  const [step, setStep] = useState("choose");   // choose, pay, paid
  const [renewal, setRenewal] = useState(null);
  // one idempotency key per choice (tier, interval, add-ons and what the server's answer was for): a new choice, after
  // "Change my choice" too, is a new checkout, never the old one's key (CodeAnt on #905)
  const key = useRef({ sig: null, value: newKey() });
  const stepHeading = useRef(null);
  const [replacing, setReplacing] = useState(null);   // null, "waiting" (asking again) or "stuck" (still closing)
  // D-350: Stripe's exact total for an upgrade renewing early ({ for: "tier|interval", quote } or { for, words } on a failure)
  const [quote, setQuote] = useState(null);
  const [quoteTries, setQuoteTries] = useState(0);
  // D-350, CodeAnt on #934: the choice whose total moved at Pay (PRICE_CHANGED): the choose step explains it
  const [priceChanged, setPriceChanged] = useState(null);
  // each PRICE_CHANGED is a new episode; the alert takes focus once per episode (CodeAnt on PR 936)
  const [priceEpisode, setPriceEpisode] = useState(0);
  const priceFocused = useRef(null);
  // re-render when a quote runs out (valid_until), so it is asked for again and Pay is never on with an old figure
  const [clock, setClock] = useState(() => Date.now());
  // the note is for the choose step it sent the owner back to: it goes once they go on to pay again
  useEffect(() => { if (step === "pay") setPriceChanged(null); }, [step]);
  // CodeAnt on #934: when PRICE_CHANGED sends the owner back to choose, focus moves to the changed-total alert
  const priceAlert = useRef(null);
  const retryQuote = useCallback(() => { setQuote((q) => (q ? { ...q, retrying: true } : q)); setQuoteTries((t) => t + 1); }, []);
  const checkoutId = useRef(null);

  useEffect(() => { if (!given) getBillingApi().then(setApi); }, [given]);
  useEffect(() => {
    if (!api || !owner || !businessId) return undefined;
    let alive = true;
    api.renewalCheckout(businessId).then((raw) => {
      if (!alive) return;
      const c = readCheckout(raw);
      if (!c) return setLoad({ status: "error", words: "We couldn't read your renewal. Please try again." });
      setLoad({ status: "ok", c });
      if (c.plans.length) setChoice(firstChoice(c));
    }, (err) => { if (alive) setLoad({ status: "error", words: SERVER_WORDS(err) }); });
    // packs and the card ending are extras: the page works without them
    api.addonCatalog?.(businessId).then((list) => { if (alive && Array.isArray(list)) setPacks(list.filter((p) => PACK_UNIT[p?.resource] && Number.isSafeInteger(p?.price_cents) && p.price_cents > 0)
      .map((p) => ({ ...p, label: `${Number(p.quantity).toLocaleString("en-US")} ${PACK_UNIT[p.resource]}` }))); }, () => {});
    api.cardSummary?.(businessId).then((s) => { if (alive) setCard(s?.card?.last4 ?? null); }, () => {});
    return () => { alive = false; };
  }, [api, owner, businessId, tries]);

  const c = load.status === "ok" ? load.c : null;
  const quoteKey = choice ? `${choice.tier}|${choice.interval}` : null;
  // eslint-disable-next-line react-hooks/exhaustive-deps -- clock re-reads the quote's valid_until against now
  const base = useMemo(() => (c && choice ? summaryOf(c, choice, quote?.for === quoteKey ? quote.quote : null) : null), [c, choice, quote, quoteKey, clock]);
  const qv = quoteView(base, quote, quoteKey, clock);
  const validUntil = quote?.for === quoteKey ? quote?.quote?.valid_until : null;
  useEffect(() => {
    const until = validUntil ? Date.parse(validUntil) : NaN;
    if (!Number.isFinite(until)) return undefined;
    const t = setTimeout(() => setClock(Date.now()), Math.max(0, Math.min(until - Date.now() + 50, 2 ** 31 - 1)));
    return () => clearTimeout(t);
  }, [validUntil]);
  const summary = qv.failed ? { ...base, quoteWords: qv.words, quoteFailed: true, quoteRetrying: qv.retrying } : base;
  // focus the price-changed alert once it is on screen, also when the exact total arrives later (CodeAnt nitpick on #934)
  const priceShown = priceAlertShown({ step, priceChanged, quoteKey, exact: Boolean(summary?.exact) });
  // once per episode: picking another plan and coming back doesn't take the focus again (CodeAnt on PR 936)
  useEffect(() => {
    if (!focusPriceAlert({ shown: priceShown, episode: priceEpisode, focused: priceFocused.current })) return;
    priceFocused.current = priceEpisode;
    priceAlert.current?.focus();
  }, [priceShown, priceEpisode]);
  const { needsQuote } = qv;
  const quoteTier = choice?.tier, quoteInterval = choice?.interval;
  // CodeAnt on #934 (5006536336): keyed on the fetch key too, so a quote that arrived already expired (or ran out while
  // the page still needed one) is asked for again; quoteAuto marks that automatic ask, and one more expired answer is a
  // failure with Try again (renewalModel quoteView), never a loop
  const quoteFetchKey = qv.fetchKey, quoteAuto = qv.auto;
  useEffect(() => {
    if (!needsQuote || !api?.renewalQuote) return undefined;
    let alive = true;
    const forKey = quoteKey;
    api.renewalQuote(businessId, quoteTier, quoteInterval).then((q) => { if (alive) { setClock(Date.now()); setQuote(q ? { for: forKey, quote: q, auto: quoteAuto } : { for: forKey, words: "We couldn't get the exact total right now. You weren't charged." }); } },
      (err) => { if (alive) setQuote({ for: forKey, words: SERVER_WORDS(err) }); });
    return () => { alive = false; };
  }, [needsQuote, quoteFetchKey, quoteAuto, api, businessId, quoteKey, quoteTier, quoteInterval, quoteTries]);
  const consent = summary ? renewalConsent(summary.totalMinor) : null;

  // A waiting checkout of an earlier choice is cancelled with Stripe first ("replacing"): asked again a few times, then
  // said in words with Try again (never a second payment)
  const start = useCallback(async () => {
    const sig = choiceSignature(c, choice);
    if (key.current.sig !== sig) key.current = { sig, value: key.current.sig === null && !key.current.used ? key.current.value : newKey() };
    key.current.used = true;
    const body = { tier: choice.tier, interval: choice.interval, addons: addonCodes(c, choice), key: key.current.value, consentHash: await consentHash(consent) };
    for (let attempt = 0; ; attempt++) {
      let r;
      try { r = await api.renewalStart(businessId, body); }
      catch (err) {
        // D-350: Stripe's total moved since the owner agreed: the new figure is shown and they agree again
        // CodeAnt on #934: the choose step says the total changed (the new total from the server's quote); the agreement is
        // part of the pay step, so it is unticked again when the owner comes back to it
        if (err?.code === "PRICE_CHANGED" && err.quote) {
          const k = `${choice.tier}|${choice.interval}`;
          setQuote({ for: k, quote: err.quote }); setClock(Date.now()); setPriceChanged(k); setPriceEpisode((n) => n + 1); setStep("choose");
        }
        if (err?.code !== "CHECKOUT_REPLACING") { setReplacing(null); throw err; }
        r = { status: "replacing" };
      }
      if (r?.status !== "replacing") {
        setReplacing(null);
        checkoutId.current = r?.checkout_id ?? null;
        return r?.status === "paid" ? { status: "processing" } : r;
      }
      if (attempt >= REPLACE_TRIES) {
        setReplacing("stuck");
        throw Object.assign(new Error("CHECKOUT_REPLACING"), { code: "CHECKOUT_REPLACING" });
      }
      setReplacing("waiting");
      await new Promise((ok) => { setTimeout(ok, REPLACE_WAIT_MS); });
    }
  }, [api, businessId, c, choice, consent]);
  const confirm = useCallback(async () => {
    const r = await api.renewalStatus(businessId, checkoutId.current);
    const out = renewalAsPayment(r);
    if (out.stopped) key.current = { sig: null, value: newKey() };   // that checkout ended without a payment: paying again is a new one
    if (out.payment.status === "confirmed") setRenewal(r);
    return out;
  }, [api, businessId]);

  // the new step's heading takes the focus when the pay or paid step replaces the choose step (CodeAnt on #905)
  useEffect(() => { if (step !== "choose") stepHeading.current?.focus(); }, [step]);

  function afterAutopay(changed) {
    setDialog(null);
    if (changed) { setLoad({ status: "loading" }); setTries((n) => n + 1); }   // the server's answer again: the page follows it
  }

  if (!owner) {
    return <Note icon="lock" title="Only the business owner can renew the plan" body="Ask your owner to open Billing and subscription. They get a reminder before each renewal." />;
  }
  if (!api || load.status === "loading") return <Loading />;
  if (load.status === "error") {
    return (
      <Note icon="error" title="We couldn't open your renewal" body={load.words}>
        <CardFooter><Button className={TAP} onClick={() => { setLoad({ status: "loading" }); setTries((n) => n + 1); }}>Try again</Button></CardFooter>
      </Note>
    );
  }
  if (step === "paid") return <Paid renewal={renewal} plan={c.plans.find((p) => p.tier === renewal?.tier)} onGo={onGo} headingRef={stepHeading} />;
  if (c.kind === "autopay_on") {
    return (
      <>
        <Note icon="event_available" title="Nothing to pay right now" body={`Automatic payment is on. Your plan renews${c.renewsAt ? ` on ${day(c.renewsAt)}` : " on its renewal date"} and is charged to ${card ? `your card ending ${card}` : "your saved card"}.`}>
          <CardContent className="tw:grid tw:gap-2 tw:text-base">
            <div className="tw:flex tw:items-center tw:justify-between"><span>Automatic payment</span><StatusBadge tone="success">On</StatusBadge></div>
          </CardContent>
          <CardFooter className="tw:flex-wrap tw:gap-2">
            <Button variant="outline" className={TAP} onClick={() => setDialog("off")}>Manage payment</Button>
            <Button variant="ghost" className={TAP} onClick={() => onGo?.("settings/billing/plan")}>Change plan</Button>
          </CardFooter>
        </Note>
        <AutopayConsent kind="off" open={dialog === "off"} onClose={afterAutopay} api={api} businessId={businessId} card={card} renewsAt={c.renewsAt} />
      </>
    );
  }
  if (c.kind === "not_yet") {
    return <Note icon="schedule" title="Renewing opens soon" body={`You can renew from ${c.opensAt ? day(c.opensAt) : "7 days before your renewal date"}. Your plan renews${c.renewsAt ? ` on ${day(c.renewsAt)}` : " on its renewal date"}. Nothing is charged until you pay.`} />;
  }
  if (c.kind === "no_plan") {
    return <Note icon="info" title="There's no plan to renew here" body="Your plan isn't one that renews on this page. Contact Zella Voice if this looks wrong." />;
  }
  if (c.kind === "pay_invoice") {
    return (
      <Note icon="receipt_long" title="Pay your open bill to turn everything back on" body="Your plan has an unpaid bill. Paying it turns your AI receptionist back on at once. You weren't charged here.">
        <CardFooter><Button className={TAP} onClick={() => onGo?.(`settings/billing/pay/${encodeURIComponent(c.invoiceId)}`)}>Open the bill</Button></CardFooter>
      </Note>
    );
  }
  if (!choice) return <Note icon="error" title="We couldn't price this choice" body="Choose another plan, or try again in a minute. You weren't charged." />;
  // a choice the page can't price keeps the choose step, with the problem said where the total would be (CodeAnt on #905)
  const problem = summary ? null : choiceProblem(c, choice);
  const shownPlan = summary?.plan ?? c.plans.find((p) => p.tier === choice.tier) ?? c.plans[0];

  const paused = c.kind === "resume";
  const interval = choice.interval;
  const { paid: paidAddons, included } = addonRows(c, choice.tier);
  const saving = yearlySaving(c.plans);
  const yearlyOffered = c.plans.some((p) => p.yearly);
  const monthlyOffered = c.plans.some((p) => p.monthly);
  // only the two intervals the page knows; a plan that isn't sold for the one chosen is said inline (choiceProblem)
  const chooseInterval = (v) => { if (v === "monthly" || v === "yearly") setChoice((x) => ({ ...x, interval: v })); };
  const autopayDialog = <AutopayConsent kind="on" open={dialog === "on"} onClose={afterAutopay} api={api} businessId={businessId} card={card} renewsAt={c.renewsAt ?? c.periodStart} />;

  if (step === "pay" && summary) {
    const glass = {
      title: `${summary.plan.name}, ${interval}`, subtitle: paused ? "Starts as soon as you pay" : `From ${day(c.periodStart)}`,
      lines: [[`${summary.plan.name}, ${interval}`, usd(summary.planMinor), "workspace_premium"], ...summary.lines.map((l) => [l.name, usd(l.minor), "add_circle"])],
      totalLabel: "Total today", amountMinor: summary.totalMinor, currency: "usd",
    };
    return (
      <div className="tw:grid tw:gap-4">
        <Button variant="ghost" className={`tw:w-fit ${TAP}`} onClick={() => setStep("choose")}><Icon name="arrow_back" size="sm" />Change my choice</Button>
        <h1 ref={stepHeading} tabIndex={-1} className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:outline-none">Pay for {summary.plan.name}</h1>
        <Suspense fallback={<Loading />}>
          <GlassCheckout summary={glass} payment={{ status: "waiting", checkout_available: true }} kind="intent" consentText={consent}
            payLabel={`Pay ${usd(summary.totalMinor)}`} saveNote="This card is used for this payment only."
            words={{ confirmed: { label: "Payment confirmed", body: "Thank you. Your receipt is in Billing." },
              ...(replacing === "waiting" ? { submitting: { label: "Replacing your earlier checkout…", body: "One moment. You won't be charged twice." } } : {}),
              ...(replacing === "stuck" ? { server: { label: "Your earlier checkout is still closing", body: "Try again in a minute. You weren't charged.", action: "Try again" } } : {}) }}
            start={start} confirm={confirm}
            // a refusal that trying again can't change offers the way out instead
            refusedActions={{
              PLAN_CHANGE_OPEN: { label: "Go to Plan changes", onClick: () => onGo?.("settings/billing/changes") },
              PAY_INVOICE: { label: "See your bills", onClick: () => onGo?.("settings/billing/invoices") },
              CHECKOUT_CLOSED: { label: "Go to Billing", onClick: () => onGo?.("settings/billing/plan") },
              ...Object.fromEntries(["EXTRAS_KEEP_INTERVAL", "NOT_OFFERED", "ADDON_NOT_OFFERED", "ADDON_INCLUDED", "ADDON_ACTIVE"]
                .map((code) => [code, { label: "Change my choice", onClick: () => setStep("choose") }])),
            }}
            onPayment={(p) => { if (p?.status === "confirmed") setStep("paid"); }}
            mount={api.mountPayment ? (slots, opts) => api.mountPayment(slots, opts) : undefined} />
        </Suspense>
      </div>
    );
  }

  return (
    <div className={`tw:grid tw:gap-6 ${summary && !summary.exact ? "tw:pb-44" : "tw:pb-28"} tw:lg:pb-0`}>
      <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
        <div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">{paused ? "Pay to resume" : "Renew your plan"}</h1>
          <p className="tw:text-base tw:text-muted-foreground">{paused ? "Choose a plan and add-ons. Paying turns everything back on at once." : c.custom ? "Your plan renews as agreed with Zella Voice. Add what you need." : "Keep your plan or choose another one, and add what you need."}</p>
        </div>
        {!c.custom && yearlyOffered && monthlyOffered && !intervalNote(c) && (
          <Tabs value={interval} onValueChange={chooseInterval}>
            <TabsList className="tw:h-11">
              <TabsTrigger value="monthly" className={TAP}>Monthly</TabsTrigger>
              <TabsTrigger value="yearly" className={TAP}>Yearly {saving ? <StatusBadge tone="success">{`save ${saving}%`}</StatusBadge> : null}</TabsTrigger>
            </TabsList>
          </Tabs>
        )}
      </div>

      {intervalNote(c) && <p className="tw:max-w-[80ch] tw:text-sm tw:text-muted-foreground">{intervalNote(c)}</p>}

      {priceShown && priceChangedWords(summary.totalMinor) && (
        <Alert role="alert" ref={priceAlert} tabIndex={-1} className="tw:outline-none tw:focus-visible:ring-2 tw:focus-visible:ring-ring">
          <Icon name="info" size="sm" />
          <AlertTitle className="tw:line-clamp-none">The total changed</AlertTitle>
          <AlertDescription>{priceChangedWords(summary.totalMinor)}</AlertDescription>
        </Alert>
      )}

      {paused ? (
        <Alert variant="destructive">
          <Icon name="error" size="sm" />
          <AlertTitle className="tw:line-clamp-none">{c.since ? `Your AI receptionist stopped answering on ${day(c.since)}` : "Your AI receptionist stopped answering"}</AlertTitle>
          <AlertDescription>Calls are being forwarded to your own phone and automations are paused. Paying now turns them back on at once. You can also choose a smaller plan.</AlertDescription>
        </Alert>
      ) : (
        <Alert>
          <Icon name="event" size="sm" />
          <AlertTitle className="tw:line-clamp-none">You turned off automatic payment, so you pay before each renewal</AlertTitle>
          <AlertDescription>Your plan renews {day(c.periodStart)}. Pay by then to keep your AI receptionist answering; if it isn&apos;t paid by {day(c.periodStart)}, it stops answering until you pay.
            <button type="button" className={`tw:mt-1 tw:block ${TAP} tw:font-medium tw:underline tw:underline-offset-4`} onClick={() => setDialog("on")}>Turn automatic payment back on</button>
          </AlertDescription>
        </Alert>
      )}

      <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <div className="tw:grid tw:gap-8">
          <section aria-labelledby="renew-plans" className="tw:grid tw:gap-3">
            <h2 id="renew-plans" className="tw:text-lg tw:font-semibold">Plan</h2>
            <div className={`tw:grid tw:gap-4 tw:sm:grid-cols-2 ${c.custom ? "" : "tw:xl:grid-cols-4"}`}>
              {c.plans.map((p) => <PlanCard key={p.tier} plan={p} interval={interval} selected={p.tier === choice.tier} current={p.tier === c.current.tier}
                onSelect={() => setChoice((x) => ({ ...x, tier: p.tier }))} />)}
              {!c.custom && <EnterpriseCard onContact={() => onGo?.("settings/help/tickets")} />}
            </div>
          </section>

          {problem && (
            <Alert variant="destructive" role="status">
              <Icon name="error" size="sm" />
              <AlertTitle className="tw:line-clamp-none">This choice can&apos;t be paid</AlertTitle>
              <AlertDescription>{problem}</AlertDescription>
            </Alert>
          )}

          {summary && (c.otherItems.length > 0 || paidAddons.length > 0 || included.length > 0 || summary.nowIncluded.length > 0 || summary.ending.length > 0) && (
            <section aria-labelledby="renew-addons" className="tw:grid tw:gap-3">
              <div>
                <h2 id="renew-addons" className="tw:text-lg tw:font-semibold">Add-ons</h2>
                <p className="tw:text-sm tw:text-muted-foreground">Extras on top of {summary.plan.name}, charged with each renewal.{paidAddons.length > 0 && " Use the switches to choose what renews."}</p>
              </div>
              <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
                {c.otherItems.map((a, i) => (
                  <div key={`billed:${a.code}`}>
                    {i > 0 && <Separator />}
                    <BilledRow item={a} interval={interval} />
                  </div>
                ))}
                {paidAddons.map((a, i) => (
                  <div key={a.code}>
                    {(i > 0 || c.otherItems.length > 0) && <Separator />}
                    <AddonRow addon={a} interval={interval} on={choice.addons.includes(a.code)}
                      onToggle={(v) => setChoice((x) => ({ ...x, addons: v ? [...new Set([...x.addons, a.code])] : x.addons.filter((code) => code !== a.code) }))} />
                  </div>
                ))}
                {included.length > 0 && (
                  <div className={`tw:flex tw:items-start tw:gap-2 ${paidAddons.length ? "tw:border-t" : ""} tw:bg-[var(--zella-subtle)] tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground`}>
                    <Icon name="check_circle" size="sm" className="tw:mt-0.5 tw:shrink-0" />
                    <span>Included in {summary.plan.name}: {included.map((a) => a.name).join(", ")}</span>
                  </div>
                )}
                {summary.nowIncluded.length > 0 && (
                  <div className={`tw:flex tw:items-start tw:gap-2 tw:border-t tw:bg-[var(--zella-success-bg)] tw:px-4 tw:py-3 tw:text-sm tw:text-[var(--zella-success)]`}>
                    <Icon name="check_circle" size="sm" className="tw:mt-0.5 tw:shrink-0" />
                    <span>Now included in {summary.plan.name}: {summary.nowIncluded.map((a) => a.name).join(", ")}. You aren&apos;t charged for {summary.nowIncluded.length === 1 ? "it" : "them"} separately.</span>
                  </div>
                )}
                {summary.ending.map((a) => (
                  <div key={a.code} className="tw:flex tw:items-start tw:gap-2 tw:border-t tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">
                    <Icon name="info" size="sm" className="tw:mt-0.5 tw:shrink-0" />
                    <span>{a.name} isn&apos;t part of {summary.plan.name}, so it stops on {day(a.stopsAt)}.</span>
                  </div>
                ))}
              </Card>
            </section>
          )}

          {packs.length > 0 && (
            <section aria-labelledby="renew-packs" className="tw:grid tw:gap-3">
              <div>
                <h2 id="renew-packs" className="tw:text-lg tw:font-semibold">Packs</h2>
                <p className="tw:text-sm tw:text-muted-foreground">One time top ups, used within 90 days. Each is bought on its own with your saved card.</p>
              </div>
              <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
                {packs.map((p) => <PackCard key={p.code} pack={p} onBuy={() => onGo?.(`settings/billing/pack/${encodeURIComponent(p.code)}`)} />)}
              </div>
            </section>
          )}
        </div>

        {/* phones and tablets: the long words of a failed exact total, above the bar (the Summary card has them on a computer);
            Try again is only in the bar, so a phone shows one (CodeAnt on #934) */}
        <div className="tw:lg:hidden">{summary && !summary.exact && summary.quoteFailed && <QuoteNote id="renew-quote-page" summary={summary} live={false} />}</div>

        <div className="tw:hidden tw:lg:block">
          {summary
            ? <Summary c={c} summary={summary} interval={interval} onPay={() => setStep("pay")} onAutopay={() => setDialog("on")} paying={false} onRetryQuote={retryQuote} />
            : <Note icon="error" title={`${shownPlan?.name ?? "This plan"}, ${interval}`} body={problem} />}
        </div>
      </div>

      {/* phone and tablet: the total in a bar at the bottom */}
      {/* above the CRM's phone tab bar (and its strip) and the safe area; outside the phone layout those are 0 and the
          bar sits on the safe area itself (CodeAnt on #905) */}
      <div data-renew-bar className="tw:fixed tw:inset-x-0 tw:z-10 tw:flex tw:items-center tw:justify-between tw:gap-3 tw:border-t tw:border-border tw:bg-card tw:px-4 tw:pt-4 tw:shadow-[var(--zella-shadow-pop)] tw:lg:hidden"
        style={{ bottom: "calc(var(--pn-bar-h, 0px) + var(--pn-safe, 0px) + var(--pn-strip-h, 0px))",
          paddingBottom: "calc(16px + max(0px, env(safe-area-inset-bottom, 0px) - var(--pn-safe, 0px)))" }}>
        {summary
          ? <div className="tw:grid tw:min-w-0 tw:gap-1"><span className="tw:block tw:text-sm tw:text-muted-foreground">Total today</span><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{summary.exact ? usd(summary.totalMinor) : "–"}</span>
            {!summary.exact && <QuoteNote id="renew-quote-bar" summary={summary} onRetry={retryQuote} compact />}</div>
          : <span className="tw:text-sm tw:text-muted-foreground">{problem}</span>}
        <Button className={TAP} disabled={!c.paymentsLive || !summary?.exact} aria-describedby={summary && !summary.exact ? "renew-quote-bar" : undefined} onClick={() => setStep("pay")}>{summary?.exact ? `Pay ${usd(summary.totalMinor)}` : "Pay"}</Button>
      </div>
      {autopayDialog}
    </div>
  );
}
