// The price edge actions (platform.ts pricing_catalog, business_plan_pricing, plan_discount_save): input checks before
// the database is asked, the caller's own session for the call (never the server key), the database's codes in words
// with the code kept, and a write that never pretends to have worked. Fake values only; nothing calls Stripe.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DISCOUNT_BP_MAX, PLANS_TIERS, PLATFORM_PERMISSIONS, PRICING_ERRORS, platformHandlers, type PlatformKit } from "./platform.ts";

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
const BIZ = "3e000000-0000-0000-0000-00000000b001";
const serverKey = new Proxy({}, { get: () => { throw new Error("the server key client was used"); } }) as unknown as SupabaseClient;
function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) =>
  platformHandlers(serverKey, fields, kit, "user", "billing_admin", c).handlers[action]();

Deno.test("permissions: reads need billing.view, the discount needs billing.manage", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  assertEquals([PLATFORM_PERMISSIONS.pricing_catalog, PLATFORM_PERMISSIONS.business_plan_pricing, PLATFORM_PERMISSIONS.plan_discount_save],
    ["billing.view", "billing.view", "billing.manage"]);
  assertEquals([permissionFor("pricing_catalog"), permissionFor("business_plan_pricing"), permissionFor("plan_discount_save")],
    ["billing.view", "billing.view", "billing.manage"]);
});

Deno.test("plans_page accepts the price list's tiers and still the old ones (DB-6)", async () => {
  assertEquals([...PLANS_TIERS], ["core", "nova", "apex", "custom", "base", "pro"]);
  for (const tier of PLANS_TIERS) {
    const c = caller({ data: { rows: [] } });
    await run("plans_page", { tier }, c.client);
    assertEquals(c.calls, [["zella_admin_plans_page", { p: { view: "business", plan: "any", tier, page: 0, size: 25 } }]]);
  }
  await assertRejects(() => run("plans_page", { tier: "plan_core" }, caller({}).client), InputError);
});

Deno.test("pricing_catalog and business_plan_pricing are sent as the caller", async () => {
  let c = caller({ data: { catalog_version: "v11", plans: [] } });
  assertEquals(await run("pricing_catalog", { extra: "ignored" }, c.client), { available: true, catalog_version: "v11", plans: [] });
  assertEquals(c.calls, [["zella_admin_pricing_catalog", {}]]);
  c = caller({ data: { plan_fee: { amount_minor: 44910 } } });
  assertEquals(await run("business_plan_pricing", { businessId: ` ${BIZ} ` }, c.client), { available: true, plan_fee: { amount_minor: 44910 } });
  assertEquals(c.calls, [["zella_admin_plan_pricing", { p_business_id: BIZ }]]);
  c = caller({});
  await assertRejects(() => run("business_plan_pricing", { businessId: "not-a-uuid" }, c.client), InputError);
  assertEquals(c.calls, []);
});

Deno.test("plan_discount_save: 0, 10%, 33%, 33.33% and 100% go through as whole basis points", async () => {
  for (const bp of [0, 1000, 3300, 3333, DISCOUNT_BP_MAX]) {
    const c = caller({ data: { result: "saved", percent_bp: bp } });
    assertEquals(await run("plan_discount_save", { businessId: BIZ, discountBp: bp, idempotencyKey: "disc-key-0001" }, c.client), { result: "saved", percent_bp: bp });
    assertEquals(c.calls, [["zella_admin_plan_discount_set", { p_business_id: BIZ, p_percent_bp: bp, p_idempotency_key: "disc-key-0001" }]]);
  }
});

Deno.test("plan_discount_save: bad values are refused before the database is asked", async () => {
  for (const fields of [
    { businessId: BIZ, discountBp: -1, idempotencyKey: "disc-key-0001" },
    { businessId: BIZ, discountBp: 10001, idempotencyKey: "disc-key-0001" },
    { businessId: BIZ, discountBp: 12.5, idempotencyKey: "disc-key-0001" },
    { businessId: BIZ, discountBp: "1000", idempotencyKey: "disc-key-0001" },
    { businessId: BIZ, idempotencyKey: "disc-key-0001" },
    { businessId: BIZ, discountBp: 1000, idempotencyKey: "short" },
    { businessId: BIZ, discountBp: 1000, idempotencyKey: "has spaces in it" },
    { businessId: BIZ, discountBp: 1000 },
    { businessId: "nope", discountBp: 1000, idempotencyKey: "disc-key-0001" },
  ]) {
    const c = caller({});
    await assertRejects(() => run("plan_discount_save", fields, c.client), InputError);
    assertEquals(c.calls, [], JSON.stringify(fields));
  }
});

Deno.test("the database's refusals come back in words with their code", async () => {
  for (const code of Object.keys(PRICING_ERRORS)) {
    const err = await assertRejects(() => run("plan_discount_save", { businessId: BIZ, discountBp: 500, idempotencyKey: "disc-key-0001" },
      caller({ error: { message: `${code}`, code: "P0001" } }).client)) as InputError & { code: string };
    assertEquals([err.message, err.status, err.code], [PRICING_ERRORS[code][0], PRICING_ERRORS[code][1], code]);
  }
  const err = await assertRejects(() => run("pricing_catalog", {}, caller({ error: { message: "MFA_REQUIRED", code: "P0001" } }).client)) as InputError & { code: string };
  assertEquals(err.code, "MFA_REQUIRED");
});

Deno.test("a database without the functions: reads say not available, the write says nothing was saved", async () => {
  const missing = { error: { message: "Could not find the function", code: "PGRST202" } };
  assertEquals(await run("pricing_catalog", {}, caller(missing).client), { available: false });
  assertEquals(await run("business_plan_pricing", { businessId: BIZ }, caller(missing).client), { available: false });
  const err = await assertRejects(() => run("plan_discount_save", { businessId: BIZ, discountBp: 500, idempotencyKey: "disc-key-0001" }, caller(missing).client)) as InputError & { code: string };
  assertEquals([err.status, err.code], [503, "NOT_INSTALLED"]);
});
