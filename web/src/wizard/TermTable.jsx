// The terminology table: one row per term, with its singular and plural word. Shared by the setup wizard's
// terminology step and the industry configuration page (ARC-7); each passes its own rows and words.
//   rows         [{ singular, plural, label, hint }]: the keys of the two words, and the row's label and hint
//   values       the words typed so far, by key (a missing word shows an empty box)
//   placeholder  optional (key) => text shown in an empty box
//   onChange     (key, text) when a box changes
export function TermTable({ rows, values, placeholder, onChange }) {
  return (
    <div className="wiz-term-table">
      <div className="wiz-term-head"><span>Term</span><span>Singular</span><span>Plural</span></div>
      {rows.map((row) => (
        <div className="wiz-term-row" key={row.singular}>
          <div>
            <strong>{row.label}</strong>
            <small>{row.hint}</small>
          </div>
          {[row.singular, row.plural].map((key) => (
            <input
              key={key}
              aria-label={`${row.label} ${key === row.singular ? "singular" : "plural"}`}
              value={values?.[key] || ""}
              placeholder={placeholder ? placeholder(key) : undefined}
              onChange={(event) => onChange(key, event.target.value)}
            />
          ))}
        </div>
      ))}
    </div>
  );
}
