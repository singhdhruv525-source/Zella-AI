// Mock-up: Create a business, Hours and services (step 6 in the rail), from the owner's shadcn UI Kit: Form Layout 1
// (titled sections, each with its own card), Switch and Select rows for the week, Item rows with a side panel (Sheet) for
// each service, Empty for none yet, Alert for every state. Two layouts to choose from: A, every part on the page; B, the
// week on the page and the rest as summary rows (like the AI receptionist step). Not part of the app: shown at
// /dev/mockups/create-hours-kit.
import { useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyTitle } from "@/components/ui/empty";
import { Field, FieldDescription, FieldGroup, FieldLabel, FieldSeparator } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";

const DAYS = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"]];
// every 15 minutes, said the US way
const TIMES = Array.from({ length: 96 }, (_, i) => {
  const h = Math.floor(i / 4), m = (i % 4) * 15;
  return [`${String(h).padStart(2, "0")}:${String(m).padStart(2, "0")}`, `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`];
});
const START = {
  mon: { open: "09:00", close: "18:00" }, tue: { open: "09:00", close: "18:00" }, wed: { open: "09:00", close: "18:00" },
  thu: { open: "09:00", close: "13:00", extra: [{ open: "14:00", close: "20:00" }] }, fri: { open: "09:00", close: "18:00" },
  sat: { open: "10:00", close: "16:00" }, sun: { closed: true },
};
const SERVICES = [
  { name: "Women's haircut", duration: "60 minutes", price: "$65", description: "Wash, cut and blow dry." },
  { name: "Men's haircut", duration: "30 minutes", price: "$35", description: "" },
  { name: "Full color", duration: "2 hours", price: "", description: "Price after a consultation." },
];
const CLOSED = [["Thursday, December 24, 2026", "Christmas Eve", "Open 9:00 AM to 2:00 PM"], ["Friday, December 25, 2026", "Christmas Day", "Closed all day"], ["Friday, January 1, 2027", "New Year's Day", "Closed all day"]];
const STATES = [["ready", "Usual"], ["problem", "A day needs times"], ["empty", "No services yet"], ["closedFail", "Closed days didn't load"], ["saving", "Saving"], ["saved", "Saved"]];

function Switcher({ value, onChange, options, label }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1.5">
      {options.map(([k, t]) => <Button key={k} size="sm" variant={value === k ? "default" : "outline"} onClick={() => onChange(k)}>{t}</Button>)}
    </div>
  );
}

function Section({ title, text, children, action }) {
  return (
    <section className="tw:grid tw:gap-4 tw:lg:grid-cols-[240px_1fr] tw:lg:gap-8">
      <div className="tw:flex tw:flex-col tw:gap-1">
        <h3 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h3>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p>
        {action}
      </div>
      <Card><CardContent className="tw:flex tw:flex-col tw:gap-5">{children}</CardContent></Card>
    </section>
  );
}

function TimeSelect({ value, label }) {
  return (
    <NativeSelect aria-label={label} defaultValue={value} className="tw:w-full tw:sm:w-[8.5rem]">
      <NativeSelectOption value="">Choose</NativeSelectOption>
      {TIMES.map(([v, t]) => <NativeSelectOption key={v} value={v}>{t}</NativeSelectOption>)}
    </NativeSelect>
  );
}

function DayRow({ day, label, h, problem }) {
  const [open, setOpen] = useState(!h.closed);
  const ranges = h.closed ? [{ open: "09:00", close: "17:00" }] : [{ open: h.open, close: h.close }, ...(h.extra ?? [])];
  return (
    <div className="tw:grid tw:grid-cols-[1fr_auto] tw:items-start tw:gap-x-3 tw:gap-y-2 tw:border-b tw:border-border tw:py-3 tw:last:border-b-0 tw:sm:grid-cols-[6.5rem_auto_1fr]">
      <span className="tw:pt-2 tw:text-sm tw:font-medium">{label}</span>
      <Switch className="tw:mt-2" checked={open} onCheckedChange={setOpen} aria-label={`${label} open`} />
      {open ? (
        <div className="tw:col-span-2 tw:flex tw:flex-col tw:gap-2 tw:sm:col-span-1">
          {ranges.map((r, i) => (
            <div key={i} className="tw:grid tw:grid-cols-[1fr_auto_1fr_2.25rem] tw:items-center tw:gap-2 tw:sm:flex">
              <TimeSelect value={problem ? "" : r.open} label={`${label} opens`} />
              <span className="tw:text-sm tw:text-muted-foreground">to</span>
              <TimeSelect value={problem ? "" : r.close} label={`${label} closes`} />
              {i > 0 ? <Button variant="ghost" size="icon" aria-label={`Remove this ${label} break`}><Icon name="close" size="sm" /></Button> : <span aria-hidden="true" />}
            </div>
          ))}
          {problem
            ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">Choose when {label} opens and closes, or switch {label} off.</p>
            : ranges.length < 3 && <Button variant="link" size="sm" className="tw:h-auto tw:self-start tw:p-0">{ranges.length === 1 ? "Add a break" : "Add more hours"}</Button>}
        </div>
      ) : <span className="tw:col-span-2 tw:text-sm tw:text-muted-foreground tw:sm:col-span-1 tw:sm:pt-2">Closed</span>}
      <span className="tw:sr-only">{day}</span>
    </div>
  );
}

function Week({ state }) {
  return (
    <>
      <div>{DAYS.map(([d, l]) => <DayRow key={d} day={d} label={l} h={START[d]} problem={state === "problem" && d === "fri"} />)}</div>
      <Button variant="outline" size="sm" className="tw:self-start">Copy Monday's hours to every open day</Button>
    </>
  );
}

function ClosedDaysList({ state }) {
  if (state === "closedFail") {
    return (
      <Alert variant="destructive"><AlertTitle>Closed days didn't load.</AlertTitle>
        <AlertDescription>The opening hours can still be saved. <Button variant="link" size="sm" className="tw:h-auto tw:p-0">Try again</Button></AlertDescription></Alert>
    );
  }
  return (
    <>
      <ItemGroup className="tw:gap-0">
        {CLOSED.map(([date, name, hours]) => (
          <Item key={date} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:last:border-b-0">
            <ItemContent><ItemTitle>{name}</ItemTitle><ItemDescription>{date}. {hours}.</ItemDescription></ItemContent>
            <ItemActions><Button variant="ghost" size="icon" aria-label={`Remove ${name}`}><Icon name="delete" size="sm" /></Button></ItemActions>
          </Item>
        ))}
      </ItemGroup>
      <Button variant="outline" size="sm" className="tw:self-start"><Icon name="add" size="sm" />Add a closed day</Button>
    </>
  );
}

function About() {
  return (
    <FieldGroup>
      <Field>
        <FieldLabel htmlFor="mk-about">Short description</FieldLabel>
        <Textarea id="mk-about" rows={3} defaultValue="A family salon in Oak Park for cuts, color and styling, for women, men and children." />
        <FieldDescription>Real facts only. The AI receptionist repeats it to callers.</FieldDescription>
      </Field>
      <FieldSeparator />
      <Field orientation="horizontal">
        <FieldLabel htmlFor="mk-walkin" className="tw:flex-1">Walk ins welcome</FieldLabel>
        <Switch id="mk-walkin" defaultChecked />
      </Field>
      <Field>
        <FieldLabel htmlFor="mk-park">Parking</FieldLabel>
        <Input id="mk-park" defaultValue="Free parking behind the building" />
        <FieldDescription>Optional</FieldDescription>
      </Field>
    </FieldGroup>
  );
}

function Services({ state, onEdit }) {
  if (state === "empty") {
    return (
      <Empty className="tw:border tw:border-dashed">
        <EmptyHeader><EmptyTitle>No services added yet</EmptyTitle>
          <EmptyDescription>The AI receptionist only describes services that are listed here. Prices are optional.</EmptyDescription></EmptyHeader>
        <Button size="sm" onClick={() => onEdit(-1)}><Icon name="add" size="sm" />Add service</Button>
      </Empty>
    );
  }
  return (
    <>
      <ItemGroup className="tw:gap-0">
        {SERVICES.map((s, i) => (
          <Item key={s.name} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:last:border-b-0">
            <ItemContent className="tw:min-w-0">
              <ItemTitle>{s.name}</ItemTitle>
              <ItemDescription>{[s.duration, s.price || "Price not quoted"].join(". ")}.</ItemDescription>
            </ItemContent>
            <ItemActions>
              <Button variant="outline" size="sm" onClick={() => onEdit(i)} aria-label={`Edit ${s.name}`}>Edit</Button>
              <Button variant="ghost" size="icon" aria-label={`Remove ${s.name}`}><Icon name="delete" size="sm" /></Button>
            </ItemActions>
          </Item>
        ))}
      </ItemGroup>
      <Button variant="outline" size="sm" className="tw:self-start" onClick={() => onEdit(-1)}><Icon name="add" size="sm" />Add service</Button>
    </>
  );
}

const BOOKING = [["Usual length of an appointment", "60 minutes"], ["Gap between bookings", "10 min"], ["Shortest notice", "2 hours"], ["Book up to", "2 months ahead"]];
function Booking() {
  return (
    <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
      {BOOKING.map(([label, v]) => (
        <Field key={label}>
          <FieldLabel>{label}</FieldLabel>
          <NativeSelect defaultValue={v}><NativeSelectOption value={v}>{v}</NativeSelectOption></NativeSelect>
        </Field>
      ))}
      <Field className="tw:sm:col-span-2">
        <FieldLabel>Callers are offered</FieldLabel>
        <NativeSelect defaultValue="exact"><NativeSelectOption value="exact">An exact start time</NativeSelectOption></NativeSelect>
      </Field>
    </FieldGroup>
  );
}

function ServiceSheet({ index, onClose }) {
  const known = index !== null && index >= 0;
  const s = known ? SERVICES[index] : { name: "", duration: "", price: "", description: "" };
  return (
    <Sheet open={index !== null} onOpenChange={(o) => { if (!o) onClose(); }}>
      <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-md">
        <SheetHeader><SheetTitle>{known ? `Edit ${s.name}` : "Add service"}</SheetTitle>
          <SheetDescription>The AI receptionist describes only what is listed, and quotes a price only where one is given.</SheetDescription></SheetHeader>
        <FieldGroup className="tw:px-4">
          <Field><FieldLabel htmlFor="sv-name">Name</FieldLabel><Input id="sv-name" defaultValue={s.name} /></Field>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <Field><FieldLabel htmlFor="sv-len">Usual length</FieldLabel><Input id="sv-len" defaultValue={s.duration} placeholder="For example, 45 minutes" /></Field>
            <Field><FieldLabel htmlFor="sv-price">Price</FieldLabel><Input id="sv-price" defaultValue={s.price} placeholder="Empty: not quoted" /></Field>
          </div>
          <Field><FieldLabel htmlFor="sv-desc">Description</FieldLabel><Textarea id="sv-desc" rows={3} defaultValue={s.description} /></Field>
        </FieldGroup>
        <SheetFooter><Button variant="outline" onClick={onClose}>Cancel</Button><Button onClick={onClose}>{known ? "Keep changes" : "Add"}</Button></SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

function SaveState({ state }) {
  if (state === "saving") return <Alert><AlertTitle>Saving the hours and services…</AlertTitle></Alert>;
  if (state === "saved") return <Alert><Icon name="check" size="sm" /><AlertTitle>Saved. The AI receptionist uses these hours from the next call.</AlertTitle></Alert>;
  if (state === "problem") return <Alert variant="destructive"><AlertTitle>Friday needs its times.</AlertTitle><AlertDescription>Choose when Friday opens and closes, or switch it off. Nothing was saved.</AlertDescription></Alert>;
  return null;
}

const PARTS = [
  ["closed", "Closed days", "Christmas Day, New Year's Day and 1 more"],
  ["about", "About the business", "A family salon in Oak Park for cuts, color and styling. Walk ins welcome."],
  ["services", "Services", "3 services: Women's haircut, Men's haircut, Full color"],
  ["booking", "Booking", "60 minute appointments, 10 min gap, 2 hours notice, up to 2 months ahead"],
];

export function KitHoursStep() {
  const [layout, setLayout] = useState("A");
  const [state, setState] = useState("ready");
  const [editing, setEditing] = useState(null);
  const [panel, setPanel] = useState(null);
  const week = <Section title="Opening hours" text="In Central time, from step 1. Used when the AI receptionist books, says the business is closed, and when follow ups may go out. Every location uses these hours."><Week state={state} /></Section>;
  const parts = {
    closed: <ClosedDaysList state={state} />, about: <About />, services: <Services state={state} onEdit={setEditing} />, booking: <Booking />,
  };
  const texts = {
    closed: "Holidays and other days with no hours or special hours. Optional. Saved as soon as they are added.",
    about: "What the business does and who it serves, with the questions its industry asks.",
    services: "What the business offers. The AI receptionist won't describe one that isn't listed.",
    booking: "How the AI receptionist and online booking offer times.",
  };
  return (
    <div className="tw:flex tw:flex-col tw:gap-6">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-dashed tw:border-border tw:p-3">
        <span className="tw:text-sm tw:font-medium">Mock-up</span>
        <Switcher label="Layout" value={layout} onChange={setLayout} options={[["A", "A: every part on the page"], ["B", "B: summary rows"]]} />
        <Switcher label="State" value={state} onChange={setState} options={STATES} />
      </div>
      <header className="tw:flex tw:flex-col tw:gap-1">
        <h2 className="tw:m-0 tw:text-xl tw:font-semibold">Hours and services</h2>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">When Example Salon is open, what it offers, and how appointments are booked.</p>
      </header>
      <SaveState state={state} />
      {week}
      {layout === "A" ? (
        <>
          <Section title="Closed days" text={texts.closed}>{parts.closed}</Section>
          <Section title="About the business" text={texts.about}>{parts.about}</Section>
          <Section title="Services" text={texts.services}>{parts.services}</Section>
          <Section title="Booking" text={texts.booking}>{parts.booking}</Section>
        </>
      ) : (
        <Card>
          <CardContent>
            <ItemGroup className="tw:gap-0">
              {PARTS.map(([key, title, summary]) => (
                <Item key={key} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-4 tw:last:border-b-0">
                  <ItemContent className="tw:min-w-0">
                    <ItemTitle className="tw:flex-wrap">{title}
                      {key === "services" && state === "empty" && <StatusBadge tone="neutral">None yet</StatusBadge>}
                      {key === "closed" && state === "closedFail" && <StatusBadge tone="danger">Didn't load</StatusBadge>}</ItemTitle>
                    <ItemDescription className="tw:line-clamp-none">{key === "services" && state === "empty" ? "No services added yet. The AI receptionist only describes listed services." : summary}</ItemDescription>
                  </ItemContent>
                  <ItemActions><Button variant="outline" size="sm" onClick={() => setPanel(key)} aria-label={`Edit ${title.toLowerCase()}`}>Edit</Button></ItemActions>
                </Item>
              ))}
            </ItemGroup>
          </CardContent>
        </Card>
      )}
      <Sheet open={Boolean(panel)} onOpenChange={(o) => { if (!o) setPanel(null); }}>
        <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
          {panel && (<>
            <SheetHeader><SheetTitle>{PARTS.find(([k]) => k === panel)[1]}</SheetTitle><SheetDescription>{texts[panel]}</SheetDescription></SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">{parts[panel]}</div>
            <SheetFooter><Button variant="outline" onClick={() => setPanel(null)}>Cancel</Button><Button onClick={() => setPanel(null)}>Keep changes</Button></SheetFooter>
          </>)}
        </SheetContent>
      </Sheet>
      <ServiceSheet index={editing} onClose={() => setEditing(null)} />
      <div className="tw:flex tw:justify-end tw:gap-2"><Button variant="outline">Back</Button><Button>Save and continue</Button></div>
    </div>
  );
}
