// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { EmailField, PhoneField } from "../formFields";
import { Icon } from "../BusinessUI";
import { Badge, Field, Section, Toggle } from "./fields";
import { REPORT_HOURS, REPORT_ROLES } from "./options";
import { newMemberKey, termFor } from "./setupData";

export function TeamStep({ value, onChange, config, terminology, showErrors }) {
  const staffWord = termFor(terminology, "staff");
  const plural = termFor(terminology, "staff_plural");
  const set = (i, patch) => onChange(value.map((m, n) => (n === i ? { ...m, ...patch } : m)));
  return (
    <Section
      title={plural}
      description={config.teamHint}
      aside={<Badge tone={config.team === "recommended" ? "success" : "neutral"}>{config.team === "recommended" ? "Recommended" : "Optional"}</Badge>}
    >
      {value.length === 0 && (
        <div className="wiz-empty wiz-empty-rich">
          <Icon name="groups" />
          <strong>No {plural.toLowerCase()} added</strong>
          <span>This step is optional. Without a team, bookings use the business's opening hours.</span>
        </div>
      )}
      <div className="wiz-list">
        {value.map((m, i) => (
          <div className="wiz-list-item" key={m.id || `new-${i}`}>
            <div className="owner-form-grid">
              <Field label="Name" required><input value={m.name} onChange={(e) => set(i, { name: e.target.value })} /></Field>
              <Field label="Role"><input value={m.title} placeholder={`For example, ${staffWord}`} onChange={(e) => set(i, { title: e.target.value })} /></Field>
              <Field label="Phone" bare><PhoneField value={m.phone} onChange={(phone) => set(i, { phone })} showErrors={showErrors} label={`${m.name || "Team member"} phone`} /></Field>
              <Field label="Email" bare><EmailField label={`${m.name || "Team member"} email`} value={m.email} onChange={(email) => set(i, { email })} showErrors={showErrors} placeholder="name@business.com" /></Field>
            </div>
            <button type="button" className="wiz-link-danger" onClick={() => onChange(value.filter((_, n) => n !== i))}>Remove</button>
          </div>
        ))}
        <button type="button" className="owner-secondary-button" disabled={value.length >= 50} onClick={() => { if (value.length < 50) onChange([...value, { id: "", key: newMemberKey(), name: "", title: "", phone: "", email: "" }]); }}>
          <Icon name="add" size="sm" />Add {staffWord.toLowerCase()}
        </button>
      </div>
      {value.length >= 50 && <p role="alert">The team limit is 50 members. {value.length > 50 ? "All existing members are shown. Remove members to save this list." : "Remove a member before adding another."}</p>}
      <p className="wiz-hint">Each person works the opening hours until their own hours are set in the CRM. Removing someone here switches them off; past bookings keep their name.</p>
    </Section>
  );
}

// ---------------------------------------------------------------------------
// Automations (on/off, then optional fine-tuning) and CRM setup (optional)
// ---------------------------------------------------------------------------

export function DailyReportStep({ value, onChange, timezone, showErrors }) {
  const set = (patch) => onChange({ ...value, ...patch });
  const needsHour = value.enabled && value.hour === "";
  return (
    <div className="wiz-automation-list">
     <div className={`wiz-automation ${value.enabled ? "on" : ""}`}>
      <div className="wiz-module-top">
        <div>
          <strong>Daily report</strong>
          <p>A summary of calls, bookings and follow ups, sent in the CRM once a day at the time you choose.</p>
        </div>
        <Toggle checked={value.enabled} label="Daily report" onChange={(enabled) => set({ enabled })} />
      </div>
      {value.enabled && (
        <div className="wiz-automation-body">
          <label className="wiz-inline">
            Send at{" "}
            <select value={value.hour} aria-invalid={showErrors && needsHour} onChange={(e) => set({ hour: e.target.value })}>
              <option value="">Choose a time</option>
              {REPORT_HOURS.map(([h, label]) => <option key={h} value={String(h)}>{label}</option>)}
            </select>{" "}
            business time{timezone ? ` (${timezone})` : ""}, covering{" "}
            <select value={value.period} onChange={(e) => set({ period: e.target.value })}>
              <option value="yesterday">the previous day</option>
              <option value="last_24_hours">the last 24 hours</option>
            </select>
          </label>
          <div className="wiz-chip-row">
            {REPORT_ROLES.map(([role, label]) => (
              <label key={role} className={`wiz-chip ${value.roles.includes(role) ? "on" : ""}`}>
                <input type="checkbox" checked={value.roles.includes(role)}
                  onChange={(e) => set({ roles: e.target.checked ? [...value.roles, role] : value.roles.filter((r) => r !== role) })} />
                {label}
              </label>
            ))}
          </div>
        </div>
      )}
     </div>
    </div>
  );
}
