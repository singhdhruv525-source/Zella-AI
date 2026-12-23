// The Help assistant page's Test tab (D-346) through the support-assistant function, with the database and the AI
// provider mocked: no real call is made.
//   cd web/supabase/functions/support-assistant && deno test --no-lock --allow-env
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle, PROVIDER_URL } from "./index.ts";
import { RECEPTIONIST } from "../_shared/receptionistName.ts";

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
const realFetch = globalThis.fetch;
type Call = { url: string; body: string; headers: Record<string, string> };
const j = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status });
const ARTICLES = [
  { slug: "texts-and-email", topic: "ava", audience: "everyone", title: "Texts and email", body: `${RECEPTIONIST} answering customers' texts is coming later.`, state: "draft" },
  { slug: "plans", topic: "plans", audience: "everyone", title: "Plans and add ons", body: "Core, Nova and Apex. Texts are an add on.", state: "published" },
  { slug: "the-card-hold", topic: "signup", audience: "signup", title: "The card hold", body: "We hold the amount and charge it at approval.", state: "published" },
];
type World = { limit?: boolean | null; begin?: (body: string) => Response; provider?: (body: string) => Response; key?: string | null };
const BEGUN = (question: string, extra: Record<string, unknown> = {}) => j({ question, card_masked: false, source: "draft", step: null, model: "model-test", articles: ARTICLES, ...extra });

function run(input: unknown, w: World, fn: (calls: Call[], res: Response) => Promise<void>) {
  return async () => {
    const calls: Call[] = [];
    if (w.key === null) Deno.env.delete("ANTHROPIC_API_KEY"); else Deno.env.set("ANTHROPIC_API_KEY", w.key ?? "provider-key");
    globalThis.fetch = (async (url: string | URL, i: RequestInit = {}) => {
      const u = String(url), body = typeof i.body === "string" ? i.body : "";
      calls.push({ url: u, body, headers: (i.headers ?? {}) as Record<string, string> });
      if (u === "http://db.test/auth/v1/user") return j({ id: "5c000000-0000-0000-0000-00000000000b" });
      if (u.endsWith("/rpc/zella_rate_limit")) return j(w.limit === undefined ? true : w.limit);
      if (u.endsWith("/rpc/zella_admin_assistant_test_begin")) return w.begin ? w.begin(body) : BEGUN(JSON.parse(body).p_question);
      if (u === PROVIDER_URL) return w.provider ? w.provider(body) : j({ content: [{ type: "text", text: '{"kind": "reply", "text": "Answering texts is coming later.", "actions": []}' }] });
      return j({ message: "unexpected " + u }, 500);
    }) as typeof fetch;
    const req = new Request("http://fn.test/", { method: "POST", headers: { Authorization: "Bearer admin-token" }, body: JSON.stringify(input) });
    try { await fn(calls, await handle(req)); } finally { globalThis.fetch = realFetch; }
  };
}
const Q = { mode: "test", question: `Can ${RECEPTIONIST} answer my customers' texts?`, source: "draft", step: "plan" };

Deno.test("test: the admin's own sign-in reaches the database, never the server key", run(Q, {}, async (calls, res) => {
  assertEquals(res.status, 200);
  const b = calls.find((c) => c.url.endsWith("/rpc/zella_admin_assistant_test_begin"))!;
  assertEquals(b.headers.Authorization, "Bearer admin-token");
  assertEquals(b.headers.apikey, "anon-key");
  assertEquals(JSON.parse(b.body), { p_question: Q.question, p_source: "draft", p_step: "plan" });
}));
Deno.test("test: the answer, the articles it used with their state, and one provider call", run(Q, {}, async (calls, res) => {
  const out = await res.json();
  assertEquals(out.outcome, { kind: "reply", text: "Answering texts is coming later.", actions: [] });
  assertEquals(out.called, true);
  assert(out.articles.length >= 1 && out.articles.length <= 4);
  assertEquals(out.articles[0], { slug: "texts-and-email", title: "Texts and email", state: "draft" });
  assertEquals(calls.filter((c) => c.url === PROVIDER_URL).length, 1);
  const sent = JSON.parse(calls.find((c) => c.url === PROVIDER_URL)!.body);
  assertEquals(sent.model, "model-test");
  assert(sent.system.includes("Texts and email"));
}));
Deno.test("test: nothing is reported as a chat", run(Q, {}, async (calls) => {
  assert(!calls.some((c) => /support_assistant_(claim|report)|support_chat/.test(c.url)));
}));
Deno.test("test: no business or person's data goes to the provider", run(Q, {}, async (calls) => {
  const sent = JSON.parse(calls.find((c) => c.url === PROVIDER_URL)!.body);
  const text = sent.messages.map((m: { content: string }) => m.content).join("\n");
  assert(text.includes('"business":null') && text.includes('"plan":null') && text.includes('"live":false'));
}));
Deno.test("test: not allowed (no support.manage)", run(Q, { begin: () => j({ message: "NOT_ALLOWED" }, 400) }, async (calls, res) => {
  assertEquals(res.status, 403);
  assertEquals((await res.json()).error, "not_allowed");
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("test: an empty question is refused before anything", run({ mode: "test", question: "  " }, {}, async (calls, res) => {
  assertEquals(res.status, 400);
  assertEquals(calls.filter((c) => c.url !== "http://db.test/auth/v1/user").length, 0);
}));
Deno.test("test: a question over 500 characters is refused", run({ mode: "test", question: "a".repeat(501) }, {}, async (_c, res) => {
  assertEquals(res.status, 400);
}));
Deno.test("test: rate limited per admin", run(Q, { limit: false }, async (calls, res) => {
  assertEquals(res.status, 429);
  const l = calls.find((c) => c.url.endsWith("/rpc/zella_rate_limit"))!;
  assertEquals(JSON.parse(l.body).p_key, "support_assistant_test:5c000000-0000-0000-0000-00000000000b");
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("test: a card number hidden by the database is handed over, never sent", run({ mode: "test", question: "card 4242 4242 4242 4242" },
  { begin: () => BEGUN("card [card number hidden]", { card_masked: true }) }, async (calls, res) => {
    const out = await res.json();
    assertEquals(out.outcome, { kind: "handover", reason: "critical_security" });
    assertEquals(out.called, false);
    assert(!calls.some((c) => c.url === PROVIDER_URL));
  }));
Deno.test("test: a billing problem is handed over by the rules, never sent", run({ mode: "test", question: "You charged me twice!" }, {}, async (calls, res) => {
  assertEquals((await res.json()).outcome, { kind: "handover", reason: "critical_billing" });
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("test: no provider key: not set up, nothing called", run(Q, { key: null }, async (calls, res) => {
  const out = await res.json();
  assertEquals(out.outcome, { kind: "failed", why: "not_configured" });
  assertEquals(out.called, false);
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("test: no model set: not set up, nothing called", run(Q, { begin: (b) => BEGUN(JSON.parse(b).p_question, { model: null }) }, async (calls, res) => {
  assertEquals((await res.json()).outcome, { kind: "failed", why: "not_configured" });
  assert(!calls.some((c) => c.url === PROVIDER_URL));
}));
Deno.test("test: the provider fails: said so", run(Q, { provider: () => j({ error: "x" }, 529) }, async (_c, res) => {
  assertEquals((await res.json()).outcome, { kind: "failed", why: "provider_529" });
}));
Deno.test("test: the database can't be reached: try again", run(Q, { begin: () => j({ message: "boom" }, 500) }, async (_c, res) => {
  assertEquals(res.status, 503);
}));
Deno.test("test: the key is never in the answer", run(Q, {}, async (_c, res) => {
  assert(!(await res.text()).includes("provider-key"));
}));

// CodeAnt on #931 (5006254246): an unknown source or step is refused (bad_test) before the database, the rate limit and
// the provider: nothing is begun, so no audit row is written and no AI call is made. A missing source means published.
for (const bad of [{ source: "archived" }, { source: 7 }, { step: "nowhere" }, { step: 3 }, { source: "", step: "plan" }]) {
  Deno.test(`test: an unknown value is refused, never coerced (${JSON.stringify(bad)})`, run({ ...Q, ...bad }, {}, async (calls, res) => {
    assertEquals(res.status, 400);
    assertEquals((await res.json()).error, "bad_test");
    assert(!calls.some((c) => c.url.endsWith("/rpc/zella_admin_assistant_test_begin")), "no test begun, so no audit row");
    assert(!calls.some((c) => c.url === PROVIDER_URL), "no AI call");
  }));
}
Deno.test("test: a missing source means published, a missing or null step means none", run({ mode: "test", question: "What plans are there?", step: null }, {}, async (calls, res) => {
  assertEquals(res.status, 200);
  const b = calls.find((c) => c.url.endsWith("/rpc/zella_admin_assistant_test_begin"))!;
  assertEquals(JSON.parse(b.body), { p_question: "What plans are there?", p_source: "published", p_step: null });
}));
