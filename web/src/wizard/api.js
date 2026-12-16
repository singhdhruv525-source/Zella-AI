// Part of the setup wizard (CreateBusinessWizard.jsx), split into one file per step on 29 Nov 2026 with no change
// to what it does.
import { supabase } from "../supabase";

export async function callOwnerFunction(action, payload = {}) {
  // A lost answer may hide a saved change. Retrying here is safe (the wizard keeps its creation key for the session,
  // so a retried first save returns the business already made); a reload starts a new key, so the words never ask for one.
  const fallback = "That didn't work, and it isn't clear whether anything was saved. Try again on this page without reloading it.";
  const { data, error } = await supabase.functions.invoke(
    "owner-provision-business",
    { body: { action, ...payload } }
  );

  if (error) {
    let message = fallback;
    let code;
    let addon;
    let member;
    let service;
    let automation;
    try {
      const body = await error.context?.json();
      if (body?.error) message = body.error;
      if (typeof body?.code === "string") code = body.code;
      if (typeof body?.addon === "string") addon = body.addon;
      // a team member the database refused, by their place in the list that was sent (the team step marks the row)
      if (Number.isInteger(body?.member)) member = body.member;
      // a service the database refused, by its place in the list that was sent (Hours and services marks its row)
      if (Number.isInteger(body?.service)) service = body.service;
      // an automation the database refused, by its name or kind (the automations step marks its row)
      if (typeof body?.automation === "string") automation = body.automation;
    } catch {
      // Keep the fallback message.
    }
    // The HTTP status and the server's code let callers tell "not allowed" from "couldn't reach the server".
    throw Object.assign(new Error(message), { status: error.context?.status, code, addon, member, service, automation });
  }

  if (!data || data.error) throw new Error(data?.error || fallback);
  return data;
}

// ---------------------------------------------------------------------------
// Static options
// ---------------------------------------------------------------------------
