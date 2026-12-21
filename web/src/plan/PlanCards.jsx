// Choose a plan (Create Business step 2, and the business's Billing tab): the owner approved mock-up create-plan
// (15 Dec 2026, "yes i apprrove the plan and pricing mockups"), built from the owner's shadcn UI Kit Pricing Table 4:
// Billing tabs, a radio list of the plans beside a card for the chosen plan, and Compare plans. Every price and limit is
// the price list's (options); what the plan sets for the later steps is the database's read of the same price list
// (zella_plan_step_next_steps, plan/nextSteps.js). Nothing here is typed by hand. Keyboard: the kit's radio group and
// tabs (arrows, Home and End move and select).
import { useEffect, useId, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { tabsListVariants } from "@/components/ui/tabs";
import { cn } from "@/lib/utils";
import { RadioGroup as RadioGroupPrimitive } from "radix-ui";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "../Icon";
import { supabase } from "../supabase";
import { PLAN_KEYS, billingNote, cardView, compareRows, minimumText, priceListLabel } from "./planModel.js";
import { nextRowsFor, readNextSteps } from "./nextSteps.js";
import { tierLabel, webCrmLine } from "../lib/tiers.js";

// Monthly or Yearly is a choice, so it is a radio group (CodeAnt on #848), drawn as the approved mock-up's tabs: the kit's
// tab list and the trigger's look, with "checked" where the tab has "active" (components/ui/tabs.jsx)
const SEGMENT = cn(
  "tw:relative tw:inline-flex tw:flex-1 tw:cursor-pointer tw:items-center tw:justify-center tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:border tw:border-transparent tw:px-4 tw:py-1 tw:text-base tw:font-medium tw:whitespace-nowrap tw:text-foreground/60 tw:motion-safe:transition-all tw:hover:text-foreground tw:focus-visible:border-ring tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:focus-visible:outline-1 tw:focus-visible:outline-ring tw:disabled:pointer-events-none tw:disabled:opacity-50 tw:data-[state=checked]:shadow-sm",
  "tw:data-[state=checked]:bg-[var(--zella-nav-active)] tw:data-[state=checked]:font-semibold tw:data-[state=checked]:text-foreground",
);

export function BillingChoice({ value, onPick, disabled, note = "" }) {
  return (
    <div className="tw:flex tw:flex-col tw:gap-2">
      <RadioGroupPrimitive.Root value={value} onValueChange={(v) => { if (!disabled) onPick(v); }} aria-label="Billing" orientation="horizontal"
        className={cn(tabsListVariants(), "tw:h-auto")}>
        <RadioGroupPrimitive.Item value="monthly" disabled={disabled} className={SEGMENT}>Monthly</RadioGroupPrimitive.Item>
        <RadioGroupPrimitive.Item value="yearly" disabled={disabled} className={SEGMENT}>Yearly{note && <StatusBadge tone="success">{note}</StatusBadge>}</RadioGroupPrimitive.Item>
      </RadioGroupPrimitive.Root>
      {value === "yearly" && <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Billed annually. Minutes, texts and emails reset monthly.</p>}
    </div>
  );
}

// what the plan sets for the later steps: read from the database, again whenever the price list shown changes (version),
// so the rows always go with the prices beside them (CodeAnt on #848)
function useNextSteps(version) {
  const [state, setState] = useState({ status: "loading" });
  useEffect(() => {
    let live = true;
    setState({ status: "loading" });
    supabase.rpc("zella_plan_step_next_steps").then(
      ({ data, error }) => { if (live) setState(error ? { status: "error" } : readNextSteps(data)); },
      () => { if (live) setState({ status: "error" }); });
    return () => { live = false; };
  }, [version]);
  return state;
}

function NextSteps({ next, tier, version }) {
  if (tier === "custom") return <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">A Custom plan's later steps follow the terms set below, once a Zella Voice owner approves them.</p>;
  if (next.status === "loading") return <div className="tw:flex tw:flex-col tw:gap-2" aria-hidden="true">{[0, 1, 2].map((i) => <Skeleton key={i} className="tw:h-9 tw:w-full" />)}</div>;
  const rows = nextRowsFor(next, tier, version);
  if (!rows.length) return <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">What this plan sets for the next steps couldn't be read. The plan can still be chosen and saved.</p>;
  return (
    <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">
      {rows.map(([icon, step, text]) => (
        <li key={step} className="tw:flex tw:gap-3">
          <span className="tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border tw:border-border tw:bg-[var(--zella-subtle)]"><Icon name={icon} /></span>
          <div className="tw:min-w-0"><p className="tw:m-0 tw:text-sm tw:font-medium">{step}</p><p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{text}</p></div>
        </li>
      ))}
    </ul>
  );
}

// which plans get the web CRM (D-278): "Web CRM and app" with a tick, or "App only" with a cross; the words carry it, the
// icon repeats it. The words wrap on a narrow card or with larger text, never running into what is beside them.
function WebCrm({ tier }) {
  const l = webCrmLine(tier);
  return (
    <p className="ps-access tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm">
      <Icon name={l.icon} className={l.tone === "yes" ? "tw:shrink-0 tw:text-[var(--zella-success)]" : "tw:shrink-0 tw:text-muted-foreground"} />
      <span className="tw:min-w-0 tw:[overflow-wrap:anywhere]">{l.text}</span>
    </p>
  );
}

// one plan in the radio list: its name, its main limits in a line, its price
function PlanOption({ k, options, interval, disabled }) {
  const c = k === "custom" ? null : cardView(options, k, interval);
  const line = c ? c.limits.slice(0, 1).map((parts) => parts.map(([, t]) => t).join("")).join(", ") : "Custom pricing";
  return (
    <Label htmlFor={`plan-${k}`} className="tw:flex tw:min-h-[64px] tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:bg-card tw:p-4 tw:font-normal tw:leading-normal tw:transition-colors tw:hover:bg-[var(--zella-subtle)] tw:has-[[data-state=checked]]:border-[var(--zella-live)] tw:has-[[data-state=checked]]:bg-[var(--zella-primary-soft)] tw:has-[:disabled]:cursor-default">
      <RadioGroupItem value={k} id={`plan-${k}`} disabled={disabled} />
      <div className="tw:flex tw:min-w-0 tw:flex-1 tw:items-center tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <span className="tw:font-semibold">{tierLabel(k)}</span>
          <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{k === "custom" ? "For larger businesses" : line}</p>
        </div>
        {c ? (
          <span className="tw:shrink-0 tw:whitespace-nowrap tw:text-right"><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{c.price}</span><span className="tw:text-xs tw:text-muted-foreground">{c.per}</span></span>
        ) : <span className="tw:shrink-0 tw:text-sm tw:font-semibold">Custom pricing</span>}
      </div>
    </Label>
  );
}

// the chosen plan: its price, setup fee, limits, and what it sets for the next steps
function PlanDetail({ tier, options, interval, next, minimum }) {
  if (!tier) {
    return (
      <div className="tw:flex tw:min-h-[240px] tw:flex-col tw:items-center tw:justify-center tw:gap-1 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-6 tw:text-center">
        <Icon name="sell" /><p className="tw:m-0 tw:text-sm tw:font-medium">No plan chosen yet</p>
        <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">Choose one to see what it includes and what it sets for the next steps.</p>
      </div>
    );
  }
  const c = tier === "custom" ? null : cardView(options, tier, interval);
  return (
    <Card className="tw:shadow-none">
      <CardHeader>
        <CardTitle><h3 className="tw:m-0 tw:text-lg tw:font-semibold">{tierLabel(tier)}</h3></CardTitle>
        <CardDescription>{tier === "custom" ? (minimum || "For larger businesses") : "Every plan includes the AI receptionist and the Zella Voice app with its CRM."}</CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-5">
        {c && (
          <div>
            <p className="tw:m-0 tw:flex tw:items-baseline tw:gap-1"><span className="tw:text-3xl tw:font-semibold tw:tracking-[-0.025em] tw:tabular-nums">{c.price}</span><span className="tw:text-sm tw:text-muted-foreground">{c.per}</span></p>
            <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground">{c.setup}</p>
          </div>
        )}
        {c && (
          <ul className="tw:m-0 tw:grid tw:list-none tw:grid-cols-2 tw:gap-x-4 tw:gap-y-2 tw:p-0 tw:text-sm tw:tabular-nums">
            {c.limits.map((parts, i) => <li key={i}>{parts.map(([k, t], j) => (k === "b" ? <b key={j} className="tw:font-semibold">{t}</b> : <span key={j} className="tw:text-muted-foreground">{t}</span>))}</li>)}
          </ul>
        )}
        {tier === "custom" && <p className="tw:m-0 tw:text-sm">The price and allowances are set for this business below, and a Zella Voice owner approves them.</p>}
        <WebCrm tier={tier} />
        <Separator />
        <div className="tw:flex tw:flex-col tw:gap-3">
          <h4 className="tw:m-0 tw:text-sm tw:font-semibold">What it sets for the next steps</h4>
          <NextSteps next={next} tier={tier} version={options?.catalogVersion} />
        </div>
      </CardContent>
    </Card>
  );
}

export function PlanCards({ options, tier, interval, onTier, onInterval, disabled, phase, onRetry, changedAt }) {
  const id = useId();
  const [compare, setCompare] = useState(false);
  const next = useNextSteps(options?.catalogVersion);
  const minimum = minimumText(options?.custom?.eligibility);
  const label = priceListLabel(options?.catalogVersion);

  return (
    <Card aria-labelledby={`${id}-h`}>
      <CardHeader>
        <CardTitle><h2 id={`${id}-h`} className="tw:m-0 tw:text-base tw:font-semibold">Choose a plan</h2></CardTitle>
        <CardDescription className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-2">
          <span className="tw:inline-flex tw:items-center tw:gap-1"><Icon name="check" />Every plan includes the AI receptionist and the Zella Voice app with its CRM.</span>
          {label && <span className="tw:text-xs">{label}{changedAt ? `, updated ${changedAt}` : ""}</span>}
        </CardDescription>
      </CardHeader>
      <CardContent className="tw:flex tw:flex-col tw:gap-4">
        {phase === "nolist" ? (
          <Alert role="alert" className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
            <Icon name="warning" /><AlertTitle className="tw:line-clamp-none">No price list is published yet. Tell the Zella Voice owner.</AlertTitle>
            <AlertDescription><p className="tw:m-0">Plans can't be chosen until there is one. Nothing was saved.</p>
              {onRetry && <Button type="button" variant="outline" className="tw:mt-2" onClick={onRetry}>Check again</Button>}</AlertDescription>
          </Alert>
        ) : phase === "error" ? (
          <Alert variant="destructive" role="alert" className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]">
            <Icon name="warning" /><AlertTitle className="tw:line-clamp-none">The price list didn't load.</AlertTitle>
            <AlertDescription><p className="tw:m-0">Nothing was saved. Check your connection, then try again.</p>
              {onRetry && <Button type="button" variant="outline" className="tw:mt-2" onClick={onRetry}>Try again</Button>}</AlertDescription>
          </Alert>
        ) : (
          <>
            <BillingChoice value={interval} onPick={onInterval} disabled={disabled || phase === "loading"} note={options ? billingNote(options) : ""} />
            {phase === "loading" ? (
              <div className="tw:flex tw:flex-col tw:gap-3" aria-busy="true">
                <p className="tw:m-0 tw:text-[13px] tw:text-muted-foreground" role="status">Loading the price list…</p>
                {PLAN_KEYS.map((k) => <Skeleton key={k} className="tw:h-16 tw:w-full" />)}
              </div>
            ) : (
              <div className="tw:grid tw:items-start tw:gap-4 ps-pick">
                <RadioGroup value={tier || ""} onValueChange={(v) => { if (!disabled) onTier(v); }} aria-label="Plan" className="tw:gap-3">
                  {PLAN_KEYS.map((k) => <PlanOption key={k} k={k} options={options} interval={interval} disabled={disabled} />)}
                </RadioGroup>
                <PlanDetail tier={tier} options={options} interval={interval} next={next} minimum={minimum} />
              </div>
            )}
            {phase !== "loading" && <ComparePlans options={options} interval={interval} open={compare} onToggle={() => setCompare((o) => !o)} />}
          </>
        )}
      </CardContent>
    </Card>
  );
}

function ComparePlans({ options, interval, open, onToggle }) {
  const id = useId();
  const { cols, rows } = compareRows(options, interval);
  return (
    <div>
      <Button type="button" variant="outline" aria-expanded={open} aria-controls={`${id}-t`} onClick={onToggle}>Compare plans <Icon name={open ? "expand_less" : "expand_more"} /></Button>
      {open && (
        <div id={`${id}-t`}>
          {rows.length === 0 ? <p className="ps-hint">The price list doesn't set any other limits.</p> : (
            <div className="owner-table-wrap" role="region" aria-label="Compare plans" tabIndex={0}>
              <table className="owner-table">
                <caption className="ps-sr">Compare plans: limits that aren't on the plan cards</caption>
                <thead><tr><th scope="col">Limit</th>{cols.map((c) => <th key={c} scope="col">{c}</th>)}</tr></thead>
                <tbody>
                  {rows.map((r) => (
                    <tr key={r.label}><th scope="row">{r.label}</th>{r.cells.map((v, i) => <td key={i}>{v || <span className="ps-sr">Not in the price list</span>}</td>)}</tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
          <p className="ps-hint">A blank cell means the price list doesn't set that limit. Custom values are the ones agreed for the business.</p>
        </div>
      )}
    </div>
  );
}
