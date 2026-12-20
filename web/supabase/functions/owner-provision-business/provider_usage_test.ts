import { assertEquals, assert } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import { HISTORY_ACTIONS, providerHistory, providerUsage } from "./provider_usage.ts";
import { OPS_PERMISSIONS } from "./ops.ts";

// A fake client: each table answers with its rows, a "missing" table answers like PostgREST does for an unknown table.
type Rows = Record<string, Record<string, unknown>[] | "missing" | "fail">;
const fake = (tables: Rows, asked: string[] = []) => ({
  from: (table: string) => {
    asked.push(table);
    const t = tables[table];
    const answer = t === "missing" ? { data: null, error: { code: "42P01", message: "relation does not exist" } }
      : t === "fail" ? { data: null, error: { code: "57014", message: "statement timeout" } }
      : { data: t ?? [], error: null };
    const q: any = { select: () => q, eq: () => q, or: () => q, order: () => q, limit: async () => answer, then: (r: any) => r(answer) };
    return q;
  },
  auth: { admin: { getUserById: async (id: string) => ({ data: { user: { id, email: `${id}@example.test` } }, error: null }) } },
}) as unknown as SupabaseClient;

Deno.test("provider_usage counts each service's own records by status, and says which aren't installed or couldn't be read", async () => {
  const out = await providerUsage(fake({
    business_phone_numbers: [{ status: "active" }, { status: "active" }, { status: "paused" }],
    number_orders: [{ status: "requested" }, { status: "completed" }, { status: "needs_check" }],
    texting_registrations: [{ status: "approved" }, { status: "submitted" }],
    business_messaging_profiles: "missing",
    calendar_connections: [{ provider: "google", status: "active" }, { provider: "microsoft", status: "error" }, { provider: "google", status: "active" }],
    meta_connections: [{ status: "connected" }, { status: "needs_reconnect" }],
    google_lead_keys: [{ enabled: true }, { enabled: false }],
    integrations: "fail",
  })) as Record<string, any>;
  assertEquals(out.numbers, { state: "ok", counts: { active: 2, paused: 1 } });
  assertEquals(out.orders, { state: "ok", counts: { requested: 1, completed: 1, needs_check: 1 } });
  assertEquals(out.registrations.counts, { approved: 1, submitted: 1 });
  assertEquals(out.messagingProfiles, { state: "not_installed" });
  assertEquals(out.calendars.counts, { "google:active": 2, "microsoft:error": 1 });
  assertEquals(out.meta.counts, { connected: 1, needs_reconnect: 1 });
  assertEquals(out.googleAds.counts, { enabled: 1, off: 1 });
  assertEquals(out.stores, { state: "failed" });
});

Deno.test("provider_usage returns counts only: never a phone number, email, token or business", async () => {
  const out = await providerUsage(fake({
    business_phone_numbers: [{ status: "active", e164: "+15125550100" }],
    calendar_connections: [{ provider: "google", status: "active", account_email: "owner@example.test" }],
  }));
  const text = JSON.stringify(out);
  assert(!text.includes("+1512"), "a phone number leaked");
  assert(!text.includes("example.test"), "an email leaked");
});

Deno.test("provider_history reads only the service's own audit actions, newest first, with who did it", async () => {
  const asked: string[] = [];
  const out = await providerHistory(fake({ audit_logs: [{ id: "a1", action: "telephony.number_order_requested", created_at: "2026-12-16T10:42:00Z", user_id: "u1", business_id: null }] }, asked),
    { provider: "telnyx" }) as Record<string, any>;
  assertEquals(asked[0], "audit_logs");
  assertEquals(out.rows.length, 1);
  assertEquals(out.rows[0].actor, "u1@example.test");
  assertEquals(out.rows[0].action, "telephony.number_order_requested");
  // an unknown service is refused, never read as every action
  let refused = false;
  try { await providerHistory(fake({}), { provider: "everything" }); } catch { refused = true; }
  assert(refused);
  assert(HISTORY_ACTIONS.telnyx.length > 0 && HISTORY_ACTIONS.stripe.length > 0);
  // every service on the page has an entry (Persona: none recorded yet, said as not tracked, never refused)
  for (const k of ["supabase", "persona", "deepgram"]) assert(Array.isArray(HISTORY_ACTIONS[k]), k);
  assertEquals((await providerHistory(fake({}), { provider: "persona" }) as Record<string, any>).tracked, false);
});

Deno.test("permissions: usage needs businesses.view, history needs audit.view", () => {
  assertEquals(OPS_PERMISSIONS.provider_usage, "businesses.view");
  assertEquals(OPS_PERMISSIONS.provider_history, "audit.view");
});

// CodeAnt on #862 (4992329980): more rows than the read takes is said as too many, never counted as if complete
Deno.test("provider_usage: a table with more rows than the read takes is too_many, never an exact count", async () => {
  const many = Array.from({ length: 10001 }, () => ({ status: "active" }));
  const out = await providerUsage(fake({ business_phone_numbers: many })) as Record<string, any>;
  assertEquals(out.numbers, { state: "too_many", limit: 10000 });
  const exact = await providerUsage(fake({ business_phone_numbers: many.slice(0, 10000) })) as Record<string, any>;
  assertEquals(exact.numbers, { state: "ok", counts: { active: 10000 } });
});

// CodeAnt on #862 (4992329983, 4992330075, 4992330077): a service's history holds only its own actions; services whose
// changes aren't recorded apart from others' have none, said as not tracked
Deno.test("history: no two services share an action pattern", async () => {
  const seen = new Map<string, string>();
  for (const [k, list] of Object.entries(HISTORY_ACTIONS)) for (const a of list) {
    assert(!seen.has(a), `${a} is both ${seen.get(a)}'s and ${k}'s`);
    seen.set(a, k);
  }
  for (const k of ["cartesia", "elevenlabs", "google", "microsoft", "google-business", "google-ads", "meta", "shopify"]) {
    assertEquals((await providerHistory(fake({}), { provider: k }) as Record<string, any>).tracked, false, k);
  }
});
