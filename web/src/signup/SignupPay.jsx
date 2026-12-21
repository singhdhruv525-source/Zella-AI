// Step 8 of self sign-up, Payment (ARCHITECTURE §10.21 step 8; owner approved mock-ups, D-333; D-329, D-323, D-321):
// "Pay and start setup", top to bottom (owner, 21 Dec 2026): the server's total first (zella_signup_checkout_preview, on
// arrival, nothing made); then how to pay, the UI Kit's tilting card picture on the left (a phone: above) and on its
// right Stripe's Express Checkout (Apple Pay, Google Pay), "or pay by card" and the Payment Element, styled to our
// tokens; then Automatic payment with the approved words and "I agree"; then Pay. The picture shows only what the page
// may know: the brand once Stripe says it, the name typed here, dots, and the last 4 digits after payment (server).
// Never a trial; automatic payment on; a card hold (D-340): Authorize holds the amount, charged only when Zella Voice
// approves the business, released if not (the server's promise words). Ticking the agreement opens the payment form: billing-api
// prices again (PRICE_CHANGED with the new total when it moved), records the agreement with the checkout, and only then
// does Stripe's form get its client secret (a Checkout Session's form can't exist before the session). A declined card says so in words with Try again. Paid only when OUR server says so
// (Stripe's payment_intent.amount_capturable_updated for our own PaymentIntent: "Card held. Thank you."), then on to the
// setup checklist. A released hold comes back here to pay again, everything else kept.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Skeleton } from "@/components/ui/skeleton";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { Tilt } from "@/components/zv/Tilt.jsx";
import { Icon } from "@/Icon";
import { declineOf } from "../billing/declines.js";
import { consentHash } from "../../supabase/functions/_shared/paymentConsent.js";
import { signupPayAgree, signupPayPreview, signupPayReturn, signupPayStart } from "./signupApi";
import { mountSignupPayment } from "./signupStripe";
import { AUTOPAY_WORDS, REFUND_PROMISE, payKind, paymentState, quoteLines, signupError } from "./signupModel";
import { SignupFrame, TAP } from "./SignupFrame";

const BRAND = { visa: "VISA", mastercard: "Mastercard", amex: "AMEX", discover: "Discover" };
const newKey = () => `signup-${globalThis.crypto?.randomUUID?.() ?? Date.now().toString(36)}`;
const POLL_MS = 2000, POLL_TRIES = 30;

function CardPicture({ name, brand, last4 }) {
  return (
    <Tilt glare glareOpacity={0.4} maxTilt={15} scale={1.04}
      className="tw:flex tw:aspect-[1.586] tw:w-full tw:max-w-[300px] tw:flex-col tw:justify-between tw:rounded-2xl tw:p-6 tw:text-[var(--zella-on-primary)] tw:shadow-[var(--zella-shadow-pop)]"
      style={{ background: "linear-gradient(135deg, var(--zella-primary) 0%, var(--zella-primary-hover) 60%, var(--zella-live) 140%)" }}>
      <div className="tw:flex tw:items-center tw:justify-between">
        <span className="tw:text-sm tw:font-semibold tw:tracking-wide">Zella Voice</span>
        <Icon name="contactless" className="tw:opacity-80" />
      </div>
      <div className="tw:h-8 tw:w-11 tw:rounded-md" style={{ background: "linear-gradient(135deg, var(--zella-metal-1), var(--zella-metal-2) 55%, var(--zella-metal-3))" }} aria-hidden="true" />
      <div className="tw:grid tw:gap-1">
        <p className="tw:font-[family-name:var(--zella-font-mono)] tw:text-lg tw:tracking-widest" aria-label={last4 ? `Card ending ${last4}` : "Card number, hidden"}>•••• •••• •••• {last4 ?? "••••"}</p>
        <div className="tw:flex tw:items-end tw:justify-between tw:gap-3 tw:text-xs tw:uppercase">
          <span className="tw:opacity-80">{name || "Name on card"}</span>
          {brand && BRAND[brand] ? <span className="tw:text-base tw:font-bold tw:italic tw:tracking-wide">{BRAND[brand]}</span> : <span className="tw:opacity-50">Card</span>}
        </div>
      </div>
    </Tilt>
  );
}

// the order summary (the UI Kit's checkout 1): the lines, the total today, the renewal, tax, then the action
function SummaryLines({ q }) {
  return (
    <>
      <dl className="tw:grid tw:gap-2 tw:text-sm">
        {q.lines.map(([k, v]) => <div key={k} className="tw:flex tw:justify-between tw:gap-3"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:font-medium tw:tabular-nums">{v}</dd></div>)}
      </dl>
      <Separator />
      <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Held today</span><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{q.total}</span></div>
      <p className="tw:text-sm tw:text-muted-foreground">Charged only when Zella Voice approves your business. Then {q.renewal} on each renewal date. Plus applicable sales tax.</p>
    </>
  );
}

function Summary({ q, action }) {
  return (
    <Card className="tw:gap-4 tw:bg-[var(--zella-subtle)] tw:p-6 tw:shadow-none">
      <h2 className="tw:text-base tw:font-semibold">Order summary</h2>
      {q ? <SummaryLines q={q} /> : <div className="tw:grid tw:gap-2" role="status" aria-label="Getting your total"><Skeleton className="tw:h-4 tw:w-3/4" /><Skeleton className="tw:h-4 tw:w-1/2" /><Skeleton className="tw:h-6 tw:w-full" /></div>}
      {action}
    </Card>
  );
}

// a phone: the total first, folded; open it for the lines
function SummaryFolded({ q }) {
  const [open, setOpen] = useState(false);
  return (
    <Card className="tw:gap-3 tw:bg-[var(--zella-subtle)] tw:p-4 tw:shadow-none tw:lg:hidden">
      <button type="button" className={`tw:flex tw:items-center tw:justify-between tw:gap-3 tw:text-left ${TAP}`} aria-expanded={open} onClick={() => setOpen(!open)} disabled={!q}>
        <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:font-medium">{open ? "Hide" : "Show"} order summary<Icon name={open ? "expand_less" : "expand_more"} size="sm" /></span>
        <span className="tw:text-lg tw:font-semibold tw:tabular-nums">{q ? q.total : <Skeleton className="tw:h-6 tw:w-16" />}</span>
      </button>
      {open && q ? <div className="tw:grid tw:gap-3"><SummaryLines q={q} /></div> : null}
    </Card>
  );
}

// a check that bursts once after payment (or the hold); still with reduced motion
function PaidBurst({ total, last4, held }) {
  return (
    <div className="tw:flex tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:p-4" role="status">
      <span className="tw:relative tw:grid tw:size-12 tw:place-items-center">
        <span className="tw:absolute tw:inset-0 tw:rounded-full tw:bg-[var(--zella-success)] tw:opacity-30 tw:motion-safe:animate-ping" aria-hidden="true" />
        <span className="tw:relative tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]"><Icon name="check" /></span>
      </span>
      <span>
        <span className="tw:block tw:font-semibold">{held ? "Card held, not charged" : "Payment received"}</span>
        {held
          ? <span className="tw:text-sm tw:text-[var(--zella-text-2)]">{total ? `${total} held` : "The amount is held"}{last4 ? ` on the card ending ${last4}` : " on your card"}. Nothing is charged until Zella Voice approves your business.</span>
          : <span className="tw:text-sm tw:text-[var(--zella-text-2)]">{total ? `${total} paid` : "Your payment went through"}{last4 ? ` on the card ending ${last4}` : ""}. You'll see the receipt in Billing.</span>}
      </span>
    </div>
  );
}

export function SignupPay({ status, refresh, go, catalog }) {
  const app = status?.application ?? {};
  const kind = payKind(app);   // the server's hold or payment state
  const already = kind !== "released" && ["paid", "held", "checklist_done", "submitted", "changes_requested"].includes(app.status);
  const payAgain = app.status === "hold_released" || kind === "released";
  const [held, setHeld] = useState(kind !== "paid");   // D-340: from the server's hold or payment state, not the status
  const planName = (catalog?.catalog?.plans ?? []).find((p) => p.tier === app.plan?.tier)?.name;
  const [agreed, setAgreed] = useState(false);
  // opening, ready, confirming, checking, unconfirmed (the checks ran out), paid, held, error
  const [phase, setPhase] = useState(already ? "paid" : "opening");
  const [problem, setProblem] = useState(null);   // { title, body } in words
  const [nudge, setNudge] = useState(false);      // Pay pressed before it can pay: the reason is shown
  const [quote, setQuote] = useState(null);
  const [name, setName] = useState("");
  const [brand, setBrand] = useState(null);
  const [complete, setComplete] = useState(false);
  const [wallets, setWallets] = useState(true);
  const [card, setCard] = useState(null);
  const [continueError, setContinueError] = useState("");   // the status read before the checklist failed: say so and stay
  const [continuing, setContinuing] = useState(false);
  const key = useRef(newKey());
  const form = useRef(null);
  const agreedNow = useRef(false);   // read by Stripe's wallet click, outside React's render
  const shown = useRef(null);        // the total on screen (the server's), sent as a check
  const expressSlot = useRef(null), paymentSlot = useRef(null);
  const returned = useMemo(() => new URLSearchParams(globalThis.location?.search ?? "").get("checkout") === "return", []);

  useEffect(() => () => form.current?.destroy(), []);
  useEffect(() => { agreedNow.current = agreed; }, [agreed]);
  useEffect(() => { shown.current = Number(quote?.total_minor) || null; }, [quote]);

  // asks OUR server, a few times, whether Stripe's first invoice confirmed it (never trusts the page's own confirm)
  const check = useCallback(async () => {
    setPhase("checking");
    for (let i = 0; i < POLL_TRIES; i++) {
      try {
        const r = await signupPayReturn();
        if (r?.signup?.quote) setQuote(r.signup.quote);
        const st = paymentState(r?.signup);
        if (st === "held") { setProblem({ title: "Your payment needs a quick check", body: signupError("PAYMENT_HELD") }); setPhase("held"); return; }
        if (st === "paid" || st === "authorized") {
          if (r.card) setCard(r.card);
          setHeld(st === "authorized");
          setPhase("paid");
          await refresh().catch(() => null);
          return;
        }
      } catch { /* keep asking: the payment may still be on its way */ }
      await new Promise((res) => setTimeout(res, POLL_MS));
    }
    // the checks ran out: never stuck on "checking", and never a second payment while one may be on its way
    setProblem({ title: "We couldn't confirm your payment yet", body: "Please don't pay again. It can take a minute to reach us. Check again in a moment, or come back later: this page picks it up." });
    setPhase("unconfirmed");
  }, [refresh]);

  // the price moved: the new total on screen, the agreement given again, and a fresh form for the new price
  const priceMoved = useRef(null);
  const onEvent = useCallback((e) => {
    if (e.type === "brand") setBrand(e.brand);
    else if (e.type === "complete") setComplete(e.complete);
    else if (e.type === "wallets") setWallets(e.available);
    else if (e.type === "blocked") setProblem({ title: "Tick I agree first", body: "Tick I agree under Automatic payment, then authorize. You weren't charged." });
    else if (e.type === "confirming") { setProblem(null); setPhase("confirming"); }
    else if (e.type === "confirmed") check();
    else if (e.type === "failed") {
      if (e.error?.stage === "agree") {
        if (e.error.code === "PRICE_CHANGED") { priceMoved.current?.(e.error.quote); return; }
        setProblem({ title: "We couldn't take the payment", body: signupError(e.error) });
        setPhase(e.error.code === "PAYMENT_HELD" ? "held" : "ready");
        return;
      }
      const d = declineOf(e.error);
      if (d?.kind === "unknown") { setProblem({ title: d.title, body: d.body }); check(); return; }
      setProblem(d ? { title: d.title, body: d.body } : { title: "Check the card details", body: e.error?.message ?? "Then try again." });
      setPhase("ready");
    }
  }, [check]);

  // the form opens on arrival: the server's total first (read only), then the checkout for exactly that total. The
  // agreement is recorded only when the applicant presses Pay (beforeConfirm), so nothing can be paid without it.
  const open = useCallback(async (knownQuote) => {
    setPhase("opening");
    try {
      const q = knownQuote ?? (await signupPayPreview())?.quote;
      if (!q) throw new Error("CHECKOUT_NOT_READY");
      setQuote(q);
      const r = await signupPayStart(key.current, Number(q.total_minor));
      if (r?.quote) setQuote(r.quote);
      if (r?.status === "processing") { check(); return; }
      if (r?.status !== "open" || typeof r.client_secret !== "string") throw new Error("CHECKOUT_NOT_READY");
      form.current?.destroy();
      form.current = await mountSignupPayment({ express: expressSlot.current, payment: paymentSlot.current },
        { clientSecret: r.client_secret, publishableKey: r.publishable_key, livemode: r.livemode, onEvent,
          returnUrl: `${globalThis.location.origin}/signup/pay?checkout=return`,
          canPay: () => agreedNow.current,
          beforeConfirm: async () => {
            if (!agreedNow.current) throw Object.assign(new Error("CONSENT_REQUIRED"), { code: "CONSENT_REQUIRED" });
            await signupPayAgree(await consentHash(AUTOPAY_WORDS), shown.current);
          } });
      setPhase("ready");
    } catch (e) {
      if (e?.code === "PRICE_CHANGED") { priceMoved.current?.(e.quote); return; }
      if (e?.code === "PAYMENT_HELD") { setProblem({ title: "Your payment needs a quick check", body: signupError(e) }); setPhase("held"); return; }
      const stripe = e?.code === "STRIPE_JS" || e?.code === "MODE_MISMATCH";
      setProblem(stripe ? { title: "The payment form couldn't load", body: "Check your connection, then try again. You weren't charged." } : { title: "We couldn't open the payment form", body: signupError(e) });
      setPhase("error");
    }
  }, [onEvent, check]);

  useEffect(() => {
    priceMoved.current = (q) => {
      const now = q ? quoteLines(q, planName)?.total : null;
      setProblem({ title: "The price changed", body: now ? `Your total today is now ${now}. Check it, then tick I agree again. You weren't charged.` : signupError("PRICE_CHANGED") });
      setAgreed(false); setComplete(false); setBrand(null); key.current = newKey();
      open(q ?? undefined);
    };
  }, [open, planName]);

  // on arrival: back from a bank's or wallet's page, ask the server; otherwise open the form (after this render)
  useEffect(() => {
    if (already) return undefined;
    const t = setTimeout(() => (returned ? check() : open()), 0);
    return () => clearTimeout(t);
  }, [returned, already, check, open]);

  const tryAgain = () => { setProblem(null); key.current = newKey(); open(); };
  const pay = () => {
    if (!canPay) { setNudge(true); return; }   // focusable while blocked (aria-disabled): it says why instead
    setNudge(false); setProblem(null); form.current?.submit();
  };

  // the app's status is read again before the checklist; a failed read is shown here, never skipped
  const continueToSetup = async () => {
    setContinueError(""); setContinuing(true);
    try { await refresh(); go("setup"); }
    catch (e) { setContinueError(signupError(e)); }
    finally { setContinuing(false); }
  };
  if (phase === "paid") {
    return (
      <SignupFrame step="pay" title={held ? "Card held. Thank you." : "Paid. Thank you."} lead={held ? "We charge it only when Zella Voice approves your business. Next: a few quick things before we go live." : "Your payment went through. Next: a few quick things before we go live."} next="Continue to setup"
        onNext={continueToSetup} busy={continuing} error={continueError}>
        <div className="tw:grid tw:gap-4">
          <PaidBurst total={quote ? quoteLines(quote, planName)?.total : null} last4={card?.last4} held={held} />
          <p className="tw:text-sm tw:text-muted-foreground">{REFUND_PROMISE}</p>
        </div>
      </SignupFrame>
    );
  }
  const busy = phase === "opening" || phase === "confirming" || phase === "checking";
  const q = quoteLines(quote, planName);
  const canPay = phase === "ready" && complete && agreed;
  const hint = phase === "opening" ? "Opening the secure payment form." : phase === "checking" ? "Checking your payment." : phase === "held" ? "Zella Voice is checking your payment."
    : phase === "unconfirmed" ? "We're still confirming your payment. Please don't pay again."
    : !complete && !agreed ? "Enter your card and tick I agree to authorize." : !complete ? "Enter your card details to authorize." : !agreed ? "Tick I agree to authorize." : null;
  const payButton = (sticky) => (
    <div className="tw:grid tw:gap-2">
      <Button size="lg" className={`tw:h-12 tw:w-full ${TAP} ${!canPay && !busy ? "tw:opacity-60" : ""}`} disabled={busy}
        aria-disabled={!canPay && !busy ? "true" : undefined} aria-busy={busy || undefined} aria-describedby={hint ? `pay-hint-${sticky}` : undefined} onClick={pay}>
        {busy ? <Spinner /> : <Icon name="lock" size="sm" />}{phase === "checking" ? "Checking your card" : q ? `Authorize ${q.total}` : "Authorize"}
      </Button>
      {hint ? <p id={`pay-hint-${sticky}`} role={nudge ? "alert" : undefined} className={`tw:text-center tw:text-xs ${nudge ? "tw:font-medium tw:text-[var(--zella-danger)]" : "tw:text-muted-foreground"}`}>{hint}</p> : null}
      {sticky ? null : <p className="tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" className="tw:mr-1 tw:align-[-3px]" />Held securely by Stripe, the payment service.</p>}
    </div>
  );
  return (
    <SignupFrame step="pay" title={payAgain ? "Pay again to continue" : "Authorize payment and start setup"}
      lead="We hold the amount on your card now and charge it only when Zella Voice approves your business. If we can't approve it, we release the hold and you aren't charged."
      wide footer={false}
      above={busy ? null : <Button variant="ghost" size="sm" className={`tw:-ml-3 tw:mb-2 ${TAP}`} onClick={() => go("review")}><Icon name="arrow_back" size="sm" />Back to review</Button>}>
      <div className="tw:grid tw:max-w-[1100px] tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <div className="tw:grid tw:min-w-0 tw:gap-6">
          {payAgain && !problem ? (
            <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
              <Icon name="info" size="sm" />
              <AlertTitle>The earlier hold ended</AlertTitle>
              <AlertDescription>You weren't charged. Authorize again to continue; everything you entered is kept.</AlertDescription>
            </Alert>
          ) : null}
          {problem ? (
            <Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]" role="alert">
              <Icon name="error" size="sm" />
              <AlertTitle>{problem.title}</AlertTitle>
              <AlertDescription><p>{problem.body}</p>{phase === "error" ? <Button className={`tw:mt-3 ${TAP}`} onClick={tryAgain}><Icon name="refresh" size="sm" />Try again</Button> : null}
                {phase === "unconfirmed" ? <Button className={`tw:mt-3 ${TAP}`} onClick={check}><Icon name="refresh" size="sm" />Check again</Button> : null}</AlertDescription>
            </Alert>
          ) : null}
          <SummaryFolded q={q} />
          <Card className="tw:gap-6 tw:p-4 tw:shadow-none tw:md:p-6">
            <h2 className="tw:text-base tw:font-semibold">Payment</h2>
            {/* the card picture on the left (a phone: above), the wallets and Stripe's card form on its right */}
            <div className="tw:grid tw:items-start tw:gap-6 tw:md:grid-cols-[300px_minmax(0,1fr)]">
              <div className="tw:flex tw:justify-center tw:md:block"><CardPicture name={name} brand={brand} last4={card?.last4} /></div>
              <div className="tw:grid tw:min-w-0 tw:gap-4">
                {/* Stripe mounts into slots that are always laid out (never display none, which Stripe can't measure);
                    while the form opens a skeleton sits over them */}
                <div className="tw:relative tw:grid tw:min-h-12 tw:gap-3" aria-busy={phase === "opening" || undefined}>
                  <div ref={expressSlot} />
                  {wallets ? <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or pay by card<Separator className="tw:flex-1" /></div> : null}
                  {phase === "opening" ? <Skeleton aria-hidden="true" className="tw:absolute tw:inset-0 tw:h-full tw:w-full" /> : null}
                </div>
                <Field>
                  <FieldLabel htmlFor="card-name">Name on card</FieldLabel>
                  <Input id="card-name" value={name} onChange={(e) => setName(e.target.value.slice(0, 60))} autoComplete="cc-name" className="tw:h-11" />
                </Field>
                <div className="tw:relative tw:min-h-40" aria-busy={phase === "opening" || undefined}>
                  <div ref={paymentSlot} />
                  {phase === "opening" ? (
                    <div role="status" aria-label="Opening the secure payment form" className="tw:absolute tw:inset-0 tw:grid tw:content-start tw:gap-3 tw:bg-card">
                      <Skeleton className="tw:h-11 tw:w-full" /><Skeleton className="tw:h-11 tw:w-full" /><Skeleton className="tw:h-11 tw:w-full" />
                    </div>
                  ) : null}
                </div>
              </div>
            </div>
            <Separator />
            {/* automatic payment and the agreement, right above Pay (owner, 21 Dec 2026) */}
            <div className="tw:grid tw:gap-4">
              <div className="tw:flex tw:items-start tw:justify-between tw:gap-4">
                <div className="tw:grid tw:gap-1">
                  <h3 className="tw:text-base tw:font-semibold">Automatic payment</h3>
                  <p className="tw:text-sm tw:text-muted-foreground">On for everyone. Your card is charged on each renewal date, so your receptionist never stops. You can turn it off later in Billing.</p>
                </div>
                <Switch checked disabled aria-label="Automatic payment, on" />
              </div>
              <label htmlFor="autopay-consent" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4 tw:has-[[data-state=checked]]:border-[var(--zella-primary)]">
                <Checkbox id="autopay-consent" checked={agreed} onCheckedChange={(v) => { setAgreed(v === true); if (v === true) setProblem(null); }} disabled={phase === "confirming" || phase === "checking" || phase === "unconfirmed" || phase === "held"} className="tw:mt-0.5" />
                <span className="tw:text-sm">{AUTOPAY_WORDS}</span>
              </label>
              <p className="tw:text-xs tw:text-muted-foreground">{REFUND_PROMISE}</p>
            </div>
          </Card>
        </div>
        <div className="tw:hidden tw:lg:sticky tw:lg:top-24 tw:lg:block"><Summary q={q} action={payButton(false)} /></div>
      </div>
      {/* a phone: Pay stays in reach at the bottom */}
      <div className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-4 tw:pb-[calc(1rem+env(safe-area-inset-bottom))] tw:lg:hidden">{payButton(true)}</div>
    </SignupFrame>
  );
}

// the setup checklist is the next part (§10.21.13 step 4): until it is built, a calm page that says what comes next
