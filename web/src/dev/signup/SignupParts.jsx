// Development only (layout and flow ideas from the owner's Stitch reference, in the Zella Voice palette and Geist): the frame every self sign-up screen sits in (/dev/mockups/su-*). The owner's shadcn UI Kit: an
// auth style top bar with the Zella Voice logo, a step tracker, one main card, and the kit's footer of Back and the
// next action. The same frame on the website and in the app (owner answer a, 20 Dec 2026). Phone: the tracker folds to
// "Step 3 of 9" with a bar, and the actions stick to the bottom.
import { Button } from "@/components/ui/button";
import { Progress } from "@/components/ui/progress";
import { Icon } from "@/Icon";
import { STEPS } from "./signupData.js";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";

// A label for a feature the chosen plan may not have yet (plans come at step 6): shown, never hidden.
export function PlanLabel({ children }) {
  return (
    <span className="tw:inline-flex tw:items-center tw:gap-1 tw:rounded-full tw:border tw:border-[var(--zella-plan-nova-deep)] tw:bg-[var(--zella-plan-nova-tint)] tw:px-2 tw:py-0.5 tw:text-xs tw:font-medium tw:text-[var(--zella-plan-nova-ink)]">
      <Icon name="workspace_premium" size="sm" />{children}
    </span>
  );
}

// A note on the mock-up itself for the owner: a decision or a question. Not part of the screen that ships.
// a small uppercase section label (the Stitch reference's section headings)
export function SectionLabel({ children }) {
  return <div className="tw:mb-2 tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground">{children}</div>;
}

export function OwnerNote({ children, title = "Note for the owner" }) {
  return (
    <aside className="tw:mt-6 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-info-border)] tw:bg-[var(--zella-info-bg)] tw:p-4 tw:text-sm tw:text-[var(--zella-info)]">
      <div className="tw:mb-1 tw:flex tw:items-center tw:gap-2 tw:font-semibold"><Icon name="sticky_note_2" size="sm" />{title}</div>
      <div className="tw:space-y-1 tw:text-[var(--zella-text-2)]">{children}</div>
    </aside>
  );
}

function Tracker({ step }) {
  const n = STEPS.find((s) => s.key === step)?.n ?? 0;
  if (!n) return null;
  return (
    <>
      <ol className="tw:hidden tw:items-center tw:gap-1 tw:lg:flex" aria-label="Sign up steps">
        {STEPS.map((s) => {
          const state = s.n < n ? "done" : s.n === n ? "now" : "next";
          return (
            <li key={s.key} className="tw:flex tw:items-center tw:gap-1" aria-current={state === "now" ? "step" : undefined}>
              <span className={`tw:grid tw:size-6 tw:place-items-center tw:rounded-full tw:text-xs tw:font-semibold ${state === "done" ? "tw:bg-primary tw:text-primary-foreground" : state === "now" ? "tw:bg-[var(--zella-live)] tw:text-[var(--zella-on-primary)]" : "tw:border tw:border-border tw:text-muted-foreground"}`}>
                {state === "done" ? <Icon name="check" size="sm" /> : s.n}
              </span>
              <span className={`tw:text-sm ${state === "now" ? "tw:font-semibold" : "tw:text-muted-foreground"}`}>{s.label}</span>
              {s.n < STEPS.length ? <span aria-hidden="true" className="tw:mx-1 tw:h-px tw:w-4 tw:bg-border" /> : null}
            </li>
          );
        })}
      </ol>
      <div className="tw:flex tw:w-full tw:flex-col tw:gap-1 tw:lg:hidden">
        <span className="tw:flex tw:justify-between tw:text-xs tw:font-semibold tw:uppercase tw:tracking-wider tw:text-muted-foreground"><span>{STEPS[n - 1].label}</span><span>Step {n} of {STEPS.length}</span></span>
        <Progress value={(n / STEPS.length) * 100} aria-label={`Step ${n} of ${STEPS.length}`} className="tw:h-1" />
      </div>
    </>
  );
}

// title, lead: the screen's heading and its one line. back, next: the footer actions (next = [label, icon]).
export function SignupFrame({ step, title, lead, children, back = true, next = ["Continue", "arrow_forward"], aside, wide = false, footer }) {
  return (
    <div className="zv tw:min-h-screen tw:bg-[var(--zella-bg)] tw:text-foreground">
      <header className="tw:sticky tw:top-0 tw:z-10 tw:border-b tw:border-border tw:bg-card">
        <div className="tw:mx-auto tw:flex tw:max-w-[1180px] tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:py-3 tw:lg:px-6">
          <img src="/brand/zella-voice-logo-sidebar.png" alt="Zella Voice" className="tw:h-8 tw:w-auto" />
          <div className="tw:order-3 tw:w-full tw:lg:order-2 tw:lg:w-auto"><Tracker step={step} /></div>
          <Button variant="ghost" className={`tw:order-2 tw:lg:order-3 ${TAP}`}><Icon name="help" size="sm" />Help</Button>
        </div>
      </header>
      <main className={`tw:mx-auto tw:px-4 tw:pb-32 tw:pt-8 tw:lg:px-6 tw:lg:pb-12 ${wide ? "tw:max-w-[1180px]" : "tw:max-w-[880px]"}`}>
        {title ? (
          <div className="tw:mb-6">
            <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold tw:leading-tight">{title}</h1>
            {lead ? <p className="tw:mt-2 tw:text-base tw:text-muted-foreground">{lead}</p> : null}
          </div>
        ) : null}
        {aside ? (
          <div className="tw:grid tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
            <div className="tw:min-w-0">{children}</div>
            <div className="tw:hidden tw:lg:block">{aside}</div>
          </div>
        ) : children}
        {back || next ? (
          <div className="tw:fixed tw:inset-x-0 tw:bottom-0 tw:z-10 tw:border-t tw:border-border tw:bg-card tw:p-3 tw:lg:static tw:lg:mt-8 tw:lg:border-0 tw:lg:bg-transparent tw:lg:p-0">
            {footer ?? (
              <div className="tw:mx-auto tw:flex tw:max-w-[880px] tw:items-center tw:gap-3 tw:lg:max-w-none">
                {back ? <Button variant="outline" aria-label="Back" className="tw:size-12 tw:shrink-0 tw:p-0"><Icon name="arrow_back" size="sm" /></Button> : null}
                {next ? <Button className="tw:h-12 tw:flex-1 tw:text-base">{next[0]}{next[1] ? <Icon name={next[1]} size="sm" /> : null}</Button> : null}
              </div>
            )}
          </div>
        ) : null}
      </main>
    </div>
  );
}
