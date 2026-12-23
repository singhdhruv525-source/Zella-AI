// The one confirm of the admin, on the Popup (owner decision MA3): a header band (calm, a context tint, or danger),
// what happens, the page's own content, an optional reason (kept in the audit log), an optional typed word shown as
// letter tiles, and a footer with Cancel on the left and the one action on the right. It replaces GuardDialog,
// ReasonDialog, IncidentDialog, ActionDialog and the admin's settings Confirm (ARC-7). The presets at the bottom keep
// each one's rules exactly as they were (what is required, when the button waits, what an error says, whether it
// closes): only the look changed (NN-6). The server checks the reason and the word again.
import { useEffect, useId, useRef, useState } from "react";
import { CloseButton, Popup, FootNote, Saving } from "./Popup";
import { Alert, Field, IconRow, IconRows, Tag, TypedConfirm, What } from "./PopupParts";
import { reasonMax, reasonShort, typedState } from "./popupLogic.js";
import { needsFreshCode } from "../adminAccess";
import { verifyMfaCode } from "../mfa";
import { friendlyError, guardErrorText } from "../admin/adminOps";
import { failureNote } from "../copy/secondPerson";

const plainError = (e) => e?.message ?? String(e);

//   reason: null, or { label, hint, placeholder, min, max, rows (1 is a one line box), required, tooShort }
//   check: "disable" (the action waits until everything is filled in) or "message" (it says what is missing)
//   dirty: the page's own fields inside the confirm hold unsaved input (with the reason and the word, it opens the
//     unsaved guard on Escape, Close and Cancel). The page's own fields wait while it saves and come back on a failure.
//   onConfirm({ reason, word }) does the change. Its answer then decides: `after(result)` may return
//     { stay: true, message } to stay open (showing the message when there is one), or { done: true } when the page
//     closes the pop-up itself; anything else closes it (UX-2: only after the server confirmed).
export function ConfirmPopup({
  title, icon = "task_alt", tint, danger = false, eyebrow = null, sub = null, size = "dialog", what = null, children = null,
  reason = null, word = "", wordVerb = "confirm", caseless = false, wordMessage = null, check = "disable", mfa = false, ready = true,
  confirmLabel = "Confirm", cancelLabel = "Cancel", busyLabel = "Working", errorText = plainError, errorTitle = null, after = null, dirty = false,
  onConfirm, onClose,
}) {
  const formId = useId();
  const [text, setText] = useState("");
  const [typed, setTyped] = useState("");
  const [code, setCode] = useState(null);   // null until the server asks for a new authenticator code
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  // errorTitle (optional): the alert's title for an error; every caller without it keeps "Not done"
  const [errTitle, setErrTitle] = useState("Not done");
  const codeRef = useRef(null);
  const askingCode = code !== null;
  // when the server asks for a code, focus moves to the new field (once it is enabled again)
  useEffect(() => { if (askingCode && !busy) codeRef.current?.focus(); }, [askingCode, busy]);
  const short = reasonShort(text, reason);
  const wordOk = typedState(typed, word, { caseless }) === "match";
  const codeOk = code === null || code.length === 6;
  const filled = !short && wordOk && codeOk && ready;
  const isDanger = danger || tint === "danger";

  async function go() {
    if (busy) return;
    if (check === "message") {
      if (short) return setError(reason.tooShort ?? "Give a short reason (it goes in the audit log).");
      if (!wordOk) return setError(wordMessage ?? `Type ${word} to confirm.`);
    }
    if (!filled) return;
    setBusy(true); setError("");
    try {
      if (code !== null) await verifyMfaCode(code);
      const result = await onConfirm({ reason: text.trim(), word: typed.trim() });
      const next = after ? after(result) : null;
      if (next?.stay) { setError(next.message ?? ""); setBusy(false); return; }
      if (next?.done) { setBusy(false); return; }
      onClose();
    } catch (e) {
      if (mfa && needsFreshCode(e)) { setCode(""); setErrTitle("Not done"); setError("For this change, enter a new code from your authenticator app."); }
      else { setErrTitle(errorTitle?.(e) ?? "Not done"); setError(errorText(e)); }
      setBusy(false);
    }
  }

  const area = reason && (reason.rows ?? 3) > 1;
  return (
    <Popup size={size} tint={isDanger ? "danger" : tint ?? "calm"} danger={isDanger} icon={icon} eyebrow={eyebrow} title={title} sub={sub}
      busy={busy} dirty={Boolean(dirty || text.trim() || typed.trim())} onClose={onClose}
      footer={<>
        <CloseButton disabled={busy}>{cancelLabel}</CloseButton>
        <span className="zp-sp" />
        {check === "disable" && !busy && !filled && <FootNote>{short ? "Add a reason to continue." : !wordOk ? `Type ${word} to continue.` : !codeOk ? "Enter the 6 digit code." : ""}</FootNote>}
        <button type="submit" form={formId} className={isDanger ? "zp-btn danger" : "zp-btn"} disabled={busy || (check === "disable" && !filled)}>
          {busy ? <Saving>{busyLabel}</Saving> : confirmLabel}
        </button>
      </>}>
      <form id={formId} className="zp-fg" onSubmit={(e) => { e.preventDefault(); go(); }}>
        {what && <What items={what} danger={isDanger} />}
        {children && <fieldset className="zp-fields" disabled={busy}>{children}</fieldset>}
        {word && <TypedConfirm word={word} value={typed} onChange={setTyped} verb={wordVerb} caseless={caseless} disabled={busy} />}
        {reason && (
          <Field label={reason.label ?? "Reason"} icon="chat" hint={reason.hint === undefined ? "Kept in the audit log." : reason.hint}>
            {area
              ? <textarea rows={reason.rows ?? 3} value={text} maxLength={reasonMax(reason)} onChange={(e) => setText(e.target.value)} placeholder={reason.placeholder ?? ""} disabled={busy} />
              : <input value={text} maxLength={reasonMax(reason)} onChange={(e) => setText(e.target.value)} placeholder={reason.placeholder ?? ""} disabled={busy} />}
          </Field>
        )}
        {code !== null && (
          <Field label="Authenticator code" icon="lock">
            <input ref={codeRef} value={code} inputMode="numeric" autoComplete="one-time-code" maxLength={6} disabled={busy} onChange={(e) => setCode(e.target.value.replace(/\D/g, ""))} />
          </Field>
        )}
        {error && <Alert tone="d" title={errTitle}>{error}</Alert>}
      </form>
    </Popup>
  );
}

// ---- presets: each keeps the rules of the dialog it replaced ----

// A guarded change (owner decisions R1, R2, D2): a reason unless it is optional, the word to type (any case), a new
// authenticator code when the server asks for one, then the same change once more. The action waits until it is filled in.
// A failure says "Nothing was changed" only when the server refused it: a 4xx (failureNote) or one of its own codes,
// whatever the status; a server code that itself confirms nothing was written (NO_CHANGE) gets no note (guardErrorText);
// only an answer without a known code says it couldn't confirm. A caller that already knows what
// happened (part of a change went through) throws an error with `handled: true`, and its words are shown as they are.
export function GuardConfirm({ tone = "", reasonLabel = "Reason", reasonRequired = true, word = "", ...rest }) {
  return (
    <ConfirmPopup {...rest} danger={tone === "danger"} word={word} caseless mfa
      reason={{ label: reasonRequired ? reasonLabel : `${reasonLabel} (optional)`, required: reasonRequired, min: 3, max: 300, rows: 3 }}
      errorText={(e) => guardErrorText(e, failureNote)} />
  );
}

// A change that needs a reason (the server requires it and keeps it in the audit log); the action says what is missing.
export function ReasonConfirm({ onConfirm, ...rest }) {
  return (
    <ConfirmPopup {...rest} check="message" errorText={friendlyError}
      reason={{ label: "Reason", min: 3, max: 300, rows: 1, placeholder: "Why you're doing this", tooShort: "Give a short reason (it goes in the audit log)." }}
      onConfirm={({ reason }) => onConfirm(reason)} />
  );
}

// The incident panel's questions (OPS-11). With `field`, text of at least field.min characters goes to onConfirm. Its
// answer may be a string: then the pop-up stays open, showing that message when it isn't empty.
export function IncidentConfirm({ field = null, onConfirm, ...rest }) {
  return (
    <ConfirmPopup {...rest} check="message" busyLabel="Working"
      reason={field ? { label: field.label, hint: null, required: true, min: field.min ?? 1, max: field.max ?? 500, rows: 3, placeholder: field.placeholder, tooShort: field.tooShort ?? "Write a little more." } : null}
      onConfirm={({ reason }) => onConfirm(reason)} after={(keep) => (typeof keep === "string" ? { stay: true, message: keep } : null)} />
  );
}

// One support action on a business's page: what will happen, an optional reason with its length rule, and the action.
// onRun(reason) does it and onDone(result) is told; the page closes the pop-up.
export function ActionConfirm({ body = null, button, reason = null, onRun, onDone, children, ...rest }) {
  return (
    <ConfirmPopup {...rest} confirmLabel={button} cancelLabel="Go back"
      what={body ? [[rest.danger ? "warning" : "info", body]] : null}
      reason={reason ? { label: reason.label ?? "Reason", hint: `At least ${reason.min ?? 0} characters. Kept in the audit log.`, required: true, min: reason.min ?? 0, max: reason.max ?? 300, rows: 3 } : null}
      errorText={(err) => (/Unknown action/i.test(err?.message ?? "") ? "Nothing was changed. This action isn't switched on yet. Ask the Zella Voice team." : friendlyError(err))}
      onConfirm={({ reason: text }) => onRun(text)} after={(result) => { onDone?.(result); return { done: true }; }}>
      {children}
    </ConfirmPopup>
  );
}

// Asked before leaving a wizard step with unsaved changes (it was wizard/UnsavedDialog.jsx): save, discard or stay.
// Save takes focus first; Escape and the scrim mean stay; focus stays inside and goes back where it was.
export function UnsavedConfirm({ stepLabel, closing, problem, onSave, onDiscard, onStay }) {
  return (
    <Popup size="dialog" tint="calm" icon="edit_note" role="alertdialog" closeButton={false} title={`Save changes to ${stepLabel}?`}
      eyebrow={<Tag tone="w">Not saved</Tag>} onClose={onStay}
      footer={<>
        <button type="button" className="zp-btn ghost" onClick={onStay}>Stay on this step</button>
        <button type="button" className="zp-btn quiet" onClick={onDiscard}>Discard changes</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn" data-autofocus onClick={onSave}>Save changes</button>
      </>}>
      <p className="zp-p">You changed this step but haven&apos;t saved it. {closing ? "Closing" : "Moving to another step"} without saving loses those changes.</p>
      <IconRows><IconRow icon="edit_note" label="Step" value={stepLabel} right={<Tag tone="c">Changed</Tag>} /></IconRows>
      {/* why Save changes couldn't save: the step's own check (CreateBusinessWizard.jsx saveAndLeave) */}
      {problem && <p className="zp-p" role="alert">{problem}</p>}
    </Popup>
  );
}
