import { test } from "node:test";
import assert from "node:assert/strict";
import { CALL_FACT, ESCALATION_REASON_WORDS, NARROW_PHONE_QUERY, callFacts, escalationWords } from "./callCard.js";

// The call card (owner, 4 Dec 2026; D-82, UX-10, BRD-4): a hand over says why in words, never a raw reason code; an
// emergency says so first, in the danger tone, with what to do next; the facts carry their labels.

test("an emergency: Emergency reported, a next step, the danger tone", () => {
  const w = escalationWords("emergency");
  assert.equal(w.emergency, true);
  assert.equal(w.tone, "danger");
  assert.equal(w.title, "Emergency reported");
  assert.match(w.text, /\.$/);
  assert.ok(w.text.length > 0 && w.text.length <= 80, w.text);
  assert.doesNotMatch(w.text, /emergency services/i, "the owner is not told to call emergency services for the caller");
});

test("every reason code the server writes has words of its own", () => {
  // sql/zella_escalation_rules.sql (trigger keys and asked_for_person), zella_knowledge_insights.sql (low_confidence)
  for (const code of ["asked_for_person", "customer_requests_human", "unknown_answer", "upset_customer", "sensitive_issue",
    "complex_request", "billing_question", "low_confidence"]) {
    const w = escalationWords(code);
    assert.equal(w.emergency, false, code);
    assert.equal(w.title, "Needs a person.", code);
    assert.equal(w.text, ESCALATION_REASON_WORDS[code], code);
    assert.doesNotMatch(w.text, /_/, code);
    assert.notEqual(w.text.toLowerCase(), code.replace(/_/g, " "), `${code} is said in words, not spelled out`);
  }
});

test("an unknown code is never shown raw", () => {
  for (const code of ["system", "new_reason_2027", "x", "EMERGENCY_X"]) {
    const w = escalationWords(code);
    assert.equal(w.text, "The AI receptionist handed this call over.", code);
    assert.ok(!w.text.includes(code), code);
  }
});

test("no reason: the hand over is still explained", () => {
  for (const none of [null, undefined, "", "   "]) assert.equal(escalationWords(none).text, "The AI receptionist handed this call over.");
});

test("a reason a person wrote (or the server's own sentence) is shown as written", () => {
  assert.equal(escalationWords("Billing or insurance").text, "Billing or insurance.");
  assert.equal(escalationWords("The assistant could not finish this call properly.").text, "The assistant could not finish this call properly.");
});

test("one label map: each code has one sentence, and no sentence is reused for two codes", () => {
  const values = Object.values(ESCALATION_REASON_WORDS);
  assert.equal(new Set(values).size, values.length - 1, "only the two names for asking for a person share a sentence");
  assert.equal(ESCALATION_REASON_WORDS.asked_for_person, ESCALATION_REASON_WORDS.customer_requests_human);
});

test("the call facts say what each value is", () => {
  assert.deepEqual(CALL_FACT, { result: "Result", handledBy: "Handled by", length: "Length", outcome: "Outcome" });
  const facts = callFacts({ status: "answered", ai_handled: true, duration_seconds: null, outcome: null },
    { result: { label: "Answered", tone: "success" }, length: "None", outcome: null });
  assert.deepEqual(facts.map((f) => [f.label, f.value]), [["Result", "Answered"], ["Handled by", "AI receptionist"], ["Length", "None"]]);
  assert.equal(facts[0].tone, "success");
  const team = callFacts({ status: "answered", ai_handled: false }, { result: { label: "Answered", tone: "success" }, length: "2:05", outcome: { label: "Booked", tone: "success" } });
  assert.deepEqual(team.map((f) => [f.label, f.value]), [["Result", "Answered"], ["Handled by", "Team"], ["Length", "2:05"], ["Outcome", "Booked"]]);
});

test("the phone layout of the call card starts under 640 wide (the shared phone sheet breakpoint)", () => {
  assert.equal(NARROW_PHONE_QUERY, "(max-width: 640px)");
});
