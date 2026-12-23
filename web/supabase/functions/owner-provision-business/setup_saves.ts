// The setup wizard's ten saves, one database transaction each (sql/zella_setup_saves.sql, and the texting registration's in
// sql/zella_texting_details.sql; owner decision, 3 Dec 2026).
// Each save's data, its saved-step marker and its audit row are written by one database function, all or nothing. The
// saves are server only (owner decision, 3 Dec 2026): after the function's own checks of the admin's session,
// businesses.manage and the two step sign in, this module calls the save with the server's client, naming the admin as
// p_actor (the database checks that admin again), and puts its answer in words (BE-1). After a save commits, the live sync
// (zella_setup_live_sync) carries the transfer and fallback numbers and the language to the live receptionist; its
// problems are only a warning, so a save that committed is never reported as failed. Tested in setup_saves_test.ts.
import type { SupabaseClient } from "@supabase/supabase-js";
import { VOICE_REASONS, planLanguagesMessage } from "./setup_sync.ts";
import { industryGateWords } from "./lifecycle.ts";
import { AI_TEXTING_WORDS } from "./ai_texting.ts";

type Json = Record<string, unknown>;
type InputErrorClass = new (message: string, status?: number) => Error;

export const SAVE_FUNCTIONS: Record<string, string> = {
  setup_save_business: "zella_setup_save_business",
  setup_save_owner: "zella_setup_save_owner",
  setup_save_operations: "zella_setup_save_operations",
  setup_save_team: "zella_setup_save_team",
  setup_save_receptionist: "zella_setup_save_receptionist",
  setup_save_integrations: "zella_setup_save_integrations",
  setup_save_spam: "zella_setup_save_spam",
  setup_save_automations: "zella_setup_save_automations",
  setup_save_terminology: "zella_setup_save_terminology",
  setup_save_texting: "zella_setup_save_texting",
  // two way AI texting on the Automations step (sql/zella_ai_texting.sql, ai_texting.ts)
  setup_save_ai_texting: "zella_setup_save_ai_texting",
};

// The database's refusals (DB-12), in words. Each refusal rolled the whole save back, so nothing was saved.
const REFUSALS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role can't change business setup (it needs businesses.manage).", 403],
  NOT_FOUND: ["Business not found", 404],
  INDUSTRY_NOT_FOUND: ["The selected industry is not available", 400],
  INDUSTRY_LOCKED: ["The industry can't be changed after setup is finished", 409],
  INVITE_EMAIL_LOCKED: ["An invitation was already sent to a different email. The owner email can't be changed here.", 409],
  INVITE_ELSEWHERE: ["This email already has a pending invitation for another business", 409],
  NO_RECEPTIONIST: ["This business has no AI receptionist", 409],
  CREATION_KEY_USED: ["This setup session was already used for a business that finished setup. Nothing was saved. Close the wizard and start a new business.", 409],
  INVALID_INPUT: ["Something in the request wasn't valid. Reload the page and try again. Nothing was saved.", 400],
  // the United States only at launch (BIZ-8, sql/zella_us_places.sql)
  COUNTRY_NOT_OFFERED: ["Zella Voice is available in the United States only for now. Choose United States. Nothing was saved.", 400],
  STATE_NOT_OFFERED: ["Choose a US state. Nothing was saved.", 400],
  TIMEZONE_NOT_OFFERED: ["Choose a US time zone. Nothing was saved.", 400],
  // step 2's owner (sql/zella_owner_save_rules.sql)
  OWNER_EMAIL_INVALID: ["Enter the owner's email address, like owner@example.com. Nothing was saved.", 400],
  OWNER_PHONE_NOT_US: ["Enter a US phone number for the owner, or leave it empty. Nothing was saved.", 400],
  // step 4's receptionist (sql/zella_receptionist_save_rules.sql)
  // the one US number rule for where calls go (zella_agent_routing_guard, zella_us_destination_problem); the same
  // words as the admin screens (src/admin/adminOps.jsx)
  TRANSFER_NUMBER_NOT_ALLOWED: ["The transfer number must be a US number. International, Canadian, Caribbean and premium rate (900 or 976) numbers can't be used at launch. Nothing was saved.", 400],
  FALLBACK_NUMBER_NOT_ALLOWED: ["The fallback number must be a US number. International, Canadian, Caribbean and premium rate (900 or 976) numbers can't be used at launch. Nothing was saved.", 400],
  RECEPTIONIST_NAME_INVALID: ["Give the AI receptionist a name of up to 80 characters. Nothing was saved.", 400],
  CAPABILITY_NOT_AVAILABLE: ["Reply to text messages isn't available yet. Untick it to save. Nothing was saved.", 400],
  // step 5's opening hours (sql/zella_hours_ranges.sql)
  HOURS_TOO_MANY: ["A day can have at most 3 opening times (two breaks). Nothing was saved.", 400],
  HOURS_OVERLAP: ["Two opening times on the same day overlap. Fix the times so one ends before the next begins. Nothing was saved.", 400],
  // step 3's texting registration (sql/zella_texting_details.sql)
  TEXTING_DETAILS_INVALID: ["Something in the texting registration isn't one of the choices offered. Nothing was saved.", 400],
  // the tax ID is an EIN the IRS issues (its prefixes, irs_ein_prefixes), ticked as the business's, never a sole
  // proprietor's (owner, 15 Dec 2026, D-304)
  TAX_ID_INVALID: ["That isn't an EIN the IRS issues. Check the number on the business's IRS letter. Nothing was saved.", 400],
  TAX_ID_CONFIRMATION_REQUIRED: ["Tick to confirm this is the business's EIN, not a personal Social Security number. Nothing was saved.", 400],
  TAX_ID_NOT_FOR_SOLE_PROPRIETOR: ["A sole proprietor registers without a tax ID. Nothing was saved.", 400],
  MARKETING_NOT_AVAILABLE: ["Offers and promotions can't be texted at launch. Untick them to save. Nothing was saved.", 400],
  SAMPLE_TEXT_INVALID: ["The sample text must name the business and say how to stop, with the word STOP. Nothing was saved.", 400],
  TEXTING_DETAILS_INCOMPLETE: ["Fill in every detail before asking to submit: legal name, address, business type, tax ID (unless a sole proprietor), the texts it sends, how customers agree and a sample text. Nothing was saved.", 400],
  TEXTING_NOT_CHOSEN: ["This business is set not to text its customers. Change that on the Phone number step to register. Nothing was saved.", 400],
  TEXTING_REQUEST_OPEN: ["This registration is waiting for a decision, so it can't be changed now. Nothing was saved.", 400],
  // step 3's phone choices (sql/zella_phone_save_rules.sql)
  PHONE_CHOICE_INVALID: ["Choose a new Zella Voice number or call forwarding, and when calls forward. Nothing was saved.", 400],
  AREA_CODE_INVALID: ["Enter a 3 digit US area code, or leave it empty. Nothing was saved.", 400],
  FORWARD_NUMBER_REQUIRED: ["Enter the business number that will forward to Zella Voice. Nothing was saved.", 400],
  FORWARD_NUMBER_NOT_US: ["The number that forwards to Zella Voice must be a US number. Nothing was saved.", 400],
  FALLBACK_NOT_US: ["Enter a US fallback number. Nothing was saved.", 400],
  FALLBACK_SAME_LINE: ["The fallback number must be a different line from the number that forwards to Zella Voice, or calls would loop. Nothing was saved.", 400],
  TRANSFER_NOT_US: ["Enter a US transfer number, or leave it empty. Nothing was saved.", 400],
  // two way AI texting (sql/zella_ai_texting.sql; a Custom plan gets its own words in ai_texting.ts)
  PLAN_NOT_INCLUDED: [AI_TEXTING_WORDS.PLAN_NOT_INCLUDED, 400],
  REGULATED_STAFF_ONLY: [AI_TEXTING_WORDS.REGULATED_STAFF_ONLY, 400],
  TEXTING_NOT_LIVE: [AI_TEXTING_WORDS.TEXTING_NOT_LIVE, 400],
  // the team step's people (sql/zella_team_save_rules.sql, D-308); the refusal also names the person (member)
  STAFF_NAME_REQUIRED: ["Enter a name for this person. Nothing was saved.", 400],
  STAFF_NAME_TOO_LONG: ["Use a name of up to 120 characters for this person. Nothing was saved.", 400],
  STAFF_ROLE_TOO_LONG: ["Use a role of up to 80 characters for this person. Nothing was saved.", 400],
  STAFF_PHONE_NOT_US: ["Enter a US phone number with its area code for this person, or leave it empty. Nothing was saved.", 400],
  STAFF_EMAIL_INVALID: ["Enter an email address like name@business.com for this person, or leave it empty. Nothing was saved.", 400],
  // the Hours and services step (sql/zella_operations_save_rules.sql); a service refusal also names the service (service)
  SERVICE_NAME_REQUIRED: ["Give this service a name. Nothing was saved.", 400],
  SERVICE_NAME_TOO_LONG: ["Use a service name of up to 120 characters. Nothing was saved.", 400],
  SERVICE_DETAIL_TOO_LONG: ["Keep this service's description to 600 characters, and its price and usual length to 60 each. Nothing was saved.", 400],
  SERVICE_DUPLICATE: ["Two services have the same name. Rename or remove one. Nothing was saved.", 400],
  SERVICES_TOO_MANY: ["A business can list up to 100 services. Remove some to save. Nothing was saved.", 400],
  HOURS_CLOSE_BEFORE_OPEN: ["A closing time must be after its opening time. Nothing was saved.", 400],
  ABOUT_TOO_LONG: ["Keep the short description to 3000 characters. Nothing was saved.", 400],
  BOOKING_INVALID: ["One of the booking choices isn't offered. Choose one from the list. Nothing was saved.", 400],
  // the automations step by plan (sql/zella_automation_plan_rules.sql, D-311); the refusal names the automation
  AUTOMATION_NOT_IN_PLAN: ["This automation isn't in the business's plan. Switch it off, add its pack on the Add ons step, or choose a plan that includes it. Nothing was saved.", 400],
  AUTOMATION_SETTING_INVALID: ["One of this automation's choices isn't offered. Choose one from the list. Nothing was saved.", 400],
};
const NOT_INSTALLED = "Setup saves need the latest Zella Voice database update. Nothing was saved.";
const SAVE_UNCONFIRMED = "The save couldn't be confirmed. Reload the page to check what was saved before you try again.";
export const LIVE_SYNC_WARNING = "Saved. Some answers didn't reach the live receptionist yet; save this step again or check Settings.";

// The audit row's request details, from the function's own request context (never caller-written values: index.ts).
export type SaveContext = { ip?: string | null; user_agent?: string | null };

// server: the service key client; actor: the signed in admin's user id (checked by the function before this call)
export async function setupSave(server: SupabaseClient, action: string, args: Json, context: SaveContext, InputError: InputErrorClass, actor: string): Promise<Json> {
  const fn = SAVE_FUNCTIONS[action];
  if (!fn) throw new InputError("Unknown action", 400);
  const coded = (code: string, message: string, status: number) => Object.assign(new InputError(message, status), { code });
  // a lost answer (the request or its reply didn't make it: no database error code) may have committed, so it is never
  // called rolled back (UX-2, NN-11); the admin reloads to see what was saved
  const unconfirmed = () => coded("SAVE_UNCONFIRMED", SAVE_UNCONFIRMED, 503);
  let answer;
  try { answer = await server.rpc(fn, { p_actor: actor, ...args, p_context: context }); } catch (e) {
    console.error(`Setup save ${action}: no answer`, e instanceof Error ? e.message : String(e));
    throw unconfirmed();
  }
  const { data, error } = answer;
  if (!error) return (data ?? {}) as Json;
  if (error.code === "PGRST202") throw coded("NOT_INSTALLED", NOT_INSTALLED, 503);
  const message = String(error.message ?? "");
  if (message.startsWith("PLAN_LANGUAGES")) {
    let plan: unknown = null;
    try { plan = JSON.parse(String((error as { details?: unknown }).details ?? "null")); } catch { plan = null; }
    throw coded("PLAN_LANGUAGES", planLanguagesMessage(plan as Parameters<typeof planLanguagesMessage>[0]), 400);
  }
  if (message.startsWith("VOICE_REFUSED")) {
    const reason = String((error as { details?: unknown }).details ?? "");
    throw coded("VOICE_REFUSED", VOICE_REASONS[reason] ?? VOICE_REASONS.UNKNOWN_VOICE, 400);
  }
  // the industry launch gate (sql/zella_industry_launch_gate.sql): a business can't be created in or moved to an
  // industry that isn't launched, unless an owner marked it a pilot with a reason
  const gate = industryGateWords({ message });
  if (gate) throw coded(message.includes("PILOT_REASON_REQUIRED") ? "PILOT_REASON_REQUIRED" : "INDUSTRY_NOT_LAUNCHED", gate, 409);
  const code = Object.keys(REFUSALS).find((c) => message === c || message.startsWith(`${c}:`) || message.startsWith(`${c} `));
  if (code?.startsWith("STAFF_")) {
    // the entry's place in the team that was sent (from 0), in the refusal's detail
    const at = Number(String((error as { details?: unknown }).details ?? ""));
    const refused = coded(code, REFUSALS[code][0], REFUSALS[code][1]);
    throw Number.isInteger(at) && at >= 0 && String((error as { details?: unknown }).details ?? "").trim() !== "" ? Object.assign(refused, { member: at }) : refused;
  }
  if (code?.startsWith("SERVICE_")) {
    // the service's place in the list that was sent (from 0), in the refusal's detail
    const raw = String((error as { details?: unknown }).details ?? "").trim();
    const at = Number(raw);
    const refused = coded(code, REFUSALS[code][0], REFUSALS[code][1]);
    throw raw !== "" && Number.isInteger(at) && at >= 0 ? Object.assign(refused, { service: at }) : refused;
  }
  if (code === "HOURS_CLOSE_BEFORE_OPEN") {
    // the weekday (0 Sunday), in the refusal's detail: the message names the day
    const day = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][Number(String((error as { details?: unknown }).details ?? "").trim())];
    throw coded(code, day ? `On ${day} a closing time is at or before its opening time. Nothing was saved.` : REFUSALS[code][0], REFUSALS[code][1]);
  }
  if (code === "AUTOMATION_NOT_IN_PLAN" || code === "AUTOMATION_SETTING_INVALID") {
    // the automation's name (not in the plan) or kind (a choice not offered), in the refusal's detail
    const which = String((error as { details?: unknown }).details ?? "").trim().slice(0, 100);
    const refused = coded(code, REFUSALS[code][0], REFUSALS[code][1]);
    throw which ? Object.assign(refused, { automation: which }) : refused;
  }
  if (code) throw coded(code, REFUSALS[code][0], REFUSALS[code][1]);
  // only a database error (a five character SQLSTATE) proves the transaction rolled back
  if (!/^[0-9A-Z]{5}$/.test(String(error.code ?? ""))) {
    console.error(`Setup save ${action}: answer lost`, error.code, message);
    throw unconfirmed();
  }
  // anything else: the transaction rolled back. The database's own text (relation and constraint names) stays in the
  // server log; the error the function answers and records for the step says nothing internal (CWE-209)
  console.error(`Setup save ${action} failed`, error.code, message);
  throw Object.assign(new Error("The setup save failed. Nothing was saved."), { code: error.code });
}

// After a save committed: never throws; any problem is the warning admins already know.
export async function liveSync(admin: SupabaseClient, businessId: string): Promise<{ liveSyncWarning?: string }> {
  try {
    const { data, error } = await admin.rpc("zella_setup_live_sync", { p_business_id: businessId });
    const warnings = Array.isArray((data as Json | null)?.warnings) ? (data as Json).warnings as unknown[] : [];
    if (error || warnings.length) {
      console.error("setup sync", businessId, error?.message ?? warnings.join("; "));
      return { liveSyncWarning: LIVE_SYNC_WARNING };
    }
    return {};
  } catch (e) {
    console.error("setup sync", businessId, e instanceof Error ? e.message : String(e));
    return { liveSyncWarning: LIVE_SYNC_WARNING };
  }
}
