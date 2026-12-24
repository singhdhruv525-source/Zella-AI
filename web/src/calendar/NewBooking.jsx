// A new booking, a time blocked, and choosing a time (D-376). Used from the Calendar, a person, a record, Home and a walk in. The open times are
// the database's own (zella_available_slots, and for tables zella_calendar_openings), so a time shown is a time that can be booked.
import { useEffect, useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { Icon } from "@/Icon";
import { friendly, useLoad } from "../BusinessShared";
import { personName } from "../BusinessUI";
import { formatDay, formatTime, todayInput, zonedDateTime } from "../businessTime";
import { makeTerm } from "../businessWorkspace";
import { FIELD } from "../calls/parts";
import { formatPhoneUs, formatTimeZone } from "../lib/format";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { todayConfig } from "../todayConfig";
import { H, SMALL } from "./parts";
import { REPEATS, dayStart, lengthWords, notYet, openTimes, repeatPlan, tableTimes } from "./calendarModel";
import { saveBooking } from "./saves";
import { addDays } from "../home/homeReads";

const LENGTHS = [15, 30, 45, 60, 90, 120, 180, 240], OTHER = "*";
const ASSETS = ["pets", "vehicles", "properties", "sites", "units", "equipment", "children"];

// Everything free that day for this length. table: this business seats people at tables
export function useOpenTimes({ workspace, day, minutes, staffId, tables, party, ignore }) {
  const tz = workspace.timezone;
  return useLoad(async () => {
    if (!day || day < todayInput(tz)) return [];
    if (tables?.length) {
      const { data, error } = await supabase.rpc("zella_calendar_openings", { p_business_id: workspace.id, p_day: day });
      if (notYet(error)) return null;
      if (error) throw error;
      return tableTimes(data ?? [], tables, party, minutes);
    }
    const end = new Date(dayStart(addDays(day, 1), tz).getTime() - 1), slots = [];
    let from = dayStart(day, tz);
    for (let page = 0; page < 8; page += 1) {   // the database answers 50 at a time
      const { data, error } = await supabase.rpc("zella_available_slots", { p_business_id: workspace.id, p_from: from.toISOString(), p_to: end.toISOString(), p_duration_minutes: minutes, p_staff_id: staffId || null, p_step_minutes: 30, p_limit: 50, ...(ignore ? { p_ignore_appointment: ignore } : {}) });
      if (error) throw error;
      slots.push(...data);
      const last = data.at(-1)?.slot_start;
      if (data.length < 50 || !last || new Date(last) <= from) break;
      from = new Date(last);
    }
    return openTimes(slots);
  }, [workspace.id, day, minutes, staffId, party, tables?.length ?? 0, ignore]);
}

// value: "HH:MM" on the business's clock, or "". custom: any other time, typed
export function TimeChoice({ times, tz, value, onPick, custom, onCustom }) {
  const id = useId(), clock = (at) => new Intl.DateTimeFormat("en-GB", { timeZone: tz, hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).format(new Date(at));
  return (
    <fieldset className="tw:m-0 tw:flex tw:min-w-0 tw:flex-col tw:gap-2 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:pb-2 tw:text-sm tw:font-medium">{custom ? "Start time" : "Available times"}</legend>
      {custom ? <div className={FIELD}><Label htmlFor={id} className="tw:sr-only">Start time</Label><Input id={id} type="time" value={value} onChange={(e) => onPick(e.target.value)} className={H} /></div>
        : times.error ? <p role="alert" className="tw:m-0 tw:text-sm">Available times didn't load. <Button type="button" variant="link" onClick={times.reload}>Try again</Button></p>
        : !times.data ? <p role="status" className={`tw:m-0 ${SMALL}`}>{times.loading ? "Loading available times…" : "Enter a time."}</p>
        : times.data.length ? <div aria-busy={times.loading} className="tw:grid tw:max-h-64 tw:grid-cols-3 tw:gap-2 tw:overflow-y-auto tw:p-0.5">{times.data.map((t) => <Button key={t.at} type="button" variant={clock(t.at) === value ? "default" : "outline"} aria-pressed={clock(t.at) === value} onClick={() => onPick(clock(t.at))}>{formatTime(t.at, tz)}</Button>)}</div>
        : <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground">No availability on this date. Choose another date.</p>}
      <Button type="button" variant="ghost" className="tw:self-start" onClick={() => { onPick(""); onCustom(!custom); }}>{custom ? "Show available times" : "Enter a custom time"}</Button>
    </fieldset>
  );
}

function PersonChoice({ workspace, term, value, onChange }) {
  const id = useId(), [words, setWords] = useState(""), [found, setFound] = useState({ rows: [] });
  useEffect(() => {
    const q = words.trim().replace(/[%*,()]/g, " ").trim();
    if (value || q.length < 2) { setFound({ rows: [] }); return undefined; }
    let live = true;
    const wait = setTimeout(async () => {
      const { data, error } = await supabase.from("customers").select("id, first_name, last_name, company_name, phone, email").eq("business_id", workspace.id).or(["first_name", "last_name", "company_name", "phone", "email"].map((f) => `${f}.ilike.*${q}*`).join(",")).limit(8);
      if (live) setFound({ q, rows: data ?? [], failed: Boolean(error) });
    }, 250);
    return () => { live = false; clearTimeout(wait); };
  }, [words, value, workspace.id]);
  if (value) return <div className="tw:flex tw:items-center tw:justify-between tw:gap-2"><div className="tw:min-w-0"><p className={`tw:m-0 ${SMALL}`}>{term("customer")}</p><p className="tw:m-0 tw:truncate tw:font-semibold">{personName(value) ?? value.company_name ?? "No name yet"}</p></div><Button type="button" variant="outline" onClick={() => { setWords(""); onChange(null); }}>Change</Button></div>;
  return (
    <div className={FIELD}><Label htmlFor={id}>{term("customer")}</Label><Input id={id} type="search" autoComplete="off" value={words} onChange={(e) => setWords(e.target.value)} placeholder="Search name, phone or email" className={H} />
      {found.failed ? <p role="alert" className="tw:m-0 tw:text-sm">The search didn't load. Try again.</p>
        : found.rows.length ? <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-0">{found.rows.map((p) => <li key={p.id}><Button type="button" variant="ghost" className="tw:h-auto tw:min-h-[var(--zella-tap-min)] tw:w-full tw:justify-between tw:gap-3" onClick={() => onChange(p)}><span className="tw:truncate">{personName(p) ?? p.company_name ?? "No name yet"}</span><span className={SMALL}>{p.phone ? formatPhoneUs(p.phone) : p.email}</span></Button></li>)}</ul>
        : found.q && <p role="status" className={`tw:m-0 ${SMALL}`}>No matches. You can continue without a selection.</p>}</div>
  );
}

export const Field = ({ id, label, hint, children }) => <div className={FIELD}><Label htmlFor={id}>{label}</Label>{children}{hint && <p className={`tw:m-0 ${SMALL}`}>{hint}</p>}</div>;
// what was asked before saving: the reason, and saying yes to it
export const AskFirst = ({ said, yes, onYes, verb }) => (!said ? null : said.refused ? <Notice tone="warning" icon="event_busy" role="alert" title={`Not ${verb}`}>{said.refused}</Notice>
  : <Notice tone="warning" icon="warning" role="alert" title="Scheduling conflict">{said.ask}<Label className="tw:mt-2 tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={yes} onCheckedChange={(v) => onYes(v === true)} />Continue with this time</Label></Notice>);

// The team, the rooms and the services a booking can name. Each is optional: not every business has them.
export function useBookingLists(workspace, can) {
  return useLoad(async () => {
    const read = (q) => q.then(({ data, error }) => { if (error && !["42P01", "PGRST205", "PGRST202", "42883"].includes(error.code)) throw error; return data; });
    const [staff, resources, services, tables] = await Promise.all([
      read(supabase.from("staff_members").select("id, name, title, color, working_hours, is_active").eq("business_id", workspace.id).eq("is_active", true).order("sort_order").order("name")),
      read(supabase.from("resources").select("id, name, kind, capacity").eq("business_id", workspace.id).eq("is_active", true).order("sort_order").order("name")),
      read(supabase.rpc("zella_business_services_get", { p_business_id: workspace.id })),
      can("tables") ? read(supabase.rpc("zella_tables", { p_business_id: workspace.id })) : null,
    ]);
    return { staff: staff ?? [], resources: resources ?? [], services: (services?.services ?? []).filter((s) => s.name), tables: (tables?.tables ?? []).filter((t) => t.active), turn: tables?.duration_minutes };
  }, [workspace.id, can("tables")]);
}

// initial: { customer, record, day, time, staffId, tableId }
export function NewBooking({ workspace, industry, can, initial = {}, overlap = false, onClose, onSaved }) {
  const tz = workspace.timezone, term = makeTerm(workspace), one = term("appointment").toLowerCase(), id = useId(), cfg = todayConfig(industry);
  const lists = useBookingLists(workspace, can), { staff = [], resources = [], services = [], tables = [], turn } = lists.data ?? {};
  const [person, setPerson] = useState(initial.customer ?? null), [service, setService] = useState(""), [title, setTitle] = useState(""), [length, setLength] = useState(null);
  const [day, setDay] = useState(initial.day ?? todayInput(tz)), [time, setTime] = useState(initial.time ?? ""), [custom, setCustom] = useState(Boolean(initial.time)), [staffId, setStaffId] = useState(initial.staffId ?? "");
  const [party, setParty] = useState(""), [uses, setUses] = useState([]), [place, setPlace] = useState(""), [notes, setNotes] = useState(""), [repeat, setRepeat] = useState(""), [more, setMore] = useState(false);
  const [record, setRecord] = useState(initial.record?.id ?? ""), [busy, setBusy] = useState(false), [said, setSaid] = useState(null), [yes, setYes] = useState(false), [agreed, setAgreed] = useState(false);   // agreed: already said yes to a break or a day off
  const picked = services.find((s) => s.name === service), minutes = length ?? (picked?.duration_minutes || (tables.length ? turn : null) || 30), guests = cfg.guests || tables.length > 0;
  const times = useOpenTimes({ workspace, day, minutes, staffId, tables, party: Number(party) || 0 });
  const change = (set) => (v) => { set(v); setSaid(null); setYes(false); setAgreed(false); };
  const mayRepeat = !tables.length && ["owner", "admin", "manager"].includes(workspace.role);
  // what it is for: a pet, a vehicle, a property of this person. Their only one is chosen for them, and said.
  const things = useLoad(async () => {
    if (!person) return initial.record ? [initial.record] : [];
    const { data: types, error } = await supabase.from("crm_record_types").select("key, singular").eq("business_id", workspace.id).eq("enabled", true).eq("appointment_link", true);
    if (error) throw error;
    if (!types.length) return initial.record ? [initial.record] : [];
    const { data, error: failed } = await supabase.from("crm_records").select("id, title, type_key").eq("business_id", workspace.id).eq("customer_id", person.id).in("type_key", types.map((t) => t.key)).is("archived_at", null).is("closed_at", null).order("title").limit(50);
    if (failed) throw failed;
    return [...(initial.record && !data.some((r) => r.id === initial.record.id) ? [initial.record] : []), ...data];
  }, [person?.id, workspace.id]);
  const assets = (things.data ?? []).filter((r) => ASSETS.includes(r.type_key)), only = assets.length === 1 && !initial.record ? assets[0] : null;
  const recordId = record || only?.id || "", plain = !services.length && guests, name = (plain ? term("appointment") : services.length && service !== OTHER ? service : title).trim();   // a table needs no service

  async function save(e) {
    e.preventDefault();
    if (!name) return setSaid({ refused: services.length && service !== OTHER ? "Choose a service." : "Enter a service." });
    if (!day || !time) return setSaid({ refused: "Choose a time." });
    if (guests && tables.length && !(Number(party) > 0)) return setSaid({ refused: `Enter how many ${term("customers").toLowerCase()}. A table is assigned by party size.` });
    const start = zonedDateTime(day, time, tz), end = new Date(start.getTime() + minutes * 60000), free = times.data?.find((t) => t.at === start.toISOString());
    // anyone: the first person free at that time takes it, so it never waits unassigned while someone is free
    const who = staffId || (!tables.length && free?.staff[0]?.[0]) || null;
    const fine = agreed || (yes && !said?.taken);
    setBusy(true); setAgreed(fine);
    const res = await saveBooking({ workspace, staff, yes: fine, over: yes && Boolean(said?.taken), overlap, row: {
      customer_id: person?.id ?? null, title: name, appointment_type: services.length && service !== OTHER ? service : null, start_time: start.toISOString(), end_time: end.toISOString(), staff_id: who,
      party_size: Number(party) > 0 ? Number(party) : null, location: place.trim() || null, description: notes.trim() || null, ...(recordId ? { record_id: recordId } : {}), ...(uses.length ? { resource_ids: uses } : {}), ...(initial.tableId ? { table_ids: [initial.tableId] } : {}) } });
    if (!res.id) { setBusy(false); setYes(false); return setSaid(res); }
    let words = `Booked for ${formatDay(start, tz)}, ${formatTime(start, tz)}.`;
    if (repeat) {
      const plan = await supabase.rpc("zella_recurring_save", { p_business_id: workspace.id, p_id: null, p_plan: repeatPlan(repeat, { day, time, minutes, title: name, service, customerId: person?.id, recordId, staffId: who, resourceIds: uses }) });
      const made = plan.error ? plan : await supabase.rpc("zella_recurring_generate", { p_business_id: workspace.id, p_plan_id: plan.data, p_through: null });
      words += plan.error ? " The recurring schedule wasn't saved. Add it in Recurring visits." : made.error ? " The recurring schedule is saved. Book the next dates in Recurring visits." : made.data?.booked ? ` ${made.data.booked} more scheduled in the next 4 weeks${made.data.skipped ? `, ${made.data.skipped} skipped due to conflicts` : ""}.` : " The recurring schedule is saved.";
    }
    setBusy(false);
    onSaved(words);
  }
  const Select = ({ value, onChange, options, label, fid }) => <Field id={fid} label={label}><NativeSelect id={fid} className={H} value={value} onChange={(e) => onChange(e.target.value)}>{options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></Field>;
  return (
    <Panel title={`New ${one}`} description={`Times are ${formatTimeZone(tz)}`} busy={busy} onClose={onClose} footer={<><Button type="submit" form={`${id}f`} disabled={busy || (Boolean(said?.ask) && !yes)}>{busy ? "Booking…" : time && day ? `Book for ${formatTime(zonedDateTime(day, time, tz), tz)}` : "Book"}</Button><Button variant="outline" disabled={busy} onClick={onClose}>Cancel</Button></>}>
      <form id={`${id}f`} onSubmit={save} className="tw:flex tw:flex-col tw:gap-4">
        <PersonChoice workspace={workspace} term={term} value={person} onChange={(p) => { setPerson(p); setRecord(""); }} />
        {(things.data ?? []).length > 0 && Select({ fid: `${id}r`, label: "Related record", value: recordId, onChange: setRecord, options: [["", "Not specified"], ...things.data.map((r) => [r.id, r.title])] })}
        {lists.error && <Notice tone="warning" icon="group" role="alert" title="Staff and services didn't load" action={<Button type="button" variant="outline" onClick={lists.reload}>Try again</Button>}>{lists.error}</Notice>}
        {services.length > 0 && Select({ fid: `${id}s`, label: "Service", value: service, onChange: (v) => { change(setService)(v); setLength(null); }, options: [["", "Choose a service"], ...services.map((s) => [s.name, [s.name, s.duration_minutes && lengthWords(Number(s.duration_minutes)), s.price].filter(Boolean).join(", ")]), [OTHER, "Other"]] })}
        {!plain && (!services.length || service === OTHER) && <Field id={`${id}t`} label="Service"><Input id={`${id}t`} value={title} maxLength={120} onChange={(e) => change(setTitle)(e.target.value)} className={H} /></Field>}
        {guests && <Field id={`${id}g`} label={term("customers")}><Input id={`${id}g`} type="number" inputMode="numeric" min="1" max="500" value={party} onChange={(e) => change(setParty)(e.target.value)} className={H} /></Field>}
        <div className="tw:grid tw:grid-cols-2 tw:gap-3">
          <Field id={`${id}d`} label="Date"><Input id={`${id}d`} type="date" value={day} onChange={(e) => { change(setDay)(e.target.value); if (!custom) setTime(""); }} className={H} /></Field>
          {Select({ fid: `${id}l`, label: "Duration", value: String(minutes), onChange: (v) => { change(setLength)(Number(v)); if (!custom) setTime(""); }, options: [...new Set([...LENGTHS, Number(minutes)])].sort((a, b) => a - b).map((m) => [String(m), lengthWords(m)]) })}
        </div>
        {staff.length > 0 && cfg.staffColumn && Select({ fid: `${id}w`, label: term("staff"), value: staffId, onChange: (v) => { change(setStaffId)(v); if (!custom) setTime(""); }, options: [["", "Any available"], ...staff.map((m) => [m.id, m.name])] })}
        <TimeChoice times={times} tz={tz} value={time} onPick={change(setTime)} custom={custom || (!times.loading && !times.error && times.data === null)} onCustom={setCustom} />
        {mayRepeat && Select({ fid: `${id}p`, label: "Repeats", value: repeat, onChange: setRepeat, options: REPEATS })}
        {more ? <>
          {resources.length > 0 && <fieldset className="tw:m-0 tw:flex tw:flex-col tw:border-0 tw:p-0"><legend className="tw:p-0 tw:text-sm tw:font-medium">Rooms and equipment</legend>{resources.map((r) => <Label key={r.id} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={uses.includes(r.id)} onCheckedChange={(v) => change(setUses)(v === true ? [...uses, r.id] : uses.filter((x) => x !== r.id))} />{r.name}</Label>)}</fieldset>}
          <Field id={`${id}a`} label="Location"><Input id={`${id}a`} value={place} maxLength={200} onChange={(e) => setPlace(e.target.value)} className={H} /></Field>
          <Field id={`${id}n`} label="Notes"><Textarea id={`${id}n`} rows={3} value={notes} maxLength={2000} onChange={(e) => setNotes(e.target.value)} /></Field>
        </> : <Button type="button" variant="ghost" className="tw:self-start" onClick={() => setMore(true)}><Icon name="add" size="sm" />More details</Button>}
        <AskFirst said={said} yes={yes} onYes={setYes} verb="booked" />
      </form>
    </Panel>
  );
}

const WHY = ["Lunch break", "Time off", "Holiday", "Training", "Meeting", "Closed", "Other"];
export function BlockTime({ workspace, staff = [], staffId = "", day, onClose, onSaved }) {
  const tz = workspace.timezone, term = makeTerm(workspace), id = useId();
  const [f, setF] = useState({ title: WHY[0], who: staffId, day: day ?? todayInput(tz), last: day ?? todayInput(tz), from: "12:00", to: "13:00", whole: false, note: "" }), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const set = (k) => (e) => { setProblem(""); setF((x) => ({ ...x, [k]: e.target.value, ...(k === "day" && x.last < e.target.value ? { last: e.target.value } : {}) })); };
  async function save(e) {
    e.preventDefault();
    if (!f.day || (f.whole ? !f.last || f.last < f.day : !f.from || !f.to)) return setProblem(f.whole ? "Choose the dates. The end date can't be before the start date." : "Choose a date, a start time and an end time.");
    const start = zonedDateTime(f.day, f.whole ? "00:00" : f.from, tz), end = f.whole ? dayStart(addDays(f.last, 1), tz) : zonedDateTime(f.day, f.to, tz);
    if (end <= start) return setProblem("The end time must be after the start time.");
    setBusy(true);
    const { data: { user } = {} } = await supabase.auth.getUser().catch(() => ({ data: {} }));
    const { error } = await supabase.from("blocked_times").insert({ business_id: workspace.id, staff_id: f.who || null, title: f.title, reason: f.note.trim() || null, start_time: start.toISOString(), end_time: end.toISOString(), all_day: f.whole, created_by: user?.id ?? null });
    setBusy(false);
    if (error) return setProblem(friendly(error));
    onSaved("Time blocked.");
  }
  return (
    <Panel title="Block time" description="Bookings aren't accepted during this time" busy={busy} onClose={onClose} footer={<><Button type="submit" form={`${id}f`} disabled={busy}>{busy ? "Saving…" : "Block time"}</Button><Button variant="outline" disabled={busy} onClick={onClose}>Cancel</Button></>}>
      <form id={`${id}f`} onSubmit={save} className="tw:flex tw:flex-col tw:gap-4">
        {staff.length > 0 && <Field id={`${id}w`} label={term("staff")}><NativeSelect id={`${id}w`} className={H} value={f.who} onChange={set("who")}><NativeSelectOption value="">All staff</NativeSelectOption>{staff.map((m) => <NativeSelectOption key={m.id} value={m.id}>{m.name}</NativeSelectOption>)}</NativeSelect></Field>}
        <Field id={`${id}r`} label="Reason"><NativeSelect id={`${id}r`} className={H} value={f.title} onChange={set("title")}>{WHY.map((w) => <NativeSelectOption key={w}>{w}</NativeSelectOption>)}</NativeSelect></Field>
        <Label className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={f.whole} onCheckedChange={(v) => setF({ ...f, whole: v === true })} />All day</Label>
        <Field id={`${id}d`} label={f.whole ? "Start date" : "Date"}><Input id={`${id}d`} type="date" value={f.day} onChange={set("day")} className={H} /></Field>
        {f.whole ? <Field id={`${id}l`} label="End date"><Input id={`${id}l`} type="date" min={f.day} value={f.last} onChange={set("last")} className={H} /></Field>
          : <div className="tw:grid tw:grid-cols-2 tw:gap-3"><Field id={`${id}a`} label="Start time"><Input id={`${id}a`} type="time" value={f.from} onChange={set("from")} className={H} /></Field><Field id={`${id}z`} label="End time"><Input id={`${id}z`} type="time" value={f.to} onChange={set("to")} className={H} /></Field></div>}
        <Field id={`${id}n`} label="Note (optional)"><Input id={`${id}n`} value={f.note} maxLength={300} onChange={set("note")} className={H} /></Field>
        {problem && <Notice tone="warning" icon="error" role="alert" title="Not saved">{problem}</Notice>}
      </form>
    </Panel>
  );
}
