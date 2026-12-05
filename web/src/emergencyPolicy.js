import { latestOnly } from "./lib/latest.js";
// How emergencies are handled, as the server says (UX-1, NN-11). With sql/zella_tool_policy_shared.sql applied, the
// server answers zella_emergencies_always_on() = true: emergencies are always urgent and no business setting turns that
// off (AI-4). Before it is applied, or after its rollback, the function doesn't exist and the business's own emergency
// setting (escalation_rules.emergency_enabled) still decides. Anything else is unknown, and the screens promise nothing.
//   "always" | "setting" | "unknown"
export function emergencyPolicyFrom(result) {
  if (!result) return "unknown";
  const { data, error } = result;
  if (error) {
    // missing means THIS function is missing (the migration isn't applied): PostgREST's PGRST202, or a message that
    // names it; another missing function, a missing table or a refusal says nothing about the setting
    const message = error.message ?? "";
    const missing = error.code === "PGRST202"
      || (/zella_emergencies_always_on/.test(message) && /could not find the function|does not exist/i.test(message) && !/permission denied/i.test(message));
    return missing ? "setting" : "unknown";
  }
  return data === true ? "always" : "unknown";
}

const ON = "Flags the call, alerts the owners at once, creates an urgent callback";
// The Emergencies line of the receptionist's settings summary. null while the server is being asked.
export function emergencyFact(rules, policy) {
  if (policy === "always") return `Always on: ${ON.charAt(0).toLowerCase()}${ON.slice(1)}`;
  if (policy === "setting") return rules?.emergency_enabled === false ? "Off" : ON;
  if (policy === "unknown") return "Couldn't be checked right now. Try again later.";
  return "Checking…";
}

// The sentence about emergencies in the hand over section: it points at the switch only while the switch is shown,
// and says nothing while the server is being asked or couldn't be (UX-1).
export function handoverEmergencyNote(policy) {
  if (policy === "setting") return "Emergencies follow the setting above.";
  if (policy === "always") return "Emergencies are always passed on as urgent.";
  return "";
}

// Whether a screen asks the server again (when the window comes back into view): never asked, or asked at least
// minGapMs ago (30 seconds by default), so a stale answer can't stay up and focus changes can't flood the server.
export function recheckDue(lastAskedAt, now, minGapMs = 30000) {
  return lastAskedAt === null || lastAskedAt === undefined || now - lastAskedAt >= minGapMs;
}

// What to do when the window comes back: ask now when the last answer is at least minGapMs old; otherwise ask once
// when that time ends (a check coming back inside the window is never dropped), unless a check is already waiting.
export function focusRecheckPlan(lastAskedAt, now, timerPending, minGapMs = 30000) {
  if (recheckDue(lastAskedAt, now, minGapMs)) return { check: true };
  if (timerPending) return {};
  return { waitMs: minGapMs - (now - lastAskedAt) };
}

// Asks the server and shows only the newest answer: a slower, older question (the screen's first check) never
// overwrites a newer one (a check before saving). Each caller still gets the answer to its own question.
export function policyAsker(ask, apply) {
  const seq = latestOnly();
  return async () => {
    const t = seq.ticket();
    const answer = await ask();
    if (seq.isLatest(t)) apply(answer);
    return answer;
  };
}

// The notice in the receptionist editor when the server couldn't say how emergencies are handled (UX-1, UX-10): what
// happened, that nothing changed, and Try again (which asks the server again). null when there is nothing to say: while
// the first answer is awaited (the editor says it is checking) and once the server has answered.
//   checking: a Try again is waiting for its answer; tries: how many times Try again was pressed
export function emergencyCheckNotice(policy, { checking = false, tries = 0 } = {}) {
  if (policy !== "unknown") return null;
  const text = "How emergencies are handled couldn't be checked right now, so that setting isn't shown. Nothing was changed.";
  return {
    title: "Couldn't check how emergencies are handled",
    text: tries > 0 && !checking ? `${text} Tried again just now.` : text,
    button: checking ? "Checking…" : "Try again",
    busy: checking,
  };
}
