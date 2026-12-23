// Steps 6 and 7 of self sign-up (D-333): choose the plan (the current price list, read from the server, with the
// compact add-on list the owner approved on Renew plan) and the last look before payment. Prices are shown from the
// server's price list; the payment step charges the server's own amount. Custom and Enterprise are never priced
// here: "Contact Zella Voice" (D-318). Core runs in the app; the web CRM comes with Nova and Apex (D-278).
import { useEffect, useMemo, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { Icon } from "@/Icon";
import { choosePlan, confirmReview, signupPayPreview } from "./signupApi";
import { CHECKLIST_STATES, LANGUAGE_CHOICES, TEACH, TOP_QUESTIONS, languageValue, money, planAddons, planLines, quoteLines, signupError, teachSummary, yearlySaving, zoneLabel } from "./signupModel";
import { SignupFrame, TalkLink, TAP } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

const TINTS = {
  core: { background: "var(--zella-plan-core-tint)", color: "var(--zella-plan-core-ink)" },
  nova: { background: "var(--zella-plan-nova-tint)", color: "var(--zella-plan-nova-ink)" },
  apex: { background: "var(--zella-plan-apex-tint)", color: "var(--zella-plan-apex-ink)" },
};
const tint = (k) => TINTS[k] ?? TINTS.core;

// the billing period: the kit RadioGroup (Radix: arrow keys move between the two, one tab stop), drawn as a pill
function Interval({ yearly, setYearly, saving, disabled }) {
  return (
    <RadioGroup aria-label="Billing period" value={yearly ? "yearly" : "monthly"} onValueChange={(v) => setYearly(v === "yearly")} disabled={disabled}
      className="tw:inline-flex tw:gap-1 tw:rounded-full tw:border tw:border-border tw:bg-card tw:p-1">
      {[["monthly", "Monthly"], ["yearly", saving ? `Yearly, save ${saving}%` : "Yearly"]].map(([v, l]) => (
        <Label key={v} htmlFor={`su-period-${v}`}
          className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-2 tw:rounded-full tw:px-4 tw:text-sm tw:font-semibold ${(v === "yearly") === yearly ? "tw:bg-primary tw:text-primary-foreground" : "tw:text-muted-foreground"}`}>
          <RadioGroupItem id={`su-period-${v}`} value={v} className="tw:sr-only" />{l}
        </Label>
      ))}
    </RadioGroup>
  );
}

function AddonList({ plan, on, setOn, yearly, locked }) {
  const { priced, included } = planAddons(plan);
  if (!priced.length && !included.length) return null;
  return (
    <section aria-labelledby="su-addons" className="tw:grid tw:gap-3">
      <div><h2 id="su-addons" className="tw:text-lg tw:font-semibold">Add-ons</h2><p className="tw:text-sm tw:text-muted-foreground">{yearly ? "Optional extras, billed yearly with your plan: 12 months of each one at a time." : "Optional extras, charged monthly with your plan. Turn them on or off any time."}</p></div>
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0 tw:shadow-none">
        {priced.map((a, k) => (
          <div key={a.code}>
            {k > 0 ? <Separator /> : null}
            <div className={`tw:flex tw:min-h-[64px] tw:items-center tw:gap-3 tw:px-4 tw:py-3 ${on.includes(a.code) ? "tw:bg-[var(--zella-primary-soft)]" : ""}`}>
              <label htmlFor={`ad-${a.code}`} className="tw:min-w-0 tw:flex-1 tw:cursor-pointer tw:font-medium">{a.name}</label>
              <span className="tw:shrink-0 tw:text-sm tw:font-medium tw:tabular-nums">+{money(a.price_cents)}/mo{yearly ? ", billed yearly" : ""}</span>
              <span className={`tw:grid ${TAP} tw:shrink-0 tw:place-items-center`}>
                <Switch id={`ad-${a.code}`} checked={on.includes(a.code)} aria-label={a.name} disabled={locked}
                  onCheckedChange={(v) => setOn(v ? [...on, a.code] : on.filter((c) => c !== a.code))} />
              </span>
            </div>
          </div>
        ))}
        {included.length ? <div className="tw:flex tw:items-center tw:gap-2 tw:border-t tw:bg-[var(--zella-subtle)] tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground"><Icon name="check_circle" size="sm" />Included in {plan.name}: {included.map((a) => a.name).join(", ")}</div> : null}
      </Card>
    </section>
  );
}

export function SignupPlan({ status, refresh, go, catalog }) {
  const saved = status?.application?.plan ?? null;
  // paid (D-339): the plan shows as it was paid for and nothing here changes it; Billing does, once the business is live
  const locked = CHECKLIST_STATES.includes(status?.application?.status);
  const plans = useMemo(() => catalog?.catalog?.plans ?? [], [catalog]);
  const [yearly, setYearly] = useState(saved?.interval === "yearly");
  const [tier, setTier] = useState(saved?.tier ?? "");
  const [on, setOn] = useState(Array.isArray(saved?.addons) ? saved.addons : []);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const plan = plans.find((p) => p.tier === tier) ?? null;
  // a plan change keeps only the add-ons the new plan sells
  const pick = (t) => {
    const next = plans.find((p) => p.tier === t);
    const sold = new Set(next ? planAddons(next).priced.map((a) => a.code) : []);
    setTier(t);
    setOn((list) => list.filter((c) => sold.has(c)));
  };
  const save = async () => {
    setBusy(true); setError("");
    try { await choosePlan(tier, yearly ? "yearly" : "monthly", on); await refresh(); go("review"); }
    catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  };
  return (
    <SignupFrame step="plan" title={locked ? "Your plan" : `Choose how much ${RECEPTIONIST} does`} lead={locked ? undefined : `Change it any time from your CRM. Every plan includes ${RECEPTIONIST} and your CRM; prices are plus applicable sales tax.`} wide
      onBack={() => go("voice")} onNext={locked ? () => go("setup") : save} next={locked ? "Back to setup" : "Continue"} busy={busy} error={error} saved={saved && !locked ? "stored" : undefined}
      hint={locked ? undefined : !catalog ? "Loading…" : !plan ? "Choose a plan to continue." : undefined}>
      {locked ? <Alert className="tw:mb-6"><Icon name="lock" size="sm" /><AlertDescription>Your plan is set. You can change it from Billing once you're live.</AlertDescription></Alert> : null}
      <div className="tw:mb-6"><Interval yearly={yearly} setYearly={setYearly} saving={yearlySaving(plans)} disabled={locked} /></div>
      {!catalog ? <div className="tw:flex tw:justify-center tw:p-8" role="status" aria-label="Loading plans"><Spinner /></div> : (
        <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-4">
          {plans.map((p) => {
            const price = yearly && p.yearly_cents ? p.yearly_cents : p.monthly_cents;
            const chosen = tier === p.tier;
            return (
              <Card key={p.tier} className={`tw:relative tw:gap-4 tw:shadow-none ${chosen ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : ""}`}>
                <CardHeader>
                  <span className="tw:w-fit tw:rounded-full tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold" style={tint(p.tier)}>{p.name}</span>
                  <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-kpi)]">{money(price)}<span className="tw:text-base tw:font-normal tw:text-muted-foreground">/{yearly && p.yearly_cents ? "yr" : "mo"}</span></CardTitle>
                  <CardDescription>One time setup {money(p.setup_cents)}.</CardDescription>
                </CardHeader>
                <CardContent className="tw:grid tw:gap-2">
                  <ul className="tw:grid tw:gap-1.5 tw:text-sm">{planLines(p.limits).map((x) => <li key={x} className="tw:flex tw:gap-2"><Icon name="check" size="sm" className="tw:text-[var(--zella-success)]" />{x}</li>)}</ul>
                  {p.tier === "core"
                    ? <p className="tw:flex tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="smartphone" size="sm" />Runs in the Zella Voice app. The web CRM comes with Nova and Apex.</p>
                    : <p className="tw:flex tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="computer" size="sm" />The Zella Voice app and the web CRM.</p>}
                </CardContent>
                <CardFooter className="tw:mt-auto"><Button className={`tw:w-full ${TAP}`} variant={chosen ? "default" : "outline"} aria-pressed={chosen} disabled={locked && !chosen} onClick={() => { if (!locked) pick(p.tier); }}>{chosen ? "Chosen" : `Choose ${p.name}`}</Button></CardFooter>
              </Card>
            );
          })}
          <Card className="tw:gap-4 tw:border-dashed tw:shadow-none" style={{ background: "var(--zella-plan-custom-tint)" }}>
            <CardHeader>
              <span className="tw:w-fit tw:rounded-full tw:border tw:border-[var(--zella-plan-custom-deep)] tw:bg-card tw:px-2 tw:py-0.5 tw:text-xs tw:font-semibold tw:text-[var(--zella-plan-custom-ink)]">Enterprise</span>
              <CardTitle className="tw:mt-2 tw:text-[length:var(--zella-text-xl)]">For enterprise needs, contact Zella Voice</CardTitle>
              <CardDescription>Many locations, large teams or high call volume. We agree a plan with you; there is nothing to pay here.</CardDescription>
            </CardHeader>
            <CardFooter className="tw:mt-auto"><TalkLink className={`tw:inline-flex tw:w-full tw:items-center tw:justify-center tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:bg-card tw:font-medium ${TAP}`}><Icon name="mail" size="sm" />Contact Zella Voice</TalkLink></CardFooter>
          </Card>
        </div>
      )}
      {plan ? <div className="tw:mt-8 tw:max-w-[880px]"><AddonList plan={plan} on={on} setOn={setOn} yearly={yearly} locked={locked} /></div> : null}
      {locked ? null : <p className="tw:mt-6 tw:text-sm tw:text-muted-foreground">No free trial. You pay after reviewing your setup, and nothing goes live until Zella Voice approves it.</p>}
    </SignupFrame>
  );
}

// Total today: the server's own quote (zella_signup_checkout_preview), never a sum made in the browser; Payment charges
// the same server amount
function useServerTotal(planName) {
  const [quote, setQuote] = useState(null);
  const [problem, setProblem] = useState("");
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    signupPayPreview().then((x) => { if (live) { setQuote(x?.quote ?? null); setProblem(""); } }).catch((e) => { if (live) setProblem(signupError(e)); });
    return () => { live = false; };
  }, [attempt]);
  return { q: quoteLines(quote, planName), problem, retry: () => { setProblem(""); setAttempt((n) => n + 1); } };
}
function TotalCard({ q, problem, retry }) {
  return (
    <Card className="tw:gap-4 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Total today</CardTitle><CardDescription>Payment shows the same amount before you pay.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-4">
        {problem ? (
          <div className="tw:grid tw:gap-2"><p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p><Button variant="outline" className={TAP} onClick={retry}>Try again</Button></div>
        ) : !q ? <div className="tw:flex tw:justify-center tw:p-4" role="status" aria-label="Loading the total"><Spinner /></div> : (
          <>
            <dl className="tw:grid tw:gap-2 tw:text-sm">
              {q.lines.map(([k, v]) => <div key={k} className="tw:flex tw:justify-between tw:gap-3"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:font-medium tw:tabular-nums">{v}</dd></div>)}
            </dl>
            <Separator />
            <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Total today</span><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{q.total}</span></div>
            <p className="tw:text-sm tw:text-muted-foreground">Then {q.renewal}. Plus applicable sales tax.</p>
          </>
        )}
      </CardContent>
    </Card>
  );
}

export function SignupReview({ status, refresh, go, catalog }) {
  const app = status?.application ?? {};
  const b = app.business ?? {};
  const plan = (catalog?.catalog?.plans ?? []).find((p) => p.tier === app.plan?.tier) ?? null;
  const industry = (catalog?.industries ?? []).find((i) => i.id === b.industry_id)?.name;
  const voice = (catalog?.voices ?? []).find((v) => v.id === app.voice?.voice_id)?.name ?? app.voice?.name;
  const langs = LANGUAGE_CHOICES.find(([v]) => v === languageValue(app.voice?.languages))?.[1];
  const addonNames = plan ? planAddons(plan).priced.filter((a) => (app.plan?.addons ?? []).includes(a.code)).map((a) => a.name) : [];
  const address = [b.address_line_1, b.city, [b.state, b.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ");
  const sections = [
    ["Your business", "business", [["Name", b.name], ["Industry", industry], ["Address", address], ["Time zone", b.timezone ? zoneLabel(b.timezone) : null], ["Website", b.website], ["Phone", b.phone], ["Locations", app.locations === "several" ? "Several locations" : "One location"]]],
    // D-340: before payment the receptionist knows the top questions; the seven parts follow on the checklist (shown here once started)
    [`What ${RECEPTIONIST} knows`, "teach", [TOP_QUESTIONS, ...TEACH.filter((s) => app.teach?.[s.key])].map((s) => [s.title, teachSummary(s, app.teach?.[s.key]?.content)])],
    [`How ${RECEPTIONIST} sounds`, "voice", [["Her name", app.voice?.receptionist_name], ["Voice", voice], ["Languages", langs], ["Greeting", app.voice?.greeting ? `"${app.voice.greeting}"` : null]]],
    ["Plan and add-ons", "plan", [["Plan", plan ? `${plan.name}, ${app.plan?.interval === "yearly" ? "yearly" : "monthly"}` : null], ["Add-ons", addonNames.join(", ") || "None"]]],
  ];
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const next = async () => {
    setBusy(true); setError("");
    try { const s = await refresh(); await confirmReview(s?.hashes ?? status?.hashes); await refresh(); go("pay"); }
    catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  };
  const server = useServerTotal(plan?.name);
  const total = app.plan ? <TotalCard {...server} /> : null;
  return (
    <SignupFrame step="review" title="One last look" lead="Check everything before you pay. Edit any part and come back here." next="Continue to payment" onNext={next}
      onBack={() => go("plan")} busy={busy} error={error} wide aside={total} hint={!catalog ? "Loading…" : undefined}>
      <div className="tw:grid tw:gap-4">
        {sections.map(([t, step, rows]) => (
          <Card key={t} className="tw:gap-3 tw:shadow-none">
            <CardHeader><CardTitle>{t}</CardTitle><CardAction><Button variant="ghost" className={TAP} onClick={() => go(step)}><Icon name="edit" size="sm" />Edit</Button></CardAction></CardHeader>
            <CardContent>
              <dl className="tw:grid tw:gap-2 tw:text-sm">
                {rows.filter(([, v]) => v).map(([k, v]) => <div key={k} className="tw:grid tw:gap-1 tw:sm:grid-cols-[200px_minmax(0,1fr)] tw:sm:gap-2"><dt className="tw:text-muted-foreground">{k}</dt><dd>{v}</dd></div>)}
              </dl>
            </CardContent>
          </Card>
        ))}
        <div className="tw:lg:hidden">{total}</div>
        <p className="tw:text-sm tw:text-muted-foreground">After payment: verify your ID, set up your phone, choose your notifications, and call {RECEPTIONIST} yourself. Then Zella Voice reviews your business, usually in about 10 minutes.</p>
      </div>
    </SignupFrame>
  );
}
