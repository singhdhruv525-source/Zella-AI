import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { onboardingHandlers, type OnboardingKit } from "./onboarding.ts";
const B = "11111111-2222-3333-4444-555555555555";
class InputError extends Error {}
const kit = {
  text: (v: unknown) => typeof v === "string" ? v : "", bool: (v: unknown, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v: unknown) => v && typeof v === "object" ? v : {}, requireId: () => B,
  getBusiness: async () => ({}), getReceptionist: async () => ({ agent: { id: "a" }, config: null }), InputError,
} as unknown as OnboardingKit;
Deno.test("invalid operations and team cannot write", async () => {
  const admin = { from: () => { throw new Error("unexpected write"); }, rpc: () => { throw new Error("unexpected RPC"); } } as unknown as SupabaseClient;
  for (const value of [undefined, null, [], "bad"]) {
    const { handlers } = onboardingHandlers(admin, { operations: value }, "u", kit);
    await assertRejects(handlers.setup_save_operations, InputError);
  }
  for (const value of [undefined, null, {}, Array(51).fill({})]) {
    const { handlers } = onboardingHandlers(admin, { team: value }, "u", kit);
    await assertRejects(handlers.setup_save_team, InputError);
  }
});
const noSavedHours = () => ({ eq: async () => ({ data: [], error: null }) });

Deno.test("hours use the atomic RPC and stop on its failure", async () => {
  let called = false;
  const admin = {
    rpc: async (fn: string, args: unknown) => { called = true; assertEquals(fn, "zella_replace_business_hours"); assertEquals(args, { p_business_id: B, p_hours: [] }); return { error: new Error("insert failed") }; },
    from: () => ({ select: noSavedHours }),
  } as unknown as SupabaseClient;
  await assertRejects(onboardingHandlers(admin, { operations: {} }, "u", kit).handlers.setup_save_operations, Error, "insert failed");
  assertEquals(called, true);
});
Deno.test("document confirmation rejects missing and mismatched storage metadata before writes", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  for (const metadata of [undefined, { size: 1, mimetype: "application/pdf" }, { size: 2, mimetype: "text/html" }, { size: "2", mimetype: "application/pdf" }]) {
    const admin = { storage: { from: () => ({ list: async () => ({ data: [{ name, metadata }], error: null }) }) }, from: () => { throw new Error("unexpected write"); } } as unknown as SupabaseClient;
    const fields = { kind: "owner_identity", mimeType: "application/pdf", size: 2, path: `${B}/owner_identity/${name}` };
    await assertRejects(onboardingHandlers(admin, fields, "u", kit).handlers.setup_document_confirm, InputError, "metadata");
  }
});
Deno.test("missing hours RPC falls back to delete then insert", async () => {
  const writes: unknown[] = [];
  const admin = {
    rpc: async () => ({ error: { code: "PGRST202" } }),
    from: (table: string) => ({
      select: noSavedHours,
      delete: () => ({ eq: async (key: string, id: string) => { writes.push(["delete", table, key, id]); return { error: null }; } }),
      insert: async (rows: unknown) => { writes.push(["insert", table, rows]); return { error: null }; },
      update: () => ({ eq: async () => ({ error: null }) }),
    }),
  } as unknown as SupabaseClient;
  const completeKit = { ...kit, mergeSetupData: async () => {}, advance: async () => {} };
  const result = await onboardingHandlers(admin, { operations: { hours: { mon: { open: "09:00", close: "17:00" } } } }, "u", completeKit).handlers.setup_save_operations();
  assertEquals(writes.slice(0, 2), [
    ["delete", "business_hours", "business_id", B],
    ["insert", "business_hours", [{ weekday: 1, opens: "09:00", closes: "17:00", business_id: B }]],
  ]);
  assertEquals((result as { hours: number }).hours, 1);
});
Deno.test("saving services leaves split hours and the receptionist's existing hours untouched", async () => {
  const previousHours = { mon: { closed: false, open: "09:00", close: "12:00" } };
  let savedKnowledge: unknown;
  const admin = {
    rpc: () => { throw new Error("split hours must not be replaced"); },
    from: (table: string) => {
      if (table === "business_hours") {
        return { select: () => ({ eq: async () => ({ data: [{ weekday: 1 }, { weekday: 1 }], error: null }) }) };
      }
      if (table === "ai_agent_configs") {
        return { update: (values: { knowledge_base: unknown }) => {
          savedKnowledge = values.knowledge_base;
          return { eq: async () => ({ error: null }) };
        } };
      }
      assertEquals(table, "businesses");
      return { update: () => ({ eq: async () => ({ error: null }) }) };
    },
  } as unknown as SupabaseClient;
  const completeKit = {
    ...kit,
    getReceptionist: async () => ({ agent: { id: "a" }, config: { id: "c", knowledge_base: { hours: previousHours } } }),
    mergeSetupData: async () => {}, advance: async () => {},
  };
  const result = await onboardingHandlers(admin, { operations: {
    hours: { mon: { open: "09:00", close: "17:00" } },
    services: [{ name: "Consultation" }],
  } }, "u", completeKit).handlers.setup_save_operations();
  assertEquals(result, { businessId: B, hours: 2, services: 1, details: 0 });
  const knowledge = savedKnowledge as { hours: unknown; services: { name: string }[] };
  assertEquals(knowledge.hours, previousHours);
  assertEquals(knowledge.services.map((service) => service.name), ["Consultation"]);
});

Deno.test("document confirmation accepts matching storage metadata", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  const path = `${B}/owner_identity/${name}`;
  const document = { id: "doc", status: "pending_review" };
  let inserted: unknown;
  let replaced = false;
  const order: string[] = [];
  const admin = {
    storage: { from: (bucket: string) => {
      assertEquals(bucket, "business-documents");
      return { list: async (folder: string) => {
        assertEquals(folder, `${B}/owner_identity`);
        return { data: [{ name, metadata: { size: 2, mimetype: "application/pdf" } }], error: null };
      } };
    } },
    from: (table: string) => {
      assertEquals(table, "business_verification_documents");
      return {
        update: () => ({ eq: () => ({ eq: () => ({ neq: () => ({ neq: async (col: string, id: string) => { order.push("replace"); replaced = col === "id" && id === "doc"; return { error: null }; } }) }) }) }),
        insert: (row: unknown) => { order.push("insert"); inserted = row; return { select: () => ({ single: async () => ({ data: document, error: null }) }) }; },
      };
    },
  } as unknown as SupabaseClient;
  const result = await onboardingHandlers(admin, { kind: "owner_identity", fileName: name, mimeType: "application/pdf", size: 2, path }, "u", kit).handlers.setup_document_confirm();
  assertEquals(replaced, true, "the older ones are replaced, never the new row");
  assertEquals(order, ["insert", "replace"], "the new row goes in first");
  assertEquals(inserted, { business_id: B, kind: "owner_identity", file_path: path, file_name: name, mime_type: "application/pdf", size_bytes: 2, uploaded_by: "u" });
  assertEquals(result, { businessId: B, document });
});

Deno.test("document confirmation refused by the cleanup (FILE_REMOVED) keeps the earlier document", async () => {
  const name = "11111111-2222-3333-4444-555555555555.pdf";
  const path = `${B}/owner_identity/${name}`;
  let replacedAny = false;
  const admin = {
    storage: { from: () => ({ list: async () => ({ data: [{ name, metadata: { size: 2, mimetype: "application/pdf" } }], error: null }) }) },
    from: () => ({
      update: () => { replacedAny = true; return { eq: () => ({ eq: () => ({ neq: () => ({ neq: async () => ({ error: null }) }) }) }) }; },
      insert: () => ({ select: () => ({ single: async () => ({ data: null, error: { message: "FILE_REMOVED: this upload was removed as never confirmed" } }) }) }),
    }),
  } as unknown as SupabaseClient;
  await assertRejects(() => onboardingHandlers(admin, { kind: "owner_identity", fileName: name, mimeType: "application/pdf", size: 2, path }, "u", kit).handlers.setup_document_confirm(), InputError, "Upload the document again");
  assertEquals(replacedAny, false, "nothing marked replaced");
});
