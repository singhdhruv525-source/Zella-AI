// An industry's launch status and its safety lines on the Industries page (owner, 20 Dec 2026: "Yes, owners only" and
// "Owners edit, with reason"). These ask the database functions that decide (sql/zella_industry_owner_controls.sql)
// with the signed in admin as the actor; the database checks that a Zella Voice owner changes them, the reason, the
// state the page showed (STALE), the legal review tick for a regulated industry, and writes the audit row (NN-3, ARC-2,
// DB-13). This file only checks the shape of the input and turns refusals into words.
//   industry_status_set   { industryId, launchState, expectedLaunchState, reason, legalReview }
//                         -> { industry_id, launch_state, previous, changed }
//   industry_safety_get   { industryId } -> { industry_id, lines, md5, updated_at, regulated, can_edit }
//   industry_safety_save  { industryId, lines, expectedMd5, reason, legalReview } -> { industry_id, lines, md5, updated_at, changed }
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const INDUSTRY_CONTROL_PERMISSIONS: Record<string, string> = {
  industry_status_set: "platform.configure",   // the database also requires a Zella Voice owner
  industry_safety_get: "businesses.view",
  industry_safety_save: "platform.configure",  // the same
};

export const SAFETY_LINES_MAX = 4000;
const STATES = new Set(["not_launched", "pilot", "launched"]);
const REFUSALS: Record<string, [string, number]> = {
  OWNER_REQUIRED: ["Only a Zella Voice owner changes this.", 403],
  STALE: ["Someone changed this meanwhile. Reload to see it; nothing was saved.", 409],
  LEGAL_REVIEW_REQUIRED: ["Tick that legal review is done for this regulated industry.", 400],
  REASON_REQUIRED: ["Give a reason of 10 to 500 characters.", 400],
  SAFETY_LINES_EMPTY: ["Safety lines can't be empty.", 400],
  SAFETY_LINES_TOO_LONG: [`Safety lines can be at most ${SAFETY_LINES_MAX} characters. Nothing was saved.`, 400],
  INVALID_LAUNCH_STATE: ["Choose Not launched, Pilot or Launched.", 400],
  NOT_ALLOWED: ["Your admin role doesn't allow this.", 403],
  NOT_FOUND: ["That industry wasn't found.", 404],
};

// The safety lines that say something (blank lines left out): the industries list shows the count.
export function safetyLineCount(lines: unknown): number {
  return typeof lines === "string" ? lines.split("\n").filter((l) => l.trim() !== "").length : 0;
}

export function industryControlHandlers(admin: SupabaseClient, fields: Json, kit: PlatformKit, userId: string) {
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
  const industry = () => requireId(fields.industryId, "industry");
  const state = (v: unknown) => {
    const s = text(v, 20);
    if (!STATES.has(s)) throw new InputError(REFUSALS.INVALID_LAUNCH_STATE[0]);
    return s;
  };
  // the reason goes whole: one over 500 characters is refused by the database, never cut and saved
  const reason = () => (typeof fields.reason === "string" ? fields.reason : "");
  const legal = () => fields.legalReview === true;

  const handlers: Record<string, () => Promise<unknown>> = {
    industry_status_set: async () => {
      const id = industry(), to = state(fields.launchState), from = state(fields.expectedLaunchState);
      return rpc("zella_admin_industry_status_set", { p_industry_id: id, p_launch_state: to, p_expected_launch_state: from,
        p_reason: reason(), p_legal_review: legal() });
    },
    industry_safety_get: async () => rpc("zella_admin_industry_safety_lines", { p_industry_id: industry() }),
    industry_safety_save: async () => {
      const id = industry();
      const lines = typeof fields.lines === "string" ? fields.lines : "";
      if (lines.length > SAFETY_LINES_MAX) throw new InputError(REFUSALS.SAFETY_LINES_TOO_LONG[0]);
      const md5 = text(fields.expectedMd5, 32);
      // the md5 the page read with the lines (STALE protection): without it nothing is saved
      if (!/^[0-9a-f]{32}$/.test(md5)) throw new InputError("Reload the safety lines before saving; nothing was saved.", 409);
      return rpc("zella_admin_industry_safety_lines_save", { p_industry_id: id, p_lines: lines, p_expected_md5: md5,
        p_reason: reason(), p_legal_review: legal() });
    },
  };
  return { handlers };
}

// For the industries list: each industry's launch status and regulated flag (sql/zella_industry_launch_gate.sql), null
// while those columns aren't there (never read as launched or not regulated), and how many safety lines it has.
type Extra = { launchState: string | null; regulated: boolean | null; safetyLineCount: number };
const MISSING_COLUMN = new Set(["42703", "PGRST204"]);
export async function industryExtras(admin: SupabaseClient): Promise<Map<string, Extra>> {
  const [status, configs] = await Promise.all([
    admin.from("industries").select("id, launch_state, regulated"),
    admin.from("industry_configurations").select("industry_id, safety_rules"),
  ]);
  if (status.error && !MISSING_COLUMN.has(String(status.error.code))) throw status.error;
  if (configs.error) throw configs.error;
  const out = new Map<string, Extra>();
  const lines = new Map(((configs.data ?? []) as { industry_id: string; safety_rules: string | null }[]).map((c) => [c.industry_id, safetyLineCount(c.safety_rules)]));
  for (const r of (status.error ? [] : status.data ?? []) as { id: string; launch_state: string | null; regulated: boolean | null }[]) {
    out.set(r.id, { launchState: r.launch_state ?? null, regulated: typeof r.regulated === "boolean" ? r.regulated : null, safetyLineCount: lines.get(r.id) ?? 0 });
  }
  for (const [id, n] of lines) if (!out.has(id)) out.set(id, { launchState: null, regulated: null, safetyLineCount: n });
  return out;
}
