import { automationDefaultsFor } from "./industryAutomations";
import { checkEmail, checkUrl, validatePhone } from "./formValidation";
import { useEffect, useRef, useState } from "react";
import "./CreateBusinessWizard.css";
import "./settings/settings.css";
import { supabase } from "./supabase";
import { Icon } from "./BusinessUI";
import { DOCUMENT_KINDS, missingDetails, onboardingFor } from "./onboardingConfig";
import { friendlyError } from "./admin/adminOps";
import { addLeaveGuard } from "./router";
import { hasUnsavedChanges, stepProgress, voicesNeedLoading } from "./wizardProgress";
import { duplicateCheck, duplicateState, matchedWords, newCreationKey } from "./businessDuplicates";
import PlanStep, { loadPlanInfo } from "./PlanStep";
import { loadVoice } from "./settings/voiceApi";
import { AutomationsCombinedStep } from "./wizard/AutomationsStep";
import { BusinessStep } from "./wizard/BusinessStep";
import { CrmSetupStep } from "./wizard/CrmSetupStep";
import { IntegrationsStep, SpamSection } from "./wizard/IntegrationsStep";
import { OperationsStep } from "./wizard/OperationsStep";
import { DocumentsSection, OwnerStep } from "./wizard/OwnerStep";
import { ReceptionistStep } from "./wizard/ReceptionistStep";
import { ReviewStep } from "./wizard/ReviewStep";
import { DailyReportStep, TeamStep } from "./wizard/TeamStep";
import { Popup } from "./ui/Popup";
import { IconRow, IconRows, Tag } from "./ui/PopupParts";
import { callOwnerFunction } from "./wizard/api";
import { Badge, Section, Toggle } from "./wizard/fields";
import { DAYS, RESUME_STEP, STEP, STEPS } from "./wizard/options";
import { emptySetup, fromServer, reviewRows } from "./wizard/setupData";

// callOwnerFunction is imported from here by many admin pages; it lives in wizard/api.js.
export { callOwnerFunction } from "./wizard/api";

// startStep: a step key (wizardProgress.js) to open a saved business at, from an Edit button on its page; without it a
// saved business opens where its setup resumes.
export default function CreateBusinessWizard({ businessId: initialBusinessId, startStep = null, industries, industryError, onRetryIndustries, loadingIndustries, onClose }) {
  const [setup, setSetup] = useState(emptySetup);
  const [businessId, setBusinessId] = useState(initialBusinessId || null);
  const [step, setStep] = useState(0);
  const [loading, setLoading] = useState(Boolean(initialBusinessId));
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [showErrors, setShowErrors] = useState(false);
  const [result, setResult] = useState(null);
  // What was last saved (loaded from or written to the server). The screen is compared with it for unsaved changes,
  // and the step checkmarks and the Review step are worked out from it.
  const [saved, setSaved] = useState(() => (initialBusinessId ? null : emptySetup()));
  const [savedKeys, setSavedKeys] = useState(() => new Set());
  const [pending, setPending] = useState(null); // { to: stepIndex | "close" } while asking about unsaved changes
  const busy = useRef(false); // a second click before the first save finishes does nothing
  // BIZ-14: one creation key for this wizard session, so a retry of the first save never makes a second business
  const creationKey = useRef(null);
  if (!creationKey.current) creationKey.current = newCreationKey();
  const [duplicates, setDuplicates] = useState(null); // possible duplicates found before the draft is made
  const createAnyway = useRef(false);
  const [planInfo, setPlanInfo] = useState(null);       // the plan's details (billing admins, Plan step only)
  const [planError, setPlanError] = useState("");
  const [planStatus, setPlanStatus] = useState(null);   // whether a plan is saved, no prices: { state, saved, version, error }
  const [planDirty, setPlanDirty] = useState(false);
  const dirty = hasUnsavedChanges(setup, saved) || planDirty;
  const dirtyRef = useRef(false);
  dirtyRef.current = dirty;
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);

  const locked = ["testing", "ready", "active"].includes(setup.onboardingStatus);
  const top = useRef(null);

  // the plan is saved by its own step (a billing admin's review and confirm); loaded again on the plan and review steps
  const planStepKey = STEPS[step]?.key;
  const planRequest = useRef(0);   // only the newest saved-plan check may update the screen
  const reloadPlan = () => {
    if (!businessId) return;
    const id = ++planRequest.current;
    setPlanStatus((cur) => ({ ...(cur ?? {}), state: "loading" }));
    supabase.rpc("zella_setup_plan_saved", { p_business_id: businessId }).then(({ data, error: e }) => {
      if (id !== planRequest.current) return;
      if (e || !data) setPlanStatus({ state: "error", saved: false, error: e ? friendlyError(e) : "no answer" });
      else setPlanStatus({ state: "ok", saved: Boolean(data.saved), version: data.version });
    }, (err) => { if (id === planRequest.current) setPlanStatus({ state: "error", saved: false, error: friendlyError(err) }); });
    if (planStepKey === "plan") {
      setPlanError("");
      loadPlanInfo(businessId).then(
        (info) => { if (id === planRequest.current) setPlanInfo(info); },
        (err) => { if (id === planRequest.current) setPlanError(err.message); });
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

  // Each step opens at its top, not where the previous step's Save button was.
  useEffect(() => {
    top.current?.scrollIntoView?.({ block: "start", behavior: window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ? "auto" : "smooth" });
  }, [step]);

  async function reload(id, jump) {
    const data = await callOwnerFunction("setup_load", { businessId: id });
    const next = fromServer(data, industries);
    setSetup(next);
    setSaved(next);
    if (jump) setStep(STEP[startStep] ?? RESUME_STEP[next.onboardingStatus] ?? 0);
    return next;
  }

  useEffect(() => {
    if (!initialBusinessId) return;
    let active = true;
    reload(initialBusinessId, true)
      .catch((err) => active && setError(friendlyError(err)))
      .finally(() => active && setLoading(false));
    return () => { active = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [initialBusinessId]);

  // Changing an answer clears the last "fix this" message, so it never describes a problem that's gone.
  const update = (key) => (value) => { setError(""); setSetup((current) => ({ ...current, [key]: value })); };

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
  const requiredDocs = DOCUMENT_KINDS.filter((k) => k.required);
  const docsReady = !setup.documentsAvailable || requiredDocs.every((k) => setup.documents.some((d) => d.kind === k.kind && d.status !== "rejected"));

  function validate() {
    const key = STEPS[step].key;
    if (key === "business") {
      if (!setup.business.name.trim()) return "Enter the business name.";
      if (!setup.business.industryId) return "Select an industry.";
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
        if (h.closed || (!h.open && !h.close)) continue;
        if (!h.open || !h.close) return `${label[day]}: enter both the opening and the closing time, or mark it closed.`;
        if (h.close <= h.open) return `${label[day]}: the closing time must be after the opening time.`;
      }
      if (!DAYS.some(([day]) => !hours[day].closed && hours[day].open)) return "Enter the opening hours for at least one day.";
      const missing = missingDetails(config, setup.operations.details);
      if (missing.length) return `Fill in: ${missing.join(", ")}.`;
      const bad = config.details.find((d) => d.type === "number" && setup.operations.details[d.key] !== "" && setup.operations.details[d.key] !== undefined
        && (setup.operations.details[d.key] < (d.min ?? -Infinity) || setup.operations.details[d.key] > (d.max ?? Infinity)));
      if (bad) return `${bad.label}: enter a number from ${bad.min} to ${bad.max}.`;
    }
    if (key === "team") {
      if (setup.team.length > 50) return "The team limit is 50 members. Remove members before saving.";
      for (const m of setup.team) {
        if (!m.name.trim() && (m.title || m.phone || m.email)) return "Every team member needs a name, or remove the empty row.";
        if (checkEmail(m.email)) return `${m.name || "Team member"} email: ${checkEmail(m.email)}`;
        if (validatePhone(m.phone)) return `${m.name || "Team member"} phone: ${validatePhone(m.phone)}`;
      }
    }
    if (key === "automations" && setup.dailyReport.enabled) {
      if (setup.dailyReport.hour === "") return "Daily report: choose the time it is sent.";
      if (!setup.dailyReport.roles.length) return "Daily report: choose who receives it.";
    }
    if (key === "receptionist") {
      if (validatePhone(setup.receptionist.escalation.transferTo.phone)) return `Transfer phone number: ${validatePhone(setup.receptionist.escalation.transferTo.phone)}`;
      if (setup.receptionist.faqs.some((f) => f.question.trim() && !f.answer.trim())) return "Answer every FAQ, or remove the ones without an answer.";
    }
    if (key === "plan" && planDirty) return "Review and save the plan (Review changes), or discard the changes.";
    if (key === "integrations") {
      if (validatePhone(setup.integrations.transferNumber)) return `Call transfer number: ${validatePhone(setup.integrations.transferNumber)}`;
      const fallbackProblem = validatePhone(setup.integrations.fallbackNumber, { required: true });
      if (fallbackProblem) return `Fallback number: ${fallbackProblem}`;
      const digits = (v) => String(v ?? "").replace(/\D/g, "").replace(/^1(?=\d{10}$)/, "");
      if (setup.integrations.phone.mode === "call_forwarding" && digits(setup.integrations.fallbackNumber) === digits(setup.integrations.phone.existingNumber)) {
        return "Fallback number: use a different line from the business number that forwards to Zella Voice, or calls would loop.";
      }
      if (setup.integrations.phone.mode === "call_forwarding") {
        if (!setup.integrations.phone.existingNumber.trim()) return "Enter the business number that will be forwarded to Zella Voice.";
        const bad = validatePhone(setup.integrations.phone.existingNumber, { required: true });
        if (bad) return `Business number to forward: ${bad}`;
      }
    }
    return "";
  }

  async function saveCurrentStep() {
    const key = STEPS[step].key;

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
      const data = await callOwnerFunction("setup_save_business", { businessId, business: setup.business, creationKey: businessId ? undefined : creationKey.current });
      setDuplicates(null);
      setBusinessId(data.businessId);
      await reload(data.businessId, false);
      return;
    }

    if (key === "owner") {
      await callOwnerFunction("setup_save_owner", { businessId, owner: setup.owner });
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
      await callOwnerFunction("setup_save_operations", {
        businessId,
        operations: { hours: o.hours, about: o.about, services: o.services, details, booking: o.booking, appointments: config.appointments },
      });
      return;
    }

    if (key === "team") {
      await callOwnerFunction("setup_save_team", { businessId, team: setup.team.filter((m) => m.name.trim()) });
      await reload(businessId, false); // new team members get their ids
      return;
    }

    if (key === "crm") {
      await callOwnerFunction("setup_save_modules", {
        businessId,
        enabledModuleIds: setup.modules.filter((m) => m.enabled).map((m) => m.id),
      });
      await callOwnerFunction("setup_save_terminology", { businessId, overrides: setup.terminology.overrides });
      return;
    }

    if (key === "receptionist") {
      const r = setup.receptionist;
      // Hours, services and business facts are saved on the Hours & services step, not here.
      const { hours: _h, services: _s, about: _a, serviceArea: _sa, voiceId, ...rest } = r;
      // the voice goes only when it differs from what this screen last saved, so a stale screen never puts back an
      // older voice over one chosen since (an explicit change, back to the default too, is always sent)
      const voiceChanged = voiceId !== (saved?.receptionist?.voiceId ?? "");
      await callOwnerFunction("setup_save_receptionist", {
        businessId,
        receptionist: {
          ...rest,
          ...(voiceChanged ? { voiceId } : {}),
          faqs: r.faqs.filter((f) => f.question.trim() && f.answer.trim()),
          restrictions: r.restrictions.split("\n").map((line) => line.trim()).filter(Boolean),
        },
      });
      return;
    }

    if (key === "integrations") {
      await callOwnerFunction("setup_save_integrations", { businessId, integrations: setup.integrations });
      if (setup.spamAvailable) await callOwnerFunction("setup_save_spam", { businessId, spam: setup.spam });
      return;
    }

    if (key === "automations") {
      const report = setup.dailyReport;
      await callOwnerFunction("setup_save_automations", {
        businessId, industryRules: setup.industryRules,
        automations: { ...setup.automations, daily_report: { enabled: report.enabled, hour: report.enabled ? Number(report.hour) : null, roles: report.roles, period: report.period } },
      });
    }
  }

  async function run(after) {
    if (busy.current) return;
    const problem = validate();
    if (problem) {
      setError(problem);
      setShowErrors(true);
      return;
    }
    setShowErrors(false);

    busy.current = true;
    setSaving(true);
    setError("");
    const onScreen = setup;
    const key = STEPS[step].key;
    try {
      const reloaded = ["business", "owner", "team"].includes(key);
      if (await saveCurrentStep() === false) return;
      if (!reloaded) setSaved(onScreen);
      setSavedKeys((keys) => new Set(keys).add(key));
      dirtyRef.current = false;
      after();
    } catch (err) {
      setError(friendlyError(err));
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
    setPlanDirty(false);   // the plan step's form goes with the step
    setStep(index);
    setShowErrors(false);
  };

  // Moving to another step or closing with unsaved changes asks first: save, discard or stay.
  const leaveTo = (to) => (to === "close" ? onClose(Boolean(businessId)) : goTo(to));
  const request = (to) => {
    if (to === step || saving) return;
    if (to !== "close" && to > 0 && !businessId) return;
    if (dirty) setPending({ to });
    else leaveTo(to);
  };
  const discardAndLeave = () => {
    const to = pending.to;
    setPending(null);
    setSetup(saved);
    setError("");
    dirtyRef.current = false;
    leaveTo(to);
  };
  const saveAndLeave = () => {
    const to = pending.to;
    setPending(null);
    // A new business gets its id from the first save; "close" then goes back to the list.
    run(() => leaveTo(to));
  };

  if (loading) {
    return (
      <section className="wiz">
        <div className="owner-empty-state"><strong>Loading business setup…</strong></div>
      </section>
    );
  }

  if (result) {
    const INVITATION_WORDS = { sent: "Sent", accepted: "Accepted", failed: "Not sent", closed: "Canceled meanwhile" };
    const sent = result.invitationStatus === "sent" || result.invitationStatus === "accepted";
    // completed is false when the owner's email couldn't go out (or the invitation was cancelled meanwhile): the
    // server then leaves the workspace inactive, so nothing here may say it's set up.
    const completed = result.completed !== false;
    return (
      <section className="wiz">
        <div className="wiz-done" role="status">
          <div className={`wiz-done-icon ${completed && sent ? "" : "warn"}`}><Icon name={completed && sent ? "check" : "priority_high"} /></div>
          <h2>{completed ? `${setup.business.name} is set up` : `${setup.business.name} isn't finished yet`}</h2>
          <p>{completed
            ? "The workspace is active. The AI receptionist stays off until its phone number and voice provider are connected."
            : "The owner's invitation couldn't be sent, so the workspace was not activated. Everything you entered is saved. Fix the problem below and choose Try again."}</p>
          <div className="wiz-done-grid">
            <div><span>Workspace</span><Badge tone={completed ? "success" : "neutral"}>{completed ? "Active" : "Not active yet"}</Badge></div>
            <div><span>Owner invitation</span><Badge tone={sent ? "success" : "danger"}>{INVITATION_WORDS[result.invitationStatus] ?? "Not sent"}</Badge></div>
            <div><span>AI receptionist</span><Badge>Off until connected</Badge></div>
            <div><span>Automations</span><Badge>Paused until go live</Badge></div>
          </div>
          {result.invitationError && <div className="owner-form-error">The invitation wasn't sent. {result.invitationError}</div>}
          {result.existingAccount && <p>The owner already has a Zella Voice account, so they were sent a sign in link instead. Signing in through it adds this business to their account.</p>}
          {result.warning && <div className="owner-form-error">{result.warning}</div>}
          <div className="wiz-done-actions">
            {!sent && (
              <button type="button" className="owner-secondary-button" onClick={finish} disabled={saving}>
                {saving ? "Trying again…" : completed ? "Resend invitation" : "Try again"}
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
    ? stepProgress(STEPS, reviewRows(persisted, industries, persistedConfig, docsReady).rows, persisted.onboardingStatus, savedKeys)
    : {};

  return (
    <section className="wiz" ref={top}>
      <div className="wiz-header">
        <div>
          <div className="owner-eyebrow">{businessId ? "Business setup" : "New business"}</div>
          <h1>{setup.business.name || "Create a business"}</h1>
          <p>Set up the CRM, AI receptionist, integrations and automations for this business.</p>
        </div>
        <button type="button" className="owner-secondary-button" onClick={() => request("close")} disabled={saving}>
          Close
        </button>
      </div>

      {industryError && <div className="owner-form-error" role="alert">
        {industryError} <button type="button" className="owner-secondary-button" onClick={onRetryIndustries} disabled={loadingIndustries}>{loadingIndustries ? "Trying again…" : "Try again"}</button>
      </div>}
      <div className="wiz-progress" role="progressbar" aria-label="Setup progress" aria-valuemin={1} aria-valuemax={STEPS.length} aria-valuenow={step + 1}>
        <span style={{ width: `${((step + 1) / STEPS.length) * 100}%` }} />
        <small>Step {step + 1} of {STEPS.length}: {STEPS[step].label}</small>
      </div>

      <ol className="wiz-stepper">
        {STEPS.map((item, index) => {
          const state = progress[item.key];
          const said = state === "done" ? "saved and complete" : state === "optional" ? "optional, not set up" : "not complete";
          return (
            <li key={item.key}>
              <button
                type="button"
                className={`${index === step ? "current" : ""} ${state === "done" ? "done" : ""}`}
                onClick={() => request(index)}
                disabled={saving || (index > 0 && !businessId)}
                aria-current={index === step ? "step" : undefined}
                aria-label={`${item.label}: ${said}`}
              >
                <span className="wiz-step-num" aria-hidden="true">{state === "done" ? <Icon name="check" size="sm" /> : index + 1}</span>
                <span className="wiz-step-label">{item.label}</span>
              </button>
            </li>
          );
        })}
      </ol>

      <div className="wiz-body" key={step}>
        {STEPS[step].key === "business" && (
          <BusinessStep value={setup.business} onChange={changeBusiness} industries={industries} isExisting={Boolean(businessId)} locked={locked} showErrors={showErrors} />
        )}
        {STEPS[step].key === "owner" && (
          <>
            <OwnerStep value={setup.owner} onChange={update("owner")} invitation={setup.invitation} showErrors={showErrors} />
            <DocumentsSection businessId={businessId} documents={setup.documents} available={setup.documentsAvailable} onChange={update("documents")} />
          </>
        )}
        {STEPS[step].key === "operations" && <OperationsStep value={setup.operations} onChange={update("operations")} config={config} terminology={terminology} industryName={industry?.name} />}
        {STEPS[step].key === "team" && <TeamStep value={setup.team} onChange={update("team")} config={config} terminology={terminology} showErrors={showErrors} />}
        {STEPS[step].key === "receptionist" && <ReceptionistStep value={setup.receptionist} onChange={update("receptionist")} terminology={terminology} showErrors={showErrors} faqPrompts={config.faqPrompts} voice={voiceInfo} />}
        {STEPS[step].key === "integrations" && (
          <>
            <IntegrationsStep value={setup.integrations} onChange={update("integrations")} showErrors={showErrors} />
            <SpamSection value={setup.spam} onChange={update("spam")} modules={setup.modules} config={config} available={setup.spamAvailable} />
          </>
        )}
        {STEPS[step].key === "automations" && (
          <>
            <AutomationsCombinedStep value={setup.automations} onChange={update("automations")} rules={setup.industryRules} onRules={update("industryRules")} terminology={terminology} industryName={industry?.name} />
            <DailyReportStep value={setup.dailyReport} onChange={update("dailyReport")} timezone={setup.business.timezone} showErrors={showErrors} />
          </>
        )}
        {STEPS[step].key === "crm" && <CrmSetupStep businessId={businessId} terminology={terminology} onTerminology={update("terminology")} modules={setup.modules} onModules={update("modules")} />}
        {STEPS[step].key === "plan" && (planError
          ? <div className="owner-form-error" role="alert">The plan couldn't be loaded: {planError} <button type="button" className="owner-secondary-button" onClick={reloadPlan}>Try again</button></div>
          : <PlanStep key={planInfo?.plan?.version ?? "new"} businessId={businessId} info={planInfo} onSaved={reloadPlan} onDirty={setPlanDirty} Section={Section} Badge={Badge} Toggle={Toggle} />)}
        {STEPS[step].key === "review" && <ReviewStep businessId={businessId} setup={persisted} industries={industries} goTo={request} config={persistedConfig} docsReady={docsReady} onRetryPlan={reloadPlan} voice={voiceInfo} />}
      </div>

      {duplicates && STEPS[step].key === "business" && !businessId && (
        <div className="wiz-unsaved wiz-duplicates" role="alert">
          {duplicates.unchecked ? (
            <>
              <strong>We couldn't check whether this business is already on Zella Voice.</strong>
              <p>The duplicate check isn't available right now. Check the businesses list yourself before making it, or try again later.</p>
            </>
          ) : (
            <>
              <strong>This business may already be on Zella Voice.</strong>
              <ul>
                {duplicates.map((d) => (
                  <li key={d.id}>{d.name}: {matchedWords(d.matched)} ({duplicateState(d)})</li>
                ))}
              </ul>
              <p>Check the businesses list before making another one. If this is a different business, create it anyway.</p>
            </>
          )}
          <div className="wiz-footer-right">
            <button type="button" className="owner-secondary-button" onClick={() => setDuplicates(null)}>Change details</button>
            <button type="button" className="owner-primary-button" disabled={saving}
              onClick={() => { createAnyway.current = true; run(() => setStep(step + 1)); }}>
              {duplicates.unchecked ? "Create without the check" : "Create anyway"}
            </button>
          </div>
        </div>
      )}
      {error && <div className="owner-form-error wiz-error" role="alert">{error}</div>}
      {dirty && !error && <div className="wiz-unsaved" role="status">Unsaved changes on this step. Save them before moving on, or they're lost.</div>}
      {pending && (
        // asked before leaving a step with unsaved changes: Escape and the scrim mean stay; Save is focused first
        <Popup size="dialog" tint="calm" icon="edit_note" role="alertdialog" closeButton={false} title={`Save changes to ${STEPS[step].label}?`}
          eyebrow={<Tag tone="w">Not saved</Tag>} onClose={() => setPending(null)}
          footer={<>
            <button type="button" className="zp-btn ghost" onClick={() => setPending(null)}>Stay on this step</button>
            <button type="button" className="zp-btn quiet" onClick={discardAndLeave}>Discard changes</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn" data-autofocus onClick={saveAndLeave}>Save changes</button>
          </>}>
          <p className="zp-p">You changed this step but haven&apos;t saved it. {pending.to === "close" ? "Closing" : "Moving to another step"} without saving loses those changes.</p>
          <IconRows><IconRow icon="edit_note" label="Step" value={STEPS[step].label} right={<Tag tone="c">Changed</Tag>} /></IconRows>
        </Popup>
      )}

      <div className="wiz-footer">
        {/* Step 1 has nothing before it: Back stays disabled and is hidden there, keeping the footer's layout (UI-30). */}
        <button type="button" className={`owner-secondary-button${step === 0 ? " wiz-back-first" : ""}`} onClick={() => request(step - 1)} disabled={saving || step === 0}>
          <Icon name="arrow_back" size="sm" />Back
        </button>
        <div className="wiz-footer-right">
          {!isLast && businessId && (
            <button type="button" className="owner-secondary-button" disabled={saving} onClick={() => run(() => onClose(true))}>
              Save and exit
            </button>
          )}
          {isLast ? (
            <button
              type="button"
              className="owner-primary-button"
              onClick={finish}
              disabled={saving || !persisted.owner.email || !docsReady || dirty || !(planStatus?.state === "ok" && planStatus.saved)}
            >
              {saving ? "Finishing…" : setup.invitation?.status === "sent" || setup.invitation?.status === "accepted" ? "Save and finish" : "Finish and send invitation"}
            </button>
          ) : (
            <button type="button" className="owner-primary-button" disabled={saving} onClick={() => run(() => setStep(step + 1))}>
              {saving ? "Saving…" : <>{step === 0 && !businessId ? "Create draft and continue" : "Save and continue"}<Icon name="arrow_forward" size="sm" /></>}
            </button>
          )}
        </div>
      </div>
    </section>
  );
}
