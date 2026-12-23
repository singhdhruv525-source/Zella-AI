// providers.ts against local fakes of Telnyx and Vapi (a real HTTP server on 127.0.0.1) and a stand in for the
// database functions. Nothing here reaches a real provider: every request is checked to go to the fake.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PlatformKit } from "./platform.ts";
import { START_WORDS, STOP_WORDS } from "../_shared/stopWords.ts";
import { CONFIRM_WORD, keywordReplies, NOT_CONNECTED, ORDERS_OFF, PROFILE_PENDING, PROVIDER_PERMISSIONS, providerBase, providerHandlers } from "./providers.ts";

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
function db(opts: { enabled?: boolean; refuse?: string; assigned?: string[]; profile?: boolean; noProfile?: boolean; readyAtClaim?: boolean } = {}) {
  // the business's profile: mp_9 when it already has one; the one the finish saved once it is made (CodeAnt on #823)
  let profileId = "mp_9";
  const calls: [string, Json][] = [];
  const orders = new Map<string, Json>();
  const admin = {
    from: (table: string) => ({ select: () => {
      const f: Record<string, string> = {};
      const q = {
        eq: (c: string, v: string) => { f[c] = v; return q; },
        maybeSingle: async () => {
          if (table === "businesses") return { data: { name: "Rivera Plumbing" }, error: null };
          if (table === "platform_settings") return { data: { value: opts.enabled ?? true }, error: null };
          return { data: orders.get(f.id) ?? null, error: null };
        },
        // a Vapi number assigned to a business (a release), or a number still the business's own active one (messaging)
        limit: async () => ({ data: table === "business_phone_numbers" && ("vapi_phone_number_id" in f ? (opts.assigned ?? []).includes(f.vapi_phone_number_id) : f.status === "active") ? [{ id: "bpn_1" }] : [], error: null }),
      };
      return q;
    } }),
    rpc: async (fn: string, args: Json) => {
      calls.push([fn, args]);
      if (opts.refuse) return { data: null, error: { message: opts.refuse } };
      if (fn === "zella_number_orders_list") return { data: [...orders.values()], error: null };
      if (fn === "zella_messaging_profile_numbers") return { data: opts.profile ? { ready: true, profile_id: profileId, to_attach: ["+14155550123"] } : { ready: false }, error: null };
      if (fn === "zella_messaging_profile_claim") {
        // another request finished the profile after this one read it as not ready (CodeAnt on #823)
        if (opts.readyAtClaim) { opts.profile = true; return { data: { state: "ready" }, error: null }; }
        if (!opts.noProfile) return { data: null, error: { message: "PROFILE_BUSY" } };
        opts.profile = undefined; return { data: { state: "claimed", claim: "c1", business_name: "Rivera Plumbing", profile_id: null }, error: null };
      }
      if (fn === "zella_messaging_profile_finish") { if (args.p_outcome === "ready") { opts.profile = true; profileId = String(args.p_profile_id); } return { data: { status: args.p_outcome, error: args.p_error ?? null }, error: null }; }
      if (fn === "zella_messaging_profile_attached") return { data: { numbers_on_profile: 1 }, error: null };
      if (fn === "zella_number_order_request") {
        const o = { id: `o${orders.size + 1}`, kind: args.p_kind, e164: args.p_e164, status: "requested", vapi_phone_number_id: args.p_vapi_id, business_id: args.p_business ?? null };
        orders.set(o.id, o); return { data: o, error: null };
      }
      if (fn === "zella_number_order_attempt_start") return { data: { send: orders.get(String(args.p_order))?.status === "placing" }, error: null };
      if (fn === "zella_number_order_attempt_unresolved") { const x = orders.get(String(args.p_order))!; Object.assign(x, { error: args.p_error, provider_order_id: args.p_order_id }); return { data: { ...x }, error: null }; }
      const o = orders.get(String(args.p_id));
      if (!o) return { data: null, error: { message: "NOT_FOUND" } };
      if (fn === "zella_number_order_decide") { if (o.status !== "requested") return { data: null, error: { message: "NOT_PENDING" } }; o.status = args.p_approve ? "approved" : "rejected"; }
      if (fn === "zella_number_order_claim") { if (o.status !== "approved") return { data: null, error: { message: "NOT_APPROVED" } }; o.status = "placing"; }
      if (fn === "zella_number_order_finish") Object.assign(o, { status: args.p_outcome, provider_order_id: args.p_order_id, provider_number_id: args.p_number_id, vapi_phone_number_id: args.p_vapi_id ?? o.vapi_phone_number_id, error: args.p_error });
      if (fn === "zella_number_order_cancel") o.status = "cancelled";
      if (fn === "zella_number_order_resolve") { if (o.status !== "needs_check") return { data: null, error: { message: "NOT_NEEDS_CHECK" } }; o.status = args.p_outcome; }
      return { data: { ...o }, error: null };
    },
  } as unknown as SupabaseClient;
  return { admin, calls, orders };
}
const run = (d: ReturnType<typeof db>, action: string, fields: Json, role = "zella_owner", e = env(), timeoutMs = 2000) =>
  providerHandlers(d.admin, fields, kit, "admin-user", role, { env: e, fetch: onlyFake, timeoutMs }).handlers[action]();
// a ready profile's replies are read before a number goes on it: the fake lists the right ones unless a test says otherwise
const withRules = (next: typeof answer): typeof answer => (m, path, body) => m === "GET" && path.endsWith("/autoresp_configs") ? Response.json({ data: goodRules() }) : next(m, path, body);
const reset = () => { seen.length = 0; answer = () => Response.json({}); };
const request = (d: ReturnType<typeof db>, kind = "purchase", e164 = "+14155550123") =>
  run(d, "number_order_request", { kind, e164, reason: "New front desk line", confirm: CONFIRM_WORD[kind], key: KEY }) as Promise<{ order: Json }>;

Deno.test("every provider action needs a permission index.ts checks", () => {
  assertEquals(Object.keys(PROVIDER_PERMISSIONS).sort(), ["messaging_numbers_attach", "messaging_profile_create", "messaging_profile_get", "number_order_cancel", "number_order_decide", "number_order_request", "number_order_resolve", "number_search", "provider_errors", "provider_overview", "test_line_find", "test_line_get"]);
  // the owner or the partner decides, whatever their admin role; the database checks it (sql/zella_number_order_approvers.sql)
  assertEquals(PROVIDER_PERMISSIONS.number_order_decide, "businesses.view");
  assertEquals(PROVIDER_PERMISSIONS.number_order_resolve, "businesses.view");
});

Deno.test("only https or this machine is used as a provider address; anything else falls back to the real one", () => {
  assertEquals(providerBase("http://127.0.0.1:54478/telnyx/", "https://x"), "http://127.0.0.1:54478/telnyx");
  assertEquals(providerBase("https://api.telnyx.com/v2", "https://x"), "https://api.telnyx.com/v2");
  assertEquals(providerBase("http://evil.example/v2", "https://x"), "https://x");
  assertEquals(providerBase("not a url", "https://x"), "https://x");
  assertEquals(providerBase(undefined, "https://x"), "https://x");
});

Deno.test("with a key unset, every order and search is refused as Not connected yet, and nothing is sent or recorded", async () => {
  for (const missing of ["TELNYX_API_KEY", "VAPI_API_KEY"]) {
    reset(); const d = db();
    const e = env({ [missing]: "" });
    for (const [action, fields] of [["number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "BUY", key: KEY }],
      ["number_search", { areaCode: "415" }], ["number_order_decide", { id: "o1", approve: true, reason: "ok", confirm: "+14155550123" }]] as [string, Json][]) {
      const err = await assertRejects(() => run(d, action, fields, "zella_owner", e), InputError);
      assertEquals([err.message, (err as InputError).status], [NOT_CONNECTED, 409]);
    }
    assertEquals(seen, []); assertEquals(d.calls, []);
    const o = await run(d, "provider_overview", {}, "zella_owner", e) as Json;
    assertEquals([o.connected, o.telnyx || o.vapi], [false, true]);
  }
});

Deno.test("with the keys set but number orders switched off, orders are refused and nothing is sent", async () => {
  reset(); const d = db({ enabled: false });
  const err = await assertRejects(() => request(d), InputError);
  assertEquals(err.message, ORDERS_OFF);
  assertEquals(seen, []); assertEquals(d.calls, []);
});

Deno.test("a request needs the typed confirmation and a key, checked on the server", async () => {
  reset(); const d = db();
  await assertRejects(() => run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "buy", key: KEY }), InputError, "Type BUY");
  await assertRejects(() => run(d, "number_order_request", { kind: "release", e164: "+14155550123", reason: "Old line", confirm: "BUY", key: KEY }), InputError, "Type RELEASE");
  await assertRejects(() => run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New line", confirm: "BUY", key: "1" }), InputError);
  await assertRejects(() => run(d, "number_order_request", { kind: "steal", e164: "+14155550123", reason: "x", confirm: "BUY", key: KEY }), InputError);
  assertEquals(d.calls, []); assertEquals(seen, []);
  const { order } = await request(d);
  assertEquals(order.status, "requested");
  assertEquals(d.calls[0][1].p_actor, "admin-user");
  assertEquals(seen, [], "asking for a number never calls a provider");
});

Deno.test("only the owner or the partner can approve: the database refuses everyone else, and no provider is called", async () => {
  for (const role of ["super_admin", "platform_operations", "read_only_admin", "support_admin", "zella_owner"]) {
    reset(); const d = db({ refuse: "OWNER_REQUIRED" });
    d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "requested" });
    const err = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, role), InputError);
    assertEquals((err as InputError).status, 403);
    assertEquals(d.calls.map((c) => c[0]), ["zella_number_order_decide"], "the database decides; nothing is claimed or finished");
    assertEquals(seen, []);
  }
});

Deno.test("database refusals keep their meaning and status (the person who asked can't approve, wrong business)", async () => {
  for (const [code, status] of [["SECOND_PERSON_REQUIRED", 403], ["OWNER_REQUIRED", 403], ["NOT_ALLOWED", 403], ["BUSINESS_NOT_FOUND", 404], ["RELEASE_IN_USE", 409], ["BUSINESS_BEING_DELETED", 409]] as const) {
    reset(); const d = db({ refuse: code });
    d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "requested" });
    const err = await assertRejects(() => code === "BUSINESS_NOT_FOUND" || code === "RELEASE_IN_USE" ? request(d) : run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }), InputError);
    assertEquals((err as InputError).status, status);
    assertEquals(seen, []);
  }
});

Deno.test("an order cancelled with its deleted business says so, and nothing is asked or bought", async () => {
  reset(); const d = db();
  d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "cancelled", error: "The business was deleted before this number was bought." });
  const err = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }), InputError, "The business was deleted before this number was bought.");
  assertEquals((err as InputError).status, 409);
  assertEquals([d.calls, seen], [[], []]);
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
  assertEquals(d.calls.map(([f]) => f), ["zella_number_order_request", "zella_number_order_decide", "zella_number_order_claim", "zella_number_order_attempt_start", "zella_number_order_finish"]);
  // a second approval (double click, retried request) never reaches the provider again
  seen.length = 0;
  await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Again", confirm: "+14155550123" }), InputError);
  assertEquals(seen.filter((s) => s.method === "POST"), []);
});

Deno.test("a bought number never goes on a shared messaging profile; it goes on its business's own profile once bought (CodeAnt on #823)", async () => {
  reset(); const d = db({ profile: true });
  const B = "b2000000-0000-4000-8000-000000000001";
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", businessId: B, reason: "New business", confirm: "BUY", key: KEY });
  answer = withRules((m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" })
    : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550123" }] })
    : m === "PATCH" ? Response.json({ data: {} }) : new Response("no", { status: 404 }));
  const out = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, "zella_owner", env({ TELNYX_MESSAGING_PROFILE_ID: "shared_profile" })) as Json;
  assertEquals((out.order as Json).status, "completed");
  const buy = seen.find((x) => x.path === "/telnyx/number_orders")!;
  assertEquals((buy.body as Json).messaging_profile_id, undefined);
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_9"]]);
});

Deno.test("buying for a business with no messaging profile yet makes its profile, then puts the number on it (owner, 14 Dec 2026)", async () => {
  reset(); const d = db({ noProfile: true });
  const B = "b2000000-0000-4000-8000-000000000001";
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", businessId: B, reason: "New business", confirm: "BUY", key: KEY });
  answer = (m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" })
    : m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_new" } })
    : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550123" }] })
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "x" } });
  const out = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as Json;
  assertEquals((out.order as Json).status, "completed");
  assertEquals(seen.filter((x) => x.method === "POST" && x.path === "/telnyx/messaging_profiles").length, 1);
  // the number goes on the profile just made, never another one
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_new"]]);
});

Deno.test("buying for a business with no messaging profile yet still completes; the number goes on it later", async () => {
  reset(); const d = db();
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", businessId: "b2000000-0000-4000-8000-000000000001", reason: "New business", confirm: "BUY", key: KEY });
  answer = (_m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" }) : new Response("no", { status: 404 });
  const out = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as Json;
  assertEquals((out.order as Json).status, "completed"); assertEquals(seen.filter((x) => x.method === "PATCH").length, 0);
  // the profile being made by another request (PROFILE_BUSY) is said, never left silent (CodeAnt on #823)
  const m = out.messaging as Json;
  assertEquals(m?.numbers_pending, true); assert(String(m?.numbers_error).includes("Texting"), String(m?.numbers_error));
});

// CodeAnt on #823 (providers.ts:387): the profile became ready after the order path read it as not ready, so the claim
// answers ready; the business's numbers are still put on it, never skipped
Deno.test("buying while another request finishes the business's profile still puts its numbers on the profile", async () => {
  reset(); const d = db({ readyAtClaim: true });
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", businessId: "b2000000-0000-4000-8000-000000000001", reason: "New business", confirm: "BUY", key: KEY });
  answer = withRules((m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" })
    : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550123" }] })
    : m === "PATCH" ? Response.json({ data: {} }) : new Response("no", { status: 404 }));
  const out = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as Json;
  assertEquals((out.order as Json).status, "completed");
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_9"]]);
  assertEquals((out.messaging as Json).numbers_on_profile, 1);
  assert(d.calls.some(([fn]) => fn === "zella_messaging_profile_attached"));
});

Deno.test("messaging profile: a reply list Telnyx can't give back adds nothing and is failed, never a second STOP reply (CodeAnt on #823)", async () => {
  reset(); const d = pdb({ state: { status: "failed", profile_id: "mp_5" } });
  answer = (m) => m === "GET" ? Response.json({ errors: [{ detail: "down" }] }, { status: 503 }) : Response.json({ data: { id: "x" } });
  const out = await createProfile(d);
  assertEquals(out.status, "failed"); assertEquals(seen.filter((x) => x.method === "POST").length, 0);
});

Deno.test("an order Telnyx is still processing stays being placed and is checked again, and Vapi is never asked", async () => {
  reset(); const d = db(); await request(d);
  answer = () => Response.json({ data: { id: "ord_3", status: "pending", phone_numbers: [{ id: "pn_3", phone_number: "+14155550123" }] } });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals([order.status, order.provider_order_id], ["placing", "ord_3"]);   // Telnyx's orders are asynchronous (D-356)
  assertEquals(seen.map((s) => s.path), ["/telnyx/number_orders"]);
});

Deno.test("an order that needs a check is resolved by an owner with what the provider shows; nothing is sent", async () => {
  reset(); const d = db(); await request(d);
  d.orders.get("o1")!.status = "needs_check";
  await assertRejects(() => run(d, "number_order_resolve", { id: "o1", outcome: "maybe", reason: "Checked" }), InputError, "Choose what the provider shows");
  const { order } = await run(d, "number_order_resolve", { id: "o1", outcome: "completed", reason: "Checked at Telnyx", numberId: "pn_1" }) as { order: Json };
  assertEquals(order.status, "completed");
  assertEquals(d.calls.at(-1), ["zella_number_order_resolve", { p_actor: "admin-user", p_id: "o1", p_outcome: "completed", p_reason: "Checked at Telnyx", p_number_id: "pn_1", p_vapi_id: null }]);
  assertEquals(seen, []);
});

// CodeAnt on #823 (providers.ts:324): a purchase that waited for a check and is recorded as bought gets its business's
// messaging profile, as a purchase that finished at once does
const B_RESOLVE = "b2000000-0000-4000-8000-000000000001";
const checkedPurchase = async (d: ReturnType<typeof db>, businessId: string | null = B_RESOLVE, kind = "purchase") => {
  // an order the provider's answer never came back for (seeded: asking is refused while number orders are off)
  d.orders.set("o1", { id: "o1", kind, e164: "+14155550123", status: "needs_check", vapi_phone_number_id: null, business_id: businessId });
  seen.length = 0; d.calls.length = 0;
};
const profileAnswers = (m: string, p: string) => m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_new" } })
  : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550123" }] })
  : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "x" } });
const resolve = (d: ReturnType<typeof db>, outcome = "completed", e = env()) =>
  run(d, "number_order_resolve", { id: "o1", outcome, reason: "Checked at Telnyx" }, "zella_owner", e) as Promise<Json>;

Deno.test("a purchase recorded as bought after a check makes its business's messaging profile and puts the numbers on it", async () => {
  reset(); const d = db({ noProfile: true }); await checkedPurchase(d);
  answer = profileAnswers;
  const out = await resolve(d);
  assertEquals((out.order as Json).status, "completed");
  assertEquals(seen.filter((x) => x.method === "POST" && x.path === "/telnyx/messaging_profiles").length, 1);
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_new"]]);
  assertEquals((out.messaging as Json).status, "ready");
  assertEquals(d.calls[0][0], "zella_number_order_resolve");
});

Deno.test("a purchase recorded as bought after a check puts the numbers on a ready profile, never makes another", async () => {
  reset(); const d = db({ profile: true }); await checkedPurchase(d);
  answer = withRules(profileAnswers);
  const out = await resolve(d);
  assertEquals((out.order as Json).status, "completed");
  assertEquals(seen.filter((x) => x.method === "POST").length, 0);
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_9"]]);
  assertEquals((out.messaging as Json).numbers_on_profile, 1);
});

Deno.test("recording not bought, a release, an order with no business, or a refused record touches no messaging profile", async () => {
  for (const [outcome, business, kind] of [["failed", B_RESOLVE, "purchase"], ["completed", B_RESOLVE, "release"], ["completed", null, "purchase"]] as [string, string | null, string][]) {
    reset(); const d = db({ noProfile: true }); await checkedPurchase(d, business, kind);
    const out = await resolve(d, outcome);
    assertEquals((out.order as Json).status, outcome); assertEquals(out.messaging, undefined);
    assertEquals(d.calls.map(([fn]) => fn), ["zella_number_order_resolve"]); assertEquals(seen, []);
  }
  reset(); const d = db({ noProfile: true }); await checkedPurchase(d);
  d.orders.get("o1")!.status = "completed";
  await assertRejects(() => resolve(d));
  assertEquals(d.calls.map(([fn]) => fn), ["zella_number_order_resolve"]); assertEquals(seen, []);
});

Deno.test("a messaging profile problem after recording a purchase is said as pending; the recorded outcome stays", async () => {
  // another request is making the profile (PROFILE_BUSY)
  reset(); const d = db(); await checkedPurchase(d);
  const out = await resolve(d);
  assertEquals((out.order as Json).status, "completed");
  assertEquals(out.messaging, { numbers_pending: true, numbers_error: PROFILE_PENDING });
  assertEquals(d.orders.get("o1")!.status, "completed");
  // with number orders switched off or no Telnyx key, nothing is sent to Telnyx, and the profile is said as pending
  for (const [opts, e] of [[{ enabled: false, noProfile: true }, env()], [{ noProfile: true }, env({ TELNYX_API_KEY: "" })]] as [Parameters<typeof db>[0], ReturnType<typeof env>][]) {
    reset(); const d2 = db(opts); await checkedPurchase(d2);
    const o2 = await resolve(d2, "completed", e);
    assertEquals((o2.order as Json).status, "completed");
    assertEquals(o2.messaging, { numbers_pending: true, numbers_error: PROFILE_PENDING }); assertEquals(seen, []);
    assert(!d2.calls.some(([fn]) => fn.startsWith("zella_messaging_profile")));
  }
});

Deno.test("Telnyx refusing the order is recorded as failed, and Vapi is never asked", async () => {
  reset(); const d = db(); await request(d);
  answer = () => Response.json({ errors: [{ title: "Number unavailable", detail: "The number is no longer available" }] }, { status: 422 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }) as { order: Json };
  assertEquals(order.status, "failed");
  assert(String(order.error).includes("no longer available"));
  assertEquals(seen.map((s) => s.path), ["/telnyx/number_orders"]);
});

Deno.test("no answer from Telnyx stays being placed and is looked up later, never sent again", async () => {
  reset(); const d = db(); await request(d);
  answer = () => new Promise((r) => setTimeout(() => r(Response.json({})), 400));
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, "zella_owner", env(), 100) as { order: Json };
  assertEquals(order.status, "placing");
  assert(String(order.error).includes("Telnyx didn't answer"));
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

// ---- Zella Voice's own setup test line (owner, 14 Dec 2026), found in Vapi by its name ----
function ldb(credential = "") {
  const calls: [string, Json][] = [];
  const admin = {
    from: () => ({ select: () => ({ eq: (_c: string, key: string) => ({ maybeSingle: async () => ({ data: { value: key === "vapi_telnyx_credential_id" ? credential : true }, error: null }) }) }) }),
    rpc: async (fn: string, args: Json) => { calls.push([fn, args]); return { data: fn === "zella_test_line_record" ? { e164: args.p_e164, vapi_linked: true, credential_known: true } : null, error: null }; },
  } as unknown as SupabaseClient;
  return { admin, calls };
}
const findLine = (d: ReturnType<typeof ldb>, e = env()) => providerHandlers(d.admin, {}, kit, "admin-user", "zella_owner", { env: e, fetch: onlyFake }).handlers.test_line_find() as Promise<Json>;

Deno.test("test line: found in Vapi by its exact name, recorded with the saved Telnyx key's id", async () => {
  reset(); const d = ldb();
  answer = (m, p) => m === "GET" && p.startsWith("/vapi/phone-number") ? Response.json([
    { id: "pn_other", provider: "telnyx", number: "+14155550100", name: "Some business", credentialId: "cred_tx" },
    { id: "pn_line", provider: "telnyx", number: "+13159161886", name: "Zella Voice test line", credentialId: "cred_tx" }]) : new Response("no", { status: 404 });
  const out = await findLine(d);
  assertEquals(out.e164, "+13159161886");
  assertEquals(d.calls, [["zella_test_line_record", { p_actor: "admin-user", p_e164: "+13159161886", p_vapi_phone_number_id: "pn_line", p_credential_id: "cred_tx" }]]);
  assertEquals(seen.map((x) => x.method), ["GET"]);
});

Deno.test("test line: none, or more than one, with that name is said in words and nothing is recorded", async () => {
  for (const list of [[], [{ id: "a", provider: "telnyx", number: "+13159161886", name: "Zella Voice test line", credentialId: "c" }, { id: "b", provider: "telnyx", number: "+13159161887", name: "Zella Voice test line", credentialId: "c" }]]) {
    reset(); const d = ldb();
    answer = () => Response.json(list);
    const err = await assertRejects(() => findLine(d), InputError);
    assert(err.message.includes("Zella Voice test line"), err.message); assertEquals(d.calls.length, 0);
  }
});

Deno.test("test line: a refusal from the database is said for this screen (not as a number order)", async () => {
  reset();
  const admin = { rpc: async () => ({ data: null, error: { message: "OWNER_REQUIRED" } }), from: () => ({}) } as unknown as SupabaseClient;
  answer = () => Response.json([{ id: "pn_line", provider: "telnyx", number: "+13159161886", name: "Zella Voice test line", credentialId: "c" }]);
  const err = await assertRejects(() => providerHandlers(admin, {}, kit, "admin-user", "read_only_admin", { env: env(), fetch: onlyFake }).handlers.test_line_find() as Promise<unknown>, InputError);
  assertEquals([err.message, (err as InputError).status], ["Only a Zella Voice owner can record the test line.", 403]);
});

Deno.test("test line: without the Vapi key nothing is asked", async () => {
  reset(); const d = ldb();
  const err = await assertRejects(() => findLine(d, env({ VAPI_API_KEY: "" })), InputError);
  assertEquals((err as InputError).status, 409); assertEquals([seen.length, d.calls.length], [0, 0]);
});

Deno.test("a bought number is added to Vapi with the key id learned from the test line when the secret isn't set", async () => {
  reset(); const d = db();
  // the stand-in answers every setting read with true, so the learned id is set through VAPI_TELNYX_CREDENTIAL_ID being empty
  // and the database's vapi_telnyx_credential_id (read by its own key)
  const admin = d.admin as unknown as { from: (t: string) => unknown };
  const orig = admin.from;
  admin.from = (t: string) => t === "platform_settings" ? ({ select: () => ({ eq: (_c: string, key: string) => ({ maybeSingle: async () => ({ data: { value: key === "vapi_telnyx_credential_id" ? "cred_learned" : true }, error: null }) }) }) }) : (orig as (t: string) => unknown)(t);
  await request(d);
  answer = (_m, p) => p === "/telnyx/number_orders" ? Response.json({ data: { id: "ord_1", status: "success", phone_numbers: [{ id: "pn_1", phone_number: "+14155550123" }] } })
    : p === "/vapi/phone-number" ? Response.json({ id: "vapi_1" }) : new Response("no", { status: 404 });
  const { order } = await run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, "zella_owner", env({ VAPI_TELNYX_CREDENTIAL_ID: "" })) as { order: Json };
  assertEquals(order.vapi_phone_number_id, "vapi_1");
  assertEquals((seen.find((x) => x.path === "/vapi/phone-number")!.body as Json).credentialId, "cred_learned");
});

// ---- each business's own messaging profile (owner, 14 Dec 2026), against the fake Telnyx ----
function pdb(opts: { enabled?: boolean; state?: Json; toAttach?: string[]; busy?: boolean; leftOut?: string[]; moved?: string[]; readFails?: boolean; noName?: boolean } = {}) {
  const calls: [string, Json][] = [];
  let row: Json = opts.state ?? { status: "none", profile_id: null };
  // as the database: a claim not finished is held for 5 minutes (PROFILE_BUSY), then taken over; the clock is the fake's
  let now = 0;
  // numbers that left the business (moved, paused or released) after its to_attach was read
  const moved = new Set<string>(opts.moved ?? []);
  const reads: Json[] = [];
  const admin = {
    from: (table: string) => ({ select: () => {
      const f: Json = {};
      const q = {
        eq: (c: string, v: unknown) => { f[c] = v; return q; },
        maybeSingle: async () => table === "businesses" ? { data: opts.noName ? null : { name: "Rivera Plumbing" }, error: null } : { data: { value: opts.enabled ?? true }, error: null },
        limit: async () => {
          reads.push({ table, ...f });
          if (opts.readFails) return { data: null, error: { message: "read failed" } };
          return { data: table === "business_phone_numbers" && f.status === "active" && !moved.has(String(f.e164)) ? [{ id: "bpn_1" }] : [], error: null };
        },
      };
      return q;
    } }),
    rpc: async (fn: string, args: Json) => {
      calls.push([fn, args]);
      if (fn === "zella_messaging_profile_claim") {
        if (opts.busy) return { data: null, error: { message: "PROFILE_BUSY" } };
        if (row.status === "ready") return { data: { state: "ready" }, error: null };
        if (row.claim && now - Number(row.claimedAt) < 5 * 60_000) return { data: null, error: { message: "PROFILE_BUSY" } };
        row = { ...row, status: "creating", claim: "claim-1", claimedAt: now };
        return { data: { state: "claimed", claim: "claim-1", business_name: "Rivera Plumbing", profile_id: row.profile_id }, error: null };
      }
      if (fn === "zella_messaging_profile_finish") {
        row = { ...row, status: args.p_outcome, profile_id: args.p_profile_id ?? row.profile_id, error: args.p_error, claim: null };
        return { data: { status: row.status, error: row.error }, error: null };
      }
      if (fn === "zella_messaging_profile_numbers") return { data: row.status === "ready" ? { ready: true, profile_id: row.profile_id, to_attach: opts.toAttach ?? [] } : { ready: false }, error: null };
      if (fn === "zella_messaging_profile_attached") {
        // as the database records it: only numbers still the business's own active ones; the others are named back
        const left = opts.leftOut ?? [], kept = (args.p_numbers as string[]).filter((e) => !left.includes(e));
        row = { ...row, attached: kept };
        return { data: { numbers_on_profile: kept.length, numbers_left_out: (args.p_numbers as string[]).filter((e) => left.includes(e)) }, error: null };
      }
      if (fn === "zella_messaging_profile_get") return { data: row.status === "none" ? null : { status: row.status, error: row.error ?? null }, error: null };
      return { data: null, error: { message: "unexpected " + fn } };
    },
  } as unknown as SupabaseClient;
  return { admin, calls, row: () => row, later: (ms: number) => { now += ms; }, move: (e164: string) => moved.add(e164), reads };
}
const BIZ = "b1000000-0000-4000-8000-000000000001";
const createProfile = (d: ReturnType<typeof pdb>, e = env()) =>
  providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: e, fetch: onlyFake, timeoutMs: 2000 }).handlers.messaging_profile_create() as Promise<Json>;

Deno.test("messaging profile: without the Telnyx key or with number orders off nothing is sent or recorded", async () => {
  reset(); let d = pdb();
  let err = await assertRejects(() => createProfile(d, env({ TELNYX_API_KEY: "" })), InputError);
  assertEquals((err as InputError).status, 409); assertEquals([seen.length, d.calls.length], [0, 0]);
  d = pdb({ enabled: false });
  err = await assertRejects(() => createProfile(d), InputError);
  assertEquals(err.message, ORDERS_OFF); assertEquals([seen.length, d.calls.length], [0, 0]);
});

Deno.test("messaging profile: made once at Telnyx, US only, its own spend limit, STOP and START replies naming the business", async () => {
  reset(); const d = pdb();
  answer = (m, p) => m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_1" } }, { status: 200 })
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "ar" } }, { status: 200 });
  const out = await createProfile(d);
  assertEquals(out.status, "ready", String(d.row().error));
  const made = seen.filter((s) => s.method === "POST" && s.path === "/telnyx/messaging_profiles");
  assertEquals(made.length, 1);
  const b = made[0].body as Json;
  assertEquals([b.whitelisted_destinations, b.daily_spend_limit_enabled, b.number_pool_settings ?? null, b.smart_encoding, b.webhook_api_version],
    [["US"], true, null, false, "2"]);
  // the whole business id, so two businesses never share a name (CodeAnt on #823: 8 characters can repeat)
  assertEquals(b.name, `Zella Voice: Rivera Plumbing (${BIZ})`);
  const replies = seen.filter((s) => s.path === "/telnyx/messaging_profiles/mp_1/autoresp_configs" && s.method === "POST").map((s) => s.body as Json);
  assertEquals(replies.map((r) => r.op).sort(), ["start", "stop"]);
  for (const r of replies) { assert(String(r.resp_text).startsWith("Rivera Plumbing: "), String(r.resp_text)); assertEquals(r.country_code, "US"); assert(String(r.resp_text).length <= 160); }
  // every word Telnyx reserves for opting out (our rule replaces its own list for the US), and both ways back in
  assertEquals([...replies.find((r) => r.op === "stop")!.keywords as string[]].sort(),
    ["CANCEL", "END", "OPT OUT", "OPT-OUT", "OPTOUT", "QUIT", "REVOKE", "STOP", "STOP ALL", "STOPALL", "UNSUBSCRIBE"]);
  assertEquals([...replies.find((r) => r.op === "start")!.keywords as string[]].sort(), ["START", "UNSTOP"]);
  assertEquals([STOP_WORDS.length, START_WORDS.length], [11, 2]);
  for (const w of [...STOP_WORDS, ...START_WORDS]) assert(w.length >= 1 && w.length <= 20, w);   // Telnyx's limit
  assertEquals(d.row().profile_id, "mp_1");
  for (const s of seen) assertEquals(s.auth, "Bearer test-telnyx");
});

Deno.test("messaging profile: a ready one is never made again", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" } });
  answer = (_m, p) => p.endsWith("/autoresp_configs") ? Response.json({ data: goodRules() }) : new Response("no", { status: 404 });
  const out = await createProfile(d);
  assertEquals(out.status, "ready"); assertEquals(seen.map((x) => [x.method, x.path]), [["GET", "/telnyx/messaging_profiles/mp_1/autoresp_configs"]]);
});

// ---- the replies already on a profile are compared, not only counted (NN-8: a stop rule with only STOP leaves the
// other opt-out words doing nothing at Telnyx, because our rule replaces its own list) ----
const goodRules = (): Json[] => keywordReplies("Rivera Plumbing").map((r) => ({ ...r, id: `ar_${r.op}` }));
const oldRules = (): Json[] => goodRules().map((r) => ({ ...r, keywords: [String(r.op).toUpperCase()] }));
const rulePath = "/telnyx/messaging_profiles/mp_1/autoresp_configs";
const writes = () => seen.filter((x) => x.method !== "GET").map((x) => [x.method, x.path]);

for (const state of ["failed", "ready"]) {
  Deno.test(`messaging profile: a ${state} one whose STOP rule has only STOP is given every word, replacing the rule and never deleting it`, async () => {
    reset(); const d = pdb({ state: { status: state, profile_id: "mp_1" } });
    answer = (m) => m === "GET" ? Response.json({ data: oldRules() }) : Response.json({ data: { id: "ar" } });
    const out = await createProfile(d);
    assertEquals([out.status, out.numbers_error], ["ready", undefined]);
    assertEquals(writes(), [["PUT", `${rulePath}/ar_stop`], ["PUT", `${rulePath}/ar_start`]]);
    assertEquals(seen.filter((x) => x.method === "PUT").map((x) => x.body), keywordReplies("Rivera Plumbing"));
  });
}

Deno.test("messaging profile: a rule with the right words but other words in its reply is updated; the same rule in another order or case is left alone", async () => {
  reset(); let d = pdb({ state: { status: "failed", profile_id: "mp_1" } });
  answer = (m) => m === "GET" ? Response.json({ data: goodRules().map((r) => r.op === "stop" ? { ...r, resp_text: "Bye" } : r) }) : Response.json({ data: { id: "ar" } });
  assertEquals((await createProfile(d)).status, "ready");
  assertEquals(writes(), [["PUT", `${rulePath}/ar_stop`]]);
  reset(); d = pdb({ state: { status: "failed", profile_id: "mp_1" } });
  answer = (m) => m === "GET" ? Response.json({ data: goodRules().map((r) => ({ ...r, keywords: (r.keywords as string[]).map((k) => ` ${k.toLowerCase()}`).reverse() })) }) : new Response("no", { status: 500 });
  assertEquals((await createProfile(d)).status, "ready"); assertEquals(writes(), []);
});

Deno.test("messaging profile: a rule for another country is never taken for the US one", async () => {
  reset(); const d = pdb({ state: { status: "failed", profile_id: "mp_1" } });
  answer = (m) => m === "GET" ? Response.json({ data: goodRules().map((r) => ({ ...r, country_code: "CA" })) }) : Response.json({ data: { id: "ar" } });
  assertEquals((await createProfile(d)).status, "ready");
  assertEquals(writes(), [["POST", rulePath], ["POST", rulePath]]);
});

Deno.test("messaging profile: an update Telnyx refuses, answers unreadably or never answers is failed, never read as done", async () => {
  const bad: [string, () => Response | Promise<Response>][] = [
    ["refused", () => Response.json({ errors: [{ detail: "keyword in use" }] }, { status: 422 })],
    ["unreadable", () => new Response("<html>", { status: 200 })],
    ["no answer", () => new Promise<Response>((r) => setTimeout(() => r(Response.json({ data: {} })), 400))],
  ];
  for (const [what, reply] of bad) {
    reset(); const d = pdb({ state: { status: "failed", profile_id: "mp_1" } });
    answer = (m) => m === "GET" ? Response.json({ data: oldRules() }) : reply();
    const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake, timeoutMs: 100 }).handlers.messaging_profile_create() as Json;
    assertEquals([out.status, d.row().status], ["failed", "failed"], what); assert(String(out.error).length > 10, what);
    if (what === "no answer") await new Promise((r) => setTimeout(r, 450));
  }
  // a rule Telnyx lists without an id can't be updated: said so, nothing guessed
  reset(); const d = pdb({ state: { status: "failed", profile_id: "mp_1" } });
  answer = (m) => m === "GET" ? Response.json({ data: oldRules().map(({ id: _i, ...r }) => r) }) : Response.json({ data: {} });
  assertEquals((await createProfile(d)).status, "failed"); assertEquals(writes(), []);
});

Deno.test("messaging profile: no number goes on a ready profile whose replies couldn't be corrected; said in words", async () => {
  const cases: [string, ReturnType<typeof pdb>, typeof answer][] = [
    ["refused", pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101"] }), (m) => m === "GET" ? Response.json({ data: oldRules() }) : Response.json({ errors: [{ detail: "no" }] }, { status: 422 })],
    ["list refused", pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101"] }), () => new Response("no", { status: 503 })],
    ["name not read", pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101"], noName: true }), () => Response.json({ data: oldRules() })],
  ];
  for (const [what, d, a] of cases) for (const via of ["messaging_profile_create", "messaging_numbers_attach"]) {
    reset(); answer = a;
    const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake }).handlers[via]() as Json;
    assert(String(out.numbers_error).includes("STOP and START"), `${what} ${via}: ${JSON.stringify(out)}`);
    assertEquals([seen.filter((x) => x.path.includes("/phone_numbers")).length, d.row().attached], [0, undefined], `${what} ${via}`);
  }
});

Deno.test("messaging profile: a ready one is never made again, but numbers not on it yet are put on it (CodeAnt on #823)", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101"] });
  answer = (m, p) => p.endsWith("/autoresp_configs") ? Response.json({ data: goodRules() }) : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550101" }] }) : Response.json({ data: {} });
  const out = await createProfile(d);
  assertEquals(out.status, "ready");
  assertEquals(seen.filter((x) => x.path.startsWith("/telnyx/messaging_profiles") && x.method !== "GET").length, 0);
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_1"]]);
  assertEquals([out.numbers_on_profile, d.row().attached], [1, ["+14155550101"]]);
});

// CodeAnt on #823 (sql/zella_messaging_profiles.sql:156): a number that left the business (a number move) after Telnyx
// put it on this profile isn't recorded here; it is named, so the admin puts it on its new business's profile
Deno.test("messaging profile: a number that left the business while it was put on the profile is named, not counted", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101", "+14155550102"], leftOut: ["+14155550102"] });
  answer = withRules((m, p) => m === "GET" && p.startsWith("/telnyx/phone_numbers?")
    ? Response.json({ data: [{ id: p.includes("0101") ? "pn_1" : "pn_2", phone_number: p.includes("0101") ? "+14155550101" : "+14155550102" }] }) : Response.json({ data: {} }));
  const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake }).handlers.messaging_numbers_attach() as Json;
  assertEquals([out.numbers_on_profile, out.numbers_left_business], [1, ["+14155550102"]]);
});

Deno.test("messaging profile: replies refused is failed with the profile kept; the retry adds only what's missing, never a second profile", async () => {
  reset(); const d = pdb();
  // the first run makes the STOP reply and is refused the START one (CodeAnt on #823: the retry recovers from a reply
  // that really was made, not an invented one)
  const made: Json[] = [];
  answer = (m, p, body) => m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_2" } })
    : m === "GET" ? Response.json({ data: made })
    : (body as Json)?.op === "stop" ? (made.push({ ...(body as Json), id: "ar_stop" }), Response.json({ data: { id: "ar_stop" } }))
    : Response.json({ errors: [{ detail: "rule rejected" }] }, { status: 400 });
  const out = await createProfile(d);
  assertEquals(out.status, "failed"); assertEquals(d.row().profile_id, "mp_2");
  assertEquals(made.map((r) => r.op), ["stop"]);
  reset();
  answer = (m, p, body) => m === "GET" ? Response.json({ data: made })
    : p.endsWith("/autoresp_configs") ? (made.push(body as Json), Response.json({ data: { id: "ar" } })) : Response.json({ data: { id: "ar" } });
  const again = await createProfile(d);
  assertEquals(again.status, "ready");
  assertEquals(seen.filter((s) => s.path === "/telnyx/messaging_profiles" && s.method === "POST").length, 0);
  assertEquals(seen.filter((s) => s.method === "POST").map((s) => (s.body as Json).op), ["start"]);
});

Deno.test("messaging profile: Telnyx refusing or not answering is failed, in words; nothing claimed is left open", async () => {
  reset(); let d = pdb();
  answer = (m) => m === "GET" ? Response.json({ data: [] }) : Response.json({ errors: [{ detail: "bad request" }] }, { status: 422 });
  let out = await createProfile(d);
  assertEquals(out.status, "failed"); assert(String(d.row().error).includes("Telnyx refused"));
  // the profile was made, but listing its replies got no answer: failed, the claim released, the profile kept
  reset(); d = pdb();
  answer = (m, p) => m === "GET" && p.startsWith("/telnyx/messaging_profiles?") ? Response.json({ data: [] })
    : m === "POST" ? Response.json({ data: { id: "mp_7" } }) : new Promise<Response>((r) => setTimeout(() => r(Response.json({ data: [] })), 400));
  out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake, timeoutMs: 100 }).handlers.messaging_profile_create() as Json;
  assertEquals(out.status, "failed"); assert(String(d.row().error).includes("never makes a second one"), String(d.row().error));
  assertEquals([d.row().claim, d.row().profile_id], [null, "mp_7"]);
  await new Promise((r) => setTimeout(r, 450));
});

// CodeAnt on #823 (providers.ts:414): a create Telnyx never answered may still be going through, so a retry straight
// away could find no profile by name and make a second one. The claim is kept (5 minutes, as any claim not finished),
// so the retry waits until Telnyx has had time to finish, then finds the profile by its exact name
Deno.test("messaging profile: a create Telnyx never answered keeps the claim, so no retry makes a second profile meanwhile", async () => {
  reset(); const d = pdb();
  answer = (m) => m === "GET" ? Response.json({ data: [] }) : new Promise<Response>((r) => setTimeout(() => r(Response.json({ data: { id: "mp_lost" } })), 400));
  const first = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake, timeoutMs: 100 }).handlers.messaging_profile_create() as Json;
  assertEquals(first.status, "creating"); assert(String(first.error).includes("5 minutes"), String(first.error));
  assertEquals(d.calls.filter(([fn]) => fn === "zella_messaging_profile_finish"), []);
  assertEquals(d.row().status, "creating");
  await new Promise((r) => setTimeout(r, 450));
  // a retry within the 5 minutes is refused as being made, and nothing is sent
  reset(); d.later(60_000);
  const busy = await assertRejects(() => createProfile(d), InputError);
  assertEquals((busy as InputError).status, 409); assertEquals(seen, []);
  // after it, the retry finds the profile Telnyx made and never makes a second one
  reset(); d.later(5 * 60_000);
  const name = `Zella Voice: Rivera Plumbing (${BIZ})`;
  answer = (m, p) => m === "GET" && p.startsWith("/telnyx/messaging_profiles?") ? Response.json({ data: [{ id: "mp_lost", name }] })
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "ar" } });
  const again = await createProfile(d);
  assertEquals(again.status, "ready"); assertEquals(d.row().profile_id, "mp_lost");
  assertEquals(seen.filter((x) => x.method === "POST" && x.path === "/telnyx/messaging_profiles").length, 0);
});

Deno.test("messaging profile: after a lost answer the retry finds the profile Telnyx made by its exact name, never makes a second (CodeAnt on #823)", async () => {
  reset(); const d = pdb();
  // the lookup finds nothing, then the made profile's answer is lost on the way back
  answer = (m) => m === "GET" ? Response.json({ data: [] }) : new Promise<Response>((r) => setTimeout(() => r(Response.json({ data: { id: "mp_lost" } })), 400));
  const first = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake, timeoutMs: 100 }).handlers.messaging_profile_create() as Json;
  assertEquals(first.status, "creating"); assertEquals(d.row().profile_id ?? null, null);
  await new Promise((r) => setTimeout(r, 450));
  reset(); d.later(5 * 60_000);
  const name = `Zella Voice: Rivera Plumbing (${BIZ})`;
  // another business with the same name and the same first 8 characters of its id is never taken for this one
  const twin = `Zella Voice: Rivera Plumbing (${BIZ.slice(0, 8)}-0000-4000-8000-000000000099)`;
  answer = (m, p) => m === "GET" && p.startsWith("/telnyx/messaging_profiles?") ? Response.json({ data: [{ id: "mp_other", name: "Zella Voice: Rivera Plumbing (other)" }, { id: "mp_twin", name: twin }, { id: "mp_lost", name }] })
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "ar" } });
  const again = await createProfile(d);
  assertEquals(again.status, "ready"); assertEquals(d.row().profile_id, "mp_lost");
  const look = seen.find((x) => x.method === "GET" && x.path.startsWith("/telnyx/messaging_profiles?"))!;
  assertEquals(new URLSearchParams(look.path.split("?")[1]).get("filter[name][eq]"), name);
  assertEquals(seen.filter((x) => x.method === "POST" && x.path === "/telnyx/messaging_profiles").length, 0);
});

Deno.test("messaging profile: the name carries the business, so two businesses with one name never share a profile; a name lookup Telnyx refuses sends nothing", async () => {
  reset(); const d = pdb();
  answer = (m, p) => m === "GET" && p.startsWith("/telnyx/messaging_profiles?") ? Response.json({ errors: [{ detail: "down" }] }, { status: 503 }) : Response.json({ data: { id: "x" } });
  const out = await createProfile(d);
  assertEquals(out.status, "failed");
  assertEquals(seen.filter((x) => x.method === "POST").length, 0);
  assert(String(d.row().error).includes("couldn't check"), String(d.row().error));
});

Deno.test("messaging profile: a second click while it's being made says so (409), and nothing is sent", async () => {
  reset();
  const err = await assertRejects(() => createProfile(pdb({ busy: true })), InputError);
  assertEquals([err.message, (err as InputError).status], ["This business's messaging profile is already being made. Check again in a minute.", 409]);
  assertEquals(seen.length, 0);
});

Deno.test("messaging profile: the read needs no keys and never calls Telnyx", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" } });
  const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "read_only_admin", { env: env({ TELNYX_API_KEY: "" }), fetch: onlyFake }).handlers.messaging_profile_get() as Json;
  assertEquals(out.status, "ready"); assertEquals(seen.length, 0); assert(!JSON.stringify(out).includes("mp_1"));
});

// CodeAnt on #823 (textingProfile.js:14): the read says whether anything can be done now (the Telnyx key added, number
// orders on), as booleans only, so the Texting card never offers an action the server refuses
Deno.test("messaging profile: the read says whether Telnyx is connected and number orders are on, never the key", async () => {
  const get = (d: ReturnType<typeof pdb>, e = env()) => providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "read_only_admin", { env: e, fetch: onlyFake }).handlers.messaging_profile_get() as Promise<Json>;
  reset();
  let out = await get(pdb({ state: { status: "ready", profile_id: "mp_1" } }));
  assertEquals([out.telnyx_connected, out.orders_on], [true, true]); assert(!JSON.stringify(out).includes("test-telnyx"));
  out = await get(pdb(), env({ TELNYX_API_KEY: "" }));
  assertEquals([out.status, out.telnyx_connected, out.orders_on], ["none", false, true]);
  out = await get(pdb({ enabled: false, state: { status: "failed", profile_id: null } }));
  assertEquals([out.status, out.telnyx_connected, out.orders_on], ["failed", true, false]);
  assertEquals(seen.length, 0);
});

Deno.test("messaging profile: the business's numbers are put on its profile at Telnyx; one Telnyx doesn't have is left off and named", async () => {
  reset(); const d = pdb({ toAttach: ["+14155550101", "+14155550102"] });
  answer = (m, p) => m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_3" } })
    : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? Response.json({ data: p.includes("14155550101") ? [{ id: "pn_1", phone_number: "+14155550101" }] : [] })
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "x" } });
  const out = await createProfile(d);
  assertEquals(out.status, "ready");
  const patch = seen.filter((x) => x.method === "PATCH");
  assertEquals(patch.map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_3"]]);
  assertEquals(d.row().attached, ["+14155550101"]);
  assertEquals([out.numbers_on_profile, out.numbers_not_found], [1, ["+14155550102"]]);
});

// CodeAnt on #823 (providers.ts:463): a number that leaves the business after its list was read is never put on this
// business's profile: whether it is still the business's own active number is read again just before it is put on
Deno.test("messaging profile: a number that left the business after the list was read is not put on its profile, and is named", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101", "+14155550102"] });
  answer = (m, p) => {
    // the second number moves to another business while Telnyx is looked up
    if (m === "GET" && p.includes("14155550102")) { d.move("+14155550102"); return Response.json({ data: [{ id: "pn_2", phone_number: "+14155550102" }] }); }
    if (m === "GET") return Response.json({ data: [{ id: "pn_1", phone_number: "+14155550101" }] });
    return Response.json({ data: {} });
  };
  const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake }).handlers.messaging_numbers_attach() as Json;
  assertEquals(seen.filter((x) => x.method === "PATCH").map((x) => [x.path, (x.body as Json).messaging_profile_id]), [["/telnyx/phone_numbers/pn_1/messaging", "mp_1"]]);
  assertEquals(d.row().attached, ["+14155550101"]);
  assertEquals([out.numbers_on_profile, out.numbers_left_business], [1, ["+14155550102"]]);
  // the read is this business's own active number, by number
  assertEquals(d.reads.at(-1), { table: "business_phone_numbers", business_id: BIZ, e164: "+14155550102", status: "active" });
});

Deno.test("messaging profile: a number whose business couldn't be read again is named as not checked, never put on", async () => {
  reset(); const d = pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: ["+14155550101"], readFails: true });
  answer = (m) => m === "GET" ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550101" }] }) : Response.json({ data: {} });
  const out = await providerHandlers(d.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake }).handlers.messaging_numbers_attach() as Json;
  assertEquals(seen.filter((x) => x.method === "PATCH").length, 0);
  assertEquals(out.numbers_unchecked, ["+14155550101"]);
});

// CodeAnt on #823 (providers.ts:446): a lookup Telnyx refuses or answers unreadably is never told as "Telnyx doesn't
// have it": that number is named as not checked, and nothing is put on the profile for it
Deno.test("messaging profile: a number whose lookup failed is named as not checked, never as missing", async () => {
  reset(); const d = pdb({ toAttach: ["+14155550101", "+14155550102"] });
  answer = (m, p) => m === "POST" && p === "/telnyx/messaging_profiles" ? Response.json({ data: { id: "mp_4" } })
    : m === "GET" && p.startsWith("/telnyx/phone_numbers?") ? (p.includes("14155550101") ? Response.json({ data: [{ id: "pn_1", phone_number: "+14155550101" }] }) : Response.json({ errors: [{ detail: "down" }] }, { status: 503 }))
    : m === "GET" ? Response.json({ data: [] }) : Response.json({ data: { id: "x" } });
  const out = await createProfile(d);
  assertEquals(out.status, "ready");
  assertEquals([out.numbers_on_profile, out.numbers_not_found ?? null, out.numbers_unchecked], [1, null, ["+14155550102"]]);
  assertEquals(seen.filter((x) => x.method === "PATCH").length, 1);
});

Deno.test("messaging profile: putting numbers on it again needs a ready profile and sends only what's missing", async () => {
  reset(); let d = pdb();
  const attach = (db: ReturnType<typeof pdb>) => providerHandlers(db.admin, { businessId: BIZ }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake }).handlers.messaging_numbers_attach() as Promise<Json>;
  const err = await assertRejects(() => attach(d), InputError);
  assert(err.message.includes("messaging profile"), err.message); assertEquals(seen.length, 0);
  d = pdb({ state: { status: "ready", profile_id: "mp_1" }, toAttach: [] });
  answer = withRules(() => new Response("no", { status: 500 }));
  const out = await attach(d);
  assertEquals([out.numbers_on_profile, out.numbers_error], [undefined, undefined]); assertEquals(seen.map((x) => x.method), ["GET"]);
});

// Owner, 14 Dec 2026: the setup panel reads only its business's orders, so its open purchase never drops out behind 50
// newer orders of other businesses (sql/zella_number_orders_per_business.sql)
Deno.test("the overview for one business asks the database for that business's orders only", async () => {
  reset(); const d = db();
  await run(d, "provider_overview", { businessId: BIZ }, "platform_operations");
  assertEquals(d.calls.filter(([fn]) => fn === "zella_number_orders_list").map(([, a]) => a), [{ p_actor: "admin-user", p_limit: 50, p_business: BIZ }]);
  assertEquals(seen.length, 0);
});

Deno.test("the overview without a business is as before: the business is not sent at all", async () => {
  reset(); const d = db();
  await run(d, "provider_overview", {}, "platform_operations");
  await run(d, "provider_overview", { businessId: null }, "platform_operations");
  assertEquals(d.calls.map(([, a]) => a), [{ p_actor: "admin-user", p_limit: 50 }, { p_actor: "admin-user", p_limit: 50 }]);
});

// CodeAnt on #832: a business that is sent but isn't an id (empty, only spaces, not text) is refused, never read as no
// business, which would return every business's orders
Deno.test("a business sent empty, as spaces or not as text is refused, never read as all businesses", async () => {
  for (const businessId of ["", "   ", 42, true, {}, [BIZ]]) {
    reset(); const d = db();
    const e = await assertRejects(() => run(d, "provider_overview", { businessId }, "platform_operations"), InputError) as InputError;
    assertEquals([e.message, e.status, d.calls.length], ["That business wasn't found.", 400, 0], String(JSON.stringify(businessId)));
  }
});

Deno.test("a business that doesn't exist is refused in words, not shown as an empty list", async () => {
  reset(); const d = db({ refuse: "BUSINESS_NOT_FOUND" });
  const e = await assertRejects(() => run(d, "provider_overview", { businessId: BIZ }, "platform_operations"), InputError) as InputError;
  assertEquals([e.message, e.status], ["That business wasn't found.", 404]);
});

Deno.test("a business that isn't an id is refused before the database is asked", async () => {
  reset(); const d = db();
  const e = await assertRejects(() => run(d, "provider_overview", { businessId: "not-a-business" }, "platform_operations"), InputError) as InputError;
  assertEquals([e.message, e.status, d.calls.length], ["That business wasn't found.", 400, 0]);
});

// Owner, 14 Dec 2026: one open main number order per business, and the plan's number allowance, in plain words
Deno.test("a second open main number order is refused in its own words, not as an open order for the number", async () => {
  reset(); const d = db({ refuse: "BUSINESS_MAIN_ORDER_OPEN" });
  const e = await assertRejects(() => request(d), InputError) as InputError;
  assertEquals([e.message, e.status, seen.length], ["This business already has an open order for its main number. Wait for it to finish or cancel it first. An extra number is ordered with the extra phone number add-on.", 409, 0]);
});

Deno.test("a number beyond the plan is refused when asked, approved or about to be bought, and nothing is sent", async () => {
  const words = "This business's plan has no room for another phone number. Add the extra phone number add-on or move the business to a bigger plan, then ask again.";
  reset(); let d = db({ refuse: "PHONE_NUMBER_LIMIT_REACHED" });
  let e = await assertRejects(() => request(d), InputError) as InputError;
  assertEquals([e.message, e.status], [words, 409]);
  reset(); d = db({ refuse: "PHONE_NUMBER_LIMIT_REACHED" });
  d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "requested" });
  e = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }), InputError) as InputError;
  assertEquals([e.message, e.status, seen.length], [words, 409, 0]);
});

// ---- the Numbers page's purchase, answer lost (D-356): the same one path as the signup worker (telnyxNumbers_test.ts),
// with a fake Telnyx that, as documented, makes a second order for a second POST
import { checkPurchases, makeSend, providerConfig } from "../_shared/telnyxNumbers.ts";
import { fakeAttempts, fakeTelnyx } from "../_shared/telnyxTestKit.ts";
const purchase = async (o: Parameters<typeof fakeTelnyx>[0], twice = false) => {
  reset(); const d = db(); await request(d); const t = fakeTelnyx(o); const at = fakeAttempts({ id: "o1", e164: "+14155550123" });
  // the page's own function over HTTP, answered by the stateful fake; a lost answer is a request that never answers
  answer = async (m, p) => { const last = seen[seen.length - 1];
    try { const r = await t.send(p.startsWith("/telnyx") ? "telnyx" : "vapi", p.replace(/^\/(telnyx|vapi)/, ""), { method: m, body: last.body ? JSON.stringify(last.body) : undefined }); return Response.json(r.body, { status: r.status }); }
    catch { return await new Promise<Response>((ok) => setTimeout(() => ok(new Response("late", { status: 504 })), 400)); } };
  const rpc = d.admin.rpc.bind(d.admin) as unknown as (fn: string, a: Json) => Promise<unknown>;
  (d.admin as unknown as { rpc: unknown }).rpc = async (fn: string, a: Json) => {
    if (!/attempt|check|settle/.test(fn)) { if (fn === "zella_number_order_claim" || fn === "zella_number_order_finish") { const r = await rpc(fn, a); at.st.order.status = d.orders.get("o1")!.status; return r; } return await rpc(fn, a); }
    d.calls.push([fn, a]);
    try { const data = await at.rpc(fn, a); if (at.st.order.status !== "placing") Object.assign(d.orders.get("o1")!, at.st.order); return { data, error: null }; } catch (e) { return { data: null, error: { message: (e as Error).message } }; }
  };
  const approve = () => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }, "zella_owner", env(), 150) as Promise<{ order: Json }>;
  const answers = await Promise.allSettled(twice ? [approve(), approve()] : [approve()]);
  const checks = async (mins: number) => { const cfg = providerConfig(env()); void makeSend; for (let m = 0; m < mins && at.st.order.status === "placing"; m++) { at.st.now += 60; await checkPurchases(t.send, cfg, () => Promise.resolve("cred_test"), at.rpc); } };
  return { d, t, at, answers, checks };
};
Deno.test("Numbers page: the POST times out but the order exists: said as being checked, then adopted, one order", async () => {
  const k = await purchase({ posts: ["made_then_lost"] });
  const first = (k.answers[0] as PromiseFulfilledResult<{ order: Json; checking?: boolean }>).value;
  assertEquals([first.order.status, first.checking, k.t.posted()], ["placing", true, 1]);
  assertEquals(k.d.calls.map(([f]) => f).filter((f) => /claim|start|unresolved|finish/.test(f)), ["zella_number_order_claim", "zella_number_order_attempt_start", "zella_number_order_attempt_unresolved"]);
  await k.checks(5);
  assertEquals([k.at.st.order.status, k.at.st.order.provider_order_id, k.t.orders.length, k.t.posted()], ["completed", "ord-1", 1, 1]);
});
Deno.test("Numbers page: the order appears only on a later check: still one order", async () => {
  const k = await purchase({ posts: ["made_then_lost"], hiddenFor: 3 }); await k.checks(60);
  assertEquals([k.at.st.order.status, k.t.orders.length, k.t.posted()], ["completed", 1, 1]);
});
Deno.test("Numbers page: approved twice at once, and again while unresolved: one POST", async () => {
  const k = await purchase({ posts: ["made_then_lost"] }, true);
  assertEquals(k.t.posted(), 1);
  await assertRejects(() => run(k.d, "number_order_decide", { id: "o1", approve: true, reason: "Again", confirm: "+14155550123" }), InputError);
  assertEquals(k.t.posted(), 1);
});
Deno.test("Numbers page: the lookup fails: no second order, one alert, a person decides", async () => {
  const k = await purchase({ posts: ["lost"], lookup: "fails" }); await k.checks(120);
  assertEquals([k.at.st.order.status, k.t.posted(), k.at.st.alerts], ["needs_check", 1, 1]);
});
Deno.test("Numbers page: confirmed absent after the wait: exactly one new order", async () => {
  const k = await purchase({ posts: ["lost", "ok"] }); await k.checks(20);
  assertEquals(k.t.posted(), 1); await k.checks(60);
  assertEquals([k.at.st.order.status, k.t.orders.length, k.t.posted()], ["completed", 1, 2]);
});
Deno.test("Numbers page: the function dies between the POST and saving: the check adopts the order", async () => {
  const k = await purchase({ posts: ["made_then_lost"] });
  k.at.st.a!.seen = null; k.at.st.a!.next = k.at.st.now + 120;   // as if nothing after the POST was written
  await k.checks(10);
  assertEquals([k.at.st.order.status, k.t.orders.length, k.t.posted()], ["completed", 1, 1]);
});

Deno.test({ name: "stop the fakes", fn: async () => { await fake.shutdown(); }, sanitizeOps: false, sanitizeResources: false });

// Owner, 15 Dec 2026 ("Do it as recommended"): a second main number while the business has one is approved and bought
// only as a replacement, asked for with a reason; the Numbers page passes both, and every refusal is in plain words
Deno.test("a replacement is asked for with its reason; a plain purchase sends neither", async () => {
  reset(); let d = db();
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", businessId: "b1000000-0000-4000-8000-000000000001", reason: "New number",
    confirm: "BUY", key: KEY, replacement: true, replacementReason: "  The old number gets spam calls  " });
  const a = d.calls[0][1];
  assertEquals([a.p_replacement, a.p_replacement_reason], [true, "The old number gets spam calls"]);
  reset(); d = db();
  await request(d);
  assertEquals(["p_replacement" in d.calls[0][1], "p_replacement_reason" in d.calls[0][1]], [false, false]);
  // only a real true marks a replacement; a reason without it is not sent
  reset(); d = db();
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New number", confirm: "BUY", key: KEY, replacement: "true", replacementReason: "Spam calls" });
  assertEquals(["p_replacement" in d.calls[0][1], "p_replacement_reason" in d.calls[0][1]], [false, false]);
  // a reason too long is passed on whole, so the database refuses it rather than a cut one being saved
  reset(); d = db();
  await run(d, "number_order_request", { kind: "purchase", e164: "+14155550123", reason: "New number", confirm: "BUY", key: KEY, replacement: true, replacementReason: "x".repeat(301) });
  assertEquals(String(d.calls[0][1].p_replacement_reason).length, 301);
});

Deno.test("the business's own number, and a replacement without its reason, are refused in plain words", async () => {
  const cases: [string, string, number][] = [
    ["BUSINESS_HAS_MAIN_NUMBER", "This business already has its own number. To buy another main number, ask again as a replacement of its number, with the reason.", 409],
    ["REPLACEMENT_REASON_REQUIRED", "Say why the business's number is being replaced, in 5 to 300 characters.", 400],
    ["REPLACEMENT_MAIN_ONLY", "Only the business's own main number can be replaced. Extra and location numbers are ordered as they are.", 400],
  ];
  for (const [code, words, status] of cases) {
    reset(); const d = db({ refuse: code });
    const e = await assertRejects(() => request(d), InputError) as InputError;
    assertEquals([e.message, e.status], [words, status]);
  }
  reset(); const d = db({ refuse: "BUSINESS_HAS_MAIN_NUMBER" });
  d.orders.set("o1", { id: "o1", kind: "purchase", e164: "+14155550123", status: "requested" });
  const e = await assertRejects(() => run(d, "number_order_decide", { id: "o1", approve: true, reason: "Approved", confirm: "+14155550123" }), InputError) as InputError;
  assertEquals([e.message, seen.length], [cases[0][1], 0]);
});

// CodeAnt on #823 (providers.ts:377): a business id must be a real UUID, not any 36 hex digits and hyphens, so a
// malformed one is refused in words before anything reaches the database or Telnyx
Deno.test("messaging profile actions refuse a malformed business id before anything is read or sent", async () => {
  for (const bad of ["-".repeat(36), "b1000000-0000-4000-8000-00000000000-", "b10000000000-4000-8000-0000000000001"]) {
    for (const action of ["messaging_profile_create", "messaging_numbers_attach", "messaging_profile_get"]) {
      reset(); const d = pdb();
      const h = providerHandlers(d.admin, { businessId: bad }, kit, "admin-user", "zella_owner", { env: env(), fetch: onlyFake, timeoutMs: 2000 }).handlers as Record<string, () => Promise<unknown>>;
      const err = await assertRejects(() => h[action](), InputError);
      assertEquals([err.message, seen.length, d.calls.length], ["Choose a business first.", 0, 0], `${action} ${bad}`);
    }
  }
});
