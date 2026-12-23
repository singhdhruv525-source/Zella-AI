// sendToN8n (index.ts): the event to n8n carries the owner's email, so it is only sent with the shared secret. Without
// N8N_WEBHOOK_SECRET nothing is sent (fails closed), a fixed warning is logged (never the payload), and the event is
// reported as not sent the same way any other failed send is.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { sendToN8n } from "./index.ts";

const realFetch = globalThis.fetch;
async function send(env: Record<string, string | undefined>) {
  const calls: { url: string; auth: string | null }[] = [], logged: unknown[][] = [];
  const old = Object.fromEntries(Object.keys(env).map((k) => [k, Deno.env.get(k)]));
  for (const [k, v] of Object.entries(env)) v === undefined ? Deno.env.delete(k) : Deno.env.set(k, v);
  const realWarn = console.warn, realError = console.error;
  console.warn = console.error = (...a: unknown[]) => { logged.push(a); };
  globalThis.fetch = (async (url: string, init: RequestInit = {}) => { calls.push({ url: String(url), auth: new Headers(init.headers).get("authorization") }); return new Response("{}", { status: 200 }); }) as typeof fetch;
  try { return { result: await sendToN8n("business.cancellation_undone", { owner_email: "owner@example.com" }), calls, logged }; }
  finally {
    globalThis.fetch = realFetch; console.warn = realWarn; console.error = realError;
    for (const [k, v] of Object.entries(old)) v === undefined ? Deno.env.delete(k) : Deno.env.set(k, v);
  }
}

Deno.test("no N8N_WEBHOOK_SECRET: nothing is sent, a fixed warning is logged, the event is reported not sent", async () => {
  const r = await send({ N8N_WEBHOOK_URL: "https://n8n.example.test/webhook/x", N8N_WEBHOOK_SECRET: undefined });
  assertEquals(r.calls.length, 0);
  assertEquals(r.result.sent, false);
  assert(typeof r.result.reason === "string" && r.result.reason.length > 0);
  assertEquals(r.logged.length, 1);
  assert(!JSON.stringify(r.logged).includes("owner@example.com"));
});
Deno.test("an empty N8N_WEBHOOK_SECRET counts as missing", async () => {
  const r = await send({ N8N_WEBHOOK_URL: "https://n8n.example.test/webhook/x", N8N_WEBHOOK_SECRET: "" });
  assertEquals([r.calls.length, r.result.sent], [0, false]);
});
Deno.test("with the secret: sent once, with it as the Authorization header", async () => {
  const r = await send({ N8N_WEBHOOK_URL: "https://n8n.example.test/webhook/x", N8N_WEBHOOK_SECRET: "test-secret" });
  assertEquals(r.calls, [{ url: "https://n8n.example.test/webhook/x", auth: "Bearer test-secret" }]);
  assertEquals(r.result, { sent: true, reason: null });
});
Deno.test("an N8N_WEBHOOK_URL that isn't https: nothing is sent, so the secret never travels unencrypted", async () => {
  for (const url of ["http://n8n.example.test/webhook/x", "not a url", "ftp://n8n.example.test/x"]) {
    const r = await send({ N8N_WEBHOOK_URL: url, N8N_WEBHOOK_SECRET: "test-secret" });
    assertEquals([r.calls.length, r.result.sent], [0, false], url);
    assert(!JSON.stringify(r.logged).includes("test-secret"));
  }
});
