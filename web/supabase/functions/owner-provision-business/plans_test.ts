// The Plans and offers page's edge actions (platform.ts plans_page and offers_page): input checks before the database
// is asked, the caller's own session for the call (never the server key), and the database's codes in words with the
// code kept. No Stripe, no real prices: every value here is fake.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PLANS_ERRORS, PLATFORM_PERMISSIONS, platformHandlers, type PlatformKit } from "./platform.ts";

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

const serverKey = new Proxy({}, { get: () => { throw new Error("the server key client was used"); } }) as unknown as SupabaseClient;
function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) =>
  platformHandlers(serverKey, fields, kit, "user", "zella_owner", c).handlers[action]();

Deno.test("both actions need billing.view", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { permissionFor } = await import("./index.ts");
  assertEquals(PLATFORM_PERMISSIONS.plans_page, "billing.view");
  assertEquals(PLATFORM_PERMISSIONS.offers_page, "billing.view");
  assertEquals(permissionFor("plans_page"), "billing.view");
  assertEquals(permissionFor("offers_page"), "billing.view");
  // the older reads stay for web apps that still use them (DB-6)
  assertEquals(permissionFor("business_plans_list"), "billing.view");
});

Deno.test("plans_page: the request is checked, then sent as the caller with exactly the cleaned fields", async () => {
  for (const [fields, p] of [
    [{}, { view: "business", plan: "any", page: 0, size: 25 }],
    [{ view: "shared", page: 2, size: 50, search: "  starter " }, { view: "shared", plan: "any", page: 2, size: 50, search: "starter" }],
    [{ plan: "none", tier: "pro", subscription: "past_due", page: "3", size: "100" }, { view: "business", plan: "none", tier: "pro", subscription: "past_due", page: 3, size: 100 }],
    [{ subscription: "none", page: -1, size: 7, extra: "ignored" }, { view: "business", plan: "any", subscription: "none", page: 0, size: 25 }],
    [{ page: 2.9, search: "" }, { view: "business", plan: "any", page: 2, size: 25 }],
  ] as [Record<string, unknown>, Record<string, unknown>][]) {
    const c = caller({ data: { rows: [], totals: {} } });
    assertEquals(await run("plans_page", fields, c.client), { available: true, rows: [], totals: {} });
    assertEquals(c.calls, [["zella_admin_plans_page", { p }]]);
  }
});

Deno.test("plans_page: unknown filters and long searches are refused before the database is asked", async () => {
  for (const fields of [{ view: "all" }, { plan: "maybe" }, { tier: "gold" }, { subscription: "happy" }, { search: "x".repeat(81) }, { search: 5 }]) {
    const c = caller({ data: {} });
    await assertRejects(() => run("plans_page", fields, c.client), InputError);
    assertEquals(c.calls, []);
  }
});

Deno.test("offers_page: the request is checked, then sent as the caller", async () => {
  for (const [fields, p] of [
    [{}, { status: "all", page: 0, size: 25 }],
    [{ status: "active", type: "promo_code", search: " spring ", page: 1, size: 100 }, { status: "active", type: "promo_code", search: "spring", page: 1, size: 100 }],
  ] as [Record<string, unknown>, Record<string, unknown>][]) {
    const c = caller({ data: { rows: [] } });
    assertEquals(await run("offers_page", fields, c.client), { available: true, rows: [] });
    assertEquals(c.calls, [["zella_admin_offers_page", { p }]]);
  }
  for (const fields of [{ status: "live" }, { type: "bogus" }, { search: "y".repeat(81) }]) {
    const c = caller({ data: {} });
    await assertRejects(() => run("offers_page", fields, c.client), InputError);
    assertEquals(c.calls, []);
  }
});

Deno.test("a database without the functions says so, so the screen can use the older reads", async () => {
  const missing = caller({ error: { code: "PGRST202", message: "Could not find the function" } });
  assertEquals(await run("plans_page", {}, missing.client), { available: false });
  assertEquals(await run("offers_page", {}, missing.client), { available: false });
});

Deno.test("the database's refusals come back in words, with the code and the HTTP status", async () => {
  for (const code of ["NOT_ALLOWED", "MFA_REQUIRED", "INVALID_INPUT"]) {
    for (const action of ["plans_page", "offers_page"]) {
      const c = caller({ error: { message: code, code: "P0001" } });
      const e = await assertRejects(() => run(action, {}, c.client), InputError) as InputError & { code?: string };
      assertEquals([e.message, e.status, e.code], [PLANS_ERRORS[code][0], PLANS_ERRORS[code][1], code]);
    }
  }
  assertEquals(PLANS_ERRORS.NOT_ALLOWED[0].includes("billing.view"), true);
});

Deno.test("neither runs without the caller's own session, and neither writes an edge audit row (they only read)", async () => {
  await assertRejects(() => run("plans_page", {}), InputError);
  await assertRejects(() => run("offers_page", {}), InputError);
  const { audited } = platformHandlers(serverKey, {}, kit, "user", "zella_owner");
  assertEquals(audited.plans_page, undefined);
  assertEquals(audited.offers_page, undefined);
});
