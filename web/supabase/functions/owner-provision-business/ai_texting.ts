// Two way AI texting on the Create Business wizard's Automations step (architecture §14.3; sql/zella_ai_texting.sql).
// setup_load_ai_texting reads what the business may have and what is saved; setup_save_ai_texting saves the business's
// own switch, bookings by text and the reply limit. The database decides everything (ARC-2): who may have it (Apex,
// a Custom plan that includes it, or Core and Nova with the $19 a month add-on), a regulated industry (always the team),
// and the input. This module only checks the shape of the request, calls the function as the admin, and puts its answer
// in words (BE-1). Saving it on never texts anyone: replies stay dry runs until Zella Voice texting and AI texting are
// both switched on by the owners (NN-3). Tested in ai_texting_test.ts.
import type { SupabaseClient } from "@supabase/supabase-js";

type Json = Record<string, unknown>;
type InputErrorClass = new (message: string, status?: number) => Error;
type Save = (action: string, args: Json) => Promise<Json>;

// The words for the database's refusals (DB-12). Both refusals rolled the save back: nothing was saved.
export const AI_TEXTING_WORDS = {
  PLAN_NOT_INCLUDED: "Two way AI texting isn't in this plan. Add it for $19 a month on the Add ons step, or choose Apex. Nothing was saved.",
  PLAN_NOT_INCLUDED_CUSTOM: "Two way AI texting isn't in this business's Custom plan. Change the Custom plan to include it. Nothing was saved.",
  REGULATED_STAFF_ONLY: "This industry can't use AI text replies. Every text goes to the business's team. Nothing was saved.",
  TEXTING_NOT_LIVE: "Two way AI texting can be switched on once Zella Voice texting is live. Nothing was saved.",
  NOT_ALLOWED: "Your admin role can't change business setup (it needs businesses.manage).",
  NOT_FOUND: "Business not found",
  NOT_INSTALLED: "Two way AI texting needs the latest Zella Voice database update.",
  LOAD_FAILED: "Two way AI texting couldn't be loaded. Reload the page to try again.",
} as const;

// The input, exactly: three fields, no others (SEC-13). The database checks them again.
export function cleanAiTexting(raw: unknown, InputError: InputErrorClass): { enabled: boolean; bookingsByText: boolean; maxRepliesPerHour: number } {
  const input = raw && typeof raw === "object" && !Array.isArray(raw) ? raw as Json : null;
  const keys = input ? Object.keys(input) : [];
  const allowed = ["enabled", "bookingsByText", "maxRepliesPerHour"];
  if (!input || keys.some((k) => !allowed.includes(k)) || typeof input.enabled !== "boolean" || typeof input.bookingsByText !== "boolean"
      || typeof input.maxRepliesPerHour !== "number" || !Number.isInteger(input.maxRepliesPerHour)
      || input.maxRepliesPerHour < 1 || input.maxRepliesPerHour > 5) {
    throw new InputError("Something in the request wasn't valid. Reload the page and try again. Nothing was saved.", 400);
  }
  return { enabled: input.enabled, bookingsByText: input.bookingsByText, maxRepliesPerHour: input.maxRepliesPerHour };
}

// The read: the same object the save answers with. server: the service key client; actor: the signed in admin, whom the
// database checks again (zella_setup_save_authorize).
export async function loadAiTexting(server: SupabaseClient, actor: string, businessId: string, InputError: InputErrorClass): Promise<Json> {
  let answer;
  try { answer = await server.rpc("zella_setup_load_ai_texting", { p_actor: actor, p_business_id: businessId }); } catch (e) {
    console.error("AI texting load: no answer", e instanceof Error ? e.message : String(e));
    throw new InputError(AI_TEXTING_WORDS.LOAD_FAILED, 503);
  }
  const { data, error } = answer;
  if (!error) return (data ?? {}) as Json;
  const message = String(error.message ?? "");
  if (error.code === "PGRST202") throw new InputError(AI_TEXTING_WORDS.NOT_INSTALLED, 503);
  if (message.startsWith("NOT_ALLOWED")) throw new InputError(AI_TEXTING_WORDS.NOT_ALLOWED, 403);
  if (message.startsWith("NOT_FOUND")) throw new InputError(AI_TEXTING_WORDS.NOT_FOUND, 404);
  console.error("AI texting load failed", error.code, message);
  throw new InputError(AI_TEXTING_WORDS.LOAD_FAILED, 500);
}

// The save, through the setup saves' one path (setup_saves.ts: one transaction, audit row, refusals in words). A plan
// refusal for a Custom plan gets the Custom words: the business's offer is read again to tell which (never guessed).
export async function saveAiTexting(fields: Json, save: Save, load: () => Promise<Json>, InputError: InputErrorClass): Promise<Json> {
  const businessId = String(fields.businessId ?? "");
  const input = cleanAiTexting(fields.input, InputError);
  try {
    return await save("setup_save_ai_texting", { p_business_id: businessId, p_input: input });
  } catch (e) {
    if ((e as { code?: unknown }).code === "PLAN_NOT_INCLUDED") {
      let offer: unknown = null;
      try { offer = (await load()).offer; } catch { offer = null; }
      if (offer === "custom_not_included") throw Object.assign(new InputError(AI_TEXTING_WORDS.PLAN_NOT_INCLUDED_CUSTOM, 400), { code: "PLAN_NOT_INCLUDED" });
    }
    throw e;
  }
}
