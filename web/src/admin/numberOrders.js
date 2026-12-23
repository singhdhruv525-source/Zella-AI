// Number orders (AI and phone > Providers; Voice & numbers before AP1): words for each state and why ordering is off. Pure: tested in
// tests/numberOrders.test.mjs.

import { formatPhone } from "../lib/format.js";

export const ORDER_STATUS = {
  requested: ["Waiting for an owner", "warning"], approved: ["Approved", "neutral"], placing: ["Being placed", "neutral"],
  completed: ["Done", "success"], failed: ["Failed", "danger"], needs_check: ["Check at Telnyx", "danger"],
  rejected: ["Rejected", "neutral"], cancelled: ["Canceled", "neutral"],
};
export const ORDER_KIND = { purchase: "Buy", release: "Release" };

// Why buying is off, in the order the owner fixes it; empty when it is on. The server refuses either way.
export function ordersBlocked(o) {
  if (!o) return "";
  if (!o.telnyx || !o.vapi) return "Not connected yet. The Telnyx and Vapi keys aren't both added on the server.";
  // the switch's own name stays in the hover tip of the Numbers page, never in the sentence (UX-10)
  if (!o.enabled) return "Buying numbers is switched off. A Zella Voice owner switches it on in AI and phone, Numbers.";
  return "";
}

// Who may do what with one order, as offered on the page (the database decides again).
// An order that needs a check is closed by an owner with what the provider's dashboard shows (nothing is sent).
export function orderActions(row, { you, owner, manage, blocked }) {
  // the server's own answer wins here too (the owner or the partner may record the outcome); without it, only an owner
  const resolve = row?.status === "needs_check" && (typeof row.can_resolve === "boolean" ? row.can_resolve : Boolean(owner));
  if (row?.status !== "requested") return { approve: false, reject: false, cancel: false, resolve };
  // the server's own answer (sql/zella_number_order_approvers.sql: the owner or the partner, never the requester) wins
  const decide = typeof row.can_decide === "boolean" ? row.can_decide : Boolean(owner) && row.requested_by !== you;
  return { approve: decide && !blocked, reject: decide, cancel: Boolean(manage) && (row.requested_by === you || Boolean(owner)), resolve };
}

// Zella Voice's own setup test line (owner, 14 Dec 2026), in words: found in Vapi by its name, never a business's number.
export function testLineView(t, { owner = false } = {}) {
  if (t === undefined || t === null) return { tone: "neutral", word: "Couldn't check", detail: "The test line couldn't be read. Nothing was changed.", action: null };
  if (!t.e164) {
    return { tone: "neutral", word: "Not found yet", action: owner ? "Find in Vapi" : null,
      detail: "Import the number in Vapi with the label Zella Voice test line, then find it here. It places setup test calls only." };
  }
  return { tone: t.vapi_linked ? "success" : "warning", word: t.vapi_linked ? "Ready" : "Not linked",
    detail: `${formatPhone(t.e164)}, linked in Vapi${t.credential_known ? "; numbers bought later are added to Vapi with the same key" : ""}. It places setup test calls only.`,
    action: owner ? "Find again" : null };
}

// What an approve or a recorded outcome did, in words: the order's own words first, then, for a purchase for a
// business, what happened to that business's messaging profile (owner-provision-business providers.ts,
// messagingAfterPurchase; CodeAnt on #823). The order's outcome is never changed by it.
export function orderDoneWords(r, said) {
  if (r?.checking) return "Telnyx didn't confirm this purchase yet. Zella Voice is checking and won't buy it twice. This order shows the result, and the owners get an alert if a person has to look.";
  const m = r?.messaging;
  if (!m || typeof m !== "object") return said;
  if (m.numbers_error) return `${said} ${m.numbers_error}`;
  if (m.status === "creating" && m.error) return `${said} ${m.error}`;
  if (m.status === "failed") return `${said} This business's messaging profile wasn't made. Open the business's Phone tab: Texting says why and can try again.`;
  const missing = [...(m.numbers_not_found ?? []), ...(m.numbers_refused ?? []), ...(m.numbers_unchecked ?? [])].length;
  // a number that left this business (moved, paused or released) while it was put on the profile sits on this
  // business's profile at Telnyx, so the profile isn't ready for it: it is put on from the business that has it now
  const left = Array.isArray(m.numbers_left_business) ? m.numbers_left_business.length : 0;
  const parts = [];
  if (missing) parts.push(`${missing === 1 ? "1 of the business's numbers wasn't" : `${missing} of the business's numbers weren't`} put on its messaging profile. Open the business's Phone tab: Texting shows what's left to do.`);
  if (left) parts.push(left === 1
    ? "1 of the business's numbers left it while it was being put on its messaging profile. Put it on a messaging profile from the business that has it now."
    : `${left} of the business's numbers left it while they were being put on its messaging profile. Put them on a messaging profile from the business that has them now.`);
  if (parts.length) return `${said} ${parts.join(" ")}`;
  return `${said} The business's messaging profile is ready.`;
}

// The business's own numbers for the number panel: given by the page (the Phone tab), or read by the panel itself in
// setup (business_detail), which can finish after the order read or fail. Only a read that succeeded for this business
// and this reread (at) makes them known; until then the panel never offers a main number, and a failed read (or numbers
// that weren't available) says so (CodeAnt 4921430245; the same as #832).
export function panelNumbers({ given, read, at }) {
  if (given !== undefined) return { known: true, failed: false, rows: given };
  if (!read || read.at !== at) return { known: false, failed: false, rows: undefined };
  if (read.failed || !Array.isArray(read.rows)) return { known: false, failed: true, rows: undefined };
  return { known: true, failed: false, rows: read.rows };
}

// A failed number search in the product's words: the server passes Telnyx's own details on a 502 (and a lost answer
// names the error), so only our own refusals (4xx: the area code, ordering off, not connected) keep their words
// (CodeAnt on #832)
export function searchFailedWords(e) {
  const status = Number(e?.status);
  if (status >= 400 && status < 500 && typeof e?.message === "string" && e.message.trim()) return e.message;
  return "Numbers couldn't be searched right now. Try again, or try another area code.";
}

// A replacement of the business's own main number (owner, 15 Dec 2026): asked for from the Numbers page's buy dialog
// once a business is chosen, with a reason of 5 to 300 characters (the database checks it again,
// REPLACEMENT_REASON_REQUIRED). Nothing for a release, a purchase for no business, or when not ticked.
export const REPLACEMENT_REASON_WORDS = "Say why the business's number is being replaced, in 5 to 300 characters.";
// the reason box's cap, in characters as the check and the database count them (the browser's maxLength counts UTF-16
// units, so an emoji would use two)
export const capReason = (v) => [...String(v ?? "")].slice(0, 300).join("");
export function replacementFields(f, buy) {
  if (!buy || !f?.businessId || !f.replace) return {};
  const reason = String(f.replaceReason ?? "").trim();
  const chars = [...reason].length;   // characters as the database counts them (char_length), not UTF-16 units
  if (chars < 5 || chars > 300) throw new Error(REPLACEMENT_REASON_WORDS);
  return { replacement: true, replacementReason: reason };
}

// One business's way to its own Zella Voice number, for Create Business (Phone and integrations) and the business's
// Phone tab (owner, 14 Dec 2026): picked and asked, approved by a second Zella Voice owner, then bought, linked to the AI
// receptionist and assigned (sql/zella_number_order_assign.sql). The newest purchase for this business decides; an
// active number of its own is done whatever the orders say. Each step is [title, detail, done|current|attention|todo].
const CLOSED = { rejected: "The last request was rejected.", cancelled: "The last request was canceled.", failed: "The last purchase failed at Telnyx." };
export function businessNumberProgress({ businessId, orders, numbers }) {
  // ids compared in lowercase: an id typed or passed in capitals is the same business (CodeAnt on #832)
  const me = String(businessId ?? "").toLowerCase();
  const purchases = (Array.isArray(orders) ? orders : []).filter((o) => o?.kind === "purchase" && me !== "" && String(o.business_id ?? "").toLowerCase() === me)
    .sort((a, b) => String(b.created_at ?? "").localeCompare(String(a.created_at ?? "")));
  // what each number was bought for, by its newest order: one an extra (add-on) or location order bought is not the
  // business's own number, even on the main location (CodeAnt on #832)
  const boughtFor = new Map();
  for (const o of purchases) if (o.e164 && !boughtFor.has(o.e164)) boughtFor.set(o.e164, o.purpose ?? "main");
  // only the business's own (main location's) numbers: one of another location says main: false (CodeAnt on #829)
  const nums = (Array.isArray(numbers) ? numbers : []).filter((n) => n?.main !== false && (boughtFor.get(n?.e164) ?? "main") === "main");
  const active = nums.find((n) => n?.status === "active");
  // the business's own (main) number orders only: an extra (add-on) or location number order never stands in for it
  // (owner, 14 Dec 2026); an order listed before purpose existed counts as main, as before
  const mine = purchases.filter((o) => (o.purpose ?? "main") === "main");
  const o = mine[0] ?? null;
  const num = (e) => formatPhone(e) || "the number";
  const step = (state1, state2, state3, d3 = "Added to the AI receptionist and to this business", asked = o) => [
    ["Picked and asked", asked ? `${num(asked.e164)} asked for` : "Pick a free number and ask to buy it", state1],
    ["Approved", "By a second Zella Voice owner, never the one who asked", state2],
    ["Bought, linked and assigned", d3, state3],
  ];
  if (active) {
    // the steps speak of the active number: its own purchase (newest first), never one for another number (CodeAnt on
    // numberOrders.js); without one it was assigned by hand
    const own = mine.find((x) => x.e164 === active.e164) ?? null;
    const s = step("done", "done", "done", `${num(active.e164)} is this business's number`, own);
    if (!own) { s[0][1] = "Assigned on Numbers by an admin"; s[1][1] = "Not needed for a number assigned by hand"; }
    return { stage: "assigned", canAsk: false, order: own, number: active, note: "", steps: s };
  }
  if (nums.length > 0) {
    return { stage: "attention", canAsk: false, order: o, note: "",
      steps: step("done", "done", "attention", `${num(nums[0].e164)} is assigned but not active (${nums[0].status ?? "unknown"})`) };
  }
  if (!o || CLOSED[o.status]) {
    return { stage: "none", canAsk: true, order: o, note: o ? CLOSED[o.status] : "", steps: step("current", "todo", "todo") };
  }
  if (o.status === "requested") return { stage: "waiting", canAsk: false, order: o, note: "", steps: step("done", "current", "todo") };
  if (o.status === "approved" || o.status === "placing") {
    return { stage: "buying", canAsk: false, order: o, note: "", steps: step("done", "done", "current", "Being bought at Telnyx") };
  }
  // where the numbers aren't loaded (setup), a completed purchase is bought; its assignment can still fail (an alert),
  // and only the business's own numbers prove it, so it is never shown as done here (CodeAnt on #821)
  if (o.status === "completed" && !Array.isArray(numbers)) {
    return { stage: "bought", canAsk: false, order: o, note: "",
      steps: step("done", "done", "current", `${num(o.e164)} bought. Its assignment to this business shows on the Phone tab`) };
  }
  // needs a check at Telnyx, or bought but not assigned: a person finishes it, never shown as done
  const why = o.status === "needs_check" ? "Check at Telnyx: an owner records what happened" : "Bought, but not assigned to this business yet";
  return { stage: "attention", canAsk: false, order: o, note: "", steps: step("done", "done", "attention", why) };
}

// Keep their number (owner-approved mock-up create-phone-forward, 14 Dec 2026): the forwarding steps. The first follows
// the business's own Zella Voice number (p: businessNumberProgress); the owner's instructions, their forwarding and the
// test call come with the forwarding check and stay "Not yet" until it is built: nothing here claims more.
export function forwardingSteps(p) {
  const o = p?.order;
  const picked = o?.e164 ? formatPhone(o.e164) : "";
  const first = p?.stage === "assigned" ? ["done", p.steps[2][1]]
    : p?.stage === "none" ? ["current", "Pick a free number above and ask to buy it"]
    : p?.stage === "waiting" ? ["current", `${picked || "The number"} picked, waiting for approval`]
    : [p?.stage === "attention" ? "attention" : "current", p?.steps?.[2]?.[1] ?? ""];
  return [
    ["Zella Voice number", first[1], first[0]],
    ["Instructions to the owner", "The codes for their phone company", "todo"],
    ["Owner turns on forwarding", "At their phone company", "todo"],
    ["Test call passed", "A setup test call to their own number; then forwarding is verified", "todo"],
  ];
}
