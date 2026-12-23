// The Zella Voice Help chat on the person's side (D-341, ARCHITECTURE §10.22): its calls to the server and the pure
// rules the window follows (tested in tests/helpChat.test.mjs). The database decides everything that matters
// (sql/zella_support_chat.sql): who reads what, card numbers, when the team is called. These only say how a chat is
// drawn and worded.

import { formatInstant, viewerZone, zoneDay } from "../lib/time.js";
import { RECEPTIONIST } from "../receptionistName.js";

export const GREETING = "Hi, I'm the Zella Voice assistant. Ask me anything about Zella Voice.";
export const HINT = "Questions? I'm the Zella Voice assistant. Ask me anything.";
export const WAIT = "Usually 5 to 10 minutes.";
export const SAFETY = "Never send card numbers or passwords here.";
// the quick chips under the greeting (owner, 21 Dec 2026): none of them offers a person
export const CHIPS = [`What does ${RECEPTIONIST} do?`, "Which plan fits me?", "Why is my card held?", "I'm stuck on this step"];

// how often the window asks for new messages when live updates aren't there (open, and closed for the unread dot)
export const POLL_OPEN_MS = 4000, POLL_CLOSED_MS = 20000;
// the same sign-up request failing this many times in a row calls the team (critical: repeated error)
export const FAILURES_TO_ESCALATE = 3;

// the server's refusals, in words with what to do
const ERRORS = {
  RATE_LIMITED: "That's a lot of messages at once. Wait a minute and try again.",
  BAD_MESSAGE: "Messages can be up to 2000 characters.",
  NOT_AVAILABLE: "Zella Voice Help isn't available right now. Try again later.",
  NO_CHAT: "This chat is closed. Start a new chat to keep going.",
};
export function chatError(e) {
  const m = String(e?.code || e?.message || "");
  const code = Object.keys(ERRORS).find((k) => m.includes(k));
  return code ? ERRORS[code] : "Your message wasn't sent. Check your connection and try again.";
}

// the header's line under "Zella Voice Help"
export function headerLine(chat) {
  if (!chat) return "AI assistant";
  if (chat.status === "closed") return "Closed";
  if (chat.status === "team") return `${chat.with || "Someone"} from Zella Voice is here`;
  if (chat.status === "waiting") return "Connecting to the Zella Voice team";
  return "AI assistant";
}

// messages by their order, each once (a live update and a poll may bring the same one)
export function mergeMessages(list, more) {
  const byId = new Map();
  for (const m of [...(list || []), ...(more || [])]) if (m && m.id) byId.set(m.id, m);
  return [...byId.values()].sort((a, b) => Number(a.seq) - Number(b.seq));
}

// the unread dot: a message from the assistant, the team or the chat after the last one the person saw
export function unreadCount(messages, seenSeq) {
  return (messages || []).filter((m) => m.kind !== "customer" && Number(m.seq) > Number(seenSeq || 0)).length;
}

// the buttons under a message, as the screen shows them (only the kinds the database lets through)
const STEP_LABEL = { account: "Account", consent: "Your calls", business: "Business", teach: `Teach ${RECEPTIONIST}`, voice: "Receptionist",
  plan: "Plan", review: "Review", pay: "Payment", setup: "Setup" };
export function actionButtons(actions, { chatStatus } = {}) {
  const out = [];
  for (const a of Array.isArray(actions) ? actions : []) {
    if (a?.kind === "connect_team" && chatStatus === "assistant") out.push({ kind: "connect_team", label: "Connect me to the Zella Voice team", icon: "support_agent", primary: true });
    else if (a?.kind === "go_step" && STEP_LABEL[a.step]) out.push({ kind: "go_step", step: a.step, label: `Go to ${STEP_LABEL[a.step]}`, icon: "arrow_forward" });
    else if (a?.kind === "open_plans") out.push({ kind: "go_step", step: "plan", label: "Compare the plans", icon: "arrow_forward" });
  }
  return out;
}

// US time for a message in the person's own zone, "2:39 PM"; a day other than today adds the date
export function messageTime(at, now = new Date(), zone = viewerZone()) {
  const d = new Date(at);
  if (Number.isNaN(d.getTime())) return "";
  const time = formatInstant(d, zone, { style: "time" });
  return zoneDay(d, zone) === zoneDay(now, zone) ? time : `${formatInstant(d, zone, { style: "monthDay" })}, ${time}`;
}

// failures of sign-up requests (signupApi.js reports them): the same request failing FAILURES_TO_ESCALATE times in a row
// asks the chat to call the team; a success of that request starts its count again
export function createFailureCounter(limit = FAILURES_TO_ESCALATE) {
  const counts = new Map();
  return {
    fail(name) { const n = (counts.get(name) || 0) + 1; counts.set(name, n); if (n >= limit) { counts.set(name, 0); return true; } return false; },
    ok(name) { counts.delete(name); },
  };
}
export const FAILURE_EVENT = "zv-signup-request";
export function reportRequest(name, ok) {
  try { window.dispatchEvent(new CustomEvent(FAILURE_EVENT, { detail: { name, ok } })); } catch { /* no window: tests */ }
}

// --- the server
async function rpc(fn, args = {}) {
  const { supabase } = await import("../supabase");
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw Object.assign(new Error(error.message || "request failed"), { code: error.message || null });
  return data;
}
export const chatMine = () => rpc("zella_support_chat_mine");
export const chatOpen = (step) => rpc("zella_support_chat_open", { p_step: step ?? null });
export const chatSend = (text, step) => rpc("zella_support_chat_send", { p_body: text, p_step: step ?? null });
export const chatEscalate = (reason) => rpc("zella_support_chat_escalate", { p_reason: reason });
export const chatClose = () => rpc("zella_support_chat_close");
export const chatRate = (chatId, rating) => rpc("zella_support_chat_rate", { p_chat_id: chatId, p_rating: rating });
// the assistant's answer: the support-assistant function finds the person's own chat; a failure is quiet (the chat
// still has the message, and the database calls the team after two failed answers)
export async function askAssistant() {
  const { supabase } = await import("../supabase");
  const { data, error } = await supabase.functions.invoke("support-assistant", { body: {} });
  if (error) throw new Error("assistant unavailable");
  return data;
}

// The chat window as a dialog (CodeAnt on #930). On a phone it fills the screen and is modal: Tab and Shift+Tab stay
// inside it. trapFocus(event, container) moves focus round from the last control to the first and back.
export const FOCUSABLE = 'a[href], button:not([disabled]), input:not([disabled]), textarea:not([disabled]), select:not([disabled]), [tabindex]:not([tabindex="-1"])';
export function trapFocus(e, container) {
  if (e?.key !== "Tab" || !container) return false;
  const items = [...container.querySelectorAll(FOCUSABLE)];
  if (!items.length) { e.preventDefault(); return true; }
  const first = items[0], last = items[items.length - 1], active = container.ownerDocument?.activeElement;
  if (e.shiftKey && (active === first || active === container)) { e.preventDefault(); last.focus(); return true; }
  if (!e.shiftKey && active === last) { e.preventDefault(); first.focus(); return true; }
  return false;
}
// a phone: the chat fills the screen (the window's sm breakpoint, 640px)
export const isPhoneWidth = () => { try { return globalThis.matchMedia?.("(max-width: 639px)").matches ?? false; } catch { return false; } };
