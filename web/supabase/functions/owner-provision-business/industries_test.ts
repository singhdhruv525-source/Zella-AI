// The Industries page's edge actions (industries.ts): input checks before the database is asked, the caller's own
// session for every call (never the server key), and the database's codes in words with the code kept.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { INDUSTRY_ERRORS, INDUSTRY_PERMISSIONS, industryHandlers, moduleSlug, type IndustryKit } from "./industries.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const kit: IndustryKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  requireId: (v, label = "business") => {
    const id = typeof v === "string" ? v.trim() : "";
    if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
    return id;
  },
  InputError,
};
const IND = "3e000000-0000-0000-0000-0000000001d0";

function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) => industryHandlers(fields, kit, c).handlers[action]();

Deno.test("permissions: reads need businesses.view, changes platform.configure; index.ts knows every action", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  const want: Record<string, string> = {
    industry_page: "businesses.view", industry_draft_diff: "businesses.view", industry_safety_lines: "businesses.view", industry_draft_save: "platform.configure",
    industry_publish: "platform.configure", industry_safety_lines_save: "platform.configure", industry_status_set: "platform.configure",
    business_industry: "businesses.view", industry_update_accept: "businesses.manage", industry_update_undo: "businesses.manage",
    industry_safety_apply_all: "platform.configure",
  };
  assertEquals(INDUSTRY_PERMISSIONS, want);
  for (const [action, permission] of Object.entries(want)) assertEquals(permissionFor(action), permission);
  // the older actions stay for web apps that still use them (DB-6)
  assertEquals(permissionFor("industries_list"), "businesses.view");
  assertEquals(permissionFor("industry_save"), "platform.configure");
  assertEquals(permissionFor("industry_create"), "platform.configure");
});

Deno.test("industry_page: the request is checked, then sent as the caller with exactly the cleaned fields", async () => {
  for (const [fields, p] of [
    [{}, { launchState: "all", page: 0, size: 25 }],
    [{ launchState: "pilot", search: "  dent ", page: "2", size: 50 }, { launchState: "pilot", search: "dent", page: 2, size: 50 }],
    [{ launchState: "", search: "", page: -1, size: 7, extra: 1 }, { launchState: "all", page: 0, size: 25 }],
  ] as [Record<string, unknown>, Record<string, unknown>][]) {
    const c = caller({ data: { rows: [], totals: {} } });
    assertEquals(await run("industry_page", fields, c.client), { available: true, rows: [], totals: {} });
    assertEquals(c.calls, [["zella_admin_industries_page", { p }]]);
  }
});

Deno.test("industry_page: unknown launch state, long or non text search refused before the database; missing function says so", async () => {
  for (const fields of [{ launchState: "live" }, { search: "x".repeat(81) }, { search: 5 }]) {
    const c = caller({ data: {} });
    await assertRejects(() => run("industry_page", fields, c.client), InputError);
    assertEquals(c.calls, []);
  }
  const c = caller({ error: { code: "PGRST202", message: "Could not find the function" } });
  assertEquals(await run("industry_page", {}, c.client), { available: false });
});

Deno.test("industry_draft_save: sections only, safety lines refused, new modules get a slug, sent with the expected revision", async () => {
  const c = caller({ data: { revision: 2 } });
  await run("industry_draft_save", {
    industryId: IND, expectedRevision: 1,
    changes: { terminology: { customer: "Patient" }, modules: [{ slug: "recalls", name: "Recalls", is_active: false }, { name: "Smile & plans" }, { name: "Recalls" }] },
  }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_draft_save", {
    p_industry_id: IND, p_expected_revision: 1,
    p_changes: { terminology: { customer: "Patient" }, modules: [
      { slug: "recalls", name: "Recalls", is_active: false }, { slug: "smile-and-plans", name: "Smile & plans" }, { slug: "recalls-2", name: "Recalls" }] },
  }]]);
  for (const fields of [
    { industryId: IND, expectedRevision: 0, changes: { safety_rules: "x" } },
    { industryId: IND, expectedRevision: 0, changes: { name: "x" } },
    { industryId: IND, expectedRevision: 0, changes: {} },
    { industryId: IND, expectedRevision: -1, changes: { terminology: {} } },
    { industryId: IND, expectedRevision: 1.5, changes: { terminology: {} } },
    { industryId: "x", expectedRevision: 0, changes: { terminology: {} } },
    { industryId: IND, expectedRevision: 0, changes: { modules: [{ name: " " }] } },
  ]) {
    const d = caller({ data: {} });
    await assertRejects(() => run("industry_draft_save", fields, d.client), InputError);
    assertEquals(d.calls, []);
  }
});

Deno.test("industry_safety_lines_save, industry_publish, industry_status_set, industry_draft_diff: exact arguments", async () => {
  let c = caller({ data: {} });
  await run("industry_safety_lines_save", { industryId: IND, expectedRevision: 3, expectedVersion: 2, safetyLines: "  Never advise. ", reason: " Counsel wording ", legalReviewConfirmed: true }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_safety_lines_save", { p_industry_id: IND, p_safety_lines: "Never advise.", p_expected_revision: 3, p_expected_version: 2, p_reason: "Counsel wording", p_legal_review_confirmed: true }]]);
  c = caller({ data: {} });
  await run("industry_safety_lines_save", { industryId: IND, expectedRevision: 0, expectedVersion: 1, safetyLines: "x", reason: "Counsel wording", legalReviewConfirmed: "yes" }, c.client);
  assertEquals((c.calls[0][1] as Record<string, unknown>).p_legal_review_confirmed, false);
  c = caller({ data: {} });
  await run("industry_publish", { industryId: IND, expectedRevision: 4, note: " v2 " }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_publish", { p_industry_id: IND, p_expected_revision: 4, p_note: "v2" }]]);
  c = caller({ data: {} });
  await run("industry_status_set", { industryId: IND, launchState: "pilot", regulated: true, expectedLaunchState: "not_launched", expectedRegulated: false, reason: "First pilot signed" }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_status_set", { p_industry_id: IND, p_launch_state: "pilot", p_regulated: true, p_expected_launch_state: "not_launched", p_expected_regulated: false, p_reason: "First pilot signed" }]]);
  c = caller({ data: { current_version: 1 } });
  assertEquals(await run("industry_safety_lines", { industryId: IND }, c.client), { current_version: 1 });
  assertEquals(c.calls, [["zella_admin_industry_safety_lines", { p_industry_id: IND }]]);
  c = caller({ data: { changed: true } });
  assertEquals(await run("industry_draft_diff", { industryId: IND }, c.client), { changed: true });
  assertEquals(c.calls, [["zella_admin_industry_draft_diff", { p_industry_id: IND }]]);
  for (const [action, fields] of [
    ["industry_publish", { industryId: IND, expectedRevision: 0 }],
    ["industry_publish", { industryId: IND, expectedRevision: 1, note: "x".repeat(501) }],
    ["industry_safety_lines_save", { industryId: IND, expectedRevision: 0, expectedVersion: 1, safetyLines: "x".repeat(4001), reason: "Counsel wording" }],
    ["industry_safety_lines_save", { industryId: IND, expectedRevision: 0, expectedVersion: 1, safetyLines: "x" }],
    ["industry_safety_lines_save", { industryId: IND, expectedRevision: 0, safetyLines: "x", reason: "Counsel wording" }],
    ["industry_safety_lines", { industryId: "nope" }],
    ["industry_status_set", { industryId: IND, launchState: "live", regulated: true, expectedLaunchState: "pilot", expectedRegulated: true, reason: "x" }],
    ["industry_status_set", { industryId: IND, launchState: "pilot", regulated: "yes", expectedLaunchState: "pilot", expectedRegulated: true, reason: "x" }],
    ["industry_draft_diff", { industryId: "nope" }],
  ] as [string, Record<string, unknown>][]) {
    const d = caller({ data: {} });
    await assertRejects(() => run(action, fields, d.client), InputError);
    assertEquals(d.calls, []);
  }
});

Deno.test("the database's codes come back in words with the code kept; anything else is passed on", async () => {
  for (const code of Object.keys(INDUSTRY_ERRORS)) {
    const c = caller({ error: { message: `${code}`, code: "P0001" } });
    const e = await assertRejects(() => run("industry_publish", { industryId: IND, expectedRevision: 1 }, c.client), InputError);
    assertEquals([(e as InputError).message, (e as InputError).status, (e as unknown as { code: string }).code], [...INDUSTRY_ERRORS[code], code]);
  }
  const c = caller({ error: { message: "Could not find the function", code: "PGRST202" } });
  const e = await assertRejects(() => run("industry_publish", { industryId: IND, expectedRevision: 1 }, c.client), InputError);
  assertEquals((e as unknown as { code: string }).code, "NOT_INSTALLED");
  const other = caller({ error: { message: "connection reset", code: "08006" } });
  await assertRejects(() => run("industry_publish", { industryId: IND, expectedRevision: 1 }, other.client));
  // every word list follows the brand rule (NN-12): no bare "Zella"
  for (const [words] of Object.values(INDUSTRY_ERRORS)) assertEquals(/Zella(?! Voice)/.test(words), false);
});

Deno.test("without the caller's client nothing runs", async () => {
  await assertRejects(() => run("industry_page", {}), InputError);
});

Deno.test("moduleSlug: like the old industry_save, unique within the list", () => {
  const used = new Set<string>(["recalls"]);
  assertEquals([moduleSlug("Recalls", used), moduleSlug("Smile & Plans!", used), moduleSlug("***", used)], ["recalls-2", "smile-and-plans", "item"]);
});

const UPD = "3e000000-0000-0000-0000-0000000000a1";
const BIZ = "3e000000-0000-0000-0000-00000000b001";

Deno.test("I1 and I2: business_industry, accept, undo and apply to all send exactly the cleaned fields", async () => {
  let c = caller({ data: { version: 1 } });
  assertEquals(await run("business_industry", { businessId: BIZ }, c.client), { version: 1 });
  assertEquals(c.calls, [["zella_business_industry", { p_business_id: BIZ }]]);
  c = caller({ data: {} });
  await run("industry_update_accept", { updateId: UPD, expectedVersion: 1, reason: " The owner asked by phone " }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_update_accept", { p_update_id: UPD, p_expected_version: 1, p_reason: "The owner asked by phone" }]]);
  c = caller({ data: {} });
  await run("industry_update_undo", { updateId: UPD, expectedVersion: 3, reason: "The owner changed their mind" }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_update_undo", { p_update_id: UPD, p_expected_version: 3, p_reason: "The owner changed their mind" }]]);
  c = caller({ data: {} });
  await run("industry_safety_apply_all", { industryId: IND, version: 3, reason: "Urgent fix from counsel", confirm: "APPLY TO ALL" }, c.client);
  assertEquals(c.calls, [["zella_admin_industry_safety_apply_all", { p_industry_id: IND, p_section: "safety_rules", p_version: 3, p_reason: "Urgent fix from counsel", p_confirm: "APPLY TO ALL" }]]);
  for (const [action, fields] of [
    ["business_industry", { businessId: "x" }],
    ["industry_update_accept", { updateId: UPD, expectedVersion: 0, reason: "The owner asked by phone" }],
    ["industry_update_accept", { updateId: UPD, expectedVersion: 1 }],
    ["industry_update_undo", { updateId: "x", expectedVersion: 1, reason: "The owner changed their mind" }],
    ["industry_safety_apply_all", { industryId: IND, version: 3, reason: "Urgent fix from counsel", confirm: "APPLY TO ALL", section: "terminology" }],
    ["industry_safety_apply_all", { industryId: IND, version: 0, reason: "Urgent fix from counsel", confirm: "APPLY TO ALL" }],
    ["industry_safety_apply_all", { industryId: IND, version: 3, reason: "Urgent fix from counsel", confirm: 5 }],
  ] as [string, Record<string, unknown>][]) {
    const d = caller({ data: {} });
    await assertRejects(() => run(action, fields, d.client), InputError);
    assertEquals(d.calls, []);
  }
});

Deno.test("the new refusals have words", () => {
  for (const code of ["UNDO_EXPIRED", "SAFETY_LINES_ONLY", "CONFIRMATION_REQUIRED"]) assertEquals(typeof INDUSTRY_ERRORS[code]?.[0], "string");
});
