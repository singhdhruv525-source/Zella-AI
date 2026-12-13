// Mock-ups only: changing a business's plan (owner decisions, 13 Dec 2026).
//   Only the business owner can change the plan. They do it in their CRM (Settings, Plan) and pay the prorated charge;
//   Zella Voice is told afterwards. Or they call Zella Voice: the admin verifies the caller (full name, then a one-time
//   code sent to the owner's phone or email on file), chooses the plan, and the owner gets a payment link; the plan
//   changes when it is paid. A smaller plan starts at the end of the billing month.
// Built on the existing switched-off plan change flow (sql/zella_stripe_plan_change.sql). EXAMPLE amounts only: prices
// come from the owner's plans (BIZ-7); the prorated amount is the payment provider's own preview.
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { H2 } from "./KitBusinessTabs2.jsx";

// a dialog drawn in place, so all its steps can be seen side by side
function Panel({ step, title, sub, children, footer }) {
  return (
    <section className="tw:flex tw:min-w-0 tw:flex-col tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:shadow-[var(--zella-shadow-md)]">
      <header className="tw:border-b tw:px-6 tw:py-4">
        <div className="tw:text-xs tw:font-semibold tw:text-muted-foreground">{step}</div>
        <h3 className="tw:m-0 tw:mt-1 tw:text-lg tw:font-semibold">{title}</h3>
        {sub && <p className="tw:m-0 tw:mt-1 tw:text-sm tw:text-muted-foreground">{sub}</p>}
      </header>
      <div className="tw:flex tw:flex-1 tw:flex-col tw:gap-4 tw:px-6 tw:py-5 tw:text-sm">{children}</div>
      <footer className="tw:flex tw:justify-end tw:gap-2 tw:border-t tw:px-6 tw:py-4">{footer}</footer>
    </section>
  );
}
const Line = ({ k, v, strong }) => <div className="tw:flex tw:justify-between tw:gap-3"><span className="tw:text-muted-foreground">{k}</span><span className={strong ? "tw:font-semibold tw:tabular-nums" : "tw:tabular-nums"}>{v}</span></div>;

function PlanOption({ name, price, minutes, current, chosen }) {
  return (
    <label className={`tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3 ${chosen ? "tw:border-[var(--zella-primary)] tw:shadow-[inset_0_0_0_1px_var(--zella-primary)]" : ""}`}>
      <Icon name={chosen ? "radio_button_checked" : "radio_button_unchecked"} size="sm" />
      <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{name} {current && <StatusBadge tone="neutral">Current</StatusBadge>}</span>
        <span className="tw:text-muted-foreground">{minutes}</span></span>
      <span className="tw:tabular-nums">{price}</span>
    </label>
  );
}

export function KitPlanChangeAdmin() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Change plan by phone</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">Example Pipe Pros, Billing, Change plan. The window's three steps, side by side.</p>
      </div>
      <div className="tw:grid tw:gap-4 tw:xl:grid-cols-3">
        <Panel step="Step 1 of 3" title="Verify the caller" sub="Only the business owner can change the plan."
          footer={<><Button variant="outline">Cancel</Button><Button disabled>Continue</Button></>}>
          <div className="tw:flex tw:flex-col tw:gap-2">
            <span className="tw:font-medium">1. Ask for their full name</span>
            <div className="tw:rounded-[var(--zella-radius-control)] tw:bg-[var(--zella-subtle)] tw:px-3 tw:py-2">Owner on file: <b>Maria Rossi</b></div>
            <label className="tw:flex tw:items-center tw:gap-2"><Icon name="check_box" size="sm" /> The caller said this exact name</label>
          </div>
          <div className="tw:flex tw:flex-col tw:gap-2">
            <span className="tw:font-medium">2. Send them a code</span>
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <Button variant="outline" size="sm"><Icon name="sms" size="sm" /> Text to ••• 0177</Button>
              <Button variant="outline" size="sm"><Icon name="mail" size="sm" /> Email to m…@pipepros.example.com</Button>
            </div>
            <span className="tw:text-muted-foreground">Code sent by text at 6:42 PM. It works for 10 minutes.</span>
          </div>
          <div className="tw:flex tw:flex-col tw:gap-2">
            <span className="tw:font-medium">3. Enter the code they read back</span>
            <Input aria-label="Code" placeholder="6 digits" className="tw:max-w-40 tw:tracking-[0.3em]" />
            <span className="tw:text-muted-foreground">3 tries. After that the change stops and the owner is told.</span>
          </div>
        </Panel>

        <Panel step="Step 2 of 3" title="Choose the new plan" sub={<><StatusBadge tone="success">Owner verified</StatusBadge> Maria Rossi, by text code</>}
          footer={<><Button variant="outline">Back</Button><Button>Continue</Button></>}>
          <div className="tw:flex tw:flex-col tw:gap-2">
            <PlanOption name="Core" price="$239 a month" minutes="200 AI minutes" />
            <PlanOption name="Nova" price="$499 a month" minutes="600 AI minutes" current />
            <PlanOption name="Apex" price="$1,099 a month" minutes="1,750 AI minutes" chosen />
            <p className="tw:m-0 tw:text-muted-foreground">Custom is quoted per business, so it isn't offered here.</p>
          </div>
          <div className="tw:flex tw:flex-col tw:gap-1.5 tw:rounded-[var(--zella-radius-control)] tw:border tw:px-4 tw:py-3">
            <span className="tw:font-medium">Upgrade, starts as soon as it's paid</span>
            <Line k="Due now, for the rest of December" v="$367.74" strong />
            <Line k="From Jan 1, 2027" v="$1,099 a month" />
            <span className="tw:text-xs tw:text-muted-foreground">The amount is the payment provider's own calculation.</span>
          </div>
          <p className="tw:m-0 tw:text-muted-foreground">A smaller plan would start on Jan 1, 2027, with nothing to pay now.</p>
        </Panel>

        <Panel step="Step 3 of 3" title="Send the payment link?" sub="Nova to Apex for Example Pipe Pros"
          footer={<><Button variant="outline">Back</Button><Button><Icon name="send" size="sm" /> Send payment link</Button></>}>
          <div className="tw:flex tw:flex-col tw:gap-1.5">
            <Line k="Due now" v="$367.74" strong />
            <Line k="Then" v="$1,099 a month from Jan 1, 2027" />
            <Line k="Link goes to" v="••• 0177 by text, and m…@pipepros.example.com" />
          </div>
          <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">
            {[["lock", "The owner pays on the payment provider's secure page. No card details reach Zella Voice."],
              ["sync", "The plan changes the moment the payment goes through. Until then nothing changes."],
              ["history", "Kept in the activity log: \"Owner asked by phone, verified by text code\", with your name."]].map(([i, t]) => (
              <li key={t} className="tw:flex tw:gap-2"><Icon name={i} size="sm" className="tw:mt-0.5 tw:text-muted-foreground" /><span>{t}</span></li>
            ))}
          </ul>
        </Panel>
      </div>

      <Card className="tw:gap-3 tw:border-[var(--zella-warning-border)] tw:px-6">
        <div className="tw:text-xs tw:font-semibold tw:text-muted-foreground">Then, on the Billing tab until it's paid</div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
          <Icon name="hourglass_top" className="tw:text-[var(--zella-warning)]" />
          <div className="tw:min-w-0 tw:flex-[1_1_260px]"><div className="tw:font-medium">Plan change waiting for payment: Nova to Apex</div>
            <div className="tw:text-muted-foreground tw:text-sm">Link sent to the owner today at 6:44 PM by you. $367.74 due now.</div></div>
          <div className="tw:flex tw:gap-2"><Button variant="outline" size="sm">Send link again</Button><Button variant="outline" size="sm">Cancel change</Button></div>
        </div>
      </Card>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">All amounts here are examples. Real prices come from the plans you set.</p>
    </div>
  );
}

export function KitPlanChangeCrm() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div>
        <div className="tw:text-sm tw:text-muted-foreground">Business CRM, Settings</div>
        <h1 className="tw:m-0 tw:text-2xl tw:font-semibold">Plan</h1>
        <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">What the business owner sees. Others on the team see the plans, with "Only the owner can change the plan".</p>
      </div>
      <div className="tw:grid tw:gap-4 tw:md:grid-cols-2 tw:xl:grid-cols-4">
        {[["Core", "$239", "200 AI minutes, 1 location", false], ["Nova", "$499", "600 AI minutes, 1 location", true], ["Apex", "$1,099", "1,750 AI minutes, 3 locations", false]].map(([n, p, f, cur]) => (
          <Card key={n} className={`tw:gap-3 tw:px-6 ${cur ? "tw:border-[var(--zella-primary)]" : ""}`}>
            <div className="tw:flex tw:items-center tw:justify-between"><span className="tw:text-lg tw:font-semibold">{n}</span>{cur && <StatusBadge tone="neutral">Your plan</StatusBadge>}</div>
            <div><span className="tw:text-3xl tw:font-semibold tw:tabular-nums">{p}</span><span className="tw:text-muted-foreground"> a month</span></div>
            <span className="tw:text-sm tw:text-muted-foreground">{f}</span>
            {cur ? <Button variant="outline" disabled>Current plan</Button> : <Button variant={n === "Apex" ? "default" : "outline"}>{n === "Apex" ? "Upgrade to Apex" : "Switch to Core"}</Button>}
          </Card>
        ))}
        <Card className="tw:gap-3 tw:px-6">
          <span className="tw:text-lg tw:font-semibold">Custom</span>
          <div><span className="tw:text-muted-foreground">From </span><span className="tw:text-3xl tw:font-semibold tw:tabular-nums">$2,499</span><span className="tw:text-muted-foreground"> a month</span></div>
          <span className="tw:text-sm tw:text-muted-foreground">Quoted for larger businesses</span>
          <Button variant="outline">Talk to Zella Voice</Button>
        </Card>
      </div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-2">
        <Panel step="After Upgrade to Apex" title="Upgrade to Apex?" sub="You pay the difference for the rest of this month now."
          footer={<><Button variant="outline">Cancel</Button><Button><Icon name="lock" size="sm" /> Pay $367.74 and upgrade</Button></>}>
          <div className="tw:flex tw:flex-col tw:gap-1.5">
            <Line k="Due now, for the rest of December" v="$367.74" strong />
            <Line k="From Jan 1, 2027" v="$1,099 a month" />
            <Line k="AI minutes this month" v="600 rising to 1,304 today" />
          </div>
          <p className="tw:m-0 tw:text-muted-foreground">You pay on our payment provider's secure page. Your plan changes as soon as the payment goes through.</p>
        </Panel>
        <Panel step="After Switch to Core" title="Switch to Core?" sub="Smaller plans start at the end of your billing month."
          footer={<><Button variant="outline">Cancel</Button><Button>Switch on Jan 1</Button></>}>
          <div className="tw:flex tw:flex-col tw:gap-1.5">
            <Line k="Due now" v="Nothing" strong />
            <Line k="You keep Nova until" v="Dec 31, 2026" />
            <Line k="From Jan 1, 2027" v="$239 a month, 200 AI minutes" />
          </div>
          <p className="tw:m-0 tw:text-muted-foreground">You can cancel this switch any time before Jan 1.</p>
        </Panel>
      </div>
      <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4">
        <Icon name="notifications" className="tw:text-muted-foreground" />
        <div className="tw:min-w-0 tw:flex-1 tw:text-sm"><b>Zella Voice is told automatically:</b> the admin Billing timeline shows "Owner upgraded Nova to Apex, paid $367.74", and a notification is sent to the Zella Voice team.</div>
      </Card>
      <p className="tw:m-0 tw:text-xs tw:text-muted-foreground">All amounts here are examples. Real prices come from the plans you set.</p>
    </div>
  );
}
