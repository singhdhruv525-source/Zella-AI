// "Manage after setup" on the admin's business page (docs/admin/MANAGE_BACKEND.md): the words and small rules the
// numbers, people, billing and closed days cards share. The server decides everything; these only show its answers
// truthfully (UX-1, UX-2, NN-11). Pure: web/tests/businessManage.test.mjs.
import { isUnknownAction } from "../businessList.js";
import { humanize } from "../copy/labels.js";
import { formatPhone } from "../lib/format.js";
import { formatDateTime } from "../ownerFormat.js";

export const NOT_AVAILABLE_YET = "Not available on this server yet.";
export const NEEDS_UPDATE = "This needs the latest Zella Voice update.";

// The fields each read must carry before it counts as an answer: a partial one ({} or []) is an error, never "No
// closed days planned" or "No subscription yet" (UX-1). A real empty list (rows: []) is a real answer.
const isObject = (v) => Boolean(v) && typeof v === "object" && !Array.isArray(v);
const objectOrNull = (v) => v === null || isObject(v);
const typeOrNull = (v, t) => v === null || typeof v === t;
const has = (o, k) => isObject(o) && Object.prototype.hasOwnProperty.call(o, k);
const textOrNull = (o, k) => has(o, k) && typeOrNull(o[k], "string");
const numberOrNull = (o, k) => has(o, k) && typeOrNull(o[k], "number");
// business_limits: each part with what limitLine reads (zella_admin_business_limits: limit is null when the plan sets
// none; used, enforced, status and the extra count are always there)
const LIMIT_STATUS = ["no_limit", "within", "at_limit", "over_limit"];
const limitOk = (p, extra) => isObject(p) && typeof p.used === "number" && numberOrNull(p, "limit") && typeof p.enforced === "boolean"
  && LIMIT_STATUS.includes(p.status) && typeof p[extra] === "number";
// billing_state: every field BillingStateCard shows, with the nulls zella_admin_billing_state returns; a missing or wrong
// one is an error, never "No subscription yet", "No current period" or "Off. Nothing is charged"
const subscriptionOk = (s) => s === null || (isObject(s) && typeof s.status === "string" && textOrNull(s, "current_period_start")
  && textOrNull(s, "current_period_end") && typeof s.cancel_at_period_end === "boolean");
const planOk = (p) => p === null || (isObject(p) && typeof p.version === "number" && typeof p.tier === "string"
  && typeof p.billing_interval === "string" && typeof p.price_cents === "number" && typeof p.currency === "string");
const changeOk = (c) => c === null || (isObject(c) && typeof c.status === "string" && numberOrNull(c, "from_version")
  && numberOrNull(c, "to_version") && typeof c.created_at === "string");
const stepOk = (st) => isObject(st) && typeof st.step === "string" && textOrNull(st, "at") && typeof st.by === "string"
  && has(st, "automatic") && (st.automatic === null || typeof st.automatic === "boolean");
const billingOk = (a) => subscriptionOk(a.subscription) && planOk(a.plan) && changeOk(a.plan_change)
  && Array.isArray(a.next) && a.next.every(stepOk) && typeof a.payments_live === "boolean"
  && numberOrNull(a, "latest_saved_version") && textOrNull(a, "grace_ends_at") && textOrNull(a, "grace_end_source")
  && isObject(a.read_only) && typeof a.read_only.active === "boolean" && textOrNull(a.read_only, "since");
const SHAPES = {
  closures_list: (a) => Array.isArray(a.rows) && typeof a.total === "number",
  billing_state: billingOk,
  business_limits: (a) => typeof a.subscription === "boolean" && limitOk(a.numbers, "requested") && limitOk(a.seats, "pending_invitations"),
};

// A read's answer: { available: false } until the database update is applied; anything unreadable is an error, never
// an empty list.
export function readManage(answer, action) {
  if (!isObject(answer)) return { kind: "error" };
  if (answer.available === false) return { kind: "update" };
  if (SHAPES[action] && !SHAPES[action](answer)) return { kind: "error" };
  return { kind: "ready", data: answer };
}

// A read that failed. A lost answer keeps the last rows (shown with a warning) only when they answer the same read and
// page; rows of another page are never shown under this page's number.
export function readFailed(prev, { key, base }, e) {
  if (prev?.data && prev.base === base && e.kind === "failed") return { key, base, kind: "ready", data: prev.data, stale: e.text };
  return { key, base, kind: e.kind === "failed" ? "error" : e.kind === "stale" ? "refused" : e.kind, data: null, text: e.text };
}

// The page to show after removing one closed day: the same page, or the last page that still has rows.
export function pageAfterRemove(page, total, size) {
  const last = Math.max(0, Math.ceil(Math.max(0, total - 1) / size) - 1);
  return Math.min(page, last);
}

// The saved plan versions for Change plan: a missing list didn't load; an empty one is a real "none saved".
export function planVersions(info) {
  if (info?.denied) return { kind: "refused", rows: [] };
  if (!Array.isArray(info?.versions)) return { kind: "error", rows: [], text: "The answer couldn't be read." };
  return { kind: "ready", rows: info.versions };
}

// number_search's answer: rows null with words when it can't be read; an empty list is "no numbers found".
export function searchRows(answer) {
  if (!Array.isArray(answer?.rows)) return { rows: null, text: "The search answer couldn't be read. Try again." };
  return { rows: answer.rows, text: answer.rows.length ? "" : "No numbers found for that area code. Try another." };
}

// Only the latest lookup's answer counts: each edit or new lookup takes a new token, and an older answer is dropped.
export function lookupGate() {
  let n = 0;
  return { next: () => ++n, current: (t) => t === n, cancel: () => { n += 1; } };
}

// What a failed call means. kind: unavailable (an older server), update (database update not applied), stale (reload),
// refused (the server said no, with its own words; nothing changed) or failed (no answer). A change with no answer may
// or may not have saved, so it says so (UX-10).
export function manageError(err, { change = false } = {}) {
  if (isUnknownAction(err)) return { kind: "unavailable", text: NOT_AVAILABLE_YET };
  const text = String(err?.message ?? "");
  if (err?.code === "NOT_INSTALLED") return { kind: "update", text: `${NEEDS_UPDATE} Nothing was changed.` };
  if (err?.code === "STALE") return { kind: "stale", code: "STALE", text };
  if (err?.code) return { kind: "refused", code: err.code, text };
  if (typeof err?.status === "number" && err.status >= 400 && err.status < 500 && text) return { kind: "refused", text };
  return change
    ? { kind: "failed", text: "No answer came back, so it isn't known whether this saved. Reload to check before trying again." }
    : { kind: "failed", text: "This didn't load. Check your connection and try again." };
}

const NOUNS = { number: ["number", "numbers"], seat: ["seat", "seats"] };
const count = (n, noun) => `${n} ${NOUNS[noun][n === 1 ? 0 : 1]}`;

// One line of business_limits: "2 of 3 numbers on the plan", "4 of 5 seats", or the count in use and "No limit set by
// the plan" when the plan sets none. notes: requested numbers, open invitations, not enforced.
export function limitLine(part, noun) {
  if (!part || typeof part.used !== "number") return null;
  const notes = [];
  if (part.requested > 0) notes.push(`+${part.requested} requested`);
  if (part.pending_invitations > 0) notes.push(`Includes ${part.pending_invitations} open invitation${part.pending_invitations === 1 ? "" : "s"}`);
  if (part.limit === null || part.limit === undefined || part.status === "no_limit") {
    return { text: `${count(part.used, noun)} in use`, limit: "No limit set by the plan", notes, state: null };
  }
  if (!part.enforced) notes.push("Not enforced until the subscription starts");
  const text = noun === "number" ? `${part.used} of ${part.limit} numbers on the plan` : `${part.used} of ${count(part.limit, noun)}`;
  const state = part.status === "at_limit" ? "Plan limit reached" : part.status === "over_limit" ? "Over the plan limit" : null;
  return { text, limit: null, notes, state };
}

export const ROLES = ["owner", "admin", "manager", "staff", "viewer"];
export const INVITE_ROLES = ["admin", "manager", "staff", "viewer"];
export const ROLE_HELP = {
  owner: "Billing, ownership and everything else",
  admin: "Settings, team and automations",
  manager: "Money records, transcripts and approvals",
  staff: "Daily work on assigned items",
  viewer: "Read only, no amounts",
};
export const roleWord = (role) => (role ? role[0].toUpperCase() + role.slice(1) : "");

// The roles this admin may offer for a member now holding `current`. Only a Zella Voice owner makes or removes an owner
// (OWNER_CHANGE_NOT_ALLOWED); the server checks again.
export function roleChoices(current, platformRole) {
  const owner = platformRole === "zella_owner";
  if (current === "owner" && !owner) return [];
  return ROLES.filter((r) => r !== current && (r !== "owner" || owner));
}

// The business must keep one active owner (LAST_OWNER): shown before asking, decided by the server.
export function lastActiveOwner(members, member) {
  if (member?.role !== "owner" || member.status !== "active") return false;
  return (members ?? []).filter((m) => m.role === "owner" && m.status === "active").length === 1;
}

// member_invite's answer. The email is only ever handed to the email service; nothing here knows it arrived (BIZ-5).
export function inviteOutcome(answer) {
  const email = answer?.invitation?.email ?? "this address";
  // invitation emails switched off (auth_invite_emails_live, NN-3): saved, nothing sent
  if (answer?.email?.sent === false && answer.email.reason === "switch_off") {
    return { tone: "warning", text: "Invitation saved. No email was sent because invitation emails are switched off." };
  }
  if (answer?.email?.sent && answer.email.finalized === false) {
    return { tone: "warning", text: `The email to ${email} was handed to the email service, but the invitation couldn't be updated. Reload the page and check its status below before sending it again.` };
  }
  if (answer?.email?.sent) {
    return {
      tone: "ok",
      text: answer.email.existingAccount
        ? `Invitation saved for ${email}. They already have a Zella Voice account, so the email service was given a sign in link for them.`
        : `Invitation saved for ${email}. The email was handed to the email service. It shows below as ${answer.invitation?.status ?? "pending"} until they accept.`,
    };
  }
  const why = answer?.email?.error ? ` ${answer.email.error}` : "";
  return { tone: "warning", text: `Invitation saved, email not sent.${why} The invitation is listed below with its status.` };
}

// plan_change_start's answer. A dry run changes nothing; a started change is never "changed" (ARC-8, UX-2).
export function planChangeOutcome(answer) {
  const again = answer?.repeated ? " This request was already recorded, so this is its first answer." : "";
  if (answer?.status === "dry_run") return `Recorded as a test. No charge was made and the plan didn't change.${again}`;
  const to = answer?.to_version ? ` to version ${answer.to_version}` : "";
  const what = answer?.direction === "down"
    ? "The downgrade is scheduled for the end of the billing period."
    : "The upgrade waits for a Zella Voice owner to confirm the amount Stripe shows.";
  return `Plan change${to} started. ${what}${again}`;
}

// Billing needs billing.view to read and billing.manage to change; each missing one has its own words.
export function billingAccess(can) {
  return {
    view: Boolean(can?.("billing.view")),
    manage: Boolean(can?.("billing.manage")),
    viewText: "Billing state is shown to admins who can see billing. Ask a Zella Voice owner for billing access.",
    manageText: "You can see billing but not change the plan. Changing it needs billing management access.",
  };
}

const STATUS = {
  trial: "Trial", trialing: "Trial", active: "Active", renewal_due: "Renewal due", past_due: "Payment overdue",
  grace_period: "Grace period", paused_nonpayment: "Paused for nonpayment", pending_payment: "Waiting for first payment",
  suspended_dispute: "Suspended for a payment dispute", cancelled: "Canceled", canceled: "Canceled", expired: "Ended",
};
export const statusWord = (s) => STATUS[s] ?? humanize(s ?? "unknown");
// grey for not yet or ended, amber while money is overdue, green when fine; red is kept for failures
export const statusTone = (s) => (["active", "trial", "trialing"].includes(s) ? "success"
  : ["past_due", "grace_period", "paused_nonpayment", "suspended_dispute", "renewal_due"].includes(s) ? "warning" : "neutral");

const STEP = {
  read_only: "The account becomes read only",
  paused_nonpayment: "Service pauses for nonpayment",
  person_decides: "A person decides what happens next",
  grace_period: "The grace period starts",
  suspended: "Service is suspended",
  renews: "The plan renews",
  cancels: "The subscription ends",
  trial_ends: "The trial ends",
  first_payment: "The first payment is due",
  dispute_review: "A person reviews the payment dispute",
};

// billing_state.next as plain steps: what, when (at), and whether it happens on its own.
export function nextSteps(state) {
  return (state?.next ?? []).map((s) => ({
    text: STEP[s.step] ?? humanize(s.step ?? ""),
    at: s.at ?? null,
    how: s.by === "person" ? "A person does this"
      : s.automatic === true ? "Happens automatically"
        : s.automatic === false ? (state.payments_live ? "Won't happen automatically. Its switch is off" : "Won't happen automatically while payments are off")
          : "Not known whether this runs on its own",
  }));
}

// Closed days are calendar days in the business's own time zone: shown as written, never shifted (DB-10).
const DAY = new Intl.DateTimeFormat("en-US", { weekday: "short", month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
export const calendarDay = (d) => DAY.format(new Date(`${d}T12:00:00Z`));
export function closureDays(row) {
  const first = calendarDay(row.starts_on);
  return row.ends_on && row.ends_on !== row.starts_on ? `${first} to ${calendarDay(row.ends_on)}` : first;
}
const clock = (t) => {
  const [h, m] = String(t).split(":").map(Number);
  return `${h % 12 || 12}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
};
export function closureHours(row) {
  return row.opens && row.closes ? `Open ${clock(row.opens)} to ${clock(row.closes)}` : "Closed all day";
}

// Whether the add form can be sent; the server checks every rule again (IN_THE_PAST, BAD_DATES, BAD_HOURS, OVERLAPS).
export function closureReady(f) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(f.startsOn ?? "")) return false;
  if (f.endsOn && f.endsOn < f.startsOn) return false;
  if (f.special && !(f.opens && f.closes && f.closes > f.opens)) return false;
  const reason = (f.reason ?? "").trim().length;
  return reason >= 5 && reason <= 300;
}

// A new key per dialog, reused when the same dialog retries (BE-4).
export const newKey = () => (globalThis.crypto?.randomUUID ? globalThis.crypto.randomUUID()
  : `${Date.now().toString(16).padStart(8, "0").slice(-8)}-0000-4000-8000-${Math.random().toString(16).slice(2, 14).padEnd(12, "0")}`);

// The words for a refused or lost change inside a dialog: each says whether anything changed (UX-10).
export function changeWords(err) {
  const e = manageError(err, { change: true });
  return e.kind === "unavailable" ? `${e.text} Nothing was changed.` : e.text;
}

// A number request's outcome (A1, A4): recorded even while ordering is off; nothing is bought until a Zella Voice owner
// who didn't ask approves it, and never while ordering is off.
export function requestOutcome(r, e164) {
  const n = formatPhone(e164);
  if (r?.order?.repeated) return `This request for ${n} was already sent. It is waiting for a Zella Voice owner.`;
  if (r?.ordering && r.ordering.live === false) return `Request recorded for ${n}. Number ordering is off, so nothing is ordered until it's on and a Zella Voice owner approves.`;
  return `Request sent for ${n}. It waits for a Zella Voice owner who didn't ask. Nothing is bought until they approve.`;
}

// The read-only stage for nonpayment (A3, BIL-6) as a billing fact, or null when the server doesn't report it. It says
// nothing about calls: a business paused for nonpayment is read only too, and its receptionist may be suspended.
export function readOnlyFact(state) {
  const ro = state?.read_only;
  if (!ro || typeof ro !== "object") return null;
  if (ro.active !== true) return "No";
  return ro.since ? `Read only since ${formatDateTime(ro.since)}. Members can read and export` : "Read only. Members can read and export";
}

// A change whose answer came back but can't be read: it may or may not have saved, so it is never reported as done
// (UX-1, UX-10). The words go to the dialog through changeWords (a code keeps the server's text).
const unreadable = (what) => Object.assign(new Error(`The answer couldn't be read, so it isn't known whether ${what}. Reload the page to check before trying again.`), { code: "UNREADABLE" });

// number_order_request's answer: the order (its id and whether it repeats an earlier request) and the ordering state.
// Anything else, {} included, is unreadable and never "Request sent" (NN-11).
export function orderAnswer(r) {
  if (!isObject(r?.order) || typeof r.order.id !== "string" || typeof r.order.repeated !== "boolean" || !isObject(r.ordering)
    || typeof r.ordering.live !== "boolean") throw unreadable("the request was recorded");
  return r;
}

// member_role_set's answer for this member: the role asked for, changed from the role the page showed.
export function roleAnswer(r, { userId, role, expected }) {
  if (!isObject(r) || r.user_id !== userId || r.role !== role || r.before !== expected) throw unreadable("the role changed");
  return r;
}

// A number typed for a request (A4): with its country code, spaces, brackets and dashes allowed; "" when it isn't one.
// No provider search is needed, so a request can be recorded while ordering is off.
export function numberToRequest(v) {
  const e164 = String(v ?? "").replace(/[\s().-]/g, "");
  return /^\+[1-9]\d{7,14}$/.test(e164) ? e164 : "";
}

// Staff invitations on the People tab (owner decision 3 Dec 2026): an open staff invitation can be sent again or
// canceled by an admin with businesses.manage (sql/zella_admin_staff_invite_manage.sql decides again). Owner
// invitations have their own buttons above the table.
const OPEN_INVITE = ["pending", "sent", "failed", "expired"];
export function staffInviteActions(inv, { canManage, isCancelled }) {
  const open = Boolean(canManage) && !isCancelled && Boolean(inv?.role) && inv.role !== "owner" && OPEN_INVITE.includes(inv.status);
  return { resend: open, cancel: open };
}

// member_invite_resend's answer for this invitation: reopened (pending), then what the email service was told. The
// email is only ever said to be handed over, never delivered (BIZ-5); switched off says nothing was sent (NN-3).
export function resendOutcome(r, id) {
  if (!isObject(r?.invitation) || r.invitation.id !== id || r.invitation.status !== "pending" || !isObject(r.email) || typeof r.email.sent !== "boolean") {
    throw unreadable("the invitation was reopened");
  }
  if (r.email.sent === false && r.email.reason === "switch_off") {
    return { tone: "warning", text: "Invitation reopened. No email was sent because invitation emails are switched off." };
  }
  if (r.email.sent === true && r.email.finalized === false) {
    return { tone: "warning", text: "The email was handed to the email service, but the invitation couldn't be updated. Reload the page and check its status below before sending it again." };
  }
  if (r.email.sent === true) return { tone: "ok", text: "Invitation reopened. The email was handed to the email service." };
  const why = r.email.error ? ` ${r.email.error}` : "";
  return { tone: "warning", text: `Invitation reopened, email not sent.${why} The invitation is listed below with its status.` };
}

// member_invite_cancel's answer for this invitation: revoked.
export function cancelAnswer(r, id) {
  if (!isObject(r) || r.id !== id || r.status !== "revoked") throw unreadable("the invitation was canceled");
  return r;
}

// member_invite's answer: the saved invitation (its id and status) and what the email service was told. Anything else
// isn't known to be saved, and the dialog stays open with words that say so (UX-1, NN-11).
export function inviteAnswer(r) {
  if (!isObject(r?.invitation) || typeof r.invitation.id !== "string" || typeof r.invitation.status !== "string"
    || !isObject(r.email) || typeof r.email.sent !== "boolean") throw unreadable("the invitation was saved");
  return r;
}

// PR #169 review (third full review): each change below is reported only from its own complete answer.
// plan_change_start: a test while payments are off (dry_run), or a change started at Stripe (with its direction).
export function planChangeAnswer(r) {
  if (!isObject(r) || !["dry_run", "started"].includes(r.status) || typeof r.to_version !== "number" || typeof r.repeated !== "boolean"
    || (r.status === "started" && !["up", "down"].includes(r.direction))) throw unreadable("the plan change was recorded");
  return r;
}
// closure_add: the closed days saved for this business, with the dates and label the database stored.
export function closureAddAnswer(r, businessId) {
  if (!isObject(r) || typeof r.id !== "string" || r.business_id !== businessId || typeof r.starts_on !== "string"
    || typeof r.ends_on !== "string" || typeof r.label !== "string") throw unreadable("the closed days were added");
  return r;
}
// closure_remove: this closed day, removed.
export function closureRemoveAnswer(r, id) {
  if (!isObject(r) || r.id !== id || r.removed !== true) throw unreadable("the closed day was removed");
  return r;
}
// number_assign: this number, now with this business, and whether it moved from another one.
export function assignAnswer(r, { id, businessId }) {
  if (!isObject(r) || r.id !== id || r.business_id !== businessId || typeof r.transferred !== "boolean") throw unreadable("the number moved");
  return r;
}

// useManageRead's identities: base is which read, page and enabled period the data answers; key adds the reload count.
// A read switched off and on again is a new period, so its earlier answer is never shown as this one (UX-1).
export function readIds(action, businessId, page, period, tick) {
  const base = `${action}|${businessId}|${page ?? ""}|${period}`;
  return { base, key: `${base}|${tick}` };
}
// What the card shows: the answer for this key; while a reload of the same read and period runs, its last answer
// (refreshing); otherwise loading.
export function readView(got, { base, key }) {
  if (got.key !== key) return got.data && got.base === base ? { ...got, kind: "refreshing" } : { kind: "loading", data: null };
  return got;
}

// A new plan version for a business paying through Stripe (owner decision 4 Dec 2026; plan_version_stripe):
// a test while payments are off (dry_run), or Stripe asked for the Price (pricing). Never "saved": the version is saved
// only once Stripe answers, as a draft that Change plan offers.
export function planVersionAnswer(r) {
  if (!isObject(r) || !["dry_run", "pricing"].includes(r.status) || typeof r.repeated !== "boolean" || typeof r.price_cents !== "number") {
    throw unreadable("the new version was asked for");
  }
  return r;
}
export function planVersionOutcome(r) {
  const again = r.repeated ? " This request was already recorded, so this is its first answer." : "";
  if (r.status === "dry_run") return { tone: "warning", text: `Recorded as a test. Payments are off, so Stripe wasn't asked and no version was saved.${again}` };
  return { tone: "ok", text: `Stripe was asked for the price of the new version. It appears in Change plan, as a version to choose, once Stripe answers.${again}` };
}
const VERSION_FIELDS = ["minutes", "texts", "emails", "team_seats", "phone_numbers", "locations"];
// The dialog's fields as changes: the price in dollars to cents, the allowances as whole numbers; only what differs
// from the version in effect. A new version needs another price (Change plan refuses the same one).
export function planVersionChanges(current, form) {
  const price = String(form.price ?? "").trim();
  if (!/^\d{1,7}(\.\d{1,2})?$/.test(price)) return { ok: false, text: "Enter the monthly or yearly price in dollars, like 599 or 599.50." };
  const changes = {};
  const cents = Math.round(Number(price) * 100);
  if (cents === current?.price_cents) return { ok: false, text: "Choose another price: Change plan needs a different one." };
  changes.price_cents = cents;
  for (const k of VERSION_FIELDS) {
    const v = String(form[k] ?? "").trim();
    if (!/^\d{1,9}$/.test(v)) return { ok: false, text: "Each allowance is a whole number." };
    if (Number(v) !== current?.[k]) changes[k] = Number(v);
  }
  return { ok: true, changes };
}
