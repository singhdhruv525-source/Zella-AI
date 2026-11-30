// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { Section } from "./fields";
import { TERM_FALLBACKS, TERM_ROWS } from "./options";
import { termFor } from "./setupData";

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
        <div className="wiz-term-table">
          <div className="wiz-term-head">
            <span>Term</span><span>Singular</span><span>Plural</span>
          </div>
          {TERM_ROWS.map((row) => (
            <div className="wiz-term-row" key={row.singular}>
              <div>
                <strong>{row.label}</strong>
                <small>{row.hint}</small>
              </div>
              {[row.singular, row.plural].map((key) => (
                <input
                  key={key}
                  aria-label={`${row.label} ${key === row.singular ? "singular" : "plural"}`}
                  value={value.overrides?.[key] || ""}
                  placeholder={value.industry?.[key] || TERM_FALLBACKS[key]}
                  onChange={(event) => setOverride(key, event.target.value)}
                />
              ))}
            </div>
          ))}
        </div>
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
