// The words on a call card (owner, 4 Dec 2026; D-82, UX-10, BRD-4). Pure, so the unit tests read the same words the
// screens show (callCard.test.mjs).

// Why the AI receptionist handed a call to a person, one sentence per reason code the server writes
// (sql/zella_escalation_rules.sql's trigger keys and asked_for_person, sql/zella_knowledge_insights.sql's low_confidence).
// The two names the server uses for "asked for a person" share one sentence. An emergency has its own words below.
export const ESCALATION_REASON_WORDS = {
  asked_for_person: "The caller asked for a person.",
  customer_requests_human: "The caller asked for a person.",
  unknown_answer: "The AI receptionist couldn't answer and the caller wanted more help.",
  upset_customer: "The caller was upset.",
  sensitive_issue: "A sensitive or private matter.",
  complex_request: "A request too complex for the AI receptionist.",
  billing_question: "A billing or payment question.",
  low_confidence: "The AI receptionist wasn't sure of its answers.",
};
const HANDED_OVER = "The AI receptionist handed this call over.";
const EMERGENCY = { emergency: true, tone: "danger", title: "Emergency reported", text: "Call the caller back now and make sure they are safe." };

// { emergency, tone, title, text } for a call's escalation_reason. A code (lower case letters, digits and underscores)
// is never shown: a known one has its sentence, any other the general one. A reason a person chose when flagging the
// call (EscalationControls: "Billing or insurance") or a sentence the server wrote is shown as written.
export function escalationWords(reason) {
  const r = typeof reason === "string" ? reason.trim() : "";
  if (r === "emergency") return EMERGENCY;
  const known = Object.prototype.hasOwnProperty.call(ESCALATION_REASON_WORDS, r) ? ESCALATION_REASON_WORDS[r] : null;
  const code = !r || (/^[A-Za-z0-9_]+$/.test(r) && (r === r.toLowerCase() || r.includes("_")));
  const text = known ?? (code ? HANDED_OVER : /[.?]$/.test(r) ? r : `${r}.`);
  return { emergency: false, tone: "danger", title: "Needs a person.", text };
}

// The labels of a call's facts, shared by the calls table's headings and the call card (one label each).
export const CALL_FACT = { result: "Result", handledBy: "Handled by", length: "Length", outcome: "Outcome" };

// The call card's labelled facts: [{ key, label, value, tone }]. The caller passes the words its screen already uses
// for the result ({ label, tone }), the length and the outcome ({ label, tone } or null).
export function callFacts(call, { result, length, outcome }) {
  const facts = [
    { key: "result", label: CALL_FACT.result, value: result.label, tone: result.tone ?? "" },
    { key: "handledBy", label: CALL_FACT.handledBy, value: call.ai_handled ? "AI receptionist" : "Team" },
    { key: "length", label: CALL_FACT.length, value: length },
  ];
  if (outcome) facts.push({ key: "outcome", label: CALL_FACT.outcome, value: outcome.label, tone: outcome.tone ?? "" });
  return facts;
}

// Under 640 wide (the breakpoint the shared sheets and dialogs already use, styles/components.css) the call card's
// Call back is pinned to the bottom of the sheet.
export const NARROW_PHONE_MAX = 640;
export const NARROW_PHONE_QUERY = `(max-width: ${NARROW_PHONE_MAX}px)`;
