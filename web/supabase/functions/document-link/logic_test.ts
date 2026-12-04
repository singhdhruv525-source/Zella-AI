// deno test --no-lock web/supabase/functions/document-link/logic_test.ts   (no network: the database is stubbed)
import { assertEquals } from "jsr:@std/assert@1";
import { open, parse, type Deps } from "./logic.ts";

const DOC = "0a1b2c3d-0000-4000-8000-000000000009", CODE = "a".repeat(64);
const body = (o: unknown) => JSON.stringify(o);
function deps(answer: { data?: unknown; error?: { message: string } | null }, limit: "ok" | "limited" | "unavailable" = "ok") {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const d: Deps = { rpc: (fn, args) => { calls.push({ fn, args }); return Promise.resolve({ data: answer.data ?? null, error: answer.error ?? null }); },
    limit: () => Promise.resolve(limit), ip: "203.0.113.9" };
  return { d, calls };
}
const good = { kind: "receipt", ref: "RC 2026 0207", facts: { amountCents: 8900 }, business: { name: "Harbor Hair Studio" }, linkExpires: "Dec 9, 2026", extra: "never sent" };

Deno.test("a good link returns the document's facts only", async () => {
  const { d, calls } = deps({ data: good });
  const a = await open("POST", body({ document: DOC, token: CODE }), d);
  assertEquals(a.status, 200);
  assertEquals(a.body, { ok: true, document: { kind: "receipt", ref: "RC 2026 0207", facts: { amountCents: 8900 }, business: { name: "Harbor Hair Studio" }, linkExpires: "Dec 9, 2026" } });
  assertEquals(calls, [{ fn: "zella_document_open", args: { p_document: DOC, p_token: CODE } }]);
});

Deno.test("expired, tampered, another business's or another document's link: refused, with no internals", async () => {
  const exp = await open("POST", body({ document: DOC, token: CODE }), deps({ error: { message: "LINK_EXPIRED" } }).d);
  assertEquals([exp.status, exp.body.reason], [410, "expired"]);
  for (const m of ["LINK_INVALID", "ERROR: LINK_INVALID (context)"]) {
    const a = await open("POST", body({ document: DOC, token: CODE }), deps({ error: { message: m } }).d);
    assertEquals([a.status, a.body.reason], [404, "invalid"]);
    assertEquals(JSON.stringify(a.body).includes("LINK_"), false);
  }
  const other = await open("POST", body({ document: DOC, token: CODE }), deps({ error: { message: "permission denied for table x" } }).d);
  assertEquals([other.status, other.body.reason, JSON.stringify(other.body).includes("permission")], [503, "unavailable", false]);
});

Deno.test("the input is checked before anything is read: shape, extra fields, size and method", async () => {
  for (const raw of [body({ document: DOC }), body({ document: DOC, token: "z".repeat(64) }), body({ document: "x", token: CODE }), body({ document: DOC, token: CODE, business: "b" }), "[1]", "{"]) {
    const { d, calls } = deps({ data: good });
    const a = await open("POST", raw, d);
    assertEquals([a.status, calls.length], [400, 0], raw);
  }
  assertEquals(parse(body({ document: DOC.toUpperCase(), token: CODE.toUpperCase() })), { document: DOC, token: CODE });
  assertEquals((await open("POST", null, deps({}).d)).status, 413);
  assertEquals((await open("GET", "", deps({}).d)).status, 405);
});

Deno.test("rate limited per address and per link; a counter that can't be checked refuses (fails closed)", async () => {
  const l = deps({ data: good }, "limited");
  assertEquals([(await open("POST", body({ document: DOC, token: CODE }), l.d)).status, l.calls.length], [429, 0]);
  const u = deps({ data: good }, "unavailable");
  assertEquals([(await open("POST", body({ document: DOC, token: CODE }), u.d)).status, u.calls.length], [503, 0]);
});
