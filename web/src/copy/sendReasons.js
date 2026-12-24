// Why a message didn't go, in words an owner can act on. The sending workflows keep a provider's short code (n8n/src:
// meta-send-after.js "HTTP 400 code 551", telnyx-result.js "Telnyx returned 400 (code 40310)."); an owner reads the
// sentence, and the code stays in the database and the Zella Voice team's alert. Anything not listed gets
// GENERAL_REASON, never its raw text. Each reason follows the provider's own documentation:
//   Messenger and Instagram: developers.facebook.com/documentation/business-messaging/messenger-platform/error-codes
//   WhatsApp: developers.facebook.com/documentation/business-messaging/whatsapp/support/error-codes
//   Texts: developers.telnyx.com/docs/messaging/messages/error-codes and /docs/development/api-fundamentals/api-errors
import { humanize } from "./labels.js";

export const GENERAL_REASON = "It couldn't be sent. If it happens again, contact Zella Voice";

const RECONNECT = "The account needs to be reconnected before it can send";
const TOO_MANY = "Too many messages went out in a short time. Wait a while, then send again";
const TEXT_SETUP = "Your texting number isn't ready to send this. Contact Zella Voice";
const SPAM = "The phone company blocked it as spam";
const BAD_NUMBER = "The customer's phone number isn't valid. Check the number";
const NEVER_FINISHED = "The last try never finished, so it was stopped";
const MAILBOX_LIMIT = "Your mailbox reached its daily sending limit";
const MAILBOX_RECONNECT = "Your mailbox needs to be reconnected before it can send";

const META = {
  4: TOO_MANY,
  // stored without its subcode, so the reason stays open: outside the reply window, or no permission
  10: "Meta didn't allow it. The customer may have written too long ago, or the account may need reconnecting",
  100: "Meta couldn't match the message to this customer",
  190: RECONNECT,
  200: "The account hasn't given permission to send messages. Reconnect it",
  551: "This person can't get messages from you right now. They may have blocked your page or closed their account",
  613: TOO_MANY,
  130429: TOO_MANY,
  131042: "Meta found a payment problem on your WhatsApp account. Check billing there",
  131047: "The customer hasn't written in the last 24 hours, so WhatsApp doesn't allow a reply",
};

const TEXTS = {
  40001: "This number can't get texts. It may be a landline",
  40002: SPAM, 40003: SPAM, 40015: SPAM,
  40008: "The customer's phone company didn't accept it",
  40010: TEXT_SETUP, 40013: TEXT_SETUP, 40305: TEXT_SETUP, 40320: TEXT_SETUP,
  40012: BAD_NUMBER, 40310: BAD_NUMBER,
  40300: "This person opted out of texts",
  40309: "Texts to this customer's country aren't turned on",
  40333: "The daily limit for texts was reached",
};

// our own reasons
const OWN = {
  cannot_build_request: "The message or the customer's account details were incomplete",
  no_token_reconnect_needed: RECONNECT,
  no_valid_phone: BAD_NUMBER,
  stuck: NEVER_FINISHED,
  "Stopped after the last attempt never finished.": NEVER_FINISHED,
  sender_number_not_set: "Your business has no number to text from yet",
  sender_address_not_set: "Your business has no email address to send from yet",
  payment_stopped: "Sending was paused because of a payment problem",
  not_sent_in_time: "It couldn't be sent within 6 hours, so it was stopped. Check that it still applies, then send again",
  message_only: "Sending is paused for your business. Contact Zella Voice",
  business_not_available: "Sending is paused for your business. Contact Zella Voice",
  allowance_used: "Your plan's messages for this period are used",
  no_active_plan: "Your business has no active plan",
  no_own_number: "Your business has no number to text from yet",
  texting_registration_not_approved: "Your number isn't approved for texting yet",
  no_allowed_time: "Your contact hours never fall in this person's daytime. Call or email instead",
  "Gmail refused: its daily sending limit.": MAILBOX_LIMIT,
  "Outlook refused: its daily sending limit.": MAILBOX_LIMIT,
  "Gmail refused the sign in; it needs reconnecting.": MAILBOX_RECONNECT,
  "Outlook refused the sign in; it needs reconnecting.": MAILBOX_RECONNECT,
  "The mailbox sign in no longer works; it needs reconnecting.": MAILBOX_RECONNECT,
};

const pick = (list, key) => (Object.hasOwn(list, key) ? list[key] : undefined);

export function sendReason(raw) {
  const text = String(raw ?? "").trim();
  const meta = /^HTTP (\d{3})(?: code (\d+))?$/.exec(text);
  if (meta) return pick(META, meta[2] ?? "") ?? (meta[1] === "401" ? RECONNECT : meta[1] === "429" ? TOO_MANY : GENERAL_REASON);
  const telnyx = /\(code (\d+)\)\.$/.exec(text) ?? /\(Telnyx code (\d+)\)\.$/.exec(text);
  if (telnyx) return pick(TEXTS, telnyx[1]) ?? GENERAL_REASON;
  if (text.startsWith("Rate limited (429)")) return "The sending limit for texts was reached. Wait a while, then send again";
  return pick(OWN, text) ?? GENERAL_REASON;
}

// One row of Sending failed. A follow up's reason is on its task (error, sql/zella_send_unknown.sql); without one, its outcome says.
export function failedReason(row) {
  if (row.unknown && row.type === "message") return "Delivery couldn't be confirmed. It may have been sent";
  if (row.unknown) return "May have been sent. Check the conversation in your own inbox first";
  return sendReason(row.error || row.outcome);
}

// " by Messenger", " by text message": a name keeps its capital, a plain word doesn't.
const PLAIN = new Set(["sms", "email", "call", "voice", "web", "chat"]);
export function byChannel(channel) {
  if (!channel) return "";
  return ` by ${PLAIN.has(channel) ? humanize(channel).toLowerCase() : humanize(channel)}`;
}
