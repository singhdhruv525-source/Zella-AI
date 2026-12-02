// The discount edge actions (platform.ts business_pricing_page, effective_plan_price, discount_policy,
// discount_policy_save, discount_decide; sql/zella_plan_discount_rule.sql and sql/zella_plans_offers_reads.sql): input
// checked before the database is asked, the caller's own session (never the server key), the database's codes in words
// with the code kept, and a write that never pretends to have worked. Fake values only; nothing calls Stripe.
import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { DISCOUNT_NOTE_MAX, PLATFORM_PERMISSIONS, PRICING_ERRORS, platformHandlers, type PlatformKit } from "./platform.ts";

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
const APPR = "3e000000-0000-0000-0000-00000000a001";
const serverKey = new Proxy({}, { get: () => { throw new Error("the server key client was used"); } }) as unknown as SupabaseClient;
function caller(answer: { data?: unknown; error?: { message?: string; code?: string } | null }) {
  const calls: [string, unknown][] = [];
  const client = { rpc: async (name: string, args: unknown) => { calls.push([name, args]); return { data: answer.data ?? null, error: answer.error ?? null }; } } as unknown as SupabaseClient;
  return { client, calls };
}
const run = (action: string, fields: Record<string, unknown>, c?: SupabaseClient) =>
  platformHandlers(serverKey, fields, kit, "user", "billing_admin", c).handlers[action]();

Deno.test("permissions: every discount action needs billing.view at the edge; the database decides who is the owner", () => {
  for (const a of ["business_pricing_page", "effective_plan_price", "discount_policy", "discount_policy_save", "discount_decide"]) {
    assertEquals(PLATFORM_PERMISSIONS[a], "billing.view", a);
  }
});

Deno.test("business_pricing_page: filters, search and page go to the database as the caller", async () => {
  let c = caller({ data: { total: 0, rows: [] } });
  assertEquals(await run("business_pricing_page", { show: "differs", search: " alpha ", page: 2, size: 50 }, c.client), { available: true, total: 0, rows: [] });
  assertEquals(c.calls, [["zella_admin_business_pricing_page", { p: { show: "differs", search: "alpha", page: 2, size: 50 } }]]);
  c = caller({ data: { rows: [] } });
  await run("business_pricing_page", {}, c.client);
  assertEquals(c.calls, [["zella_admin_business_pricing_page", { p: { show: "all", page: 0, size: 25 } }]]);
  c = caller({});
  await assertRejects(() => run("business_pricing_page", { show: "everything" }, c.client), InputError);
  await assertRejects(() => run("business_pricing_page", { search: "x".repeat(81) }, c.client), InputError);
  assertEquals(c.calls, []);
  assertEquals(await run("business_pricing_page", {}, caller({ error: { code: "PGRST202", message: "not found" } }).client), { available: false });
});

Deno.test("effective_plan_price and discount_policy are reads as the caller", async () => {
  let c = caller({ data: { amount_minor: 21510 } });
  assertEquals(await run("effective_plan_price", { businessId: BIZ }, c.client), { available: true, amount_minor: 21510 });
  assertEquals(c.calls, [["zella_admin_effective_plan_price", { p_business_id: BIZ }]]);
  await assertRejects(() => run("effective_plan_price", { businessId: "nope" }, caller({}).client), InputError);
  c = caller({ data: { approval_above_bp: 1000 } });
  assertEquals(await run("discount_policy", {}, c.client), { available: true, approval_above_bp: 1000 });
  assertEquals(c.calls, [["zella_admin_discount_policy", {}]]);
});

Deno.test("discount_policy_save: only the three rules, typed, are sent", async () => {
  const c = caller({ data: { result: "saved" } });
  assertEquals(await run("discount_policy_save", { offerWithSetupDiscount: false, setupCountsOnePerYear: true, approvalAboveBp: 1000, extra: 1 }, c.client), { result: "saved" });
  assertEquals(c.calls, [["zella_admin_discount_policy_save", { p: { offer_with_setup_discount: false, setup_counts_one_per_year: true, approval_above_bp: 1000 } }]]);
  const e = caller({ data: { result: "saved" } });
  await run("discount_policy_save", { approvalExpireDays: 14, adminDailyDiscountLimit: 10, yearlyOfferRule: "refuse", offerApprovalAtOffer: true, foreverOffersAllowed: false }, e.client);
  assertEquals(e.calls, [["zella_admin_discount_policy_save", { p: { offer_approval_at_offer: true, forever_offers_allowed: false, approval_expire_days: 14,
    admin_daily_discount_limit: 10, yearly_offer_rule: "refuse" } }]]);
  for (const fields of [{}, { offerWithSetupDiscount: "no" }, { approvalAboveBp: 10001 }, { approvalAboveBp: 12.5 }, { approvalAboveBp: -1 },
                        { approvalExpireDays: 0 }, { approvalExpireDays: 91 }, { adminDailyDiscountLimit: 1001 }, { yearlyOfferRule: "stack" }]) {
    const d = caller({});
    await assertRejects(() => run("discount_policy_save", fields, d.client), InputError);
    assertEquals(d.calls, []);
  }
});

Deno.test("discount_decide: approve or decline with a short note; the owner check is the database's", async () => {
  let c = caller({ data: { status: "approved" } });
  assertEquals(await run("discount_decide", { approvalId: APPR, decision: "approve", note: "  Agreed deal  " }, c.client), { status: "approved" });
  assertEquals(c.calls, [["zella_admin_discount_decide", { p_id: APPR, p_decision: "approve", p_note: "Agreed deal" }]]);
  c = caller({ data: { status: "declined" } });
  await run("discount_decide", { approvalId: APPR, decision: "decline" }, c.client);
  assertEquals(c.calls, [["zella_admin_discount_decide", { p_id: APPR, p_decision: "decline", p_note: null }]]);
  for (const fields of [{ approvalId: APPR }, { approvalId: APPR, decision: "maybe" }, { approvalId: "x", decision: "approve" },
                        { approvalId: APPR, decision: "approve", note: "x".repeat(DISCOUNT_NOTE_MAX + 1) }, { approvalId: APPR, decision: "approve", note: 5 }]) {
    const d = caller({});
    await assertRejects(() => run("discount_decide", fields, d.client), InputError);
    assertEquals(d.calls, []);
  }
});

Deno.test("refusals come back in words with their code, and a write is never 'not available'", async () => {
  for (const code of ["OWNER_ONLY", "MFA_REQUIRED", "NOT_PENDING", "DISCOUNT_LOCKED", "OFFER_HELD", "ONE_PER_YEAR", "DAILY_LIMIT_REACHED"]) {
    const err = await assertRejects(() => run("discount_decide", { approvalId: APPR, decision: "approve" }, caller({ error: { message: code } }).client), InputError);
    assertEquals([(err as InputError).message, (err as InputError).status, (err as unknown as { code: string }).code], [PRICING_ERRORS[code][0], PRICING_ERRORS[code][1], code]);
  }
  const err = await assertRejects(() => run("discount_policy_save", { approvalAboveBp: 1000 }, caller({ error: { code: "PGRST202" } }).client), InputError);
  assertEquals([(err as InputError).status, (err as unknown as { code: string }).code], [503, "NOT_INSTALLED"]);
  // the setup discount's new refusals reach plan_discount_save too
  const e2 = await assertRejects(() => run("plan_discount_save", { businessId: BIZ, discountBp: 1000, idempotencyKey: "disc-key-0001" },
    caller({ error: { message: "DISCOUNT_LOCKED" } }).client), InputError);
  assertEquals((e2 as unknown as { code: string }).code, "DISCOUNT_LOCKED");
});
