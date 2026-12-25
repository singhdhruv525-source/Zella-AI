// The receptionist's page, Call rules (D-380): when a call is transferred and where, what happens after hours, what it must never say or do, and its instructions. Emergencies are
// always on (AI-4). Hours, services and booking rules stay in Settings.
import { useId, useState } from "react";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { Icon } from "@/Icon";
import { formatPhoneUs } from "../lib/format";
import { Box, Columns, Dot, H, InSettings, List, MUTED, NOTE, PICK, Tag, TextButton } from "./parts";
import { AFTER_HOURS, DEFAULT_REASONS, REASONS, transferNumber, usNumber } from "./sivaModel";

const MOST = 50;
function Never({ list, off, onChange }) {
  const id = useId(), [adding, setAdding] = useState(false), [text, setText] = useState("");
  const add = (e) => { e.preventDefault(); const t = text.trim(); if (!t) return; onChange([...list, t]); setText(""); setAdding(false); };
  return (
    <Box title="Never say or do" sub="Followed on every call and text" action={!off && !adding && list.length < MOST && <TextButton onClick={() => setAdding(true)}><Icon name="add" size="sm" />Add rule</TextButton>}>
      {!list.length && !adding && <p className={`tw:m-0 tw:text-sm ${MUTED}`}>No rules yet.</p>}
      {list.length > 0 && <List className="tw:-my-2">{list.map((t, i) => <li key={`${i}${t}`} className="tw:flex tw:min-h-14 tw:items-center tw:gap-3 tw:text-sm"><Icon name="block" size="sm" className={MUTED} /><span className="tw:min-w-0 tw:flex-1 tw:break-words">{t}</span>{!off && <Button type="button" variant="ghost" size="icon" className="tw:-me-3 tw:size-11" aria-label={`Remove: ${t}`} onClick={() => onChange(list.filter((_, n) => n !== i))}><Icon name="close" size="sm" /></Button>}</li>)}</List>}
      {adding && <form className="tw:flex tw:flex-wrap tw:items-end tw:gap-2" onSubmit={add}><div className="tw:flex tw:min-w-0 tw:flex-1 tw:basis-60 tw:flex-col tw:gap-2"><Label htmlFor={id}>New rule</Label><Input id={id} autoFocus className={H} maxLength={300} placeholder="Promise a same day appointment" value={text} onChange={(e) => setText(e.target.value)} /></div>
        <Button type="submit" className={H} disabled={!text.trim()}>Add</Button><Button type="button" variant="outline" className={H} onClick={() => { setAdding(false); setText(""); }}>Cancel</Button></form>}
    </Box>
  );
}

export function CallRules({ page, draft, base, onGo }) {
  const id = useId(), { form, change } = draft, off = !page.can_change, rules = form.escalation_rules ?? {};
  const own = page.live?.escalation_rules?.fallback_number, toOwn = rules.transfer_route === "fallback" && Boolean(own);   // Zella Voice set it, or transfers kept failing
  const on = rules.transfer_enabled !== false && (rules.transfer_enabled === true || Boolean(transferNumber(rules, own))), reasons = (Array.isArray(rules.triggers) ? rules.triggers : DEFAULT_REASONS).filter((r) => r !== "emergency"), after = rules.after_hours_mode ?? "take_message";
  const [number, setNumber] = useState(rules.transfer_number ? formatPhoneUs(rules.transfer_number) : ""), [wrong, setWrong] = useState(false);
  const rule = (patch) => change((f) => ({ escalation_rules: { ...(f.escalation_rules ?? {}), ...patch } }));
  const typed = (v) => { setNumber(v); const n = usNumber(v); if (n || !v.trim()) { setWrong(false); rule({ transfer_number: n }); } };
  return (<>
    <Columns left={<>
      <Box title={<label htmlFor={`${id}on`}>Transfers</label>} sub="Which calls go to a person" action={<span className="tw:flex tw:size-11 tw:items-center tw:justify-center"><Switch id={`${id}on`} checked={on} disabled={off} onCheckedChange={(v) => rule({ transfer_enabled: v })} /></span>}>
        {!on ? <p className={`tw:m-0 tw:text-sm ${MUTED}`}>Callers can leave a message or ask for a callback instead.</p> : <>
          <div role="group" aria-label="Reasons to transfer a call" className="tw:grid tw:gap-x-6 tw:sm:grid-cols-2">{REASONS.map(([k, l]) => <Label key={k} className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><Checkbox checked={reasons.includes(k)} disabled={off} onCheckedChange={(v) => rule({ triggers: v ? [...reasons, k] : reasons.filter((r) => r !== k) })} />{l}</Label>)}</div>
          <div className="tw:grid tw:gap-4 tw:sm:grid-cols-2"><div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor={`${id}to`}>Transfer to</Label><Input id={`${id}to`} type="tel" className={H} disabled={off} value={number} onChange={(e) => typed(e.target.value)} onBlur={() => setWrong(Boolean(number.trim()) && !usNumber(number))} aria-invalid={wrong || undefined} aria-describedby={wrong ? `${id}w` : undefined} />
              {wrong && <p id={`${id}w`} role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">Enter a US phone number.</p>}
              {toOwn && <p className={NOTE}>Calls go to your own number, {formatPhoneUs(own)}.</p>}</div>
            <Label className="tw:flex tw:min-h-11 tw:cursor-pointer tw:items-center tw:gap-3 tw:self-end tw:font-normal"><Checkbox checked={Boolean(rules.transfer_open_hours_only)} disabled={off} onCheckedChange={(v) => rule({ transfer_open_hours_only: Boolean(v) })} />Only during opening hours</Label></div>
        </>}
      </Box>
      <Box id={`${id}ah`} title="After hours" sub="What happens on calls while you are closed">
        <RadioGroup value={after} disabled={off} onValueChange={(v) => rule({ after_hours_mode: v })} aria-labelledby={`${id}ah`} className="tw:grid tw:gap-3 tw:md:grid-cols-3">{AFTER_HOURS.map(([v, l, s]) => <Label key={v} className={`tw:flex tw:cursor-pointer tw:items-start tw:gap-3 tw:p-4 tw:font-normal ${PICK}`}><RadioGroupItem value={v} /><span><span className="tw:block tw:font-semibold">{l}</span><span className={`${NOTE} tw:block tw:pt-1.5 tw:leading-relaxed`}>{s}</span></span></Label>)}</RadioGroup></Box>
      <Never list={form.knowledge_base?.restrictions ?? []} off={off} onChange={(restrictions) => change((f) => ({ knowledge_base: { ...(f.knowledge_base ?? {}), restrictions } }))} />
      <Box id={`${id}in`} title="Instructions" sub="What to offer callers and how to help them"><Textarea aria-labelledby={`${id}in`} rows={6} maxLength={20000} disabled={off} value={form.system_prompt ?? ""} onChange={(e) => change({ system_prompt: e.target.value })} aria-describedby={`${id}inn`} /><p id={`${id}inn`} className={NOTE}>At least 20 characters. Never put passwords here.</p></Box>
    </>} right={<>
      <Box title="Emergencies" action={<span className="tw:flex tw:min-h-11 tw:items-center tw:pe-3"><Tag tint="success">Always on</Tag></span>}>
        <ol className="tw:m-0 tw:-my-2 tw:list-none tw:p-0">{[["call", "brand", "Tells the caller to call 911"], ["notifications", "warning", "Alerts the owner"], ["phone_forwarded", "info", on ? "Transfers the call" : "Takes the caller's details"]].map(([i, t, l]) => <li key={l} className="tw:flex tw:items-center tw:gap-3 tw:py-2 tw:text-sm"><Dot icon={i} tint={t} />{l}</li>)}</ol>
        {page.alerts_to?.length > 0 && <p className="tw:m-0 tw:border-t tw:border-border tw:pt-4 tw:text-sm"><span className={`${NOTE} tw:block tw:pb-1`}>Alerts go to</span>{page.alerts_to.join(", ")}</p>}</Box>
      <InSettings base={base} onGo={onGo} />
    </>} />
    {off && <Notice icon="lock">Only an owner or admin can change these settings.</Notice>}
  </>);
}
