// The assistant-sync worker (web/supabase/functions/assistant-sync/logic.ts, unchanged) against the REAL queue on the
// ISOLATED test database (ZDB, run by tests/assistant_sync_worker/run.sh after sql/zella_assistant_sync_worker.sql; QA-1),
// with the fake Vapi behind the real adapter. The database is asked through psql as the server key (service_role), the
// way PostgREST would ask it. Spec §8.3, every row. Nothing is sent anywhere.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { type Counts, type Deps, runOnce, runOrphans } from "../../web/supabase/functions/assistant-sync/logic.ts";
import { vapiApi } from "../../web/supabase/functions/assistant-sync/vapi.ts";
import { FakeVapi, TEST_KEY } from "../../web/supabase/functions/assistant-sync/fake_vapi_testlib.ts";

const DB = Deno.env.get("ZDB")!, HOST = Deno.env.get("ZPG_HOST")!, PORT = Deno.env.get("ZPG_PORT")!;
if (!DB || !HOST.startsWith("/")) throw new Error("ZDB and a local socket ZPG_HOST are required (isolated test server only)");
const A = "7e000000-0000-4000-8000-00000000000a", B = "7e000000-0000-4000-8000-00000000000b";

async function psql(sql: string, db = DB): Promise<{ ok: boolean; out: string }> {
  const r = await new Deno.Command("psql", { args: ["-h", HOST, "-p", PORT, "-U", "postgres", "-d", db, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", sql], stdout: "piped", stderr: "piped" }).output();
  return { ok: r.success, out: new TextDecoder().decode(r.stdout).trim() };
}
const q = async (sql: string) => { const r = await psql(sql); if (!r.ok) throw new Error("sql failed: " + sql.slice(0, 80)); return r.out; };
const lit = (v: unknown) => v === null || v === undefined ? "NULL" : typeof v === "number" || typeof v === "boolean" ? String(v)
  : "'" + (typeof v === "string" ? v : JSON.stringify(v)).replaceAll("'", "''") + "'";
// PostgREST's call, as the server key: named arguments, the answer as JSON
const rpcOn = (db: string): Deps["rpc"] => async (fn, args) => {
  const named = Object.entries(args).map(([k, v]) => `${k} => ${lit(v)}`).join(", ");
  const r = await psql(`begin; set local request.jwt.claims = '{"role":"service_role"}'; set local role service_role; select to_jsonb(public.${fn}(${named})); commit;`, db);
  return { ok: r.ok, data: r.ok ? JSON.parse(r.out || "null") : null };
};
let vapi = new FakeVapi();
const deps = (): Deps => ({ rpc: rpcOn(DB), vapi: vapiApi("https://vapi.test", TEST_KEY, 10_000, vapi.fetch) });
const run = async () => (await runOnce(deps(), true)) as Counts;
const row = async () => JSON.parse(await q(`select to_jsonb(a) from public.business_assistants a where business_id = '${A}'`) || "null");
const events = async () => (await q(`select coalesce(string_agg(kind, ',' order by id), '') from public.business_assistant_events where business_id = '${A}'`));
const due = () => q(`update public.business_assistants set next_attempt_at = now() - interval '1 second', claimed_at = case when sync = 'claimed' then now() - interval '11 minutes' else claimed_at end where business_id = '${A}'`);
const verifyDue = () => q(`update public.business_assistants set verify_due_at = now() - interval '1 second' where business_id = '${A}'`);
const alerts = (kind: string) => q(`select count(*) || '/' || coalesce(max(occurrences), 0) || '/' || coalesce(max(severity), '-') from public.platform_alerts where kind = '${kind}' and status <> 'resolved'`);
const saved = async () => (await q(`select public.zella_assistant_saved_answer('${A}', 'e2e-call') is not null`)) === "t" ? "true" : "false";
const switchOn = (on: boolean) => q(`update public.platform_settings set value = '${on}' where key = 'dedicated_receptionist_live'`);
async function fresh() {
  vapi = new FakeVapi();
  await q(`alter table public.business_assistant_events disable trigger user; delete from public.business_assistant_events;
           alter table public.business_assistant_events enable trigger user; delete from public.assistant_deliveries; delete from public.business_assistants;
           delete from public.provider_deletions where object_kind = 'assistant';
           delete from public.platform_alerts where kind in ('assistant_drift', 'assistant_missing', 'assistant_sync_refused', 'assistant_sync_dead_letter', 'vapi_key_problem', 'assistant_orphan');
           update public.businesses set name = 'Business A' where id = '${A}';
           update public.platform_settings set value = '{"mode":"pilot","business_ids":["${A}"]}' where key = 'dedicated_receptionist_scope';
           update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live';`);
  assertEquals(await q(`select public.zella_assistant_mark_wanted('${A}') ->> 'ok'`), "true");
  await due();
}
async function created() { await fresh(); const o = await run(); assertEquals([o.sent, o.ok], [1, 1]); return (await row()).vapi_assistant_id as string; }

Deno.test("switch off: the payload is prepared and recorded (dry run); nothing reaches Vapi", async () => {
  await fresh(); await switchOn(false);
  const o = await run();
  assertEquals([o.dry_run, o.sent, vapi.requests.length], [1, 0, 0]);
  assertEquals([(await row()).sync, await events()], ["dry_run", "wanted,dry_run"]);
});

Deno.test("create, then verify: Vapi's defaults are no drift (echo hash); the saved id serves calls only in sync", async () => {
  const id = await created();
  const r = await row();
  assertEquals([r.lifecycle, r.sync, vapi.assistants.size], ["active", "in_sync", 1]);
  const meta = vapi.assistants.get(id)!.metadata!;
  assertEquals([meta.zella_business_id, meta.zella_row_id, meta.zella_create_key], [A, r.id, r.create_key]);
  assertEquals(await saved(), "true");
  await verifyDue();
  const o = await run();
  assertEquals([o.ok, (await row()).sync, vapi.requests.at(-1)!.method], [1, "in_sync", "GET"]);
  assert((await events()).endsWith("created,verified"));
  // nothing to send when the hashes are equal: a dirty mark with no change sends nothing
  await q(`select public.zella_assistant_mark_dirty('${A}', 'test')`); await due();
  const n = vapi.requests.length; const s = await run();
  assertEquals([s.sent, vapi.requests.length, (await row()).sync], [0, n, "in_sync"]);
  assert((await events()).endsWith("skipped_same"));
});

Deno.test("a changed updatedAt and model text: drifted, calls get the per-call build, then repaired", async () => {
  const id = await created();
  vapi.edit(id, (a) => { (a.model as { messages: { content: string }[] }).messages[0].content = "Hand edited in the dashboard."; });
  await verifyDue(); await run();
  assertEquals([(await row()).sync, await saved(), await alerts("assistant_drift")], ["drifted", "false", "1/1/warning"]);
  await due(); const o = await run();
  assertEquals([o.ok, (await row()).sync, vapi.requests.at(-1)!.method], [1, "in_sync", "PATCH"]);
  assert(!JSON.stringify(vapi.assistants.get(id)).includes("Hand edited"));
  assert((await events()).endsWith("drift_found,drift_repaired"));
  await verifyDue(); await run();
  assertEquals((await row()).sync, "in_sync");   // the repaired copy verifies
});

Deno.test("a published change: the whole payload by PATCH; the call uses the new hash", async () => {
  const id = await created(); const h0 = (await row()).synced_hash;
  await q(`update public.businesses set name = 'Business A renamed' where id = '${A}'; select public.zella_assistant_mark_dirty('${A}', 'publish')`);
  assertEquals(await saved(), "false");   // out of date: the per-call build
  await due(); await run();
  const r = await row();
  assertEquals([r.sync, vapi.assistants.size, vapi.requests.at(-1)!.path], ["in_sync", 1, `/assistant/${id}`]);
  assert(r.synced_hash !== h0); assertEquals(await saved(), "true");
  assert(JSON.stringify(vapi.assistants.get(id)).includes("Business A renamed"));
});

Deno.test("404 on update: made again, with an assistant_missing alert", async () => {
  const id = await created(); vapi.assistants.delete(id);
  await q(`update public.businesses set name = 'Business A v3' where id = '${A}'; select public.zella_assistant_mark_dirty('${A}', 'test')`); await due();
  await run();
  const r = await row();
  assertEquals([r.lifecycle, r.vapi_assistant_id, r.last_error_code, await alerts("assistant_missing")], ["wanted", null, "assistant_missing", "1/1/warning"]);
  await run();
  const r2 = await row();
  assertEquals([r2.lifecycle, r2.sync, vapi.assistants.size], ["active", "in_sync", 1]);
  assert(r2.vapi_assistant_id !== id);
});

Deno.test("timed out after Vapi accepted the create: unknown; the reconcile adopts it by its create key; no duplicate", async () => {
  await fresh(); vapi.plan.push({ timeoutAfter: true });
  const o = await run();
  assertEquals([o.network, (await row()).sync, vapi.assistants.size], [1, "unknown", 1]);
  await due(); const r = await run();
  assertEquals(r.found, 1);
  const w = await row();
  assertEquals([w.lifecycle, w.sync, w.vapi_assistant_id, vapi.assistants.size, vapi.sent("POST").length], ["active", "in_sync", [...vapi.assistants.keys()][0], 1, 1]);
  assert((await events()).includes("lost,reconciled"));
});

Deno.test("timed out on a create that didn't happen: two reads find nothing; then created once more", async () => {
  await fresh(); vapi.plan.push({ network: true });
  await run();
  assertEquals([(await row()).sync, vapi.assistants.size], ["unknown", 0]);
  await due(); await run();                       // first read: nothing
  assertEquals([(await row()).sync, (await row()).reconcile_reads], ["unknown", 1]);
  await due(); await run();                       // second read: nothing -> safe to create again
  assertEquals((await row()).sync, "pending");
  await due(); await run();
  const w = await row();
  assertEquals([w.lifecycle, w.sync, vapi.assistants.size, vapi.sent("POST").length], ["active", "in_sync", 1, 2]);
});

Deno.test("429 with Retry-After: no attempt used; it waits that long", async () => {
  await fresh(); vapi.plan.push({ status: 429, retryAfter: "120" });
  await run();
  const r = await row();
  assertEquals([r.sync, r.attempts, r.last_error_code], ["pending", 0, "vapi_429"]);
  assertEquals(await q(`select next_attempt_at > now() + interval '100 seconds' and next_attempt_at < now() + interval '130 seconds' from public.business_assistants where business_id = '${A}'`), "t");
});

Deno.test("401: one vapi_key_problem alert, and the whole queue backs off", async () => {
  await fresh(); vapi.plan.push({ status: 401 });
  await run();
  assertEquals([(await row()).sync, (await row()).attempts, await alerts("vapi_key_problem")], ["failed", 1, "1/1/urgent"]);
  await due(); const n = vapi.requests.length; const o = await run();
  assertEquals([o.sent, vapi.requests.length], [0, n]);
});

Deno.test("422 on the payload: failed, assistant_sync_refused, calls keep the per-call build", async () => {
  await fresh(); vapi.plan.push({ status: 422 });
  await run();
  assertEquals([(await row()).sync, (await row()).last_error_code, await alerts("assistant_sync_refused"), await saved()], ["failed", "vapi_422", "1/1/urgent", "false"]);
  assert(!(await q(`select string_agg(detail::text, '') from public.business_assistant_events where business_id = '${A}'`)).includes("fake refusal"), "never the provider's body");
});

Deno.test("500 ten times: a dead letter with one alert; only a person puts it back", async () => {
  await fresh();
  for (let i = 0; i < 10; i++) { vapi.plan.push({ status: 500 }); await due(); await run(); }
  const r = await row();
  assertEquals([r.sync, r.attempts, await alerts("assistant_sync_dead_letter")], ["dead_letter", 10, "1/1/urgent"]);
  await due(); const n = vapi.requests.length; await run();
  assertEquals(vapi.requests.length, n);   // never retried by the worker
});

Deno.test("created twice anyway: the orphan sweep queues the extra one; the standby is never touched", async () => {
  const id = await created(); const r = await row();
  // a duplicate made two hours ago (younger ones are kept: a create may still be in flight)
  const extra = vapi.add({ name: "Business A receptionist", metadata: { zella_business_id: A, zella_row_id: r.id, zella_create_key: crypto.randomUUID() } },
    new Date(Date.now() - 2 * 3600_000).toISOString());
  vapi.add({ name: "Standby receptionist" });
  const o = (await runOrphans(deps(), true)) as unknown as Record<string, number>;
  assertEquals([o.listed, o.queued, o.kept, o.unmarked_seen], [3, 1, 1, 1]);
  assertEquals(await q(`select string_agg(external_id || '/' || reason || '/' || business_id, ',') from public.provider_deletions where object_kind = 'assistant'`), `${extra}/orphan/${A}`);
  assertEquals(await alerts("assistant_orphan"), "1/1/warning");
  assert(vapi.assistants.has(id) && vapi.sent("DELETE").length === 0, "the sweep deletes nothing itself");
});

Deno.test("B's settings never reach A's assistant, and A's envelope names only A", async () => {
  const id = await created();
  const body = JSON.stringify(vapi.assistants.get(id));
  assert(body.includes(A) && !body.includes(B) && !body.includes("Business B"));
});

Deno.test("the database unreachable: nothing is sent", async () => {
  await fresh();
  const down: Deps = { rpc: rpcOn(DB + "_missing"), vapi: deps().vapi };
  assertEquals(await runOnce(down, true) as unknown, { error: "claim_failed" });
  const half: Deps = { rpc: async (fn, a) => fn === "zella_assistant_sync_dispatch" ? { ok: false, data: null } : rpcOn(DB)(fn, a), vapi: deps().vapi };
  const o = (await runOnce(half, true)) as Counts;
  assertEquals([o.dispatch_failed, vapi.requests.length, (await row()).sync], [1, 0, "claimed"]);
});
