// The step's dialogs, on the one pop-up of the admin (ui/Popup, UX-15): replacing a waiting Custom request (an alert
// dialog, never a silent withdraw), the second sign in check before a save (step up), and a reason for a warning the
// server asked about. Escape closes only the dialog; focus goes back to the button that opened it.
import { useState } from "react";
import { Popup, Saving } from "../ui/Popup";
import { Alert, Field } from "../ui/PopupParts";
import { verifyMfaCode } from "../mfa";
import { WARNING_TEXT } from "./planModel.js";

// checking: the server named a waiting request the page hasn't shown yet; it is read first, and Replace and send waits
export function ReplaceDialog({ sent, checking = false, busy, onKeep, onReplace }) {
  return (
    <Popup size="dialog" tint="calm" icon="swap_horiz" role="alertdialog" title="Replace the waiting request?" busy={busy} scrimCloses={false} onClose={onKeep}
      footer={<>
        <button type="button" className="zp-btn ghost" data-safe disabled={busy} onClick={onKeep}>Keep the waiting request</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn" disabled={busy || checking} onClick={onReplace}>{busy ? <Saving>Sending</Saving> : "Replace and send"}</button>
      </>}>
      {checking ? <p className="zp-p" role="status">Another Custom request is now waiting. Checking which one before anything is sent…</p>
        : <p className="zp-p">A Custom request{sent ? ` sent on ${sent}` : ""} is waiting for approval. Sending this one withdraws it. The approver sees only the new request, and both are kept in the record.</p>}
    </Popup>
  );
}

// saving Core, Nova or Apex withdraws the Custom request that is waiting (the server does it, audited): asked first.
// It names the request it withdraws (when it was sent) and the plan it saves, both held by the dialog itself; while the
// server's newer request is read (checking), saving waits (CodeRabbit on #227)
export function WithdrawDialog({ plan, sent = "", checking = false, busy, onKeep, onSave }) {
  return (
    <Popup size="dialog" tint="calm" icon="swap_horiz" role="alertdialog" title="Withdraw the waiting Custom request?" busy={busy} scrimCloses={false} onClose={onKeep}
      footer={<>
        <button type="button" className="zp-btn ghost" data-safe disabled={busy} onClick={onKeep}>Keep the waiting request</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn" disabled={busy || checking} onClick={onSave}>{busy ? <Saving /> : `Save ${plan} and withdraw it`}</button>
      </>}>
      {checking ? <p className="zp-p" role="status">Another Custom request is now waiting. Checking which one before anything is saved…</p> : (
        <>
          <p className="zp-p">This withdraws the Custom request waiting for approval. Nothing has been saved yet.</p>
          {sent && <p className="zp-p">The request was sent on {sent}. It stays in the record as withdrawn.</p>}
        </>
      )}
    </Popup>
  );
}

export function MfaDialog({ onCancel, onVerified }) {
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function confirm() {
    if (busy) return;
    setBusy(true); setError("");
    try {
      await verifyMfaCode(code);
      await onVerified();
    } catch (e) {
      setError(e?.message || "That code didn't work. Try the newest one.");
      setBusy(false);
    }
  }
  return (
    <Popup size="dialog" tint="calm" icon="lock" title="Confirm it's you" busy={busy} scrimCloses={false} onClose={onCancel}
      footer={<>
        <button type="button" className="zp-btn ghost" disabled={busy} onClick={onCancel}>Cancel</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn" disabled={busy || !/^\d{6}$/.test(code.replace(/\s/g, ""))} onClick={confirm}>{busy ? <Saving /> : "Confirm and save"}</button>
      </>}>
      <p className="zp-p">Saving a plan needs a second sign-in step. Enter the 6-digit code from your authenticator app. Nothing has been saved yet, and your choices stay on the page.</p>
      <Field label="6-digit code" icon="pin">
        <input className="ps-code" inputMode="numeric" autoComplete="one-time-code" maxLength={7} value={code} disabled={busy}
          onChange={(e) => setCode(e.target.value)} onKeyDown={(e) => { if (e.key === "Enter") confirm(); }} />
      </Field>
      {error && <Alert tone="d" title="Not confirmed" role="alert">{error} Nothing has been saved.</Alert>}
    </Popup>
  );
}

export function WarningDialog({ code, busy, onCancel, onSend }) {
  const [reason, setReason] = useState("");
  const ok = reason.trim().length >= 5;
  return (
    <Popup size="dialog" tint="calm" icon="chat" title="A reason is needed" busy={busy} scrimCloses={false} onClose={onCancel}
      footer={<>
        <button type="button" className="zp-btn ghost" disabled={busy} onClick={onCancel}>Cancel</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn" disabled={busy || !ok} onClick={() => onSend(reason.trim())}>{busy ? <Saving /> : "Save with this reason"}</button>
      </>}>
      <p className="zp-p">{WARNING_TEXT[code] ?? "This plan has a warning."} It can be saved only with a written reason, kept in the audit record. Nothing has been saved yet.</p>
      <Field label="Reason" icon="chat" hint="5 to 500 characters.">
        <textarea rows={3} maxLength={500} value={reason} disabled={busy} onChange={(e) => setReason(e.target.value)} />
      </Field>
    </Popup>
  );
}
