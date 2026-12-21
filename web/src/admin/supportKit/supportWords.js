// The Support page's plain rules and words (owner, 20 Dec 2026), kept apart from the components so tests can read them.
export const TAP = "tw:min-h-[var(--zella-tap-min)]";

// A reply to the business waits this long with Undo before it is sent (owner: "Send, with 10 s undo").
export const REPLY_UNDO_MS = 10000;
// A phone number as its last 4 digits ("+15550100123" -> "…0123"), the same as zella_admin_mask; an already masked
// number stays as it is. Support access masks on the page too, so it never depends on the database release (#879).
export const phoneLast4 = (p) => {
  const digits = String(p ?? "").replace(/\D/g, "");
  return digits ? `…${digits.slice(-4)}` : "";
};
// the store key of a reply waiting for its Undo window: never a ticket's own key, so a quick Assign or Resolve on the
// same ticket is never mistaken for it
export const replyKey = (ticketId) => `reply:${ticketId}`;
export const secondsLeft = (deadline, now = Date.now()) => Math.max(0, Math.ceil((deadline - now) / 1000));
export const replyCountdownText = (s) => (s > 1 ? `Sending to the business in ${s} seconds` : s === 1 ? "Sending to the business in 1 second" : "Sending to the business now");

// Support access (sql/zella_support_access.sql, applied): what can be opened from a ticket. Recordings, never.
export const ACCESS_AREAS = [["transcripts", "Call transcripts"], ["contact_details", "Customer contact details"]];
export const areaText = (key) => ACCESS_AREAS.find(([k]) => k === key)?.[1] ?? "This area";
export const ACCESS_PAGE = 50;   // zella_support_access_read gives at most 50 rows a view

// The reason the business's owners read in their email: 10 to 300 characters, counted as the database counts them
// (spaces at either end trimmed). Empty when it is fine.
export function reasonProblem(reason) {
  const n = String(reason ?? "").trim().length;
  if (n < 10) return "Write a reason of at least 10 characters. The business's owners read it.";
  if (n > 300) return "Keep the reason to 300 characters or fewer.";
  return "";
}

// The database's refusals in words; never its codes.
const ACCESS_WORDS = {
  MFA_REQUIRED: "Support access needs your two step sign in. Sign out, then sign in again with your authenticator code.",
  REASON_REQUIRED: "Write a reason of 10 to 300 characters. The business's owners read it.",
  INVALID_AREAS: "Choose call transcripts, customer contact details, or both.",
  TICKET_REQUIRED: "This ticket isn't one of this business's tickets any more. Reload the page.",
  TICKET_CLOSED: "Support access opens only from an open ticket. Reopen the ticket first.",
  NOT_ALLOWED: "Your admin role can't open support access, or this access was opened by someone else.",
  ACCESS_ENDED: "This support access has ended. Open it again from the ticket if you still need it.",
  AREA_NOT_OPEN: "This access doesn't cover that. Open support access again and choose it.",
  NOT_FOUND: "This support access wasn't found. Reload the page.",
  NOT_SIGNED_IN: "You're signed out. Sign in again.",
};
export function accessRefusal(error) {
  const raw = String(error?.message ?? error ?? "").trim();
  const code = raw.split(":")[0].trim();
  if (ACCESS_WORDS[code]) return ACCESS_WORDS[code];
  if (/could not find the function|PGRST202/i.test(raw)) return "Support access isn't available yet. Ask the Zella Voice team to finish the support update.";
  if (/failed to fetch|network/i.test(raw)) return "Couldn't reach the server. Check your connection and try again.";
  return "That didn't work. Try again.";
}

// An open grant is shown only while it lasts: closed, or past its end, it is over (the database refuses reads then too).
export const grantOpen = (grant, now = Date.now()) => Boolean(grant && !grant.closed && Date.parse(grant.expires_at) > now);

// A person a ticket can be assigned to: their email, or plain words; never their user id.
export const assigneeText = (a) => a?.name || a?.email || "A staff member without an email";

// The status tabs: the open ones first, then Waiting too long, then each status, then All.
export const ticketMatches = (t, status) => status === "all" ? true : status === "overdue" ? t.overdue === true
  : status === "active" ? ["open", "in_progress"].includes(t.status) : t.status === status;

// "First reply within 4 business hours, Monday to Friday 9 AM to 5 PM Eastern Time (New York)." from the platform's
// support hours (tickets_list supportHours); nothing until they are known.
const DAY = ["", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];
const clock = (hm) => {
  const [h, m] = String(hm).split(":").map(Number);
  if (!Number.isFinite(h) || !Number.isFinite(m)) return "";
  const ap = h < 12 ? "AM" : "PM", h12 = h % 12 || 12;
  return m ? `${h12}:${String(m).padStart(2, "0")} ${ap}` : `${h12} ${ap}`;
};
const dayRange = (days) => {
  const d = [...new Set(days)].filter((n) => n >= 1 && n <= 7).sort();
  if (!d.length) return "";
  const run = d.every((n, i) => i === 0 || n === d[i - 1] + 1);
  return run && d.length > 2 ? `${DAY[d[0]]} to ${DAY[d[d.length - 1]]}` : d.map((n) => DAY[n]).join(", ");
};
export function supportHoursText(h, zoneText) {
  if (!h || !Array.isArray(h.days)) return "";
  const n = Number(h.first_response_hours);
  const goal = Number.isFinite(n) ? `First reply within ${n} business ${n === 1 ? "hour" : "hours"}` : "";
  const when = [dayRange(h.days), clock(h.start) && clock(h.end) ? `${clock(h.start)} to ${clock(h.end)}` : "", zoneText].filter(Boolean).join(" ");
  return goal ? `${goal}${when ? `, ${when}` : ""}.` : "";
}
