import { callerAddress, createRefusalGate, hasCredential } from "./gate.ts";

function eq(a: unknown, b: unknown, m: string) { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(m + ": " + JSON.stringify(a) + " !== " + JSON.stringify(b)); }

Deno.test("a request with no Vapi credential is known before any database call", () => {
  eq(hasCredential({}), false, "no headers");
  eq(hasCredential({ "x-signature": "abc" }), false, "a signature without its timestamp");
  eq(hasCredential({ "x-timestamp": "1" }), false, "a timestamp alone");
  eq(hasCredential({ "x-signature": "abc", "x-timestamp": "1" }), true, "HMAC pair");
  eq(hasCredential({ authorization: "Bearer x" }), true, "bearer");
  eq(hasCredential({ authorization: "" }), false, "empty authorization");
});

Deno.test("an address that keeps failing is refused without a database call until its minute is over", () => {
  const g = createRefusalGate({ maxFailures: 3, windowMs: 60_000 });
  const t0 = 1_000_000;
  for (let i = 0; i < 3; i++) { eq(g.allow("203.0.113.9", t0 + i), true, "still allowed " + i); g.failed("203.0.113.9", t0 + i); }
  eq(g.allow("203.0.113.9", t0 + 10), false, "fourth refused");
  eq(g.allow("198.51.100.7", t0 + 10), true, "another address is not affected");
  eq(g.allow("203.0.113.9", t0 + 60_001), true, "a new minute starts again");
});

Deno.test("passing requests never count, so Vapi's real calls are never limited", () => {
  const g = createRefusalGate({ maxFailures: 1, windowMs: 60_000 });
  for (let i = 0; i < 1000; i++) eq(g.allow("203.0.113.9", i), true, "allowed " + i);
});

Deno.test("a refusal is recorded once per address a minute, so junk can't flood the refusal count", () => {
  const g = createRefusalGate({ maxFailures: 100, windowMs: 60_000 });
  eq(g.failed("203.0.113.9", 0), true, "first refusal recorded");
  eq(g.failed("203.0.113.9", 5), false, "second in the minute not recorded");
  eq(g.failed("198.51.100.7", 5), true, "another address recorded");
  eq(g.failed("203.0.113.9", 60_001), true, "recorded again in a new minute");
});

Deno.test("an unknown address is never blocked (it could be shared with Vapi), only its refusal records are limited", () => {
  const g = createRefusalGate({ maxFailures: 2, windowMs: 60_000, maxKeys: 10 });
  eq(g.failed(null, 0), true, "first unknown refusal recorded");
  eq(g.failed(null, 1), false, "second not recorded");
  g.failed(null, 2); g.failed(null, 3);
  eq(g.allow(null, 4), true, "never blocked without a known address");
});

Deno.test("memory stays bounded", () => {
  const g = createRefusalGate({ maxFailures: 2, windowMs: 60_000, maxKeys: 10 });
  for (let i = 0; i < 50; i++) g.failed("10.0.0." + i, 3);
  eq(g.size() <= 10, true, "at most maxKeys counters kept");
});

Deno.test("the endpoint runs the filter and the credential check before the body is read and before any database call", async () => {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  const at = (s: string) => { const i = src.indexOf(s); if (i < 0) throw new Error("missing: " + s); return i; };
  const allow = at("if (!gate.allow(ip, Date.now()))");
  at("const ip = callerAddress(req.headers);");
  const noCred = at("if (!hasCredential(headers))");
  const body = at("raw = await readBodyLimited(req, MAX_BODY, BODY_MS)");
  at("gate.failed(ip, Date.now());\n    return respond({ error: \"Bad request\" }, 400, t, started, \"bad_body\")");
  const dbAuth = at('call(db, "zella_vapi_authenticate"');
  if (!(allow < body && noCred < body && body < dbAuth)) throw new Error("the filter runs too late");
  at("if (gate.failed(ip, Date.now())) recordRefusal(");
});

Deno.test("the address used for blocking is only the one Cloudflare sets, never one the caller can write", () => {
  eq(callerAddress(new Headers({ "cf-connecting-ip": "203.0.113.9" })), "203.0.113.9", "cloudflare");
  eq(callerAddress(new Headers({ "x-forwarded-for": "203.0.113.9" })), null, "forwarded-for alone is not trusted here");
  eq(callerAddress(new Headers({ "cf-connecting-ip": "not an ip" })), null, "garbage");
  eq(callerAddress(new Headers()), null, "none");
});

Deno.test("when memory is full, blocked addresses stay blocked and new ones are simply not tracked", () => {
  const g = createRefusalGate({ maxFailures: 2, windowMs: 60_000, maxKeys: 3 });
  g.failed("203.0.113.1", 0); g.failed("203.0.113.1", 1);
  eq(g.allow("203.0.113.1", 2), false, "blocked");
  g.failed("203.0.113.2", 3); g.failed("203.0.113.3", 4);
  eq(g.failed("203.0.113.4", 5), false, "a new address while full is not recorded");
  eq(g.allow("203.0.113.1", 6), false, "still blocked after the map filled");
  eq(g.size(), 3, "nothing cleared");
  eq(g.failed("203.0.113.4", 60_001), true, "after the minute, old counters make room");
});
