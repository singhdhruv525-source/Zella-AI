// The AI and phone admin area (owner decisions AP1 to AP12, AA1 to AA16, MA1; approved mock-up 2 Dec 2026): the pure
// rules behind its seven views. Every fact comes from the server's answer (zella_aiphone_today, zella_live_switches,
// zella_admin_numbers, agents_list and the other reads in sql/ and owner-provision-business/aiphone.ts); these only
// turn it into words, tones and the action a person can ask for. The database decides every action again (NN-6,
// ARC-2), so a button shown here is never the protection (UX-3). Tested in web/tests/aiPhone.test.mjs.
import { LIVE_SWITCHES } from "../copy/liveSwitches.js";
import { settingLabel } from "../copy/settingLabels.js";
import { humanize } from "../copy/labels.js";
import { decideOutcome, failureText, listOrNull } from "../copy/secondPerson.js";
import { formatCount, formatMonthDay } from "../lib/format.js";

// ---------- views and addresses ----------
export const VIEWS = [["today", "Today"], ["numbers", "Numbers"], ["receptionists", "Receptionists"], ["calls", "Calls"],
  ["quality", "Quality"], ["switches", "Switches"]];
const VIEW_KEYS = new Set(VIEWS.map(([k]) => k));
export const viewOf = (sub) => (typeof sub === "string" && VIEW_KEYS.has(sub) ? sub : "today");
export const viewPath = (view) => (view === "today" || !VIEW_KEYS.has(view) ? "/ai-phone" : `/ai-phone/${view}`);

// The old AI receptionists and Voice and numbers addresses open the view that has them now (saved links keep working).
const LEGACY_VOICE = { numbers: "numbers", calls: "calls", routing: "receptionists" };
// the Providers view left AI and phone for the Providers page (owner, 16 Dec 2026); its voice parts are on Vapi's page
const PROVIDERS_NOW = "/providers/vapi";
export function legacyTarget(pathname) {
  const parts = String(pathname ?? "").split("/").filter(Boolean);
  if (parts[0] === "agents" && parts.length === 1) return viewPath("receptionists");
  if (parts[0] === "ai-phone" && parts[1] === "providers" && parts.length === 2) return PROVIDERS_NOW;
  if (parts[0] !== "voice") return null;
  if (parts[1] === "providers") return PROVIDERS_NOW;
  return viewPath(LEGACY_VOICE[parts[1]] ?? "today");
}

// ---------- small words ----------
const n = (v) => formatCount(v) || "0";
const plural = (v, one, many = `${one}s`) => `${n(v)} ${v === 1 ? one : many}`;
const isNum = (v) => typeof v === "number" && Number.isFinite(v);
const cap = (s) => (s ? s.charAt(0).toUpperCase() + s.slice(1) : s);

// "5 min", "2 h", "3 days": how long something has waited, short enough for a row.
export function ageText(since, now = Date.now(), minutes = null) {
  const mins = isNum(minutes) ? minutes : Math.floor((now - Date.parse(since)) / 60000);
  if (!Number.isFinite(mins) || mins < 0) return "";
  if (mins < 60) return `${mins} min`;
  const hours = Math.floor(mins / 60);
  if (hours < 48) return `${hours} h`;
  return `${Math.floor(hours / 24)} days`;
}
// "5 hours ago", "2 days ago": in a sentence.
function agoText(since, now) {
  const mins = Math.floor((now - Date.parse(since)) / 60000);
  if (!Number.isFinite(mins) || mins < 0) return "";
  if (mins < 1) return "just now";
  if (mins < 60) return `${plural(mins, "minute")} ago`;
  const hours = Math.floor(mins / 60);
  if (hours < 48) return `${plural(hours, "hour")} ago`;
  return `${plural(Math.floor(hours / 24), "day")} ago`;
}

const switchThing = (key) => LIVE_SWITCHES[key]?.thing ?? (key === "setup_test_calls_live" ? "Setup test calls" : cap(humanize(String(key ?? "").replace(/_(live|enabled)$/, ""))));
export const switchName = switchThing;

// ---------- Waiting for you (Today) ----------
// Which view each kind of waiting item belongs to: the badges on the row of views.
const KIND_VIEW = { number_order: "numbers", number_move: "numbers", ai_rollout: "receptionists", wrong_fact: "quality", switch_on: "switches", stop_ask: "switches" };
const items = (today) => (Array.isArray(today?.waiting?.items) ? today.waiting.items : []);

export function viewBadges(today) {
  const out = {};
  for (const it of items(today)) {
    const v = KIND_VIEW[it?.kind];
    if (v && it.can_decide === true) out[v] = (out[v] ?? 0) + 1;
  }
  return out;
}

// Why the person looking can't decide this one, in words (AA1, AA2).
export function approverNote(item, me) {
  if (item?.can_decide) return "";
  if (item?.mine) return "You asked for this, so the other Zella Voice owner approves.";
  if (!me) return "Only the two Zella Voice owners approve.";
  return "You approved this or can't decide it. The other Zella Voice owner decides.";
}

const ORDER_WORD = { purchase: "Buy", release: "Release" };
const KIND_LABEL = { number_order: "Number order", number_move: "Number move", switch_on: "Switch on", stop_ask: "Ask to stop", ai_rollout: "Platform AI change", wrong_fact: "Wrong fact" };

export function waitingCard(item, { me = null, now = Date.now() } = {}) {
  const what = String(item?.what ?? "");
  const biz = item?.business_name;
  let title = cap(what), decide = null, open = null, word = "";
  if (item?.kind === "number_order") {
    const m = what.match(/^(\w+) of the number ending (\d{4})$/);
    title = m ? `${ORDER_WORD[m[1]] ?? cap(m[1])} the number ending ${m[2]}${biz ? ` for ${biz}` : ""}` : cap(what);
    decide = "number_order_decide";
  } else if (item?.kind === "number_move") {
    const m = what.match(/^move the number ending (\d{4}) to (.+)$/);
    title = m ? `Move the number ending ${m[1]}${biz ? ` from ${biz}` : ""} to ${m[2]}` : cap(what);
    decide = "number_move_decide";
  } else if (item?.kind === "switch_on") {
    const key = what.replace(/^switch on /, "");
    title = `Switch on ${switchThing(key)} ${biz ? `for ${biz} only` : "for every business"}`;
    decide = "live_switch_decide"; word = "ON";
  } else if (item?.kind === "stop_ask") {
    title = `Asked to stop: ${switchThing(what.replace(/^switch off /, ""))}${biz ? ` for ${biz}` : ""}`;
    open = "switches";
  } else if (item?.kind === "ai_rollout") {
    const m = what.match(/^approve for (one pilot|every business): (.+)$/);
    title = m ? `Platform AI change to ${m[1] === "one pilot" ? "one pilot business" : "every business"}: ${settingLabel(m[2])}` : cap(what);
    open = "receptionists";
  } else if (item?.kind === "wrong_fact") {
    title = `A sampled call${biz ? ` at ${biz}` : ""} gave a wrong fact`;
    open = "quality";
  }
  const hours = isNum(item?.waiting_hours) ? item.waiting_hours : Math.floor((now - Date.parse(item?.created_at)) / 3600000);
  const ago = agoText(item?.created_at, now);
  return {
    id: item?.id, kind: item?.kind, kindLabel: KIND_LABEL[item?.kind] ?? "Request", title, decide, open, word,
    canDecide: Boolean(decide) && item?.can_decide === true,
    asked: item?.asked_by_email ? `Asked by ${item.asked_by_email}${ago ? `, ${ago}` : ""}.` : ago ? `Raised ${ago}.` : "",
    note: approverNote(item, me),
    waitingLong: hours >= 48 ? `Waiting ${Math.floor(hours / 24)} days. You're both reminded again; nothing approves itself.` : "",
  };
}

// ---------- the four hero numbers ----------
function compare(rate, previous) {
  if (!isNum(previous)) return "Not enough calls the 24 h before to compare";
  const d = Math.round((rate - previous) * 10) / 10;
  if (d === 0) return "Same as the 24 h before";
  return `${d > 0 ? "Up" : "Down"} ${Math.abs(d).toFixed(1)} points vs the 24 h before`;
}

export function heroTiles(hero, asOf) {
  if (!hero) return [];
  const asOfLine = asOf ? `As of ${asOf}` : "";
  const a = hero.answer_rate ?? {}, f = hero.failed_calls ?? {}, t = hero.tool_p95 ?? {};
  const answer = a.not_enough || !isNum(a.rate)
    ? { key: "answer", label: "Answered, last 24 h", value: null, grey: "Not enough calls yet", lines: [`${n(a.calls)} so far; a rate shows from ${n(a.minimum ?? 20)}.`, asOfLine].filter(Boolean), warn: false, view: "calls" }
    : { key: "answer", label: "Answered, last 24 h", value: `${a.rate}%`, lines: [`${n(a.answered)} of ${n(a.calls)} calls that reached Zella Voice.`, compare(a.rate, a.previous_rate), asOfLine].filter(Boolean),
      warn: isNum(a.previous_rate) && a.previous_rate - a.rate > 2, view: "calls" };
  const failed = { key: "failed", label: "Calls that failed, last 24 h", value: n(f.count ?? 0),
    lines: [f.count ? (f.top_reason ? `Most: ${failureWords(f.top_reason)}` : "No reason recorded") : "No failed calls", asOfLine].filter(Boolean), warn: false, view: "calls" };
  const tools = t.not_enough || !isNum(t.p95_ms)
    ? { key: "tools", label: "Tool response, 95th percentile", value: null, grey: "Not enough tool calls yet", lines: [`${n(t.tool_calls)} so far; a time shows from ${n(t.minimum ?? 100)}.`, asOfLine].filter(Boolean), warn: false, view: "calls" }
    : { key: "tools", label: "Tool response, 95th percentile", value: `${n(t.p95_ms)} ms`, bar: Math.min(t.p95_ms / ((t.target_ms ?? 800) * 2), 1),
      lines: [`${t.within_target ? "Within" : "Over"} the ${n(t.target_ms ?? 800)} ms target. ${n(t.failed ?? 0)} of ${n(t.tool_calls)} tool calls failed.`, asOfLine].filter(Boolean),
      warn: t.within_target === false, view: "calls" };
  const count = hero.numbers_needing_attention ?? 0;
  const numbers = { key: "numbers", label: "Numbers needing attention", value: n(count),
    lines: [count ? "Not linked to voice, or still active on a closed business" : "Every number is linked", asOfLine].filter(Boolean), need: count > 0, warn: false, view: "numbers" };
  return [answer, failed, tools, numbers];
}

// ---------- Needs attention ----------
const ATTENTION = {
  emergency_not_acknowledged: { word: "Emergency", tone: "red", action: "Open call", view: "calls",
    sentence: (it) => `No one acknowledged the emergency call in ${n(it.minutes)} min. On call was alerted again.` },
  number_not_linked: { word: "Not linked to voice", tone: "amb", action: "Open number", view: "numbers",
    sentence: () => "An active number isn't linked to voice, so callers reach no one." },
  number_on_closed_business: { word: "On a closed business", tone: "amb", action: "Open number", view: "numbers",
    sentence: () => "The business is closed and its number is still active, so it is still billed." },
};
export function attentionRow(item, now = Date.now()) {
  const k = ATTENTION[item?.kind] ?? { word: cap(humanize(item?.kind ?? "")), tone: "amb", action: "Open", view: "today", sentence: () => "" };
  return { id: item?.id, word: k.word, tone: k.tone, title: item?.business_name ?? "No business", sentence: k.sentence(item ?? {}),
    age: ageText(item?.since, now, item?.minutes ?? null), action: k.action, view: k.view };
}

// ---------- Numbers ----------
// One main status for a number, worst first (design 2.5), from zella_admin_numbers' row: the same conditions the
// server's attention list uses.
export function numberStatus(row) {
  if (row?.status === "active" && (row.business_state === "cancelled" || row.business_state === "suspended"))
    return { word: "On a closed business", tone: "amb", sentence: "The business is closed or suspended and the number is still active, so it is still billed." };
  if (row?.status === "paused") return { word: "Paused", tone: "grey", sentence: "Paused on purpose. Callers go to the business's fallback number, else hear a short message." };
  if (row?.status === "active" && !row.vapi_linked) return { word: "Not linked to voice", tone: "amb", sentence: "Active, but the voice provider doesn't know this number. Callers reach no one." };
  if (!row?.agent) return { word: "No receptionist", tone: "amb", sentence: "The business has no AI receptionist to answer this number." };
  if (row?.business_state === "setup") return { word: "In setup", tone: "grey", sentence: "The business is still being set up." };
  return { word: "Working", tone: "ok", sentence: "Linked to voice, with a receptionist." };
}

export function numberChips(overview, orders) {
  const a = overview?.numbers_active, p = overview?.numbers_paused;
  return [
    { key: "all", label: "All", count: isNum(a) && isNum(p) ? a + p : null, status: null },
    { key: "active", label: "Active", count: isNum(a) ? a : null, status: "active" },
    { key: "paused", label: "Paused", count: isNum(p) ? p : null, status: "paused" },
    { key: "orders", label: "Orders and moves", count: isNum(orders) ? orders : null, status: null },
  ];
}

// The actions the number panel offers. The server refuses what the role or the state doesn't allow either way.
export function numberPanelActions(row, { manage }) {
  // sql/zella_number_moves.sql: preparing a move needs telephony.manage, like pausing and releasing
  if (!manage) return [];
  return [row?.status === "paused" ? { key: "resume", label: "Resume" } : { key: "pause", label: "Pause" }, { key: "move", label: "Prepare a move" },
    { key: "release", label: "Release", disabled: row?.status === "paused" ? "" : "Pause the number first, then release it." }];
}

// zella_number_move_cancel: the person who prepared it, the owner or the partner, while it is prepared or approved. A
// stale approved move (the number changed hands) can then be cleared instead of blocking new moves (MOVE_OPEN).
export function moveCanCancel(m, { approver = false, email = "" } = {}) {
  if (m?.status !== "prepared" && m?.status !== "approved") return false;
  if (typeof m.can_cancel === "boolean") return m.can_cancel;
  return Boolean(approver) || (Boolean(email) && m.prepared_by_email === email);
}

// The words of the number move confirmation: each names the action it sends (number_move_cancel, _complete, _decide).
// Canceling keeps its own words, never "Decline", and its dismiss button reads "Go back" so two buttons never say "Cancel".
export function moveDialogWords(d) {
  if (d?.cancel) return { title: "Cancel the move", confirmLabel: "Cancel the move", cancelLabel: "Go back", danger: true, reason: true };
  if (d?.complete) return { title: "Complete the move", confirmLabel: "Complete", cancelLabel: "Cancel", danger: false, reason: false };
  if (d?.approve) return { title: "Approve the move", confirmLabel: "Approve", cancelLabel: "Cancel", danger: false, reason: true };
  return { title: "Decline the move", confirmLabel: "Decline", cancelLabel: "Cancel", danger: true, reason: true };
}

// What the page says after "Complete the move" (D-272): the server cancels a move whose receiving business was paused
// or canceled after approval and answers { status: "cancelled", cancelled_because: "DESTINATION_CLOSED" }, so "Moved"
// only for a completed move; an answer that says neither is never read as moved.
export function moveCompleteWords(r) {
  if (r?.status === "completed") return "Moved. The number is paused at the new business until it is set up there.";
  if (r?.status === "cancelled") return "Not moved. The business getting the number is paused or canceled, so the move was canceled and the number stays where it is.";
  return "The answer didn't say whether it moved. Check the move's status in the list.";
}

// ---------- Receptionists ----------
export function receptionistStatus(a, available = true) {
  if (!available || typeof a?.live !== "boolean") return { word: "Unknown", tone: "grey" };
  if (a.answering) return { word: "Answering", tone: "ok" };
  if (a.live) return { word: "Live, no calls 7 days", tone: "amb" };
  return { word: "Not live", tone: "grey" };
}
export const RECEPTIONIST_FILTERS = {
  all: () => true, answering: (a) => a.answering === true, quiet: (a) => a.live === true && a.answering !== true,
  off: (a) => a.live !== true, missing: (a) => a.checks?.knowledge === false,
};
export function receptionistChips(agents) {
  const list = Array.isArray(agents) ? agents : [];
  return [["all", "All"], ["answering", "Answering"], ["quiet", "Live, no calls 7 days"], ["off", "Not live"], ["missing", "Missing knowledge"]]
    .map(([key, label]) => ({ key, label, count: list.filter(RECEPTIONIST_FILTERS[key]).length }));
}

// ---------- Switches ----------
const GROUPS = [
  ["Calls and AI", ["calls_live", "call_intel_live", "knowledge_ai_live", "voice_samples_live", "vapi_deletion_live", "call_reconcile_live"]],
  ["Phone", ["number_orders_enabled", "setup_test_calls_live", "provider_checks_live"]],
  ["Texts and email", ["sms_live", "email_live", "reviews_live", "review_ai_live", "text_suggestions_live", "spam_workflow_live", "spam_ai_live"]],
];
const SWITCH_HELP = {
  setup_test_calls_live: "Test calls to a business's own number during setup. Every call is logged.",
  provider_checks_live: "While off, provider health shows as unknown.",
  number_orders_enabled: "Approved orders wait until this is on.",
};
export function switchGroups(d) {
  if (!d || !Array.isArray(d.switches)) return [];
  const waiting = new Set((d.requests ?? []).filter((r) => r.status === "requested").map((r) => r.key));
  const asked = new Set((d.stop_asks ?? []).filter((s) => !s.business_id).map((s) => s.key));
  const row = (s) => {
    let action = null;
    // off for a switch that is on, or off with a request waiting to turn it on: switching off cancels it (review 6182355085)
    if (d.can_turn_off && (s.on || waiting.has(s.key))) action = { kind: "off", label: "Turn off" };
    else if (s.on && d.can_ask_stop && !asked.has(s.key)) action = { kind: "ask_stop", label: "Ask to stop" };
    else if (!s.on && d.can_request && !waiting.has(s.key)) action = { kind: "request", label: "Ask to turn on" };
    const since = !s.set ? "Never set, so it is off" : s.updated_at ? `${s.on ? "On" : "Off"} since ${formatMonthDay(s.updated_at)}` : "";
    return { key: s.key, name: switchThing(s.key), help: SWITCH_HELP[s.key] ?? "", on: Boolean(s.on), word: s.on ? "On" : "Off", tone: s.on ? "on" : "off", since,
      action, tag: !s.on && waiting.has(s.key) ? "Request waiting" : s.on && asked.has(s.key) ? "Asked to stop" : "" };
  };
  const used = new Set();
  const groups = GROUPS.map(([title, keys]) => {
    const rows = d.switches.filter((s) => keys.includes(s.key)).map((s) => { used.add(s.key); return row(s); });
    return { title, rows };
  });
  groups.push({ title: "Other", rows: d.switches.filter((s) => !used.has(s.key)).map(row) });
  return groups.filter((g) => g.rows.length);
}
// The count line over the switches: null when the answer has no switch list (shown as an error, never as 0 switches);
// waiting is null when the answer has no request list.
export function switchSummary(d) {
  if (!d || !Array.isArray(d.switches)) return null;
  const on = d.switches.filter((s) => s?.on === true).length;
  return { listed: d.switches.length, on, off: d.switches.length - on,
    waiting: Array.isArray(d.requests) ? d.requests.filter((r) => r?.status === "requested").length : null };
}
// The lists beside the switches, each as the server sent it or null when it is missing: a missing list is shown as
// unavailable, never as "nobody asked", "nothing waiting" or "full service" (UX-1).
export function switchLists(d) {
  return { asks: listOrNull(d, "stop_asks"), messageOnly: listOrNull(d, "message_only"), requests: listOrNull(d, "requests") };
}
// What a decision on a waiting switch request did, from the server's answer (decideOutcome, one source for the words).
// A first yes waits for the other approver; an answer this page doesn't know is never reported as done (NN-11).
export function switchDecideWords(r, approve) {
  if (!approve && r?.status === "rejected") return "Declined. Nothing was changed.";
  return decideOutcome(r);
}
// What an ask to stop did: the server says when someone had already asked, and both are alerted again.
export function askStopWords(r) {
  return r?.repeated ? "Someone had already asked. Yours is recorded too, and the two Zella Voice owners were alerted again. Nothing has stopped yet."
    : "Sent to the two Zella Voice owners. Nothing has stopped yet.";
}
// A failed cancel is an error, and says "Nothing was changed" only for a server refusal, once (failureText, UX-10).
export function cancelFailWords(e) {
  return failureText(e, "The request couldn't be canceled.");
}

// "Stop something": the first switch that is on and that this person can turn off or ask to stop.
export function stopTarget(d) {
  if (!d?.can_turn_off && !d?.can_ask_stop) return null;
  return (d?.switches ?? []).find((s) => s.on)?.key ?? null;
}

// ---------- Quality ----------
export function emergencyAck(row) {
  if (isNum(row?.acknowledged_after_minutes)) {
    const m = row.acknowledged_after_minutes;
    return m <= 15 ? { word: `In ${m} min`, tone: "ok" } : { word: `In ${m} min, later than 15`, tone: "amb" };
  }
  if (isNum(row?.waiting_minutes)) {
    const m = row.waiting_minutes;
    return m > 15 || row.times_alerted > 0 ? { word: `Not yet, ${m} min. On call alerted again.`, tone: "red" } : { word: `Not yet, ${m} min`, tone: "amb" };
  }
  if (row?.resolved) return { word: "Resolved", tone: "ok" };
  return { word: "Unknown", tone: "grey" };
}
export function emergencyCounts(e) {
  const late = Number(e?.late ?? 0);
  return { value: n(e?.total ?? 0), line: e?.total ? `${n(late)} not acknowledged within 15 min` : "None this week", need: late > 0 };
}

export const VERDICTS = [["right", "Right"], ["wrong_fact", "Wrong fact"], ["should_take_message", "Should have taken a message"], ["other", "Other"]];
const VERDICT_LINE = { right: "right", wrong_fact: "wrong fact", should_take_message: "should have taken a message", other: "other" };
// A missing count is "Not available", never "0 of 0"; without verdict counts (call_samples) no detail line is made up.
export function sampleTile(s) {
  if (!isNum(s?.total)) return { value: null, bar: null, line: "" };
  const total = s.total, reviewed = Number(s?.reviewed ?? 0);
  const parts = VERDICTS.map(([k]) => [k, s?.by_verdict?.[k]]).filter(([, v]) => v).map(([k, v]) => `${n(v)} ${VERDICT_LINE[k]}`);
  return { value: `${n(reviewed)} of ${n(total)}`, bar: total ? reviewed / total : 0, line: !total ? "No samples this week yet" : parts.join(", ") };
}
export function gapBars(rows) {
  const list = Array.isArray(rows) ? rows : [];
  const max = Math.max(1, ...list.map((r) => Number(r.open_gaps) || 0));
  return list.map((r) => ({ label: r.industry, count: Number(r.open_gaps) || 0, share: (Number(r.open_gaps) || 0) / max, text: `${n(r.open_gaps)} open` }));
}

// ---------- Calls ----------
export function failureWords(code) {
  if (!code) return "";
  return cap(humanize(String(code).replace(/[-_]+/g, " ")));
}
export function callResult(row) {
  if (row?.transfer_status === "failed" || row?.transfer_status === "no_one_available") return { word: "Transfer didn't connect", tone: "amb" };
  // "Answered" only from the server's flag (zella_call_answered, D-286); a picked-up call still going is in progress
  if (row?.status === "completed") return row.answered === true ? { word: "Answered", tone: "ok" } : row.answered === false ? { word: "Not answered", tone: "grey" } : { word: "Ended", tone: "grey" };
  if (row?.status === "failed") return { word: "Failed", tone: "red" };
  if (row?.status === "missed") return { word: "Missed", tone: "amb" };
  return { word: "In progress", tone: "grey" };
}
// "completed" filters the status (the call ended normally), which is not the same as answered (D-286)
export const CALL_FILTERS = [["all", "All"], ["completed", "Completed"], ["failed", "Failed"], ["missed", "Missed"], ["inbound", "Inbound"], ["outbound", "Outbound"]];
export const periodWords = (days) => (days === 1 ? "last 24 hours" : `last ${n(days)} days`);
export function callFilterArgs(key) {
  return {
    p_status: key === "completed" || key === "missed" ? key : null,
    p_failed_only: key === "failed",
    p_direction: key === "inbound" || key === "outbound" ? key : null,
  };
}

// ---------- Platform AI changes (AA4) ----------
const STEP_LABELS = ["Evaluation passes", "Either owner approves", "One pilot business", "5% for 48 h", "Approved again", "Every business"];
const AT = { proposed: 1, approved_for_pilot: 2, pilot: 2, canary: 3, held: 3, awaiting_owner: 4, approved_all: 6, done: 6, completed: 6 };
export function rolloutSteps(r) {
  let at = AT[r?.status] ?? 0;
  if (r?.status === "proposed" && !r?.evaluation?.passed) at = 0;
  return STEP_LABELS.map((label, i) => ({ label, state: i < at ? "ok" : i === at ? (r?.status === "held" ? "bad" : "now") : "todo" }));
}
// Open until it is approved for every business, rejected or canceled (sql/zella_ai_rollouts.sql).
const ROLLOUT_CLOSED = new Set(["approved_all", "rejected", "cancelled", "done", "completed"]);
export const rolloutOpen = (r) => Boolean(r?.status) && !ROLLOUT_CLOSED.has(r.status);
// The open platform AI changes, or null when the server's answer has no rollout list: shown as unavailable, never as
// "No platform AI change is open" (UX-1).
export function openRollouts(d) {
  const list = listOrNull(d, "rollouts");
  return list ? list.filter(rolloutOpen) : null;
}
// zella_ai_rollout_cancel: the proposer, the owner or the partner, while it is open. The server's can_cancel wins when sent.
export function rolloutCanCancel(r, { approver = false, email = "" } = {}) {
  if (!rolloutOpen(r)) return false;
  if (typeof r.can_cancel === "boolean") return r.can_cancel;
  return Boolean(approver) || (Boolean(email) && r.proposed_by_email === email);
}
export function rolloutApproval(r, runnerBuilt) {
  if (!r?.can_approve) return { show: false, enabled: false, why: "" };
  if (r.status === "proposed" && !r.evaluation?.passed) {
    if (!r.evaluation && !runnerBuilt) return { show: true, enabled: false, why: "Not built yet: no evaluation runner, so nothing can pass and no change can be approved." };
    if (r.evaluation) return { show: true, enabled: false, why: `The latest evaluation failed ${n(r.evaluation.failed)} of ${n(r.evaluation.cases)} cases.` };
    return { show: true, enabled: false, why: "No evaluation is recorded for this value yet." };
  }
  return { show: true, enabled: true, why: "" };
}

// ---------- Providers ----------
const MONEY = (currency) => new Intl.NumberFormat("en-US", { style: "currency", currency, minimumFractionDigits: 2, maximumFractionDigits: 2 });
// { USD: 12140.8 } -> "$12,140.80". Empty when nothing is priced: never "$0.00" for unknown.
export function moneyText(map) {
  if (!map || typeof map !== "object") return "";
  const parts = Object.entries(map).filter(([, v]) => v != null && v !== "" && isNum(Number(v))).map(([c, v]) => { try { return MONEY(c).format(Number(v)); } catch { return `${v} ${c}`; } });
  return parts.join(" and ");
}
// A minutes tile from one usage_summary read: a missing number is "Not available", never 0, and numbers kept from an
// earlier read after a failed refresh say so (UX-1).
const READ_GREY = { loading: "Loading", refused: "Not for your role", not_installed: "Not available yet" };
export function usageTile(r) {
  const v = r?.data?.voice;
  if (!r?.data || !isNum(Number(v?.minutes)) || v?.minutes == null) return { value: null, grey: READ_GREY[r?.status] ?? "Not available", lines: [] };
  const lines = [v.calls != null && isNum(Number(v.calls)) ? `${n(Number(v.calls))} calls answered by AI` : "Calls not available"];
  if (r.status === "stale") lines.push(`Refresh failed. As of ${r.asOf || "an earlier read"}, may be out of date.`);
  return { value: n(Number(v.minutes)), grey: undefined, lines };
}
const PROVIDER_KEYS = ["TELNYX_API_KEY", "VAPI_API_KEY"];
export function keyRows(configuration) {
  return (Array.isArray(configuration) ? configuration : []).filter((c) => PROVIDER_KEYS.includes(c.key))
    .sort((a, b) => a.key.localeCompare(b.key))
    .map((c) => ({ key: c.key, label: c.label, state: c.set ? "Added" : "Not added", tone: c.set ? "ok" : "grey" }));
}
export function providerCards(overview, keys) {
  const rows = Array.isArray(overview?.providers) ? overview.providers : [];
  const live = overview?.checks_live === true;
  const card = (key, name, role) => {
    const h = rows.find((r) => r.provider === key);
    let word = "Unknown", tone = "grey", detail = live ? "No check has run yet." : "Provider checks are off, so health is unknown.";
    if (live && h) {
      word = h.ok ? "Working" : "Down"; tone = h.ok ? "ok" : "red"; detail = h.ok ? "" : String(h.detail ?? "");
    }
    return { key, name, role, word, tone, detail, checked_at: live ? h?.checked_at ?? null : null, last_ok_at: h?.last_ok_at ?? null,
      key_state: keys?.[key] ? "Key added" : "Key not added" };
  };
  return [card("vapi", "Vapi", "Voice provider"), card("telnyx", "Telnyx", "Phone carrier"),
    { key: "speech", name: "Speech provider", role: "Speech provider", word: "Unknown", tone: "grey", detail: "Its name is set in settings. Zella Voice doesn't check it yet.", key_state: "No check exists yet" },
    { key: "model", name: "AI model provider", role: "AI model provider", word: "Unknown", tone: "grey", detail: "Its name is set in settings. Zella Voice doesn't check it yet.", key_state: "No check exists yet" }];
}

// ---------- reads (used by aiphone/useRead.js) ----------
// No answer is a failure, never an empty success. A refusal never keeps the earlier answer on screen ("Not for your
// role" wins). Any other failed refresh keeps the last good answer for the same filters, shown as stale.
export function readSuccess(prev, { key, depsKey, data, now }) {
  if (data == null) return readFailure(prev, { key, depsKey, error: "The server sent no answer. Nothing was changed.", refused: false, notInstalled: false });
  return { key, depsKey, data, error: "", refused: false, notInstalled: false, okAt: now };
}
export function readFailure(prev, { key, depsKey, error, refused, notInstalled }) {
  const keep = !refused && prev?.depsKey === depsKey;
  return { key, depsKey, data: keep ? prev.data : null, error, refused, notInstalled, okAt: keep ? prev.okAt : null };
}
