// The one pop-up of the admin (owner decision MA3, the approved mock-up of 2 Dec 2026, ARC-7 and UX-15): side
// panels (narrow 480, wide 940 with a live preview column), dialogs (460, or 560 when they list changes) and, below
// 760 px, the phone sheet with a drag strip. One header band in the context's tint, an optional step tracker, a
// scrolling body and a sticky footer. The look only: what a pop-up does stays with the page that opens it (NN-6).
//
// Keyboard (UX-6, UX-17): focus moves to the first field, or to the safe button of a danger dialog (the one marked
// data-safe), or to one marked data-autofocus. Tab stays inside. Escape and the scrim close the top layer only; with
// `dirty` set they open the unsaved guard first; while `busy` they do nothing. Focus goes back to the opener on close.
import { useContext, useEffect, useId, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Icon } from "../BusinessUI";
import { useDialogFocus } from "../useDialogFocus";
import { lockBodyScroll } from "../navigation/bodyScrollLock.js";
import { dragBelongs, escapeAction, initialFocus, keepBrand, popupClass, popupKind, stepStates, stepWord } from "./popupLogic.js";
import { InPopup } from "./popupContext.js";
import "./popup.css";

const FIELDS = 'input:not([disabled]):not([type="hidden"]):not([type="checkbox"]):not([type="radio"]), select:not([disabled]), textarea:not([disabled])';
const pickFocus = (danger) => (box, items) => initialFocus({
  autofocus: box?.querySelector("[data-autofocus]"),
  danger,
  safe: box?.querySelector("[data-safe]:not([disabled])"),
  fields: [...(box?.querySelectorAll(FIELDS) ?? [])],
  buttons: items.filter((el) => !el.classList?.contains("zp-x")),
  box,
});

export function Popup({
  size = "narrow", tint = "biz", icon = "info", eyebrow = null, title, titleTag, sub = null, steps = null, step = 0, onStep = null,
  footer = null, preview = null, busy = false, dirty = false, danger = false, closable = true, closeButton = true, role = "dialog",
  guard = null, scrimCloses = true, dialogKey, onClose, label, describedBy, className = "", bodyClassName = "", children,
}) {
  const titleId = useId();
  const [guardOpen, setGuardOpen] = useState(false);
  const kind = popupKind(size);
  const request = () => {
    const act = escapeAction({ busy, dirty, guard: guardOpen, closable });
    if (act === "close") onClose?.();
    else if (act === "guard") setGuardOpen(true);
  };
  const ctx = { request };
  const ref = useDialogFocus(request, busy, { initial: pickFocus(danger || tint === "danger") });
  useEffect(() => lockBodyScroll(), []);

  // the phone sheet: a drag down on the strip or the header band closes it like Escape (never while saving)
  const drag = useRef(null);
  const [dy, setDy] = useState(0);
  const down = (e) => {
    if (e.button !== undefined && e.button !== 0) return;
    if (!dragBelongs(e.target, e.currentTarget)) return;   // a nested pop-up's drag bubbles here through its portal
    if (!e.target.closest(".zp-grip, .zp-head") || e.target.closest("button, a, input, select, textarea")) return;
    if (typeof window !== "undefined" && window.matchMedia && !window.matchMedia("(max-width: 760px)").matches) return;
    drag.current = { y: e.clientY, id: e.pointerId };
    e.currentTarget.setPointerCapture?.(e.pointerId);
  };
  const move = (e) => { if (drag.current?.id === e.pointerId) setDy(Math.max(0, e.clientY - drag.current.y)); };
  const up = (e) => {
    if (drag.current?.id !== e.pointerId) return;
    const moved = e.clientY - drag.current.y;
    drag.current = null; setDy(0);
    if (moved > 110 && e.type === "pointerup") request();
  };

  const Title = titleTag ?? (kind === "dialog" ? "h3" : "h2");
  const states = steps ? stepStates(steps.length, step) : [];
  const body = <div className={["zp-body", bodyClassName].filter(Boolean).join(" ")}><InPopup.Provider value={ctx}>{children}</InPopup.Provider></div>;
  const box = (
    <div className="zp-layer" onMouseDown={(e) => { if (e.target === e.currentTarget && scrimCloses) request(); }}>
      <section ref={ref} tabIndex={-1} role={role} aria-modal="true" aria-labelledby={label ? undefined : titleId} aria-label={label}
        aria-describedby={describedBy} aria-busy={busy || undefined} data-dialog={dialogKey}
        className={[popupClass({ size, tint }), steps ? "has-steps" : "", className].filter(Boolean).join(" ")}
        style={dy ? { "--zp-drag": `${dy}px` } : undefined}
        onPointerDown={down} onPointerMove={move} onPointerUp={up} onPointerCancel={up}>
        <span className="zp-grip" aria-hidden="true"><i /></span>
        <header className="zp-head">
          <span className="zp-mark" aria-hidden="true"><Icon name={icon} /></span>
          <div className="zp-titles">
            {eyebrow && <div className="zp-eb">{eyebrow}</div>}
            <Title id={titleId} className="zp-title">{keepBrand(title)}</Title>
          </div>
          {closeButton && closable ? (
            <button type="button" className="zp-x" aria-label="Close" title="Close (Esc)" onClick={request} disabled={busy}><Icon name="close" /></button>
          ) : <span />}
          {sub && <div className="zp-sub">{sub}</div>}
        </header>
        {steps && (
          <ol className="zp-track" style={{ "--n": steps.length }} aria-label="Steps">
            {steps.map((s, i) => (
              <li key={s.label}>
                <button type="button" className={`zp-stp ${states[i]}`} aria-current={states[i] === "now" ? "step" : undefined}
                  disabled={!onStep || busy} onClick={() => onStep?.(i)}>
                  <span className="zp-ic"><Icon name={s.icon ?? "radio_button_unchecked"} />{states[i] === "done" && <span className="zp-ok"><Icon name="check" /></span>}</span>
                  <b>{i + 1}. {s.label}</b>
                  <em>{stepWord(states[i])}</em>
                </button>
              </li>
            ))}
          </ol>
        )}
        {preview ? <div className="zp-scroll"><div className="zp-cols">{body}<aside className="zp-prev" aria-label="Preview"><InPopup.Provider value={ctx}>{preview}</InPopup.Provider></aside></div></div> : body}
        {footer && <div className="zp-foot"><InPopup.Provider value={ctx}>{footer}</InPopup.Provider></div>}
      </section>
      {guardOpen && (
        <Popup size="dialog" tint="calm" icon="edit_note" role="alertdialog" closeButton={false} title={guard?.title ?? "Leave without saving?"}
          eyebrow={<span className="zp-tag w">Not saved</span>} onClose={() => setGuardOpen(false)}
          footer={<>
            <button type="button" className="zp-btn quiet" onClick={() => { setGuardOpen(false); onClose?.(); }}>{guard?.leave ?? "Leave without saving"}</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn" data-autofocus onClick={() => setGuardOpen(false)}>Keep editing</button>
          </>}>
          <p className="zp-p">{guard?.text ?? "What you entered here will be lost. Nothing was sent."}</p>
          {guard?.rows}
        </Popup>
      )}
    </div>
  );
  return typeof document === "undefined" ? box : createPortal(box, document.body);
}

// The footer's middle: a status line between the buttons (red when something needs fixing), read out when it changes.
export function FootNote({ bad = false, children }) {
  return <span className={bad ? "zp-why bad" : "zp-why"} aria-live="polite">{children}</span>;
}

// Saving: a spinner and the verb with an ellipsis; every button waits.
export function Saving({ children = "Saving" }) {
  return <><span className="zp-spin" aria-hidden="true" />{children}…</>;
}

// A button that closes its pop-up the way Escape does: the unsaved guard first when there is unsaved input.
export function CloseButton({ className = "zp-btn ghost", disabled = false, children = "Cancel" }) {
  const ctx = useContext(InPopup);
  return <button type="button" className={className} data-safe disabled={disabled} onClick={() => ctx?.request?.()}>{children}</button>;
}
