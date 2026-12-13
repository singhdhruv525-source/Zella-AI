// Change plan by phone (owner decisions, 13 Dec 2026): the owner calls Zella Voice and an admin with billing.manage
// changes the plan in three steps. 1. Verify the caller: the full name on file, then a 6-digit code to the owner's email
// or phone on file (shown masked), read back; 10 minutes, 3 tries. 2. Choose the plan: Core, Nova or Apex from the
// price list (Custom is quoted, never offered). 3. Send the payment link: it opens the owner's own signed-in page, where
// the owner sees the payment provider's amount and presses Pay; a smaller plan needs no payment and is scheduled.
// Every rule is the database's (sql/zella_owner_plan_change.sql); the code is never shown here, only typed in. Built on
// the admin's own Popup (the shadcn kit named in the brief is not on main).
// Also exports PlanChangeWaiting: Billing's "Plan change waiting for payment" card, with Send link again and Cancel
// change while the change waits for the owner, and "the payment is being taken" after.
import { useCallback, useEffect, useState } from "react";
import { supabase } from "../supabase";
import { Icon } from "../BusinessUI";
import { CloseButton, FootNote, Popup, Saving } from "../ui/Popup";
import { Alert, CheckRow, Field, IconRow, IconRows, Tag, What } from "../ui/PopupParts";
import { ConfirmPopup } from "../ui/ConfirmPopup";
import { NO_SUBSCRIPTION, codeResultWords, deliveryWords, refusedWords, tierName, validCode, waitingView } from "../lib/planChange.js";
import { usdCents } from "../lib/extraLines.js";

async function call(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw new Error(refusedWords(error));
  return data;
}
const STEPS = [{ label: "Verify the caller", icon: "verified_user" }, { label: "Choose the plan", icon: "workspace_premium" }, { label: "Send the payment link", icon: "send" }];

// closing after a code went out: the code can't be taken back, so the guard never says "Nothing was sent"
const SENT_GUARD = { title: "Close the plan change?", text: "A code was already sent to the owner. Closing doesn't take it back, and nothing else changes.", leave: "Close" };

export default function PlanChangeDialog({ businessId, businessName = "", onClose, onDone }) {
  const [step, setStep] = useState(0);
  const [caller, setCaller] = useState(null);
  const [loadError, setLoadError] = useState("");
  const [owner, setOwner] = useState(null);
  const [named, setNamed] = useState(false);
  const [sent, setSent] = useState(null);       // { verification_id, channel, destination, delivery }
  const [code, setCode] = useState("");
  const [check, setCheck] = useState(null);     // the last check's result
  const [plans, setPlans] = useState(null);
  const [plansError, setPlansError] = useState(false);
  const [currentTier, setCurrentTier] = useState("");
  // the subscription's own billing interval: a tier change keeps it, so the options are priced for it
  const [billing, setBilling] = useState("monthly");
  const [tier, setTier] = useState("");
  const [started, setStarted] = useState(null); // the phone start's answer
  const [waiting, setWaiting] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [note, setNote] = useState("");

  useEffect(() => {
    let live = true;
    call("zella_admin_plan_change_caller", { p_business_id: businessId }).then((c) => {
      if (!live) return;
      // a code already sent belongs to one owner: show that owner, whom the check and the start act for
      setCaller(c); setOwner(c?.owners?.find((o) => o.user_id === c?.verification?.owner_user_id) ?? c?.owners?.[0] ?? null);
      if (c?.verification?.status === "sent") setSent({ verification_id: c.verification.id, channel: c.verification.channel, destination: c.verification.destination });
    }, (e) => live && setLoadError(e.message));
    // the plans and prices from the price list, as the plan step's own read prices them (never typed)
    readPlans(() => live);
    return () => { live = false; };
  }, [businessId]);
  // a failed read is said as failed with Try again, never as an empty plan list
  function readPlans(isLive = () => true) {
    setPlans(null); setPlansError(false);
    supabase.rpc("zella_admin_plan_get", { p_business_id: businessId }).then(({ data, error }) => {
      if (!isLive()) return;
      if (error) { setPlansError(true); setPlans([]); setCurrentTier(""); return; }
      setPlans(data?.options?.plans ?? []); setCurrentTier(data?.plan?.tier ?? "");
      setBilling(data?.plan?.billing_interval === "yearly" ? "yearly" : "monthly");
    });
  }

  const run = async (fn) => { setBusy(true); setError(""); try { return await fn(); } catch (e) { setError(e.message); return null; } finally { setBusy(false); } };

  const sendCode = (channel) => run(async () => {
    const r = await call("zella_admin_plan_change_code_send", { p_business_id: businessId, p_owner: owner.user_id, p_channel: channel, p_name_confirmed: named });
    setSent(r); setCheck(null); setCode(""); setNote(deliveryWords(r.delivery, r.channel));
  });
  const checkCode = () => run(async () => {
    const r = await call("zella_admin_plan_change_code_check", { p_verification_id: sent.verification_id, p_code: code.trim() });
    setCheck(r); setCode("");
    if (r.result === "verified") { setNote(""); setStep(1); }
  });
  const start = () => run(async () => {
    const r = await call("zella_admin_phone_plan_change_start", { p_verification_id: sent.verification_id, p_tier: tier });
    setStarted(r); setStep(2);
  });
  const refresh = useCallback(() => call("zella_admin_plan_change_waiting", { p_business_id: businessId }).then(setWaiting, () => {}), [businessId]);
  useEffect(() => {
    if (step !== 2 || !started || started.dry_run || started.direction !== "up") return undefined;
    refresh();
    const t = setInterval(refresh, 4000);
    return () => clearInterval(t);
  }, [step, started, refresh]);
  const sendLink = () => run(async () => {
    const r = await call("zella_admin_plan_change_send_link", { p_change_id: started.change_id });
    setNote(`Link sent by ${r.by.length ? r.by.join(" and ") : "no channel (the owner has no email or phone on file)"}.`);
    onDone?.(); refresh();
  });

  const options = (plans ?? []).filter((p) => p.tier !== "custom");
  const byPhone = sent?.channel === "text" ? "text" : "email";
  let footer;
  if (step === 0) {
    footer = <><CloseButton />{(error || note) && <FootNote bad={Boolean(error)}>{error || note}</FootNote>}<span className="zp-sp" />
      <button type="button" className="zp-btn" disabled={busy || !sent || !validCode(code)} onClick={checkCode}>{busy ? <Saving>Checking</Saving> : "Check the code"}</button></>;
  } else if (step === 1) {
    footer = <><CloseButton />{error && <FootNote bad>{error}</FootNote>}<span className="zp-sp" />
      <button type="button" className="zp-btn" disabled={busy || !tier || caller?.change_available === false} onClick={start}>{busy ? <Saving>Starting</Saving> : "Continue"}</button></>;
  } else {
    const w = waiting && waitingView(waiting, null);
    footer = <><CloseButton>Close</CloseButton>{(error || note) && <FootNote bad={Boolean(error)}>{error || note}</FootNote>}<span className="zp-sp" />
      {started?.direction === "up" && !started?.dry_run && <button type="button" className="zp-btn" disabled={busy || (w && !w.canSend)} onClick={sendLink}>{busy ? <Saving>Sending</Saving> : (w?.sendLabel ?? "Send payment link")}</button>}</>;
  }

  return (
    <Popup size="dialog" tint="biz" icon="swap_horiz" title="Change plan by phone" sub={businessName || null} steps={STEPS} step={step} busy={busy}
      dirty={step < 2 && Boolean(sent)} guard={sent ? SENT_GUARD : null} onClose={onClose} footer={footer}>
      {loadError && <Alert tone="d" title="The owner's details didn't load">{loadError}</Alert>}
      {step === 0 && caller && (
        <>
          <p className="zp-p">Only the business owner can change the plan.</p>
          {caller.change_available === false && <Alert tone="n" title="No active subscription">{NO_SUBSCRIPTION} Nothing can be started for this business yet.</Alert>}
          {caller.owners.length === 0 && <Alert tone="d" title="No active owner on file">Nothing can be changed by phone until the business has an owner.</Alert>}
          {caller.owners.length > 1 && (
            <Field label="Which owner is calling?">
              <select value={owner?.user_id ?? ""} onChange={(e) => { setOwner(caller.owners.find((o) => o.user_id === e.target.value)); setNamed(false); setSent(null); }}>
                {caller.owners.map((o) => <option key={o.user_id} value={o.user_id}>{o.name ?? "Name not on file"}</option>)}
              </select>
            </Field>
          )}
          {owner && (
            <>
              <b>1. Ask for their full name</b>
              <IconRows><IconRow icon="badge" label="Owner on file" value={owner.name ?? "No name on file"} /></IconRows>
              <CheckRow checked={named} onChange={setNamed} disabled={!owner.name || busy}>The caller said this exact name</CheckRow>
              <b>2. Send them a code</b>
              <div className="zp-row">
                {owner.texts_allowed && <button type="button" className="zp-btn ghost" disabled={!named || busy} onClick={() => sendCode("text")}>Text to {owner.phone_masked}</button>}
                {owner.email_masked && <button type="button" className="zp-btn ghost" disabled={!named || busy} onClick={() => sendCode("email")}>Email to {owner.email_masked}</button>}
              </div>
              {!owner.texts_allowed && <small className="zp-hint">No text: this owner doesn&apos;t allow texts from Zella Voice, or has no mobile number on file.</small>}
              <b>3. Enter the code they read back</b>
              <Field label="Code" hint="6 digits. 3 tries. After that the change stops and the owner is told." error={check && check.result !== "verified" ? codeResultWords(check) : null}>
                <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} disabled={!sent || busy} onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))} aria-label="Code" />
              </Field>
            </>
          )}
        </>
      )}
      {step === 1 && (
        <>
          <p className="zp-p"><Tag tone="ok">Owner verified</Tag> {owner?.name}, by {byPhone} code</p>
          {plansError ? <Alert tone="d" title="The plans didn't load">Nothing was changed. <button type="button" className="zp-btn quiet" onClick={() => readPlans()}>Try again</button></Alert>
            : plans === null ? <Saving>Loading the plans</Saving> : (
            <div className="zp-opts" role="radiogroup" aria-label="New plan">
              {options.map((p) => (
                <label key={p.tier} className="zp-opt">
                  <span className="zp-oi" aria-hidden="true"><Icon name="workspace_premium" /></span>
                  <b>{tierName(p.tier)} {p.tier === currentTier && <Tag>Current</Tag>}</b>
                  <input type="radio" name="plan-tier" value={p.tier} checked={tier === p.tier} disabled={p.tier === currentTier} onChange={() => setTier(p.tier)} />
                  <small>{usdCents(p[billing]?.price_cents)} {billing === "yearly" ? "a year" : "a month"}, {Number(p[billing]?.minutes ?? 0).toLocaleString("en-US")} AI minutes a month</small>
                </label>
              ))}
            </div>
          )}
          <p className="zp-p">Custom is quoted per business, so it isn&apos;t offered here.</p>
          <What items={[["sync", "A bigger plan: the payment provider works out the amount due now, and the plan changes as soon as the owner pays it."],
            ["event", "A smaller plan: it starts at the end of the billing period, with nothing to pay now."]]} />
        </>
      )}
      {step === 2 && started && (
        started.dry_run ? <Alert tone="n" title="Recorded as a test">Payments aren&apos;t switched on yet, so nothing was changed, charged or sent. The verification and the plan chosen are in the activity log.</Alert>
        : started.direction === "down" ? <Alert tone="n" title={`Switching to ${tierName(started.to_tier)}`}>It starts at the end of the billing period. Nothing is due now. The owner is told.</Alert>
        : <PhoneUpgrade waiting={waiting} started={started} byPhone={byPhone} />
      )}
    </Popup>
  );
}

function PhoneUpgrade({ waiting, started, byPhone }) {
  const amount = waiting?.amount_today_minor != null ? usdCents(waiting.amount_today_minor) : null;
  return (
    <>
      <IconRows>
        <IconRow icon="payments" label="Due now" value={amount ?? "Being worked out by the payment provider"} />
        <IconRow icon="workspace_premium" label="Then" value={tierName(started.to_tier)} />
      </IconRows>
      <What items={[["lock", "The link opens the owner's own page. They sign in, see the amount and pay it with their saved card. No card details reach Zella Voice."],
        ["sync", "The plan changes the moment the payment goes through. Until then nothing changes."],
        ["history", `Kept in the activity log: "Owner asked by phone, verified by ${byPhone} code", with your name.`]]} />
    </>
  );
}

// Billing's card while a change is open: Send link again and Cancel change only while it waits for the owner.
export function PlanChangeWaiting({ businessId, zone = null, canManage = false, refreshKey = 0 }) {
  const [w, setW] = useState(undefined);
  const [error, setError] = useState("");
  const [cancel, setCancel] = useState(false);
  const [busy, setBusy] = useState(false);
  const load = useCallback(() => call("zella_admin_plan_change_waiting", { p_business_id: businessId }).then((x) => { setW(x); setError(""); }, (e) => setError(e.message)), [businessId]);
  useEffect(() => { load(); }, [load, refreshKey]);
  if (error) return <div className="bt-err" role="alert"><Icon name="error" /><b>The plan change didn&apos;t load</b><span>{error}</span><button type="button" className="bt-btn ghost sm" onClick={load}>Try again</button></div>;
  const v = w ? waitingView(w, zone) : null;
  if (!v) return null;
  return (
    <div className="bt-calm" role="status">
      <Icon name={v.tone === "warn" ? "hourglass_top" : "info"} />
      <div><b>{v.title}</b><div className="bt-muted">{v.text}</div></div>
      {canManage && v.canSend && <button type="button" className="bt-btn ghost sm" disabled={busy}
        onClick={async () => { setBusy(true); try { await call("zella_admin_plan_change_send_link", { p_change_id: w.change_id }); await load(); } catch (e) { setError(e.message); } finally { setBusy(false); } }}>{v.sendLabel}</button>}
      {canManage && v.canCancel && <button type="button" className="bt-btn ghost sm" disabled={busy} onClick={() => setCancel(true)}>Cancel change</button>}
      {cancel && (
        <ConfirmPopup title="Cancel this plan change?" icon="block" confirmLabel="Cancel change" cancelLabel="Keep it"
          reason={{ label: "Reason", hint: "Kept in the audit log.", min: 5, rows: 2 }}
          onConfirm={async ({ reason }) => { await call("zella_admin_phone_plan_change_cancel", { p_change_id: w.change_id, p_reason: reason }); await load(); }}
          onClose={() => setCancel(false)}>
          Nothing has been sent to the payment provider yet, so nothing is charged. The owner is told.
        </ConfirmPopup>
      )}
    </div>
  );
}

// What Billing shows for a business paying through Stripe (billing managers only, as the Billing tab already decides):
// the open change's card, and "Change plan" that opens the phone dialog. The one thing BillingTab.jsx imports.
export function PlanChangeAction({ businessId, businessName = "", zone = null }) {
  const [open, setOpen] = useState(false);
  const [key, setKey] = useState(0);
  return (
    <>
      <PlanChangeWaiting businessId={businessId} zone={zone} canManage refreshKey={key} />
      <button type="button" className="bt-btn ghost sm" onClick={() => setOpen(true)}>Change plan</button>
      {open && <PlanChangeDialog businessId={businessId} businessName={businessName} onClose={() => { setOpen(false); setKey((n) => n + 1); }} onDone={() => setKey((n) => n + 1)} />}
    </>
  );
}
