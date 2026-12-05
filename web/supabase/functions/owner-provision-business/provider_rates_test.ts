// Provider rates are the owner's and the partner's only (AP10, sql/zella_provider_rates.sql): the edge asks the database
// with the signed in admin as the actor, turns its refusal into words, and writes no audit row of its own (the
// database does). Cost in the usage summary comes from zella_voice_usage, which leaves money out for other admins.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PERMISSIONS, PERMISSION_CATALOG, settingsHandlers } from "./settings.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit = {
  text: (v: unknown, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v: unknown, f = false) => typeof v === "boolean" ? v : f,
  obj: (v: unknown) => v && typeof v === "object" ? v as Record<string, unknown> : {},
  requireId: (v: unknown) => String(v), InputError,
} as never;
function db(answer: (fn: string) => { data?: unknown; error?: { message: string } }) {
  const calls: [string, Record<string, unknown>][] = [];
  const admin = {
    rpc: (fn: string, args: Record<string, unknown>) => { calls.push([fn, args]); const a = answer(fn); return Promise.resolve({ data: a.data ?? null, error: a.error ?? null }); },
    from: () => { const c: Record<string, unknown> = {}; for (const m of ["select", "gte", "lt", "limit", "order", "eq", "insert", "single"]) c[m] = () => c;
      c.then = (r: (v: unknown) => unknown) => r({ data: [], error: null }); return c; },
  } as unknown as SupabaseClient;
  return { admin, calls };
}
const ctx = { userId: "signed-in-admin", role: "billing_admin", platformOwner: false, aal: "aal2", mfa: true };

Deno.test("rates: any admin may ask; the database decides (owner or partner)", () => {
  assertEquals(PERMISSIONS.voice_pricing_list, "businesses.view");
  assertEquals(PERMISSIONS.voice_pricing_add, "businesses.view");
  assertEquals(PERMISSION_CATALOG.some(([p]) => p === "calls.content"), true);
});

Deno.test("rates: the list asks zella_provider_rates as the signed in admin; a refusal reads as words", async () => {
  let d = db(() => ({ data: [{ provider: "vapi" }] }));
  assertEquals(await settingsHandlers(d.admin, {}, ctx, kit).handlers.voice_pricing_list(), { rows: [{ provider: "vapi" }] });
  assertEquals(d.calls, [["zella_provider_rates", { p_actor: "signed-in-admin" }]]);
  d = db(() => ({ error: { message: "APPROVER_REQUIRED" } }));
  const e = await assertRejects(() => settingsHandlers(d.admin, {}, ctx, kit).handlers.voice_pricing_list() as Promise<unknown>, InputError) as InputError;
  assertEquals(e.status, 403);
});

Deno.test("rates: adding goes through the database, which audits; the edge writes no audit row", async () => {
  const d = db(() => ({ data: { id: "r1", provider: "vapi" } }));
  const h = settingsHandlers(d.admin, { provider: "vapi", unitCost: 0.05, incrementSeconds: 60, currency: "USD" }, ctx, kit);
  assertEquals(await h.handlers.voice_pricing_add(), { row: { id: "r1", provider: "vapi" } });
  assertEquals(d.calls[0][0], "zella_provider_rate_add");
  assertEquals(d.calls[0][1].p_actor, "signed-in-admin");
  assertEquals("voice_pricing_add" in h.audited, false);
});

Deno.test("usage: cost comes from zella_voice_usage, asked as the signed in admin", async () => {
  const d = db(() => ({ data: { minutes: 2, can_see_cost: false } }));
  const r = await settingsHandlers(d.admin, {}, ctx, kit).handlers.usage_summary() as Record<string, unknown>;
  assertEquals(r.voice, { minutes: 2, can_see_cost: false });
  assertEquals(d.calls[0][0], "zella_voice_usage");
  assertEquals(d.calls[0][1].p_actor, "signed-in-admin");
});
