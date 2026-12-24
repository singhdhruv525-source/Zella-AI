// Why a message didn't go, in words (copy/sendReasons.js): owners never read a provider's raw code, on Sending failed or
// on a booking's messages. The raw code stays in the database and in the Zella Voice team's alert.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const { sendReason, failedReason, byChannel, GENERAL_REASON } = await import("../src/copy/sendReasons.js").catch(() => ({}));
const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");

test("the known Meta and Telnyx codes have a plain reason of their own", () => {
  assert.match(sendReason("HTTP 400 code 551"), /can't get messages from you right now/);
  assert.match(sendReason("HTTP 403 code 10"), /too long ago/);
  assert.match(sendReason("HTTP 400 code 131047"), /24 hours/);
  assert.match(sendReason("HTTP 400 code 190"), /reconnect/i);
  assert.match(sendReason("HTTP 401"), /reconnect/i);
  assert.match(sendReason("Telnyx returned 400 (code 40310)."), /phone number isn't valid/);
  assert.match(sendReason("Telnyx returned 400 (code 40001)."), /landline/);
  assert.match(sendReason("Not sent: this person opted out of texts (Telnyx code 40300)."), /opted out/);
  for (const raw of ["Rate limited (429).", "Rate limited (429); trying again later."]) assert.match(sendReason(raw), /sending limit/);
});

test("the same number means nothing for the other provider", () => {
  assert.equal(sendReason("Telnyx returned 400 (code 551)."), GENERAL_REASON);
  assert.equal(sendReason("HTTP 400 code 40310"), GENERAL_REASON);
});

test("anything else gets the general sentence, never the raw text", () => {
  for (const raw of ["HTTP 400 code 999999", "HTTP none", "Telnyx returned 422 (code 10015).", "The email provider returned 422 (validation_error).",
    "Gmail returned 400 (failedPrecondition).", "The database call zella_prepare_sms returned 500.", "vapi_400", "failed", "constructor", "", null, undefined]) {
    assert.equal(sendReason(raw), GENERAL_REASON, String(raw));
  }
});

test("no reason shows a code, an underscore, a dash or a provider's name an owner doesn't know", () => {
  const raws = [4, 10, 100, 190, 200, 551, 613, 130429, 131042, 131047].map((c) => `HTTP 400 code ${c}`)
    .concat([40001, 40002, 40003, 40008, 40010, 40012, 40013, 40300, 40305, 40309, 40310, 40320, 40333].map((c) => `Telnyx returned 400 (code ${c}).`))
    .concat(["cannot_build_request", "no_token_reconnect_needed", "sender_number_not_set", "sender_address_not_set", "Gmail refused: its daily sending limit.",
      "Outlook refused the sign in; it needs reconnecting.", "payment_stopped"]);
  for (const raw of raws) {
    const text = sendReason(raw);
    assert.notEqual(text, GENERAL_REASON, raw);
    assert.doesNotMatch(text, /HTTP|Telnyx|code|_|\d{3,}|[-\u2013\u2014]|\.$/, `${raw}: ${text}`);
  }
});

test("channels: names keep their capital, plain words don't", () => {
  assert.equal(byChannel("messenger"), " by Messenger");
  assert.equal(byChannel("instagram"), " by Instagram");
  assert.equal(byChannel("whatsapp"), " by WhatsApp");
  assert.equal(byChannel("sms"), " by text message");
  assert.equal(byChannel("email"), " by email");
  assert.equal(byChannel(null), "");
});

// CodeAnt on PR 951: a follow up has no "error"; its reason comes from the task (zella_failed_work), or from its outcome
test("a failed follow up says why, like a failed reminder or social message", () => {
  assert.match(failedReason({ kind: "task", outcome: "failed", error: "Telnyx returned 400 (code 40310)." }), /phone number isn't valid/);
  assert.match(failedReason({ kind: "task", outcome: "failed", error: "no_valid_phone" }), /phone number isn't valid/);
  assert.match(failedReason({ kind: "task", outcome: "failed", error: "Stopped after the last attempt never finished." }), /never finished/);
  assert.match(failedReason({ kind: "task", outcome: "stuck", error: null }), /never finished/);
  assert.match(failedReason({ kind: "task", outcome: "stuck" }), /never finished/);
  assert.equal(failedReason({ kind: "task", outcome: "failed" }), GENERAL_REASON);
  assert.match(failedReason({ kind: "social", error: "HTTP 400 code 190" }), /reconnect/i);
  assert.match(failedReason({ kind: "social", unknown: true, error: "no_clear_answer_503" }), /^May have been sent/);
});

test("both owner screens use them", () => {
  const page = read("../src/messages/SendingFailed.jsx");
  assert.match(page, /\{r\.label\}\{byChannel\(r\.channel\)\}/);
  assert.match(page, /failedReason\(r\)/);
  assert.doesNotMatch(page, /words\(r\.outcome \|\| r\.error/);
  assert.match(read("../src/BookingMessages.jsx"), /row\.status === "failed"\) return \{[^\n]*sendReason\(reason\)/);
});
