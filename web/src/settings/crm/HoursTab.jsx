// Settings, Hours: the weekly hours and the holidays the AI receptionist and online booking keep to (sql/zella_business_settings.sql).
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Icon } from "@/Icon";
import { todayInput } from "../../businessTime";
import { Field } from "../../calendar/NewBooking";
import { useForm } from "../SettingsKit";
import { TINT } from "../../tasks/taskLook";
import { Act, Box, Confirm, Dot, FormPanel, MUTED, Menu, NOTE, Two, WIDE } from "./parts";
import { STALE, ask, same, settingsOf } from "./settingsApi";
import { DAY_NAMES, WEEK, hoursProblem, hoursWord, minutesOf, openState, rangeWords, rowsOf, weekOf } from "./settingsModel";

// Owner decision (3 Dec 2026): hours belong to the day they start on, so a closed date closes its own hours only
export const CARRY_OVER = "A shift that starts the day before still finishes.";
const TIME = "tw:h-11 tw:min-w-0 tw:flex-1 tw:max-sm:px-2 tw:sm:w-36 tw:sm:flex-none";

function Day({ d, ranges, set, off }) {
  const name = DAY_NAMES[d], put = (i, x) => set(ranges.map((r, j) => (j === i ? { ...r, ...x } : r)));
  return <div className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-start tw:gap-x-6 tw:gap-y-2 tw:py-2.5 tw:text-sm">
    <Label className="tw:flex tw:min-h-11 tw:w-36 tw:cursor-pointer tw:items-center tw:gap-4 tw:font-medium"><Switch checked={ranges.length > 0} disabled={off} onCheckedChange={(on) => set(on ? [{ opens: "09:00", closes: "17:00" }] : [])} />{name}</Label>
    {ranges.length ? <div className="tw:flex tw:flex-col tw:gap-2 tw:max-sm:order-last tw:max-sm:w-full">{ranges.map((r, i) => <div key={i} className="tw:flex tw:items-center tw:gap-2 tw:sm:gap-3"><Input type="time" className={TIME} disabled={off} value={r.opens} onChange={(e) => put(i, { opens: e.target.value })} aria-label={`${name}, opening time${i ? ` ${i + 1}` : ""}`} /><span className={MUTED}>to</span><Input type="time" className={TIME} disabled={off} value={r.closes} onChange={(e) => put(i, { closes: e.target.value })} aria-label={`${name}, closing time${i ? ` ${i + 1}` : ""}`} />
      {!off && ranges.length > 1 && <Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Remove time range ${i + 1}, ${name}`} onClick={() => set(ranges.filter((_, j) => j !== i))}><Icon name="close" size="sm" /></Button>}</div>)}</div> : <span className={cn("tw:flex tw:min-h-11 tw:items-center tw:max-sm:ms-auto", MUTED)}>Closed</span>}
    {ranges.length > 0 && <span className={cn("tw:ms-auto tw:flex tw:min-h-11 tw:items-center tw:gap-2 tw:tabular-nums", MUTED)}><span>{hoursWord(minutesOf(ranges))}</span>
      {!off && ranges.length < 6 && <Button type="button" variant="ghost" size="icon" className="tw:-me-3 tw:size-11 tw:text-foreground" title="Add time range" aria-label={`Add time range, ${name}`} onClick={() => set([...ranges, { opens: ranges.at(-1).closes, closes: "" }])}><Icon name="add" size="sm" /></Button>}</span>}</div>;
}

function Chart({ days, today }) {
  const all = WEEK.map((d) => [d, minutesOf(days[d])]), top = Math.max(720, ...all.map(([, m]) => m));
  return <><div role="img" aria-label={`Hours open each day: ${all.map(([d, m]) => `${DAY_NAMES[d]} ${m ? hoursWord(m) : "closed"}`).join(", ")}`} className="tw:flex tw:h-32 tw:items-end tw:gap-2 tw:pt-2">{all.map(([d, m]) => <span key={d} className="tw:flex tw:h-full tw:flex-1 tw:flex-col tw:items-center tw:justify-end tw:gap-2 tw:text-xs"><span className="tw:w-full tw:rounded-md" style={{ height: m ? `${Math.max(8, (m / top) * 80)}%` : "4px", background: d === today ? "var(--zella-live)" : m ? "var(--zella-primary-soft)" : "var(--zella-border)" }} /><span className={d === today ? "tw:font-semibold" : MUTED}>{DAY_NAMES[d].slice(0, 3)}</span></span>)}</div>
    <p className={NOTE}>{hoursWord(all.reduce((n, [, m]) => n + m, 0))} a week</p></>;
}

const shortDay = (day) => { const d = new Date(`${day}T12:00:00Z`), f = (o) => d.toLocaleDateString("en-US", { timeZone: "UTC", ...o }); return [f({ month: "short" }), f({ day: "numeric" }), f({ month: "short", day: "numeric", year: "numeric" })]; };
function ClosurePanel({ ctx, today, onClose }) {
  const id = useId(), [f, setF] = useState({ label: "", starts_on: "", ends_on: "", special: false, opens: "10:00", closes: "14:00" }), set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return <FormPanel id={id} title="Add holiday" verb="Add holiday" onClose={onClose} onDone={(m) => { onClose(); ctx.onNotice(m); ctx.reload(); }}
    check={() => (!f.label.trim() ? "Enter a name." : !f.starts_on ? "Choose a start date." : f.ends_on && f.ends_on < f.starts_on ? "The end date can't be before the start date." : f.special && (!f.opens || !f.closes) ? "Enter an opening and a closing time." : null)}
    work={async () => { await ask("zella_add_business_closure", { p_business_id: ctx.w.id, p_starts_on: f.starts_on, p_ends_on: f.ends_on || f.starts_on, p_label: f.label.trim(), p_opens: f.special ? f.opens : null, p_closes: f.special ? f.closes : null }); return "Holiday added."; }}>
    <Field id={`${id}n`} label="Name"><Input id={`${id}n`} className={WIDE} maxLength={80} value={f.label} onChange={set("label")} /></Field>
    <div className="tw:grid tw:grid-cols-2 tw:gap-3"><Field id={`${id}s`} label="Start date"><Input id={`${id}s`} type="date" className={WIDE} min={today} value={f.starts_on} onChange={set("starts_on")} /></Field><Field id={`${id}e`} label="End date"><Input id={`${id}e`} type="date" className={WIDE} min={f.starts_on || today} value={f.ends_on} onChange={set("ends_on")} /></Field></div>
    <Field id={`${id}h`} label="Hours" hint={f.special ? undefined : CARRY_OVER}><NativeSelect id={`${id}h`} className={WIDE} value={f.special ? "special" : "closed"} onChange={(e) => setF({ ...f, special: e.target.value === "special" })}><NativeSelectOption value="closed">Closed</NativeSelectOption><NativeSelectOption value="special">Special hours</NativeSelectOption></NativeSelect></Field>
    {f.special && <div className="tw:grid tw:grid-cols-2 tw:gap-3"><Field id={`${id}o`} label="Opening time"><Input id={`${id}o`} type="time" className={WIDE} value={f.opens} onChange={set("opens")} /></Field><Field id={`${id}c`} label="Closing time"><Input id={`${id}c`} type="time" className={WIDE} value={f.closes} onChange={set("closes")} /></Field></div>}</FormPanel>;
}

export function HoursTab({ ctx }) {
  const { w, s } = ctx, zone = s.business.timezone || w.timezone, form = useForm(weekOf(s.hours)), days = form.values, now = openState(s, zone, ctx.now), today = todayInput(zone, ctx.now), [adding, setAdding] = useState(false), [gone, setGone] = useState(null);
  const save = () => form.save(async (v) => {
    const wrong = hoursProblem(v); if (wrong) throw new Error(wrong);
    const latest = weekOf((await settingsOf(w)).hours);
    if (!same(latest, form.saved)) { form.rebase(latest); ctx.reload(); throw new Error(STALE); }
    await ask("zella_save_business_hours", { p_business_id: w.id, p_hours: rowsOf(v) }); ctx.reload();
  }, "Hours saved. Used from the next call.");
  return <><Two left={
    <Box title="Business hours" sub={s.hours.length ? "Appointments are offered only during these hours" : "Not set. Until hours are saved, callers aren't told when you are closed"} form={ctx.edit ? form : null} onSave={save}><div className="tw:divide-y tw:divide-border">{WEEK.map((d) => <Day key={d} d={d} ranges={days[d]} off={!ctx.edit || form.busy} set={(r) => form.setValues((v) => ({ ...v, [d]: r }))} />)}</div></Box>} right={<>
    <Box title="Today">{now ? <div className="tw:flex tw:items-center tw:gap-3"><Dot icon="storefront" tint={now.open ? "success" : "warning"} /><span className="tw:text-sm"><span className="tw:block tw:font-medium">{now.open ? "Open" : "Closed"}</span><span className={NOTE}>{now.words}</span></span></div> : <p className={cn("tw:m-0 tw:text-sm", MUTED)}>Hours not set</p>}<Chart days={days} today={new Date(`${today}T12:00:00Z`).getUTCDay()} /></Box>
    <Box title="Holidays" action={ctx.edit && <Act label="Add holiday" icon="add" onClick={() => setAdding(true)}>Add</Act>}>{s.closures.length ? <ul className="tw:m-0 tw:-my-2 tw:list-none tw:divide-y tw:divide-border tw:p-0">{s.closures.map((c) => { const [m, n] = shortDay(c.starts_on), end = c.ends_on !== c.starts_on && shortDay(c.ends_on)[2]; return <li key={c.id} className="tw:flex tw:items-center tw:gap-4 tw:py-3 tw:text-sm"><span className={cn("tw:flex tw:size-12 tw:shrink-0 tw:flex-col tw:items-center tw:justify-center tw:rounded-lg tw:leading-tight", c.opens ? TINT.warning : TINT.brand)}><span className="tw:text-xs">{m}</span><span className="tw:text-base tw:font-semibold">{n}</span></span><span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium tw:break-words">{c.label}</span><span className={cn(NOTE, "tw:block tw:pt-0.5")} title={c.opens ? undefined : CARRY_OVER}>{c.opens ? rangeWords(c.opens, c.closes) : "Closed"}{end ? `, until ${end}` : ""}</span></span>{ctx.edit && <Menu label={`Actions for ${c.label}`} items={[["Remove", () => setGone(c)]]} />}</li>; })}</ul> : <p className={cn("tw:m-0 tw:text-sm", MUTED)}>No upcoming holidays</p>}</Box></>} />
    {adding && <ClosurePanel ctx={ctx} today={today} onClose={() => setAdding(false)} />}
    {gone && <Confirm title={`Remove ${gone.label}?`} verb="Remove" onClose={() => setGone(null)} work={async () => { await ask("zella_delete_business_closure", { p_closure_id: gone.id }); return "Holiday removed."; }} onDone={(m) => { setGone(null); ctx.onNotice(m); ctx.reload(); }}>Regular business hours apply on {gone.ends_on === gone.starts_on ? "that day" : "those days"}.</Confirm>}</>;
}
