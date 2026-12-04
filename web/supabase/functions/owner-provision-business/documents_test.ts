// The Verification desk's edge actions (platform.ts documents_page and document_decide): input checks before the
// database is asked, the caller's own session for the call, and the database's codes in words with the code kept.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DOCUMENT_ERRORS, PLATFORM_PERMISSIONS, platformHandlers, type PlatformKit } from "./platform.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v, label = "business") => {
    const id = typeof v === "string" ? v.trim() : "";
    if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
    return id;
  },
  InputError,
};
const DOC = "3e000000-0000-0000-0000-00000000d0c0";
const BIZ = "3e000000-0000-0000-0000-00000000b000";
const ALL = { name_matches: true, current: true, readable: true };

// The server-key client must never be used by these actions; the caller's client records each rpc call.
const serverKey = new Proxy({}, { get: () => { throw new Error("the server key client was used"); } }) as unknown as SupabaseClient;
function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) =>
  platformHandlers(serverKey, fields, kit, "user", "zella_owner", c).handlers[action]();

Deno.test("both actions need businesses.manage, like the queue they replace", async () => {
  // index.ts starts the server when it is imported; here it must not (as detail_test.ts does)
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  assertEquals(PLATFORM_PERMISSIONS.documents_page, "businesses.manage");
  assertEquals(PLATFORM_PERMISSIONS.document_decide, "businesses.manage");
  assertEquals(permissionFor("documents_page"), "businesses.manage");
  assertEquals(permissionFor("document_decide"), "businesses.manage");
  // the older actions stay for web apps that still use them (DB-6)
  assertEquals(permissionFor("documents_queue"), "businesses.manage");
  assertEquals(permissionFor("document_review"), "businesses.manage");
});

Deno.test("documents_page: the request is checked, then sent as the caller with exactly the cleaned fields", async () => {
  for (const [fields, p] of [
    [{}, { status: "pending_review", page: 0, size: 25 }],
    [{ status: "missing", page: 3, size: 100 }, { status: "missing", page: 3, size: 100 }],
    [{ status: "all", page: "2", size: "50", businessId: BIZ }, { status: "all", page: 2, size: 50, businessId: BIZ }],
    [{ status: "rejected", page: -4, size: 7 }, { status: "rejected", page: 0, size: 25 }],
    [{ status: "verified", page: 2.9, extra: "ignored" }, { status: "verified", page: 2, size: 25 }],
  ] as [Record<string, unknown>, Record<string, unknown>][]) {
    const c = caller({ data: { rows: [], totals: {} } });
    assertEquals(await run("documents_page", fields, c.client), { available: true, rows: [], totals: {} });
    assertEquals(c.calls, [["zella_admin_documents_page", { p }]]);
  }
});

Deno.test("documents_page: an unknown status or a malformed business is refused before the database is asked", async () => {
  for (const fields of [{ status: "replaced" }, { status: "everything" }, { businessId: "not-an-id" }, { businessId: 5 }]) {
    const c = caller({ data: {} });
    await assertRejects(() => run("documents_page", fields, c.client), InputError);
    assertEquals(c.calls, []);
  }
});

Deno.test("documents_page: a database without the function says so, so the screen can use documents_queue", async () => {
  const c = caller({ error: { code: "PGRST202", message: "Could not find the function" } });
  assertEquals(await run("documents_page", {}, c.client), { available: false });
});

Deno.test("document_decide: sent as the caller with the expected status, reason and checklist", async () => {
  const c = caller({ data: { id: DOC, status: "verified", before: "pending_review" } });
  const r = await run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }, c.client);
  assertEquals(r, { id: DOC, status: "verified", before: "pending_review" });
  assertEquals(c.calls, [["zella_admin_document_decide",
    { p_document_id: DOC, p_decision: "verify", p_reason: null, p_checks: ALL, p_expected_status: "pending_review" }]]);
  const d = caller({ data: { id: DOC, status: "rejected" } });
  await run("document_decide", { documentId: DOC, decision: "reject", expectedStatus: "verified", reason: "  The ID has expired  ", checks: { current: false } }, d.client);
  assertEquals(d.calls[0][1], { p_document_id: DOC, p_decision: "reject", p_reason: "The ID has expired", p_checks: { current: false }, p_expected_status: "verified" });
});

Deno.test("document_decide: malformed input is refused before the database is asked", async () => {
  const base = { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL };
  for (const bad of [
    { documentId: "nope" }, { decision: "approve" }, { decision: "" }, { expectedStatus: "replaced" }, { expectedStatus: undefined },
    { reason: "x".repeat(501) }, { reason: 42 }, { checks: "all" }, { checks: [true] }, { checks: { ...ALL, looks_fine: true } },
    { checks: { name_matches: "true", current: true, readable: true } },
  ]) {
    const c = caller({ data: {} });
    await assertRejects(() => run("document_decide", { ...base, ...bad }, c.client), InputError);
    assertEquals(c.calls, [], JSON.stringify(bad));
  }
});

Deno.test("document_decide: the database's rules stay in the database (missing checks and short reasons go to it)", async () => {
  // the edge doesn't decide what is complete or long enough (ARC-3): these reach the database, which refuses them
  for (const [fields, code] of [
    [{ decision: "verify", checks: { name_matches: true } }, "CHECKS_INCOMPLETE"],
    [{ decision: "reject", reason: "short" }, "REASON_REQUIRED"],
  ] as [Record<string, unknown>, string][]) {
    const c = caller({ error: { message: code } });
    const err = await assertRejects(() => run("document_decide", { documentId: DOC, expectedStatus: "pending_review", ...fields }, c.client), InputError);
    assertEquals(c.calls.length, 1);
    assertEquals((err as InputError & { code?: string }).code, code);
  }
});

Deno.test("document_decide: every database code becomes words, a status and the same code; anything else is not hidden", async () => {
  for (const [code, [words, status]] of Object.entries(DOCUMENT_ERRORS) as [string, [string, number]][]) {
    const c = caller({ error: { message: code, code: "P0001" } });
    const err = await assertRejects(() => run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }, c.client), InputError);
    assertEquals([err.message, (err as InputError).status, (err as InputError & { code?: string }).code], [words, status, code]);
  }
  assertEquals(DOCUMENT_ERRORS.STALE[1], 409);
  const c = caller({ error: Object.assign(new Error("connection reset"), { code: "08006" }) });
  await assertRejects(() => run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }, c.client), Error, "connection reset");
  const missing = caller({ error: { code: "PGRST202", message: "Could not find the function" } });
  const e = await assertRejects(() => run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }, missing.client), InputError);
  assertEquals((e as InputError).status, 503);
});

Deno.test("documents_page and document_decide never run without the caller's own session", async () => {
  await assertRejects(() => run("documents_page", {}), InputError);
  await assertRejects(() => run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }), InputError);
});

Deno.test("neither action writes an edge audit row: the database writes the decision's own, in its transaction", () => {
  const { audited } = platformHandlers(serverKey, {}, kit, "user", "zella_owner");
  assertEquals(audited.documents_page, undefined);
  assertEquals(audited.document_decide, undefined);
});

Deno.test("document_decide: the second person refusals have words, and a first approval's answer is passed through", async () => {
  assertEquals(DOCUMENT_ERRORS.SECOND_PERSON_REQUIRED?.[1], 409);
  assertEquals(DOCUMENT_ERRORS.SECOND_REVIEWER_REQUIRED?.[1], 409);
  const c = caller({ data: { id: DOC, status: "pending_review", before: "pending_review", awaiting_second_review: true } });
  const r = await run("document_decide", { documentId: DOC, decision: "verify", expectedStatus: "pending_review", checks: ALL }, c.client);
  assertEquals((r as { awaiting_second_review?: boolean }).awaiting_second_review, true);
});
