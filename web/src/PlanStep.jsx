import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { supabase } from "./supabase";
import { friendlyError } from "./admin/adminOps";
import { Icon } from "./Icon";
import { formatInstant, viewerZone } from "./lib/time";
import { tierLabel } from "./lib/tiers.js";
import {
  PLAN_KEYS, approvedTermsChanged, belowMinimum, belowMinimumText, bodyKey, customFormErrors, customFormFrom, customSavePayload, customStatusView, discountForSummary,
  evaluatePayload, marginView, needsWithdrawConfirm, pendingNotice, readOnlyStart, requestChoice, summaryPrices, sizeOf, phoneBarView, priceListChanged, primaryAction, readPlanInfo, readySavePayload, refusalView, saveAcknowledgements, saveResultView, sentWhen, summaryView,
} from "./plan/planModel.js";
import { PlanCards } from "./plan/PlanCards";
import { CustomForm } from "./plan/CustomForm";
import { PlanOptions } from "./plan/PlanOptions";
import { PhoneBar, PlanSummary } from "./plan/PlanSummary";
import { MfaDialog, ReplaceDialog, WarningDialog, WithdrawDialog } from "./plan/PlanDialogs";
import "./plan/planStep.css";

// Create Business > Plan and pricing (owner-approved design v2; owner decisions of 4 Dec 2026; ARCHITECTURE §17.1a,
// REQ-BIL-01). Core, Nova and Apex are picked from the server's price list (zella_admin_plan_get options) and saved with
// only the admin's choices; the server fills in every price (zella_admin_plan_save). Custom is a request an approver
// (zella_can_approve: a Zella Voice owner or an admin the owners chose) approves. The database decides and checks everything (NN-6); this step shows its answers and
// says plainly what happened (UX-1, UX-2, UX-10). Pure rules: plan/planModel.js (web/tests/planStep.test.mjs).

export async function loadPlanInfo(businessId) {
  const { data, error } = await supabase.rpc("zella_admin_plan_get", { p_business_id: businessId });
  if (error) {
    if (/NOT_ALLOWED/.test(error.message)) return { denied: true };
    throw new Error(friendlyError(error));
  }
  // a read that finished with nothing is a failed read (error with Try again), never "still loading" (UX-1)
  if (!data || typeof data !== "object") throw new Error("The plan didn't load. Nothing was changed.");
  return data;
}

const newKey = () => (crypto.randomUUID ? crypto.randomUUID() : `${Date.now()}-${Math.random().toString(16).slice(2)}`);
const RELOAD_AFTER = ["IDEMPOTENCY_CONFLICT", "PRICE_LOCKED", "BAD_IDEMPOTENCY_KEY", "NOT_FOUND", "STRIPE_PLAN_MANAGED", "CHECKOUT_IN_PROGRESS"];

// the step's frame while the price list loads, or when it didn't: the same layout, every action waiting
function Frame({ phase, onReload }) {
  const action = primaryAction({ phase });
  return (
    <div className="ps">
      <div className="ps-layout">
        <div className="ps-col"><PlanCards phase={phase} tier="" interval="monthly" onTier={() => {}} onInterval={() => {}} disabled onRetry={onReload} /></div>
        <PlanSummary phase={phase} s={{ amounts: null }} action={action} onAction={() => {}} />
      </div>
      <PhoneBar bar={{ what: "Plan", amount: { loading: "Loading prices…", nolist: "No price list yet" }[phase] ?? "Prices not loaded" }} action={action} onAction={() => {}} />
    </div>
  );
}

// a notice at the top of the step: the kit's Alert (owner approved mock-up create-plan, 15 Dec 2026), in the
// palette's info, warning, error or plain tone
const TONE = { info: "", caution: "tw:border-[var(--zella-warning-border)] tw:bg-[var(--zella-warning-bg)]", bad: "tw:border-[var(--zella-danger-border)] tw:bg-[var(--zella-danger-bg)]", neutral: "" };
function Banner({ tone = "neutral", icon, title, children, action = null, role = "status" }) {
  return (
    <Alert role={role} variant={tone === "bad" ? "destructive" : "default"} className={TONE[tone] ?? ""}>
      <Icon name={icon} />
      <AlertTitle className="tw:line-clamp-none">{title}</AlertTitle>
      {(children || action) && <AlertDescription>{children && <p className="tw:m-0">{children}</p>}{action && <div className="tw:mt-2">{action}</div>}</AlertDescription>}
    </Alert>
  );
}

export default function PlanStep(props) {
  const { info: raw, loadError, onReload, onContinue: continueTo, nextLabel } = props;
  const info = useMemo(() => (raw ? readPlanInfo(raw) : null), [raw]);
  // this visit to the step: a save answered after the admin left the step (the wizard mounts the step again on each
  // visit) never moves the wizard from a later visit; onSaved still refreshes the plan (PR #227 review)
  const visit = useRef(true);
  useEffect(() => { visit.current = true; return () => { visit.current = false; }; }, []);
  const onContinue = useCallback((saved) => { if (visit.current) continueTo?.(saved); }, [continueTo]);
  // this visit's unsaved choices, kept here so a refresh that starts the step again (a new plan version, a failed
  // read and its Try again) shows them again instead of dropping them (PR #227 review)
  const [draft, setDraft] = useState(null);
  // the save on its way, kept above the body: a refresh that starts the body again (a new plan version) keeps the
  // choices locked until that save answers (CodeRabbit on #227)
  const [saving, setSaving] = useState(false);
  if (!loadError && info && !info.denied && info.priceList === "none") return <Frame phase="nolist" onReload={onReload} />;
  if (loadError || (info && !info.denied && !info.options)) return <Frame phase="error" onReload={onReload} />;
  if (!info) return <Frame phase="loading" />;
  if (info.denied) {
    const next = primaryAction({ phase: "ready", readOnly: true, nextLabel });
    return (
      <div className="ps">
        <Banner icon="lock" title="You can't view this plan.">Viewing and changing a plan needs billing permission. A Zella Voice owner can give you billing permission or set the plan.</Banner>
        <div className="ps-said"><Button type="button" onClick={() => onContinue?.(false)}>{next.label}</Button></div>
      </div>
    );
  }
  // a new plan version, a new or decided Custom request, or losing edit access starts the step again from what the
  // server now holds (a read only step never shows an unsaved draft; CodeRabbit on #227)
  return <PlanStepBody key={bodyKey(info)} {...props} info={info} onContinue={onContinue} draft={info.readOnlyReason === null ? draft : null} onDraft={setDraft}
    busy={saving} setBusy={setSaving} />;
}

const langsOf = (l) => (Array.isArray(l) && l.length ? [...l].sort() : ["en"]);

// where the step starts: a Custom request still to act on, the plan in force, or nothing chosen (no plan is preselected)
function startChoice(info) {
  // read only: the plan in force, never a request waiting (CodeAnt on #227)
  if (info.readOnlyReason !== null) return readOnlyStart(info)?.choice ?? { tier: "", interval: "monthly", languages: ["en"], trial: false };
  const p = info.plan, r = info.customRequest;
  const open = r && (r.status === "pending" || r.status === "declined");
  if (open && (!p || p.tier === "custom")) {
    const v = r.values ?? {};
    return { tier: "custom", interval: v.billing_interval === "yearly" ? "yearly" : "monthly", languages: langsOf(v.languages), trial: v.trial_enabled === true };
  }
  if (p && PLAN_KEYS.includes(p.tier)) {
    return { tier: p.tier, interval: p.billing_interval === "yearly" ? "yearly" : "monthly", languages: langsOf(p.languages), trial: p.trial_enabled === true };
  }
  return { tier: "", interval: "monthly", languages: ["en"], trial: false };
}

function startCustom(info) {
  if (info.readOnlyReason !== null && info.plan?.tier === "custom") return customFormFrom(info.plan, null, "");
  const r = info.customRequest;
  if (r && (r.status === "pending" || r.status === "declined") && r.values) return customFormFrom(r.values, null, r.below_minimum_reason ?? "");
  if (info.plan?.tier === "custom") return customFormFrom(info.plan, null, r?.status === "approved" ? r.below_minimum_reason ?? "" : "");
  return customFormFrom(null, info.options?.custom?.defaults, "", info.actuals);
}

// refreshing: the step's read is on its way again (after a refusal or a save); saving waits for it (PR #227 review)
function PlanStepBody({ businessId, businessName, info, onSaved, onDirty, onReload, onContinue, nextLabel = "Add-ons", billingHref, refreshing = false, draft = null, onDraft, busy, setBusy }) {
  const start = useMemo(() => startChoice(info), []);   // eslint-disable-line react-hooks/exhaustive-deps
  const startForm = useMemo(() => startCustom(info), []);   // eslint-disable-line react-hooks/exhaustive-deps
  // the visit's unsaved draft, when the step starts again from a refresh; compared with what the server now holds
  const [choice, setChoice] = useState(() => draft?.choice ?? start);
  const [form, setForm] = useState(() => draft?.form ?? startForm);
  const [editing, setEditing] = useState(() => draft?.editing ?? false);
  const [check, setCheck] = useState(null);
  const [checking, setChecking] = useState(false);
  const [pricing, setPricing] = useState(null);
  const [said, setSaid] = useState(null);         // { kind: "done" | "refused" | "lost", text, reload }
  const [dialog, setDialog] = useState(null);     // { type: "replace" | "mfa" | "warning", ... }
  const [showErrors, setShowErrors] = useState(false);
  const [reasonError, setReasonError] = useState(false);
  const [forcedKey, setForcedKey] = useState(null);   // the terms the server refused for a missing reason
  const [changedAt, setChangedAt] = useState(() => draft?.changedAt ?? "");
  const [justSaved, setJustSaved] = useState("");   // the save's words until the saved plan loads
  const held = useRef(null);       // { json, key }: one idempotency key per request body (BE-4)
  const last = useRef(null);       // { payload, acks }: the save a dialog continues
  const reasonRef = useRef(null);
  const seq = useRef(0);
  // this body is still the one on screen: a save it sent that answers after a refresh started the body again never
  // clears the newer body's draft or moves the wizard on; it still refreshes the plan (CodeRabbit on #227)
  const alive = useRef(true);
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);
  // the waiting request lookup that owns the open dialog: an older lookup's answer never changes a newer dialog
  const lookup = useRef(0);

  const readOnly = info.readOnlyReason !== null;
  const { tier, interval, languages, trial } = choice;
  const isCustom = tier === "custom";
  // read only with a Custom plan in force: its terms are the plan, whatever request waits (shown in the notice)
  const status = readOnly && info.plan?.tier === "custom" ? { status: "approved", title: "Approved", text: "These terms are this business's plan." }
    : customStatusView({ customRequest: info.customRequest, pending: info.pending, plan: info.plan });
  // approved Custom terms with another billing, languages or trial: a new request, never the approved total
  const approvedValues = info.plan?.tier === "custom" ? info.plan : null;
  const termsChanged = isCustom && status.status === "approved" && approvedTermsChanged(approvedValues, { interval, languages, trial });
  const editingNow = editing || termsChanged;
  const formEditable = !readOnly && (status.status === "draft" || status.status === "declined" || editingNow);

  // the body the server is asked about and sent: Core, Nova and Apex the choices and the prices shown, Custom every value
  const payload = useMemo(() => (tier === "custom" ? customSavePayload(form, { interval, languages, trial }) : tier ? readySavePayload(choice, info.options) : null),
    [tier, form, interval, languages, trial, choice, info.options]);
  const payloadKey = useMemo(() => JSON.stringify(payload, (k, v) => (typeof v === "number" && Number.isNaN(v) ? null : v)), [payload]);

  const dirty = JSON.stringify(choice) !== JSON.stringify(start) || (isCustom && formEditable && JSON.stringify(form) !== JSON.stringify(startForm));
  useEffect(() => { onDirty?.(dirty); }, [dirty, onDirty]);
  // kept with the visit while unsaved; a save of this visit's own (saved or sent) ends it
  const settled = useRef(false);
  useEffect(() => { if (!settled.current) onDraft?.(dirty ? { choice, form, editing, changedAt } : null); }, [dirty, choice, form, editing, changedAt, onDraft]);

  // the server's check as the choices change (debounced; only the newest answer counts): the profit check for the
  // owner and the partner, and the Custom minimum for everyone
  // a read, so it runs in read only too: the profit check never sits on "Checking…"
  const wantCheck = Boolean(payload) && (info.costsVisible || isCustom);
  useEffect(() => {
    if (!wantCheck) return undefined;
    const n = ++seq.current;
    const t = setTimeout(async () => {
      setChecking(true);
      const { data, error } = await supabase.rpc("zella_plan_evaluate", { p_values: evaluatePayload(JSON.parse(payloadKey), businessId) }).then((r) => r, (e) => ({ error: e }));
      if (n !== seq.current) return;
      setChecking(false);
      setCheck(error ? { failed: friendlyError(error), forValues: payloadKey } : { ...data, forValues: payloadKey });
    }, 350);
    return () => clearTimeout(t);
  }, [payloadKey, wantCheck, businessId]);
  const current = Boolean(check) && check.forValues === payloadKey;
  const below = isCustom && belowMinimum({ check, current, eligibility: info.options.custom.eligibility, values: sizeOf(form), forcedKey, key: payloadKey });

  // the plan in force is priced with its saved prices while the step only continues with it (read only, or nothing
  // changed), never the current price list's; a save shows the list's (CodeAnt on #227)
  const savedValues = summaryPrices(info, { tier, readOnly, dirty });
  const s = summaryView({ options: info.options, tier, interval, trial, trialDays: info.settings.trial_days, languages,
    discount: discountForSummary(pricing, tier, interval), customStatus: isCustom && editingNow ? "draft" : status.status, customValues: approvedValues, savedValues });
  const margin = marginView(check, { current, checking, target: info.settings.target_margin_percent ?? null, idle: !payload });
  const shown = primaryAction({ phase: "ready", readOnly, tier, dirty, hasPlan: Boolean(info.plan), customStatus: status.status, editing: editingNow, nextLabel, justSaved: Boolean(justSaved) });
  // while the read is on its way again the prices on screen may be old: Continue stays, saving and sending wait
  const action = refreshing && shown.kind !== "continue" ? { ...shown, disabled: true, why: "Waiting for the latest prices." } : shown;
  const bar = phoneBarView(s, { tier, interval, trial });
  const changed = priceListChanged(info) || Boolean(changedAt);

  // the choices are locked while a save is on its way, so what is saved is what is on screen (PR #227 review)
  const pick = (patch) => { if (readOnly || busy) return; setSaid(null); setJustSaved(""); setChoice((c) => ({ ...c, ...patch })); };

  async function send(body, acks) {
    if (busy) return;
    const json = JSON.stringify(body);
    if (!held.current || held.current.json !== json) held.current = { json, key: newKey() };
    last.current = { payload: body, acks };
    setBusy(true); setSaid(null);
    let res;
    try {
      res = await supabase.rpc("zella_admin_plan_save", { p_business_id: businessId, p_values: body, p_acknowledgements: acks, p_idempotency_key: held.current.key });
    } catch (e) {
      res = { error: e, status: 0 };
    } finally {
      setBusy(false);
    }
    const data = res.error ? null : res.data;
    const r = res.error ? null : saveResultView(data);
    // a body a refresh replaced meanwhile: the plan is read again so the newer body shows what the server holds; its
    // draft and the wizard's step stay as they are
    if (!alive.current) { if (r?.state === "saved") onSaved?.(); else if (r) onReload?.(); return; }
    if (res.error) { refused(refusalView(res.error, res.status)); return; }
    // no clear answer: the request may have been saved or sent. Any dialog closes and the outcome stays unconfirmed,
    // with Reload (UX-1, UX-2; CodeRabbit on #227)
    if (r.state === "unknown") { lookup.current++; setDialog(null); setSaid({ kind: "lost", text: r.text }); return; }
    if (r.state === "declined") { held.current = null; setDialog(null); setSaid({ kind: "refused", text: r.text }); onReload?.(); return; }
    // approved meanwhile: the plan is read again to show what is in force; nothing moves on (CodeAnt on #227)
    if (r.state === "decided") { held.current = null; setDialog(null); setSaid({ kind: "done", text: r.text }); onReload?.(); return; }
    held.current = null; last.current = null; setDialog(null);
    settled.current = true; onDraft?.(null);
    setSaid({ kind: "done", text: r.text });
    if (r.state === "saved") { setJustSaved(r.text); onSaved?.(); onContinue?.(true); return; }
    // a Custom request waits for approval: the step shows where it stands, and the admin can carry on
    setEditing(false);
    onReload?.();
  }

  function refused(v) {
    if (v.kind === "mfa") { setDialog({ type: "mfa" }); return; }
    lookup.current++;
    // a Core, Nova or Apex save names the request it withdraws; one sent meanwhile is asked about first (PR #227 review)
    if (v.kind === "replace" && last.current?.payload?.tier !== "custom") { askWithdraw(v.requestId || null); return; }
    if (v.kind === "replace") { askReplace(v.requestId || null); return; }
    if (v.kind === "warning") { setDialog({ type: "warning", code: v.code }); return; }
    setDialog(null);
    if (v.kind === "pricechanged") { setChangedAt(formatInstant(new Date(), viewerZone(), { style: "time" })); onReload?.(); }
    if (v.kind === "why") setShowErrors(true);
    if (v.kind === "reason") { setForcedKey(payloadKey); setReasonError(true); setTimeout(() => reasonRef.current?.focus(), 0); }
    setSaid({ kind: v.kind === "lost" ? "lost" : "refused", text: v.text, reload: RELOAD_AFTER.includes(v.code) });
  }

  // Replace asks about exactly the request it withdraws: the one on the page, or, when the server names another (sent
  // meanwhile), that one once it is read again. Replace and send waits until the dialog shows the request it sends.
  // Each lookup owns the dialog it opened (lookup.current): a lookup the admin cancelled, or one a newer lookup
  // replaced, never changes or closes the dialog on screen (CodeRabbit on #227).
  function askReplace(id) {
    const n = ++lookup.current;
    if (id && id === info.pending?.id) { setDialog({ type: "replace", id, sent: info.pending.requested_at, lookup: n }); return; }
    setDialog({ type: "replace", id, sent: null, checking: true, lookup: n });
    const lost = (text) => { if (lookup.current !== n) return; setDialog(null); setSaid({ kind: "refused", text, reload: true }); };
    loadPlanInfo(businessId).then((raw) => {
      const p = raw.denied ? null : readPlanInfo(raw).pending;
      if (p?.id && (!id || p.id === id)) setDialog((d) => (d?.type === "replace" && d.lookup === n ? { type: "replace", id: p.id, sent: p.requested_at, lookup: n } : d));
      else lost("The waiting Custom request changed. Reload to see it. Nothing was sent.");
    }, () => lost("We couldn't check which Custom request is waiting. Reload to try again. Nothing was sent."));
  }

  // Withdraw asks about exactly the request the server named (sent meanwhile), once it is read again. The dialog holds
  // the plan it will save from the start, and stays open (the choices behind it can't change) while the request is
  // read, so the plan named on its button is the plan sent (CodeRabbit on #227).
  function askWithdraw(id) {
    const n = ++lookup.current;
    const save = last.current;
    if (!save) return;
    setDialog({ type: "withdraw", id, sent: null, checking: true, lookup: n, payload: save.payload, acks: save.acks });
    const lost = (text) => { if (lookup.current !== n) return; setDialog(null); setSaid({ kind: "refused", text, reload: true }); };
    loadPlanInfo(businessId).then((raw) => {
      const p = raw.denied ? null : readPlanInfo(raw).pending;
      if (p?.id && (!id || p.id === id)) setDialog((d) => (d?.type === "withdraw" && d.lookup === n ? { ...d, id: p.id, sent: p.requested_at, checking: false } : d));
      else lost("The waiting Custom request changed. Reload to see it. Nothing was saved.");
    }, () => lost("We couldn't check which Custom request is waiting. Reload to try again. Nothing was saved."));
  }

  function onAction() {
    if (action.disabled || busy) return;
    if (action.kind === "continue") { onContinue?.(false); return; }
    if (!isCustom) {
      const body = readySavePayload(choice, info.options);
      // the server withdraws a waiting Custom request when a ready plan is saved: asked first, never silently
      if (needsWithdrawConfirm(info, tier)) {
        last.current = { payload: body, acks: {} };
        setDialog({ type: "withdraw", id: info.pending.id, sent: info.pending.requested_at, lookup: ++lookup.current, payload: body, acks: {} });
        return;
      }
      send(body, {});
      return;
    }
    if (customFormErrors(form).length) { setShowErrors(true); setSaid({ kind: "refused", text: "Check the fields marked in red. Nothing was sent." }); return; }
    if (below && form.below.trim().length < 5) {
      setReasonError(true); reasonRef.current?.focus();
      setSaid({ kind: "refused", text: "These terms are below the Custom minimum. Write why in Why Custom below the minimum. Nothing was sent." });
      return;
    }
    setReasonError(false);
    const body = customSavePayload(form, { interval, languages, trial });
    const acks = saveAcknowledgements({ below, reason: form.below });
    // a request already waiting is replaced only once the admin confirmed it (never a silent withdraw)
    if (info.pending?.id) { last.current = { payload: body, acks }; setDialog({ type: "replace", id: info.pending.id, sent: info.pending.requested_at, lookup: ++lookup.current }); return; }
    send(body, acks);
  }

  const banners = [];
  // while the read is on its way again the prices on screen are the last ones read: said in words (UX-1, UX-14); "now
  // show the new list" only once the read is in
  if (changed && refreshing) banners.push(<Banner key="pl" tone="info" icon="refresh" title="The price list changed." role="alert">Updating prices… The plans below still show the old list until the new one loads. Nothing was saved.</Banner>);
  else if (changed) banners.push(<Banner key="pl" tone="info" icon="info" title="The price list changed." role="alert">Review the new prices before saving. The plans below now show the new list.</Banner>);
  else if (refreshing) banners.push(<Banner key="up" icon="refresh" title="Updating prices…">The prices below are from the last read until the new one loads.</Banner>);
  if (info.readOnlyReason === "no_permission") banners.push(<Banner key="ro" icon="lock" title="You can view this plan but not change it.">Changing a plan needs billing permission. A Zella Voice owner can give you billing permission or set the plan.</Banner>);
  if (info.readOnlyReason === "stripe_managed") {
    banners.push(<Banner key="ro" icon="lock" title="You can view this plan but not change it here."
      action={billingHref ? <Button variant="outline" asChild><a href={billingHref}>Open the Billing tab</a></Button> : null}>This business pays through Stripe. Change its plan from the business's Billing tab.</Banner>);
  }
  if (info.readOnlyReason === "checkout_in_progress") banners.push(<Banner key="ro" icon="lock" title="You can view this plan but not change it yet.">A Stripe payment for this business is still in progress. Reload once it finishes or expires.</Banner>);
  if (info.readOnlyReason === "unverified") banners.push(<Banner key="ro" icon="lock" title="You can view this plan but not change it yet.">How this business pays couldn't be checked, so the plan can't be changed here. Reload to try again.</Banner>);
  // a Custom request waiting while another plan is chosen stays in view, with no cost in it (CodeRabbit on #227)
  const waitingNote = pendingNotice(info, tier, readOnly);
  if (waitingNote) {
    banners.push(<Banner key="cr" tone="info" icon="schedule" title={waitingNote.title}
      action={!readOnly ? <Button type="button" variant="outline" disabled={busy} onClick={() => pick(requestChoice(info) ?? { tier: "custom" })}>View the request</Button> : null}>{waitingNote.text}</Banner>);
  }
  const addonsNote = info.plan && tier && tier !== info.plan.tier && !readOnly;
  const close = () => { lookup.current++; setDialog(null); };
  const cancelled = () => { close(); setSaid({ kind: "refused", text: "Not saved. Your choices are still on the page." }); };

  return (
    <div className="ps">
      <div className="ps-layout">
        <div className="ps-col">
          {banners}
          <PlanCards options={info.options} tier={tier} interval={interval} phase="ready" disabled={readOnly || busy} changedAt={refreshing ? "" : changedAt}
            onTier={(t) => pick({ tier: t })} onInterval={(i) => pick({ interval: i })} />
          {addonsNote && (
            <Banner tone="caution" icon="warning" title={`Changing from ${tierLabel(info.plan.tier)} to ${tierLabel(tier)} can change the add-ons this business has.`}>
              The {nextLabel} step shows what is kept, removed or now included before anything changes there.
            </Banner>
          )}
          {isCustom && (
            <CustomForm businessName={businessName} form={form} setForm={(f) => { setSaid(null); setForm(f); }} interval={interval} options={info.options} status={status}
              editing={editingNow} readOnly={!formEditable || busy} canChange={!readOnly} onChange={() => setEditing(true)} errors={showErrors ? customFormErrors(form) : []}
              below={below} belowText={belowMinimumText({ check, current, eligibility: info.options.custom.eligibility, size: sizeOf(form) })} actuals={info.actuals} reasonRef={reasonRef} reasonError={reasonError} />
          )}
          <PlanOptions businessId={businessId} tier={tier} interval={interval} trial={trial} onTrial={(on) => pick({ trial: on })} languages={languages} onLanguages={(l) => pick({ languages: l })}
            canTrial={info.canTrial} readOnly={readOnly} saving={busy} settings={info.settings} canEditDiscount={info.canEdit} onPricing={setPricing} readAt={info} />
        </div>
        <PlanSummary phase="ready" s={s} margin={margin} costsVisible={info.costsVisible} plan={info.plan} versions={info.versions} dirty={dirty}
          custom={isCustom && !info.plan ? { status: editingNow ? "draft" : status.status, sent: status.requestedAt ? sentWhen(status.requestedAt) : "" } : null}
          action={action} busy={busy} onAction={onAction} said={said} onReload={onReload} justSaved={justSaved} />
      </div>
      <PhoneBar bar={bar} action={action} busy={busy} onAction={onAction} said={said} onReload={onReload} />

      {dialog?.type === "replace" && (
        <ReplaceDialog sent={sentWhen(dialog.sent)} checking={Boolean(dialog.checking)} busy={busy}
          onKeep={() => { close(); setSaid({ kind: "refused", text: "Kept the waiting request. Nothing was sent." }); }}
          onReplace={() => !dialog.checking && last.current && send(last.current.payload, saveAcknowledgements({ below, reason: form.below, warnings: last.current.acks, replaceId: dialog.id }))} />
      )}
      {dialog?.type === "withdraw" && (
        <WithdrawDialog plan={tierLabel(dialog.payload.tier)} sent={sentWhen(dialog.sent)} checking={Boolean(dialog.checking)} busy={busy}
          onKeep={() => { close(); setSaid({ kind: "refused", text: "Kept the waiting request. Nothing was saved." }); }}
          onSave={() => !dialog.checking && send(dialog.payload, saveAcknowledgements({ warnings: dialog.acks, replaceId: dialog.id }))} />
      )}
      {dialog?.type === "mfa" && (
        <MfaDialog onCancel={cancelled} onVerified={async () => { setDialog(null); if (last.current) await send(last.current.payload, last.current.acks); }} />
      )}
      {dialog?.type === "warning" && (
        <WarningDialog key={dialog.code} code={dialog.code} busy={busy} onCancel={cancelled}
          onSend={(reason) => last.current && send(last.current.payload, { ...last.current.acks, [dialog.code]: reason })} />
      )}
    </div>
  );
}
