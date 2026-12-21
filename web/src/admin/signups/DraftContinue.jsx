// "Continue this signup" (D-348; the owner approved the mock-up, KitSignupDrafts chat-drafts-continue): one signup
// draft, its steps as the business sees them with who did each, the team's edit forms for the steps the team may fill
// (business details, Teach Ava, receptionist, plan, phone, notifications), the Help chat beside it and an activity log.
// Every save goes through the business's own step function on the server, from the version this page opened; the steps
// only the business can do stay locked. The business checks what the team filled in before Submit.
import { useCallback, useEffect, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import {
  AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter,
  AlertDialogHeader, AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from "@/components/ui/card";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Skeleton } from "@/components/ui/skeleton";
import { Textarea } from "@/components/ui/textarea";
import { StateView } from "@/components/zv/StateView.jsx";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { navigate } from "../../router";
import { viewerZone } from "../../lib/time";
import { FORWARD_WHEN, NOTIFY_EVENTS, TEACH, TIME_ZONES, TOP_QUESTIONS, cleanContent, usTime, validAreaCode, validPhone } from "../../signup/signupModel";
import { ChatThread } from "../supportChat/LiveChat.jsx";
import {
  REMOVE_REASONS, activityWhen, activityWords, changedElsewhere, chatChip, draftChips, draftRefusal, editKind, stepLabel, stepState, stepWords,
} from "./drafts.js";
import { codeOf } from "./signups.js";
import { draftContact, getDraft, removeDraft, saveDraftStep, sendFinishLink } from "./draftsApi.js";

const TAP = "tw:min-h-[var(--zella-tap-min)]";
const CARRIERS = [["verizon", "Verizon"], ["att", "AT&T"], ["tmobile", "T-Mobile"], ["other", "Another phone company"]];
const TIERS = [["core", "Core"], ["nova", "Nova"], ["apex", "Apex"]];

// one form per kind of step; each sends what the business's own step function takes
function BusinessForm({ draft, onSave, busy }) {
  const b = draft.business ?? {};
  const [v, setV] = useState({ name: b.name ?? "", industry_id: b.industry_id ?? "", website: b.website ?? "", address_line_1: b.address_line_1 ?? "",
    city: b.city ?? "", state: b.state ?? "", postal_code: b.postal_code ?? "", timezone: b.timezone ?? "America/New_York", locations: b.locations ?? "one", phone: "" });
  const set = (k) => (e) => setV((x) => ({ ...x, [k]: e.target.value }));
  const phoneBad = v.phone.trim() !== "" && !validPhone(v.phone);
  const send = () => {
    const out = { ...v };
    if (!out.phone.trim()) delete out.phone;   // left empty: the number on file stays
    onSave(out);
  };
  return (
    <FormCard onSave={send} busy={busy} disabled={v.name.trim().length < 2 || !v.industry_id || phoneBad}>
      <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="d-name">Business name</FieldLabel><Input id="d-name" maxLength={120} value={v.name} onChange={set("name")} /></Field>
      <Field><FieldLabel htmlFor="d-ind">Industry</FieldLabel>
        <NativeSelect id="d-ind" value={v.industry_id} onChange={set("industry_id")} className="tw:w-full">
          <NativeSelectOption value="">Choose an industry</NativeSelectOption>
          {(draft.industries ?? []).map((i) => <NativeSelectOption key={i.id} value={i.id}>{i.name}</NativeSelectOption>)}
        </NativeSelect></Field>
      <Field><FieldLabel htmlFor="d-web">Website</FieldLabel><Input id="d-web" maxLength={200} value={v.website} onChange={set("website")} placeholder="example.com" /></Field>
      <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="d-addr">Street address</FieldLabel><Input id="d-addr" maxLength={200} value={v.address_line_1} onChange={set("address_line_1")} /></Field>
      <Field><FieldLabel htmlFor="d-city">City</FieldLabel><Input id="d-city" maxLength={100} value={v.city} onChange={set("city")} /></Field>
      <div className="tw:grid tw:grid-cols-2 tw:gap-4">
        <Field><FieldLabel htmlFor="d-state">State</FieldLabel><Input id="d-state" maxLength={2} value={v.state} onChange={set("state")} placeholder="TX" /></Field>
        <Field><FieldLabel htmlFor="d-zip">ZIP</FieldLabel><Input id="d-zip" inputMode="numeric" maxLength={10} value={v.postal_code} onChange={set("postal_code")} /></Field>
      </div>
      <Field><FieldLabel htmlFor="d-tz">Time zone</FieldLabel>
        <NativeSelect id="d-tz" value={v.timezone} onChange={set("timezone")} className="tw:w-full">{TIME_ZONES.map(([z, w]) => <NativeSelectOption key={z} value={z}>{w}</NativeSelectOption>)}</NativeSelect></Field>
      <Field><FieldLabel htmlFor="d-loc">Locations</FieldLabel>
        <NativeSelect id="d-loc" value={v.locations} onChange={set("locations")} className="tw:w-full"><NativeSelectOption value="one">One location</NativeSelectOption><NativeSelectOption value="several">Several locations</NativeSelectOption></NativeSelect></Field>
      <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="d-phone">Business phone</FieldLabel>
        <Input id="d-phone" inputMode="tel" maxLength={20} value={v.phone} onChange={set("phone")} placeholder={b.phone_masked ? `Leave empty to keep the number ending ${b.phone_masked.replace(/\D/g, "")}` : "Optional"} aria-invalid={phoneBad || undefined} />
        <FieldDescription>{phoneBad ? "Enter a 10 digit US phone number." : "Only typed here when the business gave you a new number."}</FieldDescription></Field>
    </FormCard>
  );
}

function TeachForm({ step, draft, onSave, busy }) {
  const key = step.key.slice(6);
  const section = key === "top_questions" ? TOP_QUESTIONS : TEACH.find((t) => t.key === key);
  const saved = draft.teach?.[key]?.content ?? {};
  const [rows, setRows] = useState(() => (Array.isArray(saved.items) && saved.items.length ? saved.items : [{}]).map((r) => ({ ...r })));
  const [text, setText] = useState(section?.text ? String(saved[section.text[0]] ?? "") : "");
  if (!section) return null;
  const content = cleanContent(section, { items: rows, ...(section.text ? { [section.text[0]]: text } : {}) });
  const tooMany = section.max && content.items.length > section.max;
  const missing = section.required && content.items.length === 0;
  const half = section.both && content.items.some((r) => !r[section.fields[0][0]] || !r[section.fields[1][0]]);
  return (
    <FormCard onSave={() => onSave({ section: key, content })} busy={busy} disabled={Boolean(tooMany || missing || half)}
      hint={missing ? "Add at least one." : tooMany ? `Up to ${section.max}.` : half ? "Fill in both parts of each row." : ""}>
      <div className="tw:grid tw:gap-3 tw:sm:col-span-2">
        {rows.map((row, i) => (
          <div key={i} className="tw:grid tw:items-end tw:gap-2 tw:sm:grid-cols-[1fr_1fr_auto]">
            {section.fields.map(([f, label]) => (
              <Field key={f}><FieldLabel htmlFor={`t-${i}-${f}`}>{label}</FieldLabel>
                <Input id={`t-${i}-${f}`} maxLength={300} value={row[f] ?? ""} onChange={(e) => setRows((rs) => rs.map((r, j) => (j === i ? { ...r, [f]: e.target.value } : r)))} /></Field>
            ))}
            <Button variant="outline" className={TAP} aria-label={`Remove row ${i + 1}`} onClick={() => setRows((rs) => (rs.length > 1 ? rs.filter((_, j) => j !== i) : [{}]))}><Icon name="delete" size="sm" /></Button>
          </div>
        ))}
        {!section.max || rows.length < section.max ? <Button variant="outline" className={`${TAP} tw:w-fit`} onClick={() => setRows((rs) => [...rs, {}])}><Icon name="add" size="sm" />{section.add}</Button> : null}
      </div>
      {section.text ? <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="t-text">{section.text[1]}</FieldLabel><Textarea id="t-text" rows={2} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} /></Field> : null}
    </FormCard>
  );
}

function VoiceForm({ draft, onSave, busy }) {
  const v0 = draft.voice ?? {};
  const [voice, setVoice] = useState(v0.voice_id ?? draft.voices?.[0]?.id ?? "");
  const [langs, setLangs] = useState(v0.languages ?? ["en"]);
  const [name, setName] = useState(v0.receptionist_name ?? "Ava");
  const [greeting, setGreeting] = useState(v0.greeting ?? "");
  const toggle = (l) => setLangs((x) => (x.includes(l) ? x.filter((y) => y !== l) : [...x, l]));
  return (
    <FormCard onSave={() => onSave({ voice_id: voice, languages: langs, name: name.trim(), greeting: greeting.trim() })} busy={busy}
      disabled={!voice || !name.trim() || langs.length === 0} hint={langs.length === 0 ? "Choose at least one language." : ""}>
      <Field><FieldLabel htmlFor="v-voice">Voice</FieldLabel>
        <NativeSelect id="v-voice" value={voice} onChange={(e) => setVoice(e.target.value)} className="tw:w-full">
          {(draft.voices ?? []).map((c) => <NativeSelectOption key={c.id} value={c.id}>{c.name}{c.language === "es" ? ", Spanish" : ""}</NativeSelectOption>)}
        </NativeSelect></Field>
      <Field><FieldLabel htmlFor="v-name">Receptionist's name</FieldLabel><Input id="v-name" maxLength={40} value={name} onChange={(e) => setName(e.target.value)} /></Field>
      <fieldset className="tw:grid tw:gap-2 tw:sm:col-span-2"><legend className="tw:mb-1 tw:text-sm tw:font-medium">Languages</legend>
        {[["en", "English"], ["es", "Spanish"]].map(([l, w]) => (
          <label key={l} className={`tw:flex tw:items-center tw:gap-2 ${TAP}`}><Checkbox checked={langs.includes(l)} onCheckedChange={() => toggle(l)} />{w}</label>
        ))}
      </fieldset>
      <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="v-greet">Greeting</FieldLabel><Textarea id="v-greet" rows={2} maxLength={300} value={greeting} onChange={(e) => setGreeting(e.target.value)} />
        <FieldDescription>Optional. Up to 300 characters. Callers always hear that Ava is an AI receptionist.</FieldDescription></Field>
    </FormCard>
  );
}

function PlanForm({ draft, onSave, busy }) {
  const [tier, setTier] = useState(draft.plan?.tier ?? "nova");
  const [billing, setBilling] = useState(draft.plan?.interval ?? "monthly");
  return (
    <FormCard onSave={() => onSave({ tier, interval: billing, addons: [] })} busy={busy}
      note="A suggestion: the business confirms the plan and its add-ons, and pays for it themselves.">
      <Field><FieldLabel htmlFor="p-tier">Plan</FieldLabel><NativeSelect id="p-tier" value={tier} onChange={(e) => setTier(e.target.value)} className="tw:w-full">{TIERS.map(([k, w]) => <NativeSelectOption key={k} value={k}>{w}</NativeSelectOption>)}</NativeSelect></Field>
      <Field><FieldLabel htmlFor="p-int">Billing</FieldLabel><NativeSelect id="p-int" value={billing} onChange={(e) => setBilling(e.target.value)} className="tw:w-full"><NativeSelectOption value="monthly">Monthly</NativeSelectOption><NativeSelectOption value="yearly">Yearly</NativeSelectOption></NativeSelect></Field>
    </FormCard>
  );
}

function PhoneForm({ draft, onSave, busy }) {
  const p = draft.phone ?? {};
  const [choice, setChoice] = useState(p.choice ?? "new");
  const [area, setArea] = useState(p.area_code ?? "");
  const [number, setNumber] = useState("");
  const [carrier, setCarrier] = useState(p.carrier ?? "other");
  const [when, setWhen] = useState(p.forward_when ?? "always");
  const keepOld = choice === "keep" && !number.trim() && p.choice === "keep" && p.number_masked;
  const bad = choice === "new" ? !validAreaCode(area) : !(keepOld || validPhone(number));
  const send = () => onSave(choice === "new" ? { choice, area_code: area.trim() }
    : { choice, number: number.trim(), carrier, forward_when: when, ...(keepOld ? { keep_number: "true" } : {}) });
  return (
    <FormCard onSave={send} busy={busy} disabled={bad} note="Nothing is bought or forwarded until Zella Voice approves the signup.">
      <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="ph-choice">Phone</FieldLabel>
        <NativeSelect id="ph-choice" value={choice} onChange={(e) => setChoice(e.target.value)} className="tw:w-full"><NativeSelectOption value="new">A new local number</NativeSelectOption><NativeSelectOption value="keep">Keep their number and forward calls</NativeSelectOption></NativeSelect></Field>
      {choice === "new" ? (
        <Field><FieldLabel htmlFor="ph-area">Area code</FieldLabel><Input id="ph-area" inputMode="numeric" maxLength={3} value={area} onChange={(e) => setArea(e.target.value)} placeholder="512" />
          <FieldDescription>{area && !validAreaCode(area) ? "Enter a 3 digit US area code, like 512." : "The number is chosen in this area when approved."}</FieldDescription></Field>
      ) : (
        <>
          <Field><FieldLabel htmlFor="ph-num">Their number</FieldLabel><Input id="ph-num" inputMode="tel" maxLength={20} value={number} onChange={(e) => setNumber(e.target.value)} placeholder={p.number_masked ? `Leave empty to keep the number ending ${p.number_masked.replace(/\D/g, "")}` : "10 digit US number"} />
            <FieldDescription>{number && !validPhone(number) ? "Enter a 10 digit US phone number." : "Shown again only as its last 4 digits."}</FieldDescription></Field>
          <Field><FieldLabel htmlFor="ph-car">Phone company</FieldLabel><NativeSelect id="ph-car" value={carrier} onChange={(e) => setCarrier(e.target.value)} className="tw:w-full">{CARRIERS.map(([k, w]) => <NativeSelectOption key={k} value={k}>{w}</NativeSelectOption>)}</NativeSelect></Field>
          <Field className="tw:sm:col-span-2"><FieldLabel htmlFor="ph-when">Forward calls</FieldLabel><NativeSelect id="ph-when" value={when} onChange={(e) => setWhen(e.target.value)} className="tw:w-full">{FORWARD_WHEN.map(([k, w]) => <NativeSelectOption key={k} value={k}>{w}</NativeSelectOption>)}</NativeSelect></Field>
        </>
      )}
    </FormCard>
  );
}

function NotificationsForm({ draft, onSave, busy }) {
  const n = draft.notifications ?? {};
  const [email, setEmail] = useState(n.email ?? true);
  const [app, setApp] = useState(n.app ?? true);
  const [events, setEvents] = useState(n.events ?? ["new_call", "new_booking", "urgent_call"]);
  const toggle = (k) => setEvents((x) => (x.includes(k) ? x.filter((y) => y !== k) : [...x, k]));
  const hint = !email && !app ? "Turn on email or the app." : events.length === 0 ? "Choose at least one thing." : "";
  return (
    <FormCard onSave={() => onSave({ email, app, texts: false, events })} busy={busy} disabled={Boolean(hint)} hint={hint}>
      <fieldset className="tw:grid tw:gap-2"><legend className="tw:mb-1 tw:text-sm tw:font-medium">Where</legend>
        <label className={`tw:flex tw:items-center tw:gap-2 ${TAP}`}><Checkbox checked={email} onCheckedChange={(c) => setEmail(c === true)} />Email</label>
        <label className={`tw:flex tw:items-center tw:gap-2 ${TAP}`}><Checkbox checked={app} onCheckedChange={(c) => setApp(c === true)} />In the app</label>
      </fieldset>
      <fieldset className="tw:grid tw:gap-2"><legend className="tw:mb-1 tw:text-sm tw:font-medium">About</legend>
        {NOTIFY_EVENTS.map(([k, w]) => <label key={k} className={`tw:flex tw:items-center tw:gap-2 ${TAP}`}><Checkbox checked={events.includes(k)} onCheckedChange={() => toggle(k)} />{w}</label>)}
      </fieldset>
    </FormCard>
  );
}

function FormCard({ children, onSave, busy, disabled, hint, note }) {
  return (
    <Card className="tw:bg-[var(--zella-subtle)] tw:shadow-none">
      <CardContent className="tw:grid tw:gap-4 tw:sm:grid-cols-2">{children}</CardContent>
      <CardFooter className="tw:flex-wrap tw:justify-between tw:gap-2">
        <span className="tw:text-sm tw:text-muted-foreground">{hint || note || "The business sees this step marked \"Filled in by Zella Voice\" and checks it."}</span>
        <Button className={TAP} disabled={busy || disabled} onClick={onSave}>{busy ? "Saving" : "Save"}</Button>
      </CardFooter>
    </Card>
  );
}

const FORMS = { business: BusinessForm, teach: TeachForm, voice: VoiceForm, plan: PlanForm, phone: PhoneForm, notifications: NotificationsForm };

function StepRow({ step, draft, open, onOpen, onSave, busy }) {
  const st = stepState(step);
  const kind = editKind(step);
  const Form = kind ? FORMS[kind] : null;
  const zone = viewerZone();
  return (
    <li className="tw:grid tw:gap-2 tw:py-3">
      <div className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
        <div className="tw:grid tw:gap-0.5">
          <span className="tw:font-medium">{stepLabel(step.key)}</span>
          {step.by === "zella_voice" && step.marked_at ? <span className="tw:text-sm tw:text-muted-foreground">{step.marked_by ?? "Zella Voice"}, {usTime(step.marked_at, zone)}. Waiting for the business to check it.</span> : null}
        </div>
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2">
          <StatusBadge tone={st.tone}>{st.label}</StatusBadge>
          {step.business_only
            ? <span className="tw:flex tw:items-center tw:gap-1 tw:text-sm tw:text-muted-foreground"><Icon name="lock" size="sm" />Only the business can do this</span>
            : Form ? <Button variant={open ? "secondary" : "outline"} className={TAP} aria-expanded={open} onClick={() => onOpen(open ? null : step.key)}>{open ? "Close" : "Edit"}</Button> : null}
        </div>
      </div>
      {open && Form ? <Form step={step} draft={draft} busy={busy} onSave={(data) => onSave(kind, data)} /> : null}
    </li>
  );
}

function Activity({ list }) {
  const zone = viewerZone();
  return (
    <Card className="tw:gap-3">
      <CardHeader><CardTitle>Activity</CardTitle><CardDescription>Who changed what. The business sees which steps we filled in.</CardDescription></CardHeader>
      <CardContent>
        {list?.length ? (
          <ol className="tw:m-0 tw:grid tw:list-none tw:gap-3 tw:p-0">{list.slice(0, 20).map((e, i) => (
            <li key={`${e.at}-${i}`} className="tw:grid tw:text-sm"><span>{activityWords(e)}</span><span className="tw:text-xs tw:text-muted-foreground">{e.who}, {activityWhen(e, zone)}</span></li>
          ))}</ol>
        ) : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">Nothing yet.</p>}
      </CardContent>
    </Card>
  );
}

function RemoveDialog({ open, name, held, onCancel, onRemove, busy, error }) {
  const [reason, setReason] = useState("business_asked");
  return (
    <AlertDialog open={open} onOpenChange={(o) => { if (!o) onCancel(); }}>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>Delete this draft?</AlertDialogTitle>
          <AlertDialogDescription>
            {name ?? "This signup"} and everything entered so far are removed. {held ? "The card hold is released first, so they aren't charged. " : ""}This can't be undone.
          </AlertDialogDescription>
        </AlertDialogHeader>
        <Field>
          <FieldLabel htmlFor="del-reason">Reason</FieldLabel>
          <NativeSelect id="del-reason" value={reason} onChange={(e) => setReason(e.target.value)} className="tw:w-full">
            {REMOVE_REASONS.map((r) => <NativeSelectOption key={r.code} value={r.code}>{r.words}</NativeSelectOption>)}
          </NativeSelect>
          <FieldDescription>Recorded in the audit log.</FieldDescription>
        </Field>
        {error ? <p role="alert" className="tw:m-0 tw:text-sm tw:text-[var(--zella-danger)]">{error}</p> : null}
        <AlertDialogFooter>
          <AlertDialogCancel className={TAP}>Keep draft</AlertDialogCancel>
          <AlertDialogAction variant="destructive" className={TAP} disabled={busy} onClick={(e) => { e.preventDefault(); onRemove(reason); }}>{busy ? "Deleting" : "Delete draft"}</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  );
}

export function DraftContinue({ id, onBack }) {
  const [draft, setDraft] = useState(null);
  const [error, setError] = useState(null);
  const [openKey, setOpenKey] = useState(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState(null);   // { tone, title, text, reload }
  const [contact, setContact] = useState(null);
  const [removing, setRemoving] = useState(false);
  const [removeError, setRemoveError] = useState("");
  const load = useCallback(async () => {
    try { setDraft(await getDraft(id)); setError(null); } catch (e) { setError(e); }
  }, [id]);
  useEffect(() => { load(); }, [load]);

  const fail = (e) => setNotice({ tone: "danger", title: changedElsewhere(e) ? "This signup changed" : "Not saved", text: draftRefusal(e), reload: changedElsewhere(e) });
  async function save(kind, data) {
    setBusy(true); setNotice(null);
    try {
      await saveDraftStep(id, kind, data, draft.version);
      setOpenKey(null);
      setNotice({ tone: "success", title: "Saved", text: "The business sees this step marked \"Filled in by Zella Voice\" and checks it before Submit." });
      await load();
    } catch (e) { fail(e); } finally { setBusy(false); }
  }
  async function finishLink() {
    setBusy(true); setNotice(null);
    try { const r = await sendFinishLink(id); setNotice({ tone: "success", title: r?.email_sent ? "Finish link sent" : "Finish link ready", text: r?.words ?? "" }); await load(); }
    catch (e) { fail(e); } finally { setBusy(false); }
  }
  async function showContact() {
    try { setContact(await draftContact(id)); } catch (e) { fail(e); }
  }
  async function remove(reason) {
    setBusy(true); setRemoveError("");
    try { await removeDraft(id, reason, draft.version); setRemoving(false); navigate("/signups?show=drafts"); }
    catch (e) { setRemoveError(draftRefusal(e)); } finally { setBusy(false); }
  }

  const back = <Button variant="ghost" className={`${TAP} tw:w-fit`} onClick={onBack}><Icon name="arrow_back" size="sm" />Drafts</Button>;
  if (!draft) {
    return (
      <section className="zv tw:grid tw:gap-4">
        {back}
        {error ? (
          codeOf(error) === "NOT_ALLOWED"
            ? <StateView state="denied" title="You can't see signup drafts" detail="Drafts are for Zella Voice owners and support staff." />
            : <StateView state="error" title="We couldn't open this draft" detail={draftRefusal(error)} onRetry={load} />
        ) : <div role="status" aria-label="Loading the draft" className="tw:grid tw:gap-3">{[0, 1, 2].map((i) => <Skeleton key={i} className="tw:h-16 tw:w-full" />)}</div>}
      </section>
    );
  }
  const row = draft.row ?? {};
  const zone = viewerZone();
  const chat = chatChip(row.chat);
  const held = ["held", "ending"].includes(draft.hold?.state);
  return (
    <section className="zv tw:grid tw:gap-4">
      {back}
      <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div>
          <h1 className="tw:text-[length:var(--zella-text-page)] tw:font-semibold">Continue this signup</h1>
          <p className="tw:mt-1 tw:text-muted-foreground">{[row.business_name ?? "Not named yet", row.industry, `Started ${usTime(row.started_at, zone)}`, stepWords(row.step)].filter(Boolean).join(". ")}.</p>
          <div className="tw:mt-2 tw:flex tw:flex-wrap tw:gap-1">
            {chat ? <StatusBadge tone={chat.tone}><Icon name="chat" size="sm" />{chat.label}</StatusBadge> : null}
            {draftChips(row, zone).map((c) => <StatusBadge key={c.label} tone={c.tone}>{c.label}</StatusBadge>)}
          </div>
        </div>
        <div className="tw:flex tw:flex-wrap tw:gap-2">
          <Button className={TAP} disabled={busy} onClick={finishLink}><Icon name="send" size="sm" />Send finish link</Button>
          <Button variant="outline" className={`${TAP} tw:text-[var(--zella-danger)]`} disabled={busy} onClick={() => { setRemoveError(""); setRemoving(true); }}><Icon name="delete" size="sm" />Delete draft</Button>
        </div>
      </div>
      {notice ? (
        <Alert variant={notice.tone === "danger" ? "destructive" : "default"}>
          <Icon name={notice.tone === "danger" ? "error" : "check_circle"} size="sm" />
          <AlertTitle>{notice.title}</AlertTitle>
          <AlertDescription>{notice.text}{notice.reload ? <> <Button variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={() => { setNotice(null); setOpenKey(null); load(); }}>Reload</Button></> : null}</AlertDescription>
        </Alert>
      ) : (
        <Alert><Icon name="info" size="sm" /><AlertTitle>You fill in, the business submits</AlertTitle><AlertDescription>Nothing you enter here buys a number or charges a card. The business checks your changes, does the locked steps and presses Submit; approval works as usual.</AlertDescription></Alert>
      )}
      <div className="tw:grid tw:items-start tw:gap-6 tw:lg:grid-cols-[minmax(0,1fr)_22rem]">
        <Card>
          <CardHeader><CardTitle>Steps</CardTitle><CardDescription>The same steps the business sees, with who did each one.</CardDescription></CardHeader>
          <CardContent>
            <ul className="tw:m-0 tw:list-none tw:divide-y tw:divide-border tw:p-0">
              {(draft.steps ?? []).map((s) => <StepRow key={s.key} step={s} draft={draft} open={openKey === s.key} onOpen={setOpenKey} onSave={save} busy={busy} />)}
            </ul>
          </CardContent>
        </Card>
        <div className="tw:grid tw:gap-4 tw:lg:sticky tw:lg:top-20">
          {draft.chat?.id ? <ChatThread id={draft.chat.id} /> : (
            <Card className="tw:gap-2"><CardHeader><CardTitle>Help chat</CardTitle><CardDescription>No open chat. When the business opens Zella Voice Help, the chat shows here.</CardDescription></CardHeader></Card>
          )}
          <Card className="tw:gap-3">
            <CardHeader><CardTitle>Contact</CardTitle><CardDescription>Shown only when you ask, and logged.</CardDescription></CardHeader>
            <CardContent className="tw:grid tw:gap-1 tw:text-sm">
              {contact ? <><span>{contact.email ?? "No email"}</span><span>{contact.phone ?? "No phone number given"}</span></> : <span className="tw:text-muted-foreground">{row.email_masked}</span>}
            </CardContent>
            {!contact ? <CardFooter><Button variant="outline" className={TAP} onClick={showContact}><Icon name="visibility" size="sm" />Show contact details</Button></CardFooter> : null}
          </Card>
          <Activity list={draft.activity} />
        </div>
      </div>
      <RemoveDialog open={removing} name={row.business_name} held={held} busy={busy} error={removeError} onCancel={() => setRemoving(false)} onRemove={remove} />
    </section>
  );
}
