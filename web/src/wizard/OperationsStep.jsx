// Create a business, step 5: Hours and services (owner, 14 Dec 2026: "yes build step 5", the approved mock-up
// create-hours). Built from the shadcn UI Kit: its Field rows (KitField), Switch, Input, NativeSelect, Textarea, Table,
// Dialog and Button. What the step saves is unchanged (owner-provision-business setup_save_operations); a day may now
// have a break (hoursRanges.js, onboarding.ts cleanHours). Closed days save on their own (ClosedDays.jsx).
import { useState } from "react";
import { ARRIVAL_WINDOW_OPTIONS, LENGTH_OPTIONS } from "../onboardingConfig";
import { KitField as Field } from "./kitField";
import { DAYS } from "./options";
import { termFor } from "./setupData";
import { MISSING_TIMES, dayProblem, timeLabel } from "./hoursRanges.js";
import { usTimeZones } from "./usPlaces.js";
import { ClosedDays } from "./ClosedDays";
import { Icon } from "@/Icon";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { EmptyValue } from "../admin/adminOps.jsx";

const MAX_RANGES = 3; // onboarding.ts MAX_RANGES_A_DAY

// One time box; the browser shows it the US way (8:00 AM), the label says it in words for a screen reader.
function TimeBox({ value, onChange, label, disabled }) {
  return <Input type="time" step={300} value={value} disabled={disabled} onChange={(e) => onChange(e.target.value)}
    aria-label={value ? `${label}, ${timeLabel(value)}` : label} className="tw:w-36" />;
}

function DayRow({ label, h, onChange, showErrors }) {
  const open = !h.closed;
  const extra = h.extra ?? [];
  const problem = open ? dayProblem(h) : "";
  // a day with no times yet asks for them only once a save was tried; times typed wrong show at once
  const shown = problem && (showErrors || problem !== MISSING_TIMES);
  const setRange = (i, patch) => (i === 0 ? onChange({ ...h, ...patch }) : onChange({ ...h, extra: extra.map((r, j) => (j === i - 1 ? { ...r, ...patch } : r)) }));
  const ranges = [{ open: h.open, close: h.close }, ...extra];
  const lastClose = ranges[ranges.length - 1].close;
  return (
    <div className="wiz-day" data-closed={open ? undefined : "true"}>
      <span className="wiz-day-name">{label}</span>
      <Switch checked={open} aria-label={`${label} open`} onCheckedChange={(on) => onChange({ ...h, closed: !on })} />
      {open ? (
        <div className="wiz-day-ranges">
          {ranges.map((r, i) => (
            <span key={i} className="wiz-day-range">
              <TimeBox value={r.open} label={`${label} opens${i ? " after the break" : ""}`} onChange={(v) => setRange(i, { open: v })} />
              <span className="tw:text-sm tw:text-muted-foreground">to</span>
              <TimeBox value={r.close} label={`${label} closes`} onChange={(v) => setRange(i, { close: v })} />
              {i > 0 && (
                <Button type="button" variant="ghost" size="icon" aria-label={`Remove this ${label} break`}
                  onClick={() => onChange({ ...h, extra: extra.filter((_, j) => j !== i - 1) })}><Icon name="close" size="sm" /></Button>
              )}
            </span>
          ))}
          {ranges.length < MAX_RANGES && h.open && h.close && (
            <Button type="button" variant="link" size="sm" className="tw:h-auto tw:self-start tw:p-0"
              onClick={() => onChange({ ...h, extra: [...extra, { open: "", close: "" }] })}>
              {ranges.length === 1 ? "Add a break" : `Add more hours after ${timeLabel(lastClose)}`}
            </Button>
          )}
          {shown && <span className="tw:text-sm tw:text-destructive" role="alert">{problem}</span>}
        </div>
      ) : <span className="tw:text-sm tw:text-muted-foreground">Closed</span>}
    </div>
  );
}

// An industry question (its configuration decides which, BIZ-4 and BIZ-10), as a kit control.
function DetailControl({ field, value, onChange }) {
  if (field.type === "yesno") {
    return (
      <div role="radiogroup" aria-label={field.label} className="wiz-yesno">
        {[[true, "Yes"], [false, "No"]].map(([v, word]) => (
          <Button key={word} type="button" role="radio" aria-checked={value === v} variant={value === v ? "default" : "ghost"} size="sm"
            onClick={() => onChange(value === v ? "" : v)}>{word}</Button>
        ))}
      </div>
    );
  }
  if (field.type === "select") {
    return (
      <NativeSelect aria-label={field.label} value={value ?? ""} onChange={(e) => onChange(e.target.value)}>
        <NativeSelectOption value="">Not set</NativeSelectOption>
        {field.options.map(([v, word]) => <NativeSelectOption key={v} value={v}>{word}</NativeSelectOption>)}
      </NativeSelect>
    );
  }
  if (field.type === "number") {
    return <Input type="number" inputMode="numeric" min={field.min} max={field.max} value={value ?? ""} onChange={(e) => onChange(e.target.value === "" ? "" : Number(e.target.value))} />;
  }
  if (field.type === "time") return <Input type="time" value={value ?? ""} onChange={(e) => onChange(e.target.value)} />;
  return <Input value={value ?? ""} placeholder={field.placeholder} onChange={(e) => onChange(e.target.value)} />;
}

const EMPTY_SERVICE = { name: "", price: "", duration: "", description: "" };

// Add or change one service, in a kit Dialog. Nothing is saved until the step is saved.
function ServiceDialog({ open, initial, word, onSave, onClose }) {
  const [s, setS] = useState(initial ?? EMPTY_SERVICE);
  const set = (k) => (e) => setS((v) => ({ ...v, [k]: e.target.value }));
  const fresh = !initial;
  return (
    <Dialog open={open} onOpenChange={(o) => { if (!o) onClose(); }}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{fresh ? `Add ${word}` : `Change ${initial.name || word}`}</DialogTitle>
          <DialogDescription>The AI receptionist describes only what is listed, and quotes a price only where one is given.</DialogDescription>
        </DialogHeader>
        <div className="tw:grid tw:gap-4">
          <div className="tw:grid tw:gap-1.5"><Label htmlFor="svc-name">Name *</Label><Input id="svc-name" value={s.name} onChange={set("name")} /></div>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2">
            <div className="tw:grid tw:gap-1.5"><Label htmlFor="svc-len">Usual length</Label><Input id="svc-len" value={s.duration} onChange={set("duration")} placeholder="For example, 45 minutes" /></div>
            <div className="tw:grid tw:gap-1.5"><Label htmlFor="svc-price">Price</Label><Input id="svc-price" value={s.price} onChange={set("price")} placeholder="Empty: not quoted" /></div>
          </div>
          <div className="tw:grid tw:gap-1.5"><Label htmlFor="svc-desc">Description</Label><Textarea id="svc-desc" value={s.description} onChange={set("description")} /></div>
        </div>
        <DialogFooter>
          <Button type="button" variant="outline" onClick={onClose}>Cancel</Button>
          <Button type="button" disabled={!s.name.trim()} onClick={() => onSave({ ...s, name: s.name.trim() })}>{fresh ? "Add" : "Keep changes"}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

export function OperationsStep({ value, onChange, config, terminology, industryName, timezone, businessId, showErrors }) {
  // the industry's own word for itself in a required question's hint (the mock-up: "Required for plumbing")
  const industryWord = String(industryName ?? "").trim().toLowerCase() || "this industry";
  const services = termFor(terminology, "services");
  const serviceWord = termFor(terminology, "service").toLowerCase();
  const appointment = termFor(terminology, "appointment").toLowerCase();
  const [editing, setEditing] = useState(null); // { index } (-1: a new one)
  const zoneName = usTimeZones(timezone).find((z) => z.zone === timezone)?.label ?? (timezone || "the business's");
  const setDay = (day, h) => onChange({ ...value, hours: { ...value.hours, [day]: h } });
  const copyMonday = () => {
    const mon = value.hours.mon;
    onChange({ ...value, hours: Object.fromEntries(DAYS.map(([day]) => [day, day === "mon" || value.hours[day].closed ? value.hours[day] : { ...mon, extra: [...(mon.extra ?? [])] }])) });
  };
  const setDetail = (key, v) => onChange({ ...value, details: { ...value.details, [key]: v } });
  const setBooking = (key, v) => onChange({ ...value, booking: { ...value.booking, [key]: v } });
  const saveService = (svc) => {
    const list = editing.index < 0 ? [...value.services, svc] : value.services.map((x, i) => (i === editing.index ? svc : x));
    onChange({ ...value, services: list });
    setEditing(null);
  };
  const bookingSelects = [
    [`Usual length of a ${appointment}`, "defaultMinutes", LENGTH_OPTIONS],
    ["Gap between bookings", "bufferMinutes", [[0, "None"], [5, "5 min"], [10, "10 min"], [15, "15 min"], [30, "30 min"]]],
    ["Shortest notice", "minNoticeHours", [[0, "No minimum"], [1, "1 hour"], [2, "2 hours"], [4, "4 hours"], [24, "1 day"], [48, "2 days"]]],
    ["Book up to", "maxDaysAhead", [[7, "1 week ahead"], [14, "2 weeks ahead"], [30, "1 month ahead"], [60, "2 months ahead"], [90, "3 months ahead"], [180, "6 months ahead"]]],
  ];

  return (
    <div className="owner-form-grid">
      <Field label="Opening hours" bare
        hint={`In ${zoneName} time, from step 1. Used when the AI receptionist books, when it says the business is closed, and when follow ups may go out.`}>
        <div className="wiz-days">
          {DAYS.map(([day, label]) => <DayRow key={day} label={label} h={value.hours[day]} showErrors={showErrors} onChange={(h) => setDay(day, h)} />)}
        </div>
        <Button type="button" variant="outline" size="sm" className="tw:self-start" onClick={copyMonday}
          disabled={value.hours.mon.closed || !value.hours.mon.open || !value.hours.mon.close}>Copy Monday's hours to every open day</Button>
      </Field>
      <Field label="Closed days" hint="Holidays and other days with no hours or special hours. Optional." bare>
        <ClosedDays businessId={businessId} />
      </Field>
      <Field label="Short description" hint={`Real facts only: what ${industryName ? `this ${industryName.toLowerCase()} business` : "the business"} does and who it serves. The AI receptionist repeats it to callers.`}>
        <Textarea value={value.about} onChange={(e) => onChange({ ...value, about: e.target.value })} />
      </Field>
      {config.details.map((field) => (
        <Field key={field.key} label={field.label} bare={field.type === "yesno"}
          hint={field.required ? [`Required for ${industryWord}`, field.hint].filter(Boolean).join(". ") : field.hint || (field.type === "list" ? "Separate with commas" : "Optional")}>
          <DetailControl field={field} value={value.details[field.key]} onChange={(v) => setDetail(field.key, v)} />
        </Field>
      ))}
      <Field label={services} hint={config.servicesHint || "What the business does. The AI receptionist won't describe one that isn't listed. Prices are optional."} bare>
        {value.services.length ? (
          <div className="tw:overflow-x-auto tw:rounded-md tw:border">
            <Table>
              <TableHeader><TableRow><TableHead>{termFor(terminology, "service")}</TableHead><TableHead>Usual length</TableHead><TableHead>Price</TableHead><TableHead className="tw:w-24"><span className="tw:sr-only">Actions</span></TableHead></TableRow></TableHeader>
              <TableBody>
                {value.services.map((svc, i) => (
                  <TableRow key={`${svc.name}-${i}`}>
                    <TableCell className="tw:font-medium">{svc.name}</TableCell>
                    <TableCell>{svc.duration || <EmptyValue />}</TableCell>
                    <TableCell>{svc.price || <span className="tw:text-muted-foreground">Not quoted</span>}</TableCell>
                    <TableCell className="tw:text-right">
                      <Button type="button" variant="ghost" size="icon" aria-label={`Change ${svc.name}`} onClick={() => setEditing({ index: i })}><Icon name="edit" size="sm" /></Button>
                      <Button type="button" variant="ghost" size="icon" aria-label={`Remove ${svc.name}`}
                        onClick={() => onChange({ ...value, services: value.services.filter((_, j) => j !== i) })}><Icon name="delete" size="sm" /></Button>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        ) : (
          <p className="tw:m-0 tw:rounded-md tw:border tw:border-dashed tw:p-4 tw:text-sm tw:text-muted-foreground">
            No {services.toLowerCase()} added yet. The AI receptionist won't describe ones that aren't listed.
          </p>
        )}
        <Button type="button" variant="outline" size="sm" className="tw:self-start" onClick={() => setEditing({ index: -1 })}>
          <Icon name="add" size="sm" />{`Add ${termFor(terminology, "service").toLowerCase()}`}
        </Button>
        {editing && (
          <ServiceDialog open word={serviceWord} initial={editing.index < 0 ? null : value.services[editing.index]}
            onSave={saveService} onClose={() => setEditing(null)} />
        )}
      </Field>
      {config.appointments && (
        <Field label="Booking" hint="How the AI receptionist and online booking offer times" bare>
          <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
            {bookingSelects.map(([word, key, options]) => (
              <div key={key} className="tw:grid tw:gap-1.5">
                <Label htmlFor={`bk-${key}`} className="tw:font-normal tw:text-muted-foreground">{word}</Label>
                <NativeSelect id={`bk-${key}`} value={value.booking[key]} onChange={(e) => setBooking(key, Number(e.target.value))}>
                  {options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
                </NativeSelect>
              </div>
            ))}
            <div className="tw:grid tw:gap-1.5 tw:sm:col-span-2">
              <Label htmlFor="bk-arrival" className="tw:font-normal tw:text-muted-foreground">Callers are offered</Label>
              <NativeSelect id="bk-arrival" value={value.booking.arrivalWindowMinutes ?? 0} onChange={(e) => setBooking("arrivalWindowMinutes", Number(e.target.value))}>
                {ARRIVAL_WINDOW_OPTIONS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
              </NativeSelect>
              {value.booking.arrivalWindowMinutes ? <span className="tw:text-sm tw:text-muted-foreground">The whole window is held for one team member, and callers hear that the team arrives within it.</span> : null}
            </div>
          </div>
        </Field>
      )}
    </div>
  );
}

// ---------------------------------------------------------------------------
// Team (optional)
// ---------------------------------------------------------------------------
