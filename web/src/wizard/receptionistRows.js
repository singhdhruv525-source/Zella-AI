// Create a business, step 4 (owner, 14 Dec 2026): the words its rows show, from the business's own data.

// The opening callers hear when nothing else is saved: the wording the owner approved (D-294), as the call path builds
// it (zella_call_greeting, sql/zella_recording_per_plan.sql). A generic receptionist name is not spoken.
export function openingPreview(businessName, receptionistName, recordingOn) {
  const biz = String(businessName ?? "").trim() || "the business";
  const name = String(receptionistName ?? "").trim();
  const generic = !name || /^(the )?(ai|zella voice)?\s*(receptionist|assistant)$/i.test(name);
  const who = generic ? "This is the AI receptionist." : `This is ${name}, the AI receptionist.`;
  const rec = recordingOn ? " Please note that this call may be recorded and transcribed." : "";
  return `Thank you for calling ${biz}. ${who}${rec} How may I assist you today?`;
}
