// The Offers desk (admin redesign, the owner-approved Plans and offers mock-up of 2 Dec 2026; owner decisions O1, O6,
// A5 to A8): Running now, Coming up and Ended; cards with the value in big type and a claims bar; one action per state;
// New offer with every amount blank and a coupon code typed or generated; turning one code off; who used it. The
// database enforces every rule (eligibility, limits, approvals, code uniqueness, start and end); these only shape what
// is asked and put the answers in words. Money from integer minor units through lib/money.js. Pure:
// web/tests/offersDesk.test.mjs.

import { moneyText } from "../lib/money.js";
import { bpText, percentToBp } from "./planDiscount.js";
import { viewerZone } from "../lib/time.js";

const count = (n) => Number(n || 0).toLocaleString("en-US");
// an offer's dates are calendar dates in the offer's own time zone (its start and end are set there), not the viewer's;
// an unknown zone falls back to the viewer's clock rather than failing
const date = (iso, year = true, timeZone = undefined) => {
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const opts = { month: "short", day: "numeric", ...(year ? { year: "numeric" } : {}) };
  try {
    return d.toLocaleDateString("en-US", timeZone ? { ...opts, timeZone } : opts);
  } catch {
    return d.toLocaleDateString("en-US", { ...opts, timeZone: viewerZone() });
  }
};

// the one honest line while payments are off (NN-11): a claim is a record, never money off a charge
export const PAYMENTS_OFF_OFFERS = "Payments are off. Claims are recorded, but no offer is taken off any charge yet.";
export const PAYMENTS_ON_OFFERS = "Payments are on. A claim comes off the plan fee only once a charge carries it.";
// the server didn't say (an older server, or the last refresh failed): never shown as off (UX-1, NN-11)
export const PAYMENTS_UNKNOWN_OFFERS = "Payments status isn't available. Claims are recorded, but no offer is taken off any charge yet.";
export const paymentsOffersLine = (state) => (state === "on" ? PAYMENTS_ON_OFFERS : state === "off" ? PAYMENTS_OFF_OFFERS : PAYMENTS_UNKNOWN_OFFERS);
export const chargesNote = (state) => (state === "on" ? "Offers don't reach charges yet" : state === "off" ? "Payments are off" : "Payments status unavailable");

// An offer read by id (zella_offer_detail) in the shape of a listed one, with claims counted as zella_offers_list
// counts them (pending and confirmed); null when the answer has no offer. Claims are null (unavailable, never 0) when
// the answer has no claims list (UX-1).
export function offerFromDetail(d) {
  const o = d?.offer;
  if (!o || typeof o !== "object" || !o.id) return null;
  const claims = Array.isArray(d.redemptions) ? d.redemptions.filter((r) => r?.status === "pending" || r?.status === "confirmed").length : null;
  return { ...o, claims, problems: Array.isArray(o.problems) ? o.problems : [] };
}

const GROUP = { active: "now", paused: "now", pending_approval: "next", scheduled: "next", draft: "next", expired: "ended", archived: "ended" };
const ORDER = ["active", "paused", "pending_approval", "scheduled", "draft", "expired", "archived"];
export function offerGroups(offers) {
  const g = { now: [], next: [], ended: [] };
  const sorted = [...(offers ?? [])].sort((a, b) => ORDER.indexOf(a.status) - ORDER.indexOf(b.status));
  for (const o of sorted) g[GROUP[o.status] ?? "next"].push(o);
  return g;
}

const WORDS = { active: "Live", paused: "Paused", pending_approval: "Waiting for approval", scheduled: "Scheduled", draft: "Draft", expired: "Ended", archived: "Archived" };
export const stateWord = (s) => WORDS[s] ?? String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());

// the money off in big type, and what it comes off (the plan fee only, O3 of the brief, O1)
export function offerValue(o) {
  const d = o?.discount ?? { kind: o?.discount_kind, percent_off_bp: o?.percent_off_bp, amount_off_minor: o?.amount_off_cents, currency: o?.currency };
  let big = "";
  if (d?.kind === "percent" && Number.isSafeInteger(d.percent_off_bp)) big = `${bpText(d.percent_off_bp)} off`;
  else if (d?.kind === "fixed" && Number.isSafeInteger(d.amount_off_minor)) big = `${moneyText(d.amount_off_minor, String(d.currency || "usd").toUpperCase())} off`;
  if (!big) return { big: o?.summary || "No terms yet", on: "" };
  const m = Number(o.duration_months);
  const on = o.duration === "once" ? "the next plan fee" : o.duration === "forever" ? "the plan fee while they stay"
    : Number.isSafeInteger(m) && m > 0 ? `the plan fee for ${m} ${m === 1 ? "month" : "months"}` : "the plan fee";
  return { big, on };
}

export function whenText(o, now = new Date()) {
  const s = o?.status;
  if (s === "paused") return "Paused";
  const tz = o?.timezone || undefined;
  if (s === "expired" || s === "archived") return o.ends_at ? `Ended ${date(o.ends_at, true, tz)}` : "Ended";
  if (s === "active") {
    if (!o.ends_at) return "No end date";
    const days = Math.ceil((new Date(o.ends_at).getTime() - now.getTime()) / 86400000);
    return `Ends ${date(o.ends_at, false, tz)}${days >= 0 ? `, in ${days} ${days === 1 ? "day" : "days"}` : ""}`;
  }
  return o?.starts_at ? `Starts ${date(o.starts_at, true, tz)}` : "No dates yet";
}

// Reads that a newer event made old: start() stamps a read, bump() marks a newer row (Refresh) or a switch made here, and
// current(stamp) says whether that read may still be applied (a delayed answer after a bump never is).
export function readGate() {
  let n = 0;
  return { start: () => n, bump: () => { n += 1; }, current: (stamp) => stamp === n };
}

export function claimsBar(o) {
  if (o?.claims === null) return { text: "Claims count unavailable", percent: 0 };
  const n = Number(o?.claims) || 0;
  const max = Number(o?.max_redemptions);
  if (!Number.isSafeInteger(max) || max <= 0) return { text: `${count(n)} claimed, no total limit`, percent: 0 };
  return { text: `${count(n)} of ${count(max)} claimed`, percent: Math.min(100, Math.floor((n * 100) / max)) };
}

// One action per state. Creating, submitting, approving and resuming are a Zella Voice owner's (BIL-1); pausing is
// open to every billing.manage admin (INC-1). Nobody approves their own submission.
export function stateAction(o, { isOwner = false, canManage = false, ownSubmission = false } = {}) {
  switch (o?.status) {
    case "draft": return isOwner ? { action: "submit", label: "Submit", confirm: true } : null;
    case "pending_approval": return isOwner && !ownSubmission ? { action: "approve", label: "Approve", confirm: true } : null;
    case "scheduled": case "active": return isOwner || canManage ? { action: "pause", label: "Pause offer", confirm: true } : null;
    case "paused": return isOwner ? { action: "resume", label: "Resume" } : null;
    case "expired": return isOwner ? { action: "copy", label: "Copy as new" } : null;
    default: return null;
  }
}

// what a confirmation says, for the action it will run (never another action's words)
const CONFIRM = {
  approve: "This approves the offer. It goes live at its start time.",
  pause: "New claims stop until it's resumed. Businesses that already claimed keep their terms.",
};
export function confirmText(action, o = {}) {
  if (action !== "submit") return CONFIRM[action] ?? "";
  if (o?.needs_approval_now === true) return "The terms are then locked and a Zella Voice owner has to approve it.";
  if (o?.needs_approval_now === false) return "The terms are then locked. It goes live at its start time.";
  return "The terms are then locked. If it needs approval, a Zella Voice owner has to approve it; otherwise it goes live at its start time.";
}

// a coupon code's state from the server: true, false, or null when the server didn't say (shown as unknown, UX-1)
export const codeEnabled = (o) => (typeof o?.code_enabled === "boolean" ? o.code_enabled : null);

// offer_claims_page's answer, only when it has a rows list and a total; anything else is an error, never zero (UX-1)
export function claimsPage(a) {
  if (!a || !Array.isArray(a.rows) || !Number.isSafeInteger(a.total) || a.total < 0) return null;
  return a;
}

// ---- New offer (O6)

export const WHO = Object.freeze([
  ["everyone", "Every business", []],
  ["small", "Small businesses", [{ field: "business_size", values: ["small"] }]],
  ["medium", "Medium businesses", [{ field: "business_size", values: ["medium"] }]],
  ["large", "Large businesses", [{ field: "business_size", values: ["large"] }]],
  ["new", "New businesses, never subscribed", [{ field: "customer_status", values: ["new"] }]],
  ["yearly", "Businesses on a yearly plan", [{ field: "billing_interval", values: ["yearly"] }]],
]);
export const ZONES = Object.freeze([["America/New_York", "Eastern time"], ["America/Chicago", "Central time"], ["America/Denver", "Mountain time"],
  ["America/Phoenix", "Arizona time"], ["America/Los_Angeles", "Pacific time"], ["America/Anchorage", "Alaska time"], ["Pacific/Honolulu", "Hawaii time"]]);

// every amount and limit starts blank; nothing is chosen for the owner (BIZ-7)
export const blankNewOffer = () => ({ name: "", coupon: true, code: "", codeOk: "", kind: "percent", amount: "", months: "", who: "",
  start: "", end: "", timezone: "America/New_York", per: "", total: "" });

// the same alphabet as the server's generator: no 0, O, 1, I or L
export const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export function generateCode(rand = Math.random, taken = []) {
  const used = new Set(taken.map((c) => String(c).toUpperCase()));
  for (let tries = 0; tries < 50; tries++) {
    let c = "";
    for (let i = 0; i < 10; i++) c += CODE_ALPHABET[Math.min(CODE_ALPHABET.length - 1, Math.floor(rand() * CODE_ALPHABET.length))];
    if (!used.has(c)) return c;
  }
  return "";
}
// codes ignore case (A6); checked against the codes this page can see only (other pages of offers aren't), and against
// every offer by the database when created, so a pass is never called free everywhere
export function codeCheck(text, taken = []) {
  const code = String(text ?? "").trim().toUpperCase();
  if (!/^[A-Z0-9-]{4,20}$/.test(code)) return { ok: false, code, msg: "Use 4 to 20 letters, numbers or hyphens." };
  if (taken.some((c) => String(c).toUpperCase() === code)) return { ok: false, code, msg: `${code} is already used by another offer. Try another.` };
  return { ok: true, code, msg: `No offer on this page uses ${code}. Create checks every offer.` };
}

const toCents = (t) => {
  const m = /^(\d{1,7})(?:\.(\d{1,2}))?$/.exec(String(t ?? "").trim());
  return m ? Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0")) : null;
};
const whole = (t) => /^\d{1,6}$/.test(String(t ?? "").trim());

export function newOfferErrors(f, taken = []) {
  const e = [];
  if (!String(f.name ?? "").trim()) e.push("a name");
  if (f.coupon && !(f.codeOk && f.codeOk === String(f.code ?? "").trim().toUpperCase() && codeCheck(f.code, taken).ok)) e.push("a checked code");
  if (f.kind === "percent") { const p = percentToBp(f.amount); if (!String(f.amount).trim() || p.bp === null || p.bp < 1) e.push("a percent from 0.01 to 100"); }
  else { const c = toCents(f.amount); if (c === null || c < 1) e.push("a dollar amount"); }
  if (!whole(f.months) || Number(f.months) < 1 || Number(f.months) > 36) e.push("how many months");
  if (!f.who) e.push("who can use it");
  if (!whole(f.per) || Number(f.per) < 1) e.push("uses per business");
  if (String(f.total ?? "").trim() && !whole(f.total)) e.push("total uses as a whole number");
  if (f.start && f.end && f.end < f.start) e.push("an end date after the start");
  return e;
}

// Copy as new: the source offer's terms the form can hold; the code and the dates start blank (new ones are chosen),
// and anything the form can't hold starts blank too, so nothing is chosen for the owner (BIZ-7)
export function copyStart(o) {
  const out = { name: `${o?.name ?? "Offer"} (copy)`, coupon: Boolean(o?.code) };
  const kind = o?.discount_kind ?? o?.discount?.kind;
  const bp = o?.percent_off_bp ?? o?.discount?.percent_off_bp, cents = o?.amount_off_cents ?? o?.discount?.amount_off_minor;
  if (kind === "percent" && Number.isSafeInteger(bp)) { out.kind = "percent"; out.amount = String(bp / 100); }
  else if (kind === "fixed" && Number.isSafeInteger(cents)) { out.kind = "fixed"; out.amount = (cents / 100).toFixed(2); }
  else { out.kind = "percent"; out.amount = ""; }
  out.months = o?.duration === "once" ? "1" : o?.duration === "repeating" && Number.isSafeInteger(o?.duration_months) ? String(o.duration_months) : "";
  const rules = o?.eligibility?.match === "all" && Array.isArray(o.eligibility.rules) ? JSON.stringify(o.eligibility.rules) : null;
  out.who = rules === null ? "" : WHO.find(([, , r]) => JSON.stringify(r) === rules)?.[0] ?? "";
  out.per = Number.isSafeInteger(Number(o?.max_per_business)) && o?.max_per_business !== null ? String(o.max_per_business) : "";
  out.total = Number.isSafeInteger(Number(o?.max_redemptions)) && o?.max_redemptions !== null ? String(o.max_redemptions) : "";
  if (ZONES.some(([z]) => z === o?.timezone)) out.timezone = o.timezone;
  return out;
}

// zella_offer_save's p_data (the same shape the full editor sends)
export function newOfferPayload(f) {
  const months = Number(f.months);
  const rules = (WHO.find(([k]) => k === f.who)?.[2] ?? []).map((r) => ({ ...r, values: [...r.values] }));
  return {
    name: String(f.name).trim(), description: "", internal_note: "",
    offer_type: f.coupon ? "promo_code" : f.kind === "percent" ? "percent_discount" : "fixed_discount",
    discount_kind: f.kind === "percent" ? "percent" : "fixed",
    percent_off_bp: f.kind === "percent" ? percentToBp(f.amount).bp : null,
    amount_off_cents: f.kind === "percent" ? null : toCents(f.amount),
    currency: "usd", duration: months === 1 ? "once" : "repeating", duration_months: months === 1 ? null : months,
    timezone: f.timezone || "America/New_York", start_local: f.start ? `${f.start}T00:00` : "", end_local: f.end ? `${f.end}T23:59` : "",
    max_redemptions: String(f.total ?? "").trim(), max_per_business: String(f.per).trim(),
    code: f.coupon ? String(f.code).trim().toUpperCase() : "", code_case_sensitive: false, stackable: false,
    channels: ["dashboard"], eligibility: { match: "all", rules },
  };
}

// offer_code_switch: off with a reason (5 to 500), back on is the owner's
export function codeSwitchBody(offerId, enabled, note) {
  if (enabled) return { offerId, enabled: true };
  const n = String(note ?? "").trim();
  return n.length >= 5 && n.length <= 500 ? { offerId, enabled: false, note: n } : null;
}

const HOW = { code: "Entered the code", dashboard: "Claimed in the dashboard", admin: "Given by Zella Voice" };
// offer_claims_page rows: who used it. Each row's history is its own charge evidence (a charge that carried it, with
// a whole amount), whatever the payments switch says now; the switch is shown on its own line (PaymentsNote).
export function usedRows(page) {
  return (page?.rows ?? []).map((r) => {
    const m = r.discount_charged;
    const state = r.charged === true && m && Number.isSafeInteger(m.amount_minor) ? `${moneyText(m.amount_minor, m.currency)} taken off a charge` : "Recorded, not taken off any charge";
    return { id: r.redemption_id, businessId: r.business_id, name: r.business_name || "A business", how: HOW[r.source] ?? "Claimed", when: date(r.claimed_at), state };
  });
}
