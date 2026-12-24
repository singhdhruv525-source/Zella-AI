// Step 1, the account (D-324, D-333): Google, Apple or a 6 digit email code, no password, on the split sign-in layout
// every Zella Voice sign-in shares (auth/AuthSplit.jsx). This is the only place an email code may create an account;
// the business sign-in never does. An email that already has an account is said at once (the owner's choice, D-333),
// through the signup-check function after the bot check; without the bot check set up the screen goes straight to
// the code, and signing in with it opens the person's own account (then "Add another business").
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Spinner } from "@/components/ui/spinner";
import { Icon } from "@/Icon";
import { AuthSplit } from "../auth/AuthSplit";
import { friendlyAuthError } from "../authErrors";
import { checkEmail } from "../formValidation";
import { supabase } from "../supabase";
import { emailExists, sendSignupCode, signupStart, signUpWith, verifySignupCode } from "./signupApi";
import { signupError } from "./signupModel";
import { TAP } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

const SITE_KEY = import.meta.env.VITE_TURNSTILE_SITE_KEY;

// Cloudflare Turnstile, only when its site key is set (VITE_TURNSTILE_SITE_KEY); otherwise nothing is shown. It runs
// invisibly and only asks the person to tick a box when it has to. A token works once, so every server call that checks
// it takes a fresh one: fresh() resets the widget and waits for its next token (CodeAnt #919: the email check and the
// code request each need their own).
function BotCheck({ control }) {
  const box = useRef(null);
  useEffect(() => {
    if (!SITE_KEY || !box.current) return undefined;
    let widget = null, live = true, current = "", waiting = [];
    const give = (t) => { current = t; const w = waiting; waiting = []; w.forEach((f) => f(t)); };
    const draw = () => {
      if (!live || !window.turnstile || !box.current) return;
      widget = window.turnstile.render(box.current, { sitekey: SITE_KEY, appearance: "interaction-only",
        action: "signup_email",   // the server refuses any other (signup-check/logic.ts)
        callback: (t) => give(t), "expired-callback": () => { current = ""; }, "error-callback": () => give("") });
    };
    // the token now (used up when taken), or the next one after a reset
    control.current = {
      fresh: () => new Promise((resolve) => {
        if (current) { const t = current; current = ""; resolve(t); return; }
        waiting.push((t) => { current = ""; resolve(t); });
        if (widget !== null) window.turnstile?.reset?.(widget);
      }),
    };
    if (window.turnstile) draw();
    else {
      const s = document.createElement("script");
      s.src = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
      s.async = true; s.onload = draw;
      document.head.appendChild(s);
    }
    return () => { live = false; control.current = null; if (widget !== null) window.turnstile?.remove?.(widget); };
  }, [control]);
  return SITE_KEY ? <div ref={box} /> : null;
}

// a fresh single-use token, or "" when the bot check isn't set up; gives up after 15 seconds
async function freshToken(control, wait = 15000) {
  if (!SITE_KEY || !control?.current) return "";
  return Promise.race([control.current.fresh(), new Promise((r) => setTimeout(() => r(""), wait))]);
}

function Shell({ title, lead, children, focusKey }) {
  // a new stage (exists, code, already uses Zella Voice) moves focus to its heading, not on the first paint
  const heading = useRef(null); const first = useRef(true);
  useEffect(() => { if (first.current) { first.current = false; return; } heading.current?.focus(); }, [focusKey]);
  return (
    <AuthSplit>
      <div className="zv tw:mx-auto tw:grid tw:w-full tw:max-w-sm tw:gap-5">
        <div className="tw:grid tw:gap-1 tw:text-center">
          <span className="tw:text-xs tw:text-muted-foreground">Step 1 of 9</span>
          <h1 ref={heading} tabIndex={-1} className="tw:outline-none tw:text-2xl tw:font-semibold tw:tracking-tight">{title}</h1>
          {lead ? <p className="tw:text-sm tw:text-muted-foreground">{lead}</p> : null}
        </div>
        {children}
      </div>
    </AuthSplit>
  );
}

export function SignupAccount({ session, status, refresh }) {
  const [email, setEmail] = useState("");
  const [stage, setStage] = useState("email");   // email | exists | code
  const [code, setCode] = useState("");
  const bot = useRef(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [starting, setStarting] = useState(false);

  // signed in without an open application: start one, unless they already use Zella Voice (then they choose)
  const start = async () => {
    setStarting(true); setError("");
    try { await signupStart(); await refresh(); } catch (e) { setError(signupError(e)); } finally { setStarting(false); }
  };
  const alreadyUses = Boolean(session && status && !status.application && status.has_business);
  useEffect(() => {
    if (session && status && !status.application && !status.has_business && !starting && !error) start();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [session, status]);

  if (session && status && !status.application) {
    if (alreadyUses) {
      return (
        <Shell focusKey="already" title="You already use Zella Voice" lead="Signed in. You can open your CRM, or sign up another business on this same account.">
          {error ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
          <Button className={`tw:w-full ${TAP}`} onClick={start} disabled={starting}>{starting ? <Spinner /> : <Icon name="add_business" size="sm" />}Add another business</Button>
          <Button variant="outline" className={`tw:w-full ${TAP}`} asChild><a href="/app">Open my CRM</a></Button>
        </Shell>
      );
    }
    return (
      <Shell focusKey="starting" title="Getting things ready" lead="One moment while we start your signup.">
        {error ? (
          <>
            <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{error}</p>
            <Button className={`tw:w-full ${TAP}`} onClick={start}>Try again</Button>
            <Button variant="outline" className={`tw:w-full ${TAP}`} onClick={() => supabase.auth.signOut()}>Use a different email</Button>
          </>
        ) : <div className="tw:flex tw:justify-center" role="status" aria-label="Starting"><Spinner /></div>}
      </Shell>
    );
  }

  const sendCode = async () => {
    setError("");
    const problem = checkEmail(email, { required: true });
    if (problem) { setError(problem); return; }
    setBusy(true);
    try {
      // the owner's choice (D-333): an email that already has an account is said at once, after the bot check
      if (SITE_KEY) {
        const t1 = await freshToken(bot);
        if (!t1) { setError("Please finish the quick check above, then continue."); return; }
        const answer = await emailExists(email.trim(), t1).catch(() => null);
        if (answer?.ok && answer.exists) { setStage("exists"); return; }
      }
      // the code request gets its own token: the first one was used up by the email check
      const t2 = await freshToken(bot);
      if (SITE_KEY && !t2) { setError("Please finish the quick check above, then continue."); return; }
      await sendSignupCode(email.trim(), t2 || undefined);
      setStage("code");
    } catch (e) {
      setError(friendlyAuthError(e));
    } finally { setBusy(false); }
  };
  const verify = async () => {
    setError(""); setBusy(true);
    try { await verifySignupCode(email.trim(), code.trim()); }   // the session arrives and the page moves on
    catch (e) { setError(friendlyAuthError(e)); }
    finally { setBusy(false); }
  };
  const social = async (provider) => {
    setError("");
    try { await signUpWith(provider); } catch (e) { setError(friendlyAuthError(e)); }
  };

  if (stage === "exists") {
    return (
      <Shell focusKey="exists" title="This email already has a Zella Voice account" lead="Sign in instead. Once you're in, you can add another business.">
        <Button className={`tw:w-full ${TAP}`} asChild><a href="/app">Sign in</a></Button>
        <Button variant="outline" className={`tw:w-full ${TAP}`} onClick={() => { setStage("email"); setEmail(""); }}>Use a different email</Button>
      </Shell>
    );
  }
  if (stage === "code") {
    return (
      <Shell focusKey="code" title="Check your email" lead={<>We sent a 6 digit code to <span className="tw:font-semibold tw:text-foreground">{email.trim()}</span>. It works for 10 minutes.</>}>
        <FieldGroup>
          <Field>
            <FieldLabel htmlFor="su-code">6 digit code</FieldLabel>
            <Input id="su-code" inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code}
              onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))} className="tw:h-12 tw:text-center tw:text-2xl tw:tracking-[0.5em]" />
          </Field>
        </FieldGroup>
        <BotCheck control={bot} />
        {error ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
        <Button className={`tw:w-full ${TAP}`} disabled={code.length !== 6 || busy} onClick={verify}>{busy ? <Spinner /> : null}Continue</Button>
        <div className="tw:flex tw:justify-between tw:text-sm">
          <Button variant="link" className={`tw:px-0 ${TAP}`} onClick={sendCode} disabled={busy}>Send a new code</Button>
          <Button variant="link" className={`tw:px-0 ${TAP}`} onClick={() => { setStage("email"); setCode(""); setError(""); }}>Use another email</Button>
        </div>
      </Shell>
    );
  }
  return (
    <Shell focusKey="email" title={`Let's get ${RECEPTIONIST} answering for you`} lead="Your AI receptionist is about 10 minutes away.">
      <div className="tw:grid tw:gap-3">
        <Button variant="outline" className={`tw:w-full ${TAP}`} onClick={() => social("google")}><Icon name="account_circle" size="sm" />Continue with Google</Button>
        <Button variant="outline" className={`tw:w-full ${TAP}`} onClick={() => social("apple")}><Icon name="ios" size="sm" />Continue with Apple</Button>
      </div>
      <div className="tw:flex tw:items-center tw:gap-3 tw:text-sm tw:text-muted-foreground"><Separator className="tw:flex-1" />or<Separator className="tw:flex-1" /></div>
      <FieldGroup>
        <Field>
          <FieldLabel htmlFor="su-email">Work email</FieldLabel>
          <Input id="su-email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)}
            onKeyDown={(e) => { if (e.key === "Enter") sendCode(); }} className="tw:h-11" />
          <FieldDescription>We email you a 6 digit code. No password needed.</FieldDescription>
        </Field>
      </FieldGroup>
      <BotCheck control={bot} />
      {error ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
      <Button className={`tw:w-full ${TAP}`} onClick={sendCode} disabled={busy}>{busy ? <Spinner /> : null}Continue with email</Button>
      <p className="tw:text-center tw:text-sm tw:text-muted-foreground">Already have an account? <a href="/app" className="tw:font-semibold tw:text-foreground tw:underline">Sign in</a></p>
    </Shell>
  );
}
