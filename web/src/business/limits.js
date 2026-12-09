// #169 rebuild R5: the number and seat limits on one business's page, in words. The numbers come from business_detail's
// `limits` (detail.ts limitsView, sql/zella_admin_business_limits.sql): the limits the database enforces, the same rule
// the business's own members read. A failed read is "Not known", never 0 (UX-1). Pure: web/tests/businessLimits.test.mjs.

export const LIMITS_NOT_KNOWN = "The plan's limits didn't load. Reload the page to try again.";
const NOT_KNOWN = { value: "Not known", detail: LIMITS_NOT_KNOWN, full: false };
const known = (l) => Boolean(l && l.available === true);
const plural = (n, one, many) => `${n} ${n === 1 ? one : many}`;
// why there is no limit: no saved plan, or a plan without a value for it (the database then enforces none)
const noLimit = (l, what) => (l.status === "no_plan" ? `No plan is saved, so no ${what} limit is enforced.` : `The plan sets no ${what} limit, so none is enforced.`);

// "1 of 2" numbers in use; full at the limit (the database refuses another active number)
export function numbersSummary(l) {
  if (!known(l)) return NOT_KNOWN;
  const { limit, used } = l.numbers;
  if (limit === null) return { value: `${used} in use`, detail: noLimit(l, "number"), full: false };
  const full = used >= limit;
  return { value: `${used} of ${limit}`, full,
    detail: full ? "The plan is full. Assigning another number is refused until the plan allows more." : "Numbers in use on the plan. Paused numbers don't count." };
}

// CodeAnt on #688: "Assign a number" is off while the plan is full (the database would refuse it), with this reason.
// Only on a read that says so: a failed read or a plan with no number limit never blocks it (the database decides).
export const ASSIGN_FULL = "This plan's number limit is reached. Change the plan to assign another number.";
export function assignBlockedReason(l) {
  if (!known(l) || l.numbers?.limit === null || l.numbers?.limit === undefined) return null;
  return l.numbers.used >= l.numbers.limit ? ASSIGN_FULL : null;
}

// "4 of 5" seats in use; a staff invitation holds a seat while it is pending or sent, even past its expiry, so these
// are "still holding a seat", never "open" (the open invitations count leaves expired ones out; CodeAnt on #688)
export function seatsSummary(l) {
  if (!known(l)) return NOT_KNOWN;
  const { limit, used, invitations } = l.seats;
  if (limit === null) return { value: `${used} in use`, detail: noLimit(l, "seat"), full: false };
  const full = used >= limit;
  const held = invitations ? `, including ${plural(invitations, "invitation still holding a seat", "invitations still holding a seat")}` : "";
  return { value: `${used} of ${limit}`, full, detail: full ? `Every seat is taken${held}. Inviting another person is refused until the plan allows more.` : `Seats in use${held}.` };
}

// open purchase requests for this business (waiting for an owner, approved, being placed or needing a check: every
// status sql/zella_admin_business_limits.sql counts); null when not known
export function requestsLine(l) {
  if (!known(l)) return null;
  const n = l.openNumberRequests;
  if (!n) return { value: "None open", detail: null };
  return { value: `${n} open`, detail: `Waiting for an owner, approved, being placed or needing a check at Telnyx. ${n === 1 ? "It is" : "They are"} on AI and phone, Numbers, Orders and moves.` };
}
