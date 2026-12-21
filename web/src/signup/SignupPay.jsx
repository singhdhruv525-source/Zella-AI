// Step 8 of self sign-up, Payment (ARCHITECTURE §10.21 step 8; owner approved mock-ups, D-333; D-329, D-323, D-321):
// "Pay and start setup", top to bottom (owner, 21 Dec 2026): the server's total first (zella_signup_checkout_preview, on
// arrival, nothing made); then how to pay, the UI Kit's tilting card picture on the left (a phone: above) and on its
// right Stripe's Express Checkout (Apple Pay, Google Pay), "or pay by card" and the Payment Element, styled to our
// tokens; then Automatic payment with the approved words and "I agree"; then Pay. The picture shows only what the page
// may know: the brand once Stripe says it, the name typed here, dots, and the last 4 digits after payment (server).
// Never a trial; automatic payment on; the refund promise. Ticking the agreement opens the payment form: billing-api
// prices again (PRICE_CHANGED with the new total when it moved), records the agreement with the checkout, and only then
// does Stripe's form get its client secret (a Checkout Session's form can't exist before the session). A declined card says so in words with Try again. Paid only when OUR server says so
// (Stripe's verified first invoice), then "Paid. Thank you." and on to the setup checklist (the next part).
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { Tilt } from "@/components/zv/Tilt.jsx";
import { Icon } from "@/Icon";
import { declineOf } from "../billing/declines.js";
import { consentHash } from "../../supabase/functions/_shared/paymentConsent.js";
import { signupPayPreview, signupPayReturn, signupPayStart } from "./signupApi";
import { mountSignupPayment } from "./signupStripe";
import { AUTOPAY_WORDS, REFUND_PROMISE, paymentState, quoteLines, signupError } from "./signupModel";
import { SignupFrame, SignupMessage, TAP } from "./SignupFrame";

const BRAND = { visa: "VISA", mastercard: "Mastercard", amex: "AMEX", discover: "Discover" };
const newKey = () => `signup-${globalThis.crypto?.randomUUID?.() ?? Date.now().toString(36)}`;
const POLL_MS = 2000, POLL_TRIES = 30;

function CardPicture({ name, brand, last4 }) {
  return (
    <Tilt glare glareOpacity={0.4} maxTilt={15} scale={1.04}
      className="tw:flex tw:aspect-[1.586] tw:w-full tw:max-w-[340px] tw:flex-col tw:justify-between tw:rounded-2xl tw:p-6 tw:text-[var(--zella-on-primary)] tw:shadow-[var(--zella-shadow-pop)]"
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

function SummaryLoading() {
  return <p role="status" className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Spinner />Getting your total</p>;
}

function Summary({ quote, planName }) {
  const q = quoteLines(quote, planName);
  if (!q) return null;
  return (
    <Card className="tw:gap-4 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Total today</CardTitle><CardDescription>Then {q.renewal} on each renewal date.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-4">
        <dl className="tw:grid tw:gap-2 tw:text-sm">
          {q.lines.map(([k, v]) => <div key={k} className="tw:flex tw:justify-between tw:gap-3"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:font-medium tw:tabular-nums">{v}</dd></div>)}
        </dl>
        <Separator />
        <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:font-semibold">Total today</span><span className="tw:text-lg tw:font-semibold tw:tabular-nums">{q.total}</span></div>
        <p className="tw:text-sm tw:text-muted-foreground">Plus applicable sales tax.</p>
      </CardContent>
    </Card>
  );
}

// a check that bursts once after payment; still with reduced motion
function PaidBurst({ total, last4 }) {
  return (
    <div className="tw:flex tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-[var(--zella-success-border)] tw:bg-[var(--zella-success-bg)] tw:p-4" role="status">
      <span className="tw:relative tw:grid tw:size-12 tw:place-items-center">
        <span className="tw:absolute tw:inset-0 tw:rounded-full tw:bg-[var(--zella-success)] tw:opacity-30 tw:motion-safe:animate-ping" aria-hidden="true" />
        <span className="tw:relative tw:grid tw:size-12 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-success)] tw:text-[var(--zella-on-success)]"><Icon name="check" /></span>
      </span>
      <span>
        <span className="tw:block tw:font-semibold">Payment received</span>
        <span className="tw:text-sm tw:text-[var(--zella-text-2)]">{total ? `${total} paid` : "Your payment went through"}{last4 ? ` on the card ending ${last4}` : ""}. A receipt is on its way to your email.</span>
      </span>
    </div>
  );
}

export function SignupPay({ status, refresh, go, catalog }) {
  const app = status?.application ?? {};
  const already = ["paid", "checklist_done", "submitted", "changes_requested"].includes(app.status);
  const planName = (catalog?.catalog?.plans ?? []).find((p) => p.tier === app.plan?.tier)?.name;
  const [agreed, setAgreed] = useState(false);
  const [phase, setPhase] = useState(already ? "paid" : "consent");   // consent, opening, ready, confirming, checking, paid, error
  const [problem, setProblem] = useState(null);   // { title, body } in words
  const [quote, setQuote] = useState(null);
  const [name, setName] = useState("");
  const [brand, setBrand] = useState(null);
  const [complete, setComplete] = useState(false);
  const [wallets, setWallets] = useState(true);
  const [card, setCard] = useState(null);
  const key = useRef(newKey());
  const form = useRef(null);
  const expressSlot = useRef(null), paymentSlot = useRef(null);
  const returned = useMemo(() => new URLSearchParams(globalThis.location?.search ?? "").get("checkout") === "return", []);

  useEffect(() => () => form.current?.destroy(), []);

  // the price first, from the server (a read of the caller's own application; nothing is made, Stripe isn't asked)
  useEffect(() => {
    let live = true;
    signupPayPreview().then((r) => { if (live && r?.quote) setQuote(r.quote); })
      .catch((e) => { if (live) setProblem({ title: "We couldn't load your total", body: signupError(e) }); });
    return () => { live = false; };
  }, []);

  // asks OUR server, a few times, whether Stripe's first invoice confirmed it (never trusts the page's own confirm)
  const check = useCallback(async () => {
    setPhase("checking");
    for (let i = 0; i < POLL_TRIES; i++) {
      try {
        const r = await signupPayReturn();
        if (r?.signup?.quote) setQuote(r.signup.quote);
        if (paymentState(r?.signup) === "paid") {
          if (r.card) setCard(r.card);
          setPhase("paid");
          await refresh().catch(() => null);
          return;
        }
      } catch { /* keep asking: the payment may still be on its way */ }
      await new Promise((res) => setTimeout(res, POLL_MS));
    }
    setProblem({ title: "Checking your payment…", body: "We couldn't confirm your payment yet. Please don't pay again; this page updates when it does." });
  }, [refresh]);

  // back from a bank's or wallet's own page: ask the server (after this render, never inside it)
  useEffect(() => {
    if (!returned || already) return undefined;
    const t = setTimeout(check, 0);
    return () => clearTimeout(t);
  }, [returned, already, check]);

  const onEvent = useCallback((e) => {
    if (e.type === "brand") setBrand(e.brand);
    else if (e.type === "complete") setComplete(e.complete);
    else if (e.type === "wallets") setWallets(e.available);
    else if (e.type === "confirming") { setProblem(null); setPhase("confirming"); }
    else if (e.type === "confirmed") check();
    else if (e.type === "failed") {
      const d = declineOf(e.error);
      if (d?.kind === "unknown") { setProblem({ title: d.title, body: d.body }); check(); return; }
      setProblem(d ? { title: d.title, body: d.body } : { title: "Check the card details", body: e.error?.message ?? "Then try again." });
      setPhase("ready");
    }
  }, [check]);

  // ticking the agreement opens the form: the server prices it again (it must match the total shown), records the
  // agreement with the checkout, and only then does Stripe's form get its client secret
  const open = useCallback(async () => {
    const shown = Number(quote?.total_minor);
    if (!Number.isSafeInteger(shown) || shown <= 0) { setAgreed(false); return; }
    setPhase("opening"); setProblem(null);
    try {
      const r = await signupPayStart(key.current, await consentHash(AUTOPAY_WORDS), shown);
      if (r?.quote) setQuote(r.quote);
      if (r?.status === "processing") { check(); return; }
      if (r?.status !== "open" || typeof r.client_secret !== "string") throw new Error("CHECKOUT_NOT_READY");
      form.current?.destroy();
      form.current = await mountSignupPayment({ express: expressSlot.current, payment: paymentSlot.current },
        { clientSecret: r.client_secret, publishableKey: r.publishable_key, livemode: r.livemode, onEvent,
          returnUrl: `${globalThis.location.origin}/signup/pay?checkout=return` });
      setPhase("ready");
    } catch (e) {
      if (e?.code === "PRICE_CHANGED") {
        // the new total on screen before anyone pays; the agreement is given again for it
        if (e.quote) setQuote(e.quote);
        const now = e.quote ? quoteLines(e.quote, planName)?.total : null;
        setProblem({ title: "The price changed", body: now ? `Your total today is now ${now}. Check it, then tick I agree again. You weren't charged.` : signupError(e) });
        setAgreed(false); key.current = newKey(); setPhase("consent");
        return;
      }
      const stripe = e?.code === "STRIPE_JS" || e?.code === "MODE_MISMATCH";
      setProblem(stripe ? { title: "The payment form couldn't load", body: "Check your connection, then try again. You weren't charged." } : { title: "We couldn't open the payment form", body: signupError(e) });
      setPhase("error");
    }
  }, [onEvent, check, quote, planName]);

  const tick = (v) => { setAgreed(v === true); if (v === true && phase === "consent") open(); };
  const tryAgain = () => { setProblem(null); key.current = newKey(); if (agreed) open(); else setPhase("consent"); };
  const pay = () => form.current?.submit();

  if (phase === "setup") return <SignupSetupNext onBack={() => setPhase("paid")} />;
  if (phase === "paid") {
    return (
      <SignupFrame step="pay" title="Paid. Thank you." lead="Your payment went through. Next: a few quick things before we go live." next="Continue to setup"
        onNext={() => setPhase("setup")}>
        <div className="tw:grid tw:gap-4">
          <PaidBurst total={quote ? quoteLines(quote, planName)?.total : null} last4={card?.last4} />
          <p className="tw:text-sm tw:text-muted-foreground">{REFUND_PROMISE}</p>
        </div>
      </SignupFrame>
    );
  }
  const formShown = phase !== "consent" && phase !== "error";
  const busy = phase === "opening" || phase === "confirming" || phase === "checking";
  const lines = quoteLines(quote, planName);
  return (
    <SignupFrame step="pay" title="Pay and start setup" lead="Pay for your plan and setup. Nothing goes live until Zella Voice approves your business."
      wide onBack={busy ? undefined : () => go("review")} next={null} aside={<Summary quote={quote} planName={planName} />}>
      <div className="tw:grid tw:gap-6">
        {problem ? (
          <Alert className="tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]" role="alert">
            <Icon name="error" size="sm" />
            <AlertTitle>{problem.title}</AlertTitle>
            <AlertDescription><p>{problem.body}</p>{phase === "error" || phase === "ready" ? <Button className={`tw:mt-3 ${TAP}`} onClick={tryAgain}><Icon name="refresh" size="sm" />Try again</Button> : null}</AlertDescription>
          </Alert>
        ) : null}
        {/* 1. the total first (on a phone; on a wide screen it sits in the right column) */}
        <div className="tw:lg:hidden">{lines ? <Summary quote={quote} planName={planName} /> : <SummaryLoading />}</div>
        {/* 2. how to pay: the card picture on the left, the wallets and Stripe's card form on its right (a phone: above) */}
        <Card className="tw:shadow-none">
          <CardHeader><CardTitle>Payment details</CardTitle><CardDescription>Stripe, the payment service, holds your card. Card details never reach Zella Voice.</CardDescription></CardHeader>
          <CardContent className="tw:grid tw:items-start tw:gap-6 tw:md:grid-cols-[minmax(0,1fr)_minmax(0,1fr)]">
            <div className="tw:flex tw:justify-center tw:md:sticky tw:md:top-24"><CardPicture name={name} brand={brand} last4={card?.last4} /></div>
            <div className="tw:grid tw:gap-4">
              {phase === "consent" ? <p className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-4 tw:text-sm tw:text-muted-foreground">Apple Pay, Google Pay and the secure card form open when you tick I agree under Automatic payment. Nothing is charged until you press Pay.</p> : null}
              {phase === "opening" ? <p role="status" className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Spinner />Opening the secure payment form</p> : null}
              <div hidden={!formShown} className={formShown ? "tw:grid tw:gap-3" : "tw:hidden"}>
                <div ref={expressSlot} />
                {wallets ? <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or pay by card<Separator className="tw:flex-1" /></div> : null}
              </div>
              <Field>
                <FieldLabel htmlFor="card-name">Name on card</FieldLabel>
                <Input id="card-name" value={name} onChange={(e) => setName(e.target.value.slice(0, 60))} autoComplete="cc-name" className="tw:h-11" />
                <FieldDescription>Shown on the card picture.</FieldDescription>
              </Field>
              <div hidden={!formShown} className={`${formShown ? "tw:grid" : "tw:hidden"} tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-4`}>
                <span className="tw:flex tw:items-center tw:gap-1.5 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground"><Icon name="lock" size="sm" />Stripe's secure form</span>
                <div ref={paymentSlot} />
              </div>
            </div>
          </CardContent>
        </Card>
        {/* 3. automatic payment and the agreement, at the bottom, right above Pay (owner, 21 Dec 2026) */}
        <Card className="tw:shadow-none">
          <CardHeader><CardTitle>Automatic payment</CardTitle><CardDescription>On for everyone. Your card is charged on each renewal date, so your receptionist never stops. You can turn it off later in Billing.</CardDescription><CardAction><Switch checked disabled aria-label="Automatic payment, on" /></CardAction></CardHeader>
          <CardContent className="tw:grid tw:gap-4">
            <label htmlFor="autopay-consent" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
              <Checkbox id="autopay-consent" checked={agreed} onCheckedChange={tick} disabled={busy || !lines} className="tw:mt-0.5" />
              <span className="tw:text-sm">{AUTOPAY_WORDS}</span>
            </label>
            <p className="tw:text-sm tw:text-muted-foreground">{REFUND_PROMISE}</p>
          </CardContent>
        </Card>
        {/* 4. Pay */}
        <div className="tw:grid tw:gap-2">
          <Button size="lg" className={`tw:h-12 tw:w-full ${TAP}`} disabled={phase !== "ready" || !complete || !agreed} aria-busy={busy || undefined} onClick={pay}>
            {busy ? <Spinner /> : <Icon name="lock" size="sm" />}{phase === "checking" ? "Checking your payment" : lines ? `Pay ${lines.total}` : "Pay"}
          </Button>
          <p className="tw:flex tw:items-center tw:justify-center tw:gap-1 tw:text-center tw:text-xs tw:text-muted-foreground"><Icon name="lock" size="sm" />Paid securely with Stripe, the payment service.</p>
        </div>
      </div>
    </SignupFrame>
  );
}

// the setup checklist is the next part (§10.21.13 step 4): until it is built, a calm page that says what comes next
export function SignupSetupNext({ onBack }) {
  return (
    <SignupMessage icon="checklist" title="Almost there" action={<Button variant="outline" className={TAP} onClick={onBack}>Back</Button>}>
      Your payment is done. The setup checklist (your ID, your phone, notifications and a test call) opens here soon.
    </SignupMessage>
  );
}
