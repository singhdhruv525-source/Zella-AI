// The Staff page's on call schedule (D-383): who after hours calls are transferred to. Read and saved through zella_on_call_* (sql/zella_on_call.sql), the
// phone numbers stay on the server. Owners and admins change it.
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { explain, useLoad } from "../BusinessShared";
import { todayInput, zonedDateTime } from "../businessTime";
import { Field } from "../calendar/NewBooking";
import { call } from "../siva/useDraft";
import { Panel } from "../tasks/TaskPanel";
import { Face, H, MUTED, NOTE, Who, soft } from "./parts";
import { DAYS, addDays, byWeekday, datesWords, refused, shiftWords } from "./staffModel";

const WIDE = "tw:h-11 tw:w-full", FULL = "tw:[&_[data-slot=native-select-wrapper]]:w-full", ORDER = [1, 2, 3, 4, 5, 6, 0], dayName = (n) => DAYS[(n + 6) % 7][1];
export const useOnCall = (id, key) => useLoad(() => call("zella_on_call_list", { p_business_id: id }), [id, key]);

// shift: one to change; cover: a temporary one
function ShiftPanel({ workspace, staff, shift, cover, tz, onClose, onSaved }) {
  const id = useId(), today = todayInput(tz), old = shift && cover ? { day: todayInput(tz, new Date(shift.starts_at)), last: todayInput(tz, new Date(shift.ends_at)) } : null;
  const [f, setF] = useState({ who: shift?.staff_id ?? staff.find((s) => s.has_phone)?.id ?? "", days: shift && !cover ? [shift.weekday] : [1, 2, 3, 4, 5], starts: shift?.starts ?? "18:00", ends: shift?.ends ?? "08:00", day: old?.day ?? today, last: old?.last ?? addDays(today, 1), note: shift?.note ?? "" });
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), [saved, setSaved] = useState([]), set = (k) => (e) => { setProblem(""); setF({ ...f, [k]: e.target.value }); };
  async function save(e) {
    e.preventDefault();
    if (!f.who) return setProblem("Choose a person with a phone number.");
    let rows;
    if (cover) {
      if (!f.day || !f.last || !f.starts || !f.ends) return setProblem("Choose the dates and times.");
      const from = zonedDateTime(f.day, f.starts, tz), to = zonedDateTime(f.last, f.ends, tz);
      if (to <= from) return setProblem("The end must be after the start.");
      if (to - from > 31 * 864e5) return setProblem("Temporary cover can be up to 31 days.");
      rows = [{ kind: "cover", staff_id: f.who, starts_at: from.toISOString(), ends_at: to.toISOString(), note: f.note, id: shift?.id }];
    } else {
      if (!f.days.length) return setProblem("Choose at least one day.");
      if (!f.starts || !f.ends || f.starts === f.ends) return setProblem("Choose a start time and a different end time.");
      rows = f.days.filter((d) => !saved.includes(d)).map((weekday) => ({ kind: "weekly", staff_id: f.who, weekday, starts: f.starts, ends: f.ends, note: f.note, id: shift?.id }));
    }
    setBusy(true); const done = [...saved];
    try { for (const r of rows) { await call("zella_on_call_save", { p_business_id: workspace.id, p_shift: r }); if (!cover) done.push(r.weekday); } onSaved(shift ? "Shift saved." : cover ? "Temporary cover added." : "Shift added."); }
    catch (err) { setSaved(done); setProblem(`${done.length > saved.length ? `${done.map(dayName).join(", ")} saved. The rest wasn't: ` : ""}${refused(err, explain)}`); setBusy(false); }
  }
  async function remove() { setBusy(true); try { await call("zella_on_call_delete", { p_business_id: workspace.id, p_shift_id: shift.id }); onSaved("Shift removed."); } catch (err) { setProblem(refused(err, explain)); setBusy(false); } }
  const next = !cover && f.ends < f.starts;
  return (
    <Panel title={shift ? "Edit shift" : cover ? "Add temporary cover" : "Add shift"} description={cover ? "Replaces the weekly schedule for that time" : "Repeats every week"} busy={busy} onClose={() => (saved.length ? onSaved("Some days were saved.") : onClose())} footer={<>{shift && <Button type="button" variant="outline" className={H} disabled={busy} onClick={remove}>Remove</Button>}{!shift && <Button type="button" variant="outline" className={H} disabled={busy} onClick={onClose}>Cancel</Button>}<Button type="submit" form={id} className={H} disabled={busy}>{busy ? "Saving…" : "Save"}</Button></>}>
      <form id={id} onSubmit={save} className={cn("tw:flex tw:flex-col tw:gap-4", FULL)}>
        <Field id={`${id}w`} label="Person" hint="Only people with a phone number can be on call."><NativeSelect id={`${id}w`} className={WIDE} value={f.who} onChange={set("who")}><NativeSelectOption value="">Choose</NativeSelectOption>{staff.map((s) => <NativeSelectOption key={s.id} value={s.id} disabled={!s.has_phone}>{s.name}{s.has_phone ? "" : " (no phone number)"}</NativeSelectOption>)}</NativeSelect></Field>
        {!cover && !shift && <fieldset className="tw:m-0 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:text-sm tw:font-medium">Days</legend><div className="tw:grid tw:grid-cols-2 tw:pt-1">{ORDER.map((d) => <Label key={d} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={f.days.includes(d)} disabled={saved.includes(d)} onCheckedChange={(v) => setF({ ...f, days: v === true ? [...f.days, d] : f.days.filter((x) => x !== d) })} />{dayName(d)}</Label>)}</div></fieldset>}
        {!cover && shift && <Field id={`${id}y`} label="Day"><NativeSelect id={`${id}y`} className={WIDE} value={f.days[0]} onChange={(e) => setF({ ...f, days: [Number(e.target.value)] })}>{ORDER.map((d) => <NativeSelectOption key={d} value={d}>{dayName(d)}</NativeSelectOption>)}</NativeSelect></Field>}
        <div className="tw:grid tw:grid-cols-2 tw:gap-3">{cover && <Field id={`${id}d`} label="Start date"><Input id={`${id}d`} type="date" className={WIDE} value={f.day} onChange={set("day")} /></Field>}<Field id={`${id}s`} label="Start time"><Input id={`${id}s`} type="time" className={WIDE} value={f.starts} onChange={set("starts")} /></Field>{cover && <Field id={`${id}l`} label="End date"><Input id={`${id}l`} type="date" min={f.day} className={WIDE} value={f.last} onChange={set("last")} /></Field>}<Field id={`${id}e`} label="End time" hint={next ? "Ends the next morning." : undefined}><Input id={`${id}e`} type="time" className={WIDE} value={f.ends} onChange={set("ends")} /></Field></div>
        <Field id={`${id}n`} label="Note (optional)"><Input id={`${id}n`} className={WIDE} maxLength={200} value={f.note} onChange={set("note")} /></Field>
        {problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
      </form>
    </Panel>
  );
}

export function OnCall({ workspace, page, tz, now, refreshKey, onNotice, stopped }) {
  const [bump, setBump] = useState(0), { data, error, reload } = useOnCall(workspace.id, `${refreshKey}:${bump}`), [open, setOpen] = useState(null), [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), id = useId();
  if (!data) return <Card><CardContent>{error ? <StateView state="error" title="The on call schedule didn't load" detail={error} onRetry={reload} /> : <StateView state="loading" rows={5} />}</CardContent></Card>;
  const can = data.can_edit && !stopped, colors = Object.fromEntries(page.people.map((p) => [p.id, p.color])), week = byWeekday(data.shifts), today = new Intl.DateTimeFormat("en-US", { timeZone: tz, weekday: "long" }).format(now), cover = data.shifts.filter((s) => s.kind === "cover"), any = week.some((d) => d.shifts.length);
  const done = (m) => { setOpen(null); onNotice(m); setBump((n) => n + 1); }, warn = (s) => (!s.staff_active ? "Inactive" : !s.has_phone ? "No phone number" : null);
  async function settings(next) { setBusy(true); setProblem(""); try { await call("zella_on_call_settings_save", { p_business_id: workspace.id, p_enabled: next.enabled, p_scope: next.scope }); onNotice("Saved."); setBump((n) => n + 1); } catch (e) { setProblem(refused(e, explain)); } finally { setBusy(false); } }
  return (
    <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_360px]">
      <Card className="tw:gap-4"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Weekly schedule</h2></CardTitle>{can && <CardAction className="tw:-mt-2.5 tw:-me-3"><Button type="button" variant="ghost" className={H} disabled={!data.staff.length} onClick={() => setOpen({})}>Add shift</Button></CardAction>}</CardHeader>
        <CardContent>{!any ? <StateView state="empty" title="No on call schedule yet" detail="Add who covers evenings and weekends." /> : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{week.map((d) => { const on = d.name === today; return <li key={d.n} className="tw:flex tw:items-start tw:gap-4 tw:text-sm"><span className={cn("tw:w-20 tw:shrink-0 tw:pt-4", on && "tw:font-semibold")}>{on ? "Today" : d.name}</span>
          <div className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-2">{!d.shifts.length ? <span className={cn("tw:flex tw:min-h-14 tw:items-center tw:rounded-xl tw:border tw:border-dashed tw:border-border tw:px-4", MUTED)}>No one on call</span> : d.shifts.map((s) => <span key={s.id} className={cn("tw:flex tw:min-w-0 tw:items-center tw:gap-3 tw:rounded-xl tw:py-2 tw:ps-3 tw:pe-1", on && "tw:bg-primary tw:text-primary-foreground")} style={on ? undefined : soft(colors[s.staff_id])}>
            <Face name={s.staff_name} color={colors[s.staff_id]} plain={!on} className="tw:size-9 tw:text-xs" /><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:truncate tw:font-semibold">{s.staff_name}</span><span className="tw:block tw:pt-0.5 tw:text-xs">{[shiftWords(s), warn(s), s.note].filter(Boolean).join(", ")}</span></span>{can && <Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Edit ${d.name}, ${s.staff_name}, ${shiftWords(s)}`} onClick={() => setOpen({ shift: s })}><Icon name="edit" size="sm" /></Button>}</span>)}</div></li>; })}</ul>}</CardContent></Card>
      <div className="tw:flex tw:min-w-0 tw:flex-col tw:gap-6">
        <Card className="tw:gap-3"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">After hours transfers</h2></CardTitle></CardHeader><CardContent className={cn("tw:flex tw:flex-col tw:gap-4", FULL)}>
          <Label htmlFor={`${id}t`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:justify-between tw:gap-4 tw:font-normal">Transfer calls to the person on call<Switch id={`${id}t`} checked={data.settings.enabled} disabled={!can || busy} onCheckedChange={(v) => settings({ ...data.settings, enabled: v })} /></Label>
          <Field id={`${id}c`} label="Calls to transfer"><NativeSelect id={`${id}c`} className={WIDE} value={data.settings.scope} disabled={!can || busy || !data.settings.enabled} onChange={(e) => settings({ ...data.settings, scope: e.target.value })}><NativeSelectOption value="emergencies_only">Emergencies only</NativeSelectOption><NativeSelectOption value="after_hours">All callers who ask for a person</NativeSelectOption></NativeSelect></Field>
          <p className={cn("tw:m-0", NOTE)}>{!data.settings.enabled ? "Off. After hours callers can leave a message." : data.now ? `${data.now.name} is on call now.` : "No one is on call right now."}</p>{problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}</CardContent></Card>
        <Card className="tw:gap-3"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">Temporary cover</h2></CardTitle>{can && <CardAction className="tw:-mt-2.5 tw:-me-3"><Button type="button" variant="ghost" className={H} aria-label="Add temporary cover" disabled={!data.staff.length} onClick={() => setOpen({ cover: true })}>Add</Button></CardAction>}</CardHeader><CardContent>
          {!cover.length ? <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No temporary cover.</p> : <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">{cover.map((s) => <li key={s.id} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-2 tw:text-sm"><Who name={s.staff_name} color={colors[s.staff_id]} note={[datesWords({ start: s.starts_at, end: s.ends_at }, tz), warn(s)].filter(Boolean).join(", ")} />{can && <Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Edit cover, ${s.staff_name}`} onClick={() => setOpen({ shift: s, cover: true })}><Icon name="edit" size="sm" /></Button>}</li>)}</ul>}
          <p className={cn("tw:m-0 tw:pt-3", NOTE)}>Replaces the weekly schedule for that time.</p></CardContent></Card>
        {!data.can_edit && <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Only an owner or admin can change the on call schedule.</p>}
      </div>
      {open && <ShiftPanel workspace={workspace} staff={data.staff} shift={open.shift} cover={open.cover} tz={tz} onClose={() => setOpen(null)} onSaved={done} />}
    </div>
  );
}

// beside the schedule: who is on call now, and the week ahead
export function OnCallNow({ workspace, page, now, tz, refreshKey, onAll }) {
  const { data } = useOnCall(workspace.id, refreshKey);
  if (!data?.settings.enabled || !data.shifts.length) return null;
  const colors = Object.fromEntries(page.people.map((p) => [p.id, p.color])), week = byWeekday(data.shifts), first = week.findIndex((d) => d.name === new Intl.DateTimeFormat("en-US", { timeZone: tz, weekday: "long" }).format(now)), ahead = [...week.slice(first), ...week.slice(0, first)], tonight = ahead[0].shifts.at(-1);
  return (
    <Card className="tw:gap-3"><CardHeader><CardTitle className="tw:text-base"><h2 className="tw:m-0 tw:text-base tw:font-semibold">{data.now ? "On call now" : "On call today"}</h2></CardTitle><CardAction className="tw:-mt-2.5 tw:-me-3"><Button type="button" variant="ghost" className={H} aria-label="View the on call schedule" onClick={onAll}>View</Button></CardAction></CardHeader><CardContent className="tw:flex tw:flex-col tw:gap-4">
      <div className="tw:rounded-xl tw:bg-primary tw:p-4 tw:text-sm tw:text-primary-foreground">{data.now ? <Who name={data.now.name} color={colors[data.now.staff_id]} note={data.now.via === "cover" ? "Temporary cover" : "Weekly schedule"} /> : tonight ? <Who name={tonight.staff_name} color={colors[tonight.staff_id]} note={shiftWords(tonight)} /> : "No one on call today"}</div>
      <ul className="tw:m-0 tw:flex tw:list-none tw:justify-between tw:p-0 tw:text-center tw:text-xs">{ahead.slice(1).map((d) => { const s = d.shifts.at(-1); return <li key={d.n}>{s ? <Face name={s.staff_name} color={colors[s.staff_id]} className="tw:size-9 tw:text-xs" /> : <span aria-hidden="true" className="tw:block tw:size-9 tw:rounded-full tw:border tw:border-dashed tw:border-border" />}<span className="tw:sr-only">{s ? s.staff_name : "No one"}, </span><span className={cn("tw:block tw:pt-1.5", MUTED)}>{d.name.slice(0, 3)}</span></li>; })}</ul></CardContent></Card>
  );
}
