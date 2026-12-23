// Step 4, Teach the receptionist (D-333, the owner's words; D-340, the shorter path): before payment, a quick start: the top
// questions callers ask (one to three, each with its answer), confirmed with "That's right". The seven things the receptionist learns
// about the business are the same cards, now on the setup checklist after payment (TeachCardsPanel, below); Submit needs
// all seven. Every change saves (zella_signup_teach_save, one section at a time, with its hash) and says "Saved just now". Reading the website for them comes later: Zella Voice
// can't read a website during sign-up yet (the website reader runs only for live businesses, website_crawl_live), so
// the page says so and the owner tells the receptionist in their own words. "Try it" needs a live receptionist, so it opens after
// approval; no answer on this page is ever made up.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Progress } from "@/components/ui/progress";
import { Textarea } from "@/components/ui/textarea";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { saveTeach } from "./signupApi";
import { TEACH, TOP_QUESTIONS, cleanContent, contentEmpty, emptyContent, knownCount, quickDone, saveQueue, signupError, teachSeed, hoursReason } from "./signupModel";
import { HoursDays } from "./HoursDays";
import { SignupFrame, TAP } from "./SignupFrame";
import { RECEPTIONIST } from "../receptionistName";

function KnowCard({ section, value, onChange, onConfirm, state, locked }) {
  const content = value.content;
  const confirmed = value.confirmed;
  const days = section.kind === "days";
  const rows = !days && content.items?.length ? content.items : [];
  const setRow = (i, k, v) => onChange({ ...content, items: rows.map((r, j) => (j === i ? { ...r, [k]: v } : r)) });
  const addRow = () => onChange({ ...content, items: [...rows, Object.fromEntries(section.fields.map(([k]) => [k, ""]))] });
  const box = useRef(null);
  // after a row is removed, focus moves to the row that took its place, else the one before, else the Add button
  const removeRow = (i) => {
    onChange({ ...content, items: rows.filter((_, j) => j !== i) });
    requestAnimationFrame(() => {
      const left = box.current?.querySelectorAll("[data-row]") ?? [];
      const target = left[Math.min(i, left.length - 1)]?.querySelector("input") ?? box.current?.querySelector("[data-add]");
      target?.focus();
    });
  };
  const empty = contentEmpty(section, content);
  // a part whose rows need every field (the top questions: a question and its answer) can't be confirmed half filled
  const half = section.both && rows.some((r) => section.fields.some(([k]) => String(r[k] ?? "").trim()) && section.fields.some(([k]) => !String(r[k] ?? "").trim()));
  const full = section.max && rows.length >= section.max;
  // the hours: Create Business's day picker and its checks (D-351); "That's right" waits for real times
  const hoursProblem = days ? hoursReason(content.days) : "";   // always a reason while it's off; DayRow keeps the per-day detail
  const id = `teach-${section.key}`;
  return (
    <Card ref={box} className="tw:min-w-0 tw:gap-3 tw:shadow-none" aria-labelledby={`${id}-title`}>
      <CardHeader>
        <CardTitle id={`${id}-title`} className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Icon name={section.icon} size="sm" />{section.title}{confirmed ? <StatusBadge tone="success">That's right</StatusBadge> : null}</CardTitle>
        {section.description || section.later ? <CardDescription>{section.description}{section.later ? <span className="tw:block tw:text-xs">You can do this later.</span> : null}</CardDescription> : null}
        {state === "failed" ? <CardAction><span role="status" className="tw:text-xs tw:text-[var(--zella-danger)]">Couldn't save</span></CardAction> : null}
      </CardHeader>
      {/* while Continue saves and moves on, the part is locked so nothing typed then is lost (CodeAnt on #919) */}
      <fieldset disabled={locked} aria-busy={locked || undefined} className="tw:contents">
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        {days ? <HoursDays value={content.days} onChange={(d) => onChange({ ...content, days: d })} /> : null}
        {days && hoursProblem ? <p role="status" className="tw:text-sm tw:text-muted-foreground">{hoursProblem}</p> : null}
        {!days && rows.length === 0 ? <p className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-4 tw:text-center tw:text-muted-foreground">{section.empty}</p> : null}
        {rows.map((row, i) => (
          <div key={i} data-row className="tw:flex tw:items-start tw:gap-2">
            <div className={`tw:grid tw:min-w-0 tw:flex-1 tw:gap-2 ${section.fields.length > 1 ? "tw:sm:grid-cols-2" : ""}`}>
              {section.fields.map(([k, label]) => (
                <Input key={k} aria-label={`${label}, row ${i + 1}`} placeholder={label} value={row[k] ?? ""} onChange={(e) => setRow(i, k, e.target.value)} className="tw:h-11" />
              ))}
            </div>
            <Button variant="ghost" size="icon" className="tw:size-11" aria-label={`Remove row ${i + 1}`} onClick={() => removeRow(i)}><Icon name="close" size="sm" /></Button>
          </div>
        ))}
        {section.text ? (
          <Textarea aria-label={section.text[1]} placeholder={section.text[1]} rows={2} value={content[section.text[0]] ?? ""}
            onChange={(e) => onChange({ ...content, [section.text[0]]: e.target.value })} />
        ) : null}
      </CardContent>
      <CardFooter className="tw:justify-between tw:gap-2 tw:border-t tw:pt-3">
        {days ? <span /> : full ? <span className="tw:text-sm tw:text-muted-foreground">That's {section.max}. You can add more after payment.</span>
          : <Button data-add variant="ghost" className={`tw:px-2 ${TAP}`} onClick={addRow}><Icon name="add" size="sm" />{section.add}</Button>}
        {confirmed
          ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Confirmed</span>
          : <Button variant="outline" className={TAP} disabled={(section.required && empty) || half || Boolean(days && (empty || hoursProblem))} onClick={onConfirm}><Icon name="check" size="sm" />{empty && !days ? "Nothing to add" : "That's right"}</Button>}
      </CardFooter>
      </fieldset>
    </Card>
  );
}

function TryIt() {
  return (
    <Card className="tw:gap-3 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Try {RECEPTIONIST} after approval</CardTitle><CardDescription>Once Zella Voice approves your business, you can ask {RECEPTIONIST} anything a caller would and hear how she answers from what's on this page.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm tw:text-muted-foreground">
        <p className="tw:flex tw:gap-2"><Icon name="lightbulb" size="sm" />The more {RECEPTIONIST} knows, the fewer calls she passes to you. Add your common questions and their answers.</p>
      </CardContent>
    </Card>
  );
}

// a saved part as the card edits it: an hours card saved before the day picker (words only) starts the week empty
const cleanStored = (s, c) => (s.kind === "days" ? (c?.days ? cleanContent(s, c) : emptyContent(s)) : { ...emptyContent(s), ...c });

// the saves of a set of Teach the receptionist parts: values, each part's save state, change, confirm, retry, and flush (every
// waiting save done; false when one was refused)
function useTeach(sections, stored, onSaved) {
  const [values, setValues] = useState(() => Object.fromEntries(sections.map((s) => [s.key, {
    content: stored[s.key]?.content ? cleanStored(s, stored[s.key].content) : emptyContent(s),
    confirmed: Boolean(stored[s.key]?.confirmed) }])));
  const [states, setStates] = useState({});
  const [saving, setSaving] = useState(0);
  // saves of one section run one after the other (an older save never lands after a newer one); CodeAnt on #919
  const queue = useRef(saveQueue());
  const lastOk = useRef({});
  const valuesRef = useRef(values);
  useEffect(() => { valuesRef.current = values; }, [values]);
  const [error, setError] = useState("");
  const timers = useRef({});
  useEffect(() => () => Object.values(timers.current).forEach(clearTimeout), []);

  // one save of one section, queued behind that section's earlier saves; true when the server took it
  const persist = (section, value) => {
    setSaving((n) => n + 1);
    return queue.current.run(section.key, async () => {
      try {
        await saveTeach(section.key, cleanContent(section, value.content), value.confirmed);
        lastOk.current[section.key] = true;
        setStates((s) => ({ ...s, [section.key]: "saved" }));
        onSaved?.(section.key, { content: cleanContent(section, value.content), confirmed: value.confirmed });
        return true;
      } catch (e) {
        lastOk.current[section.key] = false;
        setStates((s) => ({ ...s, [section.key]: "failed" })); setError(signupError(e));
        return false;
      } finally { setSaving((n) => n - 1); }
    });
  };
  // the save note never hides a failure in another section: any failed section shows "Couldn't save" with Try again
  const anyFailed = Object.values(states).includes("failed");
  const note = anyFailed ? "failed" : saving > 0 ? "saving" : Object.keys(states).length ? "saved" : Object.keys(stored).length ? "stored" : undefined;
  const failedNames = sections.filter((s) => states[s.key] === "failed").map((s) => s.title);
  // a change: unconfirmed until "That's right" again; saved a moment after typing stops
  const change = (section) => (content) => {
    const value = { content, confirmed: false };
    setValues((v) => ({ ...v, [section.key]: value }));
    clearTimeout(timers.current[section.key]);
    timers.current[section.key] = setTimeout(() => { timers.current[section.key] = null; persist(section, value); }, 800);
  };
  // "That's right" counts only once the server has it: a refused save leaves the part unconfirmed, with its error
  const confirm = (section) => async () => {
    const value = { ...values[section.key], confirmed: true };
    clearTimeout(timers.current[section.key]);
    setValues((v) => ({ ...v, [section.key]: value }));
    const ok = await persist(section, value);
    if (!ok) setValues((v) => ({ ...v, [section.key]: { ...v[section.key], confirmed: false } }));
  };
  const retry = () => sections.filter((s) => states[s.key] === "failed").forEach((s) => persist(s, valuesRef.current[s.key]));

  const flush = async () => {
    for (const sec of sections) {
      if (timers.current[sec.key]) { clearTimeout(timers.current[sec.key]); timers.current[sec.key] = null; persist(sec, valuesRef.current[sec.key]); }
    }
    await queue.current.idle();
    return !sections.some((sec) => lastOk.current[sec.key] === false);
  };
  return { values, states, note, failedNames, change, confirm, retry, flush, error, setError };
}

export function SignupTeach({ status, refresh, go }) {
  const stored = status?.application?.teach ?? {};
  const t = useTeach([TOP_QUESTIONS], stored);
  const [busy, setBusy] = useState(false);
  const done = quickDone(Object.fromEntries(Object.entries(t.values).map(([k, v]) => [k, { confirmed: v.confirmed }])));
  const next = async () => {
    setBusy(true); t.setError("");
    try {
      // a change still waiting is saved now, and every save finishes before moving on (the fields are locked meanwhile)
      if (!(await t.flush())) throw new Error("NOT_SAVED");
      const s = await refresh(); if (s?.next === "teach") throw new Error("STEP_NOT_READY"); go("voice");
    }
    catch (e) { t.setError(signupError(e)); }
    finally { setBusy(false); }
  };
  return (
    <SignupFrame step="teach" title={`Give ${RECEPTIONIST} a head start`} lead={`The questions callers ask you most, and your answers. That's all for now: after payment you teach ${RECEPTIONIST} the rest, in a few minutes.`} wide aside={<TryIt />}
      onBack={() => go("business")} onNext={next} busy={busy} error={t.error} saved={t.note} onRetry={t.retry}
      hint={done ? undefined : "Add at least one question with its answer, then press That's right."}>
      <div className="tw:grid tw:gap-4">
        <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
          <Icon name="language" size="sm" />
          <AlertTitle>Tell {RECEPTIONIST} in your own words</AlertTitle>
          <AlertDescription>We can't read websites during signup yet, but no problem. Once you're live, Zella Voice can read your website and suggest more.</AlertDescription>
        </Alert>
        {t.failedNames.length ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">Not saved yet: {t.failedNames.join(", ")}. Use Try again above.</p> : null}
        <KnowCard section={TOP_QUESTIONS} value={t.values[TOP_QUESTIONS.key]} state={t.states[TOP_QUESTIONS.key]} onChange={t.change(TOP_QUESTIONS)} onConfirm={t.confirm(TOP_QUESTIONS)} locked={busy} />
        <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="school" size="sm" />Next, after payment: your services and prices, hours, where you work, emergencies, who {RECEPTIONIST} passes calls to and what she never says.</p>
        <div className="tw:lg:hidden"><TryIt /></div>
      </div>
    </SignupFrame>
  );
}

// The seven parts on the setup checklist after payment (D-340): the same cards, saved the same way. Submit needs all
// seven confirmed (the server checks it again). onSaved(key, answer): the checklist keeps the answer (saved) and reads its
// status again; the cards start from the stored answers with those saved since on top, so reopening shows the new ones.
export function TeachCardsPanel({ status, saved, onSaved, locked }) {
  const t = useTeach(TEACH, teachSeed(status, saved), onSaved);
  const known = knownCount(t.values);
  return (
    <section aria-labelledby="teach-panel-title" className="tw:grid tw:min-w-0 tw:gap-4">
      <div className="tw:grid tw:gap-2">
        <h2 id="teach-panel-title" tabIndex={-1} data-panel-heading className="tw:text-lg tw:font-semibold tw:outline-none">Teach {RECEPTIONIST} the rest</h2>
        <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-medium"><Icon name="school" size="sm" />{RECEPTIONIST} knows {known} of {TEACH.length} things. The more she knows, the fewer calls she passes to you.</p>
        <Progress value={(known / TEACH.length) * 100} aria-label={`${RECEPTIONIST} knows ${known} of ${TEACH.length} things`} />
        {t.failedNames.length ? (
          <p role="alert" className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-[var(--zella-danger)]">Not saved yet: {t.failedNames.join(", ")}.
            <Button variant="outline" size="sm" className={TAP} onClick={t.retry}><Icon name="refresh" size="sm" />Try again</Button></p>
        ) : t.error ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{t.error}</p> : null}
      </div>
      <div className="tw:grid tw:min-w-0 tw:grid-cols-[minmax(0,1fr)] tw:items-start tw:gap-4">
        {TEACH.map((s) => <KnowCard key={s.key} section={s} value={t.values[s.key]} state={t.states[s.key]} onChange={t.change(s)} onConfirm={t.confirm(s)} locked={locked} />)}
      </div>
    </section>
  );
}
