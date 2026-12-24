// Mock-up only (24 Dec 2026): the receptionist's own page, one for every industry ("Push & draw Siva"). Five tabs without a box: Overview, Voice, Call
// rules, Knowledge base, Versions. Its own look: the receptionist on top like a profile, call rules as the way a call goes. Changes wait
// in a draft until Publish. /dev/mockups/siva-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground", H = "tw:h-11", P = "tw:m-0 tw:text-sm", H2 = "tw:m-0 tw:text-base tw:font-semibold";
const TINT = { brand: "tw:bg-[var(--zella-primary-soft)]", info: "tw:bg-[var(--zella-info-bg)]", success: "tw:bg-[var(--zella-success-bg)]", warning: "tw:bg-[var(--zella-warning-bg)]", danger: "tw:bg-[var(--zella-danger-bg)]", none: "tw:bg-secondary" };
const SALON = {
  biz: { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] },
  name: "Siva", site: "examplesalon.test", phone: "(555) 555-0142", week: [["Calls answered", "72", "of 79 calls", "call"], ["Appointments booked", "18", "6 by text", "event_available"], ["Messages taken", "9", "2 not returned yet", "voicemail"], ["Transferred", "6", "5 answered", "phone_forwarded"]],
  asked: [["Do you do bridal hair at the venue?", "Asked 4 times, last today at 1:20 PM"], ["Is there parking behind the salon?", "Asked 2 times, last yesterday"], ["Do you sell gift cards online?", "Asked once, Monday"]],
  greeting: "Thank you for calling Example Salon. This is Siva. How can I help you today?",
  answers: [["Cancellation policy", "Policies", "approved", "Maya Example, Dec 18"], ["Color services and prices", "Services", "approved", "Maya Example, Dec 18"], ["Bridal packages", "Services", "review", "Suggested by Theo Example, Dec 22"], ["Holiday hours", "Hours", "draft", "Theo Example, Dec 21"], ["Products we carry", "Products", "approved", "From examplesalon.test, Dec 15"]],
};
const PLUMBER = {
  biz: { name: "Example Plumbing", customers: "Customers", group: "Field work", items: [{ id: "jobs", label: "Jobs", icon: "handyman" }, { id: "quotes", label: "Quotes", icon: "request_quote" }] },
  name: "Siva", site: "exampleplumbing.test", phone: "(555) 555-0188", week: [["Calls answered", "41", "of 44 calls", "call"], ["Service calls booked", "13", "3 by text", "event_available"], ["Messages taken", "7", "1 not returned yet", "voicemail"], ["Transferred", "8", "8 answered", "phone_forwarded"]],
  asked: [["Do you install tankless water heaters?", "Asked 3 times, last today at 9:05 AM"], ["Is there a fee for a quote?", "Asked 2 times, last yesterday"]],
};
const Tile = ({ icon, tint = "none", big }) => <span aria-hidden="true" className={`tw:grid tw:shrink-0 tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${big ? "tw:size-11" : "tw:size-9"} ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>;
const Box = ({ title, sub, action, children, className = "" }) => <Card className={`tw:gap-4 tw:p-5 ${className}`}>{title && <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3"><div className="tw:min-w-0"><h2 className={H2}>{title}</h2>{sub && <p className={`tw:m-0 tw:pt-1 ${SMALL}`}>{sub}</p>}</div>{action}</div>}{children}</Card>;
const WAVE = [10, 18, 28, 16, 34, 44, 26, 38, 20, 30, 46, 32, 18, 26, 12, 22, 36, 24, 14, 8];
const Wave = ({ className = "", h = 1 }) => <span aria-hidden="true" className={`tw:flex tw:items-center tw:gap-1 ${className}`}>{WAVE.map((x, i) => <span key={i} className="tw:w-1 tw:rounded-full tw:bg-current" style={{ height: x * h }} />)}</span>;

const TABS = [["overview", "Overview"], ["voice", "Voice"], ["rules", "Call rules"], ["knowledge", "Knowledge base", 3], ["versions", "Versions"]];
function Head({ d, tab, draft }) {
  const full = tab === "overview";
  return (<>
    <Card className={`tw:gap-0 tw:overflow-hidden tw:border-0 tw:p-0 ${TINT.brand}`}>
      <div className={`tw:flex tw:flex-wrap tw:items-center ${full ? "tw:gap-5 tw:p-6" : "tw:gap-4 tw:px-5 tw:py-4"}`}>
        <span aria-hidden="true" className={`tw:grid tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-primary tw:text-primary-foreground ${full ? "tw:size-20 tw:max-sm:size-14" : "tw:size-12"}`}><Wave h={full ? 0.6 : 0.4} className={full ? "tw:[&>*:nth-child(n+8)]:hidden tw:max-sm:gap-0.5" : "tw:gap-0.5! tw:[&>*:nth-child(n+7)]:hidden"} /></span>
        <div className="tw:min-w-0 tw:flex-1 tw:basis-56"><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><h1 className={`tw:m-0 tw:font-bold ${full ? "tw:text-2xl" : "tw:text-xl"}`}>{d.name}</h1><StatusBadge tone="success">Answering calls</StatusBadge><StatusBadge tone="success">Answering texts</StatusBadge></div>
          <p className="tw:m-0 tw:pt-1 tw:text-sm">AI receptionist for {d.biz.name}, {d.phone}</p></div>
        <div className="tw:flex tw:gap-2 tw:max-sm:w-full tw:max-sm:[&>*]:flex-1"><Button variant="outline" className={H}><Icon name="play_arrow" size="sm" />Play voice</Button><Button className={H}><Icon name="call" size="sm" />Test call</Button></div>
      </div>
    </Card>
    <Tabs defaultValue={tab} className="tw:w-full tw:overflow-x-auto"><TabsList variant="line" className="tw:h-11! tw:border-0! tw:p-0">{TABS.map(([v, l, n]) => <TabsTrigger key={v} value={v} className="tw:h-11 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{l}{n ? <span className="tw:ms-1 tw:rounded-full tw:bg-secondary tw:px-2 tw:text-xs tw:tabular-nums">{n}</span> : null}</TabsTrigger>)}</TabsList></Tabs>
    {draft && <div className={`tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:px-4 tw:py-3 ${TINT.warning}`}><Icon name="edit_note" size="sm" /><p className={`${P} tw:min-w-0 tw:flex-1 tw:basis-56`}><b>Draft, not published.</b> {draft} Callers still hear the published version.</p><div className="tw:flex tw:gap-2"><Button variant="ghost" className={H}>Discard</Button><Button className={H}>Publish</Button></div></div>}
  </>);
}

// ---------- Overview ----------
const DAYS = [["Wed", 9, 1], ["Thu", 11, 0], ["Fri", 14, 2], ["Sat", 16, 2], ["Sun", 3, 0], ["Mon", 10, 1], ["Tue", 9, 1]];
const READY = [["Phone number", "(555) 555-0142", true], ["Greeting and voice", "Published December 18", true], ["Opening hours", "Monday to Saturday", true], ["Transfer number", "Maya Example, during opening hours", true], ["Knowledge base", "24 approved answers", true], ["Website source", "examplesalon.test", true]];
const Asked = ({ rows }) => <Box title="Unanswered questions" sub="Callers and texts asked these, and no approved answer covered them." action={<Button variant="ghost" className={H}>View all</Button>}>
  <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">{rows.map(([q, w]) => <li key={q} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3 tw:py-3 tw:first:pt-0 tw:last:pb-0"><Tile icon="help" tint="warning" /><div className="tw:min-w-0 tw:flex-1 tw:basis-48"><p className={`${P} tw:font-semibold`}>{q}</p><p className={`tw:m-0 ${SMALL}`}>{w}</p></div><Button variant="outline" className={H}>Add answer</Button></li>)}</ul></Box>;
const Overview = ({ d }) => (<>
  <div className="tw:-mb-2 tw:flex tw:items-center tw:justify-between tw:gap-3"><h2 className={H2}>Last 7 days</h2><Button variant="ghost" className={H}>View reports</Button></div>
  <div className="tw:grid tw:grid-cols-2 tw:gap-4 tw:lg:grid-cols-4">{d.week.map(([l, n, s, icon], i) => <Card key={l} className="tw:gap-3 tw:p-5"><Tile icon={icon} tint={["info", "success", "warning", "none"][i]} /><div><p className="tw:m-0 tw:text-2xl tw:font-bold tw:tabular-nums">{n}</p><p className={`${P} tw:font-medium`}>{l}</p><p className={`tw:m-0 ${SMALL}`}>{s}</p></div></Card>)}</div>
  <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Asked rows={d.asked} />
      <Box title="Calls by day"><div className="tw:grid tw:grid-cols-7 tw:items-end tw:gap-3">{DAYS.map(([day, a, m]) => <div key={day} className="tw:flex tw:flex-col tw:items-center tw:gap-1"><span className="tw:text-xs tw:tabular-nums">{a + m}</span><span className="tw:flex tw:w-full tw:max-w-10 tw:flex-col tw:gap-0.5">{m > 0 && <span className="tw:rounded-t tw:bg-[var(--zella-chart-3)]" style={{ height: m * 7 }} />}<span className={`tw:bg-primary ${m ? "" : "tw:rounded-t"}`} style={{ height: a * 7 }} /></span><span className={SMALL}>{day}</span></div>)}</div>
        <p className={`tw:m-0 tw:flex tw:gap-4 ${SMALL}`}><span className="tw:flex tw:items-center tw:gap-2"><span aria-hidden="true" className="tw:size-2.5 tw:rounded-sm tw:bg-primary" />Answered</span><span className="tw:flex tw:items-center tw:gap-2"><span aria-hidden="true" className="tw:size-2.5 tw:rounded-sm tw:bg-[var(--zella-chart-3)]" />Missed</span></p></Box>
    </div>
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Box title="Setup" sub="Everything required is complete."><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0">{READY.map(([l, s, ok]) => <li key={l} className="tw:flex tw:min-h-12 tw:items-center tw:gap-3"><span className={ok ? "tw:text-[var(--zella-success)]" : "tw:text-muted-foreground"}><Icon name={ok ? "check_circle" : "radio_button_unchecked"} size="sm" /></span><div className="tw:min-w-0 tw:flex-1"><p className={`${P} tw:font-medium`}>{l}</p><p className={`tw:m-0 ${SMALL}`}>{l === "Phone number" ? d.phone : l === "Website source" ? d.site : s}</p></div>{!ok && <Button variant="outline" className={H}>Add</Button>}</li>)}</ul></Box>
      <Box title="Channels"><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{[["call", "Phone calls", "Answers every call, day and night", "On", "success"], ["sms", "Texts", "Replies by itself. Your team can take over.", "On", "success"], ["phone_callback", "Missed call follow up", "Texts back within 5 minutes", "On", "success"]].map(([i, l, s, b, t]) => <li key={l} className="tw:flex tw:items-center tw:gap-3"><Tile icon={i} /><div className="tw:min-w-0 tw:flex-1"><p className={`${P} tw:font-medium`}>{l}</p><p className={`tw:m-0 ${SMALL}`}>{s}</p></div><StatusBadge tone={t}>{b}</StatusBadge></li>)}</ul></Box>
    </div>
  </div>
</>);

// ---------- Voice ----------
const VOICES = [["Katie", "Female, warm", true], ["Grace", "Female, calm"], ["Daniel", "Male, friendly"], ["Lucas", "Male, confident"]];
const Chips = ({ label, options, on }) => <fieldset className="tw:m-0 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:pb-2 tw:text-sm tw:font-medium">{label}</legend><div className="tw:flex tw:flex-wrap tw:gap-2">{options.map((o) => <Button key={o} variant={on.includes(o) ? "default" : "outline"} aria-pressed={on.includes(o)} className={H}>{o}</Button>)}</div></fieldset>;
const Voice = ({ d }) => (
  <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1.5fr)_minmax(0,1fr)]">
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Box title="Voice"><RadioGroup defaultValue="Katie" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">{VOICES.map(([n, s, on]) => <Label key={n} htmlFor={`v-${n}`} className={`tw:flex tw:min-h-20 tw:cursor-pointer tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-3 tw:font-normal ${on ? `tw:border-primary ${TINT.brand}` : "tw:border-border"}`}><RadioGroupItem id={`v-${n}`} value={n} /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:text-sm tw:font-semibold">{n}</span><span className={SMALL}>{s}</span></span><Wave h={0.45} className="tw:text-muted-foreground tw:[&>*:nth-child(n+9)]:hidden" /><Button variant="outline" size="icon" className="tw:size-11" aria-label={`Play ${n}`}><Icon name="play_arrow" size="sm" /></Button></Label>)}</RadioGroup></Box>
      <Box title="Name and greeting">
        <div className="tw:flex tw:max-w-sm tw:flex-col tw:gap-2"><Label htmlFor="s-name">Name</Label><Input id="s-name" defaultValue={d.name} className={H} /></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="s-greet">Greeting</Label><Textarea id="s-greet" rows={3} defaultValue={d.greeting} /><p className={`tw:m-0 tw:flex tw:justify-between ${SMALL}`}><span>The first thing callers hear.</span><span className="tw:tabular-nums">{d.greeting.length} / 300</span></p></div>
      </Box>
      <Box title="Speaking style"><Chips label="Personality" options={["Warm", "Professional", "Energetic", "Calm"]} on={["Warm"]} /><Chips label="Pace" options={["Slower", "Normal", "Faster"]} on={["Normal"]} />
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="s-more">Additional instructions</Label><Textarea id="s-more" rows={3} defaultValue="Offer the next available appointment when a caller asks about a service. Mention the new client discount once." /></div></Box>
    </div>
    <Box title="Call preview" sub="How a call begins with these settings" className="tw:self-start tw:lg:sticky tw:lg:top-4">
      <div className={`tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:p-4 ${TINT.brand}`}><Button size="icon" className="tw:size-12 tw:rounded-full" aria-label="Play the greeting"><Icon name="play_arrow" size="sm" /></Button><Wave className="tw:min-w-0 tw:flex-1 tw:overflow-hidden" h={0.8} /><span className="tw:text-xs tw:tabular-nums">0:07</span></div>
      <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{[[true, d.greeting], [true, "I'm an AI receptionist.", "Always said. It can't be removed."], [false, "Hi, can I book a haircut for Friday?"], [true, "Of course. I have 10:30 AM or 2 PM with Maya. Which works better?"]].map(([ai, t, note]) => <li key={t} className={`tw:flex tw:max-w-[88%] tw:flex-col tw:gap-1 ${ai ? "" : "tw:self-end tw:items-end"}`}><span className={SMALL}>{ai ? d.name : "Caller"}</span><span className={`tw:rounded-[var(--zella-radius-lg)] tw:px-3 tw:py-2 tw:text-sm ${ai ? "tw:bg-secondary" : "tw:bg-primary tw:text-primary-foreground"}`}>{t}</span>{note && <span className={`tw:flex tw:items-center tw:gap-1 ${SMALL}`}><Icon name="lock" size="sm" />{note}</span>}</li>)}</ol>
      <p className={`tw:m-0 tw:flex tw:gap-2 ${SMALL}`}><Icon name="translate" size="sm" />Speaks English and Spanish, following the caller.</p>
    </Box>
  </div>
);

// ---------- Call rules: the way a call goes ----------
const Step = ({ icon, tint, title, sub, last, badge, children }) => (
  <li className="tw:relative tw:flex tw:gap-4 tw:pb-4 tw:max-sm:gap-3">{!last && <span aria-hidden="true" className="tw:absolute tw:top-11 tw:bottom-0 tw:left-[21px] tw:w-0.5 tw:bg-border" />}
    <Tile icon={icon} tint={tint} big /><Card className="tw:min-w-0 tw:flex-1 tw:gap-4 tw:p-5"><div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3"><div className="tw:min-w-0 tw:flex-1 tw:basis-48"><h2 className={H2}>{title}</h2><p className={`tw:m-0 tw:pt-1 ${SMALL}`}>{sub}</p></div>{badge}</div>{children}</Card></li>
);
const REASONS = [["The caller asks for a person", true], ["No approved answer, and the caller needs more help", true], ["The caller is upset", true], ["A sensitive or private matter"], ["A complex request"], ["A billing or payment question"]];
const Rules = () => (
  <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">
    <Step icon="call" tint="info" title="Every call is answered" sub="Answers questions, books, reschedules and cancels appointments, and takes messages." badge={<Button variant="ghost" className={H}>Booking rules<Icon name="arrow_forward" size="sm" /></Button>} />
    <Step icon="phone_forwarded" tint="success" title="Transfer to a person" sub="During opening hours, when one of these is true" badge={<StatusBadge tone="success">On</StatusBadge>}>
      <div className="tw:grid tw:gap-x-6 tw:sm:grid-cols-2">{REASONS.map(([r, on]) => <Label key={r} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:font-normal"><Checkbox defaultChecked={Boolean(on)} />{r}</Label>)}</div>
      <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="r-num">Transfer number</Label><Input id="r-num" type="tel" defaultValue="(555) 555-0119" className={H} /></div><div className="tw:flex tw:flex-col tw:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor="r-no">If nobody answers</Label><NativeSelect id="r-no" className="tw:h-11 tw:w-full"><NativeSelectOption>Take a message and schedule a callback</NativeSelectOption></NativeSelect></div></div>
    </Step>
    <Step icon="bedtime" tint="none" title="After hours" sub="Outside opening hours, calls are still answered">
      <RadioGroup defaultValue="m" className="tw:grid tw:gap-3 tw:md:grid-cols-3">{[["m", "Take a message", "Books appointments and schedules a callback"], ["b", "Book appointments only", "No messages or callbacks"], ["i", "Answer questions only", "No bookings or messages"]].map(([v, l, s]) => <Label key={v} htmlFor={`a-${v}`} className={`tw:flex tw:min-h-20 tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:p-3 tw:font-normal ${v === "m" ? `tw:border-primary ${TINT.brand}` : "tw:border-border"}`}><RadioGroupItem id={`a-${v}`} value={v} /><span><span className="tw:block tw:text-sm tw:font-semibold">{l}</span><span className={SMALL}>{s}</span></span></Label>)}</RadioGroup>
    </Step>
    <Step icon="emergency" tint="danger" title="Emergencies" sub="Tells the caller to call 911, alerts your team by text, and transfers the call when transfers are on." badge={<span className={`tw:flex tw:items-center tw:gap-1 ${SMALL}`}><Icon name="lock" size="sm" />Always on</span>}><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3"><p className={`${P} tw:flex-1`}>Alerts go to <b>Maya Example</b> and <b>Theo Example</b>.</p><Button variant="outline" className={H}>Change recipients</Button></div></Step>
    <Step last icon="block" tint="warning" title="Never say or do" sub="Followed on every call and text">
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{["Quote a price for color correction without a consultation", "Give advice about allergic reactions", "Share a stylist's personal phone number"].map((t) => <li key={t} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-secondary tw:ps-3"><span className={`${P} tw:flex-1`}>{t}</span><Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Remove: ${t}`}><Icon name="close" size="sm" /></Button></li>)}</ul>
      <Button variant="outline" className={`${H} tw:self-start`}><Icon name="add" size="sm" />Add rule</Button>
    </Step>
  </ol>
);

// ---------- Knowledge base ----------
const STATE = { approved: ["Approved", "success"], review: ["Needs approval", "warning"], draft: ["Draft", "neutral"] };
const Knowledge = ({ d }) => (
  <div className="tw:grid tw:gap-4 tw:lg:grid-cols-[minmax(0,1.7fr)_minmax(0,1fr)]">
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:flex tw:flex-wrap tw:gap-3"><InputGroup className="tw:h-11 tw:min-w-0 tw:flex-1 tw:basis-56"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search answers" placeholder="Search answers" /></InputGroup><NativeSelect aria-label="Category" className="tw:h-11"><NativeSelectOption>All categories</NativeSelectOption></NativeSelect><Button className={H}><Icon name="add" size="sm" />Add answer</Button></div>
      <Card className="tw:gap-0 tw:overflow-hidden tw:p-0"><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{d.answers.map(([t, c, s, by]) => <li key={t} className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-3 tw:px-5 tw:py-3"><div className="tw:min-w-0 tw:flex-1 tw:basis-48"><p className={`${P} tw:font-semibold`}>{t}</p><p className={`tw:m-0 ${SMALL}`}>{c}. {by}</p></div><StatusBadge tone={STATE[s][1]}>{STATE[s][0]}</StatusBadge><Button variant="outline" className={`${H} tw:min-w-24`}>{s === "review" ? "Review" : "Edit"}</Button></li>)}</ul></Card>
      <p className={`tw:m-0 ${SMALL}`}>Showing 5 of 27 answers</p>
    </div>
    <div className="tw:flex tw:flex-col tw:gap-4">
      <Box title="Unanswered questions" action={<StatusBadge tone="warning">3 new</StatusBadge>}><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{d.asked.map(([q, w]) => <li key={q} className="tw:flex tw:items-center tw:gap-3"><div className="tw:min-w-0 tw:flex-1"><p className={`${P} tw:font-medium`}>{q}</p><p className={`tw:m-0 ${SMALL}`}>{w}</p></div><Button variant="outline" className={H}>Answer</Button></li>)}</ul></Box>
      <Box title="Plan limit" sub="Words in approved answers"><div className="tw:flex tw:items-baseline tw:justify-between"><p className="tw:m-0 tw:text-2xl tw:font-bold tw:tabular-nums">3,120</p><p className={`tw:m-0 ${SMALL}`}>of 5,000 words</p></div><Progress value={62} aria-label="62 percent of the words used" /></Box>
      <Box title="Website sources" action={<Button variant="ghost" className={H}><Icon name="add" size="sm" />Add website</Button>}><div className="tw:flex tw:items-center tw:gap-3"><Tile icon="language" tint="info" /><div className="tw:min-w-0 tw:flex-1"><p className={`${P} tw:truncate tw:font-medium`}>examplesalon.test</p><p className={`tw:m-0 ${SMALL}`}>12 pages, checked every week, last on Dec 21</p></div></div></Box>
    </div>
  </div>
);

// ---------- Versions ----------
const VERSIONS = [
  ["12", "Draft", "warning", "Today at 10:42 AM", "Maya Example", ["Greeting and transfer number changed"]], ["11", "Live", "success", "December 18 at 4:15 PM", "Maya Example", ["Voice changed to Katie", "After hours: take a message"]],
  ["10", "", "", "December 9 at 9:30 AM", "Zella Voice", ["Added 2 rules to Never say or do"]], ["9", "", "", "December 2 at 2:05 PM", "Maya Example", ["Name changed to Siva"]], ["8", "", "", "November 24 at 11:20 AM", "Maya Example", ["First version published"]],
];
const Versions = () => (
  <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">{VERSIONS.map(([n, s, tone, at, by, what], i) => <li key={n} className="tw:relative tw:flex tw:gap-4 tw:pb-4">{i < VERSIONS.length - 1 && <span aria-hidden="true" className="tw:absolute tw:top-11 tw:bottom-0 tw:left-[21px] tw:w-0.5 tw:bg-border" />}
    <Avatar className="tw:size-11"><AvatarFallback className={by === "Zella Voice" ? TINT.brand : ""}>{by.split(" ").map((w) => w[0]).join("")}</AvatarFallback></Avatar>
    <Card className={`tw:min-w-0 tw:flex-1 tw:flex-row tw:flex-wrap tw:items-center tw:gap-4 tw:p-5 ${s === "Live" ? "tw:border-[var(--zella-success)]" : ""}`}><div className="tw:min-w-0 tw:flex-1 tw:basis-56"><div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><h2 className={H2}>Version {n}</h2>{s && <StatusBadge tone={tone}>{s}</StatusBadge>}</div><p className={`tw:m-0 tw:pt-1 ${SMALL}`}>{at}, {by}</p><p className={`${P} tw:pt-2`}>{what.join(", ")}</p></div>
      <div className="tw:flex tw:gap-2">{s === "Draft" ? <><Button variant="outline" className={H}>View changes</Button><Button className={H}>Publish</Button></> : <><Button variant="ghost" className={H}>View</Button>{s !== "Live" && <Button variant="outline" className={H}>Restore</Button>}</>}</div></Card></li>)}</ol>
);

const page = (d, tab, body, draft) => () => <Shell current="ava" biz={d.biz}><Head d={d} tab={tab} draft={draft} />{body}</Shell>;
export const SIVA_FULL = {
  "siva-overview": page(SALON, "overview", <Overview d={SALON} />),
  "siva-overview-plumber": page(PLUMBER, "overview", <Overview d={PLUMBER} />),
  "siva-voice": page(SALON, "voice", <Voice d={SALON} />, "Greeting changed."),
  "siva-rules": page(SALON, "rules", <Rules />, "Greeting and transfer number changed."),
  "siva-knowledge": page(SALON, "knowledge", <Knowledge d={SALON} />),
  "siva-versions": page(SALON, "versions", <Versions />),
};
