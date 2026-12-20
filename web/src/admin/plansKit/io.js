// The reads and refusals of the Plans and offers page: an edge action through owner-provision-business, a database
// function through supabase.rpc, and a refusal in words.
import { supabase } from "../../supabase";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { isUnknownAction } from "../../businessList.js";

export const TAP = "tw:min-h-[var(--zella-tap-min)]";

// an edge action that may not be on this server yet: null then, never an error
export async function maybe(action, body) {
  try {
    const a = await callOwnerFunction(action, body);
    return a && a.available === false ? null : a;
  } catch (e) {
    if (isUnknownAction(e) || e?.status === 503 || e?.status === 404) return null;
    throw e;
  }
}
export { callOwnerFunction };

export async function rpc(fn, args) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw error;
  return data;
}

const REFUSALS = {
  OWNER_ONLY: "Only a Zella Voice owner can do this.",
  NOT_ALLOWED: "Your role can't do this.",
  RULE_FIXED: "Every offer needs approval. This rule can't be changed.",
  RULE_UNAVAILABLE: "This rule needs something Zella Voice doesn't have yet.",
  BAD_CONFIG: "Use whole numbers for the settings.",
  SECOND_PERSON_NEEDED: "Another owner has to approve it: nobody approves their own offer.",
  NOTE_REQUIRED: "Write a note saying why.",
  BAD_TRANSITION: "This offer changed meanwhile. Refresh and check.",
  CODE_TAKEN: "That code is already used by another offer.",
  MFA_REQUIRED: "Sign in again with your second step first.",
};
// a refusal in words; a refusal changed nothing
export function refusal(e) {
  const raw = `${e?.code ?? ""} ${e?.message ?? ""}`;
  const key = Object.keys(REFUSALS).find((k) => raw.includes(k));
  if (key) return `${REFUSALS[key]} Nothing was changed.`;
  const msg = String(e?.message ?? "").trim();
  return msg ? `${msg.replace(/\.$/, "")}. Nothing was changed.` : "That didn't go through. Check your connection and try again.";
}
