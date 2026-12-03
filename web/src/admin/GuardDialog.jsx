import { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { SheetGrip } from "../navigation/SheetGrip";
import { Icon } from "../BusinessUI";
import { useDialogFocus } from "../useDialogFocus";
import { needsFreshCode } from "../adminAccess";
import { verifyMfaCode } from "../mfa";
import { friendlyError } from "./adminOps";
import { failureNote } from "../copy/secondPerson";

// One dialog for a guarded change (owner decisions R1, R2, D2): a typed reason (kept in the audit log), and, when
// `word` is set, the word to type to confirm (OFF to switch off, ON to approve switching on). The server checks both
// again. If the server asks for a new authenticator code first, the dialog asks for it and tries the same change once
// more. onConfirm({ reason, word }) does the change; the dialog closes only after the server confirms it (UX-2).
// A failure says "Nothing was changed" only when the server refused it; a caller that already knows what happened
// (part of a change went through) throws an error with `handled: true`, and its words are shown as they are.
export default function GuardDialog({ title, icon = "shield", tone = "", children, reasonLabel = "Reason (kept in the audit log)", reasonRequired = true,
  word = "", confirmLabel = "Confirm", onConfirm, onClose }) {
  const [reason, setReason] = useState("");
  const [typed, setTyped] = useState("");
  const [code, setCode] = useState(null);   // null until the server asks for a new code
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const dialogRef = useDialogFocus(onClose, busy);
  const codeRef = useRef(null);
  const askingCode = code !== null;
  // when the server asks for a code, focus moves to the new field (once it is enabled again)
  useEffect(() => { if (askingCode && !busy) codeRef.current?.focus(); }, [askingCode, busy]);
  const ready = (!reasonRequired || reason.trim().length >= 3) && (!word || typed.trim().toUpperCase() === word) && (code === null || code.length === 6);

  async function go() {
    if (!ready || busy) return;
    setBusy(true); setError("");
    try {
      if (code !== null) await verifyMfaCode(code);
      await onConfirm({ reason: reason.trim(), word: typed.trim() });
      onClose();
    } catch (e) {
      if (needsFreshCode(e)) { setCode(""); setError("For this change, enter a new code from your authenticator app."); }
      else setError(e?.handled ? e.message : `${friendlyError(e)} ${failureNote(e)}`);
      setBusy(false);
    }
  }

  return createPortal(
    <div className="owner-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
      <div ref={dialogRef} tabIndex={-1} className={`bd-confirm owner-modal ${tone}`} role="dialog" aria-modal="true" aria-label={title}>
        <SheetGrip />
        <div className="ao-dialog-head">
          <span className="ao-dialog-icon"><Icon name={icon} /></span>
          <h3>{title}</h3>
        </div>
        <div className="ao-dialog-body">{children}</div>
        <form className="sp-guard-form" onSubmit={(e) => { e.preventDefault(); go(); }}>
          <label className="owner-field ao-reason">
            <span>{reasonLabel}{reasonRequired ? "" : " (optional)"}</span>
            <textarea rows={3} value={reason} maxLength={300} onChange={(e) => setReason(e.target.value)} autoFocus disabled={busy} />
          </label>
          {word && (
            <label className="owner-field sp-guard-word">
              <span>Type {word} to confirm</span>
              <input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" spellCheck={false} disabled={busy} />
            </label>
          )}
          {code !== null && (
            <label className="owner-field sp-guard-word">
              <span>Authenticator code</span>
              <input ref={codeRef} value={code} inputMode="numeric" autoComplete="one-time-code" maxLength={6} disabled={busy}
                onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))} />
            </label>
          )}
          {error && <div className="owner-form-error" role="alert">{error}</div>}
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Cancel</button>
            <button type="submit" className="owner-primary-button" disabled={busy || !ready}>{busy ? "Working…" : confirmLabel}</button>
          </div>
        </form>
      </div>
    </div>,
    document.body,
  );
}
