import { Icon } from "../BusinessUI";
import "./chipSelect.css";

// A choice drawn as a chip (owner, 12 Dec 2026: "looking too plain these dropdowns"): a small label, then a pill with
// a lead mark (an icon, initials or a dot), the chosen value and a chevron. The real <select> sits over the pill,
// invisible, so the keyboard, screen readers and the phone's own picker work exactly as a select does.
// options: [[value, text]]; lead: what goes before the value; tone: danger, warning, success or info colours the lead.
// A chosen value that is no longer an option (a removed staff member) stays chosen and reads `missing`, so the chip
// never shows another option's name while the page still filters by the old one (UX-1).
export function ChipSelect({ label, value, options, onChange, disabled, lead, tone = "", missing = "No longer available" }) {
  const known = options.some(([v]) => v === value);
  const list = known ? options : [[value, missing], ...options];
  const text = list.find(([v]) => v === value)?.[1] ?? "";
  return (
    <label className={`zv-chip-select${tone ? ` tone-${tone}` : ""}${disabled ? " disabled" : ""}`}>
      <span className="zv-chip-label">{label}</span>
      <span className="zv-chip-face" aria-hidden="true">
        {lead && <span className="zv-chip-lead">{lead}</span>}
        <span className="zv-chip-text">{text}</span>
        <Icon name="expand_more" size="sm" />
      </span>
      <select aria-label={label} value={value} disabled={disabled} onChange={(e) => onChange(e.target.value)}>
        {list.map(([v, t]) => <option key={v} value={v}>{t}</option>)}
      </select>
    </label>
  );
}
