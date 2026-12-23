import { useEffect, useId, useRef, useState } from "react";
import { Icon } from "../../BusinessUI";
import { ariaSort, nextSort, selectionState } from "./tableView.js";
import "./tableKit.css";

// The professional table's parts, shared by every CRM list (UX-15): a sortable header, a Columns menu, a select box
// and the bar that acts on the selected rows. The rules are in tableView.js.

// A column header that sorts. The button carries the click; the <th> carries aria-sort (WAI-ARIA sortable table).
// fallback is the page's default order, shown and announced until a header is clicked.
export function SortHeader({ label, col, sort, fallback, onSort, align, className }) {
  const state = ariaSort(sort, col, fallback);
  const icon = state === "ascending" ? "arrow_upward" : state === "descending" ? "arrow_downward" : "unfold_more";
  return (
    <th scope="col" aria-sort={state} className={[align === "end" ? "zv-th-end" : "", className ?? ""].filter(Boolean).join(" ") || undefined}>
      <button type="button" className={`zv-sort${state !== "none" ? " on" : ""}`} onClick={() => onSort(nextSort(sort, col))}>
        {label}<Icon name={icon} size="sm" />
      </button>
    </th>
  );
}

// The Columns menu: a button that opens a short list of checkboxes (a disclosure, not an ARIA menu).
// Escape closes it and returns focus to the button; a click outside closes it and leaves focus where the
// person clicked. A locked column (the name) is shown ticked and can't be unticked.
export function ColumnsMenu({ columns, shown, onToggle, onReset }) {
  const [open, setOpen] = useState(false);
  const box = useRef(null);
  const button = useRef(null);
  const panelId = useId();
  useEffect(() => {
    if (!open) return undefined;
    const away = (e) => { if (!box.current?.contains(e.target)) setOpen(false); };
    const key = (e) => { if (e.key === "Escape") { setOpen(false); button.current?.focus(); } };
    document.addEventListener("mousedown", away);
    document.addEventListener("keydown", key);
    return () => { document.removeEventListener("mousedown", away); document.removeEventListener("keydown", key); };
  }, [open]);
  const visible = new Set(shown.map((c) => c.key));
  return (
    <div className="zv-colmenu" ref={box}>
      <button ref={button} type="button" className="ba-btn sm" aria-expanded={open} aria-controls={panelId} onClick={() => setOpen((o) => !o)}>
        <Icon name="view_column" size="sm" />Columns
      </button>
      {open && (
        <fieldset id={panelId} className="zv-colmenu-panel">
          <legend>Show columns</legend>
          {columns.map((c) => (
            <label key={c.key} className={c.locked ? "locked" : undefined}>
              <input type="checkbox" checked={c.locked || visible.has(c.key)} disabled={c.locked} onChange={() => onToggle(c.key)} />
              <span>{c.label}</span>
            </label>
          ))}
          <button type="button" className="ba-link" onClick={onReset}>Reset to default</button>
        </fieldset>
      )}
    </div>
  );
}

// The select box for one row, or for every row on this page (with the mixed state when only some are chosen).
export function SelectBox({ checked, mixed = false, label, onChange, disabled = false }) {
  const ref = useRef(null);
  useEffect(() => { if (ref.current) ref.current.indeterminate = mixed; }, [mixed]);
  // the label around the box makes the click target at least 24 by 24 px (WCAG 2.5.8) without a larger box
  return (
    <label className="zv-select-hit" onClick={(e) => e.stopPropagation()}>
      <input ref={ref} type="checkbox" className="zv-select" checked={checked} aria-checked={mixed ? "mixed" : checked}
        aria-label={label} disabled={disabled} onClick={(e) => e.stopPropagation()} onChange={onChange} />
    </label>
  );
}

export function SelectAll({ selected, ids, onToggleAll, noun = "rows", disabled = false }) {
  const state = selectionState(selected, ids);
  return <SelectBox checked={state === "all"} mixed={state === "some"} label={`Select all ${noun} on this page`} disabled={disabled} onChange={onToggleAll} />;
}

// The bar that appears while rows are selected: how many, the actions, and Clear. It is a labelled region that
// announces the count politely, and stays in view at the bottom of the table.
export function BulkBar({ count, noun = "lead", busy, onClear, children }) {
  if (!count) return null;
  return (
    <div className="zv-bulkbar" role="region" aria-label="Selected rows">
      <strong aria-live="polite">{count} {count === 1 ? noun : `${noun}s`} selected</strong>
      <div className="zv-bulkbar-actions">{children}</div>
      <button type="button" className="ba-link" onClick={onClear} disabled={busy}>Clear</button>
    </div>
  );
}
