// Mock-up only (24 Dec 2026): Clients and Leads on one page, and one person as a full page, after the owner approved the list of what should
// be there ("Draw Clients"). Its own look (D-370's rule: no page reuses another's layout), from the kit's Users, CRM, User profile and Order
// detail pages: groups worth looking after on top, people as cards with their visits of the last 12 months, leads along a path, and a person's
// page with a cover, their figures and one story. Salon words here; each industry has its own (patients, guests, members).
// /dev/mockups/clients-*. Made-up data only; nothing reads or writes the server.
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "@/lib/format.js";
import { RECEPTIONIST } from "../receptionistName.js";
import { Shell } from "./KitCrmCommonBase.jsx";

const SMALL = "tw:text-xs tw:text-muted-foreground", H = "tw:h-11";
const initials = (name) => name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase();
const TINT = { danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]", warning: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", info: "tw:bg-[var(--zella-info-bg)] tw:text-[var(--zella-info)]", success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", brand: "tw:bg-[var(--zella-primary-soft)] tw:text-foreground" };

// name, tint, words under the name, visits by month (12), next visit, who they see, tag
const PEOPLE = [
  ["Ana Example", "brand", "Comes about every 5 weeks", "101101101011", ["Thu, 10:00 AM", "success"], "Maya", ["Regular"]],
  ["Ben Example", "warning", "Unhappy about Saturday, needs a call", "010010010011", ["Nothing booked", "neutral"], "Theo", ["Needs a call"]],
  ["Cara Example", "info", "Used to come every month", "111111110000", ["No visit in 4 months", "warning"], "Theo", ["Was a regular"]],
  ["Dan Example", "success", "Comes about every 3 weeks", "111111111111", ["Tomorrow, 2:00 PM", "success"], "Theo", ["Regular", "Member"]],
  ["Leo Example", "brand", "Birthday on Sunday", "000100010001", ["Mon, 11:15 AM", "success"], "Maya", ["Birthday soon"]],
  ["Mia Example", "info", "New, wants bridal hair for four", "000000000001", ["Asked for a trial", "warning"], "Nobody yet", ["New"]],
];
const GROUPS = [
  ["New this month", 14, "person_add", "info", ["Mia", "Zoe", "Sam"], "Say welcome"],
  ["Regulars", 86, "favorite", "brand", ["Ana", "Dan", "Kim"], "They bring most visits"],
  ["Not seen for a while", 23, "history", "warning", ["Cara", "Max", "Ivy"], "Used to come, then stopped"],
  ["Birthdays this week", 3, "cake", "success", ["Leo", "Amy", "Jon"], "Leo is first, on Sunday"],
];

const Face = ({ name, tint, className = "tw:size-12" }) => <Avatar className={className} aria-hidden="true"><AvatarFallback className={TINT[tint]}>{initials(name)}</AvatarFallback></Avatar>;
const Stack = ({ names }) => <span aria-hidden="true" className="tw:flex">{names.map((n) => <Avatar key={n} className="tw:-ms-2 tw:size-7 tw:border-2 tw:border-card tw:first:ms-0"><AvatarFallback className="tw:text-xs">{n[0]}E</AvatarFallback></Avatar>)}</span>;

// the visits of the last 12 months: a filled bar for a month they came
const Visits = ({ months }) => {
  const n = [...months].filter((m) => m === "1").length;
  return <span role="img" aria-label={`Came in ${n} of the last 12 months`} className="tw:grid tw:grid-cols-12 tw:gap-1">{[...months].map((m, i) => <span key={i} className={`tw:h-2.5 tw:rounded-full ${m === "1" ? "tw:bg-[var(--zella-live)]" : "tw:bg-secondary"}`} />)}</span>;
};

function Header({ tab, view }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-end tw:justify-between tw:gap-4">
      <div><h1 className="tw:m-0 tw:text-2xl tw:font-bold">{tab === "leads" ? "Leads" : "Clients"}</h1><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{tab === "leads" ? "7 people asked and aren't clients yet. Two wait for a first answer." : "412 people. 14 are new this month."}</p></div>
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
        <Tabs value={tab}><TabsList className="tw:h-11!"><TabsTrigger value="clients" className="tw:min-h-9 tw:px-3">Clients</TabsTrigger><TabsTrigger value="leads" className="tw:min-h-9 tw:gap-2 tw:px-3">Leads<Badge variant="secondary">7</Badge></TabsTrigger></TabsList></Tabs>
        {view && <Button variant="outline" size="icon" className="tw:size-11" aria-label="More: import, export, duplicates"><Icon name="more_horiz" size="sm" /></Button>}
        <Button className={H}><Icon name="person_add" size="sm" />{tab === "leads" ? "Add a lead" : "Add a client"}</Button>
      </div>
    </div>
  );
}

function Find({ view }) {
  return (
    <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
      <InputGroup className="tw:h-11 tw:min-w-60 tw:flex-1 tw:sm:max-w-sm"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search clients" placeholder="Search name, phone, email or company" /></InputGroup>
      <Button variant="outline" className={H}><Icon name="filter_list" size="sm" />Filters</Button>
      <span className="tw:ms-auto" />
      <Tabs value={view}><TabsList className="tw:h-11!"><TabsTrigger value="cards" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="grid_view" size="sm" />Cards</TabsTrigger><TabsTrigger value="list" className="tw:min-h-9 tw:gap-1 tw:px-3"><Icon name="format_list_bulleted" size="sm" />List</TabsTrigger></TabsList></Tabs>
    </div>
  );
}

function Groups() {
  return (
    <section aria-label="People to look after" className="tw:grid tw:gap-4 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
      {GROUPS.map(([name, n, icon, tint, who, why]) => (
        <button key={name} type="button" aria-label={`${name}, ${n}. Show them`} className={`tw:flex tw:cursor-pointer tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:p-4 tw:text-left ${TINT[tint]}`}>
          <span className="tw:flex tw:items-center tw:justify-between tw:gap-2"><Icon name={icon} /><Stack names={who} /></span>
          <span className="tw:flex tw:items-baseline tw:gap-2 tw:text-foreground"><span className="tw:text-2xl tw:font-bold tw:tabular-nums">{n}</span><span className="tw:font-semibold">{name}</span></span>
          <span className="tw:text-sm tw:text-foreground">{why}</span>
        </button>
      ))}
    </section>
  );
}

function Cards() {
  return (
    <ul className="tw:m-0 tw:grid tw:list-none tw:gap-4 tw:p-0 tw:sm:grid-cols-2 tw:xl:grid-cols-3">
      {PEOPLE.map(([name, tint, about, months, [next, tone], sees, tags]) => (
        <li key={name}>
          <Card className="tw:h-full tw:gap-4 tw:p-4">
            <div className="tw:flex tw:items-start tw:gap-3"><Face name={name} tint={tint} /><div className="tw:min-w-0 tw:flex-1"><h3 className="tw:m-0 tw:text-base tw:font-semibold">{name}</h3><p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{about}</p></div></div>
            <div className="tw:flex tw:flex-col tw:gap-1"><Visits months={months} /><span className={`tw:flex tw:justify-between ${SMALL}`}><span>January</span><span>December</span></span></div>
            <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={tone}>{next}</StatusBadge>{tags.map((t) => <Badge key={t} variant="outline">{t}</Badge>)}</div>
            <div className="tw:mt-auto tw:flex tw:items-center tw:gap-2 tw:border-t tw:border-border tw:pt-3"><span className={`tw:flex-1 ${SMALL}`}>{sees === "Nobody yet" ? "Nobody looks after them yet" : `Usually sees ${sees}`}</span>
              {[["call", "Call"], ["sms", "Message"], ["event", "Book"]].map(([i, l]) => <Button key={l} variant="outline" size="icon" className="tw:size-11" aria-label={`${l} ${name}`}><Icon name={i} size="sm" /></Button>)}</div>
          </Card>
        </li>
      ))}
    </ul>
  );
}

function List() {
  return (
    <Card className="tw:gap-0 tw:overflow-x-auto tw:py-0">
      <table className="tw:w-full tw:min-w-[820px] tw:text-sm">
        <thead><tr className="tw:border-b tw:border-border tw:text-left">{["Client", "Visits, last 12 months", "Next visit", "Usually sees", "Tags"].map((h) => <th key={h} scope="col" className="tw:px-4 tw:py-3 tw:text-xs tw:font-semibold tw:text-muted-foreground">{h}</th>)}</tr></thead>
        <tbody>{PEOPLE.map(([name, tint, about, months, [next, tone], sees, tags]) => (
          <tr key={name} className="tw:border-b tw:border-border tw:last:border-0">
            <td className="tw:px-4 tw:py-3"><span className="tw:flex tw:items-center tw:gap-3"><Face name={name} tint={tint} className="tw:size-9" /><span><span className="tw:block tw:font-semibold">{name}</span><span className={SMALL}>{about}</span></span></span></td>
            <td className="tw:w-52 tw:px-4"><Visits months={months} /></td><td className="tw:px-4"><StatusBadge tone={tone}>{next}</StatusBadge></td><td className="tw:px-4">{sees}</td><td className="tw:px-4"><span className="tw:flex tw:flex-wrap tw:gap-1">{tags.map((t) => <Badge key={t} variant="outline">{t}</Badge>)}</span></td>
          </tr>))}</tbody>
      </table>
    </Card>
  );
}

// ---------- Leads: the path from the first question to a booking ----------
const PATH = [
  ["New", "They asked, nobody answered yet", [["Zoe Example", "danger", "Wants highlights before New Year", "Waiting 42 minutes", "Phone call", ["call", "Call Zoe"]], ["Sam Example", "warning", "Asked for prices", "Waiting 8 minutes", "Website form", ["call", "Call Sam"]]]],
  ["Talking", "You are in touch", [["Mia Example", "info", "Bridal hair for four, in June", "Wrote 45 minutes ago", "Text", ["sms", "Message Mia"]], ["Kim Example", "info", "Color correction", "You called yesterday", "Phone call", ["sms", "Message Kim"]], ["Max Example", "info", "Gift for a friend", "You wrote Monday", "Social media", ["sms", "Message Max"]]]],
  ["Good fit", "They want it, not booked yet", [["Ivy Example", "brand", "Monthly blow dry", "Waiting for a time", "Referral", ["event", "Book Ivy"]], ["Jon Example", "brand", "Family of three", "Asked for a Saturday", "Website form", ["event", "Book Jon"]]]],
  ["Booked", "Now a client", [["Amy Example", "success", "Cut and color, Dec 29", "Booked today", "Phone call", null], ["Lia Example", "success", "Highlights, Jan 4", "Booked yesterday", "Text", null]]],
];
function Leads() {
  return (
    <>
      <Card className="tw:flex-row tw:flex-wrap tw:items-center tw:gap-x-8 tw:gap-y-4 tw:p-5">
        {[["9 minutes", "until a new lead gets a first answer", "This month, on average"], ["6 of 10", "leads became clients", "Last 30 days"], ["Phone calls", "bring the most leads", "11 of 24 this month"]].map(([big, what, when]) => <div key={big} className="tw:min-w-52 tw:flex-1"><p className="tw:m-0 tw:text-xl tw:font-bold">{big}</p><p className="tw:m-0 tw:text-sm">{what}</p><p className={`tw:m-0 ${SMALL}`}>{when}</p></div>)}
      </Card>
      <ol className="tw:m-0 tw:grid tw:list-none tw:items-start tw:gap-x-3 tw:gap-y-6 tw:p-0 tw:sm:grid-cols-2 tw:xl:grid-cols-4">
        {PATH.map(([name, what, rows], i) => (
          <li key={name} className="tw:flex tw:min-w-0 tw:flex-col tw:gap-3">
            <div className={`tw:flex tw:min-h-18 tw:items-center tw:gap-3 tw:py-3 tw:ps-8 tw:pe-6 ${i === 0 ? "tw:bg-primary tw:text-primary-foreground" : i === 3 ? TINT.success : TINT.brand}`} style={{ clipPath: `polygon(0 0, calc(100% - 16px) 0, 100% 50%, calc(100% - 16px) 100%, 0 100%${i ? ", 16px 50%" : ""})` }}>
              <span className="tw:text-2xl tw:font-bold tw:tabular-nums">{rows.length}</span><span className="tw:min-w-0"><h2 className="tw:m-0 tw:text-sm tw:font-semibold tw:text-inherit">{name}</h2><span className="tw:block tw:text-xs">{what}</span></span>
            </div>
            {rows.map(([who, tint, wants, wait, from, step]) => (
              <Card key={who} className="tw:gap-3 tw:p-4">
                <div className="tw:flex tw:items-center tw:gap-3"><Face name={who} tint={tint} className="tw:size-9" /><div className="tw:min-w-0"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">{who}</h3><p className={`tw:m-0 ${SMALL}`}>{from}</p></div></div>
                <p className="tw:m-0 tw:text-sm">{wants}</p>
                <span className="tw:self-start"><StatusBadge tone={tint === "danger" ? "danger" : tint === "warning" ? "warning" : tint === "success" ? "success" : "neutral"}>{wait}</StatusBadge></span>
                {step && <Button variant={i === 0 ? "default" : "outline"} className={`${H} tw:w-full`}><Icon name={step[0]} size="sm" />{step[1]}</Button>}
              </Card>
            ))}
          </li>
        ))}
      </ol>
      <p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground">4 leads didn't work out this month.<Button variant="outline" className={H}>See why</Button></p>
    </>
  );
}

// ---------- One person ----------
const STORY = [
  ["Today", [["sms", "info", "Ana wrote: \"10 please\"", `${RECEPTIONIST} booked Thursday at 10:00 AM with Maya`, "12:44 PM", "Open messages"]]],
  ["December 18", [["call", "info", "Call with Siva, 2 minutes", "Asked if the color can be a little warmer this time", "3:10 PM", "Listen"], ["sticky_note_2", "warning", "Maya's note", "Use 7.3 instead of 7.1. Liked the shorter bangs.", "3:30 PM"]]],
  ["November 19", [["content_cut", "brand", "Cut and color with Maya", "Came on time", "10:00 AM"], ["payments", "success", "Paid $185", "By card, with a $25 tip", "11:40 AM"]]],
];
const Box = ({ title, action, children }) => <Card className="tw:gap-3 tw:p-5"><div className="tw:flex tw:min-h-9 tw:items-center tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h2>{action && <Button variant="ghost" className={H}>{action}</Button>}</div>{children}</Card>;
function One() {
  return (
    <>
      <Button variant="ghost" className={`${H} tw:-mb-3 tw:-ms-3 tw:self-start`}><Icon name="arrow_back" size="sm" />All clients</Button>
      <Card className="tw:gap-0 tw:overflow-hidden tw:py-0">
        <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-3 tw:bg-[var(--zella-primary-soft)] tw:px-6 tw:pt-5 tw:pb-14"><p className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold"><Icon name="event" size="sm" />Next visit Thursday at 10:00 AM, cut and color with Maya</p><Button variant="outline" className={H}>Open the visit</Button></div>
        <div className="tw:flex tw:flex-wrap tw:items-end tw:gap-x-5 tw:gap-y-3 tw:px-6 tw:pb-5">
          <Avatar className="tw:-mt-10 tw:size-24 tw:border-4 tw:border-card" aria-hidden="true"><AvatarFallback className="tw:bg-primary tw:text-2xl tw:text-primary-foreground">AE</AvatarFallback></Avatar>
          <div className="tw:min-w-0 tw:flex-1 tw:basis-56 tw:pt-3"><h1 className="tw:m-0 tw:text-2xl tw:font-bold">Ana Example</h1><p className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground">Client since March 2024<Badge variant="outline">Regular</Badge><Badge variant="outline">Color</Badge></p></div>
          <div className="tw:flex tw:flex-wrap tw:gap-2"><Button className={H}><Icon name="call" size="sm" />Call</Button><Button variant="outline" className={H}><Icon name="sms" size="sm" />Message</Button><Button variant="outline" className={H}><Icon name="event" size="sm" />Book</Button><Button variant="outline" className={H}><Icon name="add_task" size="sm" />Add task</Button><Button variant="outline" size="icon" className="tw:size-11" aria-label="More: merge, export, delete"><Icon name="more_horiz" size="sm" /></Button></div>
        </div>
        <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:border-t tw:border-border tw:md:grid-cols-4">{[["24", "visits, about every 5 weeks"], ["$4,120", "paid so far"], ["$0", "owed"], ["Maya", "is who they usually see"]].map(([v, l]) => <div key={l} className="tw:flex tw:flex-col-reverse tw:px-6 tw:py-4"><dt className={SMALL}>{l}</dt><dd className="tw:m-0 tw:text-xl tw:font-bold tw:tabular-nums">{v}</dd></div>)}</dl>
      </Card>
      <div className="tw:grid tw:items-start tw:gap-4 tw:lg:grid-cols-[minmax(0,1.6fr)_minmax(0,1fr)]">
        <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-4"><Card className="tw:gap-4 tw:p-5">
          <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Ana's story</h2><div role="group" aria-label="Show" className="tw:flex tw:flex-wrap tw:gap-1">{["Everything", "Visits", "Calls", "Messages", "Money", "Notes"].map((f, i) => <Button key={f} variant={i ? "ghost" : "secondary"} aria-pressed={!i} className={`${H} tw:px-3`}>{f}</Button>)}</div></div>
          <div className="tw:flex tw:items-end tw:gap-2"><Textarea rows={1} aria-label="Add a note" placeholder="Add a note for your team" className="tw:min-h-11 tw:flex-1" /><Button variant="outline" className={H} disabled>Add</Button></div>
          {STORY.map(([day, rows]) => (
            <section key={day} aria-label={day}><h3 className="tw:m-0 tw:pb-3 tw:text-xs tw:font-semibold tw:text-muted-foreground">{day}</h3>
              {rows.map(([icon, tint, what, more, at, link], n) => (
                <div key={what} className="tw:flex tw:gap-3">
                  <span aria-hidden="true" className="tw:flex tw:flex-col tw:items-center"><span className={`tw:grid tw:size-9 tw:place-items-center tw:rounded-full ${TINT[tint]}`}><Icon name={icon} size="sm" /></span>{n < rows.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</span>
                  <div className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-wrap tw:items-start tw:gap-2 tw:pb-5"><div className="tw:min-w-0 tw:flex-1 tw:basis-48"><p className="tw:m-0 tw:text-sm tw:font-semibold">{what}</p><p className="tw:m-0 tw:text-sm">{more}</p><p className={`tw:m-0 ${SMALL}`}>{at}</p></div>{link && <Button variant="outline" className={H}>{link}</Button>}</div>
                </div>))}
            </section>
          ))}
          <Button variant="outline" className={H}>Show older</Button>
        </Card>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
          <Box title="Family and contacts" action="Add"><div className="tw:flex tw:items-center tw:gap-3"><Face name="Eva Example" tint="info" className="tw:size-9" /><p className="tw:m-0 tw:text-sm"><span className="tw:block tw:font-semibold">Eva Example, daughter</span><span className={SMALL}>Ana books for Eva</span></p></div></Box>
          <Box title="Files and photos" action="Add"><div className="tw:grid tw:grid-cols-4 tw:gap-2">{["brand", "info", "warning", "success"].map((t, i) => <span key={t} role="img" aria-label={`Photo ${i + 1}`} className={`tw:grid tw:aspect-square tw:place-items-center tw:rounded-[var(--zella-radius-md)] ${TINT[t]}`}><Icon name="image" size="sm" /></span>)}</div></Box>
          </div>
        </div>
        <div className="tw:flex tw:flex-col tw:gap-4">
          <Box title="Good to know"><p className="tw:m-0 tw:text-sm">Sensitive scalp, always do a patch test. Likes the chair by the window.</p></Box>
          <Box title="Color card" action="Open"><dl className="tw:m-0 tw:grid tw:grid-cols-[auto_1fr] tw:gap-x-4 tw:gap-y-2 tw:text-sm">{[["Formula", "7.3 with 20 volume"], ["Last patch test", "Nov 12, fine"], ["Photos", "4 pictures"]].map(([k, v]) => <div key={k} className="tw:contents"><dt className="tw:text-muted-foreground">{k}</dt><dd className="tw:m-0">{v}</dd></div>)}</dl></Box>
          <Box title="Contact" action="Edit"><ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0 tw:text-sm">{[["call", formatPhoneUs("+15555550101")], ["mail", "ana@example.com"], ["location_on", "100 Example Street"], ["cake", "April 9"]].map(([i, t]) => <li key={t} className="tw:flex tw:items-center tw:gap-3"><Icon name={i} size="sm" />{t}</li>)}</ul>
            <fieldset className="tw:m-0 tw:flex tw:flex-col tw:border-0 tw:border-t tw:border-border tw:p-0 tw:pt-2"><legend className="tw:sr-only">How we may contact Ana</legend>{[["Calls", true], ["Texts", true], ["Emails", false]].map(([l, on]) => <label key={l} className="tw:flex tw:min-h-11 tw:items-center tw:justify-between tw:text-sm">{l}{on ? "" : ", asked us to stop"}<Switch checked={on} aria-label={`${l} allowed`} /></label>)}</fieldset></Box>
        </div>
      </div>
    </>
  );
}

const screen = (body) => () => <Shell current="customers">{body}</Shell>;
export const CLIENTS_FULL = {
  "clients-home": screen(<><Header tab="clients" view /><Groups /><Find view="cards" /><Cards /></>),
  "clients-list": screen(<><Header tab="clients" view /><Groups /><Find view="list" /><List /></>),
  "clients-leads": screen(<><Header tab="leads" view /><Leads /></>),
  "clients-one": screen(<One />),
};
