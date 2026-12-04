// Plan allowances in Settings: limits the form doesn't show (Locations, hidden until it's built, E8) are sent back
// exactly as stored, because plan_entitlements_save replaces the whole limits value and reads an empty field as
// cleared. A shown field the admin cleared stays cleared. Retiring a hidden limit is the owner's decision, made
// as its own audited change, never as a side effect of a price edit. Pure: web/tests/planLimits.test.mjs.
export const HIDDEN_LIMITS = Object.freeze(["locations"]);

export function planLimitsBody(values, shownKeys, stored) {
  const out = Object.fromEntries(shownKeys.map((k) => [k, values?.[k]]));
  for (const k of HIDDEN_LIMITS) {
    if (!shownKeys.includes(k) && stored && stored[k] !== undefined && stored[k] !== null) out[k] = stored[k];
  }
  return out;
}
