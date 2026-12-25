import { assertEquals } from "jsr:@std/assert@1";
import { PAGE, runExport, type Deps } from "./logic.ts";
import { handle } from "./index.ts";

type Json = Record<string, unknown>;
type Opts = { claim?: Json | null; rows?: Record<string, number>; files?: { bucket: string; path: string }[]; failUpload?: string; finish?: string;
  download?: (bucket: string, path: string) => Promise<{ body: Uint8Array; type: string } | "missing">; deleteAfterFirstPage?: string };
function world(opts: Opts = {}) {
  const calls: { fn: string; args: Json }[] = []; const uploads: string[] = []; const progress: Json[] = [];
  const counts = opts.rows ?? { businesses: 1, calls: 2, customers: PAGE + 3 };
  // each table's rows are keyed "<table>-<0000n>", read by key after p_after, as the database does
  const data: Record<string, string[]> = Object.fromEntries(Object.entries(counts).map(([t, n]) => [t, Array.from({ length: n }, (_, i) => `${t}-${String(i).padStart(5, "0")}`)]));
  const d: Deps = {
    rpc: async (fn, args) => {
      calls.push({ fn, args });
      if (fn === "zella_export_claim") return { data: opts.claim === undefined ? { id: "job1", token: "tok", progress: {} } : opts.claim, error: null };
      if (fn === "zella_export_tables") return { data: Object.keys(counts), error: null };
      if (fn === "zella_export_rows") {
        const t = args.p_table as string, after = args.p_after as string | null;
        const page = data[t].filter((k) => after === null || k > after).slice(0, PAGE);
        if (opts.deleteAfterFirstPage === t && after === null) data[t].splice(0, 1);   // a row already read is removed
        return { data: { rows: page.map((k) => ({ k })), next: page.length === PAGE ? page.at(-1) : null }, error: null };
      }
      if (fn === "zella_export_files") return { data: opts.files ?? [{ bucket: "business-documents", path: "b1/owner_identity/a.pdf" }], error: null };
      if (fn === "zella_export_progress" || fn === "zella_export_pause") { progress.push(structuredClone(args.p_progress as Json)); return { data: true, error: null }; }
      if (fn === "zella_export_finish") return { data: args.p_ok ? (opts.finish ?? "ready") : "approved", error: null };
      return { data: null, error: { message: "unknown" } };
    },
    upload: async (path, body) => { if (opts.failUpload && path.includes(opts.failUpload)) return false; uploads.push(path); bodies[path] = String(body); return true; },
    download: opts.download ?? (async () => ({ body: new Uint8Array([1, 2, 3]), type: "application/pdf" })),
  };
  const bodies: Record<string, string> = {};
  return { d, calls, uploads, progress, bodies };
}

Deno.test("an export writes every table page by page (the business's own row too), the files and a manifest", async () => {
  const w = world();
  assertEquals(await runExport(w.d), { job: "job1", status: "ready", tables: 3, files: 1 });
  assertEquals(w.uploads, ["job1/tables/businesses/0001.json", "job1/tables/calls/0001.json", "job1/tables/customers/0001.json", "job1/tables/customers/0002.json",
    "job1/files/business-documents/b1/owner_identity/a.pdf", "job1/manifest.json"]);
  assertEquals(w.calls.filter((c) => c.fn === "zella_export_rows" && c.args.p_table === "customers").map((c) => c.args.p_after), [null, `customers-${String(PAGE - 1).padStart(5, "0")}`]);
  const last = w.progress.at(-1)!;
  assertEquals([last.tables_done, (last.counts as Json).customers, last.files_done], [["businesses", "calls", "customers"], PAGE + 3, 1]);
  assertEquals(w.calls.at(-1)!.args, { p_id: "job1", p_token: "tok", p_ok: true, p_manifest: "job1/manifest.json", p_error: null });
});

Deno.test("the manifest lists what the export leaves out, the platform only columns too (D-96; CodeAnt nitpick on #283)", async () => {
  const w = world();
  await runExport(w.d);
  const left = JSON.parse(w.bodies["job1/manifest.json"]).left_out as string;
  // the exclusions sql/zella_export_no_model.sql adds (zella_export_platform_only), and the earlier ones still there
  for (const part of ["call_insights.model", "assistant_deliveries.problems", "agent_config_versions.sync_error",
    "and any column whose name contains the word model", "any column named for an AI provider or LLM",
    "integration_secrets", "crm_record_secrets", "email_unsubscribe_tokens", "secret columns", "call recording links"]) {
    assertEquals(left.includes(part), true, `left_out does not name ${part}: ${left}`);
  }
});

Deno.test("a row removed between pages never makes the next page skip one (pages are read by key)", async () => {
  const w = world({ rows: { customers: PAGE + 3 }, deleteAfterFirstPage: "customers" });
  assertEquals((await runExport(w.d)).status, "ready");
  const all = [...JSON.parse(w.bodies["job1/tables/customers/0001.json"]), ...JSON.parse(w.bodies["job1/tables/customers/0002.json"])].map((r: Json) => r.k);
  assertEquals(all.length, PAGE + 3);
  assertEquals(new Set(all).size, PAGE + 3);
});

Deno.test("a resumed export continues mid table from its saved key, and from its saved file list", async () => {
  const w = world({ claim: { id: "job1", token: "tok2", progress: { tables_done: ["businesses", "calls"], parts: ["job1/tables/customers/0001.json"], counts: { customers: PAGE },
      cursor: { table: "customers", after: `customers-${String(PAGE - 1).padStart(5, "0")}`, part: 1 },
      files: [{ bucket: "business-documents", path: "b1/x/old.pdf" }, { bucket: "record-files", path: "b1/r/new.png" }], files_done: 1 } },
    files: [{ bucket: "record-files", path: "b1/r/other.png" }] });   // the live list changed: the saved one is used
  assertEquals((await runExport(w.d)).status, "ready");
  assertEquals(w.uploads, ["job1/tables/customers/0002.json", "job1/files/record-files/b1/r/new.png", "job1/manifest.json"]);
  assertEquals(w.calls.some((c) => c.fn === "zella_export_files"), false);
  assertEquals((w.progress.at(-1)!.counts as Json).customers, PAGE + 3);
});

Deno.test("a file that fails to download hands the job back; one that is gone is listed in the manifest", async () => {
  const broken = world({ download: async () => { throw new Error("file read failed (503): b1/owner_identity/a.pdf"); } });
  const r = await runExport(broken.d);
  assertEquals([r.status, broken.progress.at(-1)!.files_done], ["handed_back", 0]);
  const gone = world({ download: async () => "missing" });
  assertEquals(await runExport(gone.d), { job: "job1", status: "ready", tables: 3, files: 0 });
  assertEquals(JSON.parse(gone.bodies["job1/manifest.json"]).files_gone_before_copy, ["business-documents/b1/owner_identity/a.pdf"]);
});

Deno.test("a failure hands the job back with the reason; nothing to do is quiet", async () => {
  const w = world({ failUpload: "customers" });
  const r = await runExport(w.d);
  assertEquals([r.status, r.error], ["handed_back", "customers: upload failed"]);
  const fin = w.calls.at(-1)!;
  assertEquals([fin.fn, fin.args.p_ok], ["zella_export_finish", false]);
  assertEquals((w.progress.at(-1)!.tables_done as string[]), ["businesses", "calls"]);   // resumes from here
  const none = world({ claim: null });
  assertEquals(await runExport(none.d), { job: null, status: "nothing_to_do" });
  assertEquals(none.calls.length, 1);
});

Deno.test("a run that uses up its time pauses with its progress (not a failed try), before any page read", async () => {
  let t = 0;
  const w = world();
  const r = await runExport({ ...w.d, now: () => (t += 70_000), budgetMs: 100_000 });
  assertEquals(r.status, "paused");
  assertEquals(w.calls.at(-1)!.fn, "zella_export_pause");
  assertEquals(w.calls.some((c) => c.fn === "zella_export_finish"), false);
  assertEquals(w.uploads.includes("job1/manifest.json"), false);
});

Deno.test("the worker answers only the server key", async () => {
  Deno.env.set("SUPABASE_URL", "http://db.test"); Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
  const real = globalThis.fetch; let called = 0;
  globalThis.fetch = (async () => { called++; return new Response("null"); }) as typeof fetch;
  try {
    for (const auth of [undefined, "Bearer user-jwt", "Bearer anon-key"]) {
      const r = await handle(new Request("http://fn/business-export", { method: "POST", headers: auth ? { authorization: auth } : {} }));
      assertEquals(r.status, 403);
    }
    assertEquals(called, 0);
    const ok = await handle(new Request("http://fn/business-export", { method: "POST", headers: { authorization: "Bearer server-key" } }));
    assertEquals(await ok.json(), { ok: true, job: null, status: "nothing_to_do", mail: { mailed: 0, failed: 0 }, purge: { status: "off", due: 0, done: 0, failed: 0 } });
    assertEquals((await handle(new Request("http://fn/business-export", { method: "GET" }))).status, 405);
  } finally { globalThis.fetch = real; }
});

// D-88 (owner, 4 Dec 2026): a ready export an owner asked for is mailed to that owner (V6), every run until it is
// queued; the database picks the address and keeps it to one email per export; the worker only renders the words.
import { mailOwners } from "./logic.ts";
// @ts-ignore: plain JavaScript module shared with the web app
import { EXPORT_LINK_PLACEHOLDER } from "../_shared/businessEmails.js";
Deno.test("mailOwners: each ready export gets the V6 email, rendered here, queued by the database; a failure is retried next run", async () => {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  let failFirst = true;
  const rpc = async (fn: string, args: Record<string, unknown>) => {
    calls.push({ fn, args });
    if (fn === "zella_export_unmailed") return { data: [{ id: "job1", business_id: "b1", business: "Glow Dental", expires_at: "2026-12-11T10:00:00Z" },
      { id: "job2", business_id: "b2", business: "Harbor Plumbing", expires_at: "2026-12-11T10:00:00Z" }], error: null };
    if (fn === "zella_export_mail_owner") {
      if (args.p_id === "job2" && failFirst) { failFirst = false; return { data: null, error: { message: "NOT_AN_OWNER" } }; }
      return { data: "email-" + args.p_id, error: null };
    }
    return { data: null, error: { message: "unknown" } };
  };
  const r = await mailOwners(rpc, "https://app.example.com");
  assertEquals(r, { mailed: 1, failed: 1 });
  const mails = calls.filter((c) => c.fn === "zella_export_mail_owner");
  assertEquals(mails.map((m) => m.args.p_id), ["job1", "job2"]);
  const m = mails[0].args as Record<string, string>;
  assertEquals(m.p_subject, "Your data export is ready");
  // D-92/D-84: the stored copy holds only the placeholder; the sender puts the real link in when it sends
  assertEquals(m.p_html.includes(EXPORT_LINK_PLACEHOLDER) && m.p_text.includes(EXPORT_LINK_PLACEHOLDER), true);
  assertEquals(/\/export\?|[0-9a-f]{64}/.test(m.p_html + m.p_text), false, "a usable link in the stored copy");
  assertEquals(m.p_html.includes("Download your export"), true);
  // the worker never names a recipient: the database picks the owner who asked
  assertEquals(Object.keys(m).sort(), ["p_html", "p_id", "p_subject", "p_text"]);
  // no app address: nothing is queued (a link that goes nowhere is never mailed)
  const none: string[] = [];
  assertEquals(await mailOwners(async (fn) => { none.push(fn); return { data: [{ id: "job1", business: "Glow Dental" }], error: null }; }, ""), { mailed: 0, failed: 0, skipped: "no_app_url" });
  assertEquals(none.includes("zella_export_mail_owner"), false);
  // CodeAnt (PR #269): "https://" alone has no host, so it is no app address either; spaces around a real one are
  // trimmed, as the rest of the setup does, so the email still goes out
  assertEquals(await mailOwners(async () => ({ data: [{ id: "job1", business: "Glow Dental" }], error: null }), "https://"), { mailed: 0, failed: 0, skipped: "no_app_url" });
  const spaced: string[] = [];
  const s = await mailOwners(async (fn) => { spaced.push(fn); return fn === "zella_export_unmailed" ? { data: [{ id: "job1", business: "Glow Dental" }], error: null } : { data: "email-1", error: null }; },
    "  https://app.example.com \n");
  assertEquals([s.mailed, spaced.includes("zella_export_mail_owner")], [1, true]);
});

Deno.test("runExport mails ready owner exports first, even when there is nothing to export", async () => {
  const w = world({ claim: null });
  const seen: string[] = [];
  const rpc = w.d.rpc;
  w.d.rpc = async (fn, args) => { seen.push(fn); if (fn === "zella_export_unmailed") return { data: [], error: null }; return rpc(fn, args); };
  w.d.appUrl = "https://app.example.com";
  assertEquals((await runExport(w.d)).status, "nothing_to_do");
  assertEquals(seen[0], "zella_export_unmailed");
});

// CodeAnt P2 (#269): the mail step's outcome is part of the worker's answer, so a missing app address or failing
// queueing shows in the run's result instead of disappearing behind "nothing_to_do"
Deno.test("runExport reports the mail step's outcome: skipped without an app address, failures counted", async () => {
  const none = world({ claim: null });
  none.d.appUrl = "";
  const rpc0 = none.d.rpc;
  none.d.rpc = async (fn, args) => fn === "zella_export_unmailed" ? { data: [{ id: "job1", business: "Glow Dental" }], error: null } : rpc0(fn, args);
  assertEquals(await runExport(none.d), { job: null, status: "nothing_to_do", mail: { mailed: 0, failed: 0, skipped: "no_app_url" } });

  const bad = world({ claim: null });
  bad.d.appUrl = "https://app.example.com";
  const rpc1 = bad.d.rpc;
  bad.d.rpc = async (fn, args) => fn === "zella_export_unmailed" ? { data: [{ id: "job1", business: "Glow Dental" }], error: null }
    : fn === "zella_export_mail_owner" ? { data: null, error: { message: "queue down" } } : rpc1(fn, args);
  assertEquals(await runExport(bad.d), { job: null, status: "nothing_to_do", mail: { mailed: 0, failed: 1 } });

  const thrown = world({ claim: null });
  thrown.d.appUrl = "https://app.example.com";
  const rpc2 = thrown.d.rpc;
  thrown.d.rpc = async (fn, args) => { if (fn === "zella_export_unmailed") throw new Error("network"); return rpc2(fn, args); };
  assertEquals(await runExport(thrown.d), { job: null, status: "nothing_to_do", mail: { mailed: 0, failed: 1, skipped: "error" } });
});

// CodeAnt P2 (#692, D-230): an export a customer erasure ended is finished by the database as "expired"; the worker
// reports that, not a refused finish or a failed try (NN-11)
Deno.test("a finish the database answers expired is reported as ended by an erasure", async () => {
  const w = world({ finish: "expired" });
  const r = await runExport(w.d);
  assertEquals([r.job, r.status], ["job1", "ended_for_erasure"]);
  assertEquals(w.calls.filter((c) => c.fn === "zella_export_finish").length, 1);
});

// CodeAnt P2 (#258): the error sent to zella_export_finish goes into the audit log, which staff with audit.view can
// read, so it never carries a stored file's path (a name such as "ana-lopez-passport.jpg" is personal data)
Deno.test("a file read or copy failure reaches the database without the file's path", async () => {
  const path = "b1/owner_identity/ana-lopez-passport.jpg";
  const read = world({ files: [{ bucket: "business-documents", path }], download: async () => { throw new Error(`file read failed (500): ${path}`); } });
  await runExport(read.d);
  const fin = read.calls.find((c) => c.fn === "zella_export_finish")!;
  assertEquals([fin.args.p_ok, fin.args.p_error], [false, "file read failed (500)"]);
  const copy = world({ files: [{ bucket: "business-documents", path }], failUpload: "ana-lopez" });
  await runExport(copy.d);
  const fin2 = copy.calls.find((c) => c.fn === "zella_export_finish")!;
  assertEquals([fin2.args.p_ok, fin2.args.p_error], [false, "file upload failed"]);
  // (the job's own progress keeps its file list to resume; it is server only and never audited)
  for (const c of [...read.calls, ...copy.calls].filter((c) => c.fn === "zella_export_finish")) {
    assertEquals(JSON.stringify(c.args).includes("ana-lopez"), false, "the finish call carried the path");
  }
});

// CodeAnt P2 (#258, 6 Dec): a storage request that never gets an answer throws with its address, the path in it
Deno.test("a storage request that never answers reaches the database without its address", async () => {
  const path = "b1/owner_identity/ana-lopez-passport.jpg", url = `https://x.supabase.co/storage/v1/object/business-documents/${path}`;
  const w = world({ files: [{ bucket: "business-documents", path }], download: async () => { throw new TypeError(`error sending request for url (${url}): connection reset`); } });
  await runExport(w.d);
  const fin = w.calls.find((c) => c.fn === "zella_export_finish")!;
  assertEquals([fin.args.p_ok, fin.args.p_error], [false, "error sending request for url ([address removed]): connection reset"]);
});
