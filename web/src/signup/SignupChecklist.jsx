// Self sign-up step 9, the setup checklist after payment (ARCHITECTURE §10.21.13; the approved mock-ups SuChecklist,
// SuPhone and SuNotifications on origin/claude/self-signup-mockup). Five rows: payment (done), the ID photo, the phone,
// notifications (all three required) and one test call (recommended). Phone and notifications open their own page
// with Back and Save; the ID photo and the test call open under the list. Submit for approval opens when the three are
// done. Every save is a function of sql/zella_signup_checklist.sql that checks the caller and works on their own
// application only; the phone number to forward from is stored on the server and only its last four digits come back.
// Nothing is bought here: a new number's area code is noted, and the number is picked and bought at approval. The test
// call is the owner calling the receptionist from their own phone (owner, 21 Dec 2026): no number of theirs is asked for. After
// payment the earlier answers can still change until approval (D-339); the plan is locked.
import { useEffect, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Field, FieldDescription, FieldGroup, FieldLabel } from "@/components/ui/field";
import { Input } from "@/components/ui/input";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Progress } from "@/components/ui/progress";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Spinner } from "@/components/ui/spinner";
import { Switch } from "@/components/ui/switch";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { DOCUMENT_MAX_BYTES, DOCUMENT_TYPES } from "../onboardingConfig";
import { CARRIERS } from "../wizard/forwardingCodes";
import { checklistStatus, requestTestCall, reserveNumber, saveNotifications, submitSignup, uploadIdPhoto } from "./signupApi";
import { CHANGE_WORDS, FORWARD_WHEN, marksNeedReload, changesList, NOTIFY_DEFAULT, NOTIFY_EVENTS, REVIEW_MINUTES, areaCodeFrom, askedAreas, askedChanges, checklistDone, checklistRows, notificationProblem,
  phoneChanged, phoneDigits, signupError, validAreaCode, validPhone } from "./signupModel";
import { SignupFrame, SignupMessage, TAP } from "./SignupFrame";
import { TeachCardsPanel } from "./SignupTeach";
import { useTeamMarks } from "./teamMarksContext";
import { RECEPTIONIST } from "../receptionistName";

const BADGE = { required: <StatusBadge tone="neutral">Required</StatusBadge>, recommended: <StatusBadge tone="info">Recommended</StatusBadge> };
const DOT = { done: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]", review: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]",
  action: "tw:bg-[var(--zella-warning-bg)] tw:text-[var(--zella-warning)]", now: "tw:bg-[var(--zella-primary-soft)]", todo: "tw:bg-[var(--zella-subtle)] tw:text-muted-foreground" };

function Panel({ title, description, action, children, id }) {
  return (
    <section id={id} aria-label={title} className="zv-step-in tw:grid tw:gap-4 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:bg-card tw:p-4 tw:sm:p-5">
      <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:grid tw:gap-1"><h2 tabIndex={-1} data-panel-heading className="tw:font-semibold tw:outline-none">{title}</h2>{description ? <p className="tw:text-sm tw:text-muted-foreground">{description}</p> : null}</div>
        {action}
      </div>
      {children}
    </section>
  );
}

// a choice card: the whole card is the target, the radio on the right (the business step's pattern)
function Choice({ value, title, icon, badge, checked, children }) {
  return (
    <label htmlFor={`ck-${value}`} className={`tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:bg-card tw:p-4 ${checked ? "tw:border-[var(--zella-live)] tw:ring-1 tw:ring-[var(--zella-live)]" : "tw:border-border"}`}>
      <span className="tw:flex tw:min-w-0 tw:flex-1 tw:flex-col tw:gap-1">
        <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold"><Icon name={icon} size="sm" />{title}{badge}</span>
        <span className="tw:text-sm tw:text-muted-foreground">{children}</span>
      </span>
      <RadioGroupItem id={`ck-${value}`} value={value} className="tw:mt-1" />
    </label>
  );
}

/* ---------------- the ID photo, under the list ---------------- */

function IdPanel({ businessId, onSaved, needsNew }) {
  const camera = useRef(null);
  const input = useRef(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  async function send(file) {
    setProblem("");
    if (!file) return;
    if (!DOCUMENT_TYPES.includes(file.type)) { setProblem("Upload a photo (JPG, PNG, WEBP or HEIC) or a PDF."); return; }
    if (file.size > DOCUMENT_MAX_BYTES) { setProblem("Files must be 10 MB or smaller."); return; }
    setBusy(true);
    try { onSaved(await uploadIdPhoto(businessId, file)); }
    catch (e) { setProblem(signupError(e)); }
    finally { setBusy(false); for (const el of [camera.current, input.current]) if (el) el.value = ""; }
  }
  return (
    <Panel id="ck-id" title={needsNew ? "Send a new photo of your ID" : "Verify your identity"}
      description="Zella Voice checks it by hand. It is stored privately and only used to confirm who owns the business.">
      {/* two inputs: the camera one opens the camera on a phone; the other picks a saved photo or a PDF */}
      <input ref={camera} type="file" accept="image/*" capture="environment" tabIndex={-1} className="tw:sr-only" aria-hidden="true" onChange={(e) => send(e.target.files?.[0])} />
      <input ref={input} type="file" accept={DOCUMENT_TYPES.join(",")} tabIndex={-1} className="tw:sr-only" aria-hidden="true" onChange={(e) => send(e.target.files?.[0])} />
      <div className="tw:grid tw:min-h-[150px] tw:place-items-center tw:gap-3 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-dashed tw:border-[var(--zella-border-strong)] tw:bg-[var(--zella-alt)] tw:p-4 tw:text-center tw:text-sm">
        {busy ? (
          <span role="status" className="tw:grid tw:justify-items-center tw:gap-2"><Spinner /><span className="tw:font-semibold">Sending your photo</span><span className="tw:text-muted-foreground">This takes a few seconds.</span></span>
        ) : (
          <div className="tw:flex tw:flex-wrap tw:justify-center tw:gap-2">
            <Button className={TAP} onClick={() => camera.current?.click()}><Icon name="photo_camera" size="sm" />Take a photo</Button>
            <Button variant="outline" className={TAP} onClick={() => input.current?.click()}><Icon name="upload_file" size="sm" />Upload a file</Button>
          </div>
        )}
      </div>
      <p className="tw:text-sm tw:text-muted-foreground">A driver's license, state ID or passport. JPG, PNG, WEBP, HEIC or PDF, up to 10 MB.</p>
      {problem ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
    </Panel>
  );
}

/* ---------------- one test call, under the list ---------------- */

function TestCallPanel({ open, item, onSaved }) {
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  if (!open) {
    return (
      <Panel id="ck-call" title={`Call ${RECEPTIONIST} yourself`} description={`Call ${RECEPTIONIST} from your phone and hear her answer like a customer would, in one call of up to 2 minutes.`}>
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-alt)] tw:p-3">
          <Icon name="schedule" size="sm" />
          <span><span className="tw:block tw:font-semibold">Test calls open soon</span><span className="tw:text-sm tw:text-muted-foreground">You can submit without one. Your first calls after approval are the real test.</span></span>
        </div>
      </Panel>
    );
  }
  if (item?.state === "requested") {
    return (
      <Panel id="ck-call" title={`Call ${RECEPTIONIST} yourself`} description="One call of up to 2 minutes, from your phone.">
        <div className="tw:flex tw:items-center tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:bg-[var(--zella-primary-soft)] tw:p-3">
          <Icon name="call" size="sm" />
          <span><span className="tw:block tw:font-semibold">Your test call is requested</span><span className="tw:text-sm tw:text-muted-foreground">Call {RECEPTIONIST} from your phone once her test line is connected. It shows here. Talk to her like a customer would.</span></span>
        </div>
      </Panel>
    );
  }
  async function ask() {
    setProblem(""); setBusy(true);
    try { onSaved(await requestTestCall()); }
    catch (e) { setProblem(signupError(e)); }
    finally { setBusy(false); }
  }
  return (
    <Panel id="ck-call" title={`Call ${RECEPTIONIST} from your phone`} description={`You call ${RECEPTIONIST}'s test line from your own phone and talk to her like a customer would, up to 2 minutes. Up to 3 a day. We don't need your number.`}>
      {problem ? <p role="alert" className="tw:text-sm tw:text-[var(--zella-danger)]">{problem}</p> : null}
      <div><Button className={TAP} disabled={busy} aria-busy={busy || undefined} onClick={ask}>{busy ? <Spinner /> : <Icon name="call" size="sm" />}Request a test call</Button></div>
    </Panel>
  );
}

/* ---------------- the phone page ---------------- */

export function SignupPhone({ item, businessPhone, searchOpen, onBack, onSaved }) {
  const [pick, setPick] = useState(item?.choice ?? "keep");
  const [area, setArea] = useState(item?.area_code ?? areaCodeFrom(businessPhone));
  const [number, setNumber] = useState(item?.choice === "keep" ? "" : businessPhone ?? "");
  const [carrier, setCarrier] = useState(item?.carrier ?? "");
  const [when, setWhen] = useState(item?.forward_when ?? "always");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const kept = item?.choice === "keep" && item?.number_masked;   // a saved number is never sent back: only its last four
  const hint = pick === "new" ? (validAreaCode(area) ? null : "Enter a 3 digit area code.")
    : !carrier ? "Choose your phone company."
    : kept && !number ? null
    : validPhone(number) ? null : "Enter your 10 digit business number.";
  async function save() {
    setError("");
    if (pick === "new" ? item?.choice === "new" && item?.area_code === area.trim() : !phoneChanged(item, { pick, number, carrier, when })) { onBack(); return; }   // nothing changed
    setBusy(true);
    try {
      // a blank number keeps the saved one (keep_number): a new phone company or forwarding choice still saves
      const out = pick === "new" ? await reserveNumber("new", { area_code: area.trim() })
        : await reserveNumber("keep", kept && !phoneDigits(number) ? { keep_number: true, carrier, forward_when: when } : { number: phoneDigits(number), carrier, forward_when: when });
      onSaved(out);
    } catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  }
  return (
    <SignupFrame step="setup" title="How should callers reach your AI receptionist?" lead="You can change this later." onBack={onBack} next="Save" onNext={save} hint={hint} busy={busy} error={error}>
      <div className="tw:grid tw:gap-5">
        <RadioGroup value={pick} onValueChange={setPick} aria-label="Your phone" className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
          <Choice value="new" icon="add_call" title="Get a new local number" checked={pick === "new"}>We note your area code. Your number is picked and bought when Zella Voice approves your business.</Choice>
          <Choice value="keep" icon="phone_forwarded" title="Keep my number" checked={pick === "keep"} badge={<StatusBadge tone="info">Most chosen</StatusBadge>}>Your number stays with your phone company and you forward calls to Zella Voice. Moving your number to Zella Voice comes later, from your CRM.</Choice>
        </RadioGroup>
        {pick === "new" ? (
          <Panel title="Your area code" description="We note your area code now. Your number is picked and bought when Zella Voice approves your business. Nothing is charged for it now.">
            <Field>
              <FieldLabel htmlFor="ck-area">Area code</FieldLabel>
              <Input id="ck-area" value={area} onChange={(e) => setArea(e.target.value.replace(/\D/g, "").slice(0, 3))} inputMode="numeric" maxLength={3} placeholder="512" className="tw:h-11 tw:max-w-[160px] tw:tabular-nums" />
            </Field>
            {!searchOpen ? <p className="tw:flex tw:items-center tw:gap-2 tw:text-sm tw:text-muted-foreground"><Icon name="schedule" size="sm" />Number search opens soon. Until then we choose a number in your area code with you at approval.</p> : null}
          </Panel>
        ) : (
          <Panel title="Your business number" description="The number your customers call today.">
            <FieldGroup>
              <Field>
                <FieldLabel htmlFor="ck-num">Number</FieldLabel>
                <Input id="ck-num" value={number} onChange={(e) => setNumber(e.target.value)} inputMode="tel" autoComplete="tel" placeholder={kept ? `Saved: number ending ${item.number_masked.slice(-4)}` : "(512) 555 0142"} className="tw:h-11" />
                {kept ? <FieldDescription>We keep it private. Type it again only to change it.</FieldDescription> : null}
              </Field>
              <Field>
                <FieldLabel htmlFor="ck-carrier">Your phone company</FieldLabel>
                <NativeSelect id="ck-carrier" value={carrier} onChange={(e) => setCarrier(e.target.value)} className="tw:w-full">
                  <NativeSelectOption value="">Choose</NativeSelectOption>
                  {CARRIERS.map(([v, l]) => <NativeSelectOption key={v} value={v}>{l}</NativeSelectOption>)}
                </NativeSelect>
                <FieldDescription>We show the forwarding steps for your phone company once your business is approved.</FieldDescription>
              </Field>
              <Field>
                <FieldLabel id="ck-when-label">Forward to {RECEPTIONIST}</FieldLabel>
                <RadioGroup value={when} onValueChange={setWhen} aria-labelledby="ck-when-label" className="tw:grid tw:gap-2">
                  {FORWARD_WHEN.map(([v, t, d]) => (
                    <label key={v} htmlFor={`ck-when-${v}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-start tw:gap-3 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-border tw:p-3">
                      <RadioGroupItem id={`ck-when-${v}`} value={v} className="tw:mt-0.5" />
                      <span><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
                    </label>
                  ))}
                </RadioGroup>
              </Field>
            </FieldGroup>
          </Panel>
        )}
      </div>
    </SignupFrame>
  );
}

/* ---------------- the notifications page ---------------- */

export function SignupNotifications({ item, email, onBack, onSaved }) {
  const [p, setP] = useState(() => ({ ...NOTIFY_DEFAULT, ...(item?.prefs ?? {}), texts: false }));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const where = [["email", "mail", "Email", email || "The email you signed up with"], ["app", "notifications", "In the Zella Voice app and CRM", "On your phone and computer"]];
  const toggle = (k) => setP((x) => ({ ...x, events: x.events.includes(k) ? x.events.filter((e) => e !== k) : [...x.events, k] }));
  async function save() {
    setError(""); setBusy(true);
    try { onSaved(await saveNotifications({ email: p.email, app: p.app, texts: false, events: p.events })); }
    catch (e) { setError(signupError(e)); }
    finally { setBusy(false); }
  }
  return (
    <SignupFrame step="setup" title="How should we tell you about calls?" lead="You can change this any time in Settings." onBack={onBack} next="Save" onNext={save} hint={notificationProblem(p)} busy={busy} error={error}>
      <div className="tw:grid tw:gap-4">
        <Panel title="Where">
          {where.map(([k, icon, t, d]) => (
            <label key={k} htmlFor={`ck-where-${k}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3">
              <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name={icon} size="sm" /></span>
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:block tw:font-medium">{t}</span><span className="tw:block tw:truncate tw:text-sm tw:text-muted-foreground">{d}</span></span>
              <Switch id={`ck-where-${k}`} checked={p[k]} onCheckedChange={(v) => setP((x) => ({ ...x, [k]: v }))} aria-label={t} />
            </label>
          ))}
          <label htmlFor="ck-where-texts" className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:items-center tw:gap-3">
            <span className="tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full tw:bg-[var(--zella-subtle)]"><Icon name="sms" size="sm" /></span>
            <span className="tw:flex-1"><span className="tw:block tw:font-medium">Text messages to you</span><span className="tw:text-sm tw:text-muted-foreground">Coming soon</span></span>
            <Switch id="ck-where-texts" checked={false} disabled aria-label="Text messages to you, coming soon" />
          </label>
        </Panel>
        <Panel title="What">
          {NOTIFY_EVENTS.map(([k, t, d]) => (
            <label key={k} htmlFor={`ck-ev-${k}`} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:items-center tw:gap-3">
              <Checkbox id={`ck-ev-${k}`} checked={p.events.includes(k)} onCheckedChange={() => toggle(k)} />
              <span><span className="tw:block tw:font-medium">{t}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
            </label>
          ))}
        </Panel>
      </div>
    </SignupFrame>
  );
}

/* ---------------- what Zella Voice asked to change (sql/zella_signup_approval.sql) ---------------- */

// each item with where to fix it: the business, Teach the receptionist and the receptionist reopen their own step (the server opens
// them only while they are asked); the ID photo, phone, notifications and test call are rows of this list
function ChangesAsked({ changes, message, go, onFix }) {
  const items = Array.isArray(changes?.items) ? changes.items : [];
  return (
    <Alert>
      <Icon name="edit_note" size="sm" />
      <AlertTitle>Zella Voice asked for a few changes</AlertTitle>
      <AlertDescription className="tw:grid tw:gap-3">
        {changes?.message || message ? <p className="tw:m-0">{changes?.message || message}</p> : <p className="tw:m-0">Update what's listed, then send it back. Nothing is charged again.</p>}
        {items.length ? (
          <ul className="tw:m-0 tw:grid tw:list-none tw:gap-2 tw:p-0">
            {items.map((x, i) => {
              const w = CHANGE_WORDS[x?.area];
              return (
                <li key={i} className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
                  <span><span className="tw:font-medium tw:text-foreground">{x?.words ?? w?.label ?? "Something else"}</span>{x?.note ? <span className="tw:block tw:text-sm">{x.note}</span> : null}</span>
                  {w?.step ? <Button variant="outline" className={TAP} onClick={() => go(w.step)}>Change</Button>
                    : w?.row ? <Button variant="outline" className={TAP} onClick={() => onFix(w.row)}>Fix</Button> : null}
                </li>
              );
            })}
          </ul>
        ) : null}
        <p className="tw:m-0 tw:text-sm">When it's done, press Send back for review. Nothing is charged again.</p>
      </AlertDescription>
    </Alert>
  );
}

/* ---------------- the checklist ---------------- */

// focus: an opened panel's heading takes it; after a save it comes back to that row's button, or to the progress line
// when the row shows a badge instead (done, being checked)
function focusPanel(id) {
  requestAnimationFrame(() => {
    const el = document.getElementById(id);
    el?.scrollIntoView?.({ behavior: "smooth", block: "nearest" });
    el?.querySelector?.("[data-panel-heading]")?.focus?.({ preventScroll: true });
  });
}
function returnFocus(key) {
  requestAnimationFrame(() => {
    (document.getElementById(`ck-toggle-${key}`) ?? document.getElementById("ck-progress"))?.focus?.();
  });
}

export function SignupChecklist({ status, refresh, go, session }) {
  const { reload } = useTeamMarks();
  const [data, setData] = useState(null);      // zella_signup_checklist_status
  const [problem, setProblem] = useState("");
  const [attempt, setAttempt] = useState(0);
  const [view, setView] = useState("list");    // list, phone, notifications
  const [open, setOpen] = useState("");        // id, call: the panel under the list
  const [teachSaved, setTeachSaved] = useState({});   // Teach the receptionist answers saved here, laid over the stored ones (#929 review)
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [saved, setSaved] = useState(null);
  const last = useRef("");                     // the row whose panel or page was open: focus goes back to it

  useEffect(() => {
    let live = true;
    checklistStatus().then((d) => { if (live) { setData(d); setProblem(""); } }).catch((e) => { if (live) setProblem(signupError(e)); });
    return () => { live = false; };
  }, [attempt]);

  // a save answers { items, status }: the list updates in place, "Saved just now" shows
  const take = (out) => {
    if (out?.items) setData((d) => ({ ...d, items: out.items, application: { ...d.application, status: out.status ?? d.application.status } }));
    else setAttempt((n) => n + 1);   // the ID confirm answers its own shape: read the list again
    setSaved("saved"); setView("list"); setOpen("");
    if (last.current) returnFocus(last.current);
  };

  if (problem) {
    return (
      <SignupMessage icon="wifi_off" title="We couldn't load your setup" action={<Button className={TAP} onClick={() => { setProblem(""); setAttempt((n) => n + 1); }}>Try again</Button>}>
        {problem}
      </SignupMessage>
    );
  }
  if (!data) return <div className="zv tw:grid tw:min-h-screen tw:place-items-center tw:bg-[var(--zella-bg)]" role="status" aria-label="Loading"><Spinner /></div>;

  const items = data.items ?? {};
  const businessPhone = status?.application?.business?.phone ?? "";
  if (view === "phone") return <SignupPhone item={items.phone} businessPhone={businessPhone} searchOpen={data.number_search_open === true} onBack={() => setView("list")} onSaved={take} />;
  if (view === "notifications") return <SignupNotifications item={items.notifications} email={session?.user?.email} onBack={() => setView("list")} onSaved={take} />;

  const rows = checklistRows(items);   // the viewer's own time zone for the hold's date
  const done = checklistDone(rows);
  const ready = items.ready === true;
  const changes = data.application?.status === "changes_requested";
  const asked = changes ? askedAreas(askedChanges(data)) : [];
  const act = (key) => {
    setSaved(null);
    last.current = key === "call" ? "test_call" : key;
    if (key === "phone" || key === "notifications") { setView(key); return; }
    // D-340: the seven Teach the receptionist cards open under the list
    if (key === "teach") { setOpen(open === "teach" ? "" : "teach"); if (open !== "teach") focusPanel("teach-panel-title"); return; }
    const opening = open !== key;
    setOpen(opening ? key : "");
    if (opening) focusPanel(`ck-${key === "id" ? "id" : "call"}`);
  };
  async function submit() {
    setError(""); setBusy(true);
    // the status is read again first, so the stale "paid" never sends the owner back here from Waiting
    try { await submitSignup(); await refresh(); go("waiting"); }
    catch (e) {
      if (String(e?.message).includes("ALREADY_SUBMITTED")) {
        try { await refresh(); go("waiting"); } catch (e2) { setError(signupError(e2)); }
      } else {
        setError(signupError(e));
        // the team's steps aren't all checked: load them again so the banner at the top shows (PR 935, 5006592365)
        if (marksNeedReload(e) && reload) reload();
      }
    }
    finally { setBusy(false); }
  }
  return (
    <SignupFrame step="setup" title="Almost there" lead="A few quick things before we go live. Your answers save as you go." saved={saved}
      next={changes ? "Send back for review" : "Submit for approval"} onNext={submit} busy={busy} error={error}
      hint={ready ? undefined : `Opens when your ID, phone, notifications and Teach ${RECEPTIONIST} are done.`}>
      <div className="tw:grid tw:gap-4">
        {changes ? <ChangesAsked changes={askedChanges(data)} message={changesList(data.application).message} go={go} onFix={act} /> : null}
        <div className="tw:flex tw:items-center tw:justify-between tw:gap-3"><span id="ck-progress" tabIndex={-1} className="tw:text-sm tw:text-muted-foreground tw:outline-none">{done} of {rows.length} done</span>{ready ? <StatusBadge tone="success">Ready to submit</StatusBadge> : <StatusBadge tone="warning">Action needed</StatusBadge>}</div>
        <Progress value={(done / rows.length) * 100} aria-label="Setup progress" className="tw:[&>*]:duration-500" />
        <ol className="tw:divide-y tw:divide-border tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border">
          {rows.map(([key, t, d, s, label, icon, badge, rowBadge]) => (
            <li key={key} className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:flex-wrap tw:items-center tw:gap-3 tw:px-4 tw:py-3">
              <span className={`tw:grid tw:size-8 tw:shrink-0 tw:place-items-center tw:rounded-full ${DOT[s]}`}><Icon name={s === "done" ? "check" : icon} size="sm" /></span>
              <span className="tw:min-w-0 tw:flex-1"><span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-medium">{t}{s !== "done" && s !== "review" && badge ? BADGE[badge] : null}</span><span className="tw:text-sm tw:text-muted-foreground">{d}</span></span>
              {key === "payment" && s !== "done" ? <Button id="ck-toggle-payment" className={TAP} onClick={() => go("pay")}>{label}</Button>
                : key === "payment" ? <StatusBadge tone={rowBadge?.tone}>{rowBadge?.label}</StatusBadge>
                : s === "review" && key === "id" && asked.includes("id") ? <Button id="ck-toggle-id" className={TAP} onClick={() => act("id")} aria-expanded={open === "id"}>Send a new photo</Button>
                : s === "review" ? <StatusBadge tone="info">Being checked</StatusBadge>
                : s === "now" ? <StatusBadge tone="info">Requested</StatusBadge>
                : s === "done" && key === "id" ? <StatusBadge tone="success">Done</StatusBadge>
                : <Button id={`ck-toggle-${key}`} className={TAP} variant={s === "action" ? "default" : "outline"} aria-expanded={key === "id" || key === "test_call" || key === "teach" ? open === (key === "id" ? "id" : key === "teach" ? "teach" : "call") : undefined} onClick={() => act(key === "test_call" ? "call" : key)}>{label}</Button>}
            </li>
          ))}
        </ol>
        <p className="tw:text-sm tw:text-muted-foreground">{ready ? `Zella Voice usually reviews a business in about ${REVIEW_MINUTES} minutes.` : "The test call is recommended, not required."}</p>
        {open === "id" ? <IdPanel businessId={data.application?.business_id} needsNew={items.id?.state === "needs_new" || asked.includes("id")} onSaved={take} /> : null}
        {open === "call" ? <TestCallPanel open={data.test_calls_open === true} item={items.test_call} onSaved={take} /> : null}
        {open === "teach" ? <TeachCardsPanel status={status} saved={teachSaved} onSaved={(key, v) => { setTeachSaved((m) => ({ ...m, [key]: v })); setAttempt((n) => n + 1); }} locked={busy} /> : null}
        {/* D-339: until approval the answers before payment can still change; the plan is paid and locked. While changes
            are asked (D-338) only the steps asked reopen, and the list above links to them */}
        {changes ? null : <section aria-labelledby="ck-answers" className="tw:grid tw:gap-2 tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border tw:p-4">
          <h2 id="ck-answers" className="tw:font-semibold">Your answers</h2>
          <p className="tw:text-sm tw:text-muted-foreground">You can still change these until Zella Voice approves your business. Your plan is set; change it from Billing once you're live.</p>
          <div className="tw:flex tw:flex-wrap tw:gap-2">
            <Button variant="outline" className={TAP} onClick={() => go("business")}><Icon name="storefront" size="sm" />Business</Button>
            <Button variant="outline" className={TAP} onClick={() => go("teach")}><Icon name="school" size="sm" />Teach {RECEPTIONIST}</Button>
            <Button variant="outline" className={TAP} onClick={() => go("voice")}><Icon name="record_voice_over" size="sm" />Receptionist</Button>
          </div>
        </section>}
      </div>
    </SignupFrame>
  );
}
