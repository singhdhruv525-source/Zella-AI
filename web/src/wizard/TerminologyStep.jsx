// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { Section } from "./fields";
import { TERM_FALLBACKS, TERM_ROWS } from "./options";
import { termFor } from "./setupData";
import { TermTable } from "./TermTable";

export function TerminologyStep({ value, onChange }) {
  const setOverride = (key, text) => {
    const overrides = { ...value.overrides, [key]: text };
    if (!text.trim()) delete overrides[key];
    onChange({ ...value, overrides });
  };

  const changed = Object.keys(value.overrides || {}).length;

  return (
    <div className="wiz-two-col">
      <Section
        title="CRM terminology"
        description="Defaults come from the industry. Change any word to match how this business talks."
        aside={changed > 0 && (
          <button type="button" className="owner-secondary-button" onClick={() => onChange({ ...value, overrides: {} })}>
            Reset to industry defaults
          </button>
        )}
      >
        <TermTable
          rows={TERM_ROWS}
          values={value.overrides}
          placeholder={(key) => value.industry?.[key] || TERM_FALLBACKS[key]}
          onChange={setOverride}
        />
        <p className="wiz-hint">Leave a box empty to use the industry default shown in gray.</p>
      </Section>

      <aside className="wiz-preview">
        <div className="wiz-preview-label">Workspace preview</div>
        <div className="wiz-preview-nav">
          {["Today", termFor(value, "customers"), termFor(value, "appointments"), termFor(value, "jobs"), "Calls", termFor(value, "staff_plural")].map((item, index) => (
            <div key={`${item}-${index}`} className={index === 1 ? "active" : ""}>{item}</div>
          ))}
        </div>
        <div className="wiz-preview-card">
          <strong>New {termFor(value, "customer").toLowerCase()}</strong>
          <span>Book {termFor(value, "appointment").toLowerCase()} with a {termFor(value, "staff").toLowerCase()}</span>
        </div>
      </aside>
    </div>
  );
}
