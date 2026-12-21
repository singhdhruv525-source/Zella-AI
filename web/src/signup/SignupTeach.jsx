// Step 4, Teach Ava (D-333, the owner's words): "Show Ava the ropes". The seven things Ava learns about the business,
// each a card the owner fills in and confirms with "That's right"; every change saves (zella_signup_teach_save, one
// section at a time, with its hash) and says "Saved just now". Reading the website for them comes later: Zella Voice
// can't read a website during sign-up yet (the website reader runs only for live businesses, website_crawl_live), so
// the page says so and the owner tells Ava in their own words. "Try it" needs a live receptionist, so it opens after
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
import { TEACH, cleanContent, contentEmpty, emptyContent, knownCount, signupError } from "./signupModel";
import { SignupFrame, TAP } from "./SignupFrame";

function KnowCard({ section, value, onChange, onConfirm, state }) {
  const content = value.content;
  const confirmed = value.confirmed;
  const rows = content.items.length ? content.items : [];
  const setRow = (i, k, v) => onChange({ ...content, items: rows.map((r, j) => (j === i ? { ...r, [k]: v } : r)) });
  const addRow = () => onChange({ ...content, items: [...rows, Object.fromEntries(section.fields.map(([k]) => [k, ""]))] });
  const removeRow = (i) => onChange({ ...content, items: rows.filter((_, j) => j !== i) });
  const empty = contentEmpty(section, content);
  const id = `teach-${section.key}`;
  return (
    <Card className="tw:gap-3 tw:shadow-none" aria-labelledby={`${id}-title`}>
      <CardHeader>
        <CardTitle id={`${id}-title`} className="tw:flex tw:flex-wrap tw:items-center tw:gap-2"><Icon name={section.icon} size="sm" />{section.title}{confirmed ? <StatusBadge tone="success">That's right</StatusBadge> : null}</CardTitle>
        {section.description || section.later ? <CardDescription>{section.description}{section.later ? <span className="tw:block tw:text-xs">You can do this later.</span> : null}</CardDescription> : null}
        {state === "failed" ? <CardAction><span role="status" className="tw:text-xs tw:text-[var(--zella-danger)]">Couldn't save</span></CardAction> : null}
      </CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm">
        {rows.length === 0 ? <p className="tw:rounded-[var(--zella-radius-md)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:p-4 tw:text-center tw:text-muted-foreground">{section.empty}</p> : null}
        {rows.map((row, i) => (
          <div key={i} className="tw:flex tw:items-start tw:gap-2">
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
        <Button variant="ghost" className={`tw:px-2 ${TAP}`} onClick={addRow}><Icon name="add" size="sm" />{section.add}</Button>
        {confirmed
          ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-[var(--zella-success)]"><Icon name="check_circle" size="sm" />Confirmed</span>
          : <Button variant="outline" className={TAP} disabled={section.required && empty} onClick={onConfirm}><Icon name="check" size="sm" />{empty ? "Nothing to add" : "That's right"}</Button>}
      </CardFooter>
    </Card>
  );
}

function TryIt() {
  return (
    <Card className="tw:gap-3 tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardHeader><CardTitle>Try Ava after approval</CardTitle><CardDescription>Once Zella Voice approves your business, you can ask Ava anything a caller would and hear how she answers from what's on this page.</CardDescription></CardHeader>
      <CardContent className="tw:grid tw:gap-2 tw:text-sm tw:text-muted-foreground">
        <p className="tw:flex tw:gap-2"><Icon name="lightbulb" size="sm" />The more Ava knows, the fewer calls she passes to you. Add your common questions and their answers.</p>
      </CardContent>
    </Card>
  );
}

export function SignupTeach({ status, refresh, go }) {
  const stored = status?.application?.teach ?? {};
  const [values, setValues] = useState(() => Object.fromEntries(TEACH.map((s) => [s.key, {
    content: stored[s.key]?.content ? { ...emptyContent(s), ...stored[s.key].content } : emptyContent(s),
    confirmed: Boolean(stored[s.key]?.confirmed) }])));
  const [states, setStates] = useState({});
  const [note, setNote] = useState(Object.keys(stored).length ? "saved" : undefined);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const timers = useRef({});
  useEffect(() => () => Object.values(timers.current).forEach(clearTimeout), []);

  const persist = async (section, value) => {
    setNote("saving");
    try {
      await saveTeach(section.key, cleanContent(section, value.content), value.confirmed);
      setStates((s) => ({ ...s, [section.key]: "saved" })); setNote("saved"); setError("");
    } catch (e) {
      setStates((s) => ({ ...s, [section.key]: "failed" })); setNote("failed"); setError(signupError(e));
    }
  };
  // a change: unconfirmed until "That's right" again; saved a moment after typing stops
  const change = (section) => (content) => {
    const value = { content, confirmed: false };
    setValues((v) => ({ ...v, [section.key]: value }));
    clearTimeout(timers.current[section.key]);
    timers.current[section.key] = setTimeout(() => persist(section, value), 800);
  };
  const confirm = (section) => () => {
    const value = { ...values[section.key], confirmed: true };
    clearTimeout(timers.current[section.key]);
    setValues((v) => ({ ...v, [section.key]: value }));
    persist(section, value);
  };
  const retry = () => TEACH.filter((s) => states[s.key] === "failed").forEach((s) => persist(s, values[s.key]));

  const known = knownCount(values);
  const all = known === TEACH.length;
  const next = async () => {
    setBusy(true); setError("");
    try { const s = await refresh(); if (s?.next === "teach") throw new Error("STEP_NOT_READY"); go("voice"); }
    catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  };
  return (
    <SignupFrame step="teach" title="Show Ava the ropes" lead="Tell Ava about your business in your own words. You check each part with That's right." wide aside={<TryIt />}
      onBack={() => go("business")} onNext={next} busy={busy} error={error} saved={note} onRetry={retry}
      hint={all ? undefined : `Confirm all ${TEACH.length} parts to continue.`}>
      <div className="tw:grid tw:gap-4">
        <Card className="tw:gap-3 tw:shadow-none">
          <CardContent className="tw:grid tw:gap-3">
            <Alert className="tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]">
              <Icon name="language" size="sm" />
              <AlertTitle>Tell Ava in your own words</AlertTitle>
              <AlertDescription>We can't read websites during signup yet, but no problem. Once you're live, Zella Voice can read your website and suggest more.</AlertDescription>
            </Alert>
            <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-medium"><Icon name="school" size="sm" />Ava knows {known} of {TEACH.length} things. The more she knows, the fewer calls she passes to you.</p>
            <Progress value={(known / TEACH.length) * 100} aria-label={`Ava knows ${known} of ${TEACH.length} things`} />
          </CardContent>
        </Card>
        <div className="tw:grid tw:items-start tw:gap-4">
          {TEACH.map((s) => <KnowCard key={s.key} section={s} value={values[s.key]} state={states[s.key]} onChange={change(s)} onConfirm={confirm(s)} />)}
        </div>
        <div className="tw:lg:hidden"><TryIt /></div>
      </div>
    </SignupFrame>
  );
}
