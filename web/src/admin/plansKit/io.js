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

// a refusal in words (refusalWords.js, pure so it is tested without a browser)
import { refusalWords } from "./refusalWords.js";
export const refusal = (e, opts) => refusalWords(e, opts);
