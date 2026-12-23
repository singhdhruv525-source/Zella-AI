// Settings > Billing and subscription > Auto reload: what one resource's form can offer, read safely from
// zella_billing_overview (sql/zella_billing_allowances.sql). Pure, so it is tested without a browser (tests/autoReload.test.mjs).

// { packs, current } for "minutes", "texts" or "emails". A missing or broken list gives no packs, never a crash.
export function autoReloadChoices(overview, resource) {
  const list = (v) => (Array.isArray(v) ? v.filter((x) => x && typeof x === "object") : []);
  return {
    packs: list(overview?.packs).filter((p) => p.resource === resource && p.code),
    current: list(overview?.auto_reload).find((a) => a.resource === resource) ?? null,
  };
}

const dollars = (cents) => `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;

// The monthly limit's checks before saving, and its words. The limit stays within the business's monthly spend cap
// (owner decision D-277, 9 Dec 2026, replacing D-106 for the cap): max is zella_auto_reload_cap_max's answer
// ({ max_cents, source: "owner" | "override" | "plan" | "none", plan_default_cents }); the database refuses a limit
// above it whatever this says (UX-3). No cap (source none, max_cents null) or an unknown answer (the database not
// updated yet) adds no rule here. savedCents: the limit saved now, pointed out when it is above the cap.
const SET_BY = { owner: "set by you", override: "set by Zella Voice", plan: "your plan's default" };
export function autoReloadCapCheck(capCents, packCents, max, savedCents = null) {
  const limit = Number.isSafeInteger(max?.max_cents) && max.max_cents >= 0 ? max.max_cents : null;
  const by = SET_BY[max?.source];
  const hint = limit == null ? "" : `Up to your monthly spend cap, ${dollars(limit)}${by ? ` (${by})` : ""}. You can ${max.source === "owner" ? "change" : "raise"} it in Spend cap.`;
  const problem = !(capCents >= (packCents ?? 0)) ? `The monthly limit must be at least one pack (${dollars(packCents ?? 0)})`
    : limit != null && capCents > limit ? `Above your monthly spend cap of ${dollars(limit)}. Raise your spend cap first.` : "";
  const savedAbove = limit != null && Number.isInteger(savedCents) && savedCents > limit
    ? `Your saved limit of ${dollars(savedCents)} is above your monthly spend cap, ${dollars(limit)}. Save a limit of ${dollars(limit)} or less, or raise your spend cap.` : "";
  return { problem, hint, savedAbove };
}

// The read of the spend cap (useAsync state): while it loads with nothing read yet, or after it failed, Save stays
// off and the form says why; a failed read offers Try again (UX-1, UX-4). A reload with an earlier answer keeps it.
export function autoReloadCapRead(state) {
  if (state?.error) return { problem: "We couldn't check your monthly spend cap.", retry: true };
  if (state?.loading && !state?.data) return { problem: "Checking your monthly spend cap…", retry: false };
  return { problem: "", retry: false };
}
