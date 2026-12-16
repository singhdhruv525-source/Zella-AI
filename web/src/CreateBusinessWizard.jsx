import { automationDefaultsFor } from "./industryAutomations";
import { checkEmail, checkUrl, validatePhone } from "./formValidation";
import { useEffect, useMemo, useRef, useState } from "react";
import "./CreateBusinessWizard.css";
import "./settings/settings.css";
import { supabase } from "./supabase";
import { Icon } from "./BusinessUI";
import { DOCUMENT_KINDS, missingDetails, onboardingFor } from "./onboardingConfig";
import { friendlyError } from "./admin/adminOps";
import { addLeaveGuard } from "./router";
import { RESUME_AT, committedSnapshot, hasUnsavedChanges, namedStep, openingStep, resumeInputs, sameStep, savedResume, savedStepKeys, stepIndexOf, stepProgress, visibleSteps, voicesNeedLoading } from "./wizardProgress";
import { duplicateCheck, duplicateState, matchedWords, newCreationKey } from "./businessDuplicates";
import PlanStep, { loadPlanInfo } from "./PlanStep";
import { loadVoice } from "./settings/voiceApi";
import { AutomationsPlanStep } from "./wizard/AutomationsStep";
import { withinPlan } from "./wizard/automationPlan.js";
import { AiTextingCard } from "./wizard/AiTextingCard.jsx";
import { textingInput } from "./wizard/aiTexting.js";
import { BusinessStep } from "./wizard/BusinessStep";
import { CrmSetupStep } from "./wizard/CrmSetupStep";
import { ConnectionsStep, IntegrationsStep, SpamSection } from "./wizard/IntegrationsStep";
import { TextingStep } from "./wizard/TextingStep";
import { areaCodeProblem } from "./wizard/usPhone.js";
import { keepTyped, textingCommitted, textingTaxProblem } from "./wizard/textingSteps.js";
import { OperationsStep } from "./wizard/OperationsStep";
import { DocumentsSection, OwnerStep } from "./wizard/OwnerStep";
import { ReceptionistStep } from "./wizard/ReceptionistStep";
import { ReviewStep } from "./wizard/ReviewStep";
import { TeamStep } from "./wizard/TeamStep";
import { KNOWN_LIMIT, TEAM_LIMIT, knownIds, personProblems } from "./wizard/teamStep.js";
import { UnsavedConfirm } from "./ui/ConfirmPopup";
import { callOwnerFunction } from "./wizard/api";
import { Badge } from "./wizard/fields";
import { DAYS, STEPS as ALL_STEPS } from "./wizard/options";
import AddonsStep from "./wizard/AddonsStep";
import LocationsStep from "./wizard/LocationsStep";
import { api as locationsApi } from "./business/locationsApi";
import { locationsAfterRead, locationsNotice, locationsStepShown, locationsStepState } from "./business/locations.js";
import { emptySetup, fromServer, reviewRows, termFor } from "./wizard/setupData";
import { fallbackSaved } from "./wizard/fallback.js";
import { agreedRows, doneCount, finishBlockers, liveUpdateWords, pendingAfterCheck, railGroups, railLabel, refusedAnswer, saveOutcome, saveProblem, savedHeader, savedWords, setupTitle } from "./wizard/groups";
import { callPreview, goLiveCount, previewStatus } from "./wizard/preview";
import IndustryBadge from "./admin/spaces/IndustryBadge.jsx";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Sheet, SheetContent, SheetDescription, SheetTitle } from "@/components/ui/sheet";
import SetupStepper from "./wizard/SetupStepper.jsx";
import { displayIdentity } from "./admin/spaces/identity.js";
import { dayProblem } from "./wizard/hoursRanges.js";

// what each step is for, under its heading (owner-approved mock-up, 14 Dec 2026); a step without a line here shows its
// own sections' words instead
const STEP_INTRO = {
  business: "Who the business is. The industry decides its words, modules and AI receptionist wording.",
  operations: "When the business is open, what it does, and how visits are booked. The AI receptionist says only what is here.",
  // the AI receptionist step (owner, 16 Dec 2026: business wording, mock-up create-receptionist)
  receptionist: "The AI receptionist's identity and voice, conversation style, allowed actions and call transfers.",
  integrations: "The number callers reach the AI receptionist on, and where calls go when it can't take them.",
  texting: "US phone networks must approve every business that texts customers. Most of this is filled in from earlier steps; check it and fill the gaps.",
  connections: "The calendar, mailbox and lead sources the business uses, and how calls and texts that look like spam are handled. Each one shows Not connected until it is connected and verified after setup.",
  owner: "Who owns the business. They get the invitation when you finish setup, then verify their photo ID.",
  automations: "What Zella Voice does on its own for this business, and when, as its plan allows.",
  // the plan comes second (D-311): it decides what the later steps offer (owner approved mock-up create-plan, 15 Dec 2026)
  plan: "The plan decides what the next steps offer: phone numbers, locations, the team, automations and more.",
  team: "Who callers can book with. The AI receptionist offers their free times.",
};
import { WIZARD_HELD } from "./copy/inviteOutcome";

// callOwnerFunction is imported from here by many admin pages; it lives in wizard/api.js.
export { callOwnerFunction } from "./wizard/api";

// The required verification documents are uploaded and none was rejected (or document storage isn't switched on).
const docsReadyOf = (s) => !s.documentsAvailable
  || DOCUMENT_KINDS.filter((k) => k.required).every((k) => s.documents.some((d) => d.kind === k.kind && d.status !== "rejected"));

// startStep: a step key (wizardProgress.js) to open a saved business at, from an Edit button on its page; without it a
// saved business opens where its setup resumes.
// The pinned footer's height on the wizard (--wiz-footer-h), so a step's own pinned bar rests on top of it instead of
// over it (plan/planStep.css --ps-bar-bottom). Kept current as the footer grows (an error line) or shrinks.
function footerHeight(el) {
  const root = el?.closest(".wiz");
  if (!root || typeof ResizeObserver === "undefined") return undefined;
  const observer = new ResizeObserver(() => root.style.setProperty("--wiz-footer-h", `${el.offsetHeight}px`));
  observer.observe(el);
  return () => { observer.disconnect(); root.style.removeProperty("--wiz-footer-h"); };
}

export default function CreateBusinessWizard({ businessId: initialBusinessId, startStep = null, industries, industryError, onRetryIndustries, loadingIndustries, onClose }) {
  const [setup, setSetup] = useState(emptySetup);
  const [businessId, setBusinessId] = useState(initialBusinessId || null);
  const [stepAt, setStepAt] = useState({ index: 0, steps: null });   // an index, and the steps it was chosen in
  // Locations is a step only when the server says this business can have more than one (business/locations.js); the
  // steps are worked out here, so every index below is into the steps this wizard shows
  // the last confirmed answer, whether the latest read failed, and a step kept for its unsaved forms (locationsAfterRead)
  const [locElig, setLocElig] = useState({ confirmed: null, failed: false, hold: false });
  const [locationsDirty, setLocationsDirty] = useState(false);
  const locationsDirtyRef = useRef(false);
  locationsDirtyRef.current = locationsDirty;
  const locationsOn = locationsStepShown(locElig, locationsDirty);
  // Texting registration shows only when the business will text its customers (owner, 14 Dec 2026: "only open if needed")
  const textingOn = setup.integrations.textsCustomers === true;
  const STEPS = useMemo(() => visibleSteps(ALL_STEPS, { locations: locationsOn, texting: textingOn }), [locationsOn, textingOn]);
  const STEP = useMemo(() => Object.fromEntries(STEPS.map((s, i) => [s.key, i])), [STEPS]);
  // the step on screen, resolved in this render from the steps it was chosen in: when Locations comes or goes it stays
  // the same step (or the one before a step that went) and never points past the end (sameStep, wizardProgress.js)
  const step = stepAt.steps && stepAt.steps !== STEPS ? sameStep(stepAt.steps, stepAt.index, STEPS) : Math.min(stepAt.index, STEPS.length - 1);
  const setStep = (index) => setStepAt({ index, steps: STEPS });
  if (stepAt.steps && stepAt.steps !== STEPS) setStepAt({ index: step, steps: STEPS });
  const RESUME_STEP = useMemo(() => Object.fromEntries(Object.entries(RESUME_AT).map(([st, key]) => [st, STEP[key]])), [STEP]);
  const [addonsDirty, setAddonsDirty] = useState(false);
  const locationsSave = useRef(null);
  const [loading, setLoading] = useState(Boolean(initialBusinessId));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  // the team step's person the staff rule refused ({ member, message }), from the save's answer or the step's check
  const [teamRefused, setTeamRefused] = useState(null);
  const [serviceRefused, setServiceRefused] = useState(null);
  // the automations step: what the plan includes (its read), and an automation the save refused ({ automation, message })
  const automationPlan = useRef(null);
  const [automationRefused, setAutomationRefused] = useState(null);
  // two way AI texting on the automations step: the database's answer, the draft on screen, and a refusal in words
  const aiTextingInfo = useRef(null);
  const [aiTexting, setAiTexting] = useState(null);
  const [aiTextingRefused, setAiTextingRefused] = useState("");
  const [loadError, setLoadError] = useState(""); // a draft that didn't load shows only this and Try again (UX-1)
  // false, or why the last save failed (groups.js saveOutcome): "refused" ("Not saved"), "unconfirmed" ("Save not
  // confirmed": it may have gone through) or "partial" ("Partly saved")
  const [saveFailed, setSaveFailed] = useState(false);
  const errorRef = useRef(null);
  const focusError = useRef(false); // a failed Save moves focus to its message
  const wrote = useRef(false); // some of this step's writes went through (a failed save then says "only part")
  const [showErrors, setShowErrors] = useState(false);
  const [result, setResult] = useState(null);
  // What was last saved (loaded from or written to the server). The screen is compared with it for unsaved changes,
  // and the step checkmarks and the Review step are worked out from it.
  const [saved, setSaved] = useState(() => (initialBusinessId ? null : emptySetup()));
  const [savedKeys, setSavedKeys] = useState(() => new Set());
  const [pending, setPending] = useState(null); // { to: step key | "close", at: its index then } while asking about unsaved changes
  // When the server last confirmed a save in this session (UX-2): the header says "Saved 3 minutes ago" only after one.
  const [savedAt, setSavedAt] = useState(null);
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!savedAt) return undefined;
    const t = setInterval(() => setNow(Date.now()), 30000);
    return () => clearInterval(t);
  }, [savedAt]);
  const [previewOpen, setPreviewOpen] = useState(false); // the live preview opens beside the form from Preview
  const busy = useRef(false); // a second click before the first save finishes does nothing
  // BIZ-14: one creation key for this wizard session, so a retry of the first save never makes a second business
  const creationKey = useRef(null);
  if (!creationKey.current) creationKey.current = newCreationKey();
  const [duplicates, setDuplicates] = useState(null); // possible duplicates found before the draft is made
  const createAnyway = useRef(false);
  const [planInfo, setPlanInfo] = useState(null);       // the plan's details (billing admins, Plan step only)
  const [planError, setPlanError] = useState("");
  const [planLoading, setPlanLoading] = useState(false);   // the plan's read is on its way (the step's saving waits)
  const [planStatus, setPlanStatus] = useState(null);   // whether a plan is saved, no prices: { state, saved, version, error }
  const [planDirty, setPlanDirty] = useState(false);
  const [greetingStale, setGreetingStale] = useState(false);   // a receptionist save since callerGreeting was read
  const [modelDirty, setModelDirty] = useState(false); // step 4's AI model, saved by its own card
  // two way AI texting counts as unsaved when its draft differs from what the database answered
  const textingDirty = textingInput(aiTextingInfo.current, aiTexting) !== null;
  const dirty = hasUnsavedChanges(setup, saved) || planDirty || addonsDirty || locationsDirty || modelDirty || textingDirty;
  const dirtyRef = useRef(false);
  dirtyRef.current = dirty;
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);

  // whether this business can have more than one location: the server's allowance and list (read only; a failed or
  // missing read, or one answered without its facts, leaves the step out, never a guess, and says so with Try again:
  // never shown as a one location answer; only a valid answer that it doesn't apply hides it quietly)
  const [locationsTry, setLocationsTry] = useState(0);
  const [locationsKnown, setLocationsKnown] = useState(false);   // the first Locations read has settled, either way
  useEffect(() => {
    if (!businessId) { setLocElig({ confirmed: "off", failed: false, hold: false }); setLocationsKnown(true); return undefined; }
    let on = true;
    Promise.all([locationsApi.allowance(businessId), locationsApi.list(businessId).catch(() => null)])
      // a failed read keeps the last confirmed answer; a confirmed "no" keeps a step that holds unsaved forms
      .then(([a, l]) => { if (on) { const st = locationsStepState(a, l); setLocElig((x) => locationsAfterRead(x, st, locationsDirtyRef.current)); setLocationsKnown(true); } },
        () => { if (on) { setLocElig((x) => locationsAfterRead(x, "unavailable", locationsDirtyRef.current)); setLocationsKnown(true); } });
    return () => { on = false; };
  }, [businessId, planStatus?.version, locationsTry]);

  const locked = ["testing", "ready", "active"].includes(setup.onboardingStatus);
  const top = useRef(null);
  // A step named in the address (or by an Edit button) always opens that step, whichever read ends first: the load only
  // asks for it here, and it opens once the load is done and the step is listed, or once the Locations read has settled
  // and it can't be (then the resume step). Resume applies only when no step is named (reload below).
  // (while it waits, the step form is replaced by "Opening <step>…", so nothing typed meanwhile is thrown away)
  const [wantStep, setWantStep] = useState(null);
  const opening = openingStep(STEPS, wantStep, locationsKnown);
  useEffect(() => {
    const want = wantStep;
    if (!want || loading || !saved) return;
    const i = namedStep(STEPS, want, locationsKnown);
    if (i === null) return;
    setWantStep(null);
    if (i >= 0) setStepAt({ index: i, steps: STEPS });
    else resumeTo(saved);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [STEPS, loading, locationsKnown, saved, wantStep]);

  // the plan is saved by its own step (a billing admin's review and confirm); loaded again on the plan and review steps
  const planStepKey = STEPS[step]?.key;
  const planRequest = useRef(0);   // only the newest saved-plan check may update the screen
  // whether a plan is saved for a business, as the plan status the steps read; never rejects
  const planCheck = (id) => supabase.rpc("zella_setup_plan_saved", { p_business_id: id }).then(
    ({ data, error: e }) => (e || !data ? { state: "error", saved: false, error: e ? friendlyError(e) : "no answer" } : { state: "ok", saved: Boolean(data.saved), version: data.version }),
    (err) => ({ state: "error", saved: false, error: friendlyError(err) }));
  const reloadPlan = () => {
    if (!businessId) return;
    const id = ++planRequest.current;
    setPlanStatus((cur) => ({ ...(cur ?? {}), state: "loading" }));
    planCheck(businessId).then((plan) => { if (id === planRequest.current) setPlanStatus(plan); });
    if (planStepKey === "plan") {
      // Try again after a failed read shows loading, never the last prices as if they were current (UX-1); the step
      // held no draft then (the error frame replaced it)
      if (planError) setPlanInfo(null);
      setPlanError("");
      setPlanLoading(true);
      loadPlanInfo(businessId).then(
        (info) => { if (id === planRequest.current) { setPlanInfo(info); setPlanLoading(false); } },
        (err) => { if (id === planRequest.current) { setPlanError(err.message); setPlanLoading(false); } });
    }
  };
  useEffect(() => {
    if (businessId && (planStepKey === "plan" || planStepKey === "review" || planStatus === null)) reloadPlan();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, planStepKey]);

  // the approved voices and the default, for the receptionist and review steps (same call as Settings > Voice). The
  // server lists only voices in the saved languages within the plan (sql/zella_admin_languages.sql), and the plan can
  // change meanwhile, so they load again each time one of these steps is entered and once a new language is saved
  // (voicesNeedLoading). Only the newest load may update the screen.
  const [voiceInfo, setVoiceInfo] = useState(null);   // { state: "loading" | "ok" | "error", data, error }
  const savedLanguage = saved?.receptionist?.language;
  const voiceStepRef = useRef(null);
  useEffect(() => {
    const previousStep = voiceStepRef.current;
    voiceStepRef.current = planStepKey;
    if (!voicesNeedLoading({ businessId, step: planStepKey, previousStep, info: voiceInfo, language: savedLanguage })) return;
    let live = true;
    setVoiceInfo({ state: "loading" });
    loadVoice(businessId).then((data) => { if (live) setVoiceInfo({ state: "ok", data, businessId, language: savedLanguage }); },
      (err) => { if (live) setVoiceInfo({ state: "error", error: err.message }); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [businessId, planStepKey, savedLanguage]);

  // Each step opens at its top, not where the previous step's Save button was. A step the admin moves to (showStep) takes
  // focus on its heading, so a screen reader says where they are (CodeAnt 4921352924); the step opened on load doesn't.
  const stepHead = useRef(null);
  const focusStep = useRef(false);
  const showStep = (index) => { if (index !== step) focusStep.current = true; setStep(index); };
  useEffect(() => {
    top.current?.scrollIntoView?.({ block: "start", behavior: window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
    if (focusStep.current) { focusStep.current = false; stepHead.current?.focus({ preventScroll: true }); }
  }, [step]);

  // current: whether this load is still the newest; an older answer that arrives last changes nothing (null).
  async function reload(id, jump, current = () => true) {
    const data = await callOwnerFunction("setup_load", { businessId: id });
    if (!current()) return null;
    const next = fromServer(data, industries);
    setSetup(next);
    setSaved(next);
    // An Edit button's step wins; a finished setup opens at Review; a draft at its first step not done, in the journey
    // order, from what the server says was saved (setup_data.saved_steps). The Plan step's state comes from the saved
    // plan check, so a draft's step is chosen only once that check for this business has answered.
    if (jump) {
      if (startStep) setWantStep(startStep);   // opened by the named step effect above, never by resume
      else await resumeTo(next, id);
    }
    return next;
  }
  async function resumeTo(next, id = businessId) {
    if (["testing", "ready", "active"].includes(next.onboardingStatus)) { setStep(RESUME_STEP[next.onboardingStatus] ?? 0); return; }
    const pid = ++planRequest.current;
    const plan = await planCheck(id);
    if (pid === planRequest.current) setPlanStatus(plan);
    setStep(STEP[resumeOf(next, plan)] ?? 0);   // the same step the Businesses list names (savedResume)
  }

  // The documents again from the server, nothing else: a review refused because someone decided first shows their
  // decision, and the rest of the screen (unsaved fields included) stays as it is
  async function refreshDocuments() {
    const data = await callOwnerFunction("setup_load", { businessId });
    const documents = Array.isArray(data?.documents) ? data.documents : [];
    setSetup((s) => ({ ...s, documents }));
    setSaved((s) => (s ? { ...s, documents } : s));
  }

  // The step setup reopens at, from what the server saved only: the Businesses card names the same one (savedResume,
  // owner decision 4 Dec 2026). The rail and Review still show each step's own data checks. plan: the saved-plan check
  // to count the Plan step by (resumeTo passes the answer it waited for; otherwise the current one); keys: this
  // session's confirmed saves, counted as saved (the server records the same markers; resumeInputs).
  const resumeOf = (s, plan = planStatus, keys = new Set()) => savedResume(STEPS, resumeInputs(s, keys, plan));

  const loadRequest = useRef(0);   // only the newest load may update the screen
  function loadDraft() {
    if (!initialBusinessId) return;
    const id = ++loadRequest.current;
    setLoadError("");
    setLoading(true);
    reload(initialBusinessId, true, () => id === loadRequest.current)
      .catch((err) => id === loadRequest.current && setLoadError(friendlyError(err)))
      .finally(() => id === loadRequest.current && setLoading(false));
  }
  useEffect(() => {
    loadDraft();
    return () => { loadRequest.current += 1; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialBusinessId]);

  // A failed Save moves focus to its message, so the button never seems to do nothing (UX-10, UX-18).
  useEffect(() => {
    if (error && focusError.current) {
      focusError.current = false;
      errorRef.current?.focus();
    }
  }, [error]);

  // Changing an answer clears the last "fix this" message, so it never describes a problem that's gone.
  const update = (key) => (value) => { setError(""); if (key === "team") setTeamRefused(null); if (key === "operations") setServiceRefused(null); if (key === "automations" || key === "industryRules") setAutomationRefused(null); setSetup((current) => ({ ...current, [key]: value })); };

  // Picking an industry also picks that industry's usual automations. The wording
  // (terminology) follows from the industry on the next save.
  const changeBusiness = (business) =>
    setError("") || setDuplicates(null) || setSetup((current) => {
      if (business.industryId === current.business.industryId) return { ...current, business };
      const industry = industries.find((i) => i.id === business.industryId);
      const cfg = onboardingFor(industry?.slug);
      // A new industry brings its usual automations, booking length and AI abilities; earlier answers to the
      // old industry's own questions no longer apply.
      return {
        ...current, business, automations: automationDefaultsFor(industry?.name), automationsFromIndustry: industry?.name || "",
        operations: { ...current.operations, details: {}, booking: { ...current.operations.booking, defaultMinutes: cfg.defaultLength, arrivalWindowMinutes: cfg.arrivalWindow ?? 0 } },
        receptionist: { ...current.receptionist, capabilities: cfg.capabilities },
      };
    });

  const industry = industries.find((i) => i.id === setup.business.industryId);
  const config = onboardingFor(industry?.slug);
  const docsReady = docsReadyOf(setup);
  function validate() {
    const key = STEPS[step].key;
    // the saved texting details couldn't be read: nothing is saved over them (CodeAnt 4921442135)
    // a new tax ID needs the EIN tick (owner, 15 Dec 2026, D-304); the database checks it again
    if (key === "texting" && textingTaxProblem(setup.texting)) return textingTaxProblem(setup.texting);
    if (key === "texting" && setup.textingInfo?.readFailed) return "The texting details couldn't be read, so nothing was saved on this step. Reload the page to try again.";
    if (key === "business") {
      if (!setup.business.name.trim()) return "Enter the business name.";
      if (!setup.business.industryId) return "Select an industry.";
      if (!setup.business.timezone) return "Choose a time zone.";
      if (checkEmail(setup.business.email)) return `Business email: ${checkEmail(setup.business.email)}`;
      if (validatePhone(setup.business.phone)) return `Business phone: ${validatePhone(setup.business.phone)}`;
      if (checkUrl(setup.business.website)) return `Website: ${checkUrl(setup.business.website)}`;
    }
    if (key === "owner") {
      if (!setup.owner.name.trim() || !setup.owner.email.trim()) return "Enter the owner's name and email.";
      if (checkEmail(setup.owner.email, { required: true })) return `Owner email: ${checkEmail(setup.owner.email, { required: true })}`;
      if (validatePhone(setup.owner.phone)) return `Owner phone: ${validatePhone(setup.owner.phone)}`;
    }
    if (key === "operations") {
      const hours = setup.operations.hours;
      const label = Object.fromEntries(DAYS);
      for (const [day] of DAYS) {
        const h = hours[day];
        if (h.closed || (!h.open && !h.close && !(h.extra ?? []).length)) continue;
        // the same rule the server applies (onboarding.ts cleanHours), breaks included (hoursRanges.js)
        const problem = dayProblem(h);
        if (problem) return `${label[day]}: ${problem.charAt(0).toLowerCase()}${problem.slice(1)}`;
      }
      if (!DAYS.some(([day]) => !hours[day].closed && hours[day].open)) return "Enter the opening hours for at least one day.";
      const missing = missingDetails(config, setup.operations.details);
      if (missing.length) return `Fill in: ${missing.join(", ")}.`;
      const bad = config.details.find((d) => d.type === "number" && setup.operations.details[d.key] !== "" && setup.operations.details[d.key] !== undefined
        && (setup.operations.details[d.key] < (d.min ?? -Infinity) || setup.operations.details[d.key] > (d.max ?? Infinity)));
      if (bad) return `${bad.label}: enter a number from ${bad.min} to ${bad.max}.`;
    }
    if (key === "team") {
      // more active members than the setup read loads: the list on screen is only part of the team, so nothing is saved
      if (setup.teamMore) return `This business has more than ${KNOWN_LIMIT} active team members. This screen can't show them all, so manage the team in the CRM.`;
      if (setup.team.length > TEAM_LIMIT) return `The team limit is ${TEAM_LIMIT} people. Remove people before saving.`;
      // the staff rule's answer first (teamStep.js; the database decides, sql/zella_team_save_rules.sql); the person is
      // marked on their row, as a refusal from the save would be. A name, role, phone or email saved before the rule
      // stays while it is unchanged (compared with that person as saved).
      for (const [i, m] of setup.team.entries()) {
        const was = (saved?.team ?? []).find((s) => m.id && s.id === m.id) ?? null;
        const problems = personProblems(m, was);
        const first = ["name", "title", "phone", "email"].find((k) => problems[k]);
        if (first) {
          setTeamRefused({ member: i, message: problems[first] });
          return `${m.name?.trim() || "A person on the list"}: ${problems[first]} Edit them, or remove them from the list.`;
        }
      }
    }
    if (key === "automations" && setup.dailyReport.enabled) {
      if (setup.dailyReport.hour === "") return "Daily report: choose the time it is sent.";
      if (!setup.dailyReport.roles.length) return "Daily report: choose who receives it.";
    }
    if (key === "receptionist") {
      if (String(setup.receptionist.name ?? "").trim().length > 80) return "Give the AI receptionist a name of up to 80 characters.";
      if (validatePhone(setup.receptionist.escalation.transferTo.phone)) return `Transfer phone number: ${validatePhone(setup.receptionist.escalation.transferTo.phone)}`;
      if (setup.receptionist.faqs.some((f) => f.question.trim() && !f.answer.trim())) return "Answer every FAQ, or remove the ones without an answer.";
    }
    if (key === "receptionist" && modelDirty) return "The AI model has unsaved changes. Select Save model to save it, or Cancel to keep the saved one.";
    if (key === "plan" && planDirty) return "The plan has unsaved changes. Select Save plan and continue to save them, or discard them.";
    if (key === "addons" && addonsDirty) return "The add ons have unsaved changes. Select Save add ons to save them, or undo them.";
    if (key === "integrations") {
      if (validatePhone(setup.integrations.transferNumber)) return `Call transfer number: ${validatePhone(setup.integrations.transferNumber)}`;
      // the Phone number part saves without the fallback number (owner, 15 Dec 2026, D-304); finishing setup needs it
      // (finishBlockers), and a bad one, or the forwarded line, is still refused here
      const fallbackProblem = validatePhone(setup.integrations.fallbackNumber);
      if (fallbackProblem) return `Fallback number: ${fallbackProblem}`;
      const digits = (v) => String(v ?? "").replace(/\D/g, "").replace(/^1(?=\d{10}$)/, "");
      if (setup.integrations.phone.mode === "call_forwarding" && setup.integrations.fallbackNumber.trim() && digits(setup.integrations.fallbackNumber) === digits(setup.integrations.phone.existingNumber)) {
        return "Fallback number: use a different line from the business number that forwards to Zella Voice, or calls would loop.";
      }
      if (areaCodeProblem(setup.integrations.phone.areaCode)) return `Area code: ${areaCodeProblem(setup.integrations.phone.areaCode)}`;
      if (setup.integrations.phone.mode === "call_forwarding") {
        if (!setup.integrations.phone.existingNumber.trim()) return "Enter the business number that will be forwarded to Zella Voice.";
        const bad = validatePhone(setup.integrations.phone.existingNumber, { required: true });
        if (bad) return `Business number to forward: ${bad}`;
      }
    }
    return "";
  }

  // What callers hear now, read again after a receptionist save (setup_load's callerGreeting). Until it answers the step
  // says the new greeting applies from the next call; a failed read keeps saying that, never the old words. The newest
  // read wins.
  const greetingRead = useRef(0);
  const refreshGreeting = (id) => {
    const mine = ++greetingRead.current;
    callOwnerFunction("setup_load", { businessId: id }).then((d) => {
      if (mine !== greetingRead.current) return;
      setSetup((s) => ({ ...s, callerGreeting: typeof d?.callerGreeting === "string" ? d.callerGreeting : null }));
      setGreetingStale(false);
    }, () => {});
  };

  // a save call; once one goes through, a later failure on this step says only part was saved
  const write = async (name, body) => {
    const answer = await callOwnerFunction(name, body);
    wrote.current = true;
    return answer;
  };

  // A save whose live receptionist update wasn't confirmed (liveSyncWarning) stays pending, so reopening comes back to
  // its step; one whose update was confirmed clears it. The server keeps the same (setup_data.live_sync_pending).
  function notePending(key, answer) {
    const update = (s) => {
      if (!s) return s;
      const pending = { ...(s.liveSyncPending ?? {}) };
      if (answer?.liveSyncWarning) pending[key] = new Date().toISOString(); else delete pending[key];
      return { ...s, liveSyncPending: pending };
    };
    setSetup(update);
    setSaved(update);
  }

  async function saveCurrentStep() {
    const key = STEPS[step].key;
    // Add ons save from their own step (setup_save_addons); Locations adds each new location (zella_location_add)
    if (key === "addons") return undefined;
    if (key === "locations") { if (locationsSave.current) await locationsSave.current(); return undefined; }

    if (key === "business") {
      if (!businessId && !createAnyway.current) {
        const found = await callOwnerFunction("setup_check_duplicates", { business: setup.business, creationKey: creationKey.current });
        // a check that couldn't run (not installed yet, or no list back) is said so, never taken as "no duplicates"
        const check = duplicateCheck(found);
        if (check === "unchecked") { setDuplicates({ unchecked: true }); return false; }
        if (check !== "none") {
          setDuplicates(check);
          return false;   // not saved: the admin chooses Create anyway or changes the details
        }
      }
      const data = await write("setup_save_business", { businessId, business: setup.business, creationKey: businessId ? undefined : creationKey.current });
      setDuplicates(null);
      setBusinessId(data.businessId);
      await reload(data.businessId, false);
      return;
    }

    if (key === "owner") {
      await write("setup_save_owner", { businessId, owner: setup.owner });
      await reload(businessId, false);
      return;
    }

    if (key === "operations") {
      const o = setup.operations;
      const details = config.details
        .map((d) => {
          const raw = o.details[d.key];
          const value = d.type === "select" ? d.options.find(([v]) => v === raw)?.[1] ?? "" : raw;
          return { key: d.key, label: d.label, value: value === undefined || value === null ? "" : value };
        })
        .filter((d) => d.value !== "");
      await write("setup_save_operations", {
        businessId,
        operations: { hours: o.hours, about: o.about, services: o.services, details, booking: o.booking, appointments: config.appointments },
      });
      return;
    }

    if (key === "team") {
      // the whole list: the edge function leaves out a row with no name and names a refused person by their place here;
      // "known" is the saved members this screen loaded, the only ones the save may switch off (a member added in the
      // CRM since stays on)
      await write("setup_save_team", { businessId, team: setup.team, known: knownIds(saved?.team) });
      await reload(businessId, false); // new team members get their ids
      return;
    }

    if (key === "crm") {
      await write("setup_save_modules", {
        businessId,
        enabledModuleIds: setup.modules.filter((m) => m.enabled).map((m) => m.id),
      });
      await write("setup_save_terminology", { businessId, overrides: setup.terminology.overrides });
      return;
    }

    if (key === "receptionist") {
      const r = setup.receptionist;
      // Hours, services and business facts are saved on the Hours and services step, not here.
      const { hours: _h, services: _s, about: _a, serviceArea: _sa, voiceId, ...rest } = r;
      // the voice goes only when it differs from what this screen last saved, so a stale screen never puts back an
      // older voice over one chosen since (an explicit change, back to the default too, is always sent)
      const voiceChanged = voiceId !== (saved?.receptionist?.voiceId ?? "");
      notePending("receptionist", await write("setup_save_receptionist", {
        businessId,
        receptionist: {
          ...rest,
          ...(voiceChanged ? { voiceId } : {}),
          faqs: r.faqs.filter((f) => f.question.trim() && f.answer.trim()),
          restrictions: r.restrictions.split("\n").map((line) => line.trim()).filter(Boolean),
        },
      }));
      // the greeting callers hear may have changed: never show the old one as current; read it again (CodeAnt on #837)
      setGreetingStale(true);
      refreshGreeting(businessId);
      return;
    }

    if (key === "integrations") {
      // step 3 in parts (D-302): the Phone number part saves on its own, without the spam settings
      notePending("integrations", await write("setup_save_integrations", { businessId, integrations: setup.integrations, part: "phone" }));
      return;
    }

    if (key === "texting") {
      // step 3's texting registration (D-303): the details, as a draft; asking to submit is its own button on the step
      // not available on this server (no details table or save function) or the business won't text: nothing to save
      // (CodeAnt 4921457907); a failed read is stopped by validate, so nothing is written over the saved details
      // returns "skipped" so Continue doesn't count the step as saved (CodeAnt on #837)
      if (!setup.textingInfo || setup.integrations.textsCustomers !== true) return "skipped";
      await write("setup_save_texting", { businessId, texting: setup.texting });
      return;
    }

    if (key === "connections") {
      // Connections: the calendar, mailbox, lead sources and spam settings; the database marks this part saved
      notePending("integrations", await write("setup_save_integrations", { businessId, integrations: setup.integrations, part: "connections", spam: setup.spam }));
      return;
    }

    if (key === "automations") {
      const report = setup.dailyReport;
      // only what the plan includes goes on (the step shows the rest off; the database refuses it anyway, D-311)
      const planned = withinPlan(automationPlan.current, setup.automations, setup.industryRules);
      await write("setup_save_automations", {
        businessId, industryRules: planned.industryRules,
        automations: { ...planned.automations, daily_report: { enabled: report.enabled, hour: report.enabled ? Number(report.hour) : null, roles: report.roles, period: report.period } },
      });
      // two way AI texting: its own save, only when its read worked and something changed (contract v2)
      const input = textingInput(aiTextingInfo.current, aiTexting);
      if (input) {
        try {
          aiTextingInfo.current = await write("setup_save_ai_texting", { businessId, input });
          setAiTexting(null);
          setAiTextingRefused("");
        } catch (err) {
          setAiTextingRefused(err?.message || "Two way AI texting wasn't saved.");
          throw err;
        }
      }
    }
  }

  async function run(after) {
    if (busy.current) return;
    const problem = validate();
    if (problem) {
      focusError.current = true;
      setError(saveProblem(problem, { checked: true }));
      setShowErrors(true);
      return;
    }
    setShowErrors(false);

    busy.current = true;
    setSaving(true);
    setError("");
    wrote.current = false;
    const onScreen = setup;
    const key = STEPS[step].key;
    try {
      const reloaded = ["business", "owner", "team"].includes(key);
      const result = await saveCurrentStep();
      if (result === false) return;
      // what was on screen, with the live update result this save noted (notePending), so the header and the unsaved
      // check read the same (committedSnapshot)
      if (!reloaded) setSaved((current) => committedSnapshot(onScreen, current));
      if (result !== "skipped") setSavedKeys((keys) => new Set(keys).add(key));
      const at = Date.now();
      setSavedAt(at);
      setNow(at);
      setSaveFailed(false);
      dirtyRef.current = false;
      after();
    } catch (err) {
      focusError.current = true;
      const outcome = saveOutcome(err, wrote.current);
      setSaveFailed(outcome);
      if (key === "team" && Number.isInteger(err?.member)) setTeamRefused({ member: err.member, message: err.message });
      if (key === "operations" && Number.isInteger(err?.service)) setServiceRefused({ service: err.service, message: err.message });
      if (key === "automations" && typeof err?.automation === "string") setAutomationRefused({ automation: err.automation, message: err.message });
      setError(saveProblem(friendlyError(err), { partly: wrote.current, unconfirmed: !refusedAnswer(err) }));
    } finally {
      busy.current = false;
      setSaving(false);
    }
  }

  async function finish() {
    if (busy.current) return;
    busy.current = true;
    setSaving(true);
    setError("");
    try {
      const data = await callOwnerFunction("setup_finish", { businessId });
      setResult(data);
      setSavedKeys((keys) => new Set(keys).add("review"));
      setSavedAt(Date.now());
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      busy.current = false;
      setSaving(false);
    }
  }

  const goTo = (index) => {
    if (index > 0 && !businessId) return;
    setError("");
    setPlanDirty(false);   // the plan, add ons and locations forms go with their step
    setAddonsDirty(false);
    setLocationsDirty(false);
    showStep(index);
    setShowErrors(false);
  };

  // Moving to another step or closing with unsaved changes asks first: save, discard or stay.
  const leaveTo = (to) => (to === "close" ? onClose(Boolean(businessId)) : goTo(to));
  // a step asked for while the unsaved changes question is open is kept by its key: if Locations comes or goes
  // meanwhile, leaving still opens the step that was asked for (stepIndexOf, wizardProgress.js)
  const pendingIndex = (p) => (p.to === "close" ? "close" : stepIndexOf(STEPS, p.to, Math.min(p.at, STEPS.length - 1)));
  const request = (to) => {
    if (to === step || saving) return;
    if (to !== "close" && to > 0 && !businessId) return;
    if (dirty) setPending(to === "close" ? { to } : { to: STEPS[to]?.key, at: to });
    else leaveTo(to);
  };
  const discardAndLeave = () => {
    const to = pendingIndex(pending);
    setPending(null);
    setSetup(saved);
    setError("");
    dirtyRef.current = false;
    leaveTo(to);
  };
  const saveAndLeave = () => {
    // the step's checks first: one that stops the save keeps the dialog open, with where the admin was going and why
    const problem = validate();
    const next = pendingAfterCheck(pending, problem);
    if (next) { setShowErrors(true); setPending(next); return; }
    const to = pendingIndex(pending);
    setPending(null);
    // A new business gets its id from the first save; "close" then goes back to the list.
    run(() => leaveTo(to));
  };

  if (loading) {
    return (
      <section className="wiz" aria-busy="true">
        <div className="owner-empty-state" role="status"><strong>Loading business setup…</strong></div>
      </section>
    );
  }

  if (loadError) {
    return (
      <section className="wiz">
        <header className="wiz-head">
          <div className="wiz-head-title"><h1>Business setup</h1></div>
          <div className="wiz-head-actions">
            <button type="button" className="owner-secondary-button" onClick={() => onClose(true)}>Close</button>
          </div>
        </header>
        <div className="owner-empty-state wiz-load-error" role="alert">
          <strong>Setup for this business didn't load. Nothing was changed.</strong>
          <p>{loadError}</p>
          <button type="button" className="owner-primary-button" onClick={loadDraft}>Try again</button>
        </div>
      </section>
    );
  }

  if (result) {
    const INVITATION_WORDS = { sent: "Sent", accepted: "Accepted", failed: "Not sent", closed: "Canceled" };
    const sent = result.invitationStatus === "sent" || result.invitationStatus === "accepted";
    // D-145: invitation emails switched off: the business is finished and active, the invitation saved, not emailed
    const held = result.emailsOff === true;
    // completed is false when the owner's email couldn't go out (or the invitation was cancelled meanwhile): the
    // server then leaves the workspace inactive, so nothing here may say it's set up.
    const completed = result.completed !== false;
    return (
      <section className="wiz">
        <div className="wiz-done" role="status">
          <div className={`wiz-done-icon ${completed && sent ? "" : "warn"}`}><Icon name={completed && sent ? "check" : "priority_high"} /></div>
          <h2>{completed ? `${setup.business.name} is set up` : `${setup.business.name} isn't finished yet`}</h2>
          <p>{completed && held ? WIZARD_HELD : completed
            ? "The workspace is active. The AI receptionist stays off until its phone number and voice connection are set up."
            : "The owner's invitation wasn't sent, so the workspace isn't active yet. Everything you entered is saved. Fix the problem below, then select Try again."}</p>
          <div className="wiz-done-grid">
            <div><span>Workspace</span><Badge tone={completed ? "success" : "neutral"}>{completed ? "Active" : "Not active yet"}</Badge></div>
            <div><span>Owner invitation</span><Badge tone={sent ? "success" : held ? "neutral" : "danger"}>{held ? "Saved, not emailed" : INVITATION_WORDS[result.invitationStatus] ?? "Not sent"}</Badge></div>
            <div><span>AI receptionist</span><Badge>Off until connected</Badge></div>
            <div><span>Automations</span><Badge>Paused until go live</Badge></div>
          </div>
          {result.invitationError && <div className="owner-form-error">The invitation wasn't sent. {result.invitationError}</div>}
          {result.existingAccount && <p>The owner already has a Zella Voice account, so the invitation is a sign-in link. Signing in through it adds this business to their account.</p>}
          {result.warning && <div className="owner-form-error">{result.warning}</div>}
          <div className="wiz-done-actions">
            {!sent && (
              <button type="button" className="owner-secondary-button" onClick={finish} disabled={saving}>
                {saving ? "Trying again…" : completed ? "Send again" : "Try again"}
              </button>
            )}
            <button type="button" className="owner-primary-button" onClick={() => onClose(true)}>
              Back to businesses
            </button>
          </div>
        </div>
      </section>
    );
  }

  const isLast = step === STEPS.length - 1;
  const terminology = setup.terminology;
  const persisted = { ...(saved ?? setup), planStatus };
  const persistedConfig = onboardingFor(industries.find((i) => i.id === persisted.business.industryId)?.slug);
  const progress = businessId
    ? stepProgress(STEPS, reviewRows(persisted, industries, persistedConfig, docsReady).rows, persisted.onboardingStatus, savedKeys, persisted.savedSteps, persisted.savedStepsFrom, persisted.liveSyncPending)
    : {};
  // one source for the rail, the Review step and the go-live count: the review rows made to agree with stepProgress
  const savedSet = businessId ? savedStepKeys(STEPS, persisted.onboardingStatus, savedKeys, persisted.savedSteps, persisted.savedStepsFrom) : new Set();
  const checks = businessId ? agreedRows(reviewRows(persisted, industries, persistedConfig, docsReady).rows, progress, savedSet) : [];
  const failedSteps = new Set(checks.filter((r) => r.state === "failed").map((r) => r.key));
  const groups = railGroups(STEPS, progress, step, Boolean(businessId), failedSteps);
  const blockers = finishBlockers({ ownerEmail: persisted.owner.email, docsReady, dirty, planStatus, fallback: fallbackSaved(persisted.integrations) });
  const headerSaved = saving ? "Saving…" : saveFailed ? savedHeader(saveFailed) : liveUpdateWords(persisted.liveSyncPending) || savedWords(savedAt, now);
  const status = previewStatus(persisted.onboardingStatus, Boolean(businessId), STEPS[STEP[resumeOf(persisted, planStatus, savedKeys)]]?.label);
  const call = callPreview({
    greeting: setup.receptionist.greeting, hours: setup.operations.hours, services: setup.operations.services, days: DAYS,
    servicesWord: termFor(terminology, "services"),
  });
  const shownName = setup.business.name.trim() || "New business";
  // a new business's Create draft button looks unavailable until step 1's required answers are in (approved mock-up);
  // it can still be pressed, and then says what is missing (UX-10)
  const firstIncomplete = step === 0 && !businessId && (!setup.business.name.trim() || !setup.business.industryId || !setup.business.timezone);

  return (
    <section className="wiz wiz-builder" ref={top}>
      {/* The setup header and its steps across the top (owner-approved mock-up, 14 Dec 2026; the kit's Stepper): who is
          being set up and how far, its actions, then one item per setup group with the open group's own steps under it.
          Every state comes from the server's step states (railGroups), never only from which step is on screen. */}
      <Card className="wiz-frame tw:gap-0 tw:py-0 tw:shadow-none">
        <div className="tw:flex tw:flex-col tw:gap-5 tw:border-b tw:pt-5 tw:pb-4">
        <div className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3 tw:px-5">
          <div className="tw:min-w-0">
            <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">{businessId ? "Business setup" : "Create a business"}</p>
            <h1 className="tw:m-0 tw:text-lg tw:font-semibold">{businessId ? setupTitle(persisted.business.name, true) : shownName}</h1>
            <p className="tw:m-0 tw:flex tw:flex-wrap tw:gap-x-2 tw:text-sm tw:text-muted-foreground">
              <span>{businessId ? (industry?.name ?? "No industry yet") : "Nothing saved yet"}{businessId && persisted.business.city?.trim() ? `, ${persisted.business.city.trim()}` : ""}</span>
              {headerSaved && <span className={`wiz-head-saved${saveFailed && !saving ? (saveFailed === "refused" ? " is-failed" : " is-unconfirmed") : ""}`} role="status">{headerSaved}</span>}
            </p>
          </div>
          <div className={`tw:flex tw:flex-wrap tw:items-center tw:gap-2${businessId ? "" : " tw:self-end"}`}>
            {/* a new business (approved mock-up): only how many steps are done; Cancel in the footer closes it, and there is
                nothing to preview before the draft exists */}
            {!businessId ? (
              <span className="wiz-head-count is-new tw:text-sm tw:text-muted-foreground">{STEPS.filter((s) => progress[s.key] === "done").length} of {STEPS.length} steps done</span>
            ) : <>
            <span className="wiz-head-count tw:text-sm tw:text-muted-foreground">{doneCount(STEPS, progress)}</span>
            <Button type="button" variant="outline" onClick={() => setPreviewOpen(true)}><Icon name="visibility" size="sm" />Preview</Button>
            {!isLast && businessId && (
              <button type="button" className="owner-secondary-button" disabled={saving} onClick={() => run(() => onClose(true))}>
                Save and exit
              </button>
            )}
            <button type="button" className="owner-secondary-button" onClick={() => request("close")} disabled={saving}>
              Close
            </button>
            </>}
          </div>
        </div>
        <div className="tw:px-3 tw:sm:px-5">
          <SetupStepper groups={groups} disabled={saving} onPick={(it) => request(it.index)} />
        </div>
        </div>

      {locationsNotice(locElig, locationsDirty) && <div className="owner-form-error" role="alert">
        {locationsNotice(locElig, locationsDirty)}
        {locElig.failed && <>{" "}<button type="button" className="owner-secondary-button" onClick={() => setLocationsTry((t) => t + 1)}>Try again</button></>}
      </div>}

      {industryError && <div className="owner-form-error" role="alert">
        {industryError} <button type="button" className="owner-secondary-button" onClick={onRetryIndustries} disabled={loadingIndustries}>{loadingIndustries ? "Trying again…" : "Try again"}</button>
      </div>}

      <div className="wiz-layout">
        <div className="wiz-main">
          {/* the open step's own heading (owner-approved mock-up, 14 Dec 2026): where the admin is, its name, what it is for */}
          <header className="wiz-step-head">
            <p>Step {step + 1} of {STEPS.length}</p>
            <h2 ref={stepHead} tabIndex={-1}>{STEPS[step].label}</h2>
            {STEP_INTRO[STEPS[step].key] && <p>{STEP_INTRO[STEPS[step].key]}</p>}
          </header>
          {duplicates && STEPS[step].key === "business" && !businessId && (
            <div className="wiz-unsaved wiz-duplicates" role="alert">
              {duplicates.unchecked ? (
                <>
                  <strong>Zella Voice couldn't check whether this business already exists.</strong>
                  <p>Nothing was saved. The duplicate check isn't available right now. Check the businesses list yourself before you create it, or try again later.</p>
                </>
              ) : (
                <>
                  <strong>This business may already be on Zella Voice.</strong>
                  <ul>
                    {duplicates.map((d) => (
                      <li key={d.id}>{d.name}: {matchedWords(d.matched)} ({duplicateState(d)})</li>
                    ))}
                  </ul>
                  <p>Nothing was saved. Check the businesses list before you create another one. If this is a different business, select Create anyway.</p>
                </>
              )}
              <div className="wiz-footer-right">
                <button type="button" className="owner-secondary-button" onClick={() => setDuplicates(null)}>Change details</button>
                <button type="button" className="owner-primary-button" disabled={saving}
                  onClick={() => { createAnyway.current = true; run(() => showStep(step + 1)); }}>
                  {duplicates.unchecked ? "Create without the check" : "Create anyway"}
                </button>
              </div>
            </div>
          )}
          {error && <div id="wiz-error" ref={errorRef} tabIndex={-1} className="owner-form-error wiz-error" role="alert">{error}</div>}

          {opening && <div className="owner-empty-state" role="status"><strong>Opening {opening}…</strong></div>}
          {!opening && <div className="wiz-body" key={step}>
            {STEPS[step].key === "business" && (
              <BusinessStep value={setup.business} onChange={changeBusiness} industries={industries} isExisting={Boolean(businessId)} locked={locked} showErrors={showErrors} />
            )}
            {STEPS[step].key === "owner" && (
              <>
                <OwnerStep value={setup.owner} onChange={update("owner")} invitation={setup.invitation} showErrors={showErrors} />
                <DocumentsSection businessId={businessId} documents={setup.documents} available={setup.documentsAvailable} onChange={update("documents")} onRefresh={refreshDocuments} />
              </>
            )}
            {STEPS[step].key === "operations" && <OperationsStep value={setup.operations} onChange={update("operations")} config={config} terminology={terminology} industryName={industry?.name} timezone={setup.business.timezone} businessId={businessId} showErrors={showErrors} refused={serviceRefused} />}
            {STEPS[step].key === "team" && <TeamStep value={setup.team} onChange={update("team")} config={config} terminology={terminology} saved={saved?.team ?? null} more={setup.teamMore === true} refused={teamRefused} saving={saving} />}
            {STEPS[step].key === "receptionist" && <ReceptionistStep value={setup.receptionist} onChange={update("receptionist")} terminology={terminology} showErrors={showErrors} faqPrompts={config.faqPrompts} voice={voiceInfo} businessId={businessId} callerGreeting={setup.callerGreeting} greetingStale={greetingStale} onModelDirty={setModelDirty} onGoTo={(k) => request(STEP[k])} />}
            {STEPS[step].key === "integrations" && (
              <>
                <IntegrationsStep value={setup.integrations} onChange={update("integrations")} showErrors={showErrors} businessId={businessId} />
              </>
            )}
            {STEPS[step].key === "texting" && (
              <TextingStep value={setup.texting} onChange={update("texting")} business={setup.business} businessId={businessId}
                info={setup.textingInfo}
                onInfo={(info, saved, sent) => { setSetup((s) => textingCommitted(s, info, saved ? keepTyped(s.texting, sent) : undefined)); setSaved((s) => (s ? textingCommitted(s, info, saved) : s)); }} />
            )}
            {STEPS[step].key === "connections" && (
              <ConnectionsStep value={setup.integrations} onChange={update("integrations")} businessId={businessId}
                spam={<SpamSection value={setup.spam} onChange={update("spam")} modules={setup.modules} config={config} available={setup.spamAvailable} bare />} />
            )}
            {STEPS[step].key === "automations" && (
              <AutomationsPlanStep businessId={businessId} value={setup.automations} onChange={update("automations")} rules={setup.industryRules} onRules={update("industryRules")}
                report={setup.dailyReport} onReport={update("dailyReport")} terminology={terminology} industryName={industry?.name} timezone={setup.business.timezone}
                showErrors={showErrors} onPlan={(info) => { automationPlan.current = info; }} refused={automationRefused} onGoTo={(k) => request(STEP[k])}
                texting={(planName) => <AiTextingCard businessId={businessId} planName={planName} draft={aiTexting} refused={aiTextingRefused}
                  onLoaded={(info) => { aiTextingInfo.current = info; setAiTexting(null); }}
                  onChange={(next) => { setAiTextingRefused(""); setAiTexting(next); }} />} />
            )}
            {STEPS[step].key === "crm" && <CrmSetupStep businessId={businessId} terminology={terminology} onTerminology={update("terminology")} modules={setup.modules} onModules={update("modules")} />}
            {/* the plan step has its own loading, error and primary action (Save plan and continue, or Continue) */}
            {STEPS[step].key === "plan" && (
              <PlanStep businessId={businessId} businessName={setup.business?.name} info={planInfo} loadError={planError} refreshing={planLoading} onReload={reloadPlan} onSaved={reloadPlan}
                onDirty={setPlanDirty} onContinue={(saved) => (saved ? goTo(Math.min(step + 1, STEPS.length - 1)) : request(step + 1))} nextLabel={STEPS[step + 1]?.label ?? "Review"} />
            )}
            {STEPS[step].key === "addons" && <AddonsStep businessId={businessId} onDirty={setAddonsDirty} onSaved={() => setAddonsDirty(false)} />}
            {STEPS[step].key === "locations" && <LocationsStep businessId={businessId} saveRef={locationsSave} onDirty={setLocationsDirty} onGoTo={(k) => request(STEP[k])} saving={saving} />}
            {STEPS[step].key === "review" && <ReviewStep businessId={businessId} setup={persisted} industries={industries} goTo={request} config={persistedConfig} docsReady={docsReady} onRetryPlan={reloadPlan} voice={voiceInfo} progress={progress} saved={savedSet} />}
          </div>}

          {dirty && <div className="wiz-unsaved" role="status">Unsaved changes on this step. Save them before moving on, or they're lost.</div>}
          {pending && (
            <UnsavedConfirm stepLabel={STEPS[step].label} closing={pending.to === "close"} problem={pending.problem}
              onSave={saveAndLeave} onDiscard={discardAndLeave} onStay={() => setPending(null)} />
          )}

          {!opening && <div className="wiz-footer" ref={footerHeight}>
            {error && <p className="wiz-footer-error">{error}</p>}
            {isLast && blockers.length > 0 && (
              <ul className="wiz-blockers" id="wiz-finish-why">
                {blockers.map((b) => (
                  <li key={b.text}>
                    <span>{b.text}</span>
                    {b.step && <button type="button" className="wiz-link" onClick={() => request(STEP[b.step])}>Open {railLabel(STEPS[STEP[b.step]])}</button>}
                  </li>
                ))}
              </ul>
            )}
            <div className="wiz-footer-row">
              {/* the footer's line (owner-approved mock-up, 14 Dec 2026): a new business has nothing saved until it continues */}
              <p className="wiz-footer-note">{step === 0 && !businessId ? "Nothing is saved until you continue." : headerSaved}</p>
              <div className="wiz-footer-right">
                {/* Step 1 has nothing before it: a new business offers Cancel there; an existing one hides Back (UI-30). */}
                {step === 0 && !businessId ? (
                  <button type="button" className="owner-secondary-button" onClick={() => request("close")} disabled={saving}>
                    Cancel
                  </button>
                ) : (
                  <button type="button" className={`owner-secondary-button${step === 0 ? " wiz-back-first" : ""}`} onClick={() => request(step - 1)} disabled={saving || step === 0}>
                    <Icon name="arrow_back" size="sm" />Back
                  </button>
                )}
                {isLast ? (
                  <button
                    type="button"
                    className="owner-primary-button"
                    onClick={finish}
                    disabled={saving || blockers.length > 0}
                    aria-describedby={blockers.length ? "wiz-finish-why" : undefined}
                  >
                    {saving ? "Finishing…" : setup.invitation?.status === "sent" || setup.invitation?.status === "accepted" ? "Save and finish" : "Finish and send invitation"}
                  </button>
                ) : STEPS[step].key === "plan" ? null : (
                  <button type="button" className={`owner-primary-button${firstIncomplete ? " is-muted" : ""}`} disabled={saving}
                    aria-disabled={firstIncomplete || undefined} onClick={() => run(() => showStep(step + 1))}>
                    {saving ? "Saving…" : <>{step === 0 && !businessId ? "Create draft and continue" : "Save and continue"}<Icon name="arrow_forward" size="sm" /></>}
                  </button>
                )}
              </div>
            </div>
          </div>}
        </div>

        {/* the live preview (how a call will sound, the go live checks) opens beside the form from Preview */}
        <Sheet open={previewOpen} onOpenChange={setPreviewOpen}>
          <SheetContent side="right" aria-label="Live preview" className="wiz-live tw:w-full tw:overflow-y-auto tw:p-5 tw:sm:max-w-md">
            <SheetTitle className="tw:text-base">Live preview</SheetTitle>
            <SheetDescription>Only from what you entered; nothing is called.</SheetDescription>
            <div className="wiz-live-body" id="wiz-live-body">
            <div className="wiz-live-card" style={{ "--ind-tint": displayIdentity(industry).tint, "--ind-ink": displayIdentity(industry).ink }}>
              <IndustryBadge identity={industry?.identity} name={shownName} />
              <div>
                <small>{industry?.name ?? "No industry yet"}</small>
                <b>{shownName}</b>
              </div>
              <span className={`wiz-live-pill is-${status.tone}`}>{status.label}</span>
            </div>
            <div className="wiz-live-call">
              <h2>How a call will sound</h2>
              <p className="wiz-live-note">A sample, only from what you entered.</p>
              {call.map((line, i) => (
                <p key={i} className={`wiz-bubble is-${line.who}`}>
                  {line.who !== "missing" && <span className="zs-sr-only">{line.who === "ai" ? "AI receptionist: " : "Caller: "}</span>}
                  {line.text}
                </p>
              ))}
            </div>
            <div className="wiz-live-checks">
              <h2>Go live checks</h2>
              <p>{goLiveCount(checks.map((r) => ({ ok: r.state === "done" })), Boolean(businessId))}</p>
            </div>
          </div>
          </SheetContent>
        </Sheet>
      </div>
      </Card>
    </section>
  );
}
