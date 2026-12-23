// The frame every self sign-up step sits in, from the approved mock-ups (D-333; origin/claude/self-signup-mockup,
// signup/SignupParts.jsx) and the owner's shadcn UI Kit (onboarding-flow and checkout1, read only): the top bar with
// the Zella Voice logo, the step tracker and Help; one card per step with "Step N of 9", a progress bar that moves
// forward, "About N minutes left", the title (it takes focus when the step opens), a quiet "Saved just now" (only after a save in this visit), the content,
// and Back and Continue. Wide steps (Teach the receptionist, Plan, Review) use the checkout layout with a summary on the right. Steps
// slide and fade in (200 ms) and nothing moves with reduced motion (owner, 21 Dec 2026: smooth onboarding).
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardFooter, CardHeader } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Spinner } from "@/components/ui/spinner";
import { Icon } from "@/Icon";
import { usePlatformInfo } from "../platformInfo";
import { STEPS, minutesLeft, stepNumber } from "./signupModel";
import { TeamFilledNote } from "./TeamFilled";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";

const MOTION = `@keyframes zv-step-in{from{opacity:0;transform:translateX(16px)}to{opacity:1;transform:none}}
.zv-step-in{animation:zv-step-in 200ms cubic-bezier(0.16,1,0.3,1) both}
@media (prefers-reduced-motion: reduce){.zv-step-in{animation:none}}`;

// "Talk to Zella Voice": the support email set in Settings (zella_platform_public_info), else the public status page
export function TalkLink({ children = "Talk to Zella Voice", className = "tw:font-semibold tw:text-foreground tw:underline" }) {
  const info = usePlatformInfo();
  const href = info.support_email ? `mailto:${info.support_email}` : info.website || "/status";
  return <a href={href} className={className}>{children}</a>;
}

function Tracker({ step }) {
  const n = stepNumber(step);
  if (!n) return null;
  return (
    <ol className="tw:hidden tw:items-center tw:gap-1 tw:xl:flex" aria-label="Signup steps">
      {STEPS.map((s) => {
        const state = s.n < n ? "done" : s.n === n ? "now" : "next";
        return (
          <li key={s.key} className="tw:flex tw:items-center tw:gap-1" aria-current={state === "now" ? "step" : undefined}>
            <span className={`tw:grid tw:size-6 tw:place-items-center tw:rounded-full tw:text-xs tw:font-semibold ${state === "done" ? "tw:bg-primary tw:text-primary-foreground" : state === "now" ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)] tw:ring-2 tw:ring-[var(--zella-live)] tw:ring-offset-1 tw:ring-offset-card" : "tw:border tw:border-border tw:text-muted-foreground"}`}>
              {state === "done" ? <Icon name="check" size="sm" /> : s.n}
            </span>
            <span className={`tw:text-sm ${state === "now" ? "tw:font-semibold" : "tw:text-muted-foreground"}`}>{s.label}</span>
            {s.n < STEPS.length ? <span aria-hidden="true" className="tw:mx-0.5 tw:h-px tw:w-3 tw:bg-border" /> : null}
          </li>
        );
      })}
    </ol>
  );
}

// "Saved just now" only after a save in this visit; "Saved" (no time) for what was saved before; a failed save says so
// in words with Try again
export function SaveNote({ state, onRetry }) {
  if (!state) return null;
  if (state === "stored") return <span className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Icon name="check" size="sm" />Saved</span>;
  if (state === "saving") return <span role="status" className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-muted-foreground"><Spinner className="tw:size-3" />Saving</span>;
  if (state === "failed") {
    return (
      <span role="status" className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-[var(--zella-danger)]">
        <Icon name="error" size="sm" />Couldn't save.
        {onRetry ? <button type="button" onClick={onRetry} className="tw:min-h-[var(--zella-tap-min)] tw:font-semibold tw:underline">Try again</button> : null}
      </span>
    );
  }
  return <span role="status" className="tw:flex tw:items-center tw:gap-1 tw:text-xs tw:text-[var(--zella-success)]"><Icon name="check" size="sm" />Saved just now</span>;
}

function StepHeader({ step, title, lead, saved, onRetry }) {
  const n = stepNumber(step);
  const total = STEPS.length;
  const [shown, setShown] = useState(n ? ((n - 1) / total) * 100 : 0);
  const heading = useRef(null);
  useEffect(() => {
    heading.current?.focus({ preventScroll: true });
    const id = requestAnimationFrame(() => setShown(n ? (n / total) * 100 : 0));
    return () => cancelAnimationFrame(id);
  }, [n, total]);
  const left = minutesLeft(step);
  return (
    <div className="tw:grid tw:gap-1">
      {n ? (
        <>
          <div className="tw:mb-1 tw:flex tw:items-center tw:justify-between tw:text-xs tw:tabular-nums tw:text-muted-foreground"><span>Step {n} of {total}</span><span>{STEPS[n - 1].label}</span></div>
          <Progress value={shown} aria-label={`Step ${n} of ${total}`} className="tw:h-1.5 tw:[&>*]:duration-500" />
          {left ? <div className="tw:mb-3 tw:mt-1 tw:text-xs tw:text-muted-foreground">About {left} {left === 1 ? "minute" : "minutes"} left</div> : <div className="tw:mb-3" />}
        </>
      ) : null}
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-3 tw:gap-y-1">
        {title ? <h1 ref={heading} tabIndex={-1} style={{ outline: "none" }} className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:leading-tight tw:tracking-tight">{title}</h1> : null}
        <SaveNote state={saved} onRetry={onRetry} />
      </div>
      {lead ? <p className="tw:text-base tw:text-muted-foreground">{lead}</p> : null}
    </div>
  );
}

// Back on the left; a hint (why Continue is off) and Continue on the right; sticky at the bottom on a phone
function StepFooter({ onBack, next, onNext, hint, busy, error }) {
  return (
    <div className="tw:grid tw:w-full tw:gap-2">
      {error ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
      {/* on a phone the hint gets its own line above the buttons, so why Continue is off is always visible */}
      {hint ? <p id="zv-step-hint" className="tw:text-sm tw:text-muted-foreground tw:sm:hidden">{hint}</p> : null}
      <div className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-2">
        {onBack ? <Button variant="outline" className={TAP} onClick={onBack}><Icon name="arrow_back" size="sm" />Back</Button> : <span />}
        <div className="tw:flex tw:items-center tw:gap-3">
          {hint ? <span aria-hidden="true" className="tw:hidden tw:text-sm tw:text-muted-foreground tw:sm:inline">{hint}</span> : null}
          {next ? (
            <Button className={`tw:min-w-[140px] ${TAP}`} disabled={Boolean(hint) || busy} aria-busy={busy || undefined} aria-describedby={hint ? "zv-step-hint" : undefined} onClick={onNext}>
              {busy ? <Spinner /> : null}{next}{!busy ? <Icon name="arrow_forward" size="sm" /> : null}
            </Button>
          ) : null}
        </div>
      </div>
    </div>
  );
}

export function TopBar({ step }) {
  return (
    <header className="tw:sticky tw:top-0 tw:z-10 tw:border-b tw:border-border tw:bg-card">
      <div className="tw:mx-auto tw:flex tw:max-w-[1280px] tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-3 tw:lg:px-6">
        <a href="/signup" aria-label="Zella Voice signup"><img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:h-8 tw:w-auto" /></a>
        <Tracker step={step} />
        <TalkLink className={`tw:inline-flex tw:items-center tw:gap-1 tw:rounded-[var(--zella-radius-md)] tw:px-3 tw:text-sm tw:font-medium ${TAP}`}><Icon name="help" size="sm" />Help</TalkLink>
      </div>
    </header>
  );
}

// step, title, lead: the step and its heading. onBack, next (the label), onNext, hint, busy, error: the footer.
// wide: the checkout layout, with aside as the sticky summary on the right. saved, onRetry: the save note.
// above: a small link over the title (the payment page's "Back to review"); footer={false}: the page has its own action bar
export function SignupFrame({ step, title, lead, children, onBack, next = "Continue", onNext, hint, busy, error, aside, wide = false, saved, onRetry, above, footer: showFooter = true }) {
  const footer = <StepFooter onBack={onBack} next={next} onNext={onNext} hint={hint} busy={busy} error={error} />;
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <style>{MOTION}</style>
      <TopBar step={step} />
      {wide ? (
        <main key={step} className="zv-step-in tw:mx-auto tw:max-w-[1152px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:px-6 tw:lg:pb-12 tw:lg:pt-10">
          <TeamFilledNote page={step} />
          <div className="tw:mb-6 tw:max-w-[720px]">{above}<StepHeader step={step} title={title} lead={lead} saved={saved} onRetry={onRetry} /></div>
          {aside ? (
            <div className="tw:grid tw:items-start tw:gap-8 tw:lg:grid-cols-[minmax(0,1fr)_24rem] tw:lg:gap-10">
              <div className="tw:min-w-0">{children}</div>
              <div className="tw:hidden tw:lg:sticky tw:lg:top-24 tw:lg:block">{aside}</div>
            </div>
          ) : children}
          {showFooter ? <div className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-3 tw:pb-[calc(0.75rem+env(safe-area-inset-bottom))] tw:lg:static tw:lg:mt-8 tw:lg:border-0 tw:lg:bg-transparent tw:lg:p-0">{footer}</div> : null}
        </main>
      ) : (
        <main key={step} className="zv-step-in tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-36 tw:pt-8 tw:lg:pb-12 tw:lg:pt-12">
          <TeamFilledNote page={step} />
          <Card className="tw:shadow-none">
            <CardHeader><StepHeader step={step} title={title} lead={lead} saved={saved} onRetry={onRetry} /></CardHeader>
            <CardContent>{children}</CardContent>
            <CardFooter className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-3 tw:pb-[calc(0.75rem+env(safe-area-inset-bottom))] tw:lg:static tw:lg:z-auto tw:lg:py-3">{footer}</CardFooter>
          </Card>
        </main>
      )}
    </div>
  );
}

// a calm full page message (sign-up closed, loading, a load error) in the same frame
export function SignupMessage({ icon = "info", title, children, action }) {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <style>{MOTION}</style>
      <TopBar step="welcome" />
      <main className="zv-step-in tw:mx-auto tw:grid tw:max-w-[560px] tw:gap-4 tw:px-4 tw:pt-16 tw:text-center">
        <span aria-hidden="true" className="tw:mx-auto tw:grid tw:size-14 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-primary-soft)]"><Icon name={icon} /></span>
        <h1 tabIndex={-1} className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:tracking-tight">{title}</h1>
        <div className="tw:text-base tw:text-muted-foreground">{children}</div>
        {action ? <div className="tw:flex tw:justify-center tw:gap-2">{action}</div> : null}
      </main>
    </div>
  );
}
