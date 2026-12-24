// Settings, Services: what customers can book, with its duration and price (zella_business_services_get and _save, sql/zella_voice_assistant.sql). The receptionist quotes a price only when there is one.
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { Input } from "@/components/ui/input";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { useLoad } from "../../BusinessShared";
import { languageNames } from "../../business/languagePlan";
import { makeTerm } from "../../businessWorkspace";
import { Field } from "../../calendar/NewBooking";
import { Act, Box, Bubble, Confirm, Dot, Facts, FormPanel, HEAD, Links, Loaded, MUTED, Menu, Two, WIDE } from "./parts";
import { STALE, ask, same } from "./settingsApi";
import { durationWord, serviceAnswer, serviceProblem } from "./settingsModel";

const TINTS = ["brand", "info", "warning", "success"], NEW = { name: "", duration_minutes: "", price: "", description: "" };
const get = (w) => ask("zella_business_services_get", { p_business_id: w.id });
// the list is saved as a whole, so it is saved only over the one on screen
async function saveList(ctx, list, seen, next) {
  if (!same((await get(ctx.w)).services ?? [], seen)) { list.reload(); throw new Error(STALE); }
  await ask("zella_business_services_save", { p_business_id: ctx.w.id, p_services: next });
}

function ServicePanel({ ctx, list, seen, at, word, onClose }) {
  const id = useId(), was = at === null ? NEW : seen[at], [f, setF] = useState({ ...NEW, ...was, duration_minutes: String(was.duration_minutes ?? "") }), set = (k) => (e) => setF({ ...f, [k]: e.target.value }), p = (k) => ({ id: id + k, value: f[k] ?? "", onChange: set(k) });
  return <FormPanel id={id} title={at === null ? `Add ${word}` : `Edit ${word}`} verb={at === null ? `Add ${word}` : "Save"} onClose={onClose} onDone={(m) => { onClose(); ctx.onNotice(m); list.reload(); }} check={() => serviceProblem(f, seen.filter((_, i) => i !== at))}
    work={async () => { const row = { ...was, name: f.name.trim(), duration_minutes: String(f.duration_minutes).trim() ? Number(f.duration_minutes) : null, price: f.price.trim(), description: f.description.trim() }; await saveList(ctx, list, seen, at === null ? [...seen, row] : seen.map((x, i) => (i === at ? row : x))); return at === null ? `${row.name} added.` : "Changes saved."; }}>
    <Field id={`${id}name`} label="Name"><Input className={WIDE} maxLength={120} {...p("name")} /></Field>
    <div className="tw:grid tw:grid-cols-2 tw:items-start tw:gap-3"><Field id={`${id}duration_minutes`} label="Duration, in minutes"><Input className={WIDE} inputMode="numeric" maxLength={3} {...p("duration_minutes")} /></Field><Field id={`${id}price`} label="Price" hint="Optional. Quoted only when entered."><Input className={WIDE} maxLength={60} {...p("price")} /></Field></div>
    <Field id={`${id}description`} label="Description"><Textarea rows={3} maxLength={600} {...p("description")} /></Field></FormPanel>;
}

const Rules = ({ ctx }) => {
  const load = useLoad(() => ask("zella_siva_page", { p_business_id: ctx.w.id }), [ctx.w.id]);
  return <Box title="Booking rules" action={<Act label={ctx.edit ? "Edit booking rules" : "View booking rules"} onClick={() => ctx.onGo("settings/receptionist/booking")}>{ctx.edit ? "Edit" : "View"}</Act>}><Loaded load={load} what="Booking rules">{(d) => { const r = d.live?.appointment_rules ?? {}, n = (v, one, many) => (v || v === 0 ? `${v} ${v === 1 ? one : many}` : "No limit"); return <Facts rows={[["Default duration", r.default_minutes ? durationWord(r.default_minutes) : ""], ["Buffer time", r.buffer_minutes ? durationWord(r.buffer_minutes) : "None"], ["Minimum notice", n(r.min_notice_hours, "hour", "hours")], ["Booking window", n(r.max_days_ahead, "day", "days")]]} />; }}</Loaded></Box>;
};
const Languages = ({ ctx }) => {
  const load = useLoad(() => ask("zella_business_language_get", { p_business_id: ctx.w.id }), [ctx.w.id]);
  return <Box title="Languages" action={<Act label="View languages" onClick={() => ctx.onGo("settings/receptionist/languages")}>View</Act>}><Loaded load={load} what="Languages">{(d) => { const all = d.catalog ?? [], extra = (d.extras ?? []).filter((c) => c !== d.primary); return <Facts rows={[["Primary", all.find((l) => l.code === d.primary)?.label ?? d.primary], ["Additional", extra.length ? languageNames(extra, all).join(", ") : "None"]]} />; }}</Loaded></Box>;
};

export function ServicesTab({ ctx }) {
  const list = useLoad(() => get(ctx.w), [ctx.w.id]), [open, setOpen] = useState(null), [gone, setGone] = useState(null), term = makeTerm(ctx.w), word = term("service").toLowerCase(), many = term("services"), seen = list.data?.services ?? [], edit = ctx.edit && Boolean(list.data?.can_edit), first = seen.find((s) => s.price) ?? seen[0];
  return <><Two left={<>
    <Box title={`${term("service")} catalog`} sub={list.data ? `${seen.length} ${seen.length === 1 ? word : many.toLowerCase()}` : undefined} action={edit && seen.length < 100 && <Act icon="add" onClick={() => setOpen({ at: null })}>{`Add ${word}`}</Act>}>
      <Loaded load={list} what={many} rows={5}>{() => (!seen.length ? <p className={cn("tw:m-0 tw:py-6 tw:text-center tw:text-sm", MUTED)}>{`No ${many.toLowerCase()} yet`}</p> : <Table><TableHeader><TableRow className="tw:hover:bg-transparent"><TableHead className={cn(HEAD, "tw:ps-0")}>{term("service")}</TableHead><TableHead className={cn(HEAD, "tw:max-sm:hidden")}>Duration</TableHead><TableHead className={HEAD}>Price</TableHead>{edit && <TableHead><span className="tw:sr-only">Actions</span></TableHead>}</TableRow></TableHeader>
        <TableBody>{seen.map((s, i) => <TableRow key={s.name}><TableCell className="tw:py-3 tw:ps-0 tw:whitespace-normal"><span className="tw:flex tw:items-center tw:gap-3"><Dot icon="sell" tint={TINTS[i % TINTS.length]} /><span className="tw:min-w-0"><span className="tw:block tw:font-medium tw:break-words">{s.name}</span><span className={cn("tw:block tw:text-xs tw:sm:hidden", MUTED)}>{durationWord(s.duration_minutes)}</span>{s.description && <span className={cn("tw:line-clamp-1 tw:text-xs tw:max-sm:hidden", MUTED)}>{s.description}</span>}</span></span></TableCell><TableCell className="tw:max-sm:hidden">{durationWord(s.duration_minutes) || "–"}</TableCell><TableCell className="tw:tabular-nums">{s.price || "–"}</TableCell>
          {edit && <TableCell className="tw:w-0 tw:pe-0"><Menu label={`Actions for ${s.name}`} items={[["Edit", () => setOpen({ at: i })], ["Remove", () => setGone(i)]]} /></TableCell>}</TableRow>)}</TableBody></Table>)}</Loaded></Box>
    <Links wide title="Related settings" ctx={ctx} items={[ctx.w.modules?.includes("tables") && ["Tables and seating", "settings/industry/tables"], ["Knowledge base", "knowledge"], ["Website sources", "settings/receptionist/website"], ["Test your AI receptionist", "settings/receptionist/testing"]]} /></>} right={<>
    <Rules ctx={ctx} />
    {first && <Box title="Call preview" sub="Based on your catalog"><div className="tw:flex tw:flex-col tw:gap-3"><Bubble>{`How much is a ${first.name.toLowerCase()}?`}</Bubble><Bubble mine>{serviceAnswer(first)}</Bubble></div></Box>}
    <Languages ctx={ctx} /></>} />
    {open && <ServicePanel ctx={ctx} list={list} seen={seen} at={open.at} word={word} onClose={() => setOpen(null)} />}
    {gone !== null && <Confirm title={`Remove ${seen[gone]?.name}?`} verb="Remove" onClose={() => setGone(null)} work={async () => { await saveList(ctx, list, seen, seen.filter((_, i) => i !== gone)); return `${seen[gone].name} removed.`; }} onDone={(m) => { setGone(null); ctx.onNotice(m); list.reload(); }}>It can no longer be booked. Existing appointments stay.</Confirm>}</>;
}
