// The event-based wake (sql/zella_assistant_sync_wake.sql): the database calls this function with X-Zella-Secret (kept in
// Vault, checked by zella_assistant_sync_check) and { task: 'sync', not_before }. It answers at once and runs the queue
// at not_before (the debounce stays in the database). Database and Vapi faked; nothing is sent anywhere.
import { assertEquals, assert } from "jsr:@std/assert@1";
import { type Deps, handle } from "./logic.ts";
import { vapiApi } from "./vapi.ts";
import { FakeVapi, TEST_KEY } from "./fake_vapi_testlib.ts";

const SERVER = "server-key-for-tests-0123456789", SECRET = "vault-secret-for-tests-0123456789abcdef";
function setup() {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", SERVER); Deno.env.set("VAPI_API_KEY", TEST_KEY);
  const calls: string[] = [], slept: number[] = [];
  const deps: Deps = {
    rpc: async (fn, args) => {
      calls.push(fn);
      if (fn === "zella_assistant_sync_check") return { ok: true, data: args.p_secret === SECRET };
      if (fn === "zella_assistant_sync_claim") return { ok: true, data: [] };
      return { ok: false, data: null };
    },
    vapi: vapiApi("https://vapi.test", TEST_KEY, 10_000, new FakeVapi().fetch),
    sleep: async (ms) => { slept.push(ms); },
  };
  return { deps, calls, slept };
}
const post = (headers: Record<string, string>, body: unknown) => new Request("http://fn", { method: "POST", headers, body: JSON.stringify(body) });

Deno.test("the database's wake: X-Zella-Secret checked by the database; a wrong one claims nothing", async () => {
  const s = setup();
  assertEquals((await handle(post({ "x-zella-secret": SECRET }, { task: "sync" }), s.deps)).status, 200);
  assertEquals(s.calls, ["zella_assistant_sync_check", "zella_assistant_sync_claim"]);
  const w = setup();
  assertEquals((await handle(post({ "x-zella-secret": "w".repeat(40) }, { task: "sync" }), w.deps)).status, 401);
  assertEquals(w.calls, ["zella_assistant_sync_check"]);
  const short = setup();
  assertEquals((await handle(post({ "x-zella-secret": "wrong" }, { task: "sync" }), short.deps)).status, 401);
  assertEquals(short.calls, []);   // too short to be the Vault secret: the database isn't asked
  const n = setup();
  assertEquals((await handle(post({}, { task: "sync" }), n.deps)).status, 401);
  assertEquals(n.calls, []);   // no header: nothing asked
  const b = setup();
  assertEquals((await handle(post({ authorization: `Bearer ${SERVER}` }, {}), b.deps)).status, 200);   // the server key still works
});

Deno.test("not_before: the run waits until then (at most 70 s); past or absent: at once; malformed: refused", async () => {
  const s = setup();
  const at = new Date(Date.now() + 30_000).toISOString();
  await handle(post({ "x-zella-secret": SECRET }, { task: "sync", not_before: at }), s.deps);
  assert(s.slept.length === 1 && s.slept[0] > 28_000 && s.slept[0] <= 30_000, String(s.slept));
  assertEquals(s.calls.at(-1), "zella_assistant_sync_claim");
  const far = setup();
  await handle(post({ "x-zella-secret": SECRET }, { task: "sync", not_before: new Date(Date.now() + 3_600_000).toISOString() }), far.deps);
  assertEquals(far.slept, [70_000]);
  const past = setup();
  await handle(post({ "x-zella-secret": SECRET }, { task: "sync", not_before: new Date(Date.now() - 5_000).toISOString() }), past.deps);
  assertEquals(past.slept, []);
  const bad = setup();
  assertEquals((await handle(post({ "x-zella-secret": SECRET }, { task: "sync", not_before: "soon" }), bad.deps)).status, 400);
});

Deno.test("on the edge runtime it answers 202 at once and runs in the background (pg_net never waits)", async () => {
  const s = setup(); const bg: Promise<unknown>[] = [];
  const g = globalThis as { EdgeRuntime?: { waitUntil: (p: Promise<unknown>) => void } };
  g.EdgeRuntime = { waitUntil: (p) => { bg.push(p); } };
  try {
    const res = await handle(post({ "x-zella-secret": SECRET }, { task: "sync", not_before: new Date(Date.now() + 10_000).toISOString() }), s.deps);
    assertEquals([res.status, (await res.json()).accepted], [202, true]);
    assertEquals(bg.length, 1);
    await bg[0];
    assertEquals(s.calls.at(-1), "zella_assistant_sync_claim");
  } finally { delete g.EdgeRuntime; }
});
