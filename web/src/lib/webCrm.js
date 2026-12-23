// The web CRM by plan (REQ-MOB-01a, D-278, D-307). The server decides (zella_web_crm, sql/zella_web_crm_gate.sql): a saved
// Nova, Apex or Custom plan has the web CRM, a saved Core plan (or a plan it can't read) is app only, no saved plan keeps
// the web CRM (BIL-8), and Zella Voice admins are unaffected. This file only follows that answer: the web CRM refuses
// on load, and setup sends a Core owner to the app. Decided by the server, refused by the web client, not yet enforced
// on the server; full enforcement comes with the app (option 2). Tested in web/tests/webCrm.test.mjs.

import { refused } from "./recheck.js";

export const WEB_CRM_NOT_IN_PLAN = "WEB_CRM_NOT_IN_PLAN";

// The words for an app only plan, shown when the web CRM refuses and at the end of setup.
export const APP_ONLY_WORDS = Object.freeze({
  title: "Your plan uses the Zella Voice app",
  refusal: "Your plan includes the Zella Voice app, not the web CRM.",
  // owner, 15 Dec 2026: until the app is published (then: where to download it and to sign in with the same email)
  download: "The Zella Voice app is coming soon. We'll email you as soon as it's ready.",
  upgrade: "Want the web CRM too? The Nova, Apex and Custom plans include it. The business owner can change the plan by calling the Zella Voice team.",
});

// The server function isn't on this database yet ("not deployed": PostgREST's PGRST202, or Postgres's 42883).
function notBuilt(error) {
  if (!error) return false;
  if (error.code === "PGRST202" || error.code === "42883") return true;
  return /could not find the function|schema cache/i.test(String(error.message ?? ""));
}

// What the web CRM does with the server's answer ({ data, error, status } as supabase.rpc gives it):
//   "open"       the plan includes the web CRM (or no plan is saved, or the person is a Zella Voice admin)
//   "app_only"   the server said no (WEB_CRM_NOT_IN_PLAN): show the app words, never the CRM
//   "not_built"  the server function isn't applied yet: nothing has been decided, so the web CRM opens as before
//   "refused"    the server said no to this person (not allowed, signed out, a code needed): nothing opened before stays
//   "error"      it isn't known (a network failure, the server down, an answer it can't read): show it and offer to try again
export function webCrmAccess(result) {
  const { data, error, status } = result ?? {};
  if (error) return notBuilt(error) ? "not_built" : refused(error, status) ? "refused" : "error";
  if (data && data.web_crm === true) return "open";
  if (data && data.web_crm === false) return "app_only";
  return "error";
}

// Asks the server; never throws (a thrown failure is an "error" answer).
export async function readWebCrm(client, businessId) {
  try { return webCrmAccess(await client.rpc("zella_web_crm", { p_business_id: businessId })); }
  catch (error) { return webCrmAccess({ data: null, error }); }
}
