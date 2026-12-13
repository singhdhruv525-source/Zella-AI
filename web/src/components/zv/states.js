// The states StateView draws. Pure: tested in web/tests/zvStates.test.mjs.
export const STATES = ["loading", "empty", "error", "stale", "denied"];

// A state StateView doesn't know (a typo, or "failed" / "refused" from the rulebook's diagram) is drawn as an error,
// never as empty, so a failed load can't read as "nothing here" (UX-1).
export function stateKind(state) {
  return STATES.includes(state) ? state : "error";
}
