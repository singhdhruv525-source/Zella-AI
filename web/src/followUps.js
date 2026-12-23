// The profile's follow up words (BusinessProfile.jsx's timeline and Follow ups list). A follow up says how it goes out:
// followup_tasks.channel is call (the default), sms or email (CodeAnt on #682). One skipped during a payment pause
// reads "Paused: plan payment needed", with the status "Paused", never "Done" (R12d, paymentStop.js).
import { NOT_SENT, PAYMENT_PAUSED, pausedForPayment } from "./paymentStop.js";

export const PAUSED_STATUS = "Paused";

// [will, is doing, noun, Noun] per channel
const CHANNEL = {
  call: ["call", "calling", "call", "Call"],
  sms: ["text", "texting", "text", "Text"],
  email: ["email", "emailing", "email", "Email"],
};

export function followLabel(f, stop) {
  if (pausedForPayment(f, stop)) return PAYMENT_PAUSED;
  // the state couldn't be read: a message_only skip is "Not sent", as followStatus says (CodeAnt on #887)
  if (stop?.unknown && f?.outcome === "message_only") return NOT_SENT;
  const [will, doing, noun, Noun] = CHANNEL[f.channel] ?? CHANNEL.call;
  const tries = `${f.attempts ?? 0} of ${f.max_attempts ?? 2} tries`;
  if (f.status === "pending") return `Zella Voice will ${will} to offer a new time`;
  if (f.status === "in_progress") return `Zella Voice is ${doing} to offer a new time`;
  // the provider gave no answer (sql/zella_text_unknown.sql): it may have gone out, so never "sent", "failed" or "finished"
  if (f.status === "unknown") return `${Noun} may have been ${f.channel === "sms" || f.channel === "email" ? "sent" : "made"}: no answer came back`;
  if (f.status === "cancelled") return `Follow up ${noun} canceled`;
  // the outcome follows the channel too (reviewer P3 on #682; the wording decided 9 Dec 2026)
  const o = { rescheduled: `Rebooked after the follow up ${noun}`, wants_callback: "Asked for a call from the team", declined: "Declined a new time", no_answer: `No answer after ${tries}`, voicemail: `Voicemail after ${tries}`, failed: `${Noun} failed after ${tries}`, sms_sent: "Follow up text sent", email_sent: "Follow up email sent", call_made: "Follow up call made" };
  return o[f.outcome] ?? "Follow up finished";
}

// when a follow up sits in the timeline and the list: its due time while pending, else when it ended or last changed
// (a canceled one may have no completed_at), its due time only when neither is known
export function followAt(f) {
  return f.status === "pending" ? f.due_at : (f.completed_at ?? f.updated_at ?? f.due_at);
}

// the Follow ups list's status pill, [words, tone]: a callback or follow up skipped during the pause is "Paused"
export function followStatus(item, stop, done) {
  if (pausedForPayment(item, stop)) return [PAUSED_STATUS, "warning"];
  // the state couldn't be read: a message_only skip is "Not sent", never "Done" (CodeAnt design review on #682)
  if (stop?.unknown && item?.outcome === "message_only") return [NOT_SENT, ""];
  if (item?.status === "unknown") return ["Being checked", "warning"];
  return done ? ["Done", "success"] : ["Open", "warning"];
}

// a callback's timeline line: its reason, then "paused for payment" when skipped during the pause (the owner's
// wording, 9 Dec 2026), else the rest given (", done" or ", due <day>")
export const CALLBACK_PAUSED = "paused for payment";
export function callbackLine(reason, cb, stop, rest) {
  if (pausedForPayment(cb, stop)) return `${reason}, ${CALLBACK_PAUSED}`;
  return `${reason}${rest}`;
}

// where a callback sits in the timeline and the Follow ups list: one skipped during the pause sits when it was skipped
// (its completed_at, else when it last changed), never at its old due time, so the pause never looks earlier than it
// was (CodeAnt on #682); any other callback keeps the place given
export function callbackAt(cb, stop, at) {
  return pausedForPayment(cb, stop) ? (cb.completed_at ?? cb.updated_at) : at;
}
