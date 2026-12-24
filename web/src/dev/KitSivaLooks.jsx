// Mock-up only (24 Dec 2026): the receptionist's Overview in three looks, after the first drawing was turned down for its look (KitSivaFull.jsx).
// a: plain, no boxes, the settings read as they are. b: the day's calls as one voice line. c: a call on screen beside the settings.
// /dev/mockups/siva-look-a, -b, -c. Made-up data only; nothing reads or writes the server.
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const BIZ = { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] };
const H = "tw:h-11", MUTED = "tw:text-muted-foreground", P = "tw:m-0 tw:text-sm", H2 = "tw:m-0 tw:text-base tw:font-semibold";
const Live = ({ children }) => <span className="tw:inline-flex tw:items-center tw:gap-2 tw:text-sm"><span aria-hidden="true" className="tw:size-2 tw:rounded-full tw:bg-[var(--zella-success)]" />{children}</span>;
const TabRow = () => <Tabs defaultValue="Overview" className="tw:w-full tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" className="tw:h-11! tw:gap-6 tw:border-0! tw:p-0">{["Overview", "Voice", "Call rules", "Knowledge base", "Versions"].map((t) => <TabsTrigger key={t} value={t} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{t}</TabsTrigger>)}</TabsList></Tabs>;
const Acts = () => <div className="tw:flex tw:gap-2"><Button variant="outline" className={H}><Icon name="play_arrow" size="sm" />Play voice</Button><Button className={H}><Icon name="call" size="sm" />Test call</Button></div>;
const ASKED = [["Do you do bridal hair at the venue?", "4 times"], ["Is there parking behind the salon?", "2 times"], ["Do you sell gift cards online?", "Once"]];
const Asked = ({ solid }) => <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">{ASKED.map(([q, n]) => <li key={q} className="tw:flex tw:min-h-16 tw:items-center tw:gap-4"><p className={`${P} tw:min-w-0 tw:flex-1`}>{q}<span className={`tw:block tw:text-xs ${MUTED}`}>Asked {n.toLowerCase()}</span></p><Button variant={solid ? "outline" : "ghost"} className={H}>Add answer</Button></li>)}</ul>;

// ---------- A: plain ----------
const SET = [["Voice", "Katie, warm", "play_arrow"], ["Greeting", "Thank you for calling Example Salon. This is Siva. How can I help you today?"], ["Transfers to", "Maya Example, during opening hours"], ["After hours", "Takes a message and schedules a callback"], ["Emergencies", "Tells the caller to call 911, then alerts Maya and Theo"], ["Knowledge base", "24 approved answers, 1 website"]];
const LookA = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-[32px] tw:leading-tight tw:font-semibold tw:tracking-tight">Siva</h1><p className="tw:m-0 tw:pt-2"><Live>Answering calls and texts on (555) 555-0142</Live></p></div><Acts /></div>
    <TabRow />
    <p className={`tw:m-0 tw:max-w-[44ch] tw:py-4 tw:text-2xl tw:leading-snug tw:tracking-tight ${MUTED}`}>In the last 7 days Siva answered <b className="tw:font-semibold tw:text-foreground">72 of 79 calls</b>, booked <b className="tw:font-semibold tw:text-foreground">18 appointments</b> and took <b className="tw:font-semibold tw:text-foreground">9 messages</b>.</p>
    <div className="tw:grid tw:gap-x-16 tw:gap-y-10 tw:lg:grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)]">
      <section><h2 className={`${H2} tw:pb-2`}>How Siva answers</h2><dl className="tw:m-0 tw:divide-y tw:divide-border">{SET.map(([l, v, play]) => <div key={l} className="tw:grid tw:min-h-16 tw:grid-cols-[minmax(0,1fr)_auto] tw:items-center tw:gap-x-4 tw:py-2 tw:sm:grid-cols-[140px_minmax(0,1fr)_auto]"><dt className={`tw:text-sm tw:max-sm:col-span-2 ${MUTED}`}>{l}</dt><dd className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm">{v}{play && <Button variant="ghost" size="icon" className="tw:size-11" aria-label="Play Katie"><Icon name={play} size="sm" /></Button>}</dd><Button variant="ghost" className={H} aria-label={`Edit ${l}`}>Edit</Button></div>)}</dl></section>
      <section><h2 className={`${H2} tw:pb-2`}>Questions without an answer</h2><Asked /></section>
    </div>
  </Shell>
);

// ---------- B: the day as a voice line. One bar is a quarter of an hour; its height is the minutes spoken ----------
const seed = (i) => { const x = Math.sin(i * 12.9898) * 43758.5453; return x - Math.floor(x); };
const LINE = Array.from({ length: 96 }, (_, i) => { const h = i / 4, busy = Math.exp(-((h - 10.5) ** 2) / 5) + 0.9 * Math.exp(-((h - 15.5) ** 2) / 7) + 0.18 * Math.exp(-((h - 20) ** 2) / 4); return i > 56 || seed(i + 9) < 0.22 ? 0 : Math.max(0, Math.round((busy * (0.45 + 0.75 * seed(i + 3)) - 0.12) * 100)); });
const RECENT = [["2:06 PM", "Leo Example", "Booked a haircut for Friday at 10:30 AM", "1:48"], ["1:52 PM", "Unknown caller", "Asked about parking, no approved answer", "0:52"], ["1:20 PM", "Mia Example", "Asked about bridal hair, message taken for Maya", "2:31"], ["12:58 PM", "Dan Example", "Rescheduled to Tuesday at 5 PM", "1:12"]];
const LookB = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-4"><div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><p className="tw:m-0 tw:pt-1"><Live>Answering calls and texts on (555) 555-0142</Live></p></div><Acts /></div>
    <TabRow />
    <Card className="tw:gap-0 tw:p-0">
      <div className="tw:flex tw:flex-wrap tw:items-baseline tw:justify-between tw:gap-3 tw:px-6 tw:pt-6"><h2 className={H2}>Today, 21 calls</h2><p className={`${P} ${MUTED}`}>20 answered, 1 missed, 38 minutes</p></div>
      <div className="tw:overflow-hidden tw:px-6 tw:pt-4 tw:pb-5"><div role="img" aria-label="Calls today by time: busiest from 10 to 11 AM, quiet before 8 AM. It is 2:14 PM now." className="tw:relative tw:flex tw:h-44 tw:items-center tw:gap-[3px]">{LINE.map((v, i) => <span key={i} className={`tw:min-w-0 tw:flex-1 tw:rounded-full ${i === 56 ? "tw:bg-[var(--zella-live)]" : i > 56 ? "tw:bg-border" : v ? "tw:bg-primary" : "tw:bg-[var(--zella-border-strong)]"}`} style={{ height: i === 56 ? "100%" : v ? `${Math.max(8, v)}%` : 4 }} />)}</div>
        <div className={`tw:flex tw:justify-between tw:pt-2 tw:text-xs tw:tabular-nums ${MUTED}`}>{["12 AM", "4 AM", "8 AM", "12 PM", "4 PM", "8 PM", "12 AM"].map((t, i) => <span key={i}>{t}</span>)}</div></div>
      <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:border-t tw:border-border tw:md:grid-cols-4 tw:md:divide-x tw:md:divide-border">{[["Answered this week", "72 of 79"], ["Appointments booked", "18"], ["Messages taken", "9"], ["Transferred", "6"]].map(([l, v]) => <div key={l} className="tw:px-6 tw:py-4"><dt className={`tw:text-xs ${MUTED}`}>{l}</dt><dd className="tw:m-0 tw:pt-1 tw:text-lg tw:font-semibold tw:tabular-nums">{v}</dd></div>)}</dl>
    </Card>
    <div className="tw:grid tw:gap-x-12 tw:gap-y-8 tw:lg:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)]">
      <section><h2 className={`${H2} tw:pb-2`}>Latest calls</h2><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{RECENT.map(([t, n, w, d]) => <li key={t} className="tw:flex tw:min-h-16 tw:items-center tw:gap-4"><Button variant="ghost" size="icon" className="tw:-ms-3 tw:size-11" aria-label={`Play the call from ${n}`}><Icon name="play_arrow" size="sm" /></Button><p className={`${P} tw:min-w-0 tw:flex-1`}><b className="tw:font-semibold">{n}</b><span className={`tw:block ${MUTED}`}>{w}</span></p><span className={`tw:text-right tw:text-xs tw:tabular-nums ${MUTED}`}>{t}<span className="tw:block">{d}</span></span></li>)}</ul></section>
      <section><h2 className={`${H2} tw:pb-2`}>Questions without an answer</h2><Asked /></section>
    </div>
  </Shell>
);

// ---------- C: a call on screen ----------
const ROWS = [["Voice and greeting", "Katie, warm"], ["Transfers", "Maya Example, during opening hours"], ["After hours", "Take a message"], ["Emergencies", "Always on"], ["Knowledge base", "24 answers, 3 questions waiting"], ["Never say or do", "3 rules"]];
const SAID = [["Siva", "Thank you for calling Example Salon. This is Siva, an AI receptionist. How can I help you today?"], ["Caller", "Hi, can I book a haircut for Friday?"], ["Siva", "Of course. I have 10:30 AM or 2 PM with Maya. Which works better?"], ["Caller", "10:30 is perfect."], ["Siva", "You're booked for Friday at 10:30 AM. I'll text you the details."]];
const SHORT = LINE.slice(30, 57);
const LookC = () => (
  <Shell current="ava" biz={BIZ}>
    <div className="tw:grid tw:gap-8 tw:lg:grid-cols-[minmax(0,1fr)_400px]">
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <div><h1 className="tw:m-0 tw:text-2xl tw:font-semibold tw:tracking-tight">Siva</h1><p className="tw:m-0 tw:pt-1"><Live>Answering calls and texts on (555) 555-0142</Live></p></div>
        <TabRow />
        <Card className="tw:gap-0 tw:overflow-hidden tw:p-0"><ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{ROWS.map(([l, v]) => <li key={l}><button type="button" className="tw:flex tw:min-h-16 tw:w-full tw:cursor-pointer tw:items-center tw:gap-4 tw:bg-transparent tw:px-5 tw:text-left tw:text-sm tw:text-foreground tw:hover:bg-secondary/60"><span className="tw:flex-1 tw:font-semibold">{l}</span><span className={MUTED}>{v}</span><Icon name="chevron_right" size="sm" /></button></li>)}</ul></Card>
        <section><h2 className={`${H2} tw:pb-1`}>Questions without an answer</h2><Asked solid /></section>
      </div>
      <aside aria-label="Sample call" className="tw:flex tw:flex-col tw:gap-5 tw:self-start tw:rounded-3xl tw:bg-primary tw:p-6 tw:text-primary-foreground">
        <div className="tw:flex tw:items-center tw:justify-between"><h2 className="tw:m-0 tw:text-base tw:font-semibold tw:text-primary-foreground!">Sample call</h2><span className="tw:text-sm tw:tabular-nums tw:opacity-80">0:24</span></div>
        <div aria-hidden="true" className="tw:flex tw:h-16 tw:items-center tw:gap-1">{SHORT.map((v, i) => <span key={i} className={`tw:flex-1 tw:rounded-full ${i < 15 ? "tw:bg-[var(--zella-live)]" : "tw:bg-primary-foreground/35"}`} style={{ height: `${Math.max(10, v)}%` }} />)}</div>
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-4 tw:p-0">{SAID.map(([w, t], i) => <li key={i} className={`tw:text-sm tw:leading-relaxed ${i > 2 ? "tw:opacity-65" : ""}`}><span className="tw:block tw:text-xs tw:opacity-80">{w}</span>{t}</li>)}</ol>
        <div className="tw:flex tw:gap-2 tw:[&>*]:flex-1"><Button variant="outline" className={`${H} tw:border-0! tw:bg-primary-foreground! tw:text-primary!`}><Icon name="pause" size="sm" />Pause</Button><Button className={`${H} tw:bg-primary-foreground/15! tw:shadow-none!`}><Icon name="call" size="sm" />Test call</Button></div>
      </aside>
    </div>
  </Shell>
);
export const SIVA_LOOKS = { "siva-look-a": LookA, "siva-look-b": LookB, "siva-look-c": LookC };
