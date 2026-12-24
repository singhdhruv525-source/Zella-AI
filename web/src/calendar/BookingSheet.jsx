// One booking, opened from the Calendar (D-376): what it is, who it is for, and what can be done with it. Everything is read and changed as the
// member (row security); a change shows only when the booking's state and the person's role allow it, and the database decides again.
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { BookingMessages } from "../BookingMessages";
import { changed, explain, noShowNotice, setCheckIn, useLoad } from "../BusinessShared";
import { formatDay, formatTime, todayInput, zonedDateTime } from "../businessTime";
import { makeTerm } from "../businessWorkspace";
import { whenWords } from "../calls/callWords";
import { canCall, canWrite } from "../clients/clientModel";
import { ContactLink } from "../crm/ContactLink";
import { Ask } from "../clients/parts";
import { formatPhoneUs } from "../lib/format";
import { yourTime } from "../lib/time";
import { PAYMENT_STOP_READ_ONLY } from "../paymentStop";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { bookingFields, todayConfig } from "../todayConfig";
import { AskFirst, Field, TimeChoice, useBookingLists, useOpenTimes } from "./NewBooking";
import { H, SMALL } from "./parts";
import { canMove, longWords, minutesOf, nameOf, personOf, stateOf } from "./calendarModel";
import { moveBooking } from "./saves";

const Fact = ({ icon, label, children }) => (children ? <div className="tw:flex tw:min-w-0 tw:gap-3"><Icon name={icon} size="sm" /><div className="tw:min-w-0"><dt className={SMALL}>{label}</dt><dd className="tw:m-0 tw:text-sm tw:font-medium tw:break-words tw:whitespace-pre-line">{children}</dd></div></div> : null);
const ICONS = { party_size: "group", staff: "badge", type: "work", location: "location_on", address: "location_on", notes: "sticky_note_2" };

// moving it, or booking a request: a person, a day, and a time that is open
function When({ workspace, b, staff, tables, term, overlap, asked, onDone, onClose }) {
  const tz = workspace.timezone, now = new Date(b.start_time), past = now < new Date();
  const [day, setDay] = useState(past ? todayInput(tz) : todayInput(tz, now)), [time, setTime] = useState(""), [custom, setCustom] = useState(false), [who, setWho] = useState(b.staff_id ?? "");
  const [busy, setBusy] = useState(false), [said, setSaid] = useState(null), [yes, setYes] = useState(false), [agreed, setAgreed] = useState(false);
  const minutes = minutesOf(b), times = useOpenTimes({ workspace, day, minutes, staffId: who, tables, party: b.party_size ?? 0, ignore: b.id }), id = `w${b.id.slice(0, 8)}`;
  const change = (set) => (v) => { set(v); setSaid(null); setYes(false); setAgreed(false); };
  async function save(e) {
    e.preventDefault();
    const start = zonedDateTime(day, time, tz), end = new Date(start.getTime() + minutes * 60000), free = times.data?.find((t) => t.at === start.toISOString()), fine = agreed || (yes && !said?.taken);
    setBusy(true); setAgreed(fine);
    let res;
    if (asked) { const { error } = await supabase.rpc("zella_confirm_requested_appointment", { p_appointment_id: b.id, p_start: start.toISOString(), p_duration_minutes: minutes, p_staff_id: who || null }); res = error ? { refused: /SLOT_TAKEN/.test(error.message) ? "This time isn't available. Choose another time." : explain(error) } : { id: b.id }; }
    else res = await moveBooking({ workspace, staff, booking: b, start, end, staffId: who || (b.staff_id ? "" : free?.staff[0]?.[0] ?? ""), yes: fine, over: yes && Boolean(said?.taken), overlap });
    setBusy(false);
    if (!res.id) { setYes(false); return setSaid(res); }
    onDone(`${asked ? "Booked for" : "Rescheduled to"} ${formatDay(start, tz)}, ${formatTime(start, tz)}.`);
  }
  return (
    <Panel title={asked ? "Choose a new time" : "Reschedule"} description={`${nameOf(b)}, now ${longWords(b, tz)}`} busy={busy} onClose={onClose} footer={<><Button type="submit" form={id} disabled={busy || !time || (Boolean(said?.ask) && !yes)}>{busy ? "Saving…" : asked ? "Confirm booking" : "Reschedule"}</Button><Button variant="outline" disabled={busy} onClick={onClose}>Back</Button></>}>
      <form id={id} onSubmit={save} className="tw:flex tw:flex-col tw:gap-4">
        <Field id={`${id}d`} label="Date"><Input id={`${id}d`} type="date" min={todayInput(tz)} value={day} onChange={(e) => { change(setDay)(e.target.value); if (!custom) setTime(""); }} className={H} /></Field>
        {staff.length > 0 && !tables.length && <Field id={`${id}s`} label={term("staff")}><NativeSelect id={`${id}s`} className={H} value={who} onChange={(e) => { change(setWho)(e.target.value); if (!custom) setTime(""); }}><NativeSelectOption value="">Any available</NativeSelectOption>{staff.map((m) => <NativeSelectOption key={m.id} value={m.id}>{m.name}</NativeSelectOption>)}</NativeSelect></Field>}
        <TimeChoice times={times} tz={tz} value={time} onPick={change(setTime)} custom={custom || (!times.loading && !times.error && times.data === null)} onCustom={setCustom} />
        <AskFirst said={said} yes={yes} onYes={setYes} verb={asked ? "booked" : "moved"} />
      </form>
    </Panel>
  );
}

// Rescheduling from another page (Home, Check ins): the same panel, with the team and the tables read first
export function Reschedule({ workspace, can = () => false, booking, person, onClose, onSaved }) {
  const lists = useBookingLists(workspace, can);
  if (!lists.data) return <Panel title="Reschedule" onClose={onClose}>{lists.error ? <StateView state="error" title="Staff didn't load" detail={lists.error} onRetry={lists.reload} retrying={lists.loading} /> : <StateView state="loading" rows={4} />}</Panel>;
  return <When workspace={workspace} b={{ ...booking, first_name: person?.first_name, last_name: person?.last_name, company_name: person?.company_name }} staff={lists.data.staff} tables={lists.data.tables} term={makeTerm(workspace)} onDone={onSaved} onClose={onClose} />;
}

function Edit({ row, workspace, industry, staff, term, onDone, onClose }) {
  const fields = Object.fromEntries(bookingFields(industry, term("staff")).map(([l, k]) => [k, l])), id = `e${row.id.slice(0, 8)}`;
  const [f, setF] = useState({ title: row.title ?? "", appointment_type: row.appointment_type ?? "", staff_id: row.staff_id ?? "", party_size: row.party_size ?? "", location: row.location ?? "", description: row.description ?? "", internal_notes: row.internal_notes ?? "" }), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  async function save(e) {
    e.preventDefault();
    const size = f.party_size === "" ? null : Number(f.party_size), next = { title: f.title.trim() || row.title, appointment_type: f.appointment_type.trim() || null, staff_id: f.staff_id || null, party_size: Number.isInteger(size) && size > 0 && size <= 500 ? size : null, location: f.location.trim() || null, description: f.description.trim() || null, internal_notes: f.internal_notes.trim() || null };
    const only = Object.fromEntries(Object.entries(next).filter(([k, v]) => v !== (row[k] ?? null)));   // what was changed, nothing else
    if (!Object.keys(only).length) return onClose();
    setBusy(true); setProblem("");
    const { error } = await changed(supabase.from("appointments").update({ ...only, updated_at: new Date().toISOString() }).eq("business_id", workspace.id).eq("id", row.id));
    setBusy(false);
    if (error) return setProblem(/SLOT_TAKEN/.test(error.message ?? "") ? "They are already booked at this time. Choose someone else, or reschedule." : explain(error));
    onDone("Details saved.");
  }
  const place = fields.location ?? fields.address;
  return (
    <Panel title="Edit details" busy={busy} onClose={onClose} footer={<><Button type="submit" form={id} disabled={busy}>{busy ? "Saving…" : "Save"}</Button><Button variant="outline" disabled={busy} onClick={onClose}>Back</Button></>}>
      <form id={id} onSubmit={save} className="tw:flex tw:flex-col tw:gap-4">
        <Field id={`${id}t`} label="Service"><Input id={`${id}t`} value={f.title} maxLength={120} onChange={set("title")} className={H} /></Field>
        {fields.type && <Field id={`${id}y`} label={fields.type}><Input id={`${id}y`} value={f.appointment_type} maxLength={80} onChange={set("appointment_type")} className={H} /></Field>}
        {staff.length > 0 && <Field id={`${id}s`} label={term("staff")}><NativeSelect id={`${id}s`} className={H} value={f.staff_id} onChange={set("staff_id")}><NativeSelectOption value="">Unassigned</NativeSelectOption>{staff.map((m) => <NativeSelectOption key={m.id} value={m.id}>{m.name}</NativeSelectOption>)}</NativeSelect></Field>}
        {fields.party_size && <Field id={`${id}g`} label={fields.party_size}><Input id={`${id}g`} type="number" min="1" max="500" value={f.party_size} onChange={set("party_size")} className={H} /></Field>}
        {place && <Field id={`${id}p`} label={place}><Input id={`${id}p`} value={f.location} maxLength={200} onChange={set("location")} className={H} /></Field>}
        <Field id={`${id}n`} label="Notes"><Textarea id={`${id}n`} rows={3} value={f.description} maxLength={2000} onChange={set("description")} /></Field>
        <Field id={`${id}i`} label="Internal note" hint="Visible to your team only."><Textarea id={`${id}i`} rows={2} value={f.internal_notes} maxLength={2000} onChange={set("internal_notes")} /></Field>
        {problem && <Notice tone="warning" icon="error" role="alert" title="Not saved">{problem}</Notice>}
      </form>
    </Panel>
  );
}

// b: the booking as the board has it. The rest is read when it opens.
export function BookingSheet({ workspace, industry, b, staff, tables, stopped, overlap, can, receptionist, onClose, onChanged, onNotice, onOpenPerson, onWrite, onGoCall }) {
  const tz = workspace.timezone, term = makeTerm(workspace), one = term("appointment").toLowerCase(), cfg = todayConfig(industry);
  const canEdit = workspace.role !== "viewer" && !stopped;
  const [mode, setMode] = useState(""), [busy, setBusy] = useState(""), [problem, setProblem] = useState("");
  const load = useLoad(async () => {
    const { data: row, error } = await supabase.from("appointments").select("*").eq("business_id", workspace.id).eq("id", b.id).maybeSingle();
    if (error) throw error;
    if (!row) throw new Error("This booking no longer exists.");
    const person = row.customer_id ? supabase.from("customers").select("id, first_name, last_name, company_name, phone, email, address, do_not_contact, do_not_call, do_not_sms, do_not_email").eq("business_id", workspace.id).eq("id", row.customer_id).maybeSingle() : { data: null };
    const about = [row.record_id, row.record_suggested_id].filter(Boolean);
    const [who, code, records, call] = await Promise.all([person, supabase.from("appointment_confirmation_codes").select("code").eq("appointment_id", b.id).limit(1), about.length ? supabase.from("crm_records").select("id, title").eq("business_id", workspace.id).in("id", about) : { data: [] },
      row.customer_id && can("calls") ? supabase.from("calls_view").select("id, created_at, ai_handled").eq("business_id", workspace.id).eq("customer_id", row.customer_id).lte("created_at", new Date(new Date(row.created_at).getTime() + 1800000).toISOString()).gte("created_at", new Date(new Date(row.created_at).getTime() - 7200000).toISOString()).order("created_at", { ascending: false }).limit(1) : { data: [] }]);
    if (who.error) throw who.error;
    // the codes and records are extra: without them the booking still opens, and says so
    return { row, person: who.data, code: code.error ? null : code.data?.[0]?.code ?? "", titles: records.error ? {} : Object.fromEntries(records.data.map((r) => [r.id, r.title])), call: call.error ? null : call.data?.[0] ?? null };
  }, [b.id, workspace.id]);
  const choices = useLoad(async () => {
    if (mode !== "for" || !load.data?.row.customer_id) return null;
    const { data: types, error } = await supabase.from("crm_record_types").select("key").eq("business_id", workspace.id).eq("enabled", true).eq("appointment_link", true);
    if (error) throw error;
    if (!types.length) return [];
    const { data, error: failed } = await supabase.from("crm_records").select("id, title").eq("business_id", workspace.id).eq("customer_id", load.data.row.customer_id).in("type_key", types.map((t) => t.key)).is("archived_at", null).order("title").limit(50);
    if (failed) throw failed;
    return data;
  }, [mode === "for", load.data?.row.customer_id]);
  const d = load.data, row = d?.row, live = row ? { ...b, ...row, planned: Boolean(row.metadata?.planned) } : b, [, state, tone] = stateOf(live, cfg.arrived);
  const asked = live.booking_state === "requested" && live.status !== "cancelled", planned = live.booking_state === "tentative" && live.planned, held = live.booking_state === "tentative" && !live.planned, movable = canMove(live), arrived = Boolean(live.checked_in_at), started = new Date(live.start_time) < new Date();
  const done = (words) => { onNotice(words); onChanged(); };
  async function run(name, work, words) {
    setBusy(name); setProblem("");
    let error;
    try { ({ error } = await work()); } catch (e) { error = e; }
    setBusy("");
    if (error) { setProblem(error.message === "NOT_CHANGED" ? "This booking was updated by someone else. Nothing was saved." : /SLOT_TAKEN/.test(error.message ?? "") ? "This time is no longer available. Choose another time." : explain(error)); load.reload(); return; }
    done(typeof words === "function" ? await words() : words);
  }
  const put = (values, only = (q) => q) => only(supabase.from("appointments").update({ ...values, updated_at: new Date().toISOString() }).eq("business_id", workspace.id).eq("id", b.id));
  const approve = () => run("approve", () => supabase.rpc("zella_confirm_requested_appointment", { p_appointment_id: b.id, p_start: live.start_time, p_duration_minutes: minutesOf(live), p_staff_id: live.staff_id ?? null }), "Approved and booked.");
  const cancel = () => { setMode(""); run("cancel", () => changed(put({ status: "cancelled", cancelled_at: new Date().toISOString() }, (q) => q.in("status", ["scheduled", "confirmed"]))), asked ? "Declined." : "Canceled."); };

  if (mode === "when" && row) return <When workspace={workspace} b={{ ...live, resource_ids: row.resource_ids }} staff={staff} tables={tables} term={term} overlap={overlap} asked={asked} onDone={done} onClose={() => setMode("")} />;
  if (mode === "edit" && row) return <Edit row={row} workspace={workspace} industry={industry} staff={staff} term={term} onDone={done} onClose={() => setMode("")} />;
  const person = d?.person, tableNames = tables.filter((t) => live.table_ids?.includes(t.id)).map((t) => t.name).join(", ");
  const values = { party_size: live.party_size && String(live.party_size), type: live.appointment_type !== live.title && live.appointment_type, location: tableNames || live.location, address: live.location || person?.address, notes: row?.description };
  const about = row?.record_id ?? row?.record_suggested_id;
  const history = !row ? [] : [[row.created_at, b.by_ai ? `Booked by ${receptionist}` : "Booked"], row.original_start_time && [row.rescheduled_at, `Rescheduled from ${formatDay(row.original_start_time, tz)}, ${formatTime(row.original_start_time, tz)}`], row.checked_in_at && [row.checked_in_at, cfg.arrived], row.cancelled_at && [row.cancelled_at, row.cancel_reason ? `Canceled: ${row.cancel_reason}` : "Canceled"], row.status === "completed" && [row.updated_at, "Completed"], row.status === "no_show" && [row.updated_at, "No show"]].filter((x) => x && x[0]).sort((x, y) => new Date(x[0]) - new Date(y[0]));
  const main = !canEdit || !row ? null : asked ? <><Button disabled={Boolean(busy)} onClick={approve}>{busy === "approve" ? "Booking…" : "Approve"}</Button><Button variant="outline" disabled={Boolean(busy)} onClick={() => setMode("when")}>Choose a new time</Button></>
    : planned && movable ? <><Button disabled={Boolean(busy)} onClick={() => run("confirm", () => changed(put({ booking_state: "confirmed", status: "confirmed" }, (q) => q.eq("booking_state", "tentative").in("status", ["scheduled", "confirmed"]))), "Confirmed.")}>Confirm</Button><Button variant="outline" disabled={Boolean(busy)} onClick={() => setMode("when")}>Reschedule</Button></>
    : movable && arrived ? <><Button disabled={Boolean(busy)} onClick={() => run("done", () => changed(put({ status: "completed" })), "Completed.")}><Icon name="task_alt" size="sm" />Mark as completed</Button><Button variant="outline" disabled={Boolean(busy)} onClick={() => run("undo", () => setCheckIn(b.id, false), "Undone.")}>Undo {cfg.arrived.toLowerCase()}</Button></>
    : movable ? <><Button disabled={Boolean(busy)} onClick={() => run("in", () => setCheckIn(b.id, true), `Marked as ${cfg.arrived.toLowerCase()}.`)}><Icon name="how_to_reg" size="sm" />Mark as {cfg.arrived.toLowerCase()}</Button><Button variant="outline" disabled={Boolean(busy)} onClick={() => setMode("when")}>Reschedule</Button></>
    : live.status === "no_show" ? <Button disabled={Boolean(busy)} onClick={() => setMode("when")}>Reschedule</Button> : null;
  return (
    <>
      <Panel title={nameOf(live)} description={`${personOf(b) ? `${live.title}, ` : ""}${longWords(live, tz)}${yourTime(live.start_time, tz) ? ` (${yourTime(live.start_time, tz)})` : ""}`} busy={Boolean(busy)} onClose={onClose} footer={main}>
        {load.error && !d ? <StateView state="error" title="This booking didn't load" detail={load.error} onRetry={load.reload} retrying={load.loading} /> : !d ? <StateView state="loading" rows={5} /> : <>
          <div className="tw:flex tw:flex-wrap tw:gap-2"><StatusBadge tone={tone}>{state}</StatusBadge>{b.by_ai && <StatusBadge>Booked by {receptionist}</StatusBadge>}{b.synced && <StatusBadge tone="success">Synced to calendar</StatusBadge>}</div>
          {problem && <Notice tone="warning" icon="error" role="alert" title="Not saved">{problem}</Notice>}
          {row.conflict_note && <Notice tone="warning" icon="warning" title="Scheduling conflict">{row.conflict_note}</Notice>}
          {held && <Notice tone="warning" icon="hourglass_top" title="Not confirmed">{row.hold_expires_at ? `On hold until ${formatTime(row.hold_expires_at, tz)}.` : "Awaiting confirmation."}</Notice>}
          {planned && movable && <Notice tone="info" icon="repeat" title="Planned">Created by a recurring schedule. The time is reserved. No message has been sent.</Notice>}
          {person && <div className="tw:grid tw:grid-cols-3 tw:gap-2">
            {canCall(person) && <Button asChild variant="outline"><ContactLink channel="call" id={person.id} to={person.phone}><Icon name="call" size="sm" />Call</ContactLink></Button>}
            {can("inbox") && canEdit && canWrite(person) && <Button variant="outline" onClick={() => onWrite(person.id)}><Icon name="sms" size="sm" />Message</Button>}
            <Button variant="outline" onClick={() => onOpenPerson(person.id)}><Icon name="person" size="sm" />Profile</Button></div>}
          <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:gap-4">
            {(staff.length > 0 && cfg.staffColumn) && <Fact icon="badge" label={term("staff")}>{live.staff_id ? staff.find((m) => m.id === live.staff_id)?.name ?? "Former team member" : "Unassigned"}</Fact>}
            {bookingFields(industry, term("staff")).filter(([, k]) => k !== "staff" && k !== "notes").map(([l, k]) => <Fact key={k} icon={ICONS[k]} label={l}>{values[k]}</Fact>)}
            <Fact icon="meeting_room" label="Room or equipment">{(b.resources ?? []).join(", ")}</Fact>{b.repeats && <Fact icon="repeat" label="Repeats">Yes</Fact>}
            <Fact icon="call" label="Phone">{person?.phone && formatPhoneUs(person.phone)}</Fact><Fact icon="key" label="Confirmation code">{d.code}</Fact>
            {about && <Fact icon="folder" label={row.record_id ? "Related record" : "Related record, not confirmed"}>{d.titles[about] ?? "Linked record"}</Fact>}
          </dl>
          {values.notes && <Fact icon="sticky_note_2" label="Notes">{values.notes}</Fact>}{row.internal_notes && <Fact icon="lock" label="Internal note">{row.internal_notes}</Fact>}
          {canEdit && row.customer_id && !asked && (mode === "for" ? (choices.error ? <p role="alert" className="tw:m-0 tw:text-sm">Their records didn't load. <Button variant="link" onClick={choices.reload}>Try again</Button></p> : !choices.data ? <p className={`tw:m-0 ${SMALL}`}>Loading…</p> : !choices.data.length ? <p className={`tw:m-0 ${SMALL}`}>No records to choose from.</p>
            : <Field id="b-for" label="Related record"><NativeSelect id="b-for" className={H} disabled={Boolean(busy)} value={row.record_id ?? ""} onChange={(e) => run("for", () => supabase.rpc("zella_set_appointment_record", { p_appointment_id: b.id, p_record_id: e.target.value || null }), "Saved.")}><NativeSelectOption value="">Not specified</NativeSelectOption>{choices.data.map((r) => <NativeSelectOption key={r.id} value={r.id}>{r.title}</NativeSelectOption>)}</NativeSelect></Field>)
            : about && !row.record_id && <div className="tw:flex tw:flex-wrap tw:gap-2"><Button variant="outline" disabled={Boolean(busy)} onClick={() => run("for", () => supabase.rpc("zella_confirm_appointment_record", { p_appointment_id: b.id }), "Confirmed.")}>Confirm {d.titles[about] ?? "this record"}</Button><Button variant="ghost" onClick={() => setMode("for")}>Change</Button></div>)}
          <section aria-label="Messages" className="tw:flex tw:flex-col tw:gap-3 tw:border-t tw:border-border tw:pt-4"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">Messages</h3><BookingMessages workspace={workspace} appt={row} tz={tz} term={term} /></section>
          <section aria-label="History" className="tw:flex tw:flex-col tw:gap-3 tw:border-t tw:border-border tw:pt-4"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">History</h3>
            <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{history.map(([at, words], i) => <li key={words} className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Icon name="history" size="sm" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:break-words">{words}</span><span className={SMALL}>{whenWords(at, tz)}</span></span>{i === 0 && b.by_ai && d.call && <Button variant="ghost" onClick={() => onGoCall(d.call.id)}>View call</Button>}</li>)}</ul></section>
          {canEdit ? <div className="tw:flex tw:flex-wrap tw:gap-2 tw:border-t tw:border-border tw:pt-3">
            {!asked && <Button variant="ghost" disabled={Boolean(busy)} onClick={() => setMode("edit")}>Edit details</Button>}
            {row.customer_id && !asked && !about && mode !== "for" && <Button variant="ghost" onClick={() => setMode("for")}>Link a record</Button>}
            {movable && !planned && !held && live.status === "scheduled" && <Button variant="ghost" disabled={Boolean(busy)} onClick={() => run("yes", () => changed(put({ status: "confirmed" })), "Confirmed.")}>Mark as confirmed</Button>}
            {movable && !arrived && started && <><Button variant="ghost" disabled={Boolean(busy)} onClick={() => run("done", () => changed(put({ status: "completed" })), "Completed.")}>Mark as completed</Button><Button variant="ghost" disabled={Boolean(busy)} onClick={() => run("none", () => changed(put({ status: "no_show" })), () => noShowNotice(b.id, nameOf(live), tz))}>Mark as no show</Button></>}
            {(movable || asked) && <Button variant="ghost" className="tw:text-[var(--zella-danger)]" disabled={Boolean(busy)} onClick={() => setMode("cancel")}>{asked ? "Decline" : `Cancel ${one}`}</Button>}</div>
            : <p className={`tw:m-0 ${SMALL}`}>{stopped ? PAYMENT_STOP_READ_ONLY : "You have view only access."}</p>}
        </>}
      </Panel>
      {mode === "cancel" && <Ask title={asked ? "Decline this request?" : `Cancel this ${one}?`} yes={asked ? "Decline" : `Cancel ${one}`} no="Go back" onNo={() => setMode("")} onYes={cancel}>{asked ? "The request will be closed. No message is sent." : `${nameOf(live)}, ${longWords(live, tz)}. The time becomes available again.`}</Ask>}
    </>
  );
}
