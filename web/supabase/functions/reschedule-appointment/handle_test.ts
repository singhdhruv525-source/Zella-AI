// reschedule-appointment with the database mocked: the rate limit counter fails closed (security audit M10) and the
// visitor address is the platform's, not the caller-written first X-Forwarded-For value.
import { assertEquals } from "jsr:@std/assert@1";
import { handler } from "./index.ts";

Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
const TOKEN = "a".repeat(64);
const realFetch = globalThis.fetch;
async function run(limit: (key: string, max: number) => Response, headers: Record<string, string> = {}, body: Record<string, unknown> = { action: "confirm", start: "2026-12-01T15:00:00Z" }) {
  const keys: string[] = []; let lookups = 0; const rpcs: { name: string; args: unknown }[] = [];
  globalThis.fetch = (async (url: string | URL | Request, init: RequestInit = {}) => {
    const u = String(url instanceof Request ? url.url : url);
    if (u.endsWith("/rpc/zella_rate_limit")) { const b = JSON.parse(String(init.body)); keys.push(b.p_key); return limit(b.p_key, b.p_max); }
    lookups++; rpcs.push({ name: u.split("/rpc/")[1] ?? u, args: JSON.parse(String(init.body ?? "null")) }); return new Response(JSON.stringify({ ok: true }), { status: 200, headers: { "content-type": "application/json" } });
  }) as typeof fetch;
  try {
    const r = await handler(new Request("http://fn/reschedule-appointment", { method: "POST", body: JSON.stringify({ token: TOKEN, ...body }), headers: { "content-type": "application/json", origin: "https://app.zellavoice.com", ...headers } }));
    return { status: r.status, keys, lookups, rpcs };
  } finally { globalThis.fetch = realFetch; }
}
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { "content-type": "application/json" } });

Deno.test("a counter that can't be checked refuses instead of letting the request through", async () => {
  const r = await run(() => json({ message: "boom" }, 500));
  assertEquals([r.status, r.lookups], [503, 0]);
});
Deno.test("an over the limit visitor gets 429 and nothing runs", async () => {
  const r = await run(() => json(false));
  assertEquals([r.status, r.lookups], [429, 0]);
});
Deno.test("the visitor key is the platform address, whatever the caller writes first", async () => {
  const a = await run(() => json(true), { "x-forwarded-for": "1.1.1.1, 203.0.113.7" });
  const b = await run(() => json(true), { "x-forwarded-for": "9.9.9.9, 203.0.113.7" });
  assertEquals([a.status, a.keys[0], b.keys[0]], [200, "resched:ip:203.0.113.7", "resched:ip:203.0.113.7"]);
});

// the Confirm and Cancel buttons from confirmation and reminder emails (sql/zella_email_action_buttons.sql)
Deno.test("email buttons: confirm and cancel go to the database's rule, counted as changes", async () => {
  const c = await run(() => json(true), {}, { action: "attend_confirm" });
  const x = await run(() => json(true), {}, { action: "attend_cancel" });
  assertEquals([c.status, c.rpcs[0], c.keys[1]], [200, { name: "zella_reschedule_attend", args: { p_token: TOKEN, p_action: "confirm" } }, `resched:token:${TOKEN.slice(0, 16)}`]);
  assertEquals([x.status, x.rpcs[0]], [200, { name: "zella_reschedule_attend", args: { p_token: TOKEN, p_action: "cancel" } }]);
});
Deno.test("email buttons: the stricter limit for changes applies to them", async () => {
  const maxes: number[] = [];
  const r = await run((_k, max) => { maxes.push(max); return json(true); }, {}, { action: "attend_cancel" });
  const look: number[] = [];
  await run((_k, max) => { look.push(max); return json(true); }, {}, { action: "lookup" });
  assertEquals([r.status, maxes, look], [200, [60, 10], [60, 40]]);
});
Deno.test("email buttons: an unknown action is a lookup, never a change", async () => {
  const r = await run(() => json(true), {}, { action: "attend_delete" });
  assertEquals(r.rpcs[0].name, "zella_reschedule_lookup");
});

// PRV-7, BE-7: a database refusal is logged by its code only, never its message or details (they can quote row values)
Deno.test("a database error is logged by its code, never by message text that can hold customer details", async () => {
  const logged: unknown[][] = []; const realError = console.error;
  console.error = (...args: unknown[]) => { logged.push(args); };
  globalThis.fetch = (async (url: string | URL | Request) => {
    const u = String(url instanceof Request ? url.url : url);
    if (u.endsWith("/rpc/zella_rate_limit")) return json(true);
    return json({ code: "23505", message: "Key (phone)=(+15555550100) already exists", details: "owner@example.com", hint: null }, 409);
  }) as typeof fetch;
  try {
    const r = await handler(new Request("http://fn/reschedule-appointment", { method: "POST", body: JSON.stringify({ token: TOKEN, action: "lookup" }), headers: { "content-type": "application/json" } }));
    assertEquals(r.status, 500);
    const text = JSON.stringify(logged);
    assertEquals([text.includes("+15555550100"), text.includes("owner@example.com"), text.includes("23505")], [false, false, true]);
  } finally { globalThis.fetch = realFetch; console.error = realError; }
});
