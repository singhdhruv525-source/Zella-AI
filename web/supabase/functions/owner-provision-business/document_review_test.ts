// I8: the setup wizard's document_review (onboarding.ts) decides through the same guarded database function as the
// Verification desk (zella_admin_document_decide, sql/zella_admin_documents.sql): the status the caller saw, the
// checklist, the database's own refusals and audit row. Older web apps keep the same request and answer (DB-6).
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { onboardingHandlers, type OnboardingKit } from "./onboarding.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v: unknown, label = "business") => {
    const id = typeof v === "string" ? v.trim() : "";
    if (!UUID_RE.test(id)) throw new InputError(`A valid ${label} is required`);
    return id;
  },
  InputError,
} as unknown as OnboardingKit;

const DOC = "3e000000-0000-0000-0000-00000000d0c1";
const BIZ = "3e000000-0000-0000-0000-00000000b001";
const ALL = { name_matches: true, current: true, readable: true };
const ROW = {
  id: DOC, business_id: BIZ, kind: "owner_identity", file_path: `${BIZ}/owner_identity/x.pdf`, status: "pending_review",
  file_name: "id.pdf", mime_type: "application/pdf", size_bytes: 2048, review_note: null, created_at: "2026-11-30T10:00:00Z", reviewed_at: null,
};

// The server-key client: reads the document; any write through it is recorded so a test can refuse it.
function serverKey(row: Record<string, unknown> | null = ROW, updated: Record<string, unknown> | null = null) {
  const writes: unknown[] = [];
  const client = {
    from: (table: string) => {
      assertEquals(table, "business_verification_documents");
      return {
        select: () => ({ eq: () => ({ maybeSingle: async () => ({ data: row, error: null }) }) }),
        update: (values: Record<string, unknown>) => {
          const filters: [string, unknown][] = [];
          const chain = {
            eq: (col: string, v: unknown) => { filters.push([col, v]); return chain; },
            select: () => ({ maybeSingle: async () => { writes.push({ values, filters }); return { data: updated, error: null }; } }),
          };
          return chain;
        },
      };
    },
  } as unknown as SupabaseClient;
  return { client, writes };
}
function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const review = (admin: SupabaseClient, fields: Record<string, unknown>, c?: SupabaseClient) =>
  onboardingHandlers(admin, fields, "u", kit, c);
const decided = (status: string, before: string, note: string | null = null, checks: unknown = ALL) =>
  ({ id: DOC, business_id: BIZ, kind: "owner_identity", status, before, review_note: note, review_checks: checks, reviewed_at: "2026-12-01T09:00:00Z" });

Deno.test("document_review: decides through zella_admin_document_decide as the caller, with the status the caller saw", async () => {
  const s = serverKey();
  const c = caller({ data: decided("verified", "pending_review") });
  const { handlers, audited } = review(s.client, { documentId: DOC, status: "verified", note: "", expectedStatus: "pending_review", checks: ALL }, c.client);
  const result = await handlers.document_review() as Record<string, unknown>;
  assertEquals(c.calls, [["zella_admin_document_decide",
    { p_document_id: DOC, p_decision: "verify", p_reason: null, p_checks: ALL, p_expected_status: "pending_review" }]]);
  assertEquals(s.writes, [], "nothing is written with the server key");
  // the same answer shape as before: businessId, before and the whole document row the wizard shows
  assertEquals(result.businessId, BIZ);
  assertEquals(result.before, "pending_review");
  assertEquals(result.document, {
    id: DOC, kind: "owner_identity", file_name: "id.pdf", mime_type: "application/pdf", size_bytes: 2048, status: "verified",
    review_note: null, review_checks: ALL, created_at: "2026-11-30T10:00:00Z", reviewed_at: "2026-12-01T09:00:00Z",
  });
  assert(!JSON.stringify(result).includes("owner_identity/x.pdf"), "no file path in the answer");
  // the database wrote the audit row in the same transaction: the edge writes none
  assertEquals(audited.document_review(result as Record<string, unknown>), null);
});

Deno.test("document_review: a reject sends the trimmed note as the reason", async () => {
  const c = caller({ data: decided("rejected", "pending_review", "The name does not match", {}) });
  const fields = { documentId: DOC, status: "rejected", note: "  The name does not match  ", expectedStatus: "pending_review" };
  await review(serverKey().client, fields, c.client).handlers.document_review();
  assertEquals(c.calls[0][1], { p_document_id: DOC, p_decision: "reject", p_reason: "The name does not match", p_checks: {}, p_expected_status: "pending_review" });
});

Deno.test("document_review: an older web app without expectedStatus sends the status read just now", async () => {
  const c = caller({ data: decided("verified", "rejected") });
  await review(serverKey({ ...ROW, status: "rejected" }).client, { documentId: DOC, status: "verified", note: "", checks: ALL }, c.client).handlers.document_review();
  assertEquals((c.calls[0][1] as Record<string, unknown>).p_expected_status, "rejected");
});

Deno.test("document_review: a verify without a checklist is refused by the database, CHECKS_INCOMPLETE, code kept", async () => {
  // exactly what the wizard's owner step sends today: no checks
  const c = caller({ error: { message: "CHECKS_INCOMPLETE", code: "P0001" } });
  const s = serverKey();
  const err = await assertRejects(() => review(s.client, { documentId: DOC, status: "verified", note: "" }, c.client).handlers.document_review(), InputError);
  assertEquals((err as unknown as { code: string }).code, "CHECKS_INCOMPLETE");
  assertEquals((err as InputError).status, 400);
  assertEquals((c.calls[0][1] as Record<string, unknown>).p_checks, {}, "no checklist is sent as none, never as passed");
  assertEquals(s.writes, []);
});

Deno.test("document_review: the database's other refusals keep their codes", async () => {
  for (const [code, status] of [["STALE", 409], ["REPLACED", 409], ["REASON_REQUIRED", 400], ["NO_CHANGE", 409], ["MFA_REQUIRED", 403], ["NOT_ALLOWED", 403]] as const) {
    const c = caller({ error: { message: `${code}`, code: "P0001" } });
    const err = await assertRejects(() => review(serverKey().client, { documentId: DOC, status: "rejected", note: "Too dark to read it", expectedStatus: "pending_review" }, c.client).handlers.document_review(), InputError);
    assertEquals([(err as unknown as { code: string }).code, (err as InputError).status], [code, status]);
  }
});

Deno.test("document_review: a malformed request is refused before the database is asked", async () => {
  for (const fields of [
    { documentId: DOC, status: "approved" },
    { documentId: "nope", status: "verified" },
    { documentId: DOC, status: "verified", expectedStatus: "replaced" },
    { documentId: DOC, status: "verified", expectedStatus: 3 },
    { documentId: DOC, status: "verified", checks: [true] },
    { documentId: DOC, status: "verified", checks: { name_matches: "yes" } },
    { documentId: DOC, status: "verified", checks: { looks_fine: true } },
    { documentId: DOC, status: "rejected", note: 12 },
    { documentId: DOC, status: "rejected", note: "x".repeat(501) },
  ]) {
    const c = caller({ data: {} });
    const s = serverKey();
    await assertRejects(() => review(s.client, fields, c.client).handlers.document_review(), InputError);
    assertEquals([c.calls, s.writes], [[], []], JSON.stringify(fields));
  }
});

Deno.test("document_review: an older web app's replaced copy is refused, never sent as the status seen", async () => {
  const c = caller({ data: {} });
  const err = await assertRejects(() => review(serverKey({ ...ROW, status: "replaced" }).client, { documentId: DOC, status: "verified", checks: ALL }, c.client).handlers.document_review(), InputError);
  assertEquals((err as unknown as { code: string }).code, "REPLACED");
  assertEquals(c.calls, []);
});

// Without zella_admin_documents.sql (PGRST202) nothing is decided: the edge never writes a decision itself, so the status,
// reviewer, checklist and audit row are only ever written together, in the database function's one transaction (owner
// decision on PR #167). A decision whose audit failed rolled back with it, so the same request is safe to send again.
Deno.test("document_review without the database function: refused as not installed, nothing written", async () => {
  const c = caller({ error: { code: "PGRST202", message: "not found" } });
  for (const fields of [
    { documentId: DOC, status: "verified", expectedStatus: "pending_review", checks: ALL },
    { documentId: DOC, status: "rejected", expectedStatus: "pending_review", note: "The name doesn't match the business" },
    { documentId: DOC, status: "verified", note: "" },
  ]) {
    const s = serverKey(ROW, { ...ROW, status: fields.status });
    const err = await assertRejects(() => review(s.client, fields, c.client).handlers.document_review(), InputError);
    assertEquals((err as unknown as { code: string }).code, "NOT_INSTALLED");
    assertEquals((err as unknown as { status: number }).status, 503);
    assert(/Nothing was changed\./.test(err.message));
    assertEquals(s.writes, [], "the edge never writes a decision");
  }
});

Deno.test("document_review: the edge never writes its own audit row; the database wrote it with the decision", () => {
  const { audited } = review(serverKey().client, {}, caller({}).client);
  for (const r of [
    { businessId: BIZ, before: "pending_review", guarded: true, document: { id: DOC, status: "verified", review_note: null } },
    { businessId: BIZ, before: "pending_review", document: { id: DOC, status: "rejected", review_note: "The name doesn't match" } },
  ]) assertEquals(audited.document_review(r), null);
});

Deno.test("document_review: retrying after a failure sends the same guarded request again", async () => {
  const fields = { documentId: DOC, status: "rejected", expectedStatus: "pending_review", note: "The name doesn't match the business" };
  const failed = caller({ error: { code: "XX000", message: "audit write failed" } });
  await assertRejects(() => review(serverKey().client, fields, failed.client).handlers.document_review());
  const ok = caller({ data: decided("rejected", "pending_review", fields.note, null) });
  const result = await review(serverKey().client, fields, ok.client).handlers.document_review() as Record<string, unknown>;
  assertEquals(failed.calls, ok.calls, "the retry asks the database exactly as the first try did");
  assertEquals((result.document as Record<string, unknown>).status, "rejected");
});

Deno.test("document_review: a document that no longer exists is refused with its stable code (DB-12, #182 thread 4789707140)", async () => {
  const c = caller({});
  const err = await assertRejects(() => review(serverKey(null).client, { documentId: DOC, status: "verified", expectedStatus: "pending_review", checks: ALL }, c.client).handlers.document_review(), InputError);
  assertEquals((err as unknown as { code: string }).code, "NOT_FOUND");
  assertEquals((err as unknown as { status: number }).status, 404);
  assertEquals(c.calls, [], "nothing is asked of the database");
});


Deno.test("document_review: the second person refusals (sql/zella_document_second_person.sql) come back as words, and nothing else is hidden", async () => {
  const { DOCUMENT_ERRORS } = await import("./platform.ts");
  for (const code of ["SECOND_PERSON_REQUIRED", "SECOND_REVIEWER_REQUIRED", "REVIEWER_REQUIRED"]) {
    const c = caller({ error: { message: code, code: "P0001" } });
    const err = await assertRejects(() => review(serverKey().client, { documentId: DOC, status: "verified", note: "", checks: ALL }, c.client).handlers.document_review(), InputError);
    assertEquals([(err as InputError).message, (err as unknown as { code: string }).code], [DOCUMENT_ERRORS[code][0], code]);
  }
  // any other error is passed on as it came, never turned into these words
  const c = caller({ error: { message: "connection reset", code: "08006" } });
  let thrown: unknown = null;
  try { await review(serverKey().client, { documentId: DOC, status: "verified", note: "", checks: ALL }, c.client).handlers.document_review(); } catch (e) { thrown = e; }
  assertEquals((thrown as { message?: string } | null)?.message, "connection reset");
});
