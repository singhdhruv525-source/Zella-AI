// The states StateView draws. Pure: tested in web/tests/zvStates.test.mjs.
export const STATES = ["loading", "empty", "error", "stale", "denied"];

// A state StateView doesn't know (a typo, or "failed" / "refused" from the rulebook's diagram) is drawn as an error,
// never as empty, so a failed load can't read as "nothing here" (UX-1).
export function stateKind(state) {
  return STATES.includes(state) ? state : "error";
}

// The table's view of a page's load state. Pages read "ok" and "failed" from useServerPages and useRefreshable
// (admin/loadState.jsx); both mean the same as "ready" and "error" here, so rows are never hidden after a good load and a
// failed one is never drawn as empty (UX-1, CodeAnt on pull request 800).
export function rowsState(state) {
  if (state === "ok" || state === "ready") return "ready";
  if (state === "failed") return "error";
  return state === "stale" ? "stale" : stateKind(state);
}

// aria-describedby ids, in order and once each: what the control already had, then the field's own hint and error.
export function joinIds(...lists) {
  const ids = [...new Set(lists.flatMap((l) => (typeof l === "string" ? l.split(/\s+/) : [])).filter(Boolean))];
  return ids.length ? ids.join(" ") : undefined;
}
