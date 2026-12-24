// Mock-up only (24 Dec 2026): the Calendar, one page for every industry ("ohk so now comes the claender"). From the kit's Event calendar
// blocks (day, week, month and agenda). The week on top with how full each day is; then the day by person (salon, plumber) or by table
// (restaurant); open times to book with one press. A booking Siva made and a time busy in the business's own Google calendar are marked.
// /dev/mockups/calendar-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground", H = "tw:h-11", ROW = 88;   // an hour: a half hour is a 44px target
const initials = (n) => n.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const TINT = { brand: "tw:bg-[var(--zella-primary-soft)]", info: "tw:bg-[var(--zella-info-bg)]", success: "tw:bg-[var(--zella-success-bg)]", warning: "tw:bg-[var(--zella-warning-bg)]" };
// how a booking looks by its state: a tint and the bar on its left edge
const LOOK = {
  confirmed: [TINT.info, "tw:border-l-[var(--zella-info)]", "Confirmed"], arrived: [TINT.success, "tw:border-l-[var(--zella-success)]", "Arrived"],
  done: ["tw:bg-secondary", "tw:border-l-[var(--zella-border-strong)]", "Completed"], request: [TINT.warning, "tw:border-l-[var(--zella-warning)]", "Requested"],
};
const TONE = { confirmed: "info", arrived: "success", done: "neutral", request: "warning" };
const STRIPES = { backgroundImage: "repeating-linear-gradient(135deg, var(--zella-border) 0 1px, transparent 1px 9px)" };
const clock = (h) => { const m = Math.round((h % 1) * 60), n = Math.floor(h); return `${((n + 11) % 12) + 1}:${String(m).padStart(2, "0")} ${n < 12 ? "AM" : "PM"}`; };
const hour = (h) => `${((h + 11) % 12) + 1} ${h < 12 ? "AM" : "PM"}`;

// at, hours, kind, who, what, more, by Siva
const B = (at, len, kind, who, what, o = {}) => ({ at, len, kind, who, what, ...o });
const SALON = {
  biz: { name: "Example Salon", customers: "Clients", group: "Salon", items: [{ id: "cards", label: "Client cards", icon: "palette" }, { id: "memberships", label: "Memberships", icon: "card_membership" }] },
  one: "appointment", many: "appointments", sum: "10 appointments, 2 open times", now: 11.4, from: 9, to: 18,
  days: [["Mon", 21, 9, 60], ["Tue", 22, 10, 82, true], ["Wed", 23, 12, 90], ["Thu", 24, 6, 95, false, "To 1 PM"], ["Fri", 25, 0, 0, false, "Closed"], ["Sat", 26, 16, 96], ["Sun", 27, 0, 0, false, "Closed"]],
  cols: [
    ["Maya Example", "Stylist, 9 AM to 6 PM", [B(9, 1.5, "done", "Ana Example", "Cut and color"), B(11, 1, "arrived", "Ben Example", "Beard trim", { ai: true }), B(12, 1, "block", "Lunch"), B(13.5, 2, "confirmed", "Cara Example", "Highlights", { note: "Chair 2" }), B(16, 1, "open")]],
    ["Theo Example", "Stylist, 9 AM to 6 PM", [B(9.5, 1, "done", "Dan Example", "Haircut"), B(11, 1.5, "confirmed", "Eva Example", "Blow dry", { ai: true }), B(13, 1, "google", "Busy in Google"), B(14, 1, "request", "Kim Example", "Haircut", { ai: true }), B(15.5, 1.5, "confirmed", "Leo Example", "Color correction")]],
    ["Ivy Example", "Stylist, 11 AM to 6 PM", [B(9, 2, "off", "Starts at 11 AM"), B(11.5, 1, "open"), B(12.5, 1.5, "confirmed", "Mia Example", "Bridal trial", { note: "Room 1" }), B(14.5, 1, "confirmed", "Sam Example", "Haircut", { ai: true }), B(16, 1, "request", "Zoe Example", "Manicure")]],
  ],
};
const PLUMBER = {
  biz: { name: "Example Plumbing", customers: "Customers", group: "Field work", items: [{ id: "jobs", label: "Jobs", icon: "handyman" }, { id: "quotes", label: "Quotes", icon: "request_quote" }] },
  one: "service call", many: "service calls", sum: "8 service calls, 2 open times", now: 11.4, from: 8, to: 17,
  days: [["Mon", 21, 7, 70], ["Tue", 22, 8, 84, true], ["Wed", 23, 8, 78], ["Thu", 24, 3, 40, false, "Closes at noon"], ["Fri", 25, 0, 0, false, "Closed"], ["Sat", 26, 2, 25, false, "Emergencies only"], ["Sun", 27, 0, 0, false, "Closed"]],
  cols: [
    ["Sam Example", "Technician, 8 AM to 5 PM", [B(8, 2, "done", "Ana Example", "Water heater repair", { place: "100 Example Street" }), B(10.5, 2, "arrived", "Ben Example", "Drain cleaning", { place: "22 Sample Avenue" }), B(13, 0.5, "block", "Lunch"), B(14, 2.5, "confirmed", "Cara Example", "Pipe replacement", { place: "7 Test Lane" })]],
    ["Pat Example", "Technician, 8 AM to 5 PM", [B(8.5, 1.5, "done", "Dan Example", "Leak inspection", { place: "48 Example Road" }), B(11, 1.5, "confirmed", "Eva Example", "Toilet repair", { place: "310 Sample Street", ai: true }), B(13, 2, "open"), B(15, 1.5, "request", "Leo Example", "Water heater quote", { place: "9 Test Court", ai: true })]],
    ["Lee Example", "Technician, on call tonight", [B(8, 1, "google", "Busy in Google"), B(9, 3, "arrived", "Mia Example", "Bathroom installation", { place: "15 Example Drive" }), B(12.5, 1, "open"), B(14, 1.5, "confirmed", "Zoe Example", "Garbage disposal", { place: "61 Sample Way", ai: true })]],
  ],
};
const DINER = {
  biz: { name: "Example Bistro", customers: "Guests", group: "Restaurant", items: [{ id: "tables", label: "Tables", icon: "table_restaurant" }, { id: "events", label: "Events", icon: "celebration" }] },
  one: "reservation", many: "reservations", sum: "9 reservations, 35 guests", now: 18.4, from: 17, to: 23,
  days: [["Mon", 21, 0, 0, false, "Closed"], ["Tue", 22, 9, 62, true], ["Wed", 23, 18, 92], ["Thu", 24, 22, 100], ["Fri", 25, 0, 0, false, "Closed"], ["Sat", 26, 20, 96], ["Sun", 27, 11, 60]],
  load: [["5 PM", 6], ["6 PM", 19], ["7 PM", 25], ["8 PM", 24], ["9 PM", 8], ["10 PM", 0]], seats: 30,
  areas: [["Window", [["Table 1", 2, [B(17, 1.5, "arrived", "Ana Example", "2 guests"), B(19, 1.5, "confirmed", "Ben Example", "2 guests", { ai: true })]], ["Table 2", 2, [B(18.5, 1.5, "confirmed", "Cara Example", "2 guests"), B(20.5, 1.5, "open")]], ["Table 3", 4, [B(17.5, 1.5, "arrived", "Dan Example", "4 guests"), B(19.5, 2, "confirmed", "Eva Example", "4 guests, birthday", { ai: true })]]]],
    ["Main room", [["Table 4", 4, [B(18, 1.5, "arrived", "Leo Example", "3 guests", { ai: true }), B(20, 1.5, "confirmed", "Mia Example", "4 guests")]], ["Table 5", 6, [B(19, 2, "confirmed", "Sam Example", "6 guests, high chair")]], ["Table 6", 8, [B(17, 1, "block", "Setup"), B(18.5, 2.5, "request", "Zoe Example", "8 guests", { ai: true })]]]],
    ["Patio", [["Table 7", 4, [B(17, 6, "off", "Closed")]]]]],
};

const Mark = () => <span className="tw:inline-flex tw:shrink-0 tw:items-center" title="Booked by Siva"><Icon name="record_voice_over" size="sm" /><span className="tw:sr-only">Booked by Siva</span></span>;
function Head({ d, view = "day", title }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-x-4 tw:gap-y-3">
      <div className="tw:max-sm:flex-1"><h1 className="tw:m-0 tw:text-2xl tw:font-bold">{title ?? "Tuesday, December 22"}</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{view === "day" ? d.sum : view === "week" ? "13 appointments with Maya" : `${Object.values(COUNTS).reduce((a, n) => a + n, 0)} appointments this month`}</p></div>
      <Button size="icon" className="tw:size-11 tw:sm:hidden" aria-label={`New ${d.one}`}><Icon name="add" size="sm" /></Button>
      <div className="tw:flex tw:items-center tw:gap-2 tw:max-sm:w-full tw:max-sm:justify-between">
        <div className="tw:flex tw:items-center"><Button variant="ghost" size="icon" aria-label="Previous"><Icon name="chevron_left" size="sm" /></Button><Button variant="outline" className={H}>Today</Button><Button variant="ghost" size="icon" aria-label="Next"><Icon name="chevron_right" size="sm" /></Button></div>
        <Button variant="outline" aria-haspopup="menu" className={`${H} tw:sm:hidden`}>{view[0].toUpperCase() + view.slice(1)}<Icon name="expand_more" size="sm" /></Button>
        <Button variant="outline" size="icon" aria-label="More" className="tw:size-11 tw:sm:hidden"><Icon name="more_horiz" size="sm" /></Button>
        <Tabs defaultValue={view} className="tw:max-sm:hidden"><TabsList aria-label="View" className="tw:h-11!">{["Day", "Week", "Month", "List"].map((v) => <TabsTrigger key={v} value={v.toLowerCase()} className="tw:min-h-9 tw:px-3">{v}</TabsTrigger>)}</TabsList></Tabs>
        <Button variant="outline" className={`${H} tw:max-sm:hidden`}><Icon name="block" size="sm" />Block time</Button>
        <Button className={`${H} tw:max-sm:hidden`}><Icon name="add" size="sm" />New {d.one}</Button>
      </div>
    </div>
  );
}

// the week: how full each day is, and the way to another day
const Week = ({ d }) => (
  <div role="group" aria-label="Choose a day" className="tw:-mx-1 tw:flex tw:gap-2 tw:overflow-x-auto tw:px-1 tw:py-1">
    {d.days.map(([n, date, count, full, on, said]) => (
      <button key={n} type="button" aria-pressed={Boolean(on)} className={`tw:flex tw:min-w-24 tw:flex-1 tw:cursor-pointer tw:flex-col tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border-0 tw:p-3 tw:text-left ${on ? "tw:bg-primary tw:text-primary-foreground" : "tw:bg-card tw:text-foreground tw:shadow-sm"}`}>
        <span className="tw:flex tw:items-baseline tw:justify-between"><span className="tw:text-sm">{n}</span><span className="tw:text-lg tw:font-bold tw:tabular-nums">{date}</span></span>
        <span aria-hidden="true" className={`tw:block tw:h-1.5 tw:overflow-hidden tw:rounded-full ${on ? "tw:bg-primary-foreground/25" : "tw:bg-secondary"}`}><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${full}%` }} /></span>
        <span className={`tw:text-xs ${on ? "" : "tw:text-muted-foreground"}`}>{count ? `${count} booked` : said}{count && said ? <span className="tw:max-sm:hidden">{`, ${said[0].toLowerCase()}${said.slice(1)}`}</span> : null}</span>
      </button>))}
  </div>
);
const Waiting = ({ d, wait, who }) => (
  <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:sm:gap-3">
    <Button variant="secondary" className={`${H} ${TINT.warning}`}><Icon name="pending_actions" size="sm" className="tw:max-sm:hidden" />{d === SALON ? "2 requests" : "1 request"} to approve</Button>
    {wait && <Button variant="secondary" className={H}><Icon name="hourglass_top" size="sm" className="tw:max-sm:hidden" />{wait}</Button>}
    {who && <Button variant="outline" className={H} aria-haspopup="menu"><Icon name="badge" size="sm" />{who}<Icon name="expand_more" size="sm" /></Button>}
    <Button variant="ghost" className={`${H} tw:max-sm:hidden`}><Icon name="filter_list" size="sm" />Filters</Button>
    <ul aria-label="Colors" className="tw:m-0 tw:ms-auto tw:flex tw:max-sm:hidden tw:list-none tw:flex-wrap tw:gap-x-4 tw:gap-y-1 tw:p-0 tw:text-xs tw:text-muted-foreground">
      {[["tw:bg-[var(--zella-info)]", "Confirmed"], ["tw:bg-[var(--zella-success)]", d === DINER ? "Seated" : d === PLUMBER ? "On site" : "Arrived"], ["tw:bg-[var(--zella-warning)]", "Requested"], ["tw:bg-[var(--zella-border-strong)]", "Completed"]].filter(([, l]) => d !== DINER || l !== "Completed").map(([c, l]) => <li key={l} className="tw:flex tw:items-center tw:gap-1.5"><span aria-hidden="true" className={`tw:size-2 tw:rounded-full ${c}`} />{l}</li>)}
      <li className="tw:flex tw:items-center tw:gap-1"><Icon name="record_voice_over" size="sm" />Booked by Siva</li>
    </ul>
  </div>
);

// one box on the board. side: tables run left to right, people top to bottom
function Slot({ b, from, side, tight }) {
  const at = side ? { left: `calc(${((b.at - from) / side) * 100}% + 2px)`, width: `calc(${(b.len / side) * 100}% - 4px)`, top: 6, bottom: 6 } : { top: (b.at - from) * ROW + 2, height: b.len * ROW - 4, left: 4, right: 4 };
  const box = "tw:absolute tw:z-10 tw:overflow-hidden tw:rounded-[var(--zella-radius-control)] tw:px-2.5 tw:py-1.5 tw:text-left tw:text-foreground", when = `${clock(b.at)} to ${clock(b.at + b.len)}`;
  if (["block", "off", "google"].includes(b.kind)) return <div className={`${box} tw:flex tw:items-start tw:gap-1.5 tw:bg-[var(--zella-alt)] tw:text-xs tw:text-muted-foreground`} style={{ ...at, ...STRIPES }}><span className="tw:flex tw:items-center tw:gap-1 tw:rounded tw:bg-card tw:px-1.5 tw:py-0.5">{b.kind === "google" && <Icon name="event_busy" size="sm" />}{b.who}</span></div>;
  if (b.kind === "open") return <button type="button" className={`${box} tw:flex tw:cursor-pointer tw:items-center tw:justify-center tw:gap-1.5 tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-card tw:text-sm tw:font-medium`} style={at}><Icon name="add" size="sm" />Open {clock(b.at)}</button>;
  const [fill, edge] = LOOK[b.kind];
  return (
    <button type="button" aria-label={`${b.who}, ${b.what}, ${when}, ${LOOK[b.kind][2]}`} className={`${box} tw:flex tw:cursor-pointer tw:flex-col tw:items-stretch tw:justify-start tw:border-0 tw:border-l-4 ${fill} ${edge}`} style={at}>
      <span className="tw:flex tw:items-start tw:justify-between tw:gap-1"><span className="tw:truncate tw:text-sm tw:font-semibold">{b.who}</span>{b.ai && <Mark />}</span>
      <span className="tw:truncate tw:text-xs">{b.what}{b.note ? `, ${b.note}` : ""}</span>
      {!side && b.len >= 1 && !tight && <span className="tw:truncate tw:text-xs tw:text-[var(--zella-text-2)]">{when}</span>}
      {b.place && b.len >= 1.5 && <span className="tw:flex tw:items-center tw:gap-1 tw:truncate tw:pt-1 tw:text-xs"><Icon name="location_on" size="sm" />{b.place}</span>}
    </button>
  );
}
function People({ d }) {
  const n = d.to - d.from, grid = { gridTemplateColumns: `64px repeat(${d.cols.length}, minmax(200px, 1fr))` };
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0">
      <div className="tw:grid tw:border-b tw:border-border" style={grid}><span />{d.cols.map(([name, sub]) => <div key={name} className="tw:flex tw:items-center tw:gap-3 tw:border-l tw:border-border tw:p-3"><Avatar className="tw:size-10" aria-hidden="true"><AvatarFallback className={TINT.brand}>{initials(name)}</AvatarFallback></Avatar><div className="tw:min-w-0"><h2 className="tw:m-0 tw:text-sm tw:font-semibold">{name}</h2><p className={`tw:m-0 tw:truncate ${SMALL}`}>{sub}</p></div></div>)}</div>
      <div className="tw:relative tw:grid" style={{ ...grid, height: n * ROW }}>
        <div className="tw:relative">{Array.from({ length: n }, (_, i) => <span key={i} className={`tw:absolute tw:right-2 tw:tabular-nums ${SMALL}`} style={{ top: i * ROW + 4 }}>{hour(d.from + i)}</span>)}</div>
        {d.cols.map(([name, , rows]) => <div key={name} className="tw:relative tw:border-l tw:border-border" style={{ backgroundImage: "linear-gradient(var(--zella-border) 1px, transparent 1px)", backgroundSize: `100% ${ROW}px` }}>{rows.map((b) => <Slot key={b.at} b={b} from={d.from} />)}</div>)}
        <div className="tw:pointer-events-none tw:absolute tw:inset-x-0 tw:z-0 tw:flex tw:items-center" style={{ top: (d.now - d.from) * ROW - 10 }}><span className="tw:w-16 tw:rounded-full tw:bg-primary tw:px-1.5 tw:py-0.5 tw:text-center tw:text-[11px] tw:font-semibold tw:text-primary-foreground tw:tabular-nums">{clock(d.now)}</span><span className="tw:h-0.5 tw:flex-1 tw:bg-[var(--zella-live)]" /></div>
      </div>
    </Card>
  );
}
function Tables({ d }) {
  const n = d.to - d.from, grid = { gridTemplateColumns: "120px 1fr" };
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0"><div className="tw:min-w-[920px]">
      <div className="tw:grid tw:border-b tw:border-border" style={grid}><span className={`tw:self-end tw:p-3 ${SMALL}`}>Guests, of {d.seats} seats</span>
        <div className="tw:grid tw:grid-cols-6">{d.load.map(([l, g]) => <div key={l} className="tw:border-l tw:border-border tw:p-3"><span className="tw:flex tw:justify-between tw:text-sm"><span className="tw:font-medium">{l}</span><span className="tw:tabular-nums">{g}</span></span><span aria-hidden="true" className="tw:mt-2 tw:block tw:h-1.5 tw:rounded-full tw:bg-secondary"><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${(g / d.seats) * 100}%` }} /></span></div>)}</div></div>
      <div className="tw:relative">
        {d.areas.map(([area, tables]) => <section key={area} aria-label={area}><h2 className="tw:m-0 tw:bg-secondary/60 tw:px-3 tw:py-1.5 tw:text-xs tw:font-semibold">{area}</h2>
          {tables.map(([t, seats, rows]) => <div key={t} className="tw:grid tw:border-b tw:border-border tw:last:border-0" style={grid}><div className="tw:p-3"><p className="tw:m-0 tw:text-sm tw:font-semibold">{t}</p><p className={`tw:m-0 ${SMALL}`}>{seats} seats</p></div>
            <div className="tw:relative tw:h-[72px]" style={{ backgroundImage: "linear-gradient(90deg, var(--zella-border) 1px, transparent 1px)", backgroundSize: `${100 / n}% 100%` }}>{rows.map((b) => <Slot key={b.at} b={b} from={d.from} side={n} />)}</div></div>)}</section>)}
        <div className="tw:pointer-events-none tw:absolute tw:inset-y-0 tw:right-0 tw:left-[120px] tw:z-0"><span className="tw:absolute tw:inset-y-0 tw:w-0.5 tw:bg-[var(--zella-live)]" style={{ left: `${((d.now - d.from) / n) * 100}%` }} /></div>
      </div></div></Card>
  );
}

// ---------- Week, month and the phone's day ----------
const W = [[["Gia", 9, 1.5, "done"], ["Hal", 13, 1, "done"]], [["Ana", 9, 1.5, "done"], ["Ben", 11, 1, "arrived"], ["Cara", 13.5, 2, "confirmed"]], [["Dan", 10, 1, "confirmed"], ["Eva", 12, 1.5, "confirmed"], ["Leo", 15, 2, "confirmed"]], [["Mia", 9.5, 2, "confirmed"]], [], [["Sam", 9, 1.5, "confirmed"], ["Zoe", 11, 2, "confirmed"], ["Ivy", 14, 1, "confirmed"], ["Max", 15.5, 1.5, "confirmed"]], []];
function WeekBoard({ d }) {
  const what = { Gia: "Color", Hal: "Haircut", Ana: "Cut and color", Ben: "Beard trim", Cara: "Highlights", Kim: "Haircut", Dan: "Haircut", Eva: "Blow dry", Leo: "Color", Mia: "Bridal trial", Sam: "Haircut", Zoe: "Highlights", Ivy: "Manicure", Max: "Haircut" };
  const shut = { 3: [13, 5, "Closed from 1 PM"], 4: [9, 9, "Closed"], 6: [9, 9, "Closed"] };
  const cols = d.days.map(([n, date, count], i) => [`${n} ${date}`, count ? `${W[i].length} booked` : "Closed", [...W[i].map(([w, at, len, kind]) => B(at, len, kind, `${w} Example`, what[w], { ai: ["Ben", "Eva", "Zoe"].includes(w) })), ...(shut[i] ? [B(shut[i][0], shut[i][1], "off", shut[i][2])] : [])]]);
  const n = 9, grid = { gridTemplateColumns: "64px repeat(7, minmax(130px, 1fr))" };
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0">
      <div className="tw:grid tw:border-b tw:border-border" style={grid}><span />{cols.map(([h, sub], i) => <div key={h} className={`tw:border-l tw:border-border tw:p-3 ${i === 1 ? TINT.brand : ""}`}><h2 className="tw:m-0 tw:text-sm tw:font-semibold">{h}</h2><p className={`tw:m-0 ${SMALL}`}>{sub}</p></div>)}</div>
      <div className="tw:grid" style={{ ...grid, height: n * ROW }}><div className="tw:relative">{Array.from({ length: n }, (_, i) => <span key={i} className={`tw:absolute tw:right-2 ${SMALL}`} style={{ top: i * ROW + 4 }}>{hour(9 + i)}</span>)}</div>
        {cols.map(([h, , rows]) => <div key={h} className="tw:relative tw:border-l tw:border-border" style={{ backgroundImage: "linear-gradient(var(--zella-border) 1px, transparent 1px)", backgroundSize: `100% ${ROW}px` }}>{rows.map((b) => <Slot key={b.at} b={b} from={9} tight />)}</div>)}</div>
    </Card>
  );
}
const COUNTS = { 1: 11, 2: 9, 3: 12, 4: 14, 5: 15, 7: 8, 8: 10, 9: 11, 10: 13, 11: 15, 12: 16, 14: 9, 15: 10, 16: 9, 17: 12, 18: 13, 19: 15, 21: 9, 22: 10, 23: 12, 24: 6, 26: 16, 28: 7, 29: 8, 30: 9, 31: 4 };
const Month = () => (
  <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0"><div className="tw:grid tw:min-w-[700px] tw:grid-cols-7">
    {["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map((x) => <span key={x} className="tw:border-b tw:border-border tw:p-3 tw:text-xs tw:font-semibold tw:text-muted-foreground">{x}</span>)}
    {Array.from({ length: 35 }, (_, i) => { const day = i - 1, on = day >= 1 && day <= 31, n = COUNTS[day], today = day === 22; return (
      <button key={i} type="button" disabled={!on} className={`tw:flex tw:min-h-28 tw:flex-col tw:items-stretch tw:gap-2 tw:border-0 tw:border-r tw:border-b tw:border-border tw:p-3 tw:text-left ${today ? TINT.brand : "tw:bg-transparent"} tw:enabled:cursor-pointer`}>
        <span className="tw:text-sm tw:font-semibold tw:text-foreground tw:tabular-nums">{on ? day : ""}</span>
        {n ? <><span className="tw:text-xs tw:text-foreground">{n} booked</span><span aria-hidden="true" className="tw:block tw:h-1.5 tw:rounded-full tw:bg-secondary"><span className="tw:block tw:h-full tw:rounded-full tw:bg-[var(--zella-live)]" style={{ width: `${n * 6}%` }} /></span>{day > 22 && n < 15 && <span className={SMALL}>{Math.max(1, Math.round((16 - n) / 2))} open</span>}</> : on ? <span className={SMALL}>Closed</span> : null}
        {day === 25 && <span className={SMALL}>Christmas Day</span>}
      </button>); })}
  </div></Card>
);
// a phone shows the day as a list, person by person at the same hour
const PhoneDay = ({ d }) => { const cols = d.cols ?? d.areas.flatMap(([, t]) => t), rows = cols.flatMap(([who, , list]) => list.filter((b) => !["off", "block"].includes(b.kind)).map((b) => ({ ...b, who2: d.areas ? who : who.split(" ")[0] }))).filter((b) => b.at + b.len > d.now).sort((a, b) => a.at - b.at);
  return <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{rows.map((b, i) => <li key={`${b.at}${b.who2}`} className="tw:grid tw:grid-cols-[64px_1fr] tw:gap-2"><span className={`tw:pt-3 tw:tabular-nums ${SMALL}`}>{rows[i - 1]?.at === b.at ? "" : clock(b.at)}</span>
    {b.kind === "open" ? <Button variant="outline" className="tw:h-14 tw:border-dashed"><Icon name="add" size="sm" />Open{d.areas ? "," : " with"} {b.who2}</Button>
      : b.kind === "google" ? <span className="tw:flex tw:min-h-14 tw:items-center tw:gap-2 tw:rounded-[var(--zella-radius-control)] tw:bg-secondary tw:px-3 tw:text-sm tw:text-muted-foreground"><Icon name="event_busy" size="sm" />{b.who2}: busy in Google</span>
      : <button type="button" className={`tw:flex tw:min-h-14 tw:flex-col tw:justify-center tw:rounded-[var(--zella-radius-control)] tw:border-0 tw:border-l-4 tw:px-3 tw:py-2 tw:text-left tw:text-foreground ${LOOK[b.kind][0]} ${LOOK[b.kind][1]}`}><span className="tw:flex tw:justify-between tw:text-sm tw:font-semibold">{b.who}{b.ai && <Mark />}</span><span className="tw:text-xs">{b.what}, {b.who2}, {(d.areas && b.kind === "arrived" ? "seated" : LOOK[b.kind][2].toLowerCase())}</span></button>}</li>)}</ol>; };

// ---------- The panel that slides in ----------
const Panel = ({ title, sub, children, foot }) => <Sheet defaultOpen><SheetContent aria-describedby={undefined} className="zv tw:w-full tw:gap-0 tw:overflow-y-auto tw:p-0 tw:sm:max-w-md"><SheetHeader className="tw:gap-1 tw:p-6 tw:pb-4"><SheetTitle className="tw:text-xl">{title}</SheetTitle><SheetDescription>{sub}</SheetDescription></SheetHeader><div className="tw:flex tw:flex-1 tw:flex-col tw:gap-5 tw:px-6 tw:pb-6">{children}</div>{foot && <div className="tw:sticky tw:bottom-0 tw:flex tw:gap-2 tw:border-t tw:border-border tw:bg-popover tw:p-4">{foot}</div>}</SheetContent></Sheet>;
const Fact = ({ icon, label, children }) => <div className="tw:flex tw:gap-3"><Icon name={icon} size="sm" /><div><p className={`tw:m-0 ${SMALL}`}>{label}</p><p className="tw:m-0 tw:text-sm tw:font-medium">{children}</p></div></div>;
const Booking = () => (
  <Panel title="Eva Example" sub="Blow dry, Tuesday, December 22, 11:00 AM to 12:30 PM" foot={<><Button className={`${H} tw:flex-1`}><Icon name="how_to_reg" size="sm" />Mark as arrived</Button><Button variant="outline" className={H}>Reschedule</Button></>}>
    <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={TONE.confirmed}>Confirmed</StatusBadge><StatusBadge>Booked by Siva</StatusBadge><StatusBadge tone="success">In Google Calendar</StatusBadge></div>
    <div className="tw:grid tw:grid-cols-3 tw:gap-2">{[["call", "Call"], ["sms", "Message"], ["person", "Profile"]].map(([i, l]) => <Button key={l} variant="outline" className={H}><Icon name={i} size="sm" />{l}</Button>)}</div>
    <div className="tw:grid tw:grid-cols-2 tw:gap-4"><Fact icon="content_cut" label="Service">Blow dry, $65</Fact><Fact icon="badge" label="Stylist">Theo</Fact><Fact icon="chair" label="Chair">Chair 3</Fact><Fact icon="repeat" label="Repeats">Every 2 weeks</Fact></div>
    <Fact icon="sticky_note_2" label="Notes">Prefers a quiet appointment.</Fact>
    <div className="tw:flex tw:flex-col tw:gap-3 tw:border-t tw:border-border tw:pt-4"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">History</h3>{[["call", "Booked on a call with Siva", "December 18, 2:05 PM", "Open call"], ["sms", "Reminder text sent", "Yesterday, 11:00 AM"], ["check_circle", "Confirmed by text", "Yesterday, 11:12 AM"]].map(([i, t, at, go]) => <div key={t} className="tw:flex tw:items-center tw:gap-3"><Icon name={i} size="sm" /><div className="tw:flex-1"><p className="tw:m-0 tw:text-sm">{t}</p><p className={`tw:m-0 ${SMALL}`}>{at}</p></div>{go && <Button variant="ghost">{go}</Button>}</div>)}</div>
    <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:border-border tw:pt-4"><Button variant="ghost" className={H}>Mark as no show</Button><Button variant="ghost" className={`${H} tw:text-[var(--zella-danger)]`}>Cancel appointment</Button></div>
  </Panel>
);
const Requests = () => (
  <Panel title="Requests and waitlist" sub="Approve a request, or offer an open time">
    <section aria-label="Requests" className="tw:flex tw:flex-col tw:gap-3"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Requests (2)</h3>
      {[["Kim Example", "Haircut with Theo", "Today, 2:00 PM", "Asked on a call with Siva", "This time is open"], ["Zoe Example", "Manicure with Ivy", "Today, 4:00 PM", "Asked on your website", "This time is open"]].map(([w, a, b, c, ok]) => <Card key={w} className="tw:gap-3 tw:p-4"><div><p className="tw:m-0 tw:text-sm tw:font-semibold">{w}</p><p className="tw:m-0 tw:text-sm">{a}, {b}</p><p className={`tw:m-0 ${SMALL}`}>{c}</p></div><StatusBadge tone="success" className="tw:self-start">{ok}</StatusBadge><div className="tw:flex tw:flex-wrap tw:gap-2"><Button className={H}>Approve</Button><Button variant="outline" className={H}>Suggest a time</Button><Button variant="ghost" className={H}>Decline</Button></div></Card>)}</section>
    <section aria-label="Waitlist" className="tw:flex tw:flex-col tw:gap-3"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Waitlist (3)</h3>
      {[["Max Example", "Haircut, any stylist, this week", "Fits today at 4:00 PM", true], ["Amy Example", "Color with Maya, Saturday", "No open time yet"], ["Jon Example", "Beard trim, mornings", "No open time yet"]].map(([w, a, s, on]) => <div key={w} className="tw:flex tw:items-center tw:gap-3"><Avatar aria-hidden="true"><AvatarFallback>{initials(w)}</AvatarFallback></Avatar><div className="tw:min-w-0 tw:flex-1"><p className="tw:m-0 tw:text-sm tw:font-medium">{w}</p><p className={`tw:m-0 ${SMALL}`}>{a}</p><p className="tw:m-0 tw:text-xs">{s}</p></div>{on && <Button variant="outline" className={H}>Offer time</Button>}</div>)}</section>
  </Panel>
);
const Pick = ({ id, label, options }) => <div className="tw:flex tw:flex-col tw:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor={id}>{label}</Label><NativeSelect id={id} className="tw:h-11 tw:w-full">{options.map((o) => <NativeSelectOption key={o}>{o}</NativeSelectOption>)}</NativeSelect></div>;
const NewOne = () => (
  <Panel title="New appointment" sub="Only open times are shown" foot={<><Button className={`${H} tw:flex-1`}>Book for 4:00 PM</Button><Button variant="outline" className={H}>Cancel</Button></>}>
    <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="n-who">Client</Label><Input id="n-who" defaultValue="Ana Example" className={H} /><p className={`tw:m-0 ${SMALL}`}>Last appointment November 19, cut and color with Maya</p></div>
    <Pick id="n-what" label="Service" options={["Haircut, 1 hour, $55"]} />
    <div className="tw:grid tw:grid-cols-2 tw:gap-3"><Pick id="n-by" label="Stylist" options={["Any stylist"]} /><Pick id="n-day" label="Day" options={["Today, Dec 22"]} /></div>
    <fieldset className="tw:m-0 tw:flex tw:flex-col tw:gap-2 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:pb-2 tw:text-sm tw:font-medium">Open times</legend><div className="tw:grid tw:grid-cols-3 tw:gap-2">{["11:30 AM", "4:00 PM", "4:30 PM", "5:00 PM"].map((t) => <Button key={t} variant={t === "4:00 PM" ? "default" : "outline"} aria-pressed={t === "4:00 PM"} className={H}>{t}</Button>)}<Button variant="ghost" className={H}>Another day</Button></div></fieldset>
    <Pick id="n-again" label="Repeat" options={["Does not repeat", "Every week", "Every 2 weeks", "Every month"]} />
    <Label className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:font-normal"><Checkbox defaultChecked />Send a confirmation text</Label>
  </Panel>
);

const day = (d, wait, panel) => () => <Shell current="calendar" biz={d.biz}><Head d={d} /><Week d={d} /><Waiting d={d} wait={wait} /><div className="tw:max-md:hidden">{d.areas ? <Tables d={d} /> : <People d={d} />}</div><div className="tw:md:hidden"><PhoneDay d={d} /></div>{panel}</Shell>;
export const CALENDAR_FULL = {
  "calendar-salon": day(SALON, "3 on the waitlist"),
  "calendar-plumber": day(PLUMBER),
  "calendar-restaurant": day(DINER, "4 on the waitlist"),
  "calendar-week": () => <Shell current="calendar" biz={SALON.biz}><Head d={SALON} view="week" title="December 21 to 27" /><Waiting d={SALON} wait="3 on the waitlist" who="Maya Example" /><WeekBoard d={SALON} /></Shell>,
  "calendar-month": () => <Shell current="calendar" biz={SALON.biz}><Head d={SALON} view="month" title="December 2026" /><Month /></Shell>,
  "calendar-booking": day(SALON, "3 on the waitlist", <Booking />),
  "calendar-requests": day(SALON, "3 on the waitlist", <Requests />),
  "calendar-new": day(SALON, "3 on the waitlist", <NewOne />),
};
