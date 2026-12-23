// The business's texting registration (US 10DLC), as the business sees it (M10 "Fix the registration", owner decision
// D-93; sql/zella_texting_registration.sql and sql/zella_texting_registration_send_again.sql). The Zella Voice team
// records each step and resubmits by hand; the database decides who may ask and when. These helpers only choose
// words: nothing here says the registration was resubmitted or approved unless Zella Voice recorded it.

export const canSendAgain = (role) => role === "owner" || role === "admin";

// What happens to a text to the business's customers today (sql/zella_texting_sender.sql, zella_text_sender): it goes
// only from the business's own active Zella Voice number, and only once its registration is approved. Otherwise the
// sender gate skips it and keeps the reason (no_own_number or texting_registration_not_approved) on the reminder or
// follow-up. It is never sent from another number or to anyone else: nothing is redirected to the owner, and no notice
// to the owner is built yet (owner decision D-263 adds one; until it ships the card promises none). Alerts to the
// business's own team are separate and still go (CodeAnt on #276).
export const REGISTRATION_INTRO = "The phone carriers must approve your business before your receptionist can text your customers. Until then, texts to your customers aren't sent to anyone: each one is skipped, and the reason is kept.";
export const SEND_AGAIN_CONFIRM = "Zella Voice checks your details and resubmits them to the carriers by hand. Until the carriers approve, texts to your customers aren't sent to anyone: each one is skipped, and the reason is kept.";
// the card's "Texts to customers" line: status is the registration's; hasNumber whether the business has an active
// Zella Voice number and live whether Zella Voice texting is switched on (the platform switch sms_live), both from the
// server (zella_texting_customer_state); null when either couldn't be read, so nothing is promised or denied. Nothing
// is sent while sms_live is off (CodeAnt review of #276, NN-11), and an unread number is never "no active number": row
// security hides the numbers from a member who set up two step sign in and hasn't used it (zella_mfa_required)
export function customerTextsFact(status, hasNumber, live) {
  if (status !== "approved") return "Aren't sent until the carriers approve. Each one is skipped, and the reason is kept.";
  if (hasNumber === false) return "Aren't sent: your business has no active Zella Voice number. Each one is skipped, and the reason is kept.";
  if (hasNumber === true && live === true) return "Sent from your own Zella Voice number, within your rules";
  if (live === false) return "Not sent yet: Zella Voice hasn't switched texting on. Once it does, they go only from your own active Zella Voice number, within your rules.";
  return "Can go only from your own active Zella Voice number, within your rules, and only while Zella Voice texting is switched on. We couldn't check these just now.";
}
// the answer of zella_texting_customer_state ({ data, error } from the client): its two yes or no facts, or null for
// each when the call failed or answered anything else
export function customerState(answer) {
  const d = answer && !answer.error ? answer.data : null;
  const yesNo = (v) => (typeof v === "boolean" ? v : null);
  if (!d || typeof d !== "object" || Array.isArray(d)) return { hasNumber: null, live: null };
  return { hasNumber: yesNo(d.has_active_number), live: yesNo(d.texts_live) };
}

// a database time to microseconds since 1970 (BigInt): JavaScript dates keep only milliseconds, the database keeps
// microseconds, so the fraction beyond milliseconds is read from the text; null when it can't be read
function micros(ts) {
  if (typeof ts !== "string") return null;
  const ms = Date.parse(ts);
  if (!Number.isFinite(ms)) return null;
  const frac = (/\.(\d+)/.exec(ts)?.[1] ?? "").padEnd(6, "0").slice(3, 6);
  return BigInt(ms) * 1000n + BigInt(frac);
}

const LABELS = { not_started: "Not started", submitted: "Waiting for the carriers", approved: "Approved", rejected: "Needs a change" };
export function registrationView(row) {
  const status = row?.status ?? "not_started";
  const label = LABELS[status] ?? "Unknown";
  if (status !== "rejected") return { status, label, carriersSaid: null, requestOpen: false };
  // open only for the rejection the request names (fix_requested_for), as the database decides; never by comparing
  // times (a rejection recorded late can carry an older time, CodeAnt on #276)
  const fix = micros(row.fix_requested_at), rejected = micros(row.rejected_at), answered = micros(row.fix_requested_for);
  // and by the rejection's own number (rejection_seq): two rejections can carry the same time (CodeAnt on #276)
  const seq = (v) => (typeof v === "number" || (typeof v === "string" && /^\d+$/.test(v)) ? String(v) : null);
  const sameRejection = seq(row.rejection_seq) !== null && seq(row.rejection_seq) === seq(row.fix_requested_seq);
  const requestOpen = fix !== null && rejected !== null && answered !== null && answered === rejected && sameRejection;
  return { status, label, carriersSaid: row.rejection_reason ?? null, requestOpen };
}

// an open request, as every member of the business sees it: any owner or admin may have asked, so never "You asked"
// (CodeAnt P3 on #276); `when` is the request's time already in words
export const requestOpenMessage = (when) =>
  `An owner or admin asked Zella Voice to send it again on ${when}. The team will resubmit it to the carriers. The result shows here.`;

// the answer of zella_texting_registration_send_again: changed true means this request reached Zella Voice
export function sentAgainMessage(result) {
  if (!result || typeof result.changed !== "boolean") throw new Error("Zella Voice didn't confirm your request. Refresh to see whether it arrived.");
  return result.changed ? "Sent to Zella Voice. The team will resubmit it to the carriers. The result shows here." : "Zella Voice already has your request. Nothing changed.";
}

const REFUSALS = [
  [/NOT_ALLOWED/, "Only an owner or admin of this business can ask for this. Nothing changed."],
  [/NOT_REJECTED/, "Your registration doesn't need a change right now. Refresh the page. Nothing changed."],
  [/MFA_REQUIRED/, "Enter the code from your authenticator app first: sign out and sign in again. Nothing changed."],
  [/NOT_SIGNED_IN/, "Your session ended. Sign in again, then try again. Nothing changed."],
];
export function sendAgainError(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  const hit = REFUSALS.find(([re]) => re.test(raw));
  return hit ? hit[1] : "We couldn't reach Zella Voice, so we don't know whether your request reached the team. Refresh the page to check.";
}

// why the registration couldn't be shown: never shown as "not started"
export function registrationLoadProblem(error) {
  const raw = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  if (/42P01|PGRST205|42703|PGRST202|does not exist|could not find/i.test(raw)) return { kind: "not_applied", text: "Your texting registration can't be shown yet: it needs a Zella Voice database update." };
  return { kind: "error", text: "Your texting registration couldn't be loaded, so we can't say where your texting registration is." };
}
