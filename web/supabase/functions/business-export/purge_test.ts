// Zella Voice: the export file purge worker (purge.ts). The database hands out exactly which files to delete; the worker
// deletes only those, only inside the export they belong to, and reports each export back. Stubbed storage only (QA-1).
import { assertEquals } from "jsr:@std/assert@1";
import { runPurge, type PurgeDeps } from "./purge.ts";
import { handle } from "./index.ts";

type Json = Record<string, unknown>;
function world(claim: Json | null, opts: { failRemove?: boolean; claimError?: boolean; dispatch?: Record<string, string>; result?: Record<string, string | null> } = {}) {
  const results: Json[] = []; const removed: string[][] = []; const dispatched: string[] = [];
  const d: PurgeDeps = {
    rpc: async (fn, args) => {
      if (fn === "zella_export_files_purge_claim") return opts.claimError ? { data: null, error: { message: "down" } } : { data: claim, error: null };
      if (fn === "zella_export_files_purge_dispatch") { dispatched.push(String(args.p_job)); return { data: opts.dispatch?.[String(args.p_job)] ?? "go", error: null }; }
      if (fn === "zella_export_files_purge_result") {
        results.push(args);
        const r = opts.result?.[String(args.p_job)];
        if (r === null) return { data: null, error: { message: "down" } };
        return { data: r ?? (args.p_ok ? "done" : "failed"), error: null };
      }
      return { data: null, error: { message: "unknown" } };
    },
    remove: async (paths) => { removed.push(paths); return !opts.failRemove; },
  };
  return { d, results, removed, dispatched };
}

Deno.test("switched off: nothing is deleted and nothing is reported", async () => {
  const w = world({ live: false, due: 3, items: [] });
  assertEquals(await runPurge(w.d), { status: "off", due: 3, done: 0, failed: 0 });
  assertEquals(w.removed, []); assertEquals(w.results, []);
});

Deno.test("deletes exactly the paths the database handed out, export by export, and reports each", async () => {
  const w = world({ live: true, items: [
    { job: "job-a", token: "t1", paths: ["job-a/manifest.json", "job-a/tables/customers/0001.json"] },
    { job: "job-b", token: "t2", paths: ["job-b/manifest.json"] }] });
  assertEquals(await runPurge(w.d), { status: "ok", done: 2, more: 0, failed: 0, held: 0, unrecorded: 0, dispatch_failed: 0 });
  assertEquals(w.removed, [["job-a/manifest.json", "job-a/tables/customers/0001.json"], ["job-b/manifest.json"]]);
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: true, p_error: null }, { p_job: "job-b", p_token: "t2", p_ok: true, p_error: null }]);
});

Deno.test("an export with no files left is reported without a storage call", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: [] }] });
  assertEquals(await runPurge(w.d), { status: "ok", done: 1, more: 0, failed: 0, held: 0, unrecorded: 0, dispatch_failed: 0 });
  assertEquals(w.removed, []);
});

Deno.test("a path outside its own export is never deleted; the export is reported failed", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json", "job-b/manifest.json"] }] });
  assertEquals(await runPurge(w.d), { status: "ok", done: 0, more: 0, failed: 1, held: 0, unrecorded: 0, dispatch_failed: 0 });
  assertEquals(w.removed, []);
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: false, p_error: "a path outside its export" }]);
});

// CodeAnt on #700: the check refused every name with two dots in it, so an export holding one was never purged
Deno.test("a file name with dots in it is deleted like any other", async () => {
  const paths = ["job-a/files/record-files/b1/report..2024.pdf", "job-a/files/record-files/b1/..hidden", "job-a/files/record-files/b1/end..", "job-a/files/record-files/b1/a...b/x.jpg",
    "job-a/files/record-files/b1/50%2E%2E.pdf", "job-a/files/record-files/b1/.../x.jpg"];
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths }] });
  assertEquals((await runPurge(w.d)).done, 1);
  assertEquals(w.removed, [paths]);
});

Deno.test("a path that climbs out of its export's folder is never deleted", async () => {
  for (const p of ["job-a/../job-b/manifest.json", "job-a/files/../../job-b/x.pdf", "job-a/..", "job-a/files/..", "job-a/..\\job-b\\x.pdf", "job-a/files\\..\\..\\job-b", "../job-b/x.pdf", "job-ab/x.pdf", "/job-a/x.pdf", "job-a"]) {
    const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json", p] }] });
    assertEquals((await runPurge(w.d)).failed, 1, p);
    assertEquals(w.removed, [], p);
    assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: false, p_error: "a path outside its export" }], p);
  }
});

Deno.test("a storage failure is reported, so the database retries it later", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json"] }] }, { failRemove: true });
  assertEquals(await runPurge(w.d), { status: "ok", done: 0, more: 0, failed: 1, held: 0, unrecorded: 0, dispatch_failed: 0 });
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: false, p_error: "storage delete failed" }]);
});

Deno.test("each export's files are deleted only after the dispatch step says go (legal hold, PRV-4)", async () => {
  const w = world({ live: true, items: [
    { job: "job-a", token: "t1", paths: ["job-a/manifest.json"] },
    { job: "job-b", token: "t2", paths: ["job-b/manifest.json"] },
    { job: "job-c", token: "t3", paths: ["job-c/manifest.json"] }] },
    { dispatch: { "job-b": "held", "job-c": "not_this_claim" } });
  assertEquals(await runPurge(w.d), { status: "ok", done: 1, more: 0, failed: 0, held: 2, unrecorded: 0, dispatch_failed: 0 });
  assertEquals(w.dispatched, ["job-a", "job-b", "job-c"]);
  assertEquals(w.removed, [["job-a/manifest.json"]]);
  // a held or stale item is not reported: the database already put it back (or another claim owns it)
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: true, p_error: null }]);
});

Deno.test("the dispatch step failing deletes nothing and reports nothing", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json"] }] });
  const rpc = w.d.rpc;
  w.d.rpc = async (fn, args) => fn === "zella_export_files_purge_dispatch" ? { data: null, error: { message: "down" } } : rpc(fn, args);
  // CodeAnt P2 (#700): a dispatch call that failed is not a hold: the run is try_again, so the scheduler sees it
  assertEquals(await runPurge(w.d), { status: "try_again", done: 0, more: 0, failed: 0, held: 0, unrecorded: 0, dispatch_failed: 1 });
  assertEquals(w.removed, []); assertEquals(w.results, []);
});

// CodeAnt Major (#700, 9 Dec): a dispatch or result call that throws (a fetch rejected) never abandons the rest of
// the batch: that item counts as dispatch_failed or unrecorded, the next one goes on, and the run is try_again
Deno.test("a dispatch or report call that throws is counted, and the rest of the batch goes on", async () => {
  const w = world({ live: true, items: [
    { job: "job-a", token: "t1", paths: ["job-a/manifest.json"] },
    { job: "job-b", token: "t2", paths: ["job-b/manifest.json"] },
    { job: "job-c", token: "t3", paths: ["job-c/manifest.json"] }] });
  const rpc = w.d.rpc;
  w.d.rpc = async (fn, args) => {
    if (fn === "zella_export_files_purge_dispatch" && args.p_job === "job-a") throw new TypeError("connection reset");
    if (fn === "zella_export_files_purge_result" && args.p_job === "job-b") throw new TypeError("connection reset");
    return rpc(fn, args);
  };
  assertEquals(await runPurge(w.d), { status: "try_again", done: 1, more: 0, failed: 0, held: 0, unrecorded: 1, dispatch_failed: 1 });
  assertEquals(w.removed, [["job-b/manifest.json"], ["job-c/manifest.json"]]);
});

// CodeAnt P2 (#700): only the database's "done" counts as done; "more" (files left), a stale claim or a report that
// didn't arrive are not success
Deno.test("an export counts as done only when the database answers done", async () => {
  const w = world({ live: true, items: [
    { job: "job-a", token: "t1", paths: ["job-a/manifest.json"] },
    { job: "job-b", token: "t2", paths: ["job-b/manifest.json"] },
    { job: "job-c", token: "t3", paths: ["job-c/manifest.json"] },
    { job: "job-d", token: "t4", paths: ["job-d/manifest.json"] }] },
    { result: { "job-b": "more", "job-c": "not_this_claim", "job-d": null } });
  assertEquals(await runPurge(w.d), { status: "try_again", done: 1, more: 1, failed: 0, held: 0, unrecorded: 2, dispatch_failed: 0 });
});

Deno.test("the claim failing deletes nothing", async () => {
  const w = world(null, { claimError: true });
  assertEquals((await runPurge(w.d)).status, "try_again");
  assertEquals(w.removed, []);
});

Deno.test("the worker deletes the handed out paths in the business-exports bucket with the server key, then reports", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
  const real = globalThis.fetch; const seen: { url: string; method: string; body: string }[] = [];
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input); seen.push({ url, method: init?.method ?? "GET", body: String(init?.body ?? "") });
    if (url.endsWith("/rpc/zella_export_claim")) return new Response("null");
    if (url.endsWith("/rpc/zella_export_files_purge_claim")) return new Response(JSON.stringify({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json"] }] }));
    if (url.endsWith("/rpc/zella_export_files_purge_dispatch")) return new Response(JSON.stringify("go"));
    return new Response(JSON.stringify("done"));
  }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals((await r.json()).purge, { status: "ok", done: 1, more: 0, failed: 0, held: 0, unrecorded: 0, dispatch_failed: 0 });
    const del = seen.find((s) => s.method === "DELETE");
    assertEquals(del?.url, "http://db.test/storage/v1/object/business-exports");
    assertEquals(JSON.parse(del?.body ?? "{}"), { prefixes: ["job-a/manifest.json"] });
    assertEquals(JSON.parse(seen.at(-1)?.body ?? "{}"), { p_job: "job-a", p_token: "t1", p_ok: true, p_error: null });
  } finally { globalThis.fetch = real; }
});

Deno.test("the export step failing still lets the purge run; the run answers try_again", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
  const real = globalThis.fetch; const seen: string[] = [];
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = String(input); seen.push(`${init?.method ?? "GET"} ${url}`);
    if (url.endsWith("/rpc/zella_export_claim")) throw new TypeError("connection reset");
    if (url.endsWith("/rpc/zella_export_files_purge_claim")) return new Response(JSON.stringify({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json"] }] }));
    if (url.endsWith("/rpc/zella_export_files_purge_dispatch")) return new Response(JSON.stringify("go"));
    return new Response(JSON.stringify("done"));
  }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals(r.status, 503);
    assertEquals(await r.json(), { ok: false, error: "try_again", purge: { status: "ok", done: 1, more: 0, failed: 0, held: 0, unrecorded: 0, dispatch_failed: 0 } });
    assertEquals(seen.includes("DELETE http://db.test/storage/v1/object/business-exports"), true);
  } finally { globalThis.fetch = real; }
});

// CodeAnt P2 (#700): a purge that could not claim is a failed run (503), even when the export step had nothing to do
Deno.test("the purge claim failing answers try_again (503)", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
  const real = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request) => {
    const url = String(input);
    if (url.endsWith("/rpc/zella_export_files_purge_claim")) return new Response("database down", { status: 500 });
    return new Response("null");
  }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals(r.status, 503);
    const body = await r.json();
    assertEquals([body.ok, body.error, body.purge?.status], [false, "try_again", "try_again"]);
  } finally { globalThis.fetch = real; }
});

// CodeAnt P2 (#700): the export step's claim failing (runExport answers try_again, it doesn't throw) is a failed run
// too, even when the purge went well
Deno.test("the export claim failing answers try_again (503) even when the purge went well", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
  const real = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request) => {
    const url = String(input);
    if (url.endsWith("/rpc/zella_export_claim")) return new Response("database down", { status: 500 });
    if (url.endsWith("/rpc/zella_export_files_purge_claim")) return new Response(JSON.stringify({ live: true, items: [] }));
    return new Response("null");
  }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals(r.status, 503);
    const body = await r.json();
    assertEquals([body.ok, body.error, body.export?.status, body.purge?.status], [false, "try_again", "try_again", "ok"]);
  } finally { globalThis.fetch = real; }
});
