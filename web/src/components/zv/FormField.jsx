import { Children, cloneElement, isValidElement } from "react";
import { Label } from "@/components/ui/label";
import { joinIds } from "./states.js";

// A labelled control with a hint and an error that is announced and tied to the control (UX-18).
export function FormField({ id, label, error, hint, children }) {
  const hintId = hint ? `${id}-hint` : undefined;
  const errorId = `${id}-error`;
  const control = Children.only(children);
  // keeps whatever the control already pointed at (CodeAnt on pull request 800)
  const describedBy = joinIds(isValidElement(control) ? control.props["aria-describedby"] : undefined, hintId, error ? errorId : undefined);
  return (
    <div className="zv tw:flex tw:flex-col tw:gap-1.5">
      <Label htmlFor={id} className="tw:text-sm tw:font-medium tw:text-foreground">{label}</Label>
      {isValidElement(control)
        ? cloneElement(control, { id, "aria-describedby": describedBy, "aria-invalid": error ? true : undefined })
        : control}
      {hint ? <p id={hintId} className="tw:m-0 tw:text-xs tw:text-muted-foreground">{hint}</p> : null}
      <p id={errorId} aria-live="polite" className="tw:m-0 tw:min-h-0 tw:text-xs tw:text-destructive">{error ?? ""}</p>
    </div>
  );
}
