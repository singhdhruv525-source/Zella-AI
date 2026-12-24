// An industry's launch status, safety lines and CRM on the Industries page (owner, 20 Dec 2026: "Yes, owners only" and
// "Owners edit, with reason"). These ask the database functions that decide (sql/zella_industry_owner_controls.sql)
// with the signed in admin as the actor; the database checks that a Zella Voice owner changes them, the reason, the
// state the page showed (STALE), the legal review tick for a regulated industry, and writes the audit row (NN-3, ARC-2,
// DB-13). This file only checks the shape of the input and turns refusals into words.
//   industry_status_set   { industryId, launchState, expectedLaunchState, reason, legalReview }
//                         -> { industry_id, launch_state, previous, changed }
//   industry_safety_get   { industryId } -> { industry_id, lines, md5, updated_at, regulated, can_edit }
//   industry_safety_save  { industryId, lines, expectedMd5, reason, legalReview } -> { industry_id, lines, md5, updated_at, changed }
// The industry page's CRM tab (owner, 23 Dec 2026, D-366; sql/zella_industry_crm_dashboard.sql): the dashboard its CRM
// uses and the parts it has. The database checks the permission, the reason, what the page showed (STALE) and who loses
// what (COUNT_CHANGED), and writes the audit row.
//   industry_crm_get        { industryId } -> { industry_id, dashboard, parts, version, operations_label, businesses, can_edit }
//   industry_dashboard_set  { industryId, dashboard, expectedDashboard, reason } -> { dashboard, previous, businesses, changed }
//   industry_part_set       { industryId, part, enabled, expectedVersion, losing, reason } -> { part, on, version, change, changed }
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";

type Json = Record<string, unknown>;

export const INDUSTRY_CONTROL_PERMISSIONS: Record<string, string> = {
  industry_status_set: "platform.configure",   // the database also requires a Zella Voice owner
  industry_safety_get: "businesses.view",
  industry_safety_save: "platform.configure",  // the same
  industry_crm_get: "businesses.view",
  industry_dashboard_set: "platform.configure",
  industry_part_set: "platform.configure",
};

export const SAFETY_LINES_MAX = 4000;
const STATES = new Set(["not_launched", "pilot", "launched"]);
// the nine dashboards of ARCHITECTURE 18.4a.4 (the table's own check has the same list)
export const CRM_DASHBOARDS = new Set(["crm", "real-estate", "hotel", "hospital", "school", "logistics", "pos", "ecommerce", "projects"]);
const REFUSALS: Record<string, [string, number]> = {
  OWNER_REQUIRED: ["Only a Zella Voice owner changes this.", 403],
  STALE: ["Someone changed this meanwhile. Reload to see it; nothing was saved.", 409],
  LEGAL_REVIEW_REQUIRED: ["Tick that legal review is done for this regulated industry.", 400],
  REASON_REQUIRED: ["Give a reason of 10 to 500 characters.", 400],
  SAFETY_LINES_EMPTY: ["Safety lines can't be empty.", 400],
  SAFETY_LINES_TOO_LONG: [`Safety lines can be at most ${SAFETY_LINES_MAX} characters. Nothing was saved.`, 400],
  INVALID_LAUNCH_STATE: ["Choose Not launched, Pilot or Launched.", 400],
  INVALID_DASHBOARD: ["Choose one of the nine dashboards.", 400],
  UNKNOWN_PART: ["That part of the CRM isn't known. Reload the page.", 400],
  PART_NEEDS: ["Turn Calendar on first. This part needs it.", 409],
  COUNT_CHANGED: ["More businesses would lose something than this page showed. Reload to see who; nothing was saved.", 409],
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
  // who the page said loses what: part -> whole count, anything else left out (the database then counts it as none)
  const losing = (v: unknown) => Object.fromEntries(Object.entries(kit.obj(v)).slice(0, 20)
    .filter(([k, n]) => /^[a-z_]{1,40}$/.test(k) && Number.isInteger(n) && (n as number) >= 0));
  const legal = () => fields.legalReview === true;

  const handlers: Record<string, () => Promise<unknown>> = {
    industry_status_set: async () => {
      const id = industry(), to = state(fields.launchState), from = state(fields.expectedLaunchState);
      return rpc("zella_admin_industry_status_set", { p_industry_id: id, p_launch_state: to, p_expected_launch_state: from,
        p_reason: reason(), p_legal_review: legal() });
    },
    industry_crm_get: async () => rpc("zella_admin_industry_crm", { p_industry_id: industry() }),
    industry_dashboard_set: async () => {
      const id = industry(), to = text(fields.dashboard, 20), from = text(fields.expectedDashboard, 20);
      if (!CRM_DASHBOARDS.has(to)) throw new InputError(REFUSALS.INVALID_DASHBOARD[0]);
      return rpc("zella_admin_industry_dashboard_set", { p_industry_id: id, p_dashboard: to, p_expected: from, p_reason: reason() });
    },
    industry_part_set: async () => {
      const id = industry(), version = text(fields.expectedVersion, 32);
      if (typeof fields.enabled !== "boolean") throw new InputError("Choose on or off.");
      if (!/^[0-9a-f]{32}$/.test(version)) throw new InputError("Reload the page before changing a part; nothing was saved.", 409);
      return rpc("zella_admin_industry_part_set", { p_industry_id: id, p_part: text(fields.part, 40), p_enabled: fields.enabled,
        p_expected_version: version, p_expected_losing: losing(fields.losing), p_reason: reason() });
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
type Extra = { launchState: string | null; regulated: boolean | null; safetyLineCount: number; crmDashboard: string | null };
const MISSING_COLUMN = new Set(["42703", "PGRST204"]);
export async function industryExtras(admin: SupabaseClient): Promise<Map<string, Extra>> {
  const [status, configs, dashboards] = await Promise.all([
    admin.from("industries").select("id, launch_state, regulated"),
    admin.from("industry_configurations").select("industry_id, safety_rules"),
    admin.from("industry_configurations").select("industry_id, crm_dashboard"),   // sql/zella_industry_crm_dashboard.sql
  ]);
  if (status.error && !MISSING_COLUMN.has(String(status.error.code))) throw status.error;
  if (configs.error) throw configs.error;
  if (dashboards.error && !MISSING_COLUMN.has(String(dashboards.error.code))) throw dashboards.error;
  // null while the column isn't there: the page then says Not known, never a guess
  const dash = new Map(((dashboards.error ? [] : dashboards.data ?? []) as { industry_id: string; crm_dashboard: string }[]).map((c) => [c.industry_id, c.crm_dashboard]));
  const out = new Map<string, Extra>();
  const lines = new Map(((configs.data ?? []) as { industry_id: string; safety_rules: string | null }[]).map((c) => [c.industry_id, safetyLineCount(c.safety_rules)]));
  for (const r of (status.error ? [] : status.data ?? []) as { id: string; launch_state: string | null; regulated: boolean | null }[]) {
    out.set(r.id, { launchState: r.launch_state ?? null, regulated: typeof r.regulated === "boolean" ? r.regulated : null, safetyLineCount: lines.get(r.id) ?? 0, crmDashboard: dash.get(r.id) ?? null });
  }
  for (const [id, n] of lines) if (!out.has(id)) out.set(id, { launchState: null, regulated: null, safetyLineCount: n, crmDashboard: dash.get(id) ?? null });
  return out;
}
