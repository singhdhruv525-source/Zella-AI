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

Deno.test("controls: report, claims page, codes, plan change preview and support's view go to the database as the caller", async () => {
  assertEquals(PLATFORM_PERMISSIONS.business_billing_view, "businesses.view");
  const OFFER = "3e000000-0000-0000-0000-00000000f001";
  const cases: [string, Record<string, unknown>, string, unknown][] = [
    ["discount_report", {}, "zella_admin_discount_report", {}],
    ["offer_claims_page", { offerId: OFFER, status: "pending", page: 1, size: 50 }, "zella_admin_offer_claims_page", { p: { offer_id: OFFER, status: "pending", page: 1, size: 50 } }],
    ["offer_code_generate", { offerId: OFFER }, "zella_admin_offer_code_generate", { p_offer_id: OFFER }],
    ["offer_code_switch", { offerId: OFFER, enabled: false, note: " Leaked on a forum " }, "zella_admin_offer_code_switch", { p_offer_id: OFFER, p_enabled: false, p_note: "Leaked on a forum" }],
    ["offer_code_switch", { offerId: OFFER, enabled: true }, "zella_admin_offer_code_switch", { p_offer_id: OFFER, p_enabled: true, p_note: null }],
    ["plan_change_preview", { businessId: BIZ, tier: "nova", interval: "yearly" }, "zella_admin_plan_change_preview", { p_business_id: BIZ, p_tier: "nova", p_interval: "yearly" }],
    ["business_billing_view", { businessId: BIZ }, "zella_admin_business_billing_view", { p_business_id: BIZ }],
  ];
  for (const [action, fields, fn, args] of cases) {
    const c = caller({ data: { ok: 1 } });
    await run(action, fields, c.client);
    assertEquals(c.calls, [[fn, args]], action);
  }
  for (const [action, fields] of [["offer_claims_page", { offerId: "x" }], ["offer_claims_page", { offerId: OFFER, status: "gone" }],
      ["offer_code_switch", { offerId: OFFER, enabled: false, note: "no" }], ["offer_code_switch", { offerId: OFFER }],
      ["plan_change_preview", { businessId: BIZ, tier: "base", interval: "monthly" }], ["plan_change_preview", { businessId: BIZ, tier: "nova" }]] as const) {
    const d = caller({});
    await assertRejects(() => run(action, fields as Record<string, unknown>, d.client), InputError);
    assertEquals(d.calls, [], action);
  }
});

Deno.test("price list versions: the owner's steps go to the database as the caller; the version is checked first", async () => {
  const cases: [string, Record<string, unknown>, string, unknown][] = [
    ["pricing_review", { version: "v12" }, "zella_admin_pricing_review", { p_version: "v12" }],
    ["pricing_history", {}, "zella_admin_pricing_history", {}],
    ["pricing_draft_create", { note: " Spring " }, "zella_admin_pricing_draft_create", { p_note: "Spring" }],
    ["pricing_draft_save", { version: "v12", plans: { plan_core: { monthly_price_cents: 24900 } } }, "zella_admin_pricing_draft_save",
      { p_version: "v12", p: { plans: { plan_core: { monthly_price_cents: 24900 } } } }],
    ["pricing_draft_discard", { version: "v12" }, "zella_admin_pricing_draft_discard", { p_version: "v12" }],
    ["pricing_publish", { version: "v12", confirm: "v12", reviewHash: "0123456789abcdef0123456789abcdef" }, "zella_admin_pricing_publish",
      { p_version: "v12", p_scope: "new_only", p_scheduled_for: null, p_confirm: "v12", p_review_hash: "0123456789abcdef0123456789abcdef" }],
    ["pricing_publish", { version: "v12", scope: "move_all", scheduledFor: "2027-01-15T09:00:00Z", confirm: "v12", reviewHash: "0123456789abcdef0123456789abcdef" }, "zella_admin_pricing_publish",
      { p_version: "v12", p_scope: "move_all", p_scheduled_for: "2027-01-15T09:00:00.000Z", p_confirm: "v12", p_review_hash: "0123456789abcdef0123456789abcdef" }],
    ["pricing_restore", { version: "v11", confirm: "v11" }, "zella_admin_pricing_restore", { p_version: "v11", p_confirm: "v11" }],
  ];
  for (const [action, fields, fn, args] of cases) {
    const c = caller({ data: { ok: 1 } });
    await run(action, fields, c.client);
    assertEquals(c.calls, [[fn, args]], action);
  }
  for (const [action, fields] of [["pricing_review", { version: "12" }], ["pricing_publish", { version: "v12", scope: "everyone" }],
      // publication is bound to a review: a missing or malformed review hash never reaches the database
      ["pricing_publish", { version: "v12", confirm: "v12" }], ["pricing_publish", { version: "v12", confirm: "v12", reviewHash: "not-a-hash" }],
      ["pricing_publish", { version: "v12", scheduledFor: "soon" }], ["pricing_draft_save", { version: "v12" }]] as const) {
    const d = caller({});
    await assertRejects(() => run(action, fields as Record<string, unknown>, d.client), InputError);
    assertEquals(d.calls, [], action);
  }
});

Deno.test("R1: approvals reach the database for any active admin; granting stays with the owner", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const { APPROVER_ACTIONS } = await import("./platform.ts");
  assertEquals([...APPROVER_ACTIONS], ["discount_decide", "custom_plan_decide", "approvals_page"]);
  assertEquals(PLATFORM_PERMISSIONS.approver_grant, "admins.manage");
  const REQ = "3e000000-0000-0000-0000-00000000c001";
  const ADMIN = "3e000000-0000-0000-0000-00000000d001";
  let c = caller({ data: { status: "approved" } });
  await run("custom_plan_decide", { requestId: REQ, decision: "approve" }, c.client);
  assertEquals(c.calls, [["zella_admin_custom_plan_decide", { p_id: REQ, p_decision: "approve", p_note: null }]]);
  c = caller({ data: { result: "saved" } });
  await run("approver_grant", { userId: ADMIN, approver: true, note: "Finance lead" }, c.client);
  assertEquals(c.calls, [["zella_admin_approver_grant", { p_user_id: ADMIN, p_grant: true, p_note: "Finance lead" }]]);
  c = caller({ data: { rows: [] } });
  await run("approvals_page", { page: 2, size: 50 }, c.client);
  assertEquals(c.calls, [["zella_admin_approvals_page", { p: { page: 2, size: 50 } }]]);
  for (const code of ["APPROVER_ONLY", "SECOND_PERSON_REQUIRED"]) {
    const err = await assertRejects(() => run("custom_plan_decide", { requestId: REQ, decision: "approve" }, caller({ error: { message: code } }).client), InputError);
    assertEquals((err as unknown as { code: string }).code, code);
  }
  await assertRejects(() => run("approver_grant", { userId: ADMIN }, caller({}).client), InputError);
});

Deno.test("custom_plan_decide: the approver's written reason (owner, 4 Dec 2026, option A) goes to the database trimmed; the refusals keep their codes", async () => {
  (Deno as unknown as { serve: unknown }).serve = () => ({ finished: Promise.resolve(), shutdown: () => Promise.resolve() });
  const REQ = "3e000000-0000-0000-0000-00000000c002";
  let c = caller({ data: { status: "approved", reason_saved: true } });
  await run("custom_plan_decide", { requestId: REQ, decision: "approve", reason: "  Fake: agreed in the sales call  " }, c.client);
  assertEquals(c.calls, [["zella_admin_custom_plan_decide", { p_id: REQ, p_decision: "approve", p_note: null, p_reason: "Fake: agreed in the sales call" }]]);
  // no reason, or a blank one: the three-argument call, as before (the database refuses if one is needed)
  for (const reason of [undefined, null, "   "]) {
    c = caller({ data: { status: "approved" } });
    await run("custom_plan_decide", { requestId: REQ, decision: "approve", reason }, c.client);
    assertEquals(c.calls, [["zella_admin_custom_plan_decide", { p_id: REQ, p_decision: "approve", p_note: null }]]);
  }
  for (const reason of [12, "x".repeat(501), "\u{1F600}".repeat(501)]) {
    c = caller({});
    await assertRejects(() => run("custom_plan_decide", { requestId: REQ, decision: "approve", reason }, c.client), InputError);
    assertEquals(c.calls, []);
  }
  // counted in characters as the database counts them (CodeAnt on #227): 300 emoji are 300 characters, not 600
  c = caller({ data: { status: "approved", reason_saved: true } });
  await run("custom_plan_decide", { requestId: REQ, decision: "approve", reason: "\u{1F600}".repeat(300) }, c.client);
  assertEquals(c.calls.length, 1);
  for (const code of ["CUSTOM_REASON_REQUIRED", "CHECKOUT_IN_PROGRESS", "STRIPE_PLAN_MANAGED"]) {
    const err = await assertRejects(() => run("custom_plan_decide", { requestId: REQ, decision: "approve" }, caller({ error: { message: code } }).client), InputError);
    assertEquals((err as unknown as { code: string }).code, code);
    assertEquals(PRICING_ERRORS[code][1], 409);
  }
});
