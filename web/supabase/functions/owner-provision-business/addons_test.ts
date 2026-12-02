// The add-on edge actions (platform.ts business_addons_quote, setup_save_addons, business_addons_set): the permissions,
// input checks before the database is asked (codes and quantities only, never a price), the caller's own session for
// the call (never the server key), the database's codes in words with the code and the refused add-on kept, and a
// write that never pretends to have worked. Fake values only; nothing calls Stripe.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { ADDON_ERRORS, ADDONS_MAX_ITEMS, PLATFORM_PERMISSIONS, platformHandlers, type PlatformKit } from "./platform.ts";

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
const BIZ = "3e000000-0000-0000-0000-00000000b002";
const KEY = "addons-key-0001";
const serverKey = new Proxy({}, { get: () => { throw new Error("the server key client was used"); } }) as unknown as SupabaseClient;
function caller(answer: { data?: unknown; error?: { message?: string; code?: string; details?: string | null } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) =>
  platformHandlers(serverKey, fields, kit, "user", "billing_admin", c).handlers[action]();

Deno.test("permissions: the quote needs billing.view, both saves billing.manage", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  assertEquals([PLATFORM_PERMISSIONS.business_addons_quote, PLATFORM_PERMISSIONS.setup_save_addons, PLATFORM_PERMISSIONS.business_addons_set],
    ["billing.view", "billing.manage", "billing.manage"]);
  assertEquals([permissionFor("business_addons_quote"), permissionFor("setup_save_addons"), permissionFor("business_addons_set")],
    ["billing.view", "billing.manage", "billing.manage"]);
});

Deno.test("business_addons_quote: saved add-ons, or a draft, sent as the caller", async () => {
  let c = caller({ data: { source: "saved", totals: { monthly: { after_discount_minor: 30910 } } } });
  assertEquals(await run("business_addons_quote", { businessId: ` ${BIZ} ` }, c.client),
    { available: true, source: "saved", totals: { monthly: { after_discount_minor: 30910 } } });
  assertEquals(c.calls, [["zella_admin_addons_quote", { p_business_id: BIZ }]]);
  c = caller({ data: { source: "draft" } });
  await run("business_addons_quote", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 2 }] }, c.client);
  assertEquals(c.calls, [["zella_admin_addons_quote", { p_business_id: BIZ, p_selection: [{ code: "extra_user", quantity: 2 }] }]]);
});

Deno.test("setup_save_addons: the full list, [] for none, and the key", async () => {
  for (const addons of [[], [{ code: "extra_phone_number", quantity: 2 }, { code: "minutes_100", quantity: 1 }]]) {
    const c = caller({ data: { result: "saved", saved_step: "addons" } });
    assertEquals(await run("setup_save_addons", { businessId: BIZ, addons, idempotencyKey: KEY }, c.client), { result: "saved", saved_step: "addons" });
    assertEquals(c.calls, [["zella_admin_setup_save_addons", { p_business_id: BIZ, p_addons: addons, p_idempotency_key: KEY }]]);
  }
});

Deno.test("business_addons_set: changes (0 stops one) with the reason and the key", async () => {
  const c = caller({ data: { result: "saved", changes: [] } });
  await run("business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: 0 }], reason: "  The owner called  ", idempotencyKey: KEY }, c.client);
  assertEquals(c.calls, [["zella_admin_business_addons_set", { p_business_id: BIZ, p_changes: [{ code: "extra_user", quantity: 0 }], p_reason: "The owner called", p_idempotency_key: KEY }]]);
});

Deno.test("AD2: numbers go with extra phone numbers only, to the database as given", async () => {
  const c = caller({ data: { result: "saved" } });
  const addons = [{ code: "extra_phone_number", quantity: 2, numbers: ["+15555550101", "+15555550102"] }, { code: "extra_user", quantity: 1 }];
  await run("setup_save_addons", { businessId: BIZ, addons, idempotencyKey: KEY }, c.client);
  assertEquals(c.calls, [["zella_admin_setup_save_addons", { p_business_id: BIZ, p_addons: addons, p_idempotency_key: KEY }]]);
  for (const bad of [
    [{ code: "extra_user", quantity: 1, numbers: ["+15555550101"] }],
    [{ code: "extra_phone_number", quantity: 1, numbers: "+15555550101" }],
    [{ code: "extra_phone_number", quantity: 1, numbers: ["+15555550101", "+15555550101"] }],
    [{ code: "extra_phone_number", quantity: 1, numbers: [15555550101] }],
    [{ code: "extra_phone_number", quantity: 1, numbers: Array.from({ length: 11 }, (_, i) => `+1555555010${i}`) }],
  ]) {
    const c2 = caller({});
    await assertRejects(() => run("setup_save_addons", { businessId: BIZ, addons: bad, idempotencyKey: KEY }, c2.client), InputError);
    assertEquals(c2.calls, [], JSON.stringify(bad));
  }
});

Deno.test("bad input is refused before the database is asked: never a price, never a fraction", async () => {
  const many = Array.from({ length: ADDONS_MAX_ITEMS + 1 }, (_, i) => ({ code: `addon_${i}`, quantity: 1 }));
  const cases: [string, Record<string, unknown>][] = [
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 1, price_cents: 100 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 1.5 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: "1" }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 0 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 1001 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "Extra User", quantity: 1 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 1 }, { code: "extra_user", quantity: 2 }], idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: many, idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: { code: "extra_user", quantity: 1 }, idempotencyKey: KEY }],
    ["setup_save_addons", { businessId: BIZ, addons: [] }],
    ["setup_save_addons", { businessId: BIZ, addons: [], idempotencyKey: "short" }],
    ["setup_save_addons", { businessId: "nope", addons: [], idempotencyKey: KEY }],
    ["business_addons_set", { businessId: BIZ, changes: [], reason: "The owner called", idempotencyKey: KEY }],
    ["business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: -1 }], reason: "The owner called", idempotencyKey: KEY }],
    ["business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: 1 }], reason: "no", idempotencyKey: KEY }],
    ["business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: 1 }], idempotencyKey: KEY }],
    ["business_addons_quote", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 0 }] }],
  ];
  for (const [action, fields] of cases) {
    const c = caller({});
    await assertRejects(() => run(action, fields, c.client), InputError);
    assertEquals(c.calls, [], `${action} ${JSON.stringify(fields).slice(0, 120)}`);
  }
  const err = await assertRejects(() => run("business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: 1 }], reason: "no", idempotencyKey: KEY }, caller({}).client)) as InputError & { code: string };
  assertEquals(err.code, "REASON_REQUIRED");
});

Deno.test("the database's refusals come back in words with their code and the refused add-on", async () => {
  for (const code of ["NUMBERS_REQUIRED", "TELEPHONY_MANAGE_REQUIRED", "PACK_NOT_AVAILABLE_YET", "INVALID_NUMBER", "ALREADY_OURS", "ORDER_OPEN"]) {
    assertEquals(code in ADDON_ERRORS, true, code);
  }
  for (const code of Object.keys(ADDON_ERRORS)) {
    const err = await assertRejects(() => run("setup_save_addons", { businessId: BIZ, addons: [{ code: "extra_user", quantity: 4 }], idempotencyKey: KEY },
      caller({ error: { message: code, code: "P0001", details: "extra_user" } }).client)) as InputError & { code: string; addon?: string };
    assertEquals([err.message, err.status, err.code, err.addon], [ADDON_ERRORS[code][0], ADDON_ERRORS[code][1], code, "extra_user"]);
  }
  const err = await assertRejects(() => run("business_addons_quote", { businessId: BIZ },
    caller({ error: { message: "PACK_LIMIT", code: "P0001", details: "minute_packs_per_month_max" } }).client)) as InputError & { code: string; addon?: string };
  assertEquals([err.code, err.addon], ["PACK_LIMIT", "minute_packs_per_month_max"]);
  for (const text of Object.values(ADDON_ERRORS).map(([w]) => w)) {
    assertEquals(/\bZella\b(?! Voice)|Zella AI/.test(text), false, text);
  }
});

Deno.test("a database without the functions: the quote says not available, the saves say nothing was saved", async () => {
  const missing = { error: { message: "Could not find the function", code: "PGRST202" } };
  assertEquals(await run("business_addons_quote", { businessId: BIZ }, caller(missing).client), { available: false });
  for (const [action, fields] of [
    ["setup_save_addons", { businessId: BIZ, addons: [], idempotencyKey: KEY }],
    ["business_addons_set", { businessId: BIZ, changes: [{ code: "extra_user", quantity: 1 }], reason: "The owner called", idempotencyKey: KEY }],
  ] as [string, Record<string, unknown>][]) {
    const err = await assertRejects(() => run(action, fields, caller(missing).client)) as InputError & { code: string };
    assertEquals([err.status, err.code], [503, "NOT_INSTALLED"]);
  }
});
