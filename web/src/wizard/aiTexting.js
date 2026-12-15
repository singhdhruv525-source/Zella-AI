// Two way AI texting in the automations step (owner, 15 Dec 2026: included in Apex, $19 a month on Core and Nova, and
// set business by business in a Custom plan: "custom we will customise according to business"; off until Zella Voice
// texting is live). What the card says comes from the database's answer (zella_setup_load_ai_texting, contract v2 from
// the two way texting session); nothing here decides the plan or the price. Pure, so it is tested without a browser.
import { dollars } from "./automationPlan.js";

export const MAX_REPLIES = [1, 2, 3, 4, 5];
const FIELDS = ["enabled", "bookingsByText", "maxRepliesPerHour"];

// the badge next to the title: included, the add-on's price on this plan, or not offered
export function textingTag(info, planName) {
  if (!info) return null;
  if (info.offer === "included") {
    if (planName === "Custom") return { tone: "success", text: "Included in this Custom plan" };
    return { tone: "success", text: planName ? `Included in ${planName}` : "Included in the plan" };
  }
  if (info.offer === "custom_not_included") return { tone: "neutral", text: "Not in this Custom plan" };
  if (info.offer === "addon") {
    if (info.addonActive) return { tone: "success", text: "Added on" };
    const price = Number.isInteger(info.addonPriceMinor) ? dollars(info.addonPriceMinor) : "";
    return { tone: "neutral", text: price ? `${price} a month${planName ? ` on ${planName}` : ""}` : "Add on" };
  }
  return { tone: "neutral", text: "Not available on this plan" };
}

// may the switch be turned on here (the database refuses it otherwise: PLAN_NOT_INCLUDED, REGULATED_STAFF_ONLY)
export function canSwitchOn(info) {
  if (!info || info.regulated) return false;
  return info.offer === "included" || (info.offer === "addon" && info.addonActive === true);
}

// the one line under the title that says why it can't be switched on, or null
export function blockedLine(info, planName) {
  if (!info) return null;
  if (info.regulated) return "Not available for this industry. Every text goes to the business's team.";
  if (info.offer === "addon" && !info.addonActive) {
    const add = Number.isInteger(info.addonPriceMinor) ? `Add it for ${dollars(info.addonPriceMinor)} a month` : "Add it";
    return `Not in ${planName || "this plan"}. ${add} on the Add ons step, or choose Apex, to switch it on.`;
  }
  if (info.offer === "custom_not_included") return "Not in this business's Custom plan. Change the Custom plan to include it.";
  if (info.offer === "not_offered") return "Not available on this plan.";
  return null;
}

// true while nothing can be sent yet: the platform switch is off, or the registration or the number isn't ready
export function waitingFor(info) {
  if (!info) return null;
  if (info.platformLive !== true) return "live";
  if (info.textingReady?.registrationApproved !== true || info.textingReady?.numberActive !== true) return "ready";
  return null;
}

// the draft the card edits, from the database's answer
export function draftFrom(info) {
  return {
    enabled: info?.enabled === true,
    bookingsByText: info?.bookingsByText !== false,
    maxRepliesPerHour: MAX_REPLIES.includes(info?.maxRepliesPerHour) ? info.maxRepliesPerHour : 3,
  };
}

// what the save sends: only the three fields the save accepts (unknown keys are refused), or null when nothing changed
export function textingInput(info, draft) {
  if (!info || !draft) return null;
  const saved = draftFrom(info);
  const input = Object.fromEntries(FIELDS.map((k) => [k, draft[k]]));
  if (input.enabled && !canSwitchOn(info)) input.enabled = false;
  return FIELDS.some((k) => input[k] !== saved[k]) ? input : null;
}
