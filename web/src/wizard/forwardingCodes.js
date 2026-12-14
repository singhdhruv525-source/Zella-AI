// How to turn on call forwarding, by phone company (owner, 14 Dec 2026). Each code is the phone company's own, read on
// its help page on 14 Dec 2026; a choice its page doesn't give a code for says to ask the phone company (NN-7):
//   Verizon  https://www.verizon.com/support/call-forwarding-faqs/
//            *72 + 10 digits (all calls), *71 + 10 digits (calls you don't answer), *73 (turn off)
//   AT&T     https://www.att.com/device-support/article/wireless/KM1501781/
//            *21* + 10 digits + # (all calls), #21# (turn off); no published code for unanswered or busy calls
//   T-Mobile https://www.t-mobile.com/support/plans-features/self-service-short-codes
//            **21*1 + number + # (all), **61*1 … # (no reply), **67*1 … # (busy); ##21#, ##61#, ##67# turn each off
// The forwarding choices are the setup's own (integrations.phone.forwardWhen).
import { formatPhone } from "../lib/format.js";

export const CARRIERS = [
  ["verizon", "Verizon"],
  ["att", "AT&T"],
  ["tmobile", "T-Mobile"],
  ["other", "Another company or a landline"],
];

const WORDS = { always: "all calls", no_answer: "unanswered calls", busy_or_no_answer: "busy and unanswered calls", after_hours: "all calls" };

const CODES = {
  verizon: {
    // no busy code: *71 is for calls you don't answer only, so busy and unanswered asks Verizon (CodeAnt on #829)
    always: (d) => [`*72${d}`], no_answer: (d) => [`*71${d}`],
    stop: { always: ["*73"], no_answer: ["*73"] },
  },
  att: {
    always: (d) => [`*21*${d}#`],
    stop: { always: ["#21#"] },
  },
  tmobile: {
    always: (d) => [`**21*1${d}#`], no_answer: (d) => [`**61*1${d}#`], busy_or_no_answer: (d) => [`**61*1${d}#`, `**67*1${d}#`],
    stop: { always: ["##21#"], no_answer: ["##61#"], busy_or_no_answer: ["##61#", "##67#"] },
  },
};

// carrier: a CARRIERS key; when: the setup's forwardWhen; e164: the business's Zella Voice number ("" before it is bought)
export function forwardingPlan(carrier, when, e164) {
  const digits = String(e164 ?? "").replace(/\D/g, "").replace(/^1(?=\d{10}$)/, "");
  const shown = formatPhone(e164 ?? "");
  const mode = when === "after_hours" ? "always" : (WORDS[when] ? when : "always");
  const name = (CARRIERS.find(([k]) => k === carrier) ?? CARRIERS[3])[1];
  const note = when === "after_hours"
    ? "Phone companies don't switch forwarding by the clock: the owner dials the code at closing time, and the stop code when they open."
    : "";
  if (digits.length !== 10) return { dial: [], stop: [], ask: "", note, waiting: true, choose: !carrier };
  // no phone company chosen yet: no codes, never another company's (CodeAnt 4921430260)
  if (!carrier) return { dial: [], stop: [], ask: "Choose their phone company to see the code.", note, waiting: false, choose: true };
  const c = CODES[carrier];
  const make = c?.[mode];
  if (!make) {
    const who = carrier === "other" || !c ? "their phone company" : name;
    return { dial: [], stop: [], ask: `Ask ${who} to forward ${WORDS[when] ?? "all calls"} to ${shown}.`, note, waiting: false, choose: false };
  }
  return { dial: make(digits), stop: c.stop[mode] ?? [], ask: "", note, waiting: false, choose: false };
}

// The guide's Test it step. Before the Zella Voice number is bought (plan.waiting) there is nothing to forward to, so it
// says the call comes later. theirs: the business number as shown, or "" when not given.
export function testStepWords(plan, theirs) {
  const number = theirs || "their number";
  if (plan.waiting) return `Not yet. Once the Zella Voice number is bought and forwarding is on, call ${number} from another phone.`;
  return `Call ${number} from another phone. The AI receptionist should answer.`;
}
