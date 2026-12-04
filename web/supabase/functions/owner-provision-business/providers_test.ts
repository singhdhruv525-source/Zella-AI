// providers.ts against local fakes of Telnyx and Vapi (a real HTTP server on 127.0.0.1) and a stand in for the
// database functions. Nothing here reaches a real provider: every request is checked to go to the fake.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { CONFIRM_WORD, NOT_CONNECTED, ORDERING_OFF_RECORDED, ORDERS_OFF, PROVIDER_PERMISSIONS, providerBase, providerHandlers } from "./providers.ts";

class InputError extends Error { constructor(message: string, public status = 400) { super(message); } }
const kit: PlatformKit = {
  text: (v, max = 300) => typeof v === "string" ? v.trim().slice(0, max) : "",
  bool: (v, fallback = false) => typeof v === "boolean" ? v : fallback,
  obj: (v) => v && typeof v === "object" && !Array.isArray(v) ? v as Record<string, unknown> : {},
  requireId: (v) => { if (typeof v !== "string" || !v) throw new InputError("Missing id"); return v; }, InputError,
};
type Json = Record<string, unknown>;
const KEY = "a2000000-0000-0000-0000-000000000001";

// The fake providers: what they were asked, and what they answer (set per test).
const seen: { method: string; path: string; auth: string | null; body: Json | null }[] = [];
let answer: (method: string, path: string, body: Json | null) => Response | Promise<Response> = () => Response.json({});
const fake = Deno.serve({ hostname: "127.0.0.1", port: 54478, onListen: () => {} }, async (req) => {
  const u = new URL(req.url);
  const body = req.method === "GET" || req.method === "DELETE" ? null : await req.json();
  seen.push({ method: req.method, path: u.pathname + u.search, auth: req.headers.get("authorization"), body });
  return await answer(req.method, u.pathname + decodeURIComponent(u.search), body);
});
const BASE = "http://127.0.0.1:54478";
// Every request must go to the fake: anything else fails the test before it leaves the machine.
const onlyFake: typeof fetch = (input, init) => {
  const url = String(input instanceof Request ? input.url : input);
  if (!url.startsWith(BASE)) throw new Error(`a test tried to reach ${url}`);
  return fetch(input, init);
};
const env = (over: Record<string, string> = {}) => {
  const all: Record<string, string> = { TELNYX_API_KEY: "test-telnyx", VAPI_API_KEY: "test-vapi", TELNYX_API_BASE: `${BASE}/telnyx`, VAPI_API_BASE: `${BASE}/vapi`, VAPI_TELNYX_CREDENTIAL_ID: "cred_test", ...over };
  return { get: (k: string) => all[k] || undefined };
};

// A stand in for the database: the order functions as a small state machine, and the number_orders_enabled setting.
function db(opts: { enabled?: boolean; refuse?: string; assigned?: string[] } = {}) {
  const calls: [string, Json][] = [];
  const reports: Json[] = [];   // zella_number_orders_report_connection, kept apart from the order calls
  const orders = new Map<string, Json>();
  const admin = {
    from: (table: string) => ({ select: () => ({ eq: (_c: string, v: string) => ({ maybeSingle: async () => {
      if (table === "platform_settings") return { data: { value: opts.enabled ?? true }, error: null };
      return { data: orders.get(v) ?? null, error: null };
    }, limit: async () => ({ data: table === "business_phone_numbers" && (opts.assigned ?? []).includes(v) ? [{ id: "bpn_1" }] : [], error: null }) }) }) }),
    rpc: async (fn: string, args: Json) => {
      if (fn === "zella_number_orders_report_connection") { reports.push(args); return { data: true, error: null }; }
      calls.push([fn, args]);
      if (opts.refuse) return { data: null, error: { message: opts.refuse } };
      if (fn === "zella_number_orders_list") return { data: [...orders.values()], error: null };
      if (fn === "zella_number_order_request") {
        const o = { id: `o${orders.size + 1}`, kind: args.p_kind, e164: args.p_e164, status: "requested", vapi_phone_number_id: args.p_vapi_id };
        orders.set(o.id, o); return { data: o, error: null };
      }
      const o = orders.get(String(args.p_id));
      if (!o) return { data: null, error: { message: "NOT_FOUND" } };
      if (fn === "zella_number_order_decide") { if (o.status !== "requested") return { data: null, error: { message: "NOT_PENDING" } }; o.status = args.p_approve ? "approved" : "rejected"; }
      if (fn === "zella_number_order_claim") { if (o.status !== "approved") return { data: null, error: { message: "NOT_APPROVED" } }; o.status = "placing"; }
      if (fn === "zella_number_order_finish") Object.assign(o, { status: args.p_outcome, provider_order_id: args.p_order_id, provider_number_id: args.p_number_id, vapi_phone_number_id: args.p_vapi_id ?? o.vapi_phone_number_id, error: args.p_error });
      if (fn === "zella_number_order_cancel") o.status = "cancelled";
      if (fn === "zella_number_order_cancel_approved") {
        if (["placing", "completed", "failed", "needs_check"].includes(String(o.status))) return { data: null, error: { message: "ORDER_CLAIMED" } };
        if (o.status !== "approved") return { data: null, error: { message: "NOT_APPROVED" } };
        o.status = "cancelled";
      }
      if (fn === "zella_number_order_resolve") { if (o.status !== "needs_check") return { data: null, error: { message: "NOT_NEEDS_CHECK" } }; o.status = args.p_outcome; }
      return { data: { ...o }, error: null };
    },
  } as unknown as SupabaseClient;
  return { admin, calls, orders, reports };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json, role = "zella_owner", e = env(), timeoutMs = 2000) =>
  providerHandlers(d.admin, fields, kit, "admin-user", role, { env: e, fetch: onlyFake, timeoutMs }).handlers[action]();
const reset = () => { seen.length = 0; answer = () => Response.json({}); };
const request = (d: ReturnType<typeof db>, kind = "purchase", e164 = "+14155550123") =>
  run(d, "number_order_request", { kind, e164, reason: "New front desk line", confirm: CONFIRM_WORD[kind], key: KEY }) as Promise<{ order: Json }>;

Deno.test("every provider action needs a permission index.ts checks", () => {
  assertEquals(Object.keys(PROVIDER_PERMISSIONS).sort(), ["number_order_cancel", "number_order_cancel_approved", "number_order_decide", "number_order_request", "number_order_resolve", "number_search", "provider_errors", "provider_overview"]);
  assertEquals(PROVIDER_PERMISSIONS.number_order_decide, "telephony.manage");
});

Deno.test("only https or this machine is used as a provider address; anything else falls back to the real one", () => {
  assertEquals(providerBase("http://127.0.0.1:54478/telnyx/", "https://x"), "http://127.0.0.1:54478/telnyx");
  assertEquals(providerBase("https://api.telnyx.com/v2", "https://x"), "https://api.telnyx.com/v2");
  assertEquals(providerBase("http://evil.example/v2", "https://x"), "https://x");
  assertEquals(providerBase("not a url", "https://x"), "https://x");
  assertEquals(providerBase(undefined, "https://x"), "https://x");
});

Deno.test("with a key unset, searches and purchases are refused as Not connected yet, and nothing is sent", async () => {
  for (const missing of ["TELNYX_API_KEY", "VAPI_API_KEY"]) {
    reset(); const d = db();
    const e = env({ [missing]: "" });
    for (const [action, fields] of [["number_search", { areaCode: "415" }], ["number_order_decide", { id: "o1", approve: true, reason: "ok", confirm: "+14155550123" }]] as [string, Json][]) {
      const err = await assertRejects(() => run(d, action, fields, "zella_owner", e), InputError);
      assertEquals([err.message, (err as InputError).status], [NOT_CONNECTED, 409]);
    }
    assertEquals(seen, []); assertEquals(d.calls, []);
    const o = await run(d, "provider_overview", {}, "zella_owner", e) as Json;
    assertEquals([o.connected, o.telnyx || o.vapi], [false, true]);
  }
});

// Owner decision A4 (1 Dec 2026): a request made while ordering is off is recorded as a request; nothing is bought.
Deno.test("with a key unset, a request is still recorded, and the answer says ordering is off", async () => {
  reset(); const d = db();
  const r = await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "REQUEST", key: KEY }, "zella_owner", env({ VAPI_API_KEY: "" })) as Json;
  assertEquals((r.order as Json).status, "requested");
  assertEquals(r.ordering, { live: false, enabled: true, connected: false, message: ORDERING_OFF_RECORDED });
  assertEquals(d.calls.map(([f]) => f), ["zella_number_order_request"]);
  assertEquals(seen, [], "nothing reaches a provider");
});

Deno.test("with number orders switched off, a request is recorded and nothing is bought; approving to buy stays refused", async () => {
  reset(); const d = db({ enabled: false });
  const r = await request(d) as unknown as Json;
  assertEquals((r.order as Json).status, "requested");
  assertEquals(r.ordering, { live: false, enabled: false, connected: true, message: ORDERING_OFF_RECORDED });
  const err = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "ok", confirm: "+14155550123" }), InputError);
  assertEquals(err.message, ORDERS_OFF);
  assertEquals(d.calls.map(([f]) => f), ["zella_number_order_request"]);
  assertEquals(seen, []);
});

Deno.test("with ordering on, the answer says so and the request is still only a request", async () => {
  reset(); const d = db();
  const r = await request(d) as unknown as Json;
  assertEquals(r.ordering, { live: true, enabled: true, connected: true, message: null });
  assertEquals(seen, []);
});

Deno.test("owner decision A1: the word typed to ask for a number is REQUEST (release stays RELEASE)", () => {
  assertEquals(CONFIRM_WORD, { purchase: "REQUEST", release: "RELEASE" });
});

Deno.test("a request needs the typed confirmation and a key, checked on the server", async () => {
  reset(); const d = db();
  await assertRejects(() => run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "BUY", key: KEY }), InputError, "Type REQUEST");
  await assertRejects(() => run(d, "number_order_request", { kind: "release", e164: "+14155550123", reason: "Old line", confirm: "REQUEST", key: KEY }), InputError, "Type RELEASE");
  await assertRejects(() => run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "REQUEST", key: "1" }), InputError);
  await assertRejects(() => run(d, "number_order_request", { kind: "steal", e164: "+14155550123", reason: "x", confirm: "REQUEST", key: KEY }), InputError);
  assertEquals(d.calls, []); assertEquals(seen, []);
  const { order } = await request(d);
  assertEquals(order.status, "requested");
  assertEquals(d.calls[0][1].p_actor, "admin-user");
  assertEquals(seen, [], "asking for a number never calls a provider");
});

Deno.test("only a Zella Voice owner can approve; other roles are refused before the database or a provider", async () => {
  for (const role of ["super_admin", "platform_operations", "read_only_admin", "support_admin", ""]) {
    reset(); const d = db(); await request(d); d.calls.length = 0;
    const err = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, role), InputError);
    assertEquals((err as InputError).status, 403);
    assertEquals(d.calls, []); assertEquals(seen, []);
  }
});

Deno.test("database refusals keep their meaning and status (the person who asked can't approve, wrong business)", async () => {
  for (const [code, status] of [["SECOND_PERSON_REQUIRED", 403], ["OWNER_REQUIRED", 403], ["NOT_ALLOWED", 403], ["BUSINESS_NOT_FOUND", 404], ["RELEASE_IN_USE", 409]] as const) {
    reset(); const d = db({ refuse: code });
    d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "requested" });
    const err = await assertRejects(() => code === "BUSINESS_NOT_FOUND" || code === "RELEASE_IN_USE" ? request(d) : run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(seen, []);
  }
});

Deno.test("approval needs the number typed, then buys it once at Telnyx and adds it to Vapi", async () => {
  reset(); const d = db(); await request(d);
  await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+1415" }), InputError, "Type +14155550123");
  assertEquals(seen, []);
  answer = (_m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" }) : new Response("no", { status: 404 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals([order.status, order.provider_order_id, order.provider_number_id, order.vapi_phone_number_id, order.error], ["completed", "ord_1", "pn_1", "vapi_1", null]);
  assertEquals(seen.map((s) => `${s.method} ${s.path}`), ["POST /telnyx/number_orders", "POST /vapi/phone-number"]);
  assertEquals([seen[0].auth, seen[1].auth], ["Bearer test-telnyx", "Bearer test-vapi"]);
  assertEquals(seen[0].body, { phone_numbers: [{ phone_number: "+14155550123" }], customer_reference: "zella-voice-o1" });
  assertEquals(seen[1].body, { provider: "telnyx", number: "+14155550123", credentialId: "cred_test", name: "Zella Voice +14155550123" });
  assertEquals(d.calls.map(([f]) => f), ["zella_number_order_request", "zella_number_order_decide", "zella_number_order_claim", "zella_number_order_finish"]);
  // a second approval (double click, retried request) never reaches the provider again
  seen.length = 0;
  await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Again", confirm: "+14155550123" }), InputError);
  assertEquals(seen.filter((s) => s.method === "POST"), []);
});

Deno.test("an order Telnyx is still processing is needs check, and Vapi is never asked", async () => {
  reset(); const d = db(); await request(d);
  answer = () => Response.json({ data: { id: "ord_3", status: "pending", phone_numbers: [{ id: "pn_3", phone_number: "+14155550123" }] } });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals([order.status, order.provider_order_id], ["needs_check", "ord_3"]);
  assertEquals(seen.map((s) => s.path), ["/telnyx/number_orders"]);
});

Deno.test("an order that needs a check is resolved by an owner with what the provider shows; nothing is sent", async () => {
  reset(); const d = db(); await request(d);
  d.orders.get("o1")!.status = "needs_check";
  await assertRejects(() => run(d, "number_order_resolve", { id: "o1", outcome: "completed", reason: "Checked" }, "platform_operations"), InputError);
  await assertRejects(() => run(d, "number_order_resolve", { id: "o1", outcome: "maybe", reason: "Checked" }), InputError, "Choose what the provider shows");
  const { order } = await run(d, "number_order_resolve", { id: "o1", outcome: "completed", reason: "Checked at Telnyx", numberId: "pn_1" }) as { order: Json };
  assertEquals(order.status, "completed");
  assertEquals(d.calls.at(-1), ["zella_number_order_resolve", { p_actor: "admin-user", p_id: "o1", p_outcome: "completed", p_reason: "Checked at Telnyx", p_number_id: "pn_1", p_vapi_id: null }]);
  assertEquals(seen, []);
});

Deno.test("Telnyx refusing the order is recorded as failed, and Vapi is never asked", async () => {
  reset(); const d = db(); await request(d);
  answer = () => Response.json({ errors: [{ title: "Number unavailable", detail: "The number is no longer available" }] }, { status: 422 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals(order.status, "failed");
  assert(String(order.error).includes("no longer available"));
  assertEquals(seen.map((s) => s.path), ["/telnyx/number_orders"]);
});

Deno.test("no answer from Telnyx is needs check, never a retry", async () => {
  reset(); const d = db(); await request(d);
  answer = () => new Promise((r) => setTimeout(() => r(Response.json({})), 400));
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, "zella_owner", env(), 100) as { order: Json };
  assertEquals(order.status, "needs_check");
  assert(String(order.error).includes("check the Telnyx and Vapi dashboards"));
  assertEquals(seen.length, 1);
  await new Promise((r) => setTimeout(r, 450));
});

Deno.test("bought at Telnyx but Vapi refuses: completed, with the Vapi step named", async () => {
  reset(); const d = db(); await request(d);
  answer = (_m, p) => p.startsWith("/telnyx") ? Response.json({ data: { id: "ord_2", status: "success", phone_numbers: [{ id: "pn_2" }] } }) : Response.json({ message: "credential not found" }, { status: 400 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals(order.status, "completed");
  assert(String(order.error).includes("adding it to Vapi failed"));
});

Deno.test("a release removes the number from Vapi, then releases it at Telnyx", async () => {
  reset(); const d = db();
  await run(d, "number_order_request", { kind: "release", e164: "+14155550199", reason: "Business closed", confirm: "RELEASE", key: KEY, vapiPhoneNumberId: "vapi_9" });
  answer = (m, p) => m === "DELETE" ? new Response(null, { status: 204 })
    : p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "tn_8", phone_number: "+141555501990" }, { id: "tn_9", phone_number: "+14155550199" }] })
    : p === "/vapi/phone-number/vapi_9" ? Response.json({ id: "vapi_9", number: "+14155550199" }) : new Response("no", { status: 404 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550199" }) as { order: Json };
  assertEquals([order.status, order.provider_number_id], ["completed", "tn_9"]);
  assertEquals(seen.map((s) => `${s.method} ${s.path}`), ["GET /telnyx/phone_numbers?filter%5Bphone_number%5D=14155550199", "GET /vapi/phone-number/vapi_9", "DELETE /vapi/phone-number/vapi_9", "DELETE /telnyx/phone_numbers/tn_9"]);
});

Deno.test("a release never removes a Vapi number that is another number, or one assigned to a business", async () => {
  for (const [assigned, vapiNumber, says] of [[["vapi_9"], "+14155550199", "assigned to a business"], [[], "+14155550100", "isn't the number being released"]] as const) {
    reset(); const d = db({ assigned: [...assigned] });
    await run(d, "number_order_request", { kind: "release", e164: "+14155550199", reason: "Business closed", confirm: "RELEASE", key: KEY, vapiPhoneNumberId: "vapi_9" });
    answer = (m, p) => m === "DELETE" ? new Response(null, { status: 204 })
      : p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "tn_9", phone_number: "+14155550199" }] })
      : Response.json({ id: "vapi_9", number: vapiNumber });
    const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550199" }) as { order: Json };
    assertEquals(order.status, "failed");
    assert(String(order.error).includes(says));
    assertEquals(seen.filter((s) => s.method === "DELETE"), []);
  }
});

Deno.test("rejecting needs no keys and never calls a provider", async () => {
  reset(); const d = db(); await request(d);
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: false, reason: "Not this month" }, "zella_owner", env({ TELNYX_API_KEY: "" })) as { order: Json };
  assertEquals(order.status, "rejected"); assertEquals(seen, []);
});

Deno.test("search lists only well formed US numbers from Telnyx", async () => {
  reset(); const d = db();
  await assertRejects(() => run(d, "number_search", { areaCode: "12" }), InputError);
  answer = () => Response.json({ data: [{ phone_number: "+14155550111", region_information: [{ region_name: "CA" }], cost_information: { monthly_cost: "1.00", currency: "USD" } }, { phone_number: "junk" }] });
  const r = await run(d, "number_search", { areaCode: "415" }) as { rows: Json[] };
  assertEquals(r.rows, [{ e164: "+14155550111", region: "CA", monthly: "1.00", upfront: null, currency: "USD" }]);
  assert(seen[0].path.includes("national_destination_code%5D=415"));
});

Deno.test("provider errors are read only, mask caller numbers and say when a provider isn't connected", async () => {
  reset(); const d = db();
  answer = (_m, p) => p.startsWith("/vapi/call") ? Response.json([{ id: "c1", endedReason: "pipeline-error-openai-llm-failed", endedAt: "2026-11-16T10:00:00Z", customer: { number: "+14155550177" } }, { id: "c2", endedReason: "customer-ended-call" }])
    : Response.json({ data: [{ id: "wd1", finished_at: "2026-11-16T09:00:00Z", webhook: { event_type: "message.finalized" }, errors: [{ title: "Timeout" }] }] });
  const r = await run(d, "provider_errors", {}, "platform_operations") as Record<string, Json>;
  assertEquals(r.vapi.rows, [{ at: "2026-11-16T10:00:00Z", code: "pipeline-error-openai-llm-failed", ref: "c1", number: "…0177" }]);
  assertEquals(r.telnyx.rows, [{ at: "2026-11-16T09:00:00Z", code: "message.finalized", detail: "Timeout", ref: "wd1" }]);
  assert(!JSON.stringify(r).includes("test-vapi") && !JSON.stringify(r).includes("+14155550177"));
  reset();
  const none = await run(d, "provider_errors", {}, "platform_operations", env({ TELNYX_API_KEY: "", VAPI_API_KEY: "" })) as Record<string, Json>;
  assertEquals([none.telnyx.connected, none.vapi.connected, seen.length], [false, false, 0]);
});

Deno.test("with number orders switched off, provider errors say so and no provider is asked", async () => {
  reset(); const d = db({ enabled: false });
  const r = await run(d, "provider_errors", {}, "platform_operations") as Record<string, Json>;
  assertEquals([r.off, seen.length], [true, 0]);
});

Deno.test("the overview never returns a key", async () => {
  reset(); const d = db();
  const o = await run(d, "provider_overview", {}, "read_only_admin");
  const s = JSON.stringify(o);
  assert(!s.includes("test-telnyx") && !s.includes("test-vapi") && !s.includes("cred_test"));
  assertEquals((o as Json).connected, true);
});

// owner decision 3 Dec 2026 (PR #169 review): an approved order that was never claimed can be canceled by any Zella
// Voice owner, with a reason of 10 to 300 characters; nothing is sent to a provider.
Deno.test("an approved, unclaimed order is canceled by a Zella Voice owner only, with a reason, and nothing is sent", async () => {
  assertEquals(PROVIDER_PERMISSIONS.number_order_cancel_approved, "telephony.manage");
  for (const role of ["super_admin", "platform_operations", "support_admin", ""]) {
    reset(); const d = db(); await request(d); d.orders.get("o1")!.status = "approved"; d.calls.length = 0;
    const err = await assertRejects(() => run(d, "number_order_cancel_approved", { id: "o1", reason: "Ordering was switched off" }, role), InputError);
    assertEquals([(err as InputError).status, d.calls, seen], [403, [], []], role);
  }
  reset(); const d = db(); await request(d); d.orders.get("o1")!.status = "approved"; d.calls.length = 0;
  const long = "Ordering was switched off after approval, so this order can't be placed now. ".repeat(4).trim();   // over 300: the database refuses it, the edge never cuts it
  await run(d, "number_order_cancel_approved", { id: "o1", reason: ` ${long} ` }).catch(() => null);
  assertEquals(d.calls.at(-1), ["zella_number_order_cancel_approved", { p_actor: "admin-user", p_id: "o1", p_reason: long }]);
  d.orders.get("o1")!.status = "approved";   // the stand in doesn't check lengths; the database does
  const { order } = await run(d, "number_order_cancel_approved", { id: "o1", reason: " Ordering was switched off " }) as { order: Json };
  assertEquals(order.status, "cancelled");
  assertEquals(d.calls.at(-1), ["zella_number_order_cancel_approved", { p_actor: "admin-user", p_id: "o1", p_reason: "Ordering was switched off" }]);
  assertEquals(seen, []);
});

Deno.test("canceling an approved order: claimed, sent or too short reasons come back in words, with their status", async () => {
  for (const [code, status, words] of [["ORDER_CLAIMED", 409, "already claimed or sent"], ["REASON_LENGTH", 400, "10 to 300 characters"], ["NOT_APPROVED", 409, "isn't approved"]] as const) {
    reset(); const d = db({ refuse: code }); d.orders.set("o1", { id: "o1", status: "approved" });
    const err = await assertRejects(() => run(d, "number_order_cancel_approved", { id: "o1", reason: "Ordering was switched off" }), InputError);
    assertEquals((err as InputError).status, status, code);
    assert((err as InputError).message.includes(words), `${code}: ${(err as InputError).message}`);
  }
});

// Owner decision of 3 Dec 2026 (second review): the database expires a release hold while ordering isn't live, and the
// provider keys are edge secrets, so the edge reports whether both are set whenever it reads its configuration.
Deno.test("the overview and every request report to the database whether both provider keys are set", async () => {
  for (const [e, want] of [[env(), true], [env({ TELNYX_API_KEY: "" }), false], [env({ VAPI_API_KEY: "" }), false]] as const) {
    reset(); const d = db();
    await run(d, "provider_overview", {}, "zella_owner", e);
    assertEquals(d.reports, [{ p_connected: want }]);
    await run(d, "number_order_request", { kind: "release", e164: "+14155550123", reason: "Not used", confirm: "RELEASE", key: KEY }, "platform_operations", e);
    assertEquals(d.reports, [{ p_connected: want }, { p_connected: want }]);
    assertEquals(d.calls.map(([f]) => f).filter((f) => f !== "zella_number_orders_list"), ["zella_number_order_request"]);
    assertEquals(seen, []);
  }
  // PR #169 review: a report that fails is never taken as made. A request (which may create a release hold) is refused
  // with nothing recorded, so a hold never rests on a connection the database didn't get; the overview says so.
  for (const failure of ["error", "throw"] as const) {
    reset(); const d = db();
    const admin = d.admin as unknown as { rpc: (fn: string, args: Json) => Promise<unknown> };
    const real = admin.rpc;
    admin.rpc = async (fn, args) => {
      if (fn !== "zella_number_orders_report_connection") return real(fn, args);
      if (failure === "throw") throw new Error("network down");
      return { data: null, error: { message: "down" } };
    };
    const err = await assertRejects(() => run(d, "number_order_request", { kind: "release", e164: "+14155550123", reason: "Not used", confirm: "RELEASE", key: KEY }, "platform_operations", env({ VAPI_API_KEY: "" })), InputError);
    assertEquals((err as InputError).status, 503, failure);
    assert((err as InputError).message.includes("Nothing was recorded"), (err as InputError).message);
    assertEquals(d.calls.filter(([f]) => f === "zella_number_order_request"), [], failure);
    const o = await run(d, "provider_overview", {}, "zella_owner") as Json;
    assertEquals(o.connectionReported, false, failure);
  }
  reset(); const ok = db();
  assertEquals((await run(ok, "provider_overview", {}, "zella_owner") as Json).connectionReported, true);
});

Deno.test({ name: "stop the fakes", fn: async () => { await fake.shutdown(); }, sanitizeOps: false, sanitizeResources: false });
