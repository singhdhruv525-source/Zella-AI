// An industry's launch status and safety lines (owner, 20 Dec 2026; sql/zella_industry_owner_controls.sql): each action
// asks the one database function that decides, with the signed in admin as the actor (never one from the request),
// checks the shape of the input first, and turns the database's refusals into plain words with their status.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { INDUSTRY_CONTROL_PERMISSIONS, industryControlHandlers, safetyLineCount } from "./industry_controls.ts";
import { permissionFor } from "./index.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v: unknown) => { if (typeof v !== "string" || !/^[0-9a-f-]{36}$/.test(v)) throw new InputError("Missing id"); return v; }, InputError,
} as never;
type Json = Record<string, unknown>;
const I = "d4000000-0000-0000-0000-000000000001";
function db(answer: () => { data?: unknown; error?: string; code?: string } = () => ({ data: { ok: true } })) {
  const calls: [string, Json][] = [];
  const admin = { rpc: (fn: string, args: Json) => {
    calls.push([fn, args]); const a = answer();
    return Promise.resolve({ data: a.data ?? null, error: a.error ? { message: a.error, code: a.code } : null });
  } } as unknown as SupabaseClient;
  return { admin, calls };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json) => industryControlHandlers(d.admin, fields, kit, "signed-in-admin").handlers[action]();
const refusal = async (code: string, action: string, fields: Json, words: RegExp, status: number) => {
  const e = await assertRejects(() => run(db(() => ({ error: `${code}` })), action, fields)) as InputError;
  assertEquals(words.test(e.message), true, `${code}: ${e.message}`);
  assertEquals(e.status, status, code);
};
const WHY = "Counsel reviewed calling and texting";
const M = "0123456789abcdef0123456789abcdef";

Deno.test("each action has its permission, checked by index.ts too; the database decides who is an owner", () => {
  assertEquals(INDUSTRY_CONTROL_PERMISSIONS, { industry_status_set: "platform.configure", industry_safety_get: "businesses.view", industry_safety_save: "platform.configure",
    industry_crm_get: "businesses.view", industry_dashboard_set: "platform.configure", industry_part_set: "platform.configure" });
  for (const a of Object.keys(INDUSTRY_CONTROL_PERMISSIONS)) assertEquals(permissionFor(a), INDUSTRY_CONTROL_PERMISSIONS[a]);
});

Deno.test("the actor is always the signed in admin, and each field reaches its parameter", async () => {
  const d = db();
  await run(d, "industry_status_set", { industryId: I, launchState: "pilot", expectedLaunchState: "not_launched", reason: WHY, legalReview: true, p_actor: "someone-else" });
  assertEquals(d.calls[0], ["zella_admin_industry_status_set", { p_actor: "signed-in-admin", p_industry_id: I, p_launch_state: "pilot",
    p_expected_launch_state: "not_launched", p_reason: WHY, p_legal_review: true }]);
  await run(d, "industry_safety_get", { industryId: I });
  assertEquals(d.calls[1], ["zella_admin_industry_safety_lines", { p_actor: "signed-in-admin", p_industry_id: I }]);
  await run(d, "industry_safety_save", { industryId: I, lines: "- Never diagnose.", expectedMd5: M, reason: WHY, legalReview: false });
  assertEquals(d.calls[2], ["zella_admin_industry_safety_lines_save", { p_actor: "signed-in-admin", p_industry_id: I, p_lines: "- Never diagnose.",
    p_expected_md5: M, p_reason: WHY, p_legal_review: false }]);
});

Deno.test("the shape is checked before the database is asked: a state, an md5, lines within 4000 characters", async () => {
  const d = db();
  await assertRejects(() => run(d, "industry_status_set", { industryId: I, launchState: "opened", expectedLaunchState: "pilot", reason: WHY }));
  await assertRejects(() => run(d, "industry_status_set", { industryId: "nope", launchState: "pilot", expectedLaunchState: "pilot", reason: WHY }));
  await assertRejects(() => run(d, "industry_safety_save", { industryId: I, lines: "x", reason: WHY }));
  await assertRejects(() => run(d, "industry_safety_save", { industryId: I, lines: "x".repeat(4001), expectedMd5: M, reason: WHY }));
  // a long text is refused whole, never cut and saved
  assertEquals(d.calls.length, 0);
  // a legal review tick is only a real true
  await run(d, "industry_status_set", { industryId: I, launchState: "pilot", expectedLaunchState: "not_launched", reason: WHY, legalReview: "yes" });
  assertEquals(d.calls[0][1].p_legal_review, false);
});

Deno.test("the database's refusals in plain words, with their status", async () => {
  const st = { industryId: I, launchState: "pilot", expectedLaunchState: "not_launched", reason: WHY };
  await refusal("OWNER_REQUIRED", "industry_status_set", st, /^Only a Zella Voice owner changes this\.$/, 403);
  await refusal("STALE", "industry_status_set", st, /^Someone changed this meanwhile\. Reload to see it; nothing was saved\.$/, 409);
  await refusal("LEGAL_REVIEW_REQUIRED", "industry_status_set", st, /^Tick that legal review is done for this regulated industry\.$/, 400);
  await refusal("REASON_REQUIRED", "industry_status_set", st, /^Give a reason of 10 to 500 characters\.$/, 400);
  await refusal("NOT_FOUND", "industry_status_set", st, /industry wasn't found/, 404);
  const sv = { industryId: I, lines: "- a", expectedMd5: M, reason: WHY };
  await refusal("SAFETY_LINES_EMPTY", "industry_safety_save", sv, /^Safety lines can't be empty\.$/, 400);
  await refusal("SAFETY_LINES_TOO_LONG", "industry_safety_save", sv, /4000 characters/, 400);
  await refusal("NOT_ALLOWED", "industry_safety_get", { industryId: I }, /role doesn't allow/, 403);
  const e = await assertRejects(() => run(db(() => ({ error: "Could not find the function", code: "PGRST202" })), "industry_safety_get", { industryId: I })) as InputError;
  assertEquals(e.status, 503);
});

Deno.test("safetyLineCount counts the lines that say something", () => {
  assertEquals(safetyLineCount("- Never diagnose.\n\n- Never give results.\n   \n"), 2);
  assertEquals(safetyLineCount(""), 0);
  assertEquals(safetyLineCount(null), 0);
});

import { industryExtras } from "./industry_controls.ts";
const reads = (tables: Record<string, { data?: unknown; error?: { code?: string; message?: string } }>) => ({
  from: (t: string) => ({ select: () => Promise.resolve({ data: tables[t]?.data ?? null, error: tables[t]?.error ?? null }) }),
}) as unknown as SupabaseClient;

Deno.test("industryExtras: each industry's launch status, regulated flag and safety line count", async () => {
  const out = await industryExtras(reads({
    industries: { data: [{ id: "a", launch_state: "launched", regulated: false }, { id: "b", launch_state: "not_launched", regulated: true }] },
    industry_configurations: { data: [{ industry_id: "b", safety_rules: "- one\n\n- two\n", crm_dashboard: "hospital" }] },
  }));
  assertEquals(out.get("a"), { launchState: "launched", regulated: false, safetyLineCount: 0, crmDashboard: null });
  assertEquals(out.get("b"), { launchState: "not_launched", regulated: true, safetyLineCount: 2, crmDashboard: "hospital" });
});

Deno.test("industryExtras: columns not there yet read as null, never as launched or not regulated; other errors are passed on", async () => {
  const missing = { code: "42703", message: "column industries.launch_state does not exist" };
  const out = await industryExtras(reads({ industries: { error: missing }, industry_configurations: { data: [{ industry_id: "a", safety_rules: "- x" }] } }));
  assertEquals(out.get("a"), { launchState: null, regulated: null, safetyLineCount: 1, crmDashboard: null });
  await assertRejects(() => industryExtras(reads({ industries: { error: { code: "57014", message: "statement timeout" } } })));
});

Deno.test("industryExtras: a database without the dashboard column still lists the industries, with the dashboard not known", async () => {
  const admin = { from: (t: string) => ({ select: (cols: string) => Promise.resolve(cols.includes("crm_dashboard")
    ? { data: null, error: { code: "42703", message: "column does not exist" } }
    : { data: t === "industries" ? [{ id: "a", launch_state: "launched", regulated: false }] : [{ industry_id: "a", safety_rules: null }], error: null }) }) } as unknown as SupabaseClient;
  assertEquals((await industryExtras(admin)).get("a"), { launchState: "launched", regulated: false, safetyLineCount: 0, crmDashboard: null });
});

// The CRM tab (owner, 23 Dec 2026, D-366; sql/zella_industry_crm_dashboard.sql)
Deno.test("CRM tab: the actor is the signed in admin and each field reaches its parameter", async () => {
  const d = db();
  await run(d, "industry_crm_get", { industryId: I, p_actor: "someone-else" });
  await run(d, "industry_dashboard_set", { industryId: I, dashboard: "crm", expectedDashboard: "logistics", reason: WHY });
  await run(d, "industry_part_set", { industryId: I, part: "dispatch", enabled: false, expectedVersion: M, losing: { dispatch: 14, "x'": 1, waitlist: "2", checkins: -1 }, reason: WHY });
  assertEquals(d.calls, [
    ["zella_admin_industry_crm", { p_actor: "signed-in-admin", p_industry_id: I }],
    ["zella_admin_industry_dashboard_set", { p_actor: "signed-in-admin", p_industry_id: I, p_dashboard: "crm", p_expected: "logistics", p_reason: WHY }],
    ["zella_admin_industry_part_set", { p_actor: "signed-in-admin", p_industry_id: I, p_part: "dispatch", p_enabled: false, p_expected_version: M, p_expected_losing: { dispatch: 14 }, p_reason: WHY }],
  ]);
});

Deno.test("CRM tab: a dashboard outside the nine, a missing on or off and a missing version never reach the database", async () => {
  const d = db();
  await assertRejects(() => run(d, "industry_dashboard_set", { industryId: I, dashboard: "warehouse", expectedDashboard: "crm", reason: WHY }));
  await assertRejects(() => run(d, "industry_part_set", { industryId: I, part: "dispatch", enabled: "no", expectedVersion: M, reason: WHY }));
  await assertRejects(() => run(d, "industry_part_set", { industryId: I, part: "dispatch", enabled: false, reason: WHY }));
  assertEquals(d.calls.length, 0);
});

Deno.test("CRM tab: the refusals in plain words", async () => {
  const p = { industryId: I, part: "waitlist", enabled: true, expectedVersion: M, reason: WHY };
  await refusal("PART_NEEDS", "industry_part_set", p, /^Turn Calendar on first\. This part needs it\.$/, 409);
  await refusal("COUNT_CHANGED", "industry_part_set", p, /nothing was saved\.$/, 409);
  await refusal("UNKNOWN_PART", "industry_part_set", p, /Reload the page/, 400);
  await refusal("NOT_ALLOWED", "industry_dashboard_set", { industryId: I, dashboard: "crm", expectedDashboard: "pos", reason: WHY }, /admin role doesn't allow/, 403);
});
