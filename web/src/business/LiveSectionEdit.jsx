// A live business's own edit screen for one AI receptionist section (owner, 16 Dec 2026: "if the live business setup
// changes so they should have their own screens there"; layout B chosen: the tab turns into the section's form, with the
// page header and tabs kept). It saves through the same setup save and database rules as the setup wizard
// (setup_save_receptionist, setup_save_operations; wizard/stepSaves.js builds the same body): the step is read as saved
// (setup_load), only this section's fields change, and the whole step goes back. The save writes its Activity row
// (audit_logs, with who made it) and the live receptionist update follows it, so the next call uses it.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardAction, CardContent, CardDescription, CardFooter, CardHeader } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel, FieldLegend, FieldSet } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import { Textarea } from "@/components/ui/textarea";
import { Icon } from "@/Icon";
import { friendlyError } from "../admin/adminOps";
import { onboardingFor } from "../onboardingConfig";
import { addLeaveGuard } from "../router";
import { callOwnerFunction } from "../wizard/api";
import { refusedAnswer, saveProblem } from "../wizard/groups";
import { timeLabel } from "../wizard/hoursRanges.js";
import { CAPABILITIES, DAYS, ESCALATION_TRIGGERS, PERSONALITIES, POLICIES, TRANSFER_TYPES } from "../wizard/options";
import { fromServer } from "../wizard/setupData";
import { areaDetail, operationsBody, receptionistBody } from "../wizard/stepSaves.js";
import { UsPhone } from "../wizard/UsPhone.jsx";
import { H2 } from "./kit";
import { LIVE_SECTIONS, sectionChanged, sectionProblem, toggleDay, withSection } from "./liveEdit.js";

// every half hour of the day, in the step's own form ("07:30"), shown the US way
const TIMES = Array.from({ length: 48 }, (_, i) => `${String(Math.floor(i / 2)).padStart(2, "0")}:${i % 2 ? "30" : "00"}`);

function TimeSelect({ value, onChange, label }) {
  const list = value && !TIMES.includes(value) ? [value, ...TIMES] : TIMES;
  return (
    <NativeSelect aria-label={label} value={value || ""} onChange={(e) => onChange(e.target.value)} className="tw:min-h-11 tw:w-32">
      {!value && <NativeSelectOption value="">Choose</NativeSelectOption>}
      {list.map((t) => <NativeSelectOption key={t} value={t}>{timeLabel(t)}</NativeSelectOption>)}
    </NativeSelect>
  );
}

function Tick({ id, label, checked, onChange, disabled = false, note = "" }) {
  return (
    <label htmlFor={id} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:text-sm">
      <Checkbox id={id} checked={checked} disabled={disabled} onCheckedChange={(on) => onChange(on === true)} />
      <span>{label}{note && <span className="tw:text-muted-foreground"> ({note})</span>}</span>
    </label>
  );
}

function Rows({ items, onChange, fields, addLabel, empty, word }) {
  const set = (i, key, v) => onChange(items.map((x, j) => (j === i ? { ...x, [key]: v } : x)));
  // focus follows a row added or removed (CodeAnt on #857): into the new row's first field, or the row now in the
  // removed one's place, else the one before it, else Add
  const box = useRef(null);
  const addRef = useRef(null);
  const focusAfter = useRef(null);
  useEffect(() => {
    const at = focusAfter.current;
    if (at === null) return;
    focusAfter.current = null;
    ((at >= 0 ? box.current?.querySelector(`#le-${fields[0][0]}-${at}`) : null) ?? addRef.current)?.focus();
  }, [items.length, fields]);
  const add = () => { focusAfter.current = items.length; onChange([...items, Object.fromEntries(fields.map(([k]) => [k, ""]))]); };
  const remove = (i) => { focusAfter.current = Math.min(i, items.length - 2); onChange(items.filter((_, j) => j !== i)); };
  return (
    <div ref={box} className="tw:flex tw:flex-col tw:gap-3">
      {items.length === 0 && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{empty}</p>}
      {items.map((item, i) => (
        <div key={i} className="tw:flex tw:flex-col tw:gap-3 tw:rounded-[var(--zella-radius-card)] tw:border tw:border-border tw:p-3">
          {fields.map(([key, label, long]) => (
            <Field key={key}>
              <FieldLabel htmlFor={`le-${key}-${i}`}>{label}</FieldLabel>
              {long
                ? <Textarea id={`le-${key}-${i}`} rows={2} value={item[key] ?? ""} onChange={(e) => set(i, key, e.target.value)} />
                : <Input id={`le-${key}-${i}`} value={item[key] ?? ""} onChange={(e) => set(i, key, e.target.value)} />}
            </Field>
          ))}
          <Button type="button" variant="ghost" size="sm" className="tw:min-h-11 tw:self-end" onClick={() => remove(i)}>
            <Icon name="delete" size="sm" /> Remove this {word}
          </Button>
        </div>
      ))}
      <Button ref={addRef} type="button" variant="outline" className="tw:min-h-11 tw:self-start" onClick={add}>
        <Icon name="add" size="sm" /> {addLabel}
      </Button>
    </div>
  );
}

// at most three ranges a day (onboarding.ts MAX_RANGES_A_DAY, setup's OperationsStep.jsx)
const MAX_RANGES = 3;

function HoursEditor({ hours, onChange }) {
  const setDay = (day, patch) => onChange({ ...hours, [day]: { ...hours[day], ...patch } });
  // a later range after a break, edited as setup's day rows do (CodeAnt on #857)
  const setExtra = (day, i, patch) => setDay(day, { extra: (hours[day].extra ?? []).map((r, j) => (j === i ? { ...r, ...patch } : r)) });
  return (
    <FieldSet>
      <FieldLegend variant="label">Hours</FieldLegend>
      <div className="tw:flex tw:flex-col tw:gap-1">
        {DAYS.map(([day, label]) => {
          const h = hours[day];
          const open = !h.closed && Boolean(h.open || h.close);
          return (
            <div key={day} className="tw:flex tw:min-h-11 tw:flex-wrap tw:items-center tw:gap-3">
              <span className="tw:w-24 tw:text-sm">{label}</span>
              <Switch aria-label={`Open on ${label}`} checked={open}
                onCheckedChange={(on) => setDay(day, toggleDay(h, on))} />
              {open ? (
                <>
                  <TimeSelect label={`${label} opens`} value={h.open} onChange={(v) => setDay(day, { open: v })} />
                  <span className="tw:text-sm tw:text-muted-foreground">to</span>
                  <TimeSelect label={`${label} closes`} value={h.close} onChange={(v) => setDay(day, { close: v })} />
                  {(h.extra ?? []).map((r, i) => (
                    <span key={i} className="tw:flex tw:flex-wrap tw:items-center tw:gap-3">
                      <span className="tw:text-sm tw:text-muted-foreground">then</span>
                      <TimeSelect label={`${label} opens after the break`} value={r.open} onChange={(v) => setExtra(day, i, { open: v })} />
                      <span className="tw:text-sm tw:text-muted-foreground">to</span>
                      <TimeSelect label={`${label} closes after the break`} value={r.close} onChange={(v) => setExtra(day, i, { close: v })} />
                      <Button type="button" variant="ghost" size="icon" className="tw:size-11" aria-label={`Remove this ${label} break`}
                        onClick={() => setDay(day, { extra: h.extra.filter((_, j) => j !== i) })}><Icon name="close" size="sm" /></Button>
                    </span>
                  ))}
                  {(h.extra ?? []).length + 1 < MAX_RANGES && h.open && h.close && (
                    <Button type="button" variant="link" size="sm" className="tw:h-auto tw:p-0"
                      onClick={() => setDay(day, { extra: [...(h.extra ?? []), { open: "", close: "" }] })}>
                      {(h.extra ?? []).length === 0 ? "Add a break" : `Add more hours after ${timeLabel(h.extra[h.extra.length - 1].close)}`}
                    </Button>
                  )}
                </>
              ) : <span className="tw:text-sm tw:text-muted-foreground">Closed</span>}
            </div>
          );
        })}
      </div>
      <FieldDescription>In the business's own time zone. A day can open again after a break, up to three times a day.</FieldDescription>
    </FieldSet>
  );
}

// each section's own fields, on the step it belongs to (r: the receptionist step, o: Hours and services)
function SectionFields({ section, draft, set, term, config }) {
  if (section === "identity") {
    return (
      <FieldGroup>
        <Field><FieldLabel htmlFor="le-name">Name</FieldLabel><Input id="le-name" value={draft.name} onChange={(e) => set({ name: e.target.value })} /><FieldDescription>Callers hear it in the greeting.</FieldDescription></Field>
        <Field>
          <FieldLabel htmlFor="le-greeting">Greeting</FieldLabel>
          <Textarea id="le-greeting" rows={3} value={draft.greeting} onChange={(e) => set({ greeting: e.target.value })} placeholder="Leave empty to use the approved greeting" />
          <FieldDescription>The first thing callers hear. Leave it empty to use the approved greeting.</FieldDescription>
        </Field>
        <FieldSet>
          <FieldLegend variant="label">Personality</FieldLegend>
          <RadioGroup value={draft.personality} onValueChange={(v) => set({ personality: v })} className="tw:gap-0">
            {PERSONALITIES.map(([key, label, about]) => (
              <label key={key} htmlFor={`le-p-${key}`} className="tw:flex tw:min-h-11 tw:items-center tw:gap-3 tw:text-sm">
                <RadioGroupItem id={`le-p-${key}`} value={key} /><span><span className="tw:font-medium">{label}</span> <span className="tw:text-muted-foreground">{about}</span></span>
              </label>
            ))}
          </RadioGroup>
        </FieldSet>
        <Field><FieldLabel htmlFor="le-instr">Extra instructions</FieldLabel><Textarea id="le-instr" rows={2} value={draft.instructions} onChange={(e) => set({ instructions: e.target.value })} placeholder="For example, always confirm the caller's name before ending the call." /></Field>
      </FieldGroup>
    );
  }
  if (section === "about") {
    // the industry's own area question: service_area (plumbing) or areas_covered (property), saved as it asks it
    const area = areaDetail(config);
    return (
      <FieldGroup>
        <Field><FieldLabel htmlFor="le-about">Description</FieldLabel><Textarea id="le-about" rows={3} value={draft.about} onChange={(e) => set({ about: e.target.value })} /><FieldDescription>Real facts only. The AI receptionist repeats it to callers.</FieldDescription></Field>
        {area && (
          <Field><FieldLabel htmlFor="le-area">{area.label}</FieldLabel>
            <Input id="le-area" value={draft.details[area.key] ?? ""} onChange={(e) => set({ details: { ...draft.details, [area.key]: e.target.value } })} />
            {area.type === "list" && <FieldDescription>Separate with commas.</FieldDescription>}</Field>
        )}
        <HoursEditor hours={draft.hours} onChange={(hours) => set({ hours })} />
      </FieldGroup>
    );
  }
  if (section === "services") {
    const word = term("service").toLowerCase();
    return (
      <Rows items={draft.services} onChange={(services) => set({ services })} word={word} addLabel={`Add a ${word}`}
        empty={`No ${term("services").toLowerCase()} yet. The AI receptionist won't describe ones that aren't listed.`}
        fields={[["name", "Name"], ["price", "Price"], ["duration", "Length"], ["description", "Description", true]]} />
    );
  }
  if (section === "faqs") {
    return (
      <Rows items={draft.faqs} onChange={(faqs) => set({ faqs })} word="question" addLabel="Add a question"
        empty="No approved answers yet. Add the questions callers ask most, with the business's own answers."
        fields={[["question", "Question"], ["answer", "Answer", true]]} />
    );
  }
  if (section === "policies") {
    return (
      <FieldGroup>
        {POLICIES.map(([key, label]) => (
          <Field key={key}><FieldLabel htmlFor={`le-pol-${key}`}>{label}</FieldLabel>
            <Textarea id={`le-pol-${key}`} rows={2} value={draft.policies[key] ?? ""} onChange={(e) => set({ policies: { ...draft.policies, [key]: e.target.value } })} /></Field>
        ))}
      </FieldGroup>
    );
  }
  // rules: what it may do, when it hands over and to whom, and what it must never do
  const transfer = draft.escalation.transferTo;
  const setTransfer = (patch) => set({ escalation: { ...draft.escalation, transferTo: { ...transfer, ...patch } } });
  const toggle = (list, key, on) => (on ? [...list, key] : list.filter((x) => x !== key));
  return (
    <FieldGroup>
      <FieldSet>
        <FieldLegend variant="label">It may</FieldLegend>
        <div className="tw:flex tw:flex-col">{CAPABILITIES.map(([key, label]) => {
          const on = draft.capabilities.includes(key);
          // two way AI texting isn't on yet: a business that has it keeps it and can untick it
          const later = key === "handle_sms" && !on;
          return <Tick key={key} id={`le-cap-${key}`} label={label} checked={on} disabled={later} note={later ? "coming later" : ""}
            onChange={(v) => set({ capabilities: toggle(draft.capabilities, key, v) })} />;
        })}</div>
      </FieldSet>
      <FieldSet>
        <FieldLegend variant="label">It hands over to a person when</FieldLegend>
        <div className="tw:flex tw:flex-col">{ESCALATION_TRIGGERS.map(([key, label]) => (
          <Tick key={key} id={`le-hand-${key}`} label={label} checked={draft.escalation.triggers.includes(key)}
            onChange={(v) => set({ escalation: { ...draft.escalation, triggers: toggle(draft.escalation.triggers, key, v) } })} />
        ))}</div>
      </FieldSet>
      <div className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        <Field><FieldLabel htmlFor="le-tt">Hand over to</FieldLabel>
          <NativeSelect id="le-tt" className="tw:min-h-11" value={transfer.type} onChange={(e) => setTransfer({ type: e.target.value })}>
            {TRANSFER_TYPES.map(([key, label]) => <NativeSelectOption key={key} value={key}>{label}</NativeSelectOption>)}
          </NativeSelect></Field>
        <Field><FieldLabel htmlFor="le-tn">Their name</FieldLabel><Input id="le-tn" value={transfer.name} onChange={(e) => setTransfer({ name: e.target.value })} /></Field>
      </div>
      <UsPhone label="Transfer phone number" placeholder="(555) 555-0170" value={transfer.phone} onChange={(phone) => setTransfer({ phone })} />
      <Field><FieldLabel htmlFor="le-never">It must never</FieldLabel>
        <Textarea id="le-never" rows={3} value={draft.restrictions} onChange={(e) => set({ restrictions: e.target.value })} placeholder={"Never give medical advice\nNever promise a same day appointment"} />
        <FieldDescription>One per line.</FieldDescription></Field>
    </FieldGroup>
  );
}

export function LiveSectionEdit({ section, businessId, term = (k) => k, resave = false, onClose, onSaved }) {
  const part = LIVE_SECTIONS[section];
  const [loaded, setLoaded] = useState(null);   // { setup, config, industries }
  const [loadError, setLoadError] = useState("");
  const [draft, setDraft] = useState(null);
  const [saving, setSaving] = useState(false);
  const [problem, setProblem] = useState("");
  // a failed check or save puts focus on its message (CodeAnt on #857)
  const problemRef = useRef(null);
  useEffect(() => { if (problem) problemRef.current?.focus(); }, [problem]);
  const [attempt, setAttempt] = useState(0);
  const head = useRef(null);

  // the step as saved now, read when the form opens, never from an older copy of the page. Hours and services also need
  // the industry's own questions (onboardingConfig.js, by the industry's slug from the same list setup uses): without them
  // the save would drop the industry's details, so the form doesn't open until they are read.
  useEffect(() => {
    let current = true;
    const reads = [callOwnerFunction("setup_load", { businessId })];
    if (part.step === "operations") reads.push(callOwnerFunction("dashboard_data"));
    Promise.all(reads).then(([data, dash]) => {
      if (!current) return;
      const industries = Array.isArray(dash?.industries) ? dash.industries : [];
      const setup = fromServer(data, industries);
      const slug = industries.find((i) => i.id === setup.business.industryId)?.slug;
      if (part.step === "operations" && !slug) throw new Error("The business's industry couldn't be read.");
      setLoaded({ setup, config: onboardingFor(slug), industries });
      setDraft(structuredClone(setup[part.step]));
    }).catch((err) => current && setLoadError(friendlyError(err)));
    return () => { current = false; };
  }, [businessId, part.step, attempt]);
  useEffect(() => { head.current?.focus({ preventScroll: false }); }, []);

  // while a save is on its way the fields are locked (the fieldset below) and a late change is ignored, so nothing typed
  // after the save was built is lost when the form closes (CodeAnt on #857)
  const savingRef = useRef(false);
  const set = (patch) => { if (savingRef.current) return; setDraft((d) => ({ ...d, ...patch })); setProblem(""); };
  const changed = loaded && draft ? sectionChanged(section, loaded.setup[part.step], draft) : false;
  // the page's one leave question (router.js): switching tabs, Back to Businesses, opening setup or closing the page asks
  // first while this form has unsaved changes, as the voice and AI model editors do
  const changedRef = useRef(false);
  useEffect(() => { changedRef.current = changed; }, [changed]);
  useEffect(() => addLeaveGuard(() => changedRef.current), []);
  // the server's own record that this step's live update isn't confirmed yet: saving again sends it again, so Save is on
  // even without a change, after leaving the tab or a reload too (CodeAnt on #857)
  const pendingLive = Boolean(loaded?.setup?.liveSyncPending?.[part.step]);
  // Back and Cancel ask before unsaved changes are thrown away, as setup does (CodeAnt on #857)
  const [asking, setAsking] = useState(false);
  const leave = () => (changed ? setAsking(true) : onClose());

  async function save() {
    if (saving || savingRef.current) return;
    const check = sectionProblem(section, draft, loaded.config);
    if (check) { setProblem(`${check} Nothing was saved.`); return; }
    savingRef.current = true;
    setSaving(true);
    setProblem("");
    // the step as saved now, with this section's fields from the form on top (CodeAnt on #857: another section saved
    // meanwhile is kept). The voice is compared with the one saved now, so it is never sent back. A failed read saves
    // nothing and says so.
    let latest;
    try {
      latest = fromServer(await callOwnerFunction("setup_load", { businessId }), loaded.industries);
    } catch (err) {
      setProblem(`What is saved now couldn't be read, so nothing was saved. ${friendlyError(err)}`);
      savingRef.current = false;
      setSaving(false);
      return;
    }
    try {
      const now = withSection(section, latest[part.step], draft, loaded.config);
      const body = part.step === "receptionist"
        ? receptionistBody(businessId, now, latest.receptionist.voiceId)
        : operationsBody(businessId, now, loaded.config);
      const answer = await callOwnerFunction(`setup_save_${part.step}`, body);
      onSaved?.({ section, liveSyncWarning: Boolean(answer?.liveSyncWarning) });
    } catch (err) {
      setProblem(saveProblem(friendlyError(err), { unconfirmed: !refusedAnswer(err) }));
    } finally {
      savingRef.current = false;
      setSaving(false);
    }
  }

  return (
    <Card>
      <CardHeader>
        <div ref={head} tabIndex={-1} className="tw:outline-none"><H2>{section === "services" ? term("services") : part.title}</H2></div>
        <CardDescription>{part.description}</CardDescription>
        <CardAction><Button type="button" variant="ghost" size="sm" className="tw:min-h-11" onClick={leave} disabled={saving}><Icon name="arrow_back" size="sm" /> Back</Button></CardAction>
      </CardHeader>
      <CardContent className="tw:flex tw:max-w-2xl tw:flex-col tw:gap-5">
        <Alert>
          <Icon name="info" size="sm" />
          <AlertTitle className="tw:line-clamp-none">This business is live.</AlertTitle>
          <AlertDescription>A saved change reaches the next call. It is recorded in Activity with who made it.</AlertDescription>
        </Alert>
        {loadError ? (
          <Alert variant="destructive">
            <Icon name="error" size="sm" />
            <AlertTitle className="tw:line-clamp-none">The saved {part.title.toLowerCase()} couldn't be read, so nothing can be changed yet.</AlertTitle>
            <AlertDescription>{loadError}<Button type="button" variant="outline" size="sm" className="tw:mt-2 tw:min-h-11" onClick={() => { setLoadError(""); setAttempt((n) => n + 1); }}>Try again</Button></AlertDescription>
          </Alert>
        ) : !draft ? (
          <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" role="status">Reading what is saved now…</p>
        ) : (
          <fieldset disabled={saving} aria-busy={saving} className="tw:m-0 tw:min-w-0 tw:border-0 tw:p-0">
            <SectionFields section={section} draft={draft} set={set} term={term} config={loaded.config} />
          </fieldset>
        )}
        {problem && <Alert ref={problemRef} tabIndex={-1} variant="destructive" role="alert"><Icon name="error" size="sm" /><AlertTitle className="tw:line-clamp-none">{problem}</AlertTitle></Alert>}
      </CardContent>
      <CardFooter className="tw:justify-end tw:gap-2 tw:border-t">
        <Button type="button" variant="outline" className="tw:min-h-11" onClick={leave} disabled={saving}>Cancel</Button>
        <Button type="button" className="tw:min-h-11" onClick={save} disabled={!draft || saving || !(changed || resave || pendingLive)}>{saving ? "Saving…" : "Save changes"}</Button>
      </CardFooter>
      <AlertDialog open={asking} onOpenChange={setAsking}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Discard your changes?</AlertDialogTitle>
            <AlertDialogDescription>You changed {section === "services" ? term("services") : part.title} but haven&apos;t saved it. Leaving now loses those changes, and the AI receptionist keeps what is saved.</AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Keep editing</AlertDialogCancel>
            <AlertDialogAction variant="destructive" onClick={onClose}>Discard changes</AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </Card>
  );
}
