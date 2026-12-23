// Create a business, Hours and services (owner, 16 Dec 2026: "build it", layout B of the mock-up create-hours-kit).
// Built from the shadcn UI Kit: Form Layout 1's titled section with a card for the opening hours (a Switch and two
// Selects of US times a day, breaks), then a summary row (Item) for each of Closed days, About the business, Services
// and Booking, each edited in a side panel (Sheet) with Cancel and Keep changes, as the AI receptionist step. The panels
// change the step's own values; Save and continue saves the step (owner-provision-business setup_save_operations, whose
// rules are in the database: sql/zella_operations_save_rules.sql). Closed days save on their own (ClosedDays.jsx).
import { useId, useRef, useState } from "react";
import { DAYS } from "./options";
import { termFor } from "./setupData";
import { MISSING_TIMES, dayProblem } from "./hoursRanges.js";
import { usTimeZones } from "./usPlaces.js";
import { ClosedDays } from "./ClosedDays";
import { useClosures } from "./useClosures.js";
import { AHEAD_OPTIONS, BUFFER_OPTIONS, NOTICE_OPTIONS, aboutSummary, bookingSummary, closedSummary, problemRows, selectChoices, servicesSummary, timeOptions, rangeWords } from "./hoursSummary.js";
import { ARRIVAL_WINDOW_OPTIONS, LENGTH_OPTIONS } from "../onboardingConfig";
import { Icon } from "@/Icon";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";
import { Empty, EmptyDescription, EmptyHeader, EmptyTitle } from "@/components/ui/empty";
import { Field as KitFieldRow, FieldDescription, FieldGroup, FieldLabel, FieldSeparator } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { Item, ItemActions, ItemContent, ItemDescription, ItemGroup, ItemTitle } from "@/components/ui/item";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Label } from "@/components/ui/label";
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from "@/components/ui/sheet";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";

const MAX_RANGES = 3; // zella_replace_business_hours: at most 3 opening times a day

function Field({ label, hint, htmlFor, children }) {
  return (
    <KitFieldRow>
      {label && <FieldLabel htmlFor={htmlFor}>{label}</FieldLabel>}
      {children}
      {hint && <FieldDescription>{hint}</FieldDescription>}
    </KitFieldRow>
  );
}

function Section({ title, text, children }) {
  return (
    <section className="tw:grid tw:gap-4 tw:lg:grid-cols-[220px_minmax(0,1fr)] tw:lg:gap-8" aria-label={title}>
      <div className="tw:flex tw:flex-col tw:gap-1">
        <h3 className="tw:m-0 tw:text-base tw:font-semibold">{title}</h3>
        <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{text}</p>
      </div>
      <Card><CardContent className="tw:flex tw:flex-col tw:gap-4">{children}</CardContent></Card>
    </section>
  );
}

// one time, picked from a list every 15 minutes and said the US way (9:00 AM)
function TimeSelect({ value, label, onChange }) {
  return (
    <NativeSelect aria-label={label} value={value} onChange={(e) => onChange(e.target.value)} className="tw:w-full tw:sm:w-[8.5rem]">
      <NativeSelectOption value="">Choose</NativeSelectOption>
      {timeOptions(value).map(([v, t]) => <NativeSelectOption key={v} value={v}>{t}</NativeSelectOption>)}
    </NativeSelect>
  );
}

export function DayRow({ label, h, onChange, showErrors }) {
  const open = !h.closed;
  const extra = h.extra ?? [];
  const problem = open ? dayProblem(h) : "";
  // a day with no times yet asks for them only once a save was tried; times chosen wrong show at once
  const shown = problem && (showErrors || problem !== MISSING_TIMES);
  const setRange = (i, patch) => (i === 0 ? onChange({ ...h, ...patch }) : onChange({ ...h, extra: extra.map((r, j) => (j === i - 1 ? { ...r, ...patch } : r)) }));
  const ranges = [{ open: h.open, close: h.close }, ...extra];
  return (
    <div className="tw:grid tw:grid-cols-[1fr_auto] tw:items-start tw:gap-x-3 tw:gap-y-2 tw:border-b tw:border-border tw:py-3 tw:last:border-b-0 tw:sm:grid-cols-[6.5rem_auto_1fr]">
      <span className="tw:text-sm tw:font-medium tw:sm:pt-2">{label}</span>
      <Switch className="tw:sm:mt-2" checked={open} aria-label={`${label} open`} onCheckedChange={(on) => onChange({ ...h, closed: !on })} />
      {open ? (
        <div className="tw:col-span-2 tw:flex tw:flex-col tw:gap-2 tw:sm:col-span-1">
          {ranges.map((r, i) => (
            <div key={i} className="tw:grid tw:grid-cols-[1fr_auto_1fr_2.75rem] tw:items-center tw:gap-2 tw:sm:flex">
              <TimeSelect value={r.open} label={rangeWords(label, i)[0]} onChange={(v) => setRange(i, { open: v })} />
              <span className="tw:text-sm tw:text-muted-foreground">to</span>
              <TimeSelect value={r.close} label={rangeWords(label, i)[1]} onChange={(v) => setRange(i, { close: v })} />
              {i > 0 ? (
                <Button type="button" variant="ghost" size="icon" aria-label={`Remove this ${label} break`}
                  onClick={() => onChange({ ...h, extra: extra.filter((_, j) => j !== i - 1) })}><Icon name="close" size="sm" /></Button>
              ) : <span aria-hidden="true" />}
            </div>
          ))}
          {shown
            ? <p className="tw:m-0 tw:text-sm tw:text-destructive" role="alert">{problem}</p>
            : ranges.length < MAX_RANGES && h.open && h.close && (
              <Button type="button" variant="link" size="sm" className="tw:h-auto tw:self-start tw:p-0"
                onClick={() => onChange({ ...h, extra: [...extra, { open: "", close: "" }] })}>{ranges.length === 1 ? "Add a break" : "Add more hours"}</Button>
            )}
        </div>
      ) : <span className="tw:col-span-2 tw:text-sm tw:text-muted-foreground tw:sm:col-span-1 tw:sm:pt-2">Closed</span>}
    </div>
  );
}

// An industry question (its configuration decides which, BIZ-4 and BIZ-10), as a kit control. A Yes or No can be left
// unanswered, so it is a pair of radio items, not a switch.
function DetailControl({ field, value, onChange, id }) {
  if (field.type === "yesno") {
    const v = value === true ? "yes" : value === false ? "no" : "";
    return (
      <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-4">
      <RadioGroup value={v} onValueChange={(x) => onChange(x === "yes")} aria-label={field.label} className="tw:flex tw:gap-4">
        {[["yes", "Yes"], ["no", "No"]].map(([k, word]) => (
          <Label key={k} htmlFor={`${id}-${k}`} className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:gap-2 tw:font-normal">
            <RadioGroupItem value={k} id={`${id}-${k}`} />{word}
          </Label>
        ))}
      </RadioGroup>
      {/* a radio stays chosen when pressed again: an optional answer given by mistake is cleared here (CodeAnt on #852) */}
      {v && !field.required && (
        <Button type="button" variant="link" size="sm" className="tw:h-auto tw:min-h-11 tw:p-0" onClick={() => onChange("")}>Clear answer</Button>
      )}
      </div>
    );
  }
  if (field.type === "select") {
    return (
      <NativeSelect id={id} value={value ?? ""} onChange={(e) => onChange(e.target.value)}>
        <NativeSelectOption value="">Not set</NativeSelectOption>
        {selectChoices(field, value).map(([k, word]) => <NativeSelectOption key={k} value={k}>{word}</NativeSelectOption>)}
      </NativeSelect>
    );
  }
  if (field.type === "number") {
    return <Input id={id} type="number" inputMode="numeric" min={field.min} max={field.max} value={value ?? ""} onChange={(e) => onChange(e.target.value === "" ? "" : Number(e.target.value))} />;
  }
  if (field.type === "time") return <TimeSelect value={value ?? ""} label={field.label} onChange={onChange} />;
  return <Input id={id} value={value ?? ""} placeholder={field.placeholder} onChange={(e) => onChange(e.target.value)} />;
}

const EMPTY_SERVICE = { name: "", price: "", duration: "", description: "" };

// one service, added or changed in its own side panel; nothing is saved until the step is saved
function ServiceSheet({ editing, services, word, onSave, onClose }) {
  const known = editing !== null && editing >= 0;
  const [s, setS] = useState(known ? services[editing] : EMPTY_SERVICE);
  const set = (k) => (e) => setS((v) => ({ ...v, [k]: e.target.value }));
  const name = s.name.trim();
  const twin = name && services.some((x, i) => i !== editing && String(x.name ?? "").trim().toLowerCase() === name.toLowerCase());
  return (
    <Sheet open onOpenChange={(o) => { if (!o) onClose(); }}>
      <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-md">
        <SheetHeader>
          <SheetTitle>{known ? `Edit ${services[editing].name || word}` : `Add ${word}`}</SheetTitle>
          <SheetDescription>The AI receptionist describes only what is listed, and quotes a price only where one is given.</SheetDescription>
        </SheetHeader>
        <FieldGroup className="tw:px-4">
          <Field label="Name" htmlFor="svc-name" hint={twin ? undefined : "Up to 120 characters."}>
            <Input id="svc-name" value={s.name} maxLength={120} onChange={set("name")} aria-invalid={twin || undefined} />
            {twin && <p className="tw:m-0 tw:text-sm tw:text-destructive" role="alert">Another {word} already has this name.</p>}
          </Field>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <Field label="Usual length" htmlFor="svc-len"><Input id="svc-len" value={s.duration} maxLength={60} onChange={set("duration")} placeholder="For example, 45 minutes" /></Field>
            <Field label="Price" htmlFor="svc-price"><Input id="svc-price" value={s.price} maxLength={60} onChange={set("price")} placeholder="Empty: not quoted" /></Field>
          </div>
          <Field label="Description" htmlFor="svc-desc" hint="Optional. Up to 600 characters."><Textarea id="svc-desc" rows={3} value={s.description} maxLength={600} onChange={set("description")} /></Field>
        </FieldGroup>
        <SheetFooter>
          <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
          <Button type="button" disabled={!name || twin} onClick={() => onSave({ ...s, name })}>{known ? "Keep changes" : "Add"}</Button>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  );
}

export function OperationsStep({ value, onChange, config, terminology, industryName, timezone, businessId, showErrors, refused = null }) {
  const industryWord = String(industryName ?? "").trim().toLowerCase() || "this industry";
  const services = termFor(terminology, "services");
  const serviceWord = termFor(terminology, "service").toLowerCase();
  const appointment = termFor(terminology, "appointment");
  const zoneName = usTimeZones(timezone).find((z) => z.zone === timezone)?.label ?? (timezone || "the business's");
  const closures = useClosures(businessId);
  const [open, setOpen] = useState(null);
  const [editing, setEditing] = useState(null); // a service's place, or -1 for a new one
  const before = useRef(null);
  const idBase = useId();

  const setDay = (day, h) => onChange({ ...value, hours: { ...value.hours, [day]: h } });
  const copyMonday = () => {
    const mon = value.hours.mon;
    onChange({ ...value, hours: Object.fromEntries(DAYS.map(([day]) => [day, day === "mon" || value.hours[day].closed ? value.hours[day] : { ...mon, extra: [...(mon.extra ?? [])] }])) });
  };
  const setDetail = (key, v) => onChange({ ...value, details: { ...value.details, [key]: v } });
  const setBooking = (key, v) => onChange({ ...value, booking: { ...value.booking, [key]: v } });
  const saveService = (svc) => {
    onChange({ ...value, services: editing < 0 ? [...value.services, svc] : value.services.map((x, i) => (i === editing ? svc : x)) });
    setEditing(null);
  };
  // Edit keeps what the part held, so Cancel puts it back; Keep changes closes the panel (the step saves them)
  const edit = (key) => { before.current = value; setOpen(key); };
  const cancel = () => { if (before.current) onChange(before.current); before.current = null; setOpen(null); };
  const keep = () => { before.current = null; setOpen(null); };

  const problems = problemRows(value, config.details, { showErrors, refused });
  const PARTS = [
    ["closed", "Closed days", "Holidays and other days with no hours or special hours. Optional. Each one saves as soon as it is added.",
      closedSummary(closures.load, businessId)],
    ["about", "About the business", `What ${industryName ? `this ${industryName.toLowerCase()} business` : "the business"} does and who it serves, with the questions its industry asks.`,
      aboutSummary(value, config.details)],
    ["services", services, config.servicesHint || `What the business offers. The AI receptionist won't describe one that isn't listed. Prices are optional.`,
      servicesSummary(value.services, services)],
    ...(config.appointments ? [["booking", "Booking", "How the AI receptionist and online booking offer times.",
      bookingSummary(value.booking, true, appointment)]] : []),
  ];
  const part = PARTS.find(([key]) => key === open);
  const bookingSelects = [
    [`Usual length of a ${appointment.toLowerCase()}`, "defaultMinutes", LENGTH_OPTIONS],
    ["Gap between bookings", "bufferMinutes", BUFFER_OPTIONS],
    ["Shortest notice", "minNoticeHours", NOTICE_OPTIONS],
    ["Book up to", "maxDaysAhead", AHEAD_OPTIONS],
  ];

  return (
    <div className="tw:flex tw:flex-col tw:gap-8">
      <Section title="Opening hours" text={`In ${zoneName} time, from step 1. Used when the AI receptionist books, when it says the business is closed, and when follow ups may go out. Every location uses these hours.`}>
        <div>{DAYS.map(([day, label]) => <DayRow key={day} label={label} h={value.hours[day]} showErrors={showErrors} onChange={(h) => setDay(day, h)} />)}</div>
        <Button type="button" variant="outline" size="sm" className="tw:self-start" onClick={copyMonday}
          disabled={value.hours.mon.closed || !value.hours.mon.open || !value.hours.mon.close}>Copy Monday's hours to every open day</Button>
      </Section>

      <Card>
        <CardContent>
          <ItemGroup className="tw:gap-0">
            {PARTS.map(([key, title, , summary]) => (
              <Item key={key} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:py-4 tw:last:border-b-0">
                <ItemContent className="tw:min-w-0">
                  <ItemTitle className="tw:flex-wrap">{title}
                    {problems.has(key) && <StatusBadge tone="danger">Needs attention</StatusBadge>}
                    {key === "closed" && closures.load.error && <StatusBadge tone="danger">Didn't load</StatusBadge>}</ItemTitle>
                  <ItemDescription className="tw:line-clamp-none">{summary}</ItemDescription>
                </ItemContent>
                <ItemActions><Button type="button" variant="outline" size="sm" onClick={() => edit(key)} aria-label={`Edit ${title.toLowerCase()}`}>Edit</Button></ItemActions>
              </Item>
            ))}
          </ItemGroup>
        </CardContent>
      </Card>

      <Sheet open={Boolean(part)} onOpenChange={(o) => { if (!o) cancel(); }}>
        <SheetContent className="tw:w-full tw:overflow-y-auto tw:sm:max-w-xl">
          {part && (<>
            <SheetHeader><SheetTitle>{part[1]}</SheetTitle><SheetDescription>{part[2]}</SheetDescription></SheetHeader>
            <div className="tw:flex tw:flex-col tw:gap-5 tw:px-4">
              {open === "closed" && <ClosedDays businessId={businessId} closures={closures} />}
              {open === "about" && (
                <FieldGroup>
                  <Field label="Short description" htmlFor="ops-about" hint={`Real facts only: what ${industryName ? `this ${industryName.toLowerCase()} business` : "the business"} does and who it serves. The AI receptionist repeats it to callers. Up to 3000 characters.`}>
                    <Textarea id="ops-about" rows={4} maxLength={3000} value={value.about} onChange={(e) => onChange({ ...value, about: e.target.value })} />
                  </Field>
                  {config.details.length > 0 && <FieldSeparator />}
                  {config.details.map((field) => {
                    const id = `${idBase}-${field.key}`;
                    const missing = showErrors && field.required && [undefined, null, ""].includes(value.details[field.key]);
                    return (
                      <Field key={field.key} label={field.label} htmlFor={field.type === "yesno" ? undefined : id}
                        hint={field.required ? [`Required for ${industryWord}`, field.hint].filter(Boolean).join(". ") : field.hint || (field.type === "list" ? "Separate with commas" : "Optional")}>
                        <DetailControl field={field} id={id} value={value.details[field.key]} onChange={(v) => setDetail(field.key, v)} />
                        {missing && <p className="tw:m-0 tw:text-sm tw:text-destructive" role="alert">Answer this for {industryWord}.</p>}
                      </Field>
                    );
                  })}
                </FieldGroup>
              )}
              {open === "services" && (<>
                {refused && <Alert variant="destructive" role="alert"><AlertTitle className="tw:line-clamp-none">{refused.message}</AlertTitle></Alert>}
                {value.services.length ? (
                  <ItemGroup className="tw:gap-0">
                    {value.services.map((svc, i) => (
                      <Item key={`${svc.name}-${i}`} size="sm" className="tw:rounded-none tw:border-x-0 tw:border-t-0 tw:border-b-border tw:px-0 tw:last:border-b-0"
                        data-refused={refused?.service === i ? "true" : undefined}>
                        <ItemContent className="tw:min-w-0">
                          <ItemTitle className="tw:flex-wrap">{svc.name || `Unnamed ${serviceWord}`}{refused?.service === i && <StatusBadge tone="danger">Needs attention</StatusBadge>}</ItemTitle>
                          <ItemDescription>{[svc.duration || "Usual length not set", svc.price || "Price not quoted"].join(". ")}.</ItemDescription>
                        </ItemContent>
                        <ItemActions>
                          <Button type="button" variant="outline" size="sm" aria-label={`Edit ${svc.name || serviceWord}`} onClick={() => setEditing(i)}>Edit</Button>
                          <Button type="button" variant="ghost" size="icon" aria-label={`Remove ${svc.name || serviceWord}`}
                            onClick={() => onChange({ ...value, services: value.services.filter((_, j) => j !== i) })}><Icon name="delete" size="sm" /></Button>
                        </ItemActions>
                      </Item>
                    ))}
                  </ItemGroup>
                ) : (
                  <Empty className="tw:border tw:border-dashed">
                    <EmptyHeader><EmptyTitle>No {services.toLowerCase()} added yet</EmptyTitle>
                      <EmptyDescription>The AI receptionist only describes {services.toLowerCase()} that are listed here. Prices are optional.</EmptyDescription></EmptyHeader>
                  </Empty>
                )}
                <Button type="button" variant="outline" size="sm" className="tw:self-start" disabled={value.services.length >= 100} onClick={() => setEditing(-1)}>
                  <Icon name="add" size="sm" />{`Add ${serviceWord}`}
                </Button>
                {value.services.length >= 100 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">A business can list up to 100 {services.toLowerCase()}.</p>}
              </>)}
              {open === "booking" && (
                <FieldGroup className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
                  {bookingSelects.map(([word, key, options]) => (
                    <Field key={key} label={word} htmlFor={`bk-${key}`}>
                      <NativeSelect id={`bk-${key}`} value={value.booking[key]} onChange={(e) => setBooking(key, Number(e.target.value))}>
                        {options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
                      </NativeSelect>
                    </Field>
                  ))}
                  <div className="tw:sm:col-span-2">
                    <Field label="Callers are offered" htmlFor="bk-arrival"
                      hint={value.booking.arrivalWindowMinutes ? "The whole window is held for one team member, and callers hear that the team arrives within it." : undefined}>
                      <NativeSelect id="bk-arrival" value={value.booking.arrivalWindowMinutes ?? 0} onChange={(e) => setBooking("arrivalWindowMinutes", Number(e.target.value))}>
                        {ARRIVAL_WINDOW_OPTIONS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
                      </NativeSelect>
                    </Field>
                  </div>
                </FieldGroup>
              )}
            </div>
            <SheetFooter>
              {open === "closed"
                ? <Button type="button" onClick={keep}>Done</Button>
                : (<><Button type="button" variant="outline" onClick={cancel}>Cancel</Button><Button type="button" onClick={keep}>Keep changes</Button></>)}
            </SheetFooter>
          </>)}
        </SheetContent>
      </Sheet>
      {editing !== null && <ServiceSheet editing={editing} services={value.services} word={serviceWord} onSave={saveService} onClose={() => setEditing(null)} />}
    </div>
  );
}
