// The rules behind the CRM's professional tables (owner, 12 Dec 2026: "professional, real", like the big CRMs):
// sorting by a column, choosing columns, a person's saved views and selecting many rows. Pure functions, unit tested in
// web/tests/tableView.test.mjs; the components in this folder only draw them.

// A header click sorts ascending, then descending, then goes back to the page's default order.
export function nextSort(sort, key) {
  if (!sort || sort.key !== key) return { key, dir: "asc" };
  return sort.dir === "asc" ? { key, dir: "desc" } : null;
}

// fallback: the page's own order before any header click (for example newest first), so it is announced too.
export function ariaSort(sort, key, fallback = null) {
  const s = sort ?? fallback;
  if (!s || s.key !== key) return "none";
  return s.dir === "asc" ? "ascending" : "descending";
}

// columns: [{ key, label, locked?, hidden? }]; shown: the keys a person chose, or null for the page's defaults.
const defaults = (cols) => cols.filter((c) => c.locked || !c.hidden).map((c) => c.key);

export function visibleColumns(cols, shown) {
  const keys = new Set(shown ?? defaults(cols));
  return cols.filter((c) => c.locked || keys.has(c.key));
}

export function toggleColumn(cols, shown, key) {
  const col = cols.find((c) => c.key === key);
  const current = shown ?? defaults(cols);
  if (!col || col.locked) return current;
  return current.includes(key) ? current.filter((k) => k !== key) : [...current, key];
}

// A person's table choices, kept in their own browser for this business and page (a per-viewer convenience, never
// shared state: the page works the same when storage is blocked, empty or holds something unexpected).
const EMPTY = { columns: null, views: [] };
const storeKey = (key) => `zv-table:${key}`;

export function loadPrefs(store, key) {
  try {
    const raw = store?.getItem(storeKey(key));
    if (!raw) return { ...EMPTY };
    const parsed = JSON.parse(raw);
    return {
      columns: Array.isArray(parsed?.columns) ? parsed.columns.filter((k) => typeof k === "string") : null,
      views: Array.isArray(parsed?.views) ? parsed.views.filter((v) => v && typeof v.name === "string") : [],
    };
  } catch {
    return { ...EMPTY };
  }
}

export function savePrefs(store, key, prefs) {
  try {
    store?.setItem(storeKey(key), JSON.stringify({ columns: prefs.columns ?? null, views: prefs.views ?? [] }));
  } catch {
    // storage blocked or full: the choice still applies for this visit
  }
}

// Selection is a Set of row ids; select all covers the rows on this page only.
export function selectionState(selected, ids) {
  const on = ids.filter((id) => selected.has(id)).length;
  return on === 0 ? "none" : on === ids.length ? "all" : "some";
}

export function toggleRow(selected, id) {
  const next = new Set(selected);
  if (next.has(id)) next.delete(id); else next.add(id);
  return next;
}

export function toggleAll(selected, ids) {
  const next = new Set(selected);
  if (selectionState(selected, ids) === "all") ids.forEach((id) => next.delete(id));
  else ids.forEach((id) => next.add(id));
  return next;
}

// What a bulk action did, in words, counting only what the server confirmed (UX-2, NN-11).
// summary: bulkSummary's words for the rows sent, or null when none needed changing; n rows already had the value
export function withUnchanged(summary, n, text) {
  if (!n) return summary;
  return `${summary ?? "Nothing to change."} ${n} ${text}.`;
}

export function bulkSummary(done, total, ok, failed, noun = "lead") {
  const word = (n) => `${n} ${n === 1 ? noun : `${noun}s`}`;
  if (ok === 0) return `Nothing changed. ${failed} couldn't be changed; try again.`;
  if (failed === 0) return `${done} for ${word(ok)}.`;
  return `${done} for ${ok} of ${word(total)}. ${failed} couldn't be changed; try again.`;
}
