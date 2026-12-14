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

const tier = (t) => (t ? t.charAt(0).toUpperCase() + t.slice(1) : "");
const dollars = (cents) => `$${(Number(cents) / 100).toFixed(2)}`;

// The call recording row: [tone, badge, sentence], from the server's answer (zella_recording_status). Says only what
// the answer says (UX-1, NN-11).
export function recordingWords(r) {
  if (!r) return ["neutral", "Unknown", "Recording status couldn't be read."];
  if (r.recording_on) return ["success", "Included", `${tier(r.tier) || "The plan"} includes call recordings and transcripts.`];
  if (r.reason === "not_in_plan") {
    if (!r.tier) return ["neutral", "Not included", "No plan is saved yet, so recording is off."];
    const o = r.offer ?? {};
    const ways = [o.addon_price_cents ? `Add them for ${dollars(o.addon_price_cents)} a month` : "", o.upgrade_tier ? `move to ${tier(o.upgrade_tier)}` : ""].filter(Boolean);
    return ["neutral", "Not included", `${tier(r.tier)} doesn't include call recordings.${ways.length ? ` ${ways.join(", or ")}.` : ""}`];
  }
  if (r.reason === "not_approved") return ["neutral", "Off", "Recording isn't switched on for Zella Voice yet."];
  if (r.reason === "off_by_default") return ["neutral", "Off", "Off by default for this industry."];
  if (r.reason === "turned_off") return ["neutral", "Off", "Turned off for this business."];
  return ["neutral", "Off", "Recording is off."];
}
