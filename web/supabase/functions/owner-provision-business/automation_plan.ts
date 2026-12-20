// Create a business, the automations step by the business's plan (owner, 15 Dec 2026, D-311): what the plan in effect
// includes, each pack's price as an add-on, each automation's pack and call recordings by plan. The database decides
// (sql/zella_automation_plan_rules.sql, zella_setup_automation_plan: server only, businesses.view checked again for the
// signed in admin as the actor); this file only asks it and turns its refusals into words (ARC-3, BE-1).
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const AUTOMATION_PLAN_PERMISSIONS: Record<string, string> = { setup_automation_plan: "businesses.view" };

const REFUSALS: Record<string, [string, number]> = {
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  NOT_FOUND: ["That business wasn't found.", 404],
};

export function automationPlanHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string) {
  const { InputError, requireId } = kit;
  const handlers: Record<string, () => Promise<unknown>> = {
    setup_automation_plan: async () => {
      const { data, error } = await admin.rpc("zella_setup_automation_plan", { p_actor: userId, p_business_id: requireId(fields.businessId, "business") });
      if (error) {
        const code = (String(error.message ?? "").match(/^([A-Z_]+)\b/) ?? [])[1];
        if (code && REFUSALS[code]) throw new InputError(REFUSALS[code][0], REFUSALS[code][1]);
        if ((error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(String(error.message ?? ""))) {
          throw new InputError("The plan check for automations isn't installed on the database yet.", 503);
        }
        throw error;
      }
      return data ?? { plan: null };
    },
  };
  return { handlers };
}
