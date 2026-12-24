// The receptionist's page, Knowledge base (D-380; D-276): the questions nobody could answer, the answers it may give, the plan's words and the website it reads. The whole team
// opens it: an owner, admin or manager approves, staff suggest a draft, a viewer reads. The database checks each answer as it is saved.
import { useId, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { InputGroup, InputGroupAddon, InputGroupInput } from "@/components/ui/input-group";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { changed, friendly, orThrow, useLoad } from "../BusinessShared";
import { formatDay, timeAgo } from "../businessTime";
import { Ask } from "../clients/parts";
import { gapActions, itemActions, knowledgeAccess } from "../knowledgeRoles.js";
import { formatCount } from "../lib/format";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { Box, Columns, Dot, H, InSettings, List, MUTED, NOTE, Tag, TextButton } from "./parts";
import { call } from "./useDraft";

export const KINDS = [["faq", "Questions"], ["service", "Services"], ["policy", "Policies"], ["hours", "Opening hours"], ["other", "Other"]];
const KIND = Object.fromEntries(KINDS), PAGE = 20;
const STATUS = { processing: ["Being checked", "warning"], draft: ["Needs approval", "warning"], failed: ["Needs attention", "danger"] };
const SAYS = { KNOWLEDGE_TITLE_EMPTY: "Give it a title.", KNOWLEDGE_ANSWER_EMPTY: "Write the answer.", KNOWLEDGE_ANSWER_TOO_LONG: "Keep the answer under 4,000 characters.",
  KNOWLEDGE_LIMIT: "This would go over the words in your plan. Shorten or remove an answer, or upgrade your plan. Nothing was saved.", NOT_ALLOWED: "Only an owner, admin or manager can approve an answer." };
const say = (e) => SAYS[Object.keys(SAYS).find((k) => String(e?.message ?? "").includes(k))] ?? friendly(e);
export const asked = (n) => `Asked ${n === 1 ? "once" : `${n} times`}`;
// the questions waiting for an answer, the ones asked most first
export const useGaps = (businessId, key) => useLoad(async () => orThrow(await supabase.from("knowledge_gaps").select("id, question, times_asked, last_asked_at, suggested_title, suggested_answer, suggested_kind, suggestion_source, suggestion_confidence").eq("business_id", businessId).eq("status", "open").order("times_asked", { ascending: false }).order("last_asked_at", { ascending: false }).limit(100)), [businessId, key]);

// one answer: a question's, a new one or a change. gap, item: what it is about
export function AnswerPanel({ workspace, gap, item, onClose, onSaved }) {
  const id = useId(), { approve } = knowledgeAccess(workspace.role), draft = item?.status === "draft" || !approve, [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  const [f, setF] = useState({ title: item?.title ?? gap?.suggested_title ?? gap?.question.slice(0, 60) ?? "", kind: item?.kind ?? gap?.suggested_kind ?? "faq", question: item?.question ?? gap?.question ?? "", answer: item?.answer ?? gap?.suggested_answer ?? "" });
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  async function save(e) {
    e.preventDefault(); const v = { title: f.title.trim(), kind: f.kind, question: f.question.trim() || null, answer: f.answer.trim() };
    if (!v.title) return setProblem("Give it a title."); if (!v.answer) return setProblem("Write the answer.");
    setBusy(true); setProblem("");
    const { error } = gap && approve ? await supabase.rpc("zella_answer_knowledge_gap", { p_gap_id: gap.id, p_answer: v.answer, p_kind: v.kind, p_title: v.title })
      : item ? await changed(supabase.from("knowledge_items").update(v).eq("id", item.id)) : await supabase.from("knowledge_items").insert({ ...v, business_id: workspace.id, status: approve ? "processing" : "draft" });
    if (error) { setProblem(say(error)); return setBusy(false); }
    onSaved(draft ? "Saved. It is used once an owner, admin or manager approves it." : "Saved. It is used from the next call.");
  }
  return (
    <Panel title={gap ? (approve ? "Answer a question" : "Suggest an answer") : item ? "Edit answer" : approve ? "Add answer" : "Suggest an answer"} description={gap ? `${gap.question} ${asked(gap.times_asked)}.` : undefined} busy={busy} onClose={onClose}
      footer={<><Button type="button" variant="outline" className={H} disabled={busy} onClick={onClose}>Cancel</Button><Button type="submit" form={id} className={H} disabled={busy}>{busy ? "Saving…" : draft ? "Save draft" : "Save"}</Button></>}>
      <form id={id} className="tw:flex tw:flex-col tw:gap-4" onSubmit={save}>
        {problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
        {gap?.suggested_answer && <Notice icon="auto_awesome">Drafted from {gap.suggestion_source || "your information"}. {gap.suggestion_confidence === "low" ? "Check the facts before you save it." : "Check it before you save it."}</Notice>}
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}t`}>Title</Label><Input id={`${id}t`} className={H} maxLength={120} value={f.title} onChange={set("title")} /></div>
        <div className="tw:flex tw:flex-col tw:gap-2 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Label htmlFor={`${id}k`}>Category</Label><NativeSelect id={`${id}k`} className={`${H} tw:w-full`} value={f.kind} onChange={set("kind")}>{KINDS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></div>
        {!gap && <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}q`}>Question</Label><Input id={`${id}q`} className={H} maxLength={300} value={f.question} onChange={set("question")} aria-describedby={`${id}qn`} /><p id={`${id}qn`} className={NOTE}>Optional. How a caller would ask it.</p></div>}
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}a`}>Answer</Label><Textarea id={`${id}a`} rows={6} maxLength={4000} value={f.answer} onChange={set("answer")} /></div>
      </form>
    </Panel>
  );
}

export function Knowledge({ workspace, base, name, gaps, refreshKey, onAnswer, onEdit, onGo, onNotice, onChanged }) {
  const role = workspace.role, { approve, suggest } = knowledgeAccess(role), tz = workspace.timezone;
  const [words, setWords] = useState(""), [kind, setKind] = useState(""), [shown, setShown] = useState(PAGE), [busy, setBusy] = useState(""), [problem, setProblem] = useState(""), [removing, setRemoving] = useState(null), [all, setAll] = useState(false);
  const items = useLoad(async () => orThrow(await supabase.from("knowledge_items").select("id, title, kind, question, answer, status, error, version, updated_at").eq("business_id", workspace.id).neq("status", "archived").order("updated_at", { ascending: false }).limit(500)), [workspace.id, refreshKey]);
  const usage = useLoad(() => (approve ? call("zella_knowledge_usage", { p_business_id: workspace.id }) : null), [workspace.id, refreshKey, approve]);
  const site = useLoad(() => (approve ? call("zella_website_status", { p_business_id: workspace.id }) : null), [workspace.id, refreshKey, approve]);
  async function run(key, work, said) { setBusy(key); setProblem(""); const { error } = await work(); setBusy(""); if (error) return setProblem(say(error)); onNotice(said); onChanged(); }
  const put = (i, status) => () => changed(supabase.from("knowledge_items").update({ status }).eq("id", i.id));
  const find = words.trim().toLowerCase(), rows = (items.data ?? []).filter((i) => (!kind || i.kind === kind) && (!find || [i.title, i.question, i.answer].some((t) => t?.toLowerCase().includes(find))));
  const open = gaps.data ?? [], may = gapActions(role), u = usage.data;
  return (<>
    <Columns left={<>
      {problem && <Notice tone="warning" icon="error" role="alert">{problem}</Notice>}
      <Box title="Unanswered questions" sub={`Questions ${name} had no approved answer for`}>
        {gaps.error && !gaps.data ? <StateView state="error" title="The questions didn't load" onRetry={gaps.reload} /> : !gaps.data ? <StateView state="loading" rows={2} /> : !open.length ? <p className={`tw:m-0 tw:text-sm ${MUTED}`}>No questions waiting.</p> : <>
          <List className="tw:-my-2">{open.slice(0, all ? 100 : 5).map((g) => <li key={g.id} className="tw:flex tw:min-h-16 tw:flex-wrap tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon="help" tint="warning" /><span className="tw:min-w-0 tw:flex-1 tw:basis-40 tw:break-words">{g.question}<span className={`${NOTE} tw:block tw:pt-0.5`}>{asked(g.times_asked)}, last {timeAgo(g.last_asked_at)}</span></span>
            <span className="tw:flex tw:gap-1">{may.includes("dismiss") && <TextButton disabled={Boolean(busy)} aria-label={`Dismiss: ${g.question}`} onClick={() => run(g.id, () => supabase.rpc("zella_dismiss_knowledge_gap", { p_gap_id: g.id }), "Question dismissed.")}>Dismiss</TextButton>}{may.length > 0 && <Button type="button" variant="outline" className={H} aria-label={`${approve ? "Answer" : "Suggest an answer"}: ${g.question}`} onClick={() => onAnswer(g)}>{approve ? "Answer" : "Suggest"}</Button>}</span></li>)}</List>
          {open.length > 5 && <Button type="button" variant="outline" className={H} aria-expanded={all} onClick={() => setAll(!all)}>{all ? "Show fewer" : `Show all ${open.length} questions`}</Button>}</>}
      </Box>
      <Box title="Answers" sub={items.data ? `${items.data.length} answer${items.data.length === 1 ? "" : "s"}` : null} action={suggest && <TextButton onClick={() => onEdit(null)}><Icon name="add" size="sm" />{approve ? "Add answer" : "Suggest answer"}</TextButton>}>
        {items.error && !items.data ? <StateView state="error" title="The answers didn't load" onRetry={items.reload} /> : !items.data ? <StateView state="loading" rows={4} /> : !items.data.length ? <StateView state="empty" title="No answers yet" detail="Add the questions callers ask most, your services and your policies." /> : <>
          <div className="tw:flex tw:flex-wrap tw:gap-3"><InputGroup className="tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:basis-52"><InputGroupAddon><Icon name="search" size="sm" /></InputGroupAddon><InputGroupInput type="search" aria-label="Search answers" placeholder="Search answers" value={words} onChange={(e) => { setWords(e.target.value); setShown(PAGE); }} /></InputGroup>
            <NativeSelect aria-label="Category" className={H} value={kind} onChange={(e) => { setKind(e.target.value); setShown(PAGE); }}><NativeSelectOption value="">All categories</NativeSelectOption>{KINDS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}</NativeSelect></div>
          {!rows.length ? <StateView state="empty" title="No answers match" detail="Try other words or another category." /> : <List className="tw:-my-2">{rows.slice(0, shown).map((i) => { const s = STATUS[i.status], can = itemActions(role, i); return (
            <li key={i.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-x-4 tw:gap-y-1 tw:py-4 tw:text-sm"><div className="tw:min-w-0 tw:flex-1 tw:basis-60"><h3 className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:font-semibold">{i.question || i.title}{s && <Tag tint={s[1]}>{s[0]}</Tag>}</h3><p className={`tw:m-0 tw:line-clamp-3 tw:pt-1 tw:break-words ${MUTED}`}>{i.answer}</p>{i.status === "failed" && <p className="tw:m-0 tw:pt-1 tw:text-destructive">{i.error || "This answer couldn't be checked."}</p>}</div>
              <Badge variant="outline" className="tw:max-sm:hidden">{KIND[i.kind] ?? "Other"}</Badge>
              <span className="tw:-me-3 tw:flex tw:max-sm:-ms-3">{can.includes("approve") && <TextButton disabled={Boolean(busy)} aria-label={`Approve: ${i.title}`} onClick={() => run(i.id, put(i, "processing"), "Approved. It is used from the next call.")}>Approve</TextButton>}{can.includes("retry") && <TextButton disabled={Boolean(busy)} aria-label={`Try again: ${i.title}`} onClick={() => run(i.id, put(i, "processing"), "Checked again.")}>Try again</TextButton>}
                {can.includes("edit") && <TextButton aria-label={`Edit: ${i.title}`} onClick={() => onEdit(i)}>Edit</TextButton>}{can.includes("remove") && <Button type="button" variant="ghost" size="icon" className="tw:size-11" disabled={Boolean(busy)} aria-label={`Remove: ${i.title}`} onClick={() => setRemoving(i)}><Icon name="delete" size="sm" /></Button>}</span></li>); })}</List>}
          {rows.length > shown && <Button type="button" variant="outline" className={H} onClick={() => setShown(shown + PAGE)}>Load more</Button>}</>}
      </Box>
    </>} right={approve ? <>
      <Box title="Words used">{usage.error && !u ? <StateView state="error" title="This didn't load" detail="" onRetry={usage.reload} /> : !u ? <StateView state="loading" rows={1} /> : <div><p className="tw:m-0 tw:flex tw:items-baseline tw:justify-between tw:gap-3"><span className="tw:text-2xl tw:font-semibold tw:tabular-nums">{formatCount(u.used)}</span><span className={NOTE}>{u.limit ? `of ${formatCount(u.limit)} in your plan` : "in your answers"}</span></p>
        {u.limit > 0 && <Progress value={Math.min(100, (u.used / u.limit) * 100)} aria-label={`${formatCount(u.used)} of ${formatCount(u.limit)} words used`} className="tw:mt-3 tw:h-2 tw:[&>*]:bg-[var(--zella-live)]" />}{(u.over || u.near) && <p className="tw:m-0 tw:pt-3 tw:text-sm tw:text-[var(--zella-warning)]">{u.over ? "Over your plan. New answers wait until some are shortened or removed." : "Almost full."}</p>}</div>}</Box>
      <Box title="Website" action={<TextButton onClick={() => onGo("settings/receptionist/website")}>Manage</TextButton>}>{site.error && !site.data ? <StateView state="error" title="This didn't load" detail="" onRetry={site.reload} /> : !site.data ? <StateView state="loading" rows={1} /> : !site.data.sources?.length ? <p className={`tw:m-0 tw:text-sm ${MUTED}`}>No website added.</p>
        : <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-3 tw:p-0">{site.data.sources.map((x) => <li key={x.id} className="tw:flex tw:items-center tw:gap-3 tw:text-sm"><Dot icon="language" tint="info" /><span className="tw:min-w-0 tw:break-words">{String(x.url).replace(/^https?:\/\/(www\.)?|\/$/g, "")}<span className={`${NOTE} tw:block tw:pt-0.5`}>{x.status === "pending_approval" ? "Waiting for approval" : x.last_crawl_at ? `Read ${formatDay(x.last_crawl_at, tz)}` : "Not read yet"}</span></span></li>)}</ul>}</Box>
      <InSettings base={base} onGo={onGo} sub={`${name} also uses these`} />
    </> : <Box title="Who approves"><p className={`tw:m-0 tw:text-sm ${MUTED}`}>An owner, admin or manager approves an answer before {name} uses it.</p></Box>} />
    {removing && <Ask title="Remove this answer?" yes="Remove" onNo={() => setRemoving(null)} onYes={() => { const i = removing; setRemoving(null); run(i.id, put(i, "archived"), "Removed. It isn't used any more."); }}>{name} stops using “{removing.title}”.</Ask>}
  </>);
}
