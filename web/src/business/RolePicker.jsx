// One role picker for both role pop-ups (#697 Change role, R8 Invite a staff member; UX-15): a fieldset with a legend
// and one radio row per role, each with its one line, so the admin sees what they are giving (UX-9, SEC-18). The roles
// and lines come from the one list (copy/labels.js MEMBER_ROLES, BRD-4). Native radios with one name: Tab stops once,
// the arrow keys move the choice. Each row is at least 44px (UX-19). The server decides which roles are allowed.
import { MEMBER_ROLES } from "../copy/labels";

// choices: the role values to offer (for example business/people.js roleChoices); value: the chosen one or ""
export default function RolePicker({ legend = "New role", name = "role", choices, value, onChange, disabled = false }) {
  const offered = MEMBER_ROLES.filter((r) => choices.includes(r.value));
  return (
    <fieldset className="bd-role-picker" disabled={disabled}>
      <legend>{legend}</legend>
      {offered.map((r) => (
        <label key={r.value} className="bd-role-row">
          <input type="radio" name={name} value={r.value} checked={value === r.value} onChange={() => onChange(r.value)} />
          <span className="bd-role-text">
            <span className="bd-role-name">{r.label}</span>
            <span className="bd-role-line">{r.line}</span>
          </span>
        </label>
      ))}
    </fieldset>
  );
}
