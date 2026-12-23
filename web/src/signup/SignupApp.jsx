// Self sign-up on the web (ARCHITECTURE §10.21; D-324, D-333, D-334): /signup and its steps 1 to 7. The whole flow
// sits behind the self_signup_live switch (off): while it is off every page says "Signups open soon". Each page asks
// the server where the person is (zella_signup_status) and opens the furthest step they may reach; every save goes
// through the applicant functions in sql/zella_self_signup.sql, which check the caller and only move forward.
// Payment (step 8) is SignupPay.jsx; the setup checklist (step 9) SignupChecklist.jsx; after Submit, SignupWaiting.jsx.
import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Spinner } from "@/components/ui/spinner";
import { supabase } from "../supabase";
import { refused } from "../lib/recheck";
import { changesGo, decidePage, errorCode, pathOf, signupError, stepFromPath } from "./signupModel";
import { loadCatalog, signupAvailable, signupStatus } from "./signupApi";
import { SignupMessage, TalkLink, TAP } from "./SignupFrame";
import HelpChat from "./HelpChat";
import { TeamMarksProvider } from "./TeamFilled";
import { SignupWelcome } from "./SignupWelcome";
import { SignupAccount } from "./SignupAccount";
import { SignupConsent, SignupBusiness, SignupVoice } from "./SignupSteps";
import { SignupTeach } from "./SignupTeach";
import { SignupPlan, SignupReview } from "./SignupPlan";
import { SignupPay } from "./SignupPay";
import { SignupChecklist } from "./SignupChecklist";
import { SignupWaiting } from "./SignupWaiting";
import "../settings/settings.css";


// the steps that read the catalog (voices, consent texts, industries, price list)
const CATALOG_PAGES = ["consent", "business", "voice", "plan", "review"];

// a read that failed: its words, and whether the server clearly said no (then nothing read before stays on screen)
function readProblem(e) {
  const no = refused(e, e?.status);
  return { refused: no, words: no && !errorCode(e) ? "This sign in can't open your signup right now. Try again, or sign in again." : signupError(e) };
}

export default function SignupApp() {
  const [path, setPath] = useState(() => window.location.pathname);
  const [session, setSession] = useState(undefined);   // undefined while reading, null signed out

  // the address changes without a page load; Back and Forward in the browser work too
  useEffect(() => {
    const onPop = () => setPath(window.location.pathname);
    window.addEventListener("popstate", onPop);
    return () => window.removeEventListener("popstate", onPop);
  }, []);
  const go = useCallback((step, { replace = false } = {}) => {
    const to = pathOf(step);
    if (to !== window.location.pathname) window.history[replace ? "replaceState" : "pushState"]({}, "", to);
    setPath(to);
    window.scrollTo?.({ top: 0 });
  }, []);

  useEffect(() => {
    let live = true;
    supabase.auth.getSession().then(({ data }) => { if (live) setSession(data?.session ?? null); }, () => { if (live) setSession(null); });
    const { data: listener } = supabase.auth.onAuthStateChange((_event, s) => { if (live) setSession(s ?? null); });
    return () => { live = false; listener?.subscription?.unsubscribe(); };
  }, []);

  if (session === undefined) return <Checking />;
  // One page per person: when someone else signs in, or this person signs out, everything read for or typed by the first
  // one goes with their page, and an answer still on its way to them is never shown (CodeAnt on #960).
  const who = session?.user?.id ?? null;
  return <PersonSignup key={who ?? "signed out"} session={session} path={path} go={go} />;
}

function Checking() {
  return <div className="zv tw:grid tw:min-h-screen tw:place-items-center tw:bg-[var(--zella-bg)]" role="status" aria-label="Loading"><Spinner /></div>;
}

function PersonSignup({ session, path, go: goTo }) {
  const [status, setStatus] = useState(null);          // zella_signup_status, or { available } before sign in
  const [catalog, setCatalog] = useState(null);
  const [catalogProblem, setCatalogProblem] = useState("");
  const [catalogAttempt, setCatalogAttempt] = useState(0);
  const [problem, setProblem] = useState(null);        // the last read that failed: { words, refused }
  const [attempt, setAttempt] = useState(0);
  // a save that ends after its person has gone never moves the next one's page
  const here = useRef(false);
  useEffect(() => { here.current = true; return () => { here.current = false; }; }, []);
  const go = useCallback((...to) => { if (here.current) goTo(...to); }, [goTo]);

  const refresh = useCallback(async () => {
    const s = await signupStatus();
    setStatus(s);
    return s;
  }, []);

  // where the person is: the server's status when signed in, else only whether sign-up is open. Read again when the
  // sign in is refreshed or the tab comes back: a read that fails then keeps the step and what was typed (below).
  useEffect(() => {
    let live = true;
    (session ? signupStatus() : signupAvailable().then((available) => ({ available, application: null })))
      .then((s) => { if (live) { setStatus(s); setProblem(null); } })
      .catch((e) => { if (!live) return; const p = readProblem(e); if (p.refused) setStatus(null); setProblem(p); });
    return () => { live = false; };
  }, [session, attempt]);

  // the voices, consent text, industries and price list, once signed in
  useEffect(() => {
    if (!session || !status?.available || catalog) return undefined;
    let live = true;
    // a failed load is said in words with Try again (CodeAnt #919), never a page that waits forever
    loadCatalog().then((c) => { if (!live) return; if (c?.ok) setCatalog(c); else setCatalogProblem(signupError(c)); })
      .catch((e) => { if (live) setCatalogProblem(signupError(e)); });
    return () => { live = false; };
  }, [session, status?.available, catalog, catalogAttempt]);

  const requested = stepFromPath(path);
  const decision = !status && !problem ? null : decidePage(requested, { signedIn: Boolean(session), status });
  // a step not reached yet (or a signed out person on a step): the address bar shows the page that opens instead
  useEffect(() => {
    if (decision?.redirect && decision.redirect !== window.location.pathname) window.history.replaceState({}, "", decision.redirect);
  }, [decision?.redirect]);

  // one failed read behind an open page says so above it, never instead of it, whichever page that is; a refusal
  // let go of what was read before (above), so trying again never brings it back unread
  const keeps = Boolean(problem && status);
  if (problem && !keeps) {
    return (
      <SignupMessage icon="wifi_off" title="We couldn't load your signup" action={<Button className={TAP} onClick={() => { setProblem(null); setAttempt((n) => n + 1); }}>Try again</Button>}>
        {problem.words}
      </SignupMessage>
    );
  }
  const failedStep = Boolean(catalogProblem && session && CATALOG_PAGES.includes(decision?.page));
  const typed = !failedStep && !["closed", "welcome", "waiting"].includes(decision?.page);   // pages with nothing typed on them
  const notice = keeps ? (
    <div role="status" data-signup-check className="zv tw:flex tw:flex-wrap tw:items-center tw:justify-center tw:gap-x-4 tw:gap-y-1 tw:border-b tw:border-border tw:bg-muted tw:px-4 tw:py-2 tw:text-sm">
      <span>We couldn&apos;t check your signup just now.{typed ? " What you typed is still here." : ""}</span>
      <Button variant="outline" size="sm" className={TAP} onClick={() => setAttempt((n) => n + 1)}>Try again</Button>
    </div>
  ) : null;
  if (failedStep) {
    return (
      <>{notice}<SignupMessage icon="wifi_off" title="We couldn't load this step" action={<Button className={TAP} onClick={() => { setCatalogProblem(""); setCatalogAttempt((n) => n + 1); }}>Try again</Button>}>
        {catalogProblem}
      </SignupMessage></>
    );
  }
  if (!decision) return <Checking />;
  if (decision.page === "closed") {
    return (
      <>{notice}<SignupMessage icon="schedule" title="Signups open soon" action={<TalkLink className={`tw:inline-flex tw:items-center tw:rounded-[var(--zella-radius-md)] tw:bg-primary tw:px-4 tw:font-semibold tw:text-primary-foreground ${TAP}`}>Talk to Zella Voice</TalkLink>}>
        Talk to Zella Voice to get started. We'll set up your AI receptionist with you.
      </SignupMessage></>
    );
  }
  const props = { status, refresh, go, catalog, session };
  // Zella Voice asked for changes (sql/zella_signup_approval.sql): a reopened step returns to the checklist when saved
  const stepProps = { ...props, go: changesGo(go, status?.application?.status === "changes_requested") };
  const page = signupPage(decision.page, { props, stepProps, go });
  // D-348: the steps the Zella Voice team filled in, shown on every step until the business checks them
  const appStatus = status?.application?.status;
  const marksOn = Boolean(session && appStatus && !["submitted", "approved", "live", "declined", "refunded", "abandoned"].includes(appStatus));
  // Zella Voice Help on every step once signed in (D-341); it shows nothing while support_chat_live is off
  return (
    <>
      {notice}
      <TeamMarksProvider enabled={marksOn} go={go}>
        {session && decision.page !== "welcome" ? <>{page}<HelpChat step={decision.page} go={go} /></> : page}
      </TeamMarksProvider>
    </>
  );
}

function signupPage(name, { props, stepProps, go }) {
  switch (name) {
    case "welcome": return <SignupWelcome go={go} />;
    case "account": return <SignupAccount {...props} />;
    case "consent": return <SignupConsent {...stepProps} />;
    case "business": return <SignupBusiness {...stepProps} />;
    case "teach": return <SignupTeach {...stepProps} />;
    case "voice": return <SignupVoice {...stepProps} />;
    case "plan": return <SignupPlan {...stepProps} />;
    case "review": return <SignupReview {...stepProps} />;
    case "pay": return <SignupPay {...props} />;
    case "setup": return <SignupChecklist {...props} />;
    case "waiting": return <SignupWaiting {...props} />;
    default:
      return (
        <SignupMessage icon="explore" title="This page isn't part of signup" action={<Button variant="outline" className={TAP} onClick={() => go("welcome")}>Go to the start</Button>}>
          Your answers are saved, and you can carry on from the first step.
        </SignupMessage>
      );
  }
}
