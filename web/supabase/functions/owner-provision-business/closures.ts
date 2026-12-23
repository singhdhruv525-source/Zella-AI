// Closed days in Create Business (owner, 14 Dec 2026, step 5: "Closed days" in the approved mock-up). A Zella Voice admin
// isn't a member of the business, so these ask the audited admin functions (sql/zella_setup_closures.sql) with the signed
// in admin as the actor; the database checks businesses.view or businesses.manage again, takes the business from the
// closure's own row, applies the same rules as the members' functions and writes the audit row (TEN-6, ARC-3, DB-13).
// This file only checks the shape of the input and turns refusals into words.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const CLOSURE_PERMISSIONS: Record<string, string> = {
  setup_closures: "businesses.view",
  setup_closure_add: "businesses.manage",
  setup_closure_delete: "businesses.manage",
};

const REFUSALS: Record<string, [string, number]> = {
  BAD_DATES: ["The end date must be on or after the start date, at most a year later. Nothing was saved.", 400],
  IN_THE_PAST: ["That day is in the past. Nothing was saved.", 400],
  BAD_HOURS: ["Special hours need an opening and a closing time, with the closing time later. Nothing was saved.", 400],
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  BUSINESS_NOT_FOUND: ["That business wasn't found.", 404],
  NOT_FOUND: ["That closed day wasn't found. It may have been removed already.", 404],
};
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_RE = /^([01]\d|2[0-3]):[0-5]\d$/;

export function closureHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string) {
  const { text, InputError, requireId } = kit;
  const rpc = async (fn: string, args: Json) => {
    const { data, error } = await admin.rpc(fn, { p_actor: userId, ...args });
    if (error) {
      const code = (String(error.message ?? "").match(/^([A-Z_]+)\b/) ?? [])[1];
      if (code && REFUSALS[code]) throw new InputError(REFUSALS[code][0], REFUSALS[code][1]);
      if ((error as { code?: string }).code === "PGRST202" || /Could not find the function/.test(String(error.message ?? ""))) {
        throw new InputError("This isn't installed on the database yet, so nothing was changed.", 503);
      }
      throw error;
    }
    return data;
  };
  const date = (v: unknown, what: string) => {
    const d = text(v, 10);
    if (!DATE_RE.test(d) || isNaN(new Date(`${d}T00:00:00Z`).getTime())) throw new InputError(`Enter the ${what} date.`);
    return d;
  };
  const business = () => requireId(fields.businessId, "business");

  const handlers: Record<string, () => Promise<unknown>> = {
    setup_closures: async () => ({ closures: await rpc("zella_setup_closures", { p_business_id: business() }) }),
    setup_closure_add: async () => {
      const opens = text(fields.opens, 5), closes = text(fields.closes, 5);
      if (Boolean(opens) !== Boolean(closes) || (opens && (!TIME_RE.test(opens) || !TIME_RE.test(closes)))) {
        throw new InputError(REFUSALS.BAD_HOURS[0]);
      }
      const id = await rpc("zella_setup_closure_add", {
        p_business_id: business(), p_starts_on: date(fields.startsOn, "start"), p_ends_on: date(fields.endsOn, "end"),
        p_label: text(fields.label, 80) || "Closed", p_opens: opens || null, p_closes: closes || null,
      });
      return { id };
    },
    setup_closure_delete: async () => ({
      removed: await rpc("zella_setup_closure_delete", { p_business_id: business(), p_closure_id: requireId(fields.closureId, "closed day") }),
    }),
  };
  return { handlers };
}
