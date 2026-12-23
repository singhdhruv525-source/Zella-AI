// Mock-up only (23 Dec 2026): Calls with everything that should be there, on the shadcn UI Kit's Mail page (folders, list, open item), after
// the owner's notes: "not organised", "transcript and the call recording should be on the same page", too much empty space, not like the
// UI Kit. It holds how a call was passed on (REQ-VOX-06), spam (REQ-MC-13), outgoing calls and their tries (REQ-CRM-03), earlier calls, why a
// call was missed (§12.1) and voicemail (REQ-VOX-11). /dev/mockups/calls-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { Shell } from "./KitCrmCommonBase.jsx";

const MUTED = "tw:text-sm tw:text-muted-foreground";
const SMALL = "tw:text-xs tw:text-muted-foreground";
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();

const FOLDERS = [
  [["todo", "To do", "checklist", 5]],
  [["all", "All calls", "call"], ["missed", "Missed", "phone_missed", 2], ["callbacks", "Callbacks", "phone_callback", 1], ["outgoing", "Outgoing", "call_made"], ["voicemail", "Voicemail", "voicemail", 1]],
  [["spam", "Spam", "gpp_maybe", 1]],
];
const nameOf = (id) => FOLDERS.flat().find(([f]) => f === id)[1];

// name, what it's about, the line under it, when, result, tone, direction
const BEN = ["Ben Example", "Wants a refund for Saturday", "Front desk didn't pick up", "12:28 PM", "Needs a person", "danger"];
const CARA = ["Cara Example", "Hung up before Siva answered", "Siva calls again at 2:25 PM", "11:51 AM", "Missed", "warning"];
const LEO = ["Leo Example", "Asked if gift cards expire", "Voicemail, 32 s", "Yesterday", "Voicemail", "info"];
const MIA = ["Mia Example", "Wants a price for bridal hair", "You promised a call back", "11:20 AM", "Due at 3:00 PM", "warning"];
const DAN = ["Dan Example", "Not happy with Friday's visit", "Asked for the manager", "1:13 PM", "Needs a person", "danger"];
const ANA = ["Ana Example", "Booked a cut and color for Thursday", "2 min 14 s", "1:42 PM", "Answered by Siva", "success"];
const LISTS = {
  todo: [["Needs a person", [BEN, DAN]], ["Call back", [MIA, CARA]], ["Voicemail", [LEO]]],
  all: [["Today", [ANA, DAN, BEN, ["Cara Example", "Siva called back, no answer", "Try 1 of 2", "11:55 AM", "No answer", "warning", "out"], CARA, ["Unknown caller", "Asked for opening hours", "48 s", "10:05 AM", "Answered by Siva", "success"]]], ["Yesterday", [LEO]]],
  missed: [["Today", [CARA, ["Unknown caller", "The line dropped", "Text sent", "9:40 AM", "Missed", "warning"]]], ["Yesterday", [["Mia Example", "Hung up before Siva answered", "Theo Example called back", "4:12 PM", "Followed up", "neutral"]]]],
  voicemail: [["Not answered", [LEO]], ["Done", [["Unknown caller", "Left a scarf at the salon", "Voicemail, 18 s", "Dec 21", "Called back", "success"], ["Mia Example", "Booked online, no need to call", "Voicemail, 9 s", "Dec 20", "Nothing to do", "neutral"]]]],
  spam: [["Please check", [["Unknown caller", "Silent for the whole call, twice", "Siva isn't sure", "9:14 AM", "Please check", "warning"]]], ["Spam", [["Unknown caller", "Six calls in three minutes", "Nobody spoke", "Yesterday", "Spam", "neutral"], ["Unknown caller", "Recorded sales message", "Marked by Theo Example", "Dec 21", "Spam", "neutral"]]]],
};

function Folders({ at }) {
  return (
    <nav aria-label="Calls" className="tw:hidden tw:w-48 tw:shrink-0 tw:flex-col tw:border-e tw:border-border tw:xl:flex">
      <div className="tw:flex tw:h-14 tw:shrink-0 tw:items-center tw:border-b tw:border-border tw:px-4"><h1 className="tw:text-xl tw:font-bold">Calls</h1></div>
      {FOLDERS.map((group, n) => (
        <ul key={n} className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:border-b tw:border-border tw:p-2 tw:last-of-type:border-b-0">
          {group.map(([id, label, icon, count]) => (
            <li key={id}><Button variant={id === at ? "default" : "ghost"} aria-current={id === at ? "page" : undefined} className="tw:h-11 tw:w-full tw:justify-start tw:gap-3 tw:px-3">
              <Icon name={icon} size="sm" />{label}{count ? <span className={`tw:ms-auto tw:text-xs tw:tabular-nums ${id === at ? "" : "tw:rounded-full tw:border tw:border-border tw:px-2"}`}>{count}</span> : null}
            </Button></li>
          ))}
        </ul>
      ))}
      <div className="tw:mt-auto tw:p-2"><Button variant="ghost" className="tw:h-11 tw:w-full tw:justify-start tw:gap-3 tw:px-3"><Icon name="download" size="sm" />Export</Button></div>
    </nav>
  );
}

function List({ at, open, phone }) {
  return (
    <section aria-label={nameOf(at)} className={`tw:min-h-0 tw:w-full tw:flex-col tw:lg:flex tw:lg:w-80 tw:lg:shrink-0 tw:lg:border-e tw:lg:border-border ${phone === "open" ? "tw:hidden" : "tw:flex"}`}>
      <div className="tw:flex tw:h-14 tw:shrink-0 tw:items-center tw:justify-between tw:gap-2 tw:border-b tw:border-border tw:px-4">
        <h2 className="tw:hidden tw:text-xl tw:font-bold tw:xl:block">{nameOf(at)}</h2>
        <span className="tw:xl:hidden"><NativeSelect aria-label="Which calls" defaultValue={at} className="tw:h-11 tw:font-semibold">{FOLDERS.flat().map(([id, l, , n]) => <NativeSelectOption key={id} value={id}>{l}{n ? ` (${n})` : ""}</NativeSelectOption>)}</NativeSelect></span>
        <Button variant="ghost" size="icon" className="tw:size-11" aria-label="Choose dates"><Icon name="calendar_today" size="sm" /></Button>
      </div>
      <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-2 tw:overflow-y-auto tw:p-3">
        <InputGroup className="tw:h-11 tw:shrink-0"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search calls" placeholder="Search" /></InputGroup>
        {LISTS[at].map(([title, rows]) => (
          <div key={title} className="tw:flex tw:flex-col tw:gap-2">
            <h3 className="tw:mt-1 tw:px-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">{title}</h3>
            {rows.map((c) => (
              <a key={c[0] + c[3]} href="#" aria-current={c === open ? "true" : undefined} className={`tw:flex tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-md)] tw:border tw:p-3 tw:text-foreground tw:no-underline ${c === open ? "tw:border-border tw:lg:border-primary tw:lg:bg-secondary" : "tw:border-border"}`}>
                <span className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span className="tw:text-sm tw:font-semibold">{c[0]}</span><span className={SMALL}>{c[3]}</span></span>
                <span className="tw:text-sm">{c[1]}</span>
                <span className="tw:flex tw:items-center tw:justify-between tw:gap-2"><span className={`${SMALL} tw:truncate`}>{c[6] === "out" ? "Outgoing, " : ""}{c[2]}</span><StatusBadge tone={c[5]}>{c[4]}</StatusBadge></span>
              </a>
            ))}
          </div>
        ))}
      </div>
    </section>
  );
}

// the recording and what was said are one thing: the player on top, each line with its time; pressing a time plays from there
function Heard({ title = "Recording and transcript", length, at = 0, kept, lines }) {
  const [m, s] = length.split(":").map(Number);
  const secs = (t) => { const [a, b] = t.split(":").map(Number); return a * 60 + b; };
  const clock = (n) => `${Math.floor(n / 60)}:${String(n % 60).padStart(2, "0")}`;
  const now = lines.findLastIndex(([t]) => secs(t) <= at);
  return (
    <section aria-label={title} className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
      <div className="tw:flex tw:flex-col tw:gap-2 tw:border-b tw:border-border tw:p-4">
        <div className="tw:flex tw:flex-wrap tw:items-baseline tw:justify-between tw:gap-x-3"><h3 className="tw:text-sm tw:font-semibold">{title}</h3><span className={SMALL}>{kept}</span></div>
        <div className="tw:flex tw:items-center tw:gap-3">
          <Button size="icon" className="tw:size-11 tw:shrink-0 tw:rounded-full" aria-label={at ? "Pause" : "Play"}><Icon name={at ? "pause" : "play_arrow"} size="sm" /></Button>
          <Progress value={(at / (m * 60 + s)) * 100} aria-label={`Played ${clock(at)} of ${length}`} className="tw:flex-1" />
          <span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">{clock(at)} / {length}</span>
          <Button variant="outline" className="tw:h-11 tw:px-3 tw:max-sm:hidden" aria-label="Speed: normal">1x</Button>
        </div>
      </div>
      <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-2">
        {lines.map(([t, who, text], i) => (
          <li key={t} aria-current={at && i === now ? "true" : undefined} className={`tw:grid tw:grid-cols-[44px_72px_minmax(0,1fr)] tw:items-baseline tw:gap-x-2 tw:rounded-[var(--zella-radius-md)] tw:px-2 tw:py-1.5 tw:text-sm ${at && i === now ? "tw:bg-secondary" : ""}`}>
            <button type="button" aria-label={`Play from ${t}`} className="tw:relative tw:text-left tw:text-xs tw:tabular-nums tw:text-muted-foreground tw:before:absolute tw:before:-inset-x-2 tw:before:-inset-y-3">{t}</button>
            <span className="tw:font-semibold">{who}</span><span>{text}</span>
          </li>
        ))}
      </ol>
    </section>
  );
}

function Steps({ steps }) {
  return (
    <ol className="tw:m-0 tw:grid tw:list-none tw:gap-x-4 tw:gap-y-3 tw:p-0 tw:sm:grid-cols-2">
      {steps.map(([icon, what, more, tone]) => (
        <li key={what} className="tw:flex tw:items-center tw:gap-3">
          <span aria-hidden="true" className={`tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full ${tone === "danger" ? "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]" : tone === "success" ? "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" : "tw:bg-secondary"}`}><Icon name={icon} size="sm" /></span>
          <span className="tw:min-w-0 tw:text-sm"><span className="tw:block tw:font-medium">{what}</span><span className={`tw:block ${SMALL}`}>{more}</span></span>
        </li>
      ))}
    </ol>
  );
}

function Open({ call, phone, about, number, sub, story, steps, heard, earlier, who = "Nobody yet", ended = "Choose", quick = [["check", "Mark handled"], ["schedule", "Call later"]], main = "Call now", spam }) {
  const [name, , , , result, tone] = call;
  return (
    <section aria-label={`Call with ${name}`} className={`tw:min-h-0 tw:min-w-0 tw:flex-1 tw:flex-col tw:lg:flex ${phone === "open" ? "tw:flex" : "tw:hidden"}`}>
      <div className="tw:flex tw:h-14 tw:shrink-0 tw:items-center tw:gap-1 tw:border-b tw:border-border tw:px-2">
        <Button variant="ghost" size="icon" className="tw:size-11 tw:lg:hidden" aria-label="Back to the list"><Icon name="arrow_back" size="sm" /></Button>
        {quick.map(([i, l]) => <Button key={l} variant="ghost" className="tw:h-11 tw:px-3"><Icon name={i} size="sm" /><span className="tw:max-sm:sr-only">{l}</span></Button>)}
        <span className="tw:ms-auto" />
        <Button className="tw:h-11"><Icon name={spam ? "undo" : "call"} size="sm" />{main}</Button>
        <DropdownMenu modal={false}><DropdownMenuTrigger asChild><Button variant="ghost" size="icon" className="tw:size-11" aria-label="More for this call"><Icon name="more_vert" size="sm" /></Button></DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="tw:w-56">{[["add_task", "Create task"], ["event", "Book a visit"], ["gpp_maybe", "Mark as spam"]].map(([i, l]) => <DropdownMenuItem key={l} className="tw:min-h-11 tw:gap-2"><Icon name={i} size="sm" />{l}</DropdownMenuItem>)}</DropdownMenuContent></DropdownMenu>
      </div>
      <div className="tw:flex tw:min-h-0 tw:flex-1 tw:flex-col tw:gap-4 tw:overflow-y-auto tw:p-4">
        <div className="tw:flex tw:flex-wrap tw:items-start tw:gap-3">
          <Avatar className="tw:size-11" aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar>
          <div className="tw:min-w-0 tw:flex-1"><p className="tw:font-semibold">{name}</p><p className={MUTED}>{number ? formatPhoneUs(number) : "Number hidden"}, {about}</p></div>
          <div className="tw:text-right tw:max-sm:w-full tw:max-sm:text-left"><StatusBadge tone={tone}>{result}</StatusBadge><p className={`tw:mt-1 ${SMALL}`}>{sub}</p></div>
        </div>
        <p className="tw:text-sm">{story}</p>
        {steps && <Steps steps={steps} />}
        {heard && <Heard {...heard} />}
        {earlier && (
          <section aria-label="Earlier calls" className="tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
            <div className="tw:flex tw:items-center tw:justify-between tw:border-b tw:border-border tw:ps-4 tw:pe-1"><h3 className="tw:text-sm tw:font-semibold">Earlier calls</h3><Button variant="ghost" className="tw:h-11 tw:px-3">Open client</Button></div>
            <ul className="tw:m-0 tw:list-none tw:p-0">{earlier.map(([what, when, res]) => <li key={when}><a href="#" className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:gap-3 tw:px-4 tw:text-sm tw:text-foreground tw:no-underline"><span className="tw:min-w-0 tw:truncate">{what}</span><span className={`tw:shrink-0 ${SMALL}`}>{when}, {res}</span></a></li>)}</ul>
          </section>
        )}
      </div>
      {!spam && (
        <div className="tw:grid tw:shrink-0 tw:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_auto] tw:items-end tw:gap-2 tw:border-t tw:border-border tw:p-3">
          <span className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:sm:flex-row tw:sm:items-center tw:sm:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><label htmlFor="m-who" className={`${SMALL} tw:shrink-0`}>Who has it</label><NativeSelect id="m-who" className="tw:h-11"><NativeSelectOption>{who}</NativeSelectOption></NativeSelect></span>
          <span className="tw:flex tw:min-w-0 tw:flex-col tw:gap-1 tw:sm:flex-row tw:sm:items-center tw:sm:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><label htmlFor="m-end" className={`${SMALL} tw:shrink-0`}>How it ended</label><NativeSelect id="m-end" className="tw:h-11"><NativeSelectOption>{ended}</NativeSelectOption></NativeSelect></span>
          <Button variant="outline" className="tw:h-11">Save</Button>
        </div>
      )}
    </section>
  );
}

// the kit's Mail frame: as tall as the screen, each part scrolls by itself
function Page({ at, call, phone, ...open }) {
  return (
    <div className="tw:-mx-2 tw:-my-6 tw:flex tw:h-[calc(100dvh-64px-72px)] tw:overflow-hidden tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:lg:-mx-6 tw:lg:-my-4 tw:lg:h-[calc(100dvh-64px-32px)]">
      <Folders at={at} /><List at={at} open={call} phone={phone} /><Open call={call} phone={phone} {...open} />
    </div>
  );
}

const ben = {
  call: BEN, number: "+15555550101", about: "client since April 2026, 4 visits", sub: "Incoming, today at 12:28 PM", who: "Maya Example", ended: "Callback needed",
  story: "Ben wants a refund for Saturday's visit and asked for a call back today.",
  steps: [["record_voice_over", "Siva answered", "12:28 PM"], ["phone_forwarded", "Passed to the front desk", "The caller asked for a person"], ["phone_missed", "Nobody picked up", "Siva came back to the caller", "danger"], ["edit_note", "Siva took a message", "An urgent callback was added"]],
  heard: { length: "1:30", at: 23, kept: "Kept until January 22, 2027", lines: [["0:00", "Siva (AI)", "Thank you for calling Example Salon. I'm the AI receptionist. This call is recorded. How can I help you today?"], ["0:11", "Caller", "I want to talk to someone about a refund for Saturday."], ["0:19", "Siva (AI)", "I'll pass you to the front desk."], ["0:58", "Siva (AI)", "The front desk isn't available right now. Can I take a message and have someone call you back?"], ["1:09", "Caller", "Yes, today please."]] },
  earlier: [["Booked a beard trim", "Dec 18", "Answered by Siva"], ["Asked if you're open Sunday", "Dec 2", "Answered by Siva"]],
};
const ana = {
  call: ANA, number: "+15555550100", about: "client since March 2026, 7 visits", sub: "Incoming, today at 1:42 PM", who: "Nobody yet", ended: "Booked", quick: [["add_task", "Create task"], ["event", "Book a visit"]], main: "Call back",
  story: "Ana booked a cut and color with Maya, Thursday at 10:00 AM.",
  steps: [["record_voice_over", "Siva answered", "1:42 PM"], ["event_available", "Visit booked", "Thursday at 10:00 AM with Maya", "success"]],
  heard: { length: "2:14", kept: "Kept until January 22, 2027", lines: [["0:00", "Siva (AI)", "Thank you for calling Example Salon. I'm the AI receptionist. This call is recorded. How can I help you today?"], ["0:12", "Caller", "Hi, I'd like a cut and color sometime Thursday."], ["0:21", "Siva (AI)", "Maya has 10:00 AM or 1:30 PM open on Thursday. Which works better?"], ["0:34", "Caller", "10 is great."], ["0:40", "Siva (AI)", "You're booked with Maya Thursday at 10:00 AM. I'll text you a reminder the day before."]] },
  earlier: [["Moved a visit to Friday", "Dec 9", "Answered by Siva"]],
};
const cara = {
  call: CARA, number: "+15555550102", about: "client since June 2026, 3 visits", sub: "Incoming, today at 11:51 AM", quick: [["check", "I called them"], ["pause", "Pause Siva"]],
  story: "The caller hung up before Siva answered. Siva calls again at 2:25 PM; you can call first.",
  steps: [["phone_missed", "Missed call", "11:51 AM, rang for 4 seconds", "danger"], ["sms", "Text sent", "11:51 AM, \"Sorry we missed your call\""], ["phone_callback", "Siva called back, no answer", "11:55 AM, try 1 of 2"], ["schedule", "Siva calls again", "2:25 PM, then your team gets a task"]],
  earlier: [["Moved an appointment to Monday", "Dec 12", "Answered by Siva"], ["Asked about highlights", "Nov 30", "Answered by Siva"]],
};
const leo = {
  call: LEO, number: "+15555550104", about: "client since May 2026, 2 visits", sub: "Incoming, yesterday at 7:57 PM", ended: "Left a message",
  story: "Leo asked for a call back about gift cards. It was due today at 9:30 AM.",
  heard: { title: "Voicemail and transcript", length: "0:32", kept: "Kept until January 21, 2027", lines: [["0:00", "Caller", "Hi, it's Leo. Do your gift cards expire?"], ["0:09", "Caller", "I'd like two for the holidays."], ["0:15", "Caller", "Please call me back."]] },
  earlier: [["Asked about gift cards", "Dec 21", "Answered by your team"], ["Booked a cut", "Nov 14", "Answered by Siva"]],
};
const spam = {
  call: LISTS.spam[0][1][0], about: "called twice today", sub: "Incoming, today at 9:14 AM", spam: true, main: "Not spam", quick: [["block", "It's spam"]],
  story: "Siva isn't sure about this one: nobody spoke on either call. Spam calls never get a text or a call back. If this is a real person, choose Not spam and it returns to your calls.",
  heard: { length: "0:48", kept: "Kept until January 22, 2027", lines: [["0:00", "Siva (AI)", "Thank you for calling Example Salon. I'm the AI receptionist. This call is recorded. How can I help you today?"], ["0:30", "Siva (AI)", "Are you still there?"]] },
};

const screen = (at, open, phone) => () => <Shell current="calls"><Page at={at} phone={phone} {...open} /></Shell>;
export const CALLS_FULL = {
  "calls-todo": screen("todo", ben),
  "calls-todo-open": screen("todo", ben, "open"),
  "calls-all": screen("all", ana),
  "calls-missed": screen("missed", cara),
  "calls-voicemail": screen("voicemail", leo),
  "calls-spam": screen("spam", spam),
};
