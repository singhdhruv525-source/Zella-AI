// cd web/supabase/functions/owner-provision-business && deno test --no-lock --allow-read automation_plan_test.ts
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { AUTOMATION_PLAN_PERMISSIONS, automationPlanHandlers } from "./automation_plan.ts";
import type { PlatformKit } from "./platform.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const B = "11111111-1111-4111-8111-111111111111";
const kit = { text: (v: unknown) => String(v ?? ""), bool: () => false, obj: () => ({}), requireId: (v: unknown) => String(v), InputError } as unknown as PlatformKit;
const client = (answer: { data?: unknown; error?: { message?: string; code?: string } | null }, calls: unknown[] = []) =>
  ({ rpc: async (fn: string, args: unknown) => { calls.push([fn, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } }) as unknown as SupabaseClient;

Deno.test("the step's plan read asks the database as the signed in admin, needing businesses.view", async () => {
  assertEquals(AUTOMATION_PLAN_PERMISSIONS, { setup_automation_plan: "businesses.view" });
  const calls: unknown[] = [];
  const plan = { plan: { tier: "core" }, packs: [], automations: {}, recordings: {} };
  const out = await automationPlanHandlers(client({ data: plan }, calls), { businessId: B }, kit, "admin-1").handlers.setup_automation_plan();
  assertEquals(out, plan);
  assertEquals(calls, [["zella_setup_automation_plan", { p_actor: "admin-1", p_business_id: B }]]);
});

Deno.test("its refusals are words, and a database without it says so", async () => {
  const run = (error: { message?: string; code?: string }) => automationPlanHandlers(client({ error }), { businessId: B }, kit, "a").handlers.setup_automation_plan();
  await assertRejects(() => run({ message: "NOT_ALLOWED" }), InputError, "Your admin role doesn't allow this.");
  await assertRejects(() => run({ message: "NOT_FOUND" }), InputError, "That business wasn't found.");
  await assertRejects(() => run({ code: "PGRST202", message: "x" }), InputError, "isn't installed");
});
