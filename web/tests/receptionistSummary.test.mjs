// The AI receptionist step's summary rows (layout C, owner approved mock-up create-receptionist, 16 Dec 2026): one line
// for each part in the business's words, and which part needs attention.
import test from "node:test";
import assert from "node:assert/strict";
import { actionsSummary, knowledgeSummary, problemParts, styleSummary, transferSummary } from "../src/wizard/receptionistSummary.js";

const V = { personality: "professional", capabilities: ["answer_questions", "book_appointments", "handle_sms"],
  escalation: { triggers: ["customer_requests_human", "emergency"], transferTo: { type: "owner", name: "Daniel Rivera", phone: "+15555550170" } },
  restrictions: "Never give medical advice\n\nNever promise a same day appointment", faqs: [{ question: "Is there parking?", answer: "" }],
  policies: { cancellation: "24 hours notice" }, instructions: "", bookingNotes: "New customers need 60 minutes." };

test("each part's line says what is set", () => {
  assert.equal(styleSummary(V), "Professional tone: clear, efficient and polite. The AI model is chosen in this part.");
  // the texting tick isn't counted here (it's on the Automations step)
  assert.equal(actionsSummary(V), "2 of 9: answer customer questions, book appointments.");
  assert.equal(transferSummary(V), "2 reasons to transfer, to business owner (Daniel Rivera) at (555) 555 0170. 2 things it must never say.");
  assert.equal(knowledgeSummary(V), "1 FAQ, 1 policy, 1 note. Optional now; the owner can add more later.");
  assert.equal(actionsSummary({ capabilities: [] }), "None of 9 selected.");
  assert.equal(styleSummary({}), "No tone chosen yet. The AI model is chosen in this part.");
});

test("a problem marks the part it belongs to", () => {
  const bad = (p) => (p === "+1555" ? "Enter a full US number." : "");
  assert.deepEqual([...problemParts(V)], ["knowledge"]);
  assert.deepEqual([...problemParts({ ...V, faqs: [] }, { modelDirty: true })], ["style"]);
  assert.deepEqual([...problemParts({ ...V, faqs: [], escalation: { ...V.escalation, transferTo: { phone: "+1555" } } }, { phoneProblem: bad })], ["transfer"]);
});

// CodeAnt on #849 (4942997006): hiding the tick isn't enough; no industry may start a new business with text replies
// ticked, or its first save is refused (CAPABILITY_NOT_AVAILABLE, sql/zella_receptionist_save_rules.sql). Replies to
// texts are set on the Automations step (owner, 15 Dec 2026); a business that saved it before keeps it.
test("no industry starts a new business with text replies ticked", async () => {
  const cfg = await import("../src/onboardingConfig.js");
  const { HIDDEN_CAPABILITIES } = await import("../src/wizard/receptionistSummary.js");
  const configs = Object.values(cfg).flatMap((v) => (v && typeof v === "object" && !Array.isArray(v) ? Object.values(v) : []))
    .filter((c) => c && Array.isArray(c.capabilities));
  assert.ok(configs.length > 0, "industry configurations found");
  for (const c of configs) for (const key of HIDDEN_CAPABILITIES) assert.ok(!c.capabilities.includes(key), `${c.kind}: ${key}`);
});
