// Settings, Leads: who gets a new lead, what is asked, the website form and where leads come from (sql/zella_settings_system.sql). Owners, admins and managers change the rules and questions;
// forms and sources are for owners and admins. Row security decides again.
import { useId, useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Switch } from "@/components/ui/switch";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { sourceLabel, useLoad } from "../../BusinessShared";
import { dayRange } from "../../businessTime";
import { Field } from "../../calendar/NewBooking";
import { formatCount } from "../../lib/format";
import { supabase } from "../../supabase";
import { snippet } from "../BusinessLeadPanels";
import { Act, Box, Confirm, Facts, Flip, FormPanel, H, HEAD, Item, Links, Loaded, MUTED, Menu, Rows, Two, WIDE } from "./parts";
import { ask, read, write } from "./settingsApi";
import { LEAD_SOURCE, ROUTING, keyOf, qualifies, ruleThen, ruleWhen, sourceRows } from "./settingsModel";

const SOURCES = ["phone", "website", "website_chat", "google", "facebook", "instagram", "referral", "walk_in"], FILL = ["var(--zella-info)", "var(--zella-success)", "var(--zella-warning)", "var(--zella-live)"];
const LOOK = (r) => (r.set_priority ? ["priority_high", "brand"] : r.match?.source ? ["language", "info"] : ["rule", "warning"]);
const Pick = ({ id, value, onChange, options }) => <NativeSelect id={id} className={WIDE} value={value} onChange={onChange}>{options.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect>;
const None = ({ children }) => <p className={cn("tw:m-0 tw:text-sm", MUTED)}>{children}</p>;

function RulePanel({ ctx, rule, people, questions, next, onClose, onDone }) {
  const id = useId(), [k0, v0] = Object.entries(rule?.match?.answer_equals ?? {})[0] ?? ["", ""], [f, setF] = useState({ name: rule?.name ?? "", source: rule?.match?.source ?? "", keyword: rule?.match?.keyword ?? "", key: k0, answer: v0, assign_to: rule?.assign_to ?? "", set_priority: rule?.set_priority ?? "" }), set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const former = f.assign_to && !people.some((p) => p.user_id === f.assign_to) ? [[f.assign_to, "Former staff member"]] : [], asked = questions.map((q) => [q.key, q.question]), sources = SOURCES.includes(f.source) || !f.source ? SOURCES : [f.source, ...SOURCES];
  return <FormPanel id={id} title={rule ? "Edit rule" : "Add rule"} verb={rule ? "Save" : "Add rule"} description="Empty conditions match every lead." onClose={onClose} onDone={onDone}
    check={() => (!f.name.trim() ? "Enter a name." : f.key && !f.answer.trim() ? "Enter the answer to match." : !f.assign_to && !f.set_priority ? "Choose an assignee or a priority." : null)}
    work={async () => {
      const match = { ...rule?.match }, answers = { ...match.answer_equals }; delete match.source; delete match.keyword; delete match.answer_equals; delete answers[k0];
      if (f.key) answers[f.key] = f.answer.trim(); if (Object.keys(answers).length) match.answer_equals = answers; if (f.source) match.source = f.source; if (f.keyword.trim()) match.keyword = f.keyword.trim();
      const row = { name: f.name.trim(), match, assign_to: f.assign_to || null, set_priority: f.set_priority || null };
      await write(rule ? supabase.from("lead_rules").update(row).eq("id", rule.id).eq("business_id", ctx.w.id) : supabase.from("lead_rules").insert({ ...row, is_active: true, business_id: ctx.w.id, sort_order: next })); return rule ? "Changes saved." : "Rule added.";
    }}>
    <Field id={`${id}n`} label="Name"><Input id={`${id}n`} className={WIDE} maxLength={80} value={f.name} onChange={set("name")} /></Field>
    <Field id={`${id}s`} label="Lead source"><Pick id={`${id}s`} value={f.source} onChange={set("source")} options={[["", "Any source"], ...sources.map((s) => [s, sourceLabel(s)])]} /></Field>
    <Field id={`${id}k`} label="Notes contain"><Input id={`${id}k`} className={WIDE} maxLength={80} value={f.keyword} onChange={set("keyword")} /></Field>
    {asked.length > 0 && <Field id={`${id}q`} label="Question"><Pick id={`${id}q`} value={f.key} onChange={set("key")} options={[["", "Any answers"], ...(f.key && !asked.some(([k]) => k === f.key) ? [[f.key, f.key]] : []), ...asked]} /></Field>}
    {f.key && <Field id={`${id}a`} label="Answer"><Input id={`${id}a`} className={WIDE} maxLength={80} value={f.answer} onChange={set("answer")} /></Field>}
    <Field id={`${id}p`} label="Assign to"><Pick id={`${id}p`} value={f.assign_to} onChange={set("assign_to")} options={[["", "Default routing"], ...former, ...people.map((p) => [p.user_id, p.name])]} /></Field>
    <Field id={`${id}r`} label="Priority"><Pick id={`${id}r`} value={f.set_priority} onChange={set("set_priority")} options={[["", "No change"], ["high", "High"], ["urgent", "Urgent"]]} /></Field></FormPanel>;
}

function QuestionPanel({ ctx, q, all, onClose, onDone }) {
  const id = useId(), [f, setF] = useState({ question: q?.question ?? "", required: q?.required ?? false, is_active: q?.is_active ?? true, kind: q?.qualifies_when?.equals !== undefined ? "equals" : q?.qualifies_when?.min !== undefined ? "min" : "", value: String(q?.qualifies_when?.equals ?? q?.qualifies_when?.min ?? "") }), set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return <FormPanel id={id} title={q ? "Edit question" : "Add question"} verb={q ? "Save" : "Add question"} onClose={onClose} onDone={onDone}
    check={() => (!f.question.trim() ? "Enter a question." : f.kind === "min" && !/^\d+(\.\d+)?$/.test(f.value.trim()) ? "Enter a number." : f.kind && !f.value.trim() ? "Enter the qualifying answer." : null)}
    work={async () => {
      const row = { question: f.question.trim(), required: f.required, is_active: f.is_active, qualifies_when: !f.kind ? null : f.kind === "min" ? { min: Number(f.value) } : { equals: f.value.trim() } };
      await write(q ? supabase.from("lead_questions").update(row).eq("id", q.id).eq("business_id", ctx.w.id) : supabase.from("lead_questions").insert({ ...row, key: keyOf(row.question, all.map((x) => x.key)), business_id: ctx.w.id, sort_order: (all.at(-1)?.sort_order ?? 0) + 10 })); return q ? "Changes saved." : "Question added.";
    }}>
    <Field id={`${id}q`} label="Question"><Textarea id={`${id}q`} rows={2} maxLength={200} value={f.question} onChange={set("question")} /></Field>
    <Flip label="Required" checked={f.required} onCheckedChange={(required) => setF({ ...f, required })} />
    <Field id={`${id}k`} label="Qualifies when"><Pick id={`${id}k`} value={f.kind} onChange={set("kind")} options={[["", "Any answer"], ["equals", "Answer equals"], ["min", "Number is at least"]]} /></Field>
    {f.kind && <Field id={`${id}v`} label={f.kind === "min" ? "Minimum" : "Answer"}><Input id={`${id}v`} className={WIDE} maxLength={80} inputMode={f.kind === "min" ? "decimal" : undefined} value={f.value} onChange={set("value")} /></Field>}
    {q && <Flip label="Active" checked={f.is_active} onCheckedChange={(is_active) => setF({ ...f, is_active })} />}</FormPanel>;
}

function SitePanel({ ctx, form, onClose, onDone }) {
  const id = useId(), [f, setF] = useState({ name: form?.name ?? "", sites: (form?.allowed_origins ?? []).join("\n") }), list = f.sites.split(/[\s,]+/).filter(Boolean).map((x) => (/^https?:\/\//i.test(x) ? x : `https://${x}`));
  return <FormPanel id={id} title={form ? "Edit form" : "Add form"} verb={form ? "Save" : "Add form"} onClose={onClose} onDone={onDone} check={() => (!f.name.trim() ? "Enter a name." : !list.length ? "Enter at least one website." : null)}
    work={async () => {
      let id2 = form?.id;
      // the websites are checked by the save function, so a new form gets them in a second step
      if (!id2) { const key = await ask("zella_create_website_form", { p_business_id: ctx.w.id, p_name: f.name.trim(), p_allowed_origins: [] }); id2 = (await ask("zella_website_forms", { p_business_id: ctx.w.id })).find((x) => x.public_key === key)?.id; }
      await ask("zella_website_form_save", { p_form_id: id2, p_name: f.name.trim(), p_allowed_origins: list, p_enabled: form ? form.enabled : true }); return form ? "Changes saved." : "Form added.";
    }}>
    <Field id={`${id}n`} label="Name"><Input id={`${id}n`} className={WIDE} maxLength={80} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} /></Field>
    <Field id={`${id}s`} label="Allowed websites" hint="One per line. Submissions from other websites are refused."><Textarea id={`${id}s`} rows={3} value={f.sites} onChange={(e) => setF({ ...f, sites: e.target.value })} /></Field></FormPanel>;
}
function Forms({ ctx }) {
  const load = useLoad(() => ask("zella_website_forms", { p_business_id: ctx.w.id }), [ctx.w.id]), [open, setOpen] = useState(null), [busy, setBusy] = useState("");
  async function flip(f, on) { setBusy(f.id); try { await ask("zella_website_form_save", { p_form_id: f.id, p_name: f.name, p_allowed_origins: f.allowed_origins ?? [], p_enabled: on }); ctx.onNotice(on ? `${f.name} accepts submissions.` : `${f.name} is off.`); await load.reload(); } catch (e) { ctx.onNotice(e.message); } setBusy(""); }
  async function copy(f) { try { await navigator.clipboard.writeText(snippet(f.public_key)); ctx.onNotice("Embed code copied."); } catch { ctx.onNotice("The code couldn't be copied. Allow clipboard access and try again."); } }
  return <Box title="Website forms" action={ctx.edit && <Act label="Add website form" icon="add" onClick={() => setOpen({})}>Add</Act>}><Loaded load={load} what="Website forms">{(forms) => (!forms.length ? <None>No website forms</None> : <div className="tw:flex tw:flex-col tw:gap-6">{forms.map((f) => <div key={f.id} className="tw:flex tw:flex-col tw:gap-3">
    <Flip label={f.name} note={(f.allowed_origins ?? []).map((x) => x.replace(/^https?:\/\//, "")).join(", ") || "Any website"} checked={f.enabled} disabled={!ctx.edit || busy === f.id} onCheckedChange={(on) => flip(f, on)} />
    <div className="tw:flex tw:gap-2"><Button type="button" variant="outline" className={cn(H, "tw:flex-1")} aria-label={`Copy embed code for ${f.name}`} onClick={() => copy(f)}><Icon name="code" size="sm" />Copy embed code</Button>{ctx.edit && <Button type="button" variant="outline" className={H} aria-label={`Edit ${f.name}`} onClick={() => setOpen({ form: f })}>Edit</Button>}</div></div>)}</div>)}</Loaded>
    {open && <SitePanel ctx={ctx} form={open.form} onClose={() => setOpen(null)} onDone={(m) => { setOpen(null); ctx.onNotice(m); load.reload(); }} />}</Box>;
}

const PAGE = 1000, MOST = 10000;
function Sources({ ctx }) {
  const load = useLoad(async () => {
    const since = dayRange(ctx.w.timezone, -29).start.toISOString(), all = [];
    for (let from = 0; from < MOST; from += PAGE) { const page = await read(supabase.from("customers").select("id, source").eq("business_id", ctx.w.id).gte("created_at", since).order("id").range(from, from + PAGE - 1)); all.push(...page); if (page.length < PAGE) break; }
    return all;
  }, [ctx.w.id]);
  return <Box title="Lead sources" sub="Last 30 days" action={<Act label="View lead source report" onClick={() => ctx.onGo("settings/crm/leads")}>View report</Act>}><Loaded load={load} what="Lead sources" rows={3}>{(people) => { const rows = sourceRows(people, (k) => LEAD_SOURCE[k] ?? sourceLabel(k)), n = people.length; return !n ? <None>No new leads</None> : <><p className="tw:m-0 tw:text-3xl tw:font-semibold tw:tracking-tight tw:tabular-nums">{formatCount(n)}{n >= MOST ? "+" : ""} <span className={cn("tw:text-sm tw:font-normal tw:tracking-normal", MUTED)}>{n === 1 ? "lead" : "leads"}</span></p>
    <span aria-hidden="true" className="tw:flex tw:h-2 tw:gap-1">{rows.map(([l, v], i) => <span key={l} className="tw:rounded-full" style={{ flex: v, background: FILL[i] }} />)}</span>
    <dl className="tw:m-0 tw:flex tw:flex-col tw:gap-3 tw:text-sm">{rows.map(([l, v], i) => <div key={l} className="tw:flex tw:items-center tw:gap-3"><span aria-hidden="true" className="tw:size-2 tw:rounded-full" style={{ background: FILL[i] }} /><dt className="tw:flex-1">{l}</dt><dd className="tw:m-0 tw:tabular-nums">{formatCount(v)}</dd></div>)}</dl></>; }}</Loaded></Box>;
}

export function LeadsTab({ ctx }) {
  const { w } = ctx, id = w.id, edit = ctx.lead && !ctx.stopped, [panel, setPanel] = useState(null), [busy, setBusy] = useState(false);
  const load = useLoad(async () => {
    const [rules, questions, people, routing] = await Promise.all([read(supabase.from("lead_rules").select("id, name, sort_order, match, assign_to, set_priority, is_active").eq("business_id", id).order("sort_order").order("created_at")), read(supabase.from("lead_questions").select("id, key, question, required, qualifies_when, sort_order, is_active").eq("business_id", id).order("sort_order")),
      ask("zella_team_roster", { p_business_id: id }).then((r) => (Array.isArray(r) ? r : [])), read(supabase.from("assignment_rules").select("mode").eq("business_id", id).limit(1))]);
    return { rules, questions, people, mode: routing?.[0]?.mode ?? "round_robin" };
  }, [id]);
  const done = (m) => { setPanel(null); if (m) ctx.onNotice(m); load.reload(); };
  async function act(work, said) { if (busy) return; setBusy(true); try { await work(); if (said) ctx.onNotice(said); } catch (e) { ctx.onNotice(e.message); } await load.reload(); setBusy(false); }
  const flip = (r, on) => act(() => write(supabase.from("lead_rules").update({ is_active: on }).eq("id", r.id).eq("business_id", id)), `${r.name} is ${on ? "on" : "off"}.`);
  // the whole list is numbered again, so two rules never share a place
  const move = (rules, i, by) => act(async () => { const order = rules.map((r) => r.id); [order[i], order[i + by]] = [order[i + by], order[i]]; for (const [n, x] of order.entries()) await write(supabase.from("lead_rules").update({ sort_order: (n + 1) * 10 }).eq("id", x).eq("business_id", id)); });
  const d = load.data, names = Object.fromEntries((d?.people ?? []).map((p) => [p.user_id, p.name]));
  return <><Two left={<>
    <Box title="Lead routing" sub="Rules run in order. The first match assigns the lead" action={edit && d && <Act icon="add" onClick={() => setPanel({ kind: "rule" })}>Add rule</Act>}><Loaded load={load} what="Lead routing" rows={3}>{({ rules, questions, mode }) => <Rows>
      {rules.map((r, i) => { const [icon, tint] = LOOK(r); return <Item key={r.id} icon={icon} tint={tint} title={r.name} note={`${ruleWhen(r.match, questions)}. ${ruleThen(r, names)}`}><Switch checked={r.is_active} disabled={!edit || busy} aria-label={r.name} onCheckedChange={(on) => flip(r, on)} />{edit && <Menu label={`Actions for ${r.name}`} items={[["Edit", () => setPanel({ kind: "rule", rule: r })], i > 0 && ["Move up", () => move(rules, i, -1), busy], i < rules.length - 1 && ["Move down", () => move(rules, i, 1), busy], ["Delete", () => setPanel({ kind: "gone", what: "lead_rules", row: r, title: r.name })]]} />}</Item>; })}
      <Item icon="group" tint="success" title={rules.length ? "All other leads" : "All leads"} note={ROUTING[mode] ?? ROUTING.round_robin}><Button type="button" variant="ghost" className={cn(H, "tw:-me-3 tw:px-3")} aria-label={ctx.edit ? "Edit default routing" : "View default routing"} onClick={() => ctx.onGo("settings/team/assignment")}>{ctx.edit ? "Edit" : "View"}</Button></Item></Rows>}</Loaded></Box>
    <Box title="Qualification questions" sub="A lead is qualified when every required answer matches" action={edit && d && <Act icon="add" onClick={() => setPanel({ kind: "question" })}>Add question</Act>}><Loaded load={load} what="Qualification questions" rows={3}>{({ questions }) => (!questions.length ? <None>No questions</None> : <Table><TableHeader><TableRow className="tw:hover:bg-transparent"><TableHead className={cn(HEAD, "tw:ps-0")}>Question</TableHead><TableHead className={HEAD}>Response</TableHead><TableHead className={cn(HEAD, "tw:max-sm:hidden")}>Qualifies when</TableHead>{edit && <TableHead><span className="tw:sr-only">Actions</span></TableHead>}</TableRow></TableHeader>
      <TableBody>{questions.map((q) => <TableRow key={q.id}><TableCell className="tw:py-3 tw:ps-0 tw:font-medium tw:whitespace-normal">{q.question}</TableCell><TableCell>{!q.is_active ? "Inactive" : q.required ? "Required" : "Optional"}</TableCell><TableCell className="tw:max-sm:hidden">{qualifies(q)}</TableCell>{edit && <TableCell className="tw:w-0 tw:pe-0"><Menu label={`Actions for ${q.question}`} items={[["Edit", () => setPanel({ kind: "question", q })], ["Delete", () => setPanel({ kind: "gone", what: "lead_questions", row: q, title: q.question })]]} /></TableCell>}</TableRow>)}</TableBody></Table>)}</Loaded></Box>
    <Links wide title="Related settings" ctx={ctx} items={[["Records and duplicates", "settings/crm/records"], ctx.manage && ["Import and export", "settings/crm/export"]]} /></>} right={<>
    {ctx.manage && <Sources ctx={ctx} />}{ctx.manage && <Forms ctx={ctx} />}
    <Box title="Custom fields" action={<Act label={ctx.lead ? "Edit custom fields" : "View custom fields"} onClick={() => ctx.onGo("settings/crm/fields")}>Edit</Act>}>{ctx.records.error ? <None>{ctx.records.error}</None> : !ctx.records.loaded ? <None>…</None> : ctx.records.types.length ? <Facts rows={ctx.records.types.map((t) => [t.plural, `${t.fields?.length ?? 0} ${t.fields?.length === 1 ? "field" : "fields"}`])} /> : <None>No custom fields</None>}</Box></>} />
    {panel?.kind === "rule" && <RulePanel ctx={ctx} rule={panel.rule} people={d.people} questions={d.questions} next={(d.rules.at(-1)?.sort_order ?? 0) + 10} onClose={() => setPanel(null)} onDone={done} />}
    {panel?.kind === "question" && <QuestionPanel ctx={ctx} q={panel.q} all={d.questions} onClose={() => setPanel(null)} onDone={done} />}
    {panel?.kind === "gone" && <Confirm title={`Delete “${panel.title}”?`} verb="Delete" onClose={() => setPanel(null)} onDone={done} work={async () => { await write(supabase.from(panel.what).delete().eq("id", panel.row.id).eq("business_id", id)); return "Deleted."; }}>{panel.what === "lead_rules" ? "Leads already assigned keep their assignee and priority." : "Answers already saved on leads stay."}</Confirm>}</>;
}
