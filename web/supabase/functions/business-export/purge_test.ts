// Zella Voice: the export file purge worker (purge.ts). The database hands out exactly which files to delete; the worker
// deletes only those, only inside the export they belong to, and reports each export back. Stubbed storage only (QA-1).
import { assertEquals } from "jsr:@std/assert@1";
import { runPurge, type PurgeDeps } from "./purge.ts";
import { handle } from "./index.ts";

type Json = Record<string, unknown>;
function world(claim: Json | null, opts: { failRemove?: boolean; claimError?: boolean } = {}) {
  const results: Json[] = []; const removed: string[][] = [];
  const d: PurgeDeps = {
    rpc: async (fn, args) => {
      if (fn === "zella_export_files_purge_claim") return opts.claimError ? { data: null, error: { message: "down" } } : { data: claim, error: null };
      if (fn === "zella_export_files_purge_result") { results.push(args); return { data: args.p_ok ? "done" : "failed", error: null }; }
      return { data: null, error: { message: "unknown" } };
    },
    remove: async (paths) => { removed.push(paths); return !opts.failRemove; },
  };
  return { d, results, removed };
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
  assertEquals(await runPurge(w.d), { status: "ok", done: 2, failed: 0 });
  assertEquals(w.removed, [["job-a/manifest.json", "job-a/tables/customers/0001.json"], ["job-b/manifest.json"]]);
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: true, p_error: null }, { p_job: "job-b", p_token: "t2", p_ok: true, p_error: null }]);
});

Deno.test("an export with no files left is reported without a storage call", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: [] }] });
  assertEquals(await runPurge(w.d), { status: "ok", done: 1, failed: 0 });
  assertEquals(w.removed, []);
});

Deno.test("a path outside its own export is never deleted; the export is reported failed", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json", "job-b/manifest.json"] }] });
  assertEquals(await runPurge(w.d), { status: "ok", done: 0, failed: 1 });
  assertEquals(w.removed, []);
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: false, p_error: "a path outside its export" }]);
});

Deno.test("a storage failure is reported, so the database retries it later", async () => {
  const w = world({ live: true, items: [{ job: "job-a", token: "t1", paths: ["job-a/manifest.json"] }] }, { failRemove: true });
  assertEquals(await runPurge(w.d), { status: "ok", done: 0, failed: 1 });
  assertEquals(w.results, [{ p_job: "job-a", p_token: "t1", p_ok: false, p_error: "storage delete failed" }]);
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
    return new Response(JSON.stringify("done"));
  }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals((await r.json()).purge, { status: "ok", done: 1, failed: 0 });
    const del = seen.find((s) => s.method === "DELETE");
    assertEquals(del?.url, "http://db.test/storage/v1/object/business-exports");
    assertEquals(JSON.parse(del?.body ?? "{}"), { prefixes: ["job-a/manifest.json"] });
    assertEquals(JSON.parse(seen.at(-1)?.body ?? "{}"), { p_job: "job-a", p_token: "t1", p_ok: true, p_error: null });
  } finally { globalThis.fetch = real; }
});
