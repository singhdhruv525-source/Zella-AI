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

// The monthly limit's checks before saving, and its words (owner decision PL4, 5 Dec 2026, D-106). max is
// zella_auto_reload_cap_max's answer ({ max_cents, source: "plan" | "override" | "platform" }); the database refuses a
// limit above it whatever this says (UX-3). An unknown maximum (the database not updated yet) adds no rule here.
// savedCents: the limit saved now, pointed out when it is above the maximum (it is never changed for the owner).
export function autoReloadCapCheck(capCents, packCents, max, savedCents = null) {
  const limit = Number.isInteger(max?.max_cents) && max.max_cents > 0 ? max.max_cents : null;
  const hint = limit == null ? "" : max.source === "override" ? `Zella Voice set your highest limit to ${dollars(limit)} a month.`
    : max.source === "plan" ? `Your plan allows up to ${dollars(limit)} a month.` : "";
  const problem = !(capCents >= (packCents ?? 0)) ? `The monthly limit must be at least one pack (${dollars(packCents ?? 0)})`
    : limit != null && capCents > limit ? `${max.source === "plan" ? "Your plan allows up to" : "Your highest limit is"} ${dollars(limit)} a month` : "";
  const savedAbove = limit != null && Number.isInteger(savedCents) && savedCents > limit
    ? `Your saved limit of ${dollars(savedCents)} is above ${max.source === "plan" ? "your plan's highest" : "your highest limit"}, ${dollars(limit)}. Save a limit of ${dollars(limit)} or less.` : "";
  return { problem, hint, savedAbove };
}

// The read of the highest limit (useAsync state): while it loads with nothing read yet, or after it failed, Save stays
// off and the form says why; a failed read offers Try again (UX-1, UX-4). A reload with an earlier answer keeps it.
export function autoReloadCapRead(state) {
  if (state?.error) return { problem: "We couldn't check your highest monthly limit.", retry: true };
  if (state?.loading && !state?.data) return { problem: "Checking your highest monthly limit…", retry: false };
  return { problem: "", retry: false };
}
