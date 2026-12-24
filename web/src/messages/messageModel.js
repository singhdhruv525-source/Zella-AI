// The Messages page's rules, pure (web/tests/messages.test.mjs).
import { formatDay, formatTime, todayInput } from "../businessTime.js";
import { addDays, nameOr } from "../home/homeReads.js";
import { sendReason } from "../copy/sendReasons.js";


// Words written for everyone (by the server, or copy/sendReasons.js), in this business's own: its receptionist's name, and
// what it calls its customers.
export function ownWords(text, { receptionist, client = "customer", clients = "customers" }) {
  const like = (was, word) => (was[0] === was[0].toUpperCase() ? word[0].toUpperCase() + word.slice(1) : word);
  return String(text ?? "").replace(/\b(?:the|your) AI(?: receptionist)?\b/gi, () => receptionist)
    .replace(/\bcustomers\b/gi, (w) => like(w, clients))
    .replace(/\b(?:(an?) )?(customer)\b/gi, (_, a, w) => (a ? `${like(a, /^[aeiou]/i.test(client) ? "an" : "a")} ` : "") + like(w, client));
}

export const CHANNEL = {
  sms: ["sms", "Text"], email: ["mail", "Email"], messenger: ["forum", "Messenger"], instagram: ["photo_camera", "Instagram"],
  whatsapp: ["chat", "WhatsApp"], webchat: ["forum", "Website chat"], other: ["forum", "Message"],
};
export const channelOf = (key) => CHANNEL[key] ?? CHANNEL.other;
export const conversationWords = (key) => (key === "sms" ? "Text messages" : key === "email" ? "Emails" : `${channelOf(key)[1]} messages`);

export const isUnread = (c) => Boolean(c.last_inbound_at) && (!c.last_read_at || new Date(c.last_inbound_at) > new Date(c.last_read_at));
// someone asked for a person, or a person took over, and nobody has answered since (conversations.waiting: the To do list)
export const needsPerson = (c) => Boolean(c.waiting && c.handover_at);

// Who a conversation is with, in a list: never a phone number (it can be read over a shoulder).
export const listName = (name, { failed = false, linked = true } = {}) => nameOr(name, failed && linked ? "Name unavailable" : linked ? "No name yet" : "Unknown contact");

// When, in the business's own zone. In a list: today's time, "Yesterday", or the day. In a conversation: the day too, unless
// it is today.
export function listTime(at, tz, now = new Date()) {
  if (!at) return "";
  const day = todayInput(tz, new Date(at)), today = todayInput(tz, now);
  return day === today ? formatTime(at, tz) : day === addDays(today, -1) ? "Yesterday" : formatDay(at, tz);
}
export const messageTime = (at, tz, now = new Date()) => (todayInput(tz, new Date(at)) === todayInput(tz, now) ? formatTime(at, tz) : `${formatDay(at, tz)}, ${formatTime(at, tz)}`);

// ---------- The open conversation ----------
// It is read on its own as well as with the list, so moving the list to another page never drops or ages it. Only
// updated_at orders two copies of it: equal or unknown versions favor the conversation's own read.
const newer = (a, b) => {
  const at = Date.parse(a?.updated_at), bt = Date.parse(b?.updated_at);
  return Number.isFinite(at) && Number.isFinite(bt) && at > bt;
};
export function openRow(kept, own, listed) {
  const row = own && !newer(kept, own) ? own : kept;
  return row && newer(listed, row) ? listed : row ?? null;
}
// Messages already on screen stay when a refresh or "Show earlier" brings more; each once, oldest first.
export const mergeMessages = (kept, more) => [...new Map([...kept, ...more].map((m) => [m.id, m])).values()]
  .sort((a, b) => new Date(a.created_at) - new Date(b.created_at) || (a.created_at < b.created_at ? -1 : a.created_at > b.created_at ? 1 : a.id < b.id ? -1 : 1));

// The team's notes and the calls with this person among the messages, by time. more: earlier messages aren't loaded, so neither are the
// notes and calls from then.
export function threadItems(messages, notes, more, calls = []) {
  const from = more && messages.length ? new Date(messages[0].created_at) : null, since = (rows) => rows.filter((r) => !from || new Date(r.created_at) >= from);
  return mergeMessages(messages, [...since(notes).map((n) => ({ ...n, note: true })), ...since(calls).map((c) => ({ ...c, call: true }))]);
}

// ---------- Choices on top ----------
// To do, All and Spam are the list the server pages; Suggested and Failed have their own. The four addresses the pages had still open
// it: /inbox and /messages the list, /drafts Suggested, /failed Failed.
export const LIST_TABS = ["todo", "all", "spam"];
export const tabPage = (tab) => (tab === "suggested" ? "drafts" : tab === "failed" ? "failed" : "inbox");
export const pageTab = (page, list = "todo") => (page === "drafts" ? "suggested" : page === "failed" ? "failed" : list);
export const CHANNELS = [["all", "All channels"], ["sms", "Texts"], ["email", "Emails"], ["social", "Social"]];
// What this person sees (section 27): suggestions need a role that can write, what failed a manager or above. To do's number is the
// menu's own (conversations.waiting). basic: the database file isn't there yet, so there is no spam list.
export function tabsFor({ role, todo, suggested, failed, spam, basic = false }) {
  const manager = ["owner", "admin", "manager"].includes(role);
  return [
    { key: "todo", label: "To do", count: todo ?? 0, noun: "waiting" },
    { key: "all", label: "All", count: 0 },
    (manager || role === "staff") && { key: "suggested", label: "Suggested", count: suggested ?? 0, noun: "to check" },
    manager && { key: "failed", label: "Failed", count: failed ?? 0, noun: "not sent" },
    !basic && { key: "spam", label: "Spam", count: spam ?? 0, noun: "to check" },
  ].filter(Boolean);
}

// One row's words in a list: what it came to, never more than one badge.
export function rowBadge(c, { receptionist, assignee }) {
  if (c.spam === "review") return ["Needs review", "warning"];
  if (c.spam) return ["Spam", "neutral"];
  if (c.status === "closed") return ["Done", "neutral"];
  if (c.priority === "urgent") return ["Urgent", "danger"];
  if (needsPerson(c)) return assignee ? [`Assigned to ${assignee.split(" ")[0]}`, "info"] : ["Needs a person", "danger"];
  if (c.waiting) return ["Needs a reply", "warning"];
  if (c.ai_handled) return [`Handled by ${receptionist}`, "success"];
  return ["Answered", "neutral"];
}

// Who answers the open conversation, and what the receptionist does in it (D-369). It answers texts only.
//   { who: "siva" | "person" | "team" | "done", label, more, tone }
export function answering(c, { receptionist, assignee }) {
  const only = ["sms", "email"].includes(c.channel) ? `${receptionist} suggests replies only.` : "";
  if (c.status === "closed") return { who: "done", label: "Done", more: "", tone: "neutral" };
  if (c.ai_handled) return { who: "siva", label: `Handled by ${receptionist}`, more: "Sending a message takes over the conversation.", tone: "success" };
  if (c.assigned_to) return { who: "person", label: `Assigned to ${assignee ?? "a team member"}`, more: only, tone: "info" };
  return c.handover_at && c.waiting ? { who: "person", label: "Waiting for a person", more: only, tone: "warning" } : { who: "team", label: "Handled by your team", more: only, tone: "neutral" };
}

// How many texts the phone companies count a message as: 160 letters, or 70 once it has an emoji or a letter outside their basic
// alphabet; a longer one is cut in parts of 153, or 67. The line that says how to stop can add one, so it is "at least".
const BASIC = /^[@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&'()*+,\-./0-9:;<=>?¡A-ZÄÖÑÜ§¿a-zäöñüà^{}\\[~\]|€]*$/;
export function textParts(text) {
  const basic = BASIC.test(text), size = basic ? text.length + (text.match(/[\^{}\\[~\]|€]/g)?.length ?? 0) : text.length;
  const [one, part] = basic ? [160, 153] : [70, 67];
  return size <= one ? 1 : Math.ceil(size / part);
}
export const lengthHint = (text) => { const n = textParts(text); return text.length < 100 && n === 1 ? "" : `${text.length.toLocaleString("en-US")} characters${n > 1 ? `, counts as at least ${n} texts` : ""}`; };

// ---------- What became of a message we sent ----------
// A new text written outside contact hours waits (D-373): "Scheduled for 9:00 AM tomorrow", on the business's clock. Null once
// that time is here, or when nothing holds it.
export function goesAt(after, tz, now = new Date()) {
  const at = after ? new Date(after) : null;
  if (!at || Number.isNaN(at.getTime()) || at <= now || !tz) return null;
  const day = todayInput(tz, at), today = todayInput(tz, now);
  return `Scheduled for ${formatTime(at, tz)}${day === today ? " today" : day === addDays(today, 1) ? " tomorrow" : `, ${formatDay(at, tz)}`}`;
}
// What the person is told right after pressing Send. Nothing is scheduled while that channel isn't live.
export const sentWords = (answer, { what, tz, live, now }) => {
  const at = live === false ? null : goesAt(answer?.send_after, tz, now);
  return at ? `${what} s${at.slice(1)}.` : `${what} queued to send.`;
};
// A message and the text or email it became are written in one transaction, so they carry the same moment; the AI's also
// names its text. live: is that channel sending at all (zella_messaging_status)? null while unknown. log: that channel's
// records, newest first, or null when they couldn't be read; since: older ones than this weren't read. Not known: null.
export function deliveryOf(m, { log = [], since = null, live = null, tz, now = new Date() } = {}) {
  if (m.sender_type === "customer" || m.sender_type === "system" || !log || (since && new Date(m.created_at) < new Date(since))) return null;
  const row = log.find((r) => r.direction !== "inbound" && (m.metadata?.sms_id ? r.id === m.metadata.sms_id : r.created_at === m.created_at));
  const waiting = () => ({ text: live === false ? "Not sent: not live yet" : goesAt(row?.metadata?.send_after ?? m.metadata?.send_after, tz, now) ?? "Waiting to be sent", tone: "" });
  if (!row) return m.metadata?.delivery === "queued" ? waiting() : null;
  if (row.status === "delivered") return { text: "Delivered", tone: "" };
  if (row.status === "sent") return { text: "Sent", tone: "" };
  if (row.status === "queued" && row.metadata?.send_unknown) return { text: "Delivery not confirmed", tone: "warning" };
  if (row.status === "queued") return waiting();
  if (row.status === "dry_run") return { text: "Not sent: not live yet", tone: "warning" };
  if (row.status === "blocked") return { text: "Not sent: this person can't be contacted this way", tone: "danger" };
  if (row.status === "failed") return { text: `Not sent. ${sendReason(row.metadata?.error ?? row.metadata?.reason)}`, tone: "danger" };
  return null;
}

// ---------- Sending ----------
// A send that got no answer (no network: supabase-js answers status 0; or a gateway error) may have worked. It is asked for
// again with the same id, which the server counts once (sql/zella_crm_messages.sql); it is never called failed.
export const sendOutcome = ({ error, status } = {}) => (!error ? "sent" : /^[0-9A-Z]{5}$/.test(error.code ?? "") || /^PGRST/.test(error.code ?? "") || (status >= 400 && status < 500 && status !== 408) ? "refused" : "unsure");
const SEND_WORDS = {
  OPTED_OUT: "This person asked not to be contacted this way. Nothing was sent.",
  NO_RECIPIENT: "There's no phone number or email address to send this to. Nothing was sent.",
  MESSAGE_TOO_LONG: "This text is too long. Shorten it to 1,600 characters or fewer.",
  TEXTING_PAUSED: "Texting is paused for your business. Nothing was sent. Contact Zella Voice.",
  NO_ALLOWED_TIME: "The business's contact hours never fall in this person's daytime, so this text can't be scheduled. Call or email them instead.",
  CHANNEL_NOT_SUPPORTED: "Replies aren't available for this kind of conversation.",
};
export const sendWords = (error, explain) => SEND_WORDS[Object.keys(SEND_WORDS).find((k) => String(error?.message ?? "").includes(k))] ?? explain(error);

// After a try that got no answer, only these say for certain that the earlier one didn't go either: the server looks for it
// first (a lost role or session, checked before that, says nothing about it).
export const provesNotSent = (error) => ["OPTED_OUT", "MESSAGE_TOO_LONG", "NOT_RECORDED", "NO_ALLOWED_TIME", "TEXTING_PAUSED"].some((k) => String(error?.message ?? "").includes(k));

// Half typed messages, kept while the CRM is open: leaving a conversation, a tab or the page never loses one, nor one that
// is still being sent. In this browser tab's memory only, by person and business, so nobody else is ever shown them.
//   { body, subject, ..., request (the send's id), state: "sending" | "unsure", error }
const drafts = new Map();
const watching = new Set();
const EMPTY = Object.freeze({});
const warn = (event) => event.preventDefault();   // the browser asks before closing over one
export const draftKey = (...parts) => parts.join("|");
export const readDraft = (key) => drafts.get(key) ?? EMPTY;
export const watchDrafts = (fn) => { watching.add(fn); return () => watching.delete(fn); };
const tell = () => { for (const fn of watching) fn(); if (typeof window !== "undefined") window[drafts.size ? "addEventListener" : "removeEventListener"]("beforeunload", warn); };
export function saveDraft(key, value) {
  const next = { ...readDraft(key), ...value };
  if (Object.values(next).some((v) => (typeof v === "string" ? v.trim() : v))) drafts.set(key, next); else drafts.delete(key);
  tell();
}
export const clearDraft = (key) => { if (drafts.delete(key)) tell(); };

// Sends what is written under key, once. send(request) makes the call. No answer: tried again with the same id, then kept,
// locked, for Check again. Returns { result: "sent", data } | { result: "refused", error } | { result: "unsure" } | null (busy).
const pause = (ms) => new Promise((done) => setTimeout(done, ms));
export async function sendDraft(key, send, { words = String, newId = () => crypto.randomUUID(), waits = [1500, 4000] } = {}) {
  const d = readDraft(key);
  if (d.state === "sending") return null;
  const request = d.request ?? newId();
  let unsure = d.state === "unsure";
  saveDraft(key, { request, state: "sending", error: "" });
  for (let n = 0; ; n++) {
    let answer;
    try { answer = await send(request); } catch (error) { answer = { error, status: 0 }; }
    const out = sendOutcome(answer);
    if (out === "sent") { clearDraft(key); return { result: "sent", data: answer.data }; }
    if (out === "refused" && (!unsure || provesNotSent(answer.error))) {
      saveDraft(key, { request: null, state: "", error: words(answer.error) });
      return { result: "refused", error: answer.error };
    }
    unsure = true;
    if (out === "refused" || n >= waits.length) { saveDraft(key, { state: "unsure" }); return { result: "unsure" }; }
    await pause(waits[n]);
  }
}

// ---------- Consent, as the database reads it (zella_consent_latest) ----------
// a customer's own records, and those of their number and address (someone who opted out before they were a customer)
export function consentRows(person) {
  const digits = String(person.phone ?? "").replace(/\D/g, "").slice(-10), email = String(person.email ?? "").toLowerCase();
  return [`customer_id.eq.${person.id}`, digits && `phone_digits.eq.${digits}`, email && `email_lower.eq."${email.replace(/[\\"]/g, "\\$&")}"`].filter(Boolean).join(",");
}
// The newest record of each channel; at the same moment the opt out. An opt in dated in the future, or after the merge that
// brought it in, doesn't count; an opt out always does.
export function latestConsents(rows, now = Date.now()) {
  const at = (r) => Date.parse(r.recorded_at), out = (r) => r.status === "opted_out";
  const counts = (r) => out(r) || (at(r) <= now && !(r.evidence?.merged_at && !(at(r) <= Date.parse(r.evidence.merged_at))));
  const latest = {};
  for (const r of (rows ?? []).filter(counts).sort((a, b) => at(b) - at(a) || out(b) - out(a))) latest[r.channel] ??= r.status;
  return latest;
}

// { call, sms, email }: each channel read by itself, so many records of one never push out another's opt out. Throws when a read
// fails, or was cut short before a record that counts: a caller never takes either for "no opt out".
const CONSENTS = 50;
export async function readConsents(client, businessId, person, now = Date.now()) {
  if (!person) return null;
  const reads = await Promise.all(["call", "sms", "email"].map(async (channel) => {
    const { data, error } = await client.from("contact_consents").select("channel, status, recorded_at, evidence").eq("business_id", businessId).eq("purpose", "transactional")
      .eq("channel", channel).or(consentRows(person)).order("recorded_at", { ascending: false }).order("status", { ascending: false }).limit(CONSENTS);
    if (error) throw error;
    const latest = latestConsents(data, now);
    if (!latest[channel] && data?.length === CONSENTS) throw new Error("The consent records were cut short.");
    return latest;
  }));
  return Object.assign({}, ...reads);
}

// ---------- Consent, in words ----------
// flags: the customer's own switches; latest: the newest consent record for the channel, or null.
export function consentWords(channel, person, latest) {
  if (!person || !["sms", "email"].includes(channel)) return "";
  const what = channel === "sms" ? "texts" : "emails";
  if (person.do_not_contact || (channel === "sms" ? person.do_not_sms : person.do_not_email) || latest === "opted_out") return `Opted out of ${what}`;
  return latest === "opted_in" ? `Agreed to ${what}` : "";
}
