// assistant-sync with the database and Vapi faked: an injected rpc and the fake Vapi behind the real adapter (vapi.ts).
// Nothing is sent anywhere. The same cases against the real queue on the isolated database: tests/assistant_sync_worker.
import { assertEquals, assert } from "jsr:@std/assert@1";
import { canonical, type Counts, echoHash, handle, holds, project, runOnce, runOrphans, type Deps } from "./logic.ts";
import { retryAfter, vapiApi } from "./vapi.ts";
import { DEFAULTS, FakeVapi, TEST_KEY } from "./fake_vapi_testlib.ts";

const A = "7e000000-0000-4000-8000-00000000000a", B = "7e000000-0000-4000-8000-00000000000b";
const ROW = "11111111-1111-4111-8111-111111111111", CLAIM = "22222222-2222-4222-8222-222222222222", KEY = "33333333-3333-4333-8333-333333333333";
const payload = (biz = A, row = ROW) => ({
  name: "Business A receptionist", firstMessage: "Hello, Business A.",
  model: { provider: "openai", model: "test-model", messages: [{ role: "system", content: "{% raw %}You answer for Business A.{% endraw %}{{ zella_notices }}" }], tools: [{ type: "function", function: { name: "call_rules" } }] },
  server: { url: "https://zella.test/functions/v1/voice-rules", credentialId: "test-credential" },
  metadata: { business_id: biz, zella_business_id: biz, zella_row_id: row, zella_create_key: KEY },
});
type Env = Record<string, unknown>;
const sync = async (d: Deps): Promise<Counts> => (await runOnce(d, true)) as Counts;
const orphans = async (d: Deps, k = true) => (await runOrphans(d, k)) as Record<string, unknown>;
const env = (operation: string, extra: Env = {}): Env => ({ row_id: ROW, business_id: A, operation, generation: 1, claim_token: CLAIM, create_key: KEY, payload: payload(), ...extra });

function fakeDb(envelopes: Env[], decision: (a: Record<string, unknown>) => unknown = () => ({ decision: "go" }), resultOk = true) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const results = () => calls.filter((c) => c.fn === "zella_assistant_sync_result").map((c) => c.args);
  const rpc: Deps["rpc"] = async (fn, args) => {
    calls.push({ fn, args });
    if (fn === "zella_assistant_sync_claim") return { ok: true, data: envelopes };
    if (fn === "zella_assistant_sync_dispatch") { const d = decision(args); return d === null ? { ok: false, data: null } : { ok: true, data: d }; }
    if (fn === "zella_assistant_sync_result") return resultOk ? { ok: true, data: { recorded: true } } : { ok: false, data: null };
    if (fn === "zella_assistant_queue_orphans") return { ok: true, data: { queued: (args.p_items as unknown[]).length, kept: 0, already: 0, unmarked: 0 } };
    return { ok: false, data: null };
  };
  return { rpc, calls, results };
}
function setup(envelopes: Env[], decision?: (a: Record<string, unknown>) => unknown) {
  const vapi = new FakeVapi(); const db = fakeDb(envelopes, decision);
  const deps: Deps = { rpc: db.rpc, vapi: vapiApi("https://vapi.test", TEST_KEY, 10_000, vapi.fetch) };
  return { vapi, db, deps };
}

Deno.test("echo hash: only the paths we sent count, so defaults Vapi fills in are no drift; a real edit is", async () => {
  const p = payload();
  assertEquals(canonical({ b: 1, a: { d: [2, { f: 1, e: 0 }], c: null } }), '{"a":{"c":null,"d":[2,{"e":0,"f":1}]},"b":1}');
  const stored = { ...structuredClone(p), ...structuredClone(DEFAULTS), id: "x", orgId: "o", createdAt: "t", updatedAt: "u" };
  (stored.model as Record<string, unknown>).temperature = 0.7;   // a default inside an object we sent
  assertEquals(project(stored, p), p);
  assertEquals(await echoHash(stored, p), await echoHash(structuredClone(p), p));
  assert(holds(stored, p));
  const edited = structuredClone(stored); edited.model.messages[0].content = "You answer for someone else.";
  assert(await echoHash(edited, p) !== await echoHash(stored, p)); assert(!holds(edited, p));
  const dropped = structuredClone(stored); dropped.model.tools = []; assert(!holds(dropped, p));
  const other = structuredClone(stored); other.metadata.zella_business_id = B; assert(!holds(other, p));
  assert(!holds(null, p)); assert(!holds({ ...stored, model: "x" }, p));
  assertEquals((await echoHash(stored, p)).length, 64);
});

Deno.test("Retry-After: seconds or an HTTP date", () => {
  assertEquals(retryAfter("30"), 30); assertEquals(retryAfter(null), null); assertEquals(retryAfter("soon"), null);
  // any whole number of seconds is seconds, however long; the database caps the wait (one hour), and the value always
  // fits the SQL integer parameter
  assertEquals(retryAfter("1000000"), 1000000); assertEquals(retryAfter("99999999999999"), 2147483647);
  assertEquals(retryAfter(new Date(Date.parse("2026-12-09T10:01:00Z")).toUTCString(), Date.parse("2026-12-09T10:00:00Z")), 60);
});

Deno.test("without the Vapi key nothing is claimed; a claim that fails is reported", async () => {
  const s = setup([env("create")]);
  assertEquals(await runOnce(s.deps, false) as unknown, { error: "not_configured" });
  assertEquals(s.db.calls.length, 0);
  const bad: Deps = { rpc: async () => ({ ok: false, data: null }), vapi: s.deps.vapi };
  assertEquals(await sync(bad) as unknown, { error: "claim_failed" });
});

Deno.test("create: sent only after go, with the business's metadata; the id, updatedAt and echo hash are recorded", async () => {
  const s = setup([env("create")]);
  const out = await sync(s.deps);
  assertEquals([out.ok, out.sent], [1, 1]);
  assertEquals(s.db.calls.map((c) => c.fn), ["zella_assistant_sync_claim", "zella_assistant_sync_dispatch", "zella_assistant_sync_result"]);
  assertEquals(s.db.calls[1].args, { p_row: ROW, p_claim: CLAIM });
  const post = s.vapi.sent("POST"); assertEquals(post.length, 1);
  assertEquals((post[0].body as Env).metadata, payload().metadata); assertEquals(post[0].auth, `Bearer ${TEST_KEY}`);
  const [id] = [...s.vapi.assistants.keys()]; const r = s.db.results()[0];
  assertEquals([r.p_outcome, r.p_vapi_id, r.p_http_status, r.p_vapi_updated_at], ["ok", id, 201, s.vapi.assistants.get(id)!.updatedAt]);
  assertEquals(r.p_echo_hash, await echoHash(s.vapi.assistants.get(id), payload()));
});

Deno.test("anything but go sends nothing: dry run (switch off), stale, stopped, not claimed", async () => {
  for (const d of ["dry_run", "stale", "stopped", "out_of_scope", "retired", "not_claimed"]) {
    const s = setup([env("create")], () => ({ decision: d }));
    const out = await sync(s.deps);
    assertEquals([s.vapi.requests.length, s.db.results().length, out.sent], [0, 0, 0], d);
    assertEquals(d === "dry_run" ? out.dry_run : out.skipped, 1, d);
  }
});

Deno.test("the database unreachable at dispatch: nothing is sent and the run answers 502 (never a hold, OBS-1)", async () => {
  const s = setup([env("create"), env("update", { vapi_assistant_id: "abc" })], () => null);
  const out = await sync(s.deps);
  assertEquals([out.dispatch_failed, s.vapi.requests.length, s.db.results().length], [2, 0, 0]);
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key-for-tests-0123456789"); Deno.env.set("VAPI_API_KEY", TEST_KEY);
  const res = await handle(new Request("http://fn", { method: "POST", headers: { authorization: "Bearer server-key-for-tests-0123456789" }, body: "{}" }), s.deps);
  assertEquals(res.status, 502); assertEquals((await res.json()).error, "dispatch_failed");
  const odd = setup([env("create")], () => ({ decision: "maybe" }));
  assertEquals((await sync(odd.deps)).dispatch_failed, 1);
});

Deno.test("an envelope that isn't this business's, or is malformed, is never sent (TEN-13); the claim is let go", async () => {
  const bad = [
    env("create", { payload: payload(B) }), env("create", { payload: { ...payload(), metadata: { ...payload().metadata, zella_row_id: CLAIM } } }),
    env("update", { vapi_assistant_id: "../x" }), env("verify", { vapi_assistant_id: "abc", payload: null }), env("delete"),
    env("create", { row_id: "nope" }), env("reconcile", { reconcile: "create", created_after: null }),
  ];
  const s = setup(bad);
  const out = await sync(s.deps);
  assertEquals([out.bad_envelope, s.vapi.requests.length], [bad.length, 0]);
  assertEquals(s.db.calls.filter((c) => c.fn === "zella_assistant_sync_dispatch").length, 0);
  // let go as "network" before go (no attempt used); one with no usable row id can't be reported at all
  assertEquals(s.db.results().map((r) => r.p_outcome), Array(bad.length - 1).fill("network"));
});

Deno.test("update: the whole payload by PATCH; Vapi's answers map to the §3.6 outcomes, never with its body", async () => {
  const cases: [Record<string, unknown>, Record<string, unknown>][] = [
    [{}, { p_outcome: "ok", p_http_status: 200 }],
    [{ status: 404 }, { p_outcome: "http_error", p_http_status: 404 }],
    [{ status: 422 }, { p_outcome: "http_error", p_http_status: 422 }],
    [{ status: 401 }, { p_outcome: "http_error", p_http_status: 401 }],
    [{ status: 429, retryAfter: "30" }, { p_outcome: "http_error", p_http_status: 429, p_retry_after_s: 30 }],
    [{ status: 500 }, { p_outcome: "http_error", p_http_status: 500 }],
    [{ network: true }, { p_outcome: "network", p_http_status: null }],
    [{ timeoutAfter: true }, { p_outcome: "network", p_http_status: null }],
  ];
  for (const [step, want] of cases) {
    const s = setup([]); const id = s.vapi.add(payload());
    const db = fakeDb([env("update", { vapi_assistant_id: id })]); s.deps.rpc = db.rpc;
    s.vapi.plan.push(step);
    await sync(s.deps);
    const r = db.results()[0];
    for (const [k, v] of Object.entries(want)) assertEquals(r[k] ?? null, v, `${JSON.stringify(step)} ${k}`);
    const patch = s.vapi.sent("PATCH"); assertEquals(patch.length, 1); assertEquals(patch[0].body, payload()); assertEquals(patch[0].path, `/assistant/${id}`);
    assert(!JSON.stringify(db.calls).includes("fake refusal"), "no provider body reaches the database");
  }
});

Deno.test("a create whose answer was lost (timeout after Vapi made it) is reported as network: unknown, reconciled next", async () => {
  const s = setup([env("create")]); s.vapi.plan.push({ timeoutAfter: true });
  await sync(s.deps);
  assertEquals([s.vapi.assistants.size, s.db.results()[0].p_outcome], [1, "network"]);
  const odd = setup([env("create")]); odd.vapi.plan.push({ badId: true });
  await sync(odd.deps);
  assertEquals(odd.db.results()[0].p_outcome, "network");   // a 2xx without a usable id: reconciled by the create key
});

Deno.test("reconcile a create: finds it by the create key and business, paging back through newer assistants", async () => {
  const s = setup([]);
  const since = s.vapi.now();
  const id = s.vapi.add(payload());
  s.vapi.add({ ...payload(B), metadata: { zella_business_id: B, zella_create_key: KEY } });   // same key, another business: never adopted
  for (let i = 0; i < 150; i++) s.vapi.add({ name: "other " + i });
  const db = fakeDb([env("reconcile", { reconcile: "create", created_after: since })]); s.deps.rpc = db.rpc;
  await sync(s.deps);
  const r = db.results()[0];
  assertEquals([r.p_outcome, r.p_vapi_id, r.p_echo_hash], ["found", id, await echoHash(s.vapi.assistants.get(id), payload())]);
  assert(s.vapi.requests.every((q) => q.method === "GET"));
  assert(s.vapi.requests.length >= 2, "paged");
  const none = setup([env("reconcile", { reconcile: "create", created_after: since })]);
  await sync(none.deps);
  assertEquals(none.db.results()[0].p_outcome, "absent");
  const down = setup([env("reconcile", { reconcile: "create", created_after: since })]); down.vapi.plan.push({ status: 503 });
  await sync(down.deps);
  assertEquals([down.db.results()[0].p_outcome, down.db.results()[0].p_http_status], ["http_error", 503]);
});

Deno.test("reconcile an update or a verify: Vapi's copy read back; drift is a different echo hash or a later updatedAt", async () => {
  const s = setup([]); const id = s.vapi.add(payload());
  const run = async (op: Env) => { const db = fakeDb([op]); s.deps.rpc = db.rpc; await sync(s.deps); return db.results()[0]; };
  let r = await run(env("reconcile", { reconcile: "update", vapi_assistant_id: id }));
  assertEquals([r.p_outcome, r.p_vapi_id], ["found", id]);
  const echo = r.p_echo_hash;
  r = await run(env("verify", { vapi_assistant_id: id }));
  assertEquals([r.p_outcome, r.p_echo_hash, r.p_vapi_updated_at], ["ok", echo, s.vapi.assistants.get(id)!.updatedAt]);
  s.vapi.edit(id, (a) => { (a.model as { messages: { content: string }[] }).messages[0].content = "Hand edited."; });
  r = await run(env("verify", { vapi_assistant_id: id }));
  assert(r.p_echo_hash !== echo); assertEquals(r.p_vapi_updated_at, s.vapi.assistants.get(id)!.updatedAt);
  r = await run(env("reconcile", { reconcile: "update", vapi_assistant_id: id }));
  assertEquals(r.p_outcome, "absent");
  s.vapi.assistants.delete(id);
  r = await run(env("verify", { vapi_assistant_id: id }));
  assertEquals([r.p_outcome, r.p_http_status], ["http_error", 404]);
  assert(s.vapi.requests.every((q) => q.method === "GET"), "a verify or reconcile never writes");
});

Deno.test("a result the database didn't take is counted as unrecorded", async () => {
  const vapi = new FakeVapi(); const db = fakeDb([env("create")], undefined, false);
  const out = await sync({ rpc: db.rpc, vapi: vapiApi("https://vapi.test", TEST_KEY, 10_000, vapi.fetch) });
  assertEquals([out.ok, out.unrecorded], [0, 1]);
});

Deno.test("orphan sweep: every assistant listed (paged); only those with Zella Voice metadata go to the database", async () => {
  const s = setup([]);
  const mine = s.vapi.add(payload());
  s.vapi.add({ name: "Standby receptionist" }); s.vapi.add({ name: "Outbound", metadata: { purpose: "outbound" } });
  for (let i = 0; i < 120; i++) s.vapi.add({ name: "x" + i, metadata: { zella_business_id: B, zella_row_id: ROW, zella_create_key: KEY } });
  const out = await orphans(s.deps);
  const items = s.db.calls.filter((c) => c.fn === "zella_assistant_queue_orphans").flatMap((c) => c.args.p_items as Env[]);
  assertEquals([out.listed, out.unmarked_seen, items.length], [123, 2, 121]);
  const m = items.find((i) => i.vapi_id === mine)!;
  assertEquals([m.business_id, m.row_id, m.create_key, typeof m.created_at], [A, ROW, KEY, "string"]);
  assert(s.vapi.requests.every((q) => q.method === "GET"), "the sweep only lists");
  assertEquals(await orphans(s.deps, false), { error: "not_configured" });
  const down = setup([]); down.vapi.plan.push({ status: 500 });
  assertEquals((await orphans(down.deps)).error, "vapi_list_failed");
});

Deno.test("only the server key may run it; POST only; a small JSON body; the orphan task by name", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key-for-tests-0123456789"); Deno.env.set("VAPI_API_KEY", TEST_KEY);
  const s = setup([]);
  const req = (init: RequestInit) => handle(new Request("http://fn", init), s.deps);
  const auth = { authorization: "Bearer server-key-for-tests-0123456789" };
  assertEquals((await req({ method: "GET" })).status, 405);
  assertEquals((await req({ method: "POST", headers: { authorization: "Bearer nope" }, body: "{}" })).status, 401);
  assertEquals((await req({ method: "POST", headers: auth, body: "x".repeat(2000) })).status, 413);
  assertEquals((await req({ method: "POST", headers: auth, body: "{" })).status, 400);
  assertEquals((await req({ method: "POST", headers: auth, body: '{"task":"drop"}' })).status, 400);
  assertEquals((await req({ method: "POST", headers: auth, body: "{}" })).status, 200);
  assertEquals((await req({ method: "POST", headers: auth, body: '{"task":"orphans"}' })).status, 200);
  assertEquals(s.db.calls.map((c) => c.fn), ["zella_assistant_sync_claim"]);   // the orphan task listed nothing to queue
  assertEquals(s.vapi.requests.map((r) => r.method), ["GET"]);
  Deno.env.set("VAPI_API_KEY", "");
  const res = await req({ method: "POST", headers: auth, body: "{}" });
  assertEquals([res.status, (await res.json()).error], [503, "not_configured"]);
  Deno.env.set("ZELLA_SERVER_SECRET_KEY", "short");
  assertEquals((await req({ method: "POST", headers: auth, body: "{}" })).status, 503);
});

Deno.test("a run stops starting sends before the edge time limit; the claims it didn't start are let go, unsent (CodeAnt on #772)", async () => {
  const rows = ["11111111-1111-4111-8111-1111111111a1", "11111111-1111-4111-8111-1111111111a2", "11111111-1111-4111-8111-1111111111a3"];
  const s = setup(rows.map((r) => env("create", { row_id: r, payload: payload(A, r) })));
  const clock = [0, 0, 200_000];   // the third envelope is reached after the deadline
  s.deps.now = () => clock.shift() ?? 200_000;
  const out = await runOnce(s.deps, true, 100_000) as Counts;
  assertEquals([out.sent, out.deferred], [2, 1]);
  assertEquals(s.db.calls.filter((c) => c.fn === "zella_assistant_sync_dispatch").map((c) => c.args.p_row), rows.slice(0, 2));
  assertEquals(s.vapi.sent("POST").length, 2);
  const let_go = s.db.results().filter((r) => r.p_row === rows[2]);
  assertEquals(let_go.map((r) => r.p_outcome), ["network"]);
});
