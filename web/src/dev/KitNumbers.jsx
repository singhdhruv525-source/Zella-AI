// Mock-up only: phone numbers from Create Business to live (the owner, 14 Dec 2026: "when we choose get a new number
// from Zella Voice how that works, everything should show over the admin dashboard"; "set up Telnyx and how call
// forwarding works"). Example data only; numbers are fake 555 numbers.
//   /dev/mockups/number-new       business page, Phone: chose a new number, pick one in the area code and ask to buy
//   /dev/mockups/number-approve   Overview: a number order waits for a second Zella Voice owner
//   /dev/mockups/number-forward   business page, Phone: keeps its own number, the forwarding checklist
//   /dev/mockups/number-telnyx    Settings, Phone provider: the Telnyx and Vapi setup checklist
// How it works underneath (built): sql/zella_number_orders.sql (two people for every order, number_orders_enabled),
// owner-provision-business providers.ts (Telnyx search and order, then the number is added to Vapi),
// sql/zella_setup_test_calls.sql (setup test calls). New in this mock-up: the business's choice feeds the order flow,
// the number is assigned when bought, and forwarding gets a verified state that go live waits for.
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardHeader } from "@/components/ui/card";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { KitBusinessProfile } from "./KitBusinessProfile.jsx";
import { Facts, H2 } from "./KitBusinessTabs2.jsx";

// One step list for a number's way to live: done, current or to do, each with a word (UX-14)
export function Steps({ steps }) {
  return (
    <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
      {steps.map(([title, detail, state], i) => (
        <li key={title} className="tw:relative tw:flex tw:gap-3 tw:pb-5 tw:last:pb-0">
          {i < steps.length - 1 && <span aria-hidden="true" className={`tw:absolute tw:top-8 tw:left-3.5 tw:h-[calc(100%-2rem)] tw:w-0.5 ${state === "done" ? "tw:bg-[var(--zella-primary)]" : "tw:bg-[var(--zella-border)]"}`} />}
          <span className={`tw:relative tw:flex tw:size-7 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-xs tw:font-semibold ${
            state === "done" ? "tw:bg-[var(--zella-primary)] tw:text-[var(--zella-on-primary)]"
            : state === "current" ? "tw:border-2 tw:border-[var(--zella-live)] tw:bg-card"
            : state === "attention" ? "tw:bg-[var(--zella-warning)] tw:text-white"
            : "tw:border tw:border-[var(--zella-border-strong)] tw:bg-card tw:text-muted-foreground"}`}>
            {state === "done" ? <Icon name="check" size="sm" /> : state === "attention" ? "!" : i + 1}
          </span>
          <div className="tw:min-w-0 tw:flex-1 tw:pt-0.5">
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
              <span className="tw:font-medium">{title}</span>
              <StatusBadge tone={state === "done" ? "success" : state === "current" ? "info" : state === "attention" ? "warning" : "neutral"}>
                {state === "done" ? "Done" : state === "current" ? "Now" : state === "attention" ? "Needs you" : "Not yet"}
              </StatusBadge>
            </div>
            <div className="tw:text-sm tw:text-muted-foreground">{detail}</div>
          </div>
        </li>
      ))}
    </ol>
  );
}

const Banner = ({ icon, tone, title, line, action }) => (
  <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-3 tw:px-6 tw:py-4">
    <Icon name={icon} className={tone === "warning" ? "tw:text-[var(--zella-warning)]" : "tw:text-[var(--zella-info)]"} />
    <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{title}</div><div className="tw:text-sm tw:text-muted-foreground">{line}</div></div>
    {action}
  </Card>
);

export const AVAILABLE = [
  ["+1 (415) 555 0142", "San Francisco, CA", "$1.00 a month"],
  ["+1 (415) 555 0167", "San Francisco, CA", "$1.00 a month"],
  ["+1 (415) 555 0188", "San Francisco, CA", "$1.00 a month"],
  ["+1 (415) 555 0193", "Daly City, CA", "$1.00 a month"],
];

function NewNumber() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Banner icon="error" tone="warning" title="This business has no phone number yet"
        line="Setup chose a new Zella Voice number in area code 415. Pick one below; a second Zella Voice owner approves the purchase." />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <Card>
          <CardHeader><H2>Pick a number</H2><CardDescription>Free numbers at Telnyx that can take calls and texts. Nothing is bought until it's approved.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-4">
            <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-2">
              <label className="tw:flex tw:flex-col tw:gap-1 tw:text-sm"><span className="tw:font-medium">Area code</span>
                <Input defaultValue="415" inputMode="numeric" className="tw:w-28" aria-label="Area code" /></label>
              <Button variant="outline"><Icon name="search" size="sm" /> Search</Button>
              <span className="tw:text-sm tw:text-muted-foreground">From setup: 415</span>
            </div>
            <div role="radiogroup" aria-label="Free numbers" className="tw:flex tw:flex-col tw:divide-y tw:rounded-[var(--zella-radius-control)] tw:border">
              {AVAILABLE.map(([n, place, price], i) => (
                <label key={n} className={`tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:gap-3 tw:px-4 tw:py-3 ${i === 0 ? "tw:bg-[var(--zella-subtle)]" : ""}`}>
                  <input type="radio" name="pick" defaultChecked={i === 0} className="tw:size-4 tw:accent-[var(--zella-live)]" />
                  <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium tw:tabular-nums">{n}</span>
                    <span className="tw:block tw:text-sm tw:text-muted-foreground">{place}</span></span>
                  <span className="tw:text-sm tw:text-muted-foreground">{price}</span>
                </label>
              ))}
            </div>
            <label className="tw:flex tw:flex-col tw:gap-1 tw:text-sm"><span className="tw:font-medium">Reason</span>
              <Input defaultValue="New business, number chosen in setup" aria-label="Reason" /></label>
            <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
              <Button><Icon name="shopping_cart" size="sm" /> Ask to buy +1 (415) 555 0142</Button>
              <span className="tw:text-sm tw:text-muted-foreground">Price shown by Telnyx. The approver sees it before anything is bought.</span>
            </div>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Number</H2><CardDescription>Each step is recorded with who did it.</CardDescription></CardHeader>
          <CardContent>
            <Steps steps={[
              ["Chosen in setup", "New Zella Voice number, area code 415", "done"],
              ["Pick and ask to buy", "An admin picks a free number", "current"],
              ["Approved", "A second Zella Voice owner says yes", "todo"],
              ["Bought at Telnyx", "The order goes through", "todo"],
              ["Linked to the AI receptionist", "Added to Vapi so calls are answered", "todo"],
              ["Assigned to this business", "Automatically, once it's linked", "todo"],
            ]} />
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

function Forwarding() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Banner icon="info" tone="info" title="Call forwarding: 2 of 4 steps done"
        line="The business keeps the number its customers call and forwards those calls to its Zella Voice number." />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4">
          <Card>
            <CardHeader><H2>How the calls travel</H2></CardHeader>
            <CardContent>
              <div className="tw:flex tw:flex-col tw:items-stretch tw:gap-2 tw:text-sm tw:md:flex-row tw:md:items-stretch">
                {[["person", "Customer calls", "+1 (555) 555 0120, the business's own number"], ["phone_forwarded", "Their phone company forwards it", "Always"],
                  ["support_agent", "Zella Voice answers", "+1 (415) 555 0142, this business's Zella Voice number"]].map(([icon, t, d], i, a) => (
                  <div key={t} className="tw:contents">
                    <div className="tw:flex tw:flex-1 tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:border tw:p-3">
                      <Icon name={icon} /><div><div className="tw:font-medium">{t}</div><div className="tw:text-muted-foreground">{d}</div></div>
                    </div>
                    {i < a.length - 1 && <Icon name="arrow_forward" className="tw:hidden tw:self-center tw:text-muted-foreground tw:md:block" />}
                  </div>
                ))}
              </div>
            </CardContent>
          </Card>
          <Card>
            <CardHeader><H2>Forwarding instructions</H2><CardDescription>Sent to the owner by email on 14 Dec 2026. Common codes; each phone company's own steps can differ.</CardDescription>
              <CardAction><Button variant="outline" size="sm"><Icon name="send" size="sm" /> Send again</Button></CardAction></CardHeader>
            <CardContent>
              <Facts rows={[
                ["Forward always", "Dial *72, then 4155550142"],
                ["Forward when busy or no answer", "Dial *71, then 4155550142"],
                ["Turn forwarding off", "Dial *73"],
                ["Office phone systems", "Set call forwarding to +1 (415) 555 0142 in the phone system's settings"],
              ]} />
            </CardContent>
          </Card>
        </div>
        <Card>
          <CardHeader><H2>Forwarding</H2><CardDescription>Go live waits until forwarding is verified.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-4">
            <Steps steps={[
              ["Zella Voice number ready", "+1 (415) 555 0142, bought and linked", "done"],
              ["Instructions sent to the owner", "14 Dec 2026", "done"],
              ["Owner turns on forwarding", "Waiting for the owner", "current"],
              ["Test call passed", "A setup test call to the business's own number", "todo"],
            ]} />
            <Button className="tw:self-start"><Icon name="call" size="sm" /> Place a setup test call</Button>
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">The test call goes only to this business's own number, at most 5 a day, and is logged. If Zella Voice answers it, forwarding is marked verified.</p>
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

export const KitNumberNew = () => <KitBusinessProfile tab="Phone & integrations" body={<NewNumber />} />;
export const KitNumberForward = () => <KitBusinessProfile tab="Phone & integrations" body={<Forwarding />} />;

export function KitNumberApprove() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Needs you</h1>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">4 things wait for a Zella Voice owner.</p></div>
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
        <Card>
          <CardHeader><H2>Number order for Example Rivera Plumbing</H2><CardDescription>Asked by Sam Lee today at 10:42 AM. Only another owner can approve.</CardDescription>
            <CardAction><StatusBadge tone="warning">Waiting for approval</StatusBadge></CardAction></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:gap-4">
            <Facts rows={[["Number", "+1 (415) 555 0142, San Francisco, CA"], ["Price at Telnyx", "$1.00 a month"], ["For", "Example Rivera Plumbing, new number chosen in setup"],
              ["Reason", "New business, number chosen in setup"], ["After approval", "Bought at Telnyx, linked to the AI receptionist, assigned to the business"]]} />
            <label className="tw:flex tw:flex-col tw:gap-1 tw:text-sm"><span className="tw:font-medium">Your reason</span><Input placeholder="For example: checked the area code with the owner" aria-label="Your reason" /></label>
            <div className="tw:flex tw:flex-wrap tw:gap-2">
              <Button><Icon name="check" size="sm" /> Approve and buy</Button>
              <Button variant="outline">Decline</Button>
            </div>
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Also waiting</H2></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
            {[["sms", "Texting registration to submit", "Example Rivera Plumbing: details complete, Telnyx fees shown before you approve", "info", "Review"],
              ["call", "Forwarding not verified", "Example Pipe Pros: owner hasn't turned on forwarding (2 days)", "warning", "Open"],
              ["toggle_on", "Switch on request", "Setup test calls, asked by Sam Lee", "info", "Review"]].map(([icon, t, d, tone, a]) => (
              <div key={t} className="tw:flex tw:items-start tw:gap-3 tw:py-3 tw:first:pt-0">
                <Icon name={icon} /><div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{t}</div><div className="tw:text-muted-foreground">{d}</div></div>
                <Button variant="outline" size="sm">{a}</Button>
              </div>
            ))}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

const SETUP = [
  ["Telnyx account key", "Saved as TELNYX_API_KEY in Supabase, on owner-provision-business", "done", "You saved it"],
  ["Telnyx voice connection", "A connection in Telnyx that sends calls to Vapi; its id saved as TELNYX_CONNECTION_ID", "attention", "Not found"],
  ["Telnyx messaging profile", "For texts from each business's number; its id saved as TELNYX_MESSAGING_PROFILE_ID", "todo", "Not set"],
  ["Texting registration (10DLC)", "Turned on for the account once; each business then registers from its own Phone tab", "todo", "Not started"],
  ["Vapi account key", "Saved as VAPI_API_KEY", "done", "You saved it"],
  ["Vapi credential for Telnyx numbers", "Made in the Vapi dashboard; its id saved as VAPI_TELNYX_CREDENTIAL_ID", "todo", "Not set"],
];
const SWITCHES = [["Number ordering", "Lets admins buy and release numbers, two people for every order", "Off"],
  ["Setup test calls", "Lets admins place a test call during setup", "Off"], ["Live calls", "The AI receptionist answers real calls", "Off"], ["Live texts", "Texts reach real customers", "Off"]];

export function KitNumberTelnyx() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-xl tw:font-semibold">Phone provider</h1>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Telnyx supplies the numbers; Vapi answers them. Keys are entered only by the Zella Voice owner, in Supabase, never here.</p></div>
      <Banner icon="error" tone="warning" title="2 of 6 setup steps done" line="Number ordering stays off until every step is done." action={<Button variant="outline" size="sm">Check again</Button>} />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
        <Card>
          <CardHeader><H2>Setup</H2><CardDescription>Checked by asking Telnyx and Vapi, never by reading a key.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y">
            {SETUP.map(([t, d, st, word]) => (
              <div key={t} className="tw:flex tw:items-start tw:gap-3 tw:py-3 tw:first:pt-0">
                <Icon name={st === "done" ? "check_circle" : st === "attention" ? "error" : "radio_button_unchecked"}
                  className={st === "done" ? "tw:text-[var(--zella-success)]" : st === "attention" ? "tw:text-[var(--zella-warning)]" : "tw:text-muted-foreground"} />
                <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{t}</div><div className="tw:text-sm tw:text-muted-foreground">{d}</div></div>
                <StatusBadge tone={st === "done" ? "success" : st === "attention" ? "warning" : "neutral"}>{word}</StatusBadge>
              </div>
            ))}
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Switches</H2><CardDescription>Turned on one at a time, each with the owner's approval and a second person.</CardDescription></CardHeader>
          <CardContent className="tw:flex tw:flex-col tw:divide-y tw:text-sm">
            {SWITCHES.map(([t, d, v]) => (
              <div key={t} className="tw:flex tw:items-start tw:gap-3 tw:py-3 tw:first:pt-0">
                <div className="tw:min-w-0 tw:flex-1"><div className="tw:font-medium">{t}</div><div className="tw:text-muted-foreground">{d}</div></div>
                <StatusBadge>{v}</StatusBadge>
              </div>
            ))}
          </CardContent>
        </Card>
      </div>
    </div>
  );
}

// ---------- Texting registration (10DLC), per business (the owner, 14 Dec 2026: "do it alongside"). Each business texts
// from its own number, so each registers its own brand and campaign under Zella Voice's Telnyx account. Collected in
// Create Business, submitted and tracked from the admin dashboard; a second Zella Voice owner approves the submission
// (it has fees at Telnyx, shown from Telnyx, never invented here). No text goes out before the campaign is approved.
export const TEXTING_STEPS = (at) => [
  ["Details collected", "Legal name, tax ID, address, website, what texts are sent", at > 0 ? "done" : "current"],
  ["Approved to submit", "A second Zella Voice owner checks the details and the Telnyx fees", at > 1 ? "done" : at === 1 ? "current" : "todo"],
  ["Brand approved", "The phone networks check the business is real; usually a few days", at > 2 ? "done" : at === 2 ? "current" : "todo"],
  ["Campaign approved", "What the business texts about, how customers agree, sample texts", at > 3 ? "done" : at === 3 ? "current" : "todo"],
  ["Number added to the campaign", "Automatic once the campaign is approved", at > 4 ? "done" : at === 4 ? "current" : "todo"],
  ["Texting ready", "Texts can be switched on for this business", at > 5 ? "done" : "todo"],
];

function Texting() {
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Banner icon="schedule" tone="info" title="Texting registration: waiting for the phone networks"
        line="Brand submitted 14 Dec 2026. Calls work now; texts start once the campaign is approved." action={<Button variant="outline" size="sm">Check status</Button>} />
      <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1fr)_340px]">
        <Card>
          <CardHeader><H2>What was submitted</H2><CardDescription>From Create Business. Changing it after approval means submitting again.</CardDescription>
            <CardAction><Button variant="outline" size="sm"><Icon name="edit" size="sm" /> Edit in setup</Button></CardAction></CardHeader>
          <CardContent>
            <Facts rows={[
              ["Legal name", "Example Pipe Pros LLC"], ["Business type", "Limited liability company"], ["Tax ID (EIN)", "Ending 4321"],
              ["Address", "100 Example Street, Brooklyn, NY 11201"], ["Website", "https://example.com"], ["Industry", "Plumbing (home services)"],
              ["Texts it sends", "Appointment confirmations and reminders, replies to customers, missed call texts"],
              ["How customers agree", "They call or text the business, or book online and tick the text box. Every text says how to stop."],
              ["Sample text", "Example Pipe Pros: your appointment is tomorrow at 9 AM. Reply C to confirm or STOP to opt out."],
            ]} />
          </CardContent>
        </Card>
        <Card>
          <CardHeader><H2>Texting registration</H2><CardDescription>Updated by Telnyx as the networks decide.</CardDescription></CardHeader>
          <CardContent><Steps steps={TEXTING_STEPS(2)} /></CardContent>
        </Card>
      </div>
    </div>
  );
}
export const KitNumberTexting = () => <KitBusinessProfile tab="Phone & integrations" body={<Texting />} />;

// ---------- The other owner gets a popup (the owner, 14 Dec 2026: "other owner should get the popup"). When one Zella
// Voice owner asks for something that needs a second owner (a number order, a texting registration, a switch on), every
// other active owner gets this popup on whatever admin page they have open, and a push notification on their phone
// (no personal data in it, only a title and a link, UX-24). The person who asked never gets it. "Later" keeps it in
// Needs you on Overview; the bell shows the count. Approving still needs their reason and a two step sign in.
export function KitApprovalPopup() {
  return (
    <>
      <KitNumberApprove />
      <Dialog open>
        <DialogContent className="tw:sm:max-w-lg">
          <DialogHeader>
            <div className="tw:flex tw:items-center tw:gap-2"><StatusBadge tone="warning">Needs your approval</StatusBadge><span className="tw:text-sm tw:text-muted-foreground">Just now</span></div>
            <DialogTitle>Sam Lee asks to buy a number for Example Rivera Plumbing</DialogTitle>
            <DialogDescription>Only another Zella Voice owner can approve this. Sam can't approve their own request.</DialogDescription>
          </DialogHeader>
          <Facts rows={[["Number", "+1 (415) 555 0142, San Francisco, CA"], ["Price at Telnyx", "$1.00 a month"], ["Reason", "New business, number chosen in setup"],
            ["After approval", "Bought at Telnyx, linked to the AI receptionist, assigned to the business"]]} />
          <label className="tw:flex tw:flex-col tw:gap-1 tw:text-sm"><span className="tw:font-medium">Your reason</span><Input placeholder="For example: checked with the business owner" aria-label="Your reason" /></label>
          <DialogFooter className="tw:gap-2 tw:sm:justify-between">
            <Button variant="ghost">Later</Button>
            <div className="tw:flex tw:gap-2"><Button variant="outline">Decline</Button><Button><Icon name="check" size="sm" /> Approve and buy</Button></div>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}
