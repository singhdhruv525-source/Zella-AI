// How emergencies are handled, as the server says (UX-1, NN-11). With sql/zella_tool_policy_shared.sql applied, the
// server answers zella_emergencies_always_on() = true: emergencies are always urgent and no business setting turns that
// off (AI-4). Before it is applied, or after its rollback, the function doesn't exist and the business's own emergency
// setting (escalation_rules.emergency_enabled) still decides. Anything else is unknown, and the screens promise nothing.
//   "always" | "setting" | "unknown"
export function emergencyPolicyFrom(result) {
  if (!result) return "unknown";
  const { data, error } = result;
  if (error) {
    const missing = error.code === "PGRST202" || error.code === "42883" || /could not find the function|does not exist/i.test(error.message ?? "");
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
