// The receptionist's page, Overview (D-380): the week, the voice, greeting and tone, today's calls, which channels it answers, open questions and the call rules in short.
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Switch } from "@/components/ui/switch";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { ActivationCard } from "../BusinessWork";
import { explain, loadPeople, orThrow, useLoad } from "../BusinessShared";
import { formatTime, todayInput } from "../businessTime";
import { callerName, resultWords, whenWords } from "../calls/callWords";
import { navigate } from "../router";
import { formatPhoneUs } from "../lib/format";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { Voices } from "./Voices";
import { Box, Columns, Dot, H, List, MUTED, NOTE, TextButton } from "./parts";
import { AFTER_HOURS, TEXTS_WHY, TONES, refused, transferNumber, usNumber, weekStats } from "./sivaModel";
import { call } from "./useDraft";

function Week({ workspace, refreshKey }) {
  const { data, error, reload } = useLoad(() => call("zella_siva_week", { p_business_id: workspace.id }), [workspace.id, refreshKey]);
  if (error && !data) return <Card className="tw:p-4"><StateView state="error" title="The last 7 days didn't load" onRetry={reload} /></Card>;
  return (
    <Card className="tw:p-0" aria-busy={!data || undefined}><h2 className="tw:sr-only">Last 7 days</h2>
      {!data ? <div className="tw:px-6 tw:py-2"><StateView state="loading" rows={1} /></div> : (
        <dl className="tw:m-0 tw:grid tw:grid-cols-2 tw:gap-y-1 tw:px-2 tw:py-4 tw:md:grid-cols-5">{weekStats(data).map(([l, v, n]) => <div key={l} className="tw:px-4 tw:py-2"><dt className={NOTE}>{l}</dt><dd className="tw:m-0 tw:pt-1 tw:text-xl tw:font-semibold tw:tabular-nums">{v}<span className={`${NOTE} tw:block tw:pt-0.5 tw:font-normal`}>{n}</span></dd></div>)}</dl>)}
    </Card>
  );
}

const LOOK = { success: ["event_available", "success"], danger: ["support_agent", "danger"], warning: ["phone_missed", "warning"], info: ["call", "info"] };
function Activity({ workspace, base, name, refreshKey, canCalls }) {
  const tz = workspace.timezone;
  const { data, error, reload } = useLoad(async () => {
    const rows = orThrow(await supabase.from("calls_view").select("id, customer_id, direction, status, outcome, needs_human, escalation_resolved_at, ai_handled, transfer_status, created_at, metadata").eq("business_id", workspace.id).eq("ai_handled", true).order("created_at", { ascending: false }).limit(5));
    return { rows, people: await loadPeople(rows.map((r) => r.customer_id)) };
  }, [workspace.id, refreshKey]);
  const today = todayInput(tz), when = (at) => (todayInput(tz, new Date(at)) === today ? formatTime(at, tz) : whenWords(at, tz));
  return (
    <Box title="Activity" action={canCalls && <TextButton onClick={() => navigate(`${base}/calls`)}>View calls</TextButton>}>
      {error && !data ? <StateView state="error" title="The calls didn't load" onRetry={reload} /> : !data ? <StateView state="loading" rows={3} /> : !data.rows.length ? <StateView state="empty" title="No calls yet" detail={`Calls ${name} answers show here.`} /> : (
        <ol className="tw:m-0 tw:list-none tw:p-0">{data.rows.map((c, i) => {
          const { label, tone } = resultWords(c, name), moved = c.transfer_status === "connected", [icon, tint] = moved ? ["phone_forwarded", "info"] : c.outcome === "booked" ? LOOK.success : LOOK[tone === "success" ? "info" : tone] ?? LOOK.info, p = data.people[c.customer_id];
          return <li key={c.id} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)_auto] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Dot icon={icon} tint={tint} />{i < data.rows.length - 1 && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div>
            <p className={`tw:m-0 tw:text-sm ${i < data.rows.length - 1 ? "tw:pb-5" : ""}`}><span className="tw:font-semibold">{moved ? "Transferred" : label}</span><span className={`tw:block tw:pt-0.5 ${MUTED}`}>{callerName(p && [p.first_name, p.last_name].filter(Boolean).join(" "))}</span></p><span className={`${NOTE} tw:leading-5 tw:tabular-nums`}>{when(c.created_at)}</span></li>; })}</ol>)}
    </Box>
  );
}

// the business's own number: where calls go while the receptionist doesn't answer
function OwnNumber({ businessId, value, onClose, onSaved }) {
  const id = useId(), [number, setNumber] = useState(value ? formatPhoneUs(value) : ""), [busy, setBusy] = useState(false), [problem, setProblem] = useState("");
  async function save(e) {
    e.preventDefault(); const to = usNumber(number);
    if (!to) return setProblem("Enter a US phone number.");
    setBusy(true); setProblem("");
    try { await call("zella_owner_set_fallback_number", { p_business_id: businessId, p_number: to }); await onSaved(); } catch (err) { setProblem(refused(err, explain)); setBusy(false); }
  }
  return (
    <Panel title="Your own number" description="Calls go here while your AI receptionist doesn't answer." busy={busy} onClose={onClose} footer={<><Button type="button" variant="outline" className={H} disabled={busy} onClick={onClose}>Cancel</Button><Button type="submit" form={id} className={H} disabled={busy}>{busy ? "Saving…" : "Save"}</Button></>}>
      <form id={id} className="tw:flex tw:flex-col tw:gap-2" onSubmit={save}><Label htmlFor={`${id}n`}>Phone number</Label><Input id={`${id}n`} type="tel" autoComplete="tel" className={H} value={number} onChange={(e) => setNumber(e.target.value)} aria-invalid={Boolean(problem) || undefined} aria-describedby={problem ? `${id}p` : undefined} />
        {problem && <p id={`${id}p`} role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}</form>
    </Panel>
  );
}

function Answering({ workspace, page, onPage, name, onNotice }) {
  const id = useId(), a = page.answering, [busy, setBusy] = useState(""), [problem, setProblem] = useState(""), [asking, setAsking] = useState(false);
  async function flip(key, on) {
    setBusy(key); setProblem("");
    try { onPage(await call("zella_siva_answering", { p_business_id: workspace.id, p_calls: key === "calls" ? on : null, p_texts: key === "texts" ? on : null })); onNotice(key === "calls" ? (on ? `${name} answers calls again.` : "Calls go to your own number now.") : on ? `${name} answers texts now.` : `${name} doesn't answer texts any more.`); }
    catch (e) { setProblem(refused(e, explain)); } finally { setBusy(""); }
  }
  const row = (key, label, note, on, off) => <li className="tw:flex tw:min-h-12 tw:items-center tw:justify-between tw:gap-4"><Label htmlFor={`${id}${key}`} className="tw:flex-1 tw:cursor-pointer tw:flex-col tw:items-start tw:gap-1 tw:py-2 tw:font-normal">{label}{note && <span id={`${id}${key}n`} className={NOTE}>{note}</span>}</Label>
    <span className="tw:flex tw:size-11 tw:items-center tw:justify-end"><Switch id={`${id}${key}`} checked={on} disabled={off || Boolean(busy)} aria-describedby={note ? `${id}${key}n` : undefined} onCheckedChange={(v) => flip(key, v)} /></span></li>;
  return (
    <Box title="Answering"><ul className="tw:m-0 tw:-my-2 tw:list-none tw:p-0">
      {row("calls", "Calls", a.calls ? null : `Going to ${formatPhoneUs(a.own_number) || "your own number"}`, a.calls, !page.can_change || (a.calls && !a.own_number))}
      {row("texts", "Texts", a.texts ? null : TEXTS_WHY[a.texts_why], a.texts, !page.can_change || (!a.texts && !a.texts_ready))}</ul>
      {problem && <p role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
      <div className="tw:flex tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:pt-3 tw:text-sm"><span><span className={`${NOTE} tw:block tw:pb-1`}>Your own number</span>{a.own_number ? formatPhoneUs(a.own_number) : "Not added"}</span>{page.own_number_can_change && <TextButton className="tw:-me-3" onClick={() => setAsking(true)} aria-label={a.own_number ? "Change your own number" : "Add your own number"}>{a.own_number ? "Change" : "Add"}</TextButton>}</div>
      {asking && <OwnNumber businessId={workspace.id} value={a.own_number} onClose={() => setAsking(false)} onSaved={async () => { onPage(await call("zella_siva_page", { p_business_id: workspace.id })); setAsking(false); onNotice("Your own number is saved."); }} />}
    </Box>
  );
}

export function Overview({ workspace, base, page, draft, onPage, name, gaps, onTab, onAnswer, refreshKey, onNotice, onReload, canCalls }) {
  const id = useId(), { form, change } = draft, off = !page.can_change, rules = form.escalation_rules ?? {}, standard = page.greeting_standard ?? "", custom = form.personality && !TONES.some(([k]) => k === form.personality);
  const transfers = rules.transfer_enabled !== false && transferNumber(rules, page.live?.escalation_rules?.fallback_number), never = (form.knowledge_base?.restrictions ?? []).length;
  const RULES = [["phone_forwarded", "info", "Transfers", transfers ? (rules.transfer_open_hours_only ? "On, during opening hours" : "On") : "Off"], ["bedtime", "brand", "After hours", AFTER_HOURS.find(([k]) => k === (rules.after_hours_mode ?? "take_message"))?.[1]], ["emergency", "warning", "Emergencies", "Always on"], ["block", "brand", "Never say or do", never ? `${never} rule${never === 1 ? "" : "s"}` : "No rules"]];
  return (<>
    {workspace.onboarding_status !== "active" && <ActivationCard workspace={workspace} onNotice={onNotice} onReload={onReload} />}
    <Week workspace={workspace} refreshKey={refreshKey} />
    <Columns left={<>
      <Box id={`${id}v`} title="Voice">
        <Voices voice={page.voice} value={form.voice_id} disabled={off} businessId={workspace.id} labelledBy={`${id}v`} onChange={(v) => change({ voice_id: v })} />
        <div className="tw:flex tw:flex-col tw:gap-2 tw:pt-2"><Label htmlFor={`${id}n`}>Name</Label><Input id={`${id}n`} className={H} maxLength={80} disabled={off} value={form.name ?? ""} onChange={(e) => change({ name: e.target.value })} /></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}g`}>Greeting</Label><Textarea id={`${id}g`} rows={2} maxLength={200} disabled={off} className="tw:min-h-20" placeholder={standard} value={form.greeting ?? ""} onChange={(e) => change({ greeting: e.target.value })} aria-describedby={`${id}gn`} /><p id={`${id}gn`} className={NOTE}>{form.greeting ? "It has to say that the caller is speaking with an AI." : "Leave it empty for the standard greeting."}</p></div>
        <div className="tw:flex tw:flex-col tw:gap-2"><span id={`${id}t`} className="tw:text-sm tw:font-medium">Tone</span>
          <Tabs value={custom ? "custom" : form.personality ?? ""} onValueChange={(v) => { if (!off && v !== "custom") change({ personality: v, tone: "" }); }}><TabsList aria-labelledby={`${id}t`} className="tw:h-auto! tw:w-full tw:max-sm:grid tw:max-sm:grid-cols-2">{[...TONES, ...(custom ? [["custom", "Your own"]] : [])].map(([k, l]) => <TabsTrigger key={k} value={k} disabled={off} className="tw:h-10 tw:flex-1">{l}</TabsTrigger>)}</TabsList></Tabs></div>
      </Box>
      <Activity workspace={workspace} base={base} name={name} refreshKey={refreshKey} canCalls={canCalls} />
    </>} right={<>
      <Answering workspace={workspace} page={page} onPage={onPage} name={name} onNotice={onNotice} />
      <Box title="Unanswered questions" action={<TextButton onClick={() => onTab("knowledge")}>View all</TextButton>}>
        {gaps.error && !gaps.data ? <StateView state="error" title="The questions didn't load" onRetry={gaps.reload} /> : !gaps.data ? <StateView state="loading" rows={2} /> : !gaps.data.length ? <p className={`tw:m-0 tw:text-sm ${MUTED}`}>No questions waiting.</p> : <List className="tw:-my-3">{gaps.data.slice(0, 3).map((g) => <li key={g.id} className="tw:flex tw:items-center tw:justify-between tw:gap-3 tw:py-3 tw:text-sm"><span className="tw:min-w-0 tw:break-words">{g.question}<span className={`${NOTE} tw:block tw:pt-0.5`}>Asked {g.times_asked === 1 ? "once" : `${g.times_asked} times`}</span></span><Button type="button" variant="outline" className={H} aria-label={`Answer: ${g.question}`} onClick={() => onAnswer(g)}>Answer</Button></li>)}</List>}
      </Box>
      <Box title="Call rules" action={<TextButton onClick={() => onTab("rules")} aria-label={`${off ? "View" : "Edit"} call rules`}>{off ? "View" : "Edit"}</TextButton>}><ul className="tw:m-0 tw:-my-2 tw:list-none tw:p-0">{RULES.map(([icon, tint, l, v]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={icon} tint={tint} /><span><span className="tw:font-medium">{l}</span><span className={`${NOTE} tw:block tw:pt-0.5`}>{v}</span></span></li>)}</ul></Box>
    </>} />
    {off && <Notice icon="lock">Only an owner or admin can change these settings.</Notice>}
  </>);
}
