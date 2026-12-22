// signup-check with the database, auth and Cloudflare Turnstile mocked: no real call leaves the test.
//   cd web/supabase/functions/signup-check && deno test --no-lock --allow-env
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle } from "./index.ts";

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
const realFetch = globalThis.fetch;
type Call = { url: string; method: string; headers: Record<string, string>; body: string };
type World = { live?: boolean; limit?: boolean | null; exists?: boolean | "RATE_LIMITED"; captcha?: boolean; user?: number;
  hostname?: unknown; action?: unknown; hosts?: string | null };
const j = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status });

function mock(w: World, fn: (calls: Call[]) => Promise<void>, secret: string | null = "ts-secret") {
  return async () => {
    const hosts = w.hosts === undefined ? "app.example.com" : w.hosts;
    if (hosts === null) Deno.env.delete("TURNSTILE_HOSTNAMES"); else Deno.env.set("TURNSTILE_HOSTNAMES", hosts);
    const calls: Call[] = [];
    if (secret) Deno.env.set("TURNSTILE_SECRET_KEY", secret); else Deno.env.delete("TURNSTILE_SECRET_KEY");
    globalThis.fetch = (async (input: string | URL, init: RequestInit = {}) => {
      const url = String(input);
      const c = { url, method: init.method ?? "GET", headers: (init.headers ?? {}) as Record<string, string>, body: typeof init.body === "string" ? init.body : "" };
      calls.push(c);
      if (url.endsWith("/rpc/zella_rate_limit")) return j(w.limit === undefined ? true : w.limit);
      if (url.endsWith("/rpc/zella_setting")) {
        const k = JSON.parse(c.body).p_key;
        return j(k === "self_signup_live" ? (w.live ?? true) : k === "signup_calls_consent" ? { version: "c1", text: "I understand." } : null);
      }
      if (url.startsWith("https://challenges.cloudflare.com/")) return j({ success: w.captcha ?? true,
        hostname: "hostname" in w ? w.hostname : "app.example.com", action: "action" in w ? w.action : "signup_email" });
      if (url.endsWith("/rpc/zella_signup_email_exists")) return w.exists === "RATE_LIMITED" ? j({ message: "RATE_LIMITED" }, 400) : j(w.exists ?? false);
      if (url === "http://db.test/auth/v1/user") return w.user ? j({}, w.user) : j({ id: "u1" });
      if (url.includes("/rest/v1/pricing_catalog_versions")) return j([{ version: "v12" }]);
      if (url.includes("/rest/v1/pricing_plans")) return j([
        { plan_code: "plan_nova", tier: "nova", name: "Nova", sort_order: 2, priced_per_business: false, monthly_price_cents: 49900, yearly_price_cents: 499000, setup_fee_cents: 34900 },
        { plan_code: "plan_custom", tier: "custom", name: "Custom", sort_order: 4, priced_per_business: true, monthly_price_cents: 249900, yearly_price_cents: null, setup_fee_cents: 0 }]);
      if (url.includes("/rest/v1/pricing_plan_limits")) return j([{ plan_code: "plan_nova", limit_key: "minutes", value: 600, unlimited: false }]);
      if (url.includes("/rest/v1/pricing_addons")) return j([{ addon_code: "recordings", kind: "service", name: "Call recordings", sort_order: 1, price_cents: 1900, billing: "monthly" }]);
      if (url.includes("/rest/v1/pricing_addon_plans")) return j([{ addon_code: "recordings", plan_code: "plan_nova", availability: "price", price_cents: 1900 }]);
      if (url.includes("/rest/v1/industries")) return j([{ id: "i1", name: "Plumbing", regulated: false, launch_state: "launched" }, { id: "i2", name: "Dental", regulated: true, launch_state: "launched" }]);
      if (url.endsWith("/rpc/zella_voice_choices")) return j([{ id: "v1", name: "Marissa", provider: "cartesia", language: "en", gender: "female", secret: "x" }]);
      return j({ unexpected: url }, 599);
    }) as typeof fetch;
    try { await fn(calls); } finally { globalThis.fetch = realFetch; Deno.env.delete("TURNSTILE_SECRET_KEY"); Deno.env.delete("TURNSTILE_HOSTNAMES"); }
  };
}
const call = (body: unknown, auth: string | null = null) => handle(new Request("http://fn/signup-check", { method: "POST", body: JSON.stringify(body),
  headers: { "content-type": "application/json", "cf-connecting-ip": "203.0.113.7", ...(auth ? { authorization: auth } : {}) } }));

Deno.test("available: the switch, for anyone", mock({ live: false }, async () => {
  assertEquals(await (await call({ action: "available" })).json(), { ok: true, available: false });
}));

Deno.test("while sign-up is off, the email check and the catalog answer not available", mock({ live: false }, async (calls) => {
  assertEquals((await (await call({ action: "email_exists", email: "a@b.co", captcha_token: "t" })).json()).state, "not_available");
  assertEquals(calls.some((c) => c.url.endsWith("zella_signup_email_exists")), false);
}));

Deno.test("an existing email: the bot check first, then only the boolean", mock({ exists: true }, async (calls) => {
  const r = await call({ action: "email_exists", email: "  Alex@Example.com ", captcha_token: "tok" });
  assertEquals(await r.json(), { ok: true, exists: true });
  const ts = calls.findIndex((c) => c.url.startsWith("https://challenges.cloudflare.com/"));
  const db = calls.findIndex((c) => c.url.endsWith("zella_signup_email_exists"));
  assert(ts >= 0 && db > ts);
  assertEquals(JSON.parse(calls[db].body), { p_email: "alex@example.com", p_ip: "203.0.113.7" });
  assertEquals(calls[db].headers.Authorization, "Bearer server-key");
}));

Deno.test("a failed bot check never reaches the database", mock({ captcha: false }, async (calls) => {
  const r = await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" });
  assertEquals(r.status, 400);
  assertEquals((await r.json()).error, "captcha_failed");
  assertEquals(calls.some((c) => c.url.endsWith("zella_signup_email_exists")), false);
}));

// audit C1: success alone proves only that somebody solved a check for this widget, not where or for what
for (const [name, w] of [
  ["another site", { hostname: "evil.example" }], ["a subdomain of ours", { hostname: "x.app.example.com" }],
  ["a name that only ends like ours", { hostname: "evilapp.example.com" }], ["no hostname", { hostname: undefined }], ["a hostname that isn't text", { hostname: ["app.example.com"] }],
  ["another action", { action: "login" }], ["no action", { action: undefined }], ["an empty action", { action: "" }],
] as [string, World][]) {
  Deno.test(`a solved bot check from ${name} is refused and never reaches the database`, mock({ exists: true, ...w }, async (calls) => {
    const r = await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" });
    assertEquals(r.status, 400);
    assertEquals(await r.json(), { ok: false, error: "captcha_failed" });
    assertEquals(calls.some((c) => c.url.endsWith("zella_signup_email_exists")), false);
  }));
}

Deno.test("the allowed addresses: several, spaces and capitals are fine", mock({ hosts: " crm.example.com, App.Example.com ,", exists: true }, async () => {
  assertEquals(await (await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" })).json(), { ok: true, exists: true });
}));

for (const [name, hosts] of [["not set", null], ["empty", ""], ["only commas", " , ,"], ["a wildcard", "*"], ["a wildcard subdomain", "*.example.com"], ["a full address", "https://app.example.com/signup"]] as [string, string | null][]) {
  Deno.test(`allowed addresses ${name}: not available, no token spent, no lookup`, mock({ hosts, exists: true }, async (calls) => {
    const r = await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" });
    assertEquals(r.status, 200);
    assertEquals(await r.json(), { ok: false, state: "not_available" });
    assertEquals(calls.some((c) => c.url.startsWith("https://challenges") || c.url.endsWith("zella_signup_email_exists")), false);
  }));
}

Deno.test("no bot check secret: not available, so the screen goes straight to the code", mock({}, async (calls) => {
  assertEquals((await (await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" })).json()).state, "not_available");
  assertEquals(calls.some((c) => c.url.endsWith("zella_signup_email_exists")), false);
}, null));

Deno.test("the database's per email limit comes back as rate limited", mock({ exists: "RATE_LIMITED" }, async () => {
  assertEquals((await call({ action: "email_exists", email: "a@b.co", captcha_token: "tok" })).status, 429);
}));

Deno.test("the per IP limit stops everything", mock({ limit: false }, async (calls) => {
  assertEquals((await call({ action: "available" })).status, 429);
  assertEquals(calls.some((c) => c.url.endsWith("zella_setting")), false);
}));

Deno.test("a bad email is refused without any lookup", mock({}, async (calls) => {
  assertEquals((await call({ action: "email_exists", email: "not an email", captcha_token: "t" })).status, 400);
  assertEquals(calls.some((c) => c.url.startsWith("https://challenges")), false);
}));

Deno.test("catalog: signed in only", mock({}, async () => {
  assertEquals((await call({ action: "catalog" })).status, 401);
  assertEquals((await call({ action: "catalog" }, "Bearer server-key")).status, 401);
}));

Deno.test("catalog: plans without Custom, add-ons per plan, industries open or not, voices without extra fields", mock({}, async () => {
  const b = await (await call({ action: "catalog" }, "Bearer user-jwt")).json();
  assertEquals(b.ok, true);
  assertEquals(b.catalog.version, "v12");
  assertEquals(b.catalog.plans.map((p: { tier: string }) => p.tier), ["nova"]);
  assertEquals(b.catalog.plans[0].limits, { minutes: 600 });
  assertEquals(b.catalog.plans[0].addons, [{ code: "recordings", name: "Call recordings", availability: "price", price_cents: 1900 }]);
  assertEquals(b.industries, [{ id: "i1", name: "Plumbing", open: true }, { id: "i2", name: "Dental", open: false }]);
  assertEquals(Object.keys(b.voices[0]).sort(), ["gender", "id", "language", "name", "provider"]);
  assertEquals(b.calls_consent, { version: "c1", text: "I understand." });
}));

Deno.test("an unknown action is refused", mock({}, async () => {
  assertEquals((await call({ action: "whoami" })).status, 400);
}));
