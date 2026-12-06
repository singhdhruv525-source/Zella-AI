// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { Icon } from "../BusinessUI";
import { humanize } from "../copy/labels";

export function Field({ label, required, hint, children, full, bare, labelId }) {
  const Tag = bare ? "div" : "label";
  return (
    <Tag className={`owner-field ${full ? "wiz-field-full" : ""}`}>
      <span id={labelId}>{label}{required ? " *" : ""}</span>
      {children}
      {hint && <small className="wiz-hint">{hint}</small>}
    </Tag>
  );
}

export function Section({ title, description, children, aside }) {
  return (
    <section className="wiz-section">
      <div className="wiz-section-head">
        <div>
          <h3>{title}</h3>
          {description && <p>{description}</p>}
        </div>
        {aside}
      </div>
      {children}
    </section>
  );
}

export function Toggle({ checked, onChange, label, disabled }) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      className={`wiz-toggle ${checked ? "on" : ""}`}
      onClick={() => !disabled && onChange(!checked)}
      disabled={disabled}
    >
      <span />
    </button>
  );
}

export function CheckGrid({ options, values, onChange }) {
  return (
    <div className="wiz-check-grid">
      {options.map(([value, label]) => (
        <label key={value} className={`wiz-check ${values.includes(value) ? "checked" : ""}`}>
          <input
            type="checkbox"
            checked={values.includes(value)}
            onChange={(event) =>
              onChange(
                event.target.checked
                  ? [...values, value]
                  : values.filter((item) => item !== value)
              )
            }
          />
          <span>{label}</span>
        </label>
      ))}
    </div>
  );
}

export function Badge({ tone = "neutral", children }) {
  // Sentence case: "Preferred for this business", "Sent". Plain status words from the server start lower case.
  const text = typeof children === "string" ? humanize(children) : children;
  return <span className={`wiz-badge wiz-badge-${tone}`}>{text}</span>;
}

// label: the select's own accessible name; several selects share one sentence label, which names only the first (UX-18)
export function AutoSelect({ item, setting, options, onSet, numeric = true, label }) {
  return (
    <select
      aria-label={label}
      value={item.settings[setting]}
      disabled={!item.enabled}
      onChange={(e) => onSet(setting, numeric ? Number(e.target.value) : e.target.value)}
    >
      {options.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
    </select>
  );
}

export function ConnectionRow({ name, detail, children }) {
  return (
    <div className="wiz-connection">
      <div>
        <strong>{name}</strong>
        <span>{detail}</span>
      </div>
      <div className="wiz-connection-side">
        {children}
        <Badge>Not connected</Badge>
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Steps
// ---------------------------------------------------------------------------

export function ListEditor({ items, onChange, fields, addLabel, emptyText }) {
  const update = (index, key, text) =>
    onChange(items.map((item, i) => (i === index ? { ...item, [key]: text } : item)));

  return (
    <div className="wiz-list">
      {items.length === 0 && <div className="wiz-empty">{emptyText}</div>}
      {items.map((item, index) => (
        <div className="wiz-list-item" key={index}>
          <div className="owner-form-grid">
            {fields.map((field) => (
              <Field key={field.key} label={field.label} required={field.required} full={field.full}>
                {field.multiline ? (
                  <textarea value={item[field.key] || ""} placeholder={field.placeholder} onChange={(e) => update(index, field.key, e.target.value)} />
                ) : (
                  <input value={item[field.key] || ""} placeholder={field.placeholder} onChange={(e) => update(index, field.key, e.target.value)} />
                )}
              </Field>
            ))}
          </div>
          <button type="button" className="wiz-link-danger" onClick={() => onChange(items.filter((_, i) => i !== index))}>
            Remove
          </button>
        </div>
      ))}
      <button
        type="button"
        className="owner-secondary-button"
        onClick={() => onChange([...items, Object.fromEntries(fields.map((f) => [f.key, ""]))])}
      >
        <Icon name="add" size="sm" />{addLabel}
      </button>
    </div>
  );
}

export function DetailInput({ field, value, onChange }) {
  if (field.type === "yesno") {
    return (
      <div className="wiz-segment" role="group" aria-label={field.label}>
        {[[true, "Yes"], [false, "No"]].map(([v, label]) => (
          <button key={label} type="button" className={value === v ? "on" : ""} aria-pressed={value === v} onClick={() => onChange(value === v ? "" : v)}>{label}</button>
        ))}
      </div>
    );
  }
  if (field.type === "select") {
    return (
      <select value={value ?? ""} onChange={(e) => onChange(e.target.value)}>
        <option value="">Not set</option>
        {field.options.map(([v, label]) => <option key={v} value={v}>{label}</option>)}
      </select>
    );
  }
  if (field.type === "number") {
    return <input type="number" inputMode="numeric" min={field.min} max={field.max} value={value ?? ""} onChange={(e) => onChange(e.target.value === "" ? "" : Number(e.target.value))} />;
  }
  if (field.type === "time") return <input type="time" value={value ?? ""} onChange={(e) => onChange(e.target.value)} />;
  return <input value={value ?? ""} placeholder={field.placeholder} onChange={(e) => onChange(e.target.value)} />;
}
