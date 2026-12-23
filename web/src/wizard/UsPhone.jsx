// Create a business: a phone as one plain US box from the kit (approved mock-ups for steps 1 and 2, 14 Dec 2026; BIZ-8).
// The value is "+15555550140" when good, "?typed" when it needs fixing, "" when empty (wizard/usPhone.js). The error
// shows once the admin leaves the box or presses continue, tied to the box (UX-18). The database checks it too.
import { useEffect, useId, useRef, useState } from "react";
import { Input } from "@/components/ui/input";
import { usPhoneProblem, usPhoneText, usPhoneValue } from "./usPhone.js";

// keepSaved: the number shown when the box opens (or is replaced from outside) is kept, without an error, while it isn't
// changed: the save keeps a number saved before the US rule (step 1's business phone, the owner phone)
export function UsPhone({ label, placeholder, value, onChange, showErrors, disabled, keepSaved = false }) {
  const errorId = `wiz-phone-error-${useId()}`;
  const [text, setText] = useState(() => usPhoneText(value));
  const [touched, setTouched] = useState(false);
  const last = useRef(value ?? "");
  const kept = useRef(keepSaved ? value ?? "" : "");
  // a value replaced from outside (the saved business after a reload) is shown; the admin's own typing is not undone
  useEffect(() => {
    if ((value ?? "") === last.current) return;
    last.current = value ?? "";
    if (keepSaved) kept.current = value ?? "";
    setText(usPhoneText(value));
  }, [value, keepSaved]);
  const problem = touched || showErrors ? usPhoneProblem(text, kept.current) : "";
  return (
    <div className="tw:flex tw:flex-col tw:gap-1">
      <Input aria-label={label} type="tel" inputMode="tel" autoComplete="tel-national" value={text} placeholder={placeholder} disabled={disabled}
        aria-invalid={Boolean(problem)} aria-describedby={problem ? errorId : undefined}
        onChange={(e) => { const out = usPhoneValue(e.target.value, kept.current); last.current = out; setText(e.target.value); onChange(out); }} onBlur={() => setTouched(true)} />
      {problem && <p id={errorId} role="alert" className="tw:m-0 tw:text-sm tw:text-destructive">{problem}</p>}
    </div>
  );
}
