// Development only: the frame every WEB self sign-up screen sits in (/dev/mockups/su-*). Lined up with the owner's shadcn
// UI Kit (read only, 21 Dec 2026): the top bar carries the Zella Voice logo, the step tracker and Help; each step is the
// kit's onboarding-flow card (pages/onboarding-flow): "Step N of M" and a progress bar in the card header, the title and
// one line, the content, and a footer with Back on the left and Continue on the right with a hint while it is off. Wide
// steps (plan, review, payment, setup) follow the kit's checkout page instead (blocks/ecommerce checkout1): the same
// header without the outer card, the content and a sticky summary card on the right. Phone: the tracker folds to
// "Step 3 of 9" with a bar, and the actions stick to the bottom.
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Progress } from "@/components/ui/progress";
import { Icon } from "@/Icon";
import { STEPS } from "./signupData.js";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";

// A label for a feature the chosen plan may not have yet (plans come later): shown, never hidden.
export function PlanLabel({ children }) {
  return (
    <span className="tw:inline-flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-[var(--zella-plan-nova-deep)] tw:bg-[var(--zella-plan-nova-tint)] tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium tw:text-[var(--zella-plan-nova-ink)]">
      <Icon name="workspace_premium" size="sm" />{children}
    </span>
  );
}

// a small uppercase section label
export function SectionLabel({ children }) {
  return <div className="tw:mb-2 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground">{children}</div>;
}

const stepOf = (step) => STEPS.find((s) => s.key === step)?.n ?? 0;

function Tracker({ step }) {
  const n = stepOf(step);
  if (!n) return null;
  return (
    <ol className="tw:hidden tw:items-center tw:gap-1 tw:xl:flex" aria-label="Sign up steps">
      {STEPS.map((s) => {
        const state = s.n < n ? "done" : s.n === n ? "now" : "next";
        return (
          <li key={s.key} className="tw:flex tw:items-center tw:gap-1" aria-current={state === "now" ? "step" : undefined}>
            <span className={`tw:grid tw:size-6 tw:place-items-center tw:rounded-full tw:text-xs tw:font-semibold ${state === "done" ? "tw:bg-primary tw:text-primary-foreground" : state === "now" ? "tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-primary)]" : "tw:border tw:border-border tw:text-muted-foreground"}`}>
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

// the kit onboarding card header: "Step N of M", a progress bar, the title and one line
function StepHeader({ step, title, lead, inCard }) {
  const n = stepOf(step);
  const Title = inCard ? CardTitle : "h1";
  return (
    <div className="tw:grid tw:gap-1">
      {n ? (
        <>
          <div className="tw:mb-1 tw:flex tw:items-center tw:justify-between tw:text-xs tw:tabular-nums tw:text-muted-foreground"><span>Step {n} of {STEPS.length}</span><span>{STEPS[n - 1].label}</span></div>
          <Progress value={(n / STEPS.length) * 100} aria-label={`Step ${n} of ${STEPS.length}`} className="tw:mb-3 tw:h-1.5" />
        </>
      ) : null}
      {title ? <Title className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:leading-tight tw:tracking-tight">{title}</Title> : null}
      {lead ? (inCard ? <CardDescription className="tw:text-base">{lead}</CardDescription> : <p className="tw:text-base tw:text-muted-foreground">{lead}</p>) : null}
    </div>
  );
}

// the kit footer: Back on the left, a hint and the next action on the right; on a phone it sticks to the bottom
function StepFooter({ back, next, hint, footer }) {
  if (footer) return footer;
  return (
    <div className="tw:flex tw:w-full tw:items-center tw:justify-between tw:gap-2">
      {back ? <Button variant="outline" className={TAP}><Icon name="arrow_back" size="sm" />Back</Button> : <span />}
      <div className="tw:flex tw:items-center tw:gap-3">
        {hint ? <span className="tw:hidden tw:text-sm tw:text-muted-foreground tw:sm:inline">{hint}</span> : null}
        {next ? <Button className={`tw:min-w-[140px] ${TAP}`} disabled={Boolean(hint)}>{next[0]}{next[1] ? <Icon name={next[1]} size="sm" /> : null}</Button> : null}
      </div>
    </div>
  );
}

export function TopBar({ step }) {
  return (
    <header className="tw:sticky tw:top-0 tw:z-10 tw:border-b tw:border-border tw:bg-card">
      <div className="tw:mx-auto tw:flex tw:max-w-[1280px] tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-3 tw:lg:px-6">
        <img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:h-8 tw:w-auto" />
        <Tracker step={step} />
        <Button variant="ghost" className={TAP}><Icon name="help" size="sm" />Help</Button>
      </div>
    </header>
  );
}

// title, lead: the step's heading and its one line. back, next: the footer actions (next = [label, icon]); hint: why
// Continue is off. wide: the checkout layout (no outer card), with aside as the sticky summary on the right.
export function SignupFrame({ step, title, lead, children, back = true, next = ["Continue", "arrow_forward"], hint, aside, wide = false, footer, bare = false }) {
  const actions = back || next || footer ? <StepFooter back={back} next={next} hint={hint} footer={footer} /> : null;
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <TopBar step={step} />
      {wide ? (
        <main className="tw:mx-auto tw:max-w-[1152px] tw:px-4 tw:pb-28 tw:pt-8 tw:lg:px-6 tw:lg:pb-12 tw:lg:pt-10">
          <div className="tw:mb-6 tw:max-w-[720px]"><StepHeader step={step} title={title} lead={lead} /></div>
          {aside ? (
            <div className="tw:grid tw:items-start tw:gap-8 tw:lg:grid-cols-[minmax(0,1fr)_24rem] tw:lg:gap-10">
              <div className="tw:min-w-0">{children}</div>
              <div className="tw:hidden tw:lg:sticky tw:lg:top-24 tw:lg:block">{aside}</div>
            </div>
          ) : children}
          {actions ? <div className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-3 tw:lg:static tw:lg:mt-8 tw:lg:border-0 tw:lg:bg-transparent tw:lg:p-0">{actions}</div> : null}
        </main>
      ) : bare ? (
        <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-12 tw:pt-8 tw:lg:pt-12">{children}</main>
      ) : (
        <main className="tw:mx-auto tw:max-w-[768px] tw:px-4 tw:pb-28 tw:pt-8 tw:lg:pb-12 tw:lg:pt-12">
          <Card className="tw:shadow-none">
            <CardHeader><StepHeader step={step} title={title} lead={lead} inCard /></CardHeader>
            <CardContent>{children}</CardContent>
            {actions ? <CardFooter className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-3 tw:lg:static tw:lg:z-auto tw:lg:py-3">{actions}</CardFooter> : null}
          </Card>
        </main>
      )}
    </div>
  );
}
