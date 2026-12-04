// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { SheetGrip } from "../navigation/SheetGrip";
import { trapTab } from "../useDialogFocus";
import { useEffect, useRef } from "react";

// Asked before leaving a step that has unsaved changes. Focus stays inside; Escape means stay.
export function UnsavedDialog({ stepLabel, closing, onSave, onDiscard, onStay }) {
  const box = useRef(null);
  useEffect(() => {
    const before = document.activeElement;
    box.current?.querySelector("button")?.focus();
    const onKey = (event) => {
      if (event.key === "Escape") { event.preventDefault(); onStay(); return; }
      if (event.key !== "Tab") return;
      trapTab(event, box.current, [...box.current.querySelectorAll("button")]);
    };
    document.addEventListener("keydown", onKey);
    return () => { document.removeEventListener("keydown", onKey); before?.focus?.(); };
  }, [onStay]);
  return (
    <div className="owner-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && onStay()}>
      <div className="owner-modal wiz-unsaved-dialog" role="dialog" aria-modal="true" aria-labelledby="wiz-unsaved-title" aria-describedby="wiz-unsaved-body" ref={box}>
        <SheetGrip />
        <h3 id="wiz-unsaved-title">Save changes to {stepLabel}?</h3>
        <p id="wiz-unsaved-body">You changed this step but haven't saved it. {closing ? "Closing" : "Moving to another step"} without saving loses those changes.</p>
        <div className="owner-modal-actions">
          <button type="button" className="owner-primary-button" onClick={onSave}>Save changes</button>
          <button type="button" className="owner-secondary-button" onClick={onDiscard}>Discard changes</button>
          <button type="button" className="owner-secondary-button" onClick={onStay}>Stay on this step</button>
        </div>
      </div>
    </div>
  );
}
