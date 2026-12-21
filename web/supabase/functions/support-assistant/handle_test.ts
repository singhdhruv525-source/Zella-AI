// The support-assistant function with the database and the AI provider mocked: no real call is made.
//   cd web/supabase/functions/support-assistant && deno test --no-lock --allow-env
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle, PROVIDER_URL } from "./index.ts";

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
const realFetch = globalThis.fetch;
type Call = { url: string; body: string; headers: Record<string, string> };
type World = { user?: number; limit?: boolean | null; claim?: unknown; provider?: (body: string) => Response; key?: string | null };
const j = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status });
const CLAIMED = { state: "claimed", chat_id: "c1", token: "t1", model: "model-test",
  messages: [{ kind: "assistant", body: "Hi, I'm the Zella Voice assistant." }, { kind: "customer", body: "Which plan fits a plumber?" }],
  context: { step: "plan", business_name: "Example Pipe Pros" } };

function run(w: World, fn: (calls: Call[], res: Response) => Promise<void>, init: RequestInit = { method: "POST", headers: { Authorization: "Bearer user-token" } }) {
  return async () => {
    const calls: Call[] = [];
    if (w.key === null) Deno.env.delete("ANTHROPIC_API_KEY"); else Deno.env.set("ANTHROPIC_API_KEY", w.key ?? "provider-key");
    globalThis.fetch = (async (input: string | URL, i: RequestInit = {}) => {
      const url = String(input), body = typeof i.body === "string" ? i.body : "";
      calls.push({ url, body, headers: (i.headers ?? {}) as Record<string, string> });
      if (url === "http://db.test/auth/v1/user") return w.user ? j({}, w.user) : j({ id: "5c000000-0000-0000-0000-0000000000a1" });
      if (url.endsWith("/rpc/zella_rate_limit")) return j(w.limit === undefined ? true : w.limit);
      if (url.endsWith("/rpc/zella_support_assistant_claim")) return j(w.claim ?? CLAIMED);
      if (url.endsWith("/rpc/zella_support_assistant_report")) return j({ state: "saved" });
      if (url === PROVIDER_URL) return w.provider ? w.provider(body) : j({ content: [{ type: "text", text: '{"kind": "reply", "text": "Nova usually fits.", "actions": [{"kind": "open_plans"}]}' }] });
      return j({ message: "unexpected " + url }, 500);
    }) as typeof fetch;
    try { await fn(calls, await handle(new Request("http://fn.test/", init))); } finally { globalThis.fetch = realFetch; }
  };
}
const report = (calls: Call[]) => JSON.parse(calls.find((c) => c.url.endsWith("/rpc/zella_support_assistant_report"))?.body ?? "null");

Deno.test("signed out: refused", run({}, async (_c, res) => { assertEquals(res.status, 401); }, { method: "POST" }));
Deno.test("the server key as a sign in: refused", run({}, async (_c, res) => { assertEquals(res.status, 401); }, { method: "POST", headers: { Authorization: "Bearer server-key" } }));
Deno.test("rate limited", run({ limit: false }, async (_c, res) => { assertEquals(res.status, 429); }));
Deno.test("the rate limit can't be checked: try again", run({ limit: null }, async (_c, res) => { assertEquals(res.status, 503); }));
Deno.test("nothing to answer: no provider call", run({ claim: { state: "nothing" } }, async (calls, res) => {
  assertEquals((await res.json()).state, "nothing");
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("a question: asked of the provider with the library, the reply reported", run({}, async (calls, res) => {
  assertEquals((await res.json()).state, "saved");
  const p = calls.find((c) => c.url === PROVIDER_URL)!;
  const body = JSON.parse(p.body);
  assertEquals(body.model, "model-test");
  assert(body.system.includes("Help library:"));
  assertEquals(p.headers["x-api-key"], "provider-key");
  assertEquals(report(calls), { p_chat_id: "c1", p_token: "t1", p_outcome: { kind: "reply", text: "Nova usually fits.", actions: [{ kind: "open_plans" }] } });
}));
Deno.test("a billing problem: handed over without asking the provider", run({ claim: { ...CLAIMED, messages: [{ kind: "customer", body: "You charged me twice!" }] } }, async (calls) => {
  assert(!calls.some((c) => c.url === PROVIDER_URL));
  assertEquals(report(calls).p_outcome, { kind: "handover", reason: "critical_billing" });
}));
Deno.test("a card number: never sent to the provider", run({ claim: { ...CLAIMED, messages: [{ kind: "customer", body: "card 4242 4242 4242 4242" }] } }, async (calls) => {
  assert(!calls.some((c) => c.url === PROVIDER_URL));
  assertEquals(report(calls).p_outcome.reason, "critical_security");
}));
Deno.test("no provider key: reported as failed, never a guess", run({ key: null }, async (calls) => {
  assert(!calls.some((c) => c.url === PROVIDER_URL));
  assertEquals(report(calls).p_outcome, { kind: "failed", why: "not_configured" });
}));
Deno.test("the provider fails: reported as failed", run({ provider: () => j({ error: "x" }, 529) }, async (calls, res) => {
  assertEquals(res.status, 200);
  assertEquals(report(calls).p_outcome, { kind: "failed", why: "provider_529" });
}));
Deno.test("the key is never in the answer", run({}, async (_c, res) => {
  assert(!(await res.text()).includes("provider-key"));
}));
