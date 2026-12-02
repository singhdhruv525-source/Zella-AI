// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { supabase } from "../supabase";

export async function callOwnerFunction(action, payload = {}) {
  const fallback = "That didn't work. Reload the page to see what was saved, then try again.";
  const { data, error } = await supabase.functions.invoke(
    "owner-provision-business",
    { body: { action, ...payload } }
  );

  if (error) {
    let message = fallback;
    let code;
    let addon;
    try {
      const body = await error.context?.json();
      if (body?.error) message = body.error;
      if (typeof body?.code === "string") code = body.code;
      if (typeof body?.addon === "string") addon = body.addon;
    } catch {
      // Keep the fallback message.
    }
    // The HTTP status and the server's code let callers tell "not allowed" from "couldn't reach the server".
    throw Object.assign(new Error(message), { status: error.context?.status, code, addon });
  }

  if (!data || data.error) throw new Error(data?.error || fallback);
  return data;
}

// ---------------------------------------------------------------------------
// Static options
// ---------------------------------------------------------------------------
