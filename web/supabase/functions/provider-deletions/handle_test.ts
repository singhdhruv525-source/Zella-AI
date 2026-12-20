// provider-deletions with the database and Vapi mocked: nothing is sent anywhere.
import { assertEquals } from "jsr:@std/assert@1";
import { handle, runOnce, type Deps } from "./index.ts";
Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key-for-tests-0123456789");
function fake(rows: unknown, vapi: (id: string) => number | Error) {
  const results: Record<string, unknown>[] = [], deleted: string[] = [];
  const deps: Deps = {
    rpc: async (fn, args) => {
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: rows };
      if (fn === "zella_provider_deletion_dispatch") return { ok: true, data: "go" };
      results.push(args); return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id) => { deleted.push(id); const r = vapi(id); if (r instanceof Error) throw r; return r; },
  };
  return { deps, results, deleted };
}
const R = (id: string, ext: string) => ({ id, provider: "vapi", kind: "call", external_id: ext });
Deno.test("only the server key may run it", async () => {
  const { deps, deleted } = fake([R("1", "c1")], () => 200);
  assertEquals((await handle(new Request("http://fn", { method: "POST", headers: { authorization: "Bearer nope" } }), deps)).status, 401);
  assertEquals(deleted.length, 0);
});
Deno.test("each claimed call is deleted at Vapi and the result recorded", async () => {
  const { deps, results, deleted } = fake([R("1", "c1"), R("2", "gone"), R("3", "c3")], (id) => (id === "gone" ? 404 : id === "c3" ? 500 : 200));
  assertEquals(await runOnce(deps, true), { done: 1, not_found: 1, failed: 1, unrecorded: 0, held: 0, dispatch_failed: 0 });
  assertEquals(deleted, ["c1", "gone", "c3"]);
  assertEquals(results.map((r) => r.p_outcome), ["done", "not_found", "failed"]);
});
Deno.test("nothing claimed (vapi_deletion_live off): nothing is sent", async () => {
  const { deps, deleted } = fake([], () => 200);
  assertEquals(await runOnce(deps, true), { done: 0, not_found: 0, failed: 0, unrecorded: 0, held: 0, dispatch_failed: 0 });
  assertEquals(deleted.length, 0);
});
Deno.test("without a Vapi key nothing is claimed, so no attempt is used up", async () => {
  let claimed = 0;
  const deps: Deps = { rpc: async (fn) => { if (fn === "zella_provider_deletions_claim") claimed++; return { ok: true, data: [] }; }, vapiDelete: async () => 200 };
  assertEquals([await runOnce(deps, false), claimed], [{ error: "not_configured" }, 0]);
});
Deno.test("a result the database didn't accept isn't counted as done", async () => {
  const deps: Deps = { rpc: async (fn) => (fn === "zella_provider_deletions_claim" ? { ok: true, data: [R("1", "c1")] } : fn === "zella_provider_deletion_dispatch" ? { ok: true, data: "go" } : { ok: true, data: "not_sending" }), vapiDelete: async () => 200 };
  assertEquals(await runOnce(deps, true), { done: 0, not_found: 0, failed: 0, unrecorded: 1, held: 0, dispatch_failed: 0 });
});
Deno.test("an odd id or a network error never throws", async () => {
  const { deps, results, deleted } = fake([R("1", "../x"), R("2", "c2")], () => new TypeError("reset"));
  await runOnce(deps, true);
  assertEquals([deleted, results.map((r) => r.p_error)], [["c2"], ["unsupported", "TypeError"]]);
});
Deno.test("each request goes out only after the database lets it go (a legal hold placed after the claim wins)", async () => {
  // review on #232: a claimed row is not a sent row; zella_provider_deletion_dispatch answers right before each request
  const calls: string[] = [], deleted: string[] = [];
  const answer: Record<string, { ok: boolean; data: unknown }> = {
    "1": { ok: true, data: "go" }, "2": { ok: true, data: "cancelled" }, "3": { ok: true, data: "not_sending" }, "4": { ok: false, data: null },
  };
  const deps: Deps = {
    rpc: async (fn, args) => {
      calls.push(fn === "zella_provider_deletion_dispatch" ? `dispatch:${args.p_id}` : fn === "zella_provider_deletion_result" ? `result:${args.p_id}` : fn);
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: [R("1", "c1"), R("2", "c2"), R("3", "c3"), R("4", "c4")] };
      if (fn === "zella_provider_deletion_dispatch") return answer[String(args.p_id)];
      return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id) => { deleted.push(id); return 200; },
  };
  assertEquals(await runOnce(deps, true), { done: 1, not_found: 0, failed: 0, unrecorded: 0, held: 2, dispatch_failed: 1 });
  assertEquals(deleted, ["c1"]);
  // asked before the request, and no result is written for a row that was never sent
  assertEquals(calls, ["zella_provider_deletions_claim", "dispatch:1", "result:1", "dispatch:2", "dispatch:3", "dispatch:4"]);
});
Deno.test("each result carries its claim's number, so a late answer is never counted against a later claim", async () => {
  // review on #232: zella_provider_deletion_result(id, outcome, error, claim)
  const results: Record<string, unknown>[] = [];
  const rows = [{ ...R("1", "c1"), claim: 41 }, { ...R("2", "c2"), claim: 42 }];
  const deps: Deps = {
    rpc: async (fn, args) => {
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: rows };
      if (fn === "zella_provider_deletion_dispatch") return { ok: true, data: "go" };
      results.push(args); return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id) => (id === "c2" ? 500 : 200),
  };
  await runOnce(deps, true);
  assertEquals(results, [{ p_id: "1", p_outcome: "done", p_error: null, p_claim: 41 }, { p_id: "2", p_outcome: "failed", p_error: "vapi 500", p_claim: 42 }]);
});
Deno.test("the dispatch step is asked with the claim's number; a stale claim sends nothing and records nothing", async () => {
  // CodeAnt on #232: a worker whose claim timed out and was reclaimed meanwhile must never send a second request
  const dispatched: Record<string, unknown>[] = [], results: Record<string, unknown>[] = [], deleted: string[] = [];
  const rows = [{ ...R("1", "c1"), claim: 7 }, { ...R("2", "c2"), claim: 8 }];
  const deps: Deps = {
    rpc: async (fn, args) => {
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: rows };
      if (fn === "zella_provider_deletion_dispatch") { dispatched.push(args); return { ok: true, data: args.p_id === "2" ? "stale" : "go" }; }
      results.push(args); return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id) => { deleted.push(id); return 200; },
  };
  assertEquals(await runOnce(deps, true), { done: 1, not_found: 0, failed: 0, unrecorded: 0, held: 1, dispatch_failed: 0 });
  assertEquals(dispatched, [{ p_id: "1", p_claim: 7 }, { p_id: "2", p_claim: 8 }]);
  assertEquals([deleted, results.map((r) => r.p_id)], [["c1"], ["1"]]);
});
Deno.test("a dispatch step that can't be reached is reported as a failure, never as a held row (CodeAnt on #232)", async () => {
  // OBS-1, NN-11: a database outage must not look like a legal hold skip; nothing is sent and nothing is recorded
  const deleted: string[] = [], results: unknown[] = [];
  const answers: Record<string, { ok: boolean; data: unknown }> = { "1": { ok: false, data: null }, "2": { ok: true, data: "maybe" }, "3": { ok: true, data: "held" } };
  const deps: Deps = {
    rpc: async (fn, args) => {
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: [R("1", "c1"), R("2", "c2"), R("3", "c3")] };
      if (fn === "zella_provider_deletion_dispatch") return answers[String(args.p_id)];
      results.push(args); return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id) => { deleted.push(id); return 200; },
  };
  assertEquals(await runOnce(deps, true), { done: 0, not_found: 0, failed: 0, unrecorded: 0, held: 1, dispatch_failed: 2 });
  assertEquals([deleted, results], [[], []]);
  // the run answers with a failure status, so the scheduler and the logs see it. The key is cleared first and put back
  // after: another test file in the same run may have set it (assistant-sync), and this check needs it unset first
  const before = Deno.env.get("VAPI_API_KEY");
  Deno.env.delete("VAPI_API_KEY");
  let res: Response, res2: Response;
  try {
    res = await handle(new Request("http://fn", { method: "POST", headers: { authorization: "Bearer server-key-for-tests-0123456789" } }), deps);
    Deno.env.set("VAPI_API_KEY", "test-secret");
    res2 = await handle(new Request("http://fn", { method: "POST", headers: { authorization: "Bearer server-key-for-tests-0123456789" } }), deps);
  } finally {
    if (before === undefined) Deno.env.delete("VAPI_API_KEY"); else Deno.env.set("VAPI_API_KEY", before);
  }
  assertEquals([res.status, (await res.json()).error], [200, "not_configured"]);
  assertEquals([res2.status, (await res2.json()).error], [502, "dispatch_failed"]);
});

// Assistants (D-276 spec §3.5): read first, and deleted only when the database confirms the assistant's own record
// names that row's business (zella_provider_deletion_assistant_check); a wrong id never deletes another business's or
// the platform's assistant.
const BIZ = "7e000000-0000-4000-8000-00000000000a", OTHER = "7e000000-0000-4000-8000-00000000000b";
const RA = (id: string, ext: string, claim = 5) => ({ id, provider: "vapi", kind: "assistant", external_id: ext, claim });
function fakeA(rows: unknown[], vapi: Record<string, { status: number; business?: string | null } | Error>, check?: (a: Record<string, unknown>) => { ok: boolean; data: unknown }) {
  const calls: string[] = [], results: Record<string, unknown>[] = [], deleted: string[] = [], read: string[] = [], checked: Record<string, unknown>[] = [];
  const deps: Deps = {
    rpc: async (fn, args) => {
      calls.push(fn === "zella_provider_deletions_claim" ? fn : `${fn.replace("zella_provider_deletion_", "")}:${args.p_id}`);
      if (fn === "zella_provider_deletions_claim") return { ok: true, data: rows };
      if (fn === "zella_provider_deletion_dispatch") return { ok: true, data: "go" };
      if (fn === "zella_provider_deletion_assistant_check") {
        checked.push(args);
        return check ? check(args) : { ok: true, data: args.p_meta_business === BIZ ? "ok" : "not_ours" };
      }
      results.push(args); return { ok: true, data: args.p_outcome };
    },
    vapiDelete: async (id, kind) => { deleted.push(`${kind}:${id}`); return 200; },
    vapiAssistant: async (id) => { read.push(id); const v = vapi[id]; if (v instanceof Error) throw v; return { status: v.status, businessId: v.business ?? null }; },
  };
  return { deps, calls, results, deleted, read, checked };
}
Deno.test("an assistant is read, checked by the database, then deleted (DELETE /assistant/{id})", async () => {
  const f = fakeA([RA("1", "asst-a")], { "asst-a": { status: 200, business: BIZ } });
  assertEquals(await runOnce(f.deps, true), { done: 1, not_found: 0, failed: 0, unrecorded: 0, held: 0, dispatch_failed: 0 });
  assertEquals(f.calls, ["zella_provider_deletions_claim", "dispatch:1", "assistant_check:1", "result:1"]);
  assertEquals([f.read, f.deleted], [["asst-a"], ["assistant:asst-a"]]);
  assertEquals(f.checked, [{ p_id: "1", p_claim: 5, p_meta_business: BIZ }]);
  assertEquals(f.results, [{ p_id: "1", p_outcome: "done", p_error: null, p_claim: 5 }]);
});
Deno.test("metadata naming another business, or none: not_ours, nothing deleted, recorded as failed", async () => {
  const f = fakeA([RA("1", "asst-b"), RA("2", "standby")], { "asst-b": { status: 200, business: OTHER }, standby: { status: 200, business: null } });
  assertEquals(await runOnce(f.deps, true), { done: 0, not_found: 0, failed: 2, unrecorded: 0, held: 0, dispatch_failed: 0 });
  assertEquals(f.deleted, []);
  assertEquals(f.results.map((r) => [r.p_outcome, r.p_error]), [["failed", "not_ours"], ["failed", "not_ours"]]);
  assertEquals(f.checked.map((c) => c.p_meta_business), [OTHER, null]);
});
Deno.test("an assistant already gone at Vapi (404 on the read) is done as not_found, without a delete", async () => {
  const f = fakeA([RA("1", "gone")], { gone: { status: 404 } });
  assertEquals((await runOnce(f.deps, true) as Record<string, number>).not_found, 1);
  assertEquals([f.deleted, f.checked.length], [[], 0]);
});
Deno.test("a read that fails, or a network error, is a failure retried later; nothing is deleted", async () => {
  const f = fakeA([RA("1", "a1"), RA("2", "a2")], { a1: { status: 500 }, a2: new TypeError("reset") });
  assertEquals((await runOnce(f.deps, true) as Record<string, number>).failed, 2);
  assertEquals([f.deleted, f.results.map((r) => r.p_error)], [[], ["vapi 500", "TypeError"]]);
});
Deno.test("the check can't be asked, or answers something unknown: nothing is deleted or recorded; the run answers 502", async () => {
  for (const ans of [{ ok: false, data: null }, { ok: true, data: "maybe" }]) {
    const f = fakeA([RA("1", "asst-a")], { "asst-a": { status: 200, business: BIZ } }, () => ans);
    assertEquals((await runOnce(f.deps, true) as Record<string, number>).dispatch_failed, 1);
    assertEquals([f.deleted, f.results], [[], []]);
  }
  const stale = fakeA([RA("1", "asst-a")], { "asst-a": { status: 200, business: BIZ } }, () => ({ ok: true, data: "not_sending" }));
  assertEquals((await runOnce(stale.deps, true) as Record<string, number>).held, 1);   // the claim moved on: a skip, nothing recorded
  assertEquals([stale.deleted, stale.results], [[], []]);
});
Deno.test("an odd assistant id is never read or sent; calls still go to /call", async () => {
  const f = fakeA([RA("1", "../x"), R("2", "c2")], {});
  await runOnce(f.deps, true);
  assertEquals([f.read, f.deleted, f.results.map((r) => r.p_error)], [[], ["call:c2"], ["unsupported", null]]);
});
