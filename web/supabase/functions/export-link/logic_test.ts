// D-92 (owner, 4 Dec 2026): the export email's link. Only a POST (the page's "Download your export" button) hands out
// files, so a mail scanner that opens the link gets nothing; the code is hashed here and never reaches the database;
// wrong, expired and malformed codes get small answers with no internals.
import { assertEquals } from "jsr:@std/assert@1";
import { open, sha256Hex, type Deps } from "./logic.ts";

const JOB = "e5000000-0000-4000-8000-000000000001";
const TOKEN = "ab".repeat(32);
function deps(answer: { data?: unknown; error?: { message?: string } | null } = {}, limit: "ok" | "limited" | "unavailable" = "ok") {
  const calls: { fn: string; args: Record<string, unknown> }[] = []; const signed: unknown[] = [];
  const d: Deps = {
    rpc: async (fn, args) => { calls.push({ fn, args }); return { data: answer.data ?? null, error: answer.error ?? null }; },
    sign: async (paths, secs, opts) => { signed.push([paths, secs, opts]); return paths.map((p) => ({ path: p, url: `https://signed.example/${p}` })); },
    limit: async () => limit, ip: "203.0.113.9",
  };
  return { d, calls, signed };
}
const body = (o: unknown) => JSON.stringify(o);

Deno.test("export-link: a GET (a mail scanner or a preview opening the link) hands out nothing and reads nothing", async () => {
  const w = deps({ data: { paths: [`${JOB}/manifest.json`] } });
  for (const m of ["GET", "HEAD", "PUT"]) assertEquals((await open(m, "", w.d)).status, 405);
  assertEquals([w.calls.length, w.signed.length], [0, 0]);
});

Deno.test("export-link: the button's POST opens the export; the database gets only the code's hash; links last 5 minutes", async () => {
  const w = deps({ data: { business: "Glow Dental", expires_at: "2026-12-11T10:00:00Z", paths: [`${JOB}/manifest.json`, `${JOB}/tables/calls/0001.json`] } });
  const a = await open("POST", body({ job: JOB, token: TOKEN }), w.d);
  assertEquals(a.status, 200);
  assertEquals(w.calls, [{ fn: "zella_export_link_open", args: { p_job: JOB, p_hash: await sha256Hex(TOKEN) } }]);
  assertEquals(JSON.stringify(w.calls).includes(TOKEN), false, "the code reached the database");
  // signed as downloads (Content-Disposition: attachment from Storage), since the page's links are on another origin and
  // the download attribute alone can't make a cross-origin link download (CodeAnt, PR #269)
  assertEquals(w.signed, [[[`${JOB}/manifest.json`, `${JOB}/tables/calls/0001.json`], 300, { download: true }]]);
  assertEquals((a.body.files as unknown[]).length, 2);
  assertEquals(JSON.stringify(a.body).includes(TOKEN), false, "the answer echoes the code");
});

Deno.test("export-link: wrong, another business's, expired and malformed codes fail with small answers", async () => {
  assertEquals((await open("POST", body({ job: JOB, token: TOKEN }), deps({ error: { message: "LINK_INVALID" } }).d)).body.reason, "invalid");
  const exp = await open("POST", body({ job: JOB, token: TOKEN }), deps({ error: { message: "LINK_EXPIRED" } }).d);
  assertEquals([exp.status, exp.body.reason], [410, "expired"]);
  const broken = await open("POST", body({ job: JOB, token: TOKEN }), deps({ error: { message: "relation x does not exist at line 3" } }).d);
  assertEquals([broken.status, broken.body.reason, JSON.stringify(broken.body).includes("relation")], [503, "unavailable", false]);
  for (const bad of ["", "{", body({ job: JOB }), body({ job: "x", token: TOKEN }), body({ job: JOB, token: "short" }), body({ job: JOB, token: TOKEN, extra: 1 }), "x".repeat(3000)]) {
    const w = deps();
    const a = await open("POST", bad.length > 2000 ? null : bad, w.d);
    assertEquals([a.status >= 400, w.calls.length], [true, 0], bad.slice(0, 40));
  }
  assertEquals((await open("POST", body({ job: JOB, token: TOKEN }), deps({}, "limited").d)).status, 429);
  assertEquals((await open("POST", body({ job: JOB, token: TOKEN }), deps({}, "unavailable").d)).status, 503);
});

// D-368 (owner, 23 Dec 2026): a link works for 24 hours, and stops when its export ends (a customer in it was erased). The
// page shows the server's words, so each says what happened and how to ask for a new export; nothing about who was erased
Deno.test("export-link: an expired or stopped link says so in plain words, with how to get a new export", async () => {
  const say = async (m: string) => await open("POST", body({ job: JOB, token: TOKEN }), deps({ error: { message: m } }).d);
  const old = await say("LINK_EXPIRED"), ended = await say("LINK_ENDED"), wrong = await say("LINK_INVALID");
  assertEquals([old.status, old.body.reason, ended.status, ended.body.reason, wrong.status], [410, "expired", 410, "ended", 404]);
  for (const a of [old, ended, wrong]) assertEquals(/sign in to Zella Voice.*Settings.*Data management.*new export/i.test(String(a.body.message)), true, String(a.body.message));
  assertEquals(String(old.body.message).includes("24 hours"), true);
  assertEquals(/eras|deleted (customer|person)/i.test(String(ended.body.message)), false);
  for (const lim of ["limited", "unavailable"] as const) assertEquals(String((await open("POST", body({ job: JOB, token: TOKEN }), deps({}, lim).d)).body.message).length > 10, true);
});

// CodeAnt (PR #269): a file Storage couldn't sign is never left out of an answer that says the export is ready, and a
// database call that throws (network, the 10 second limit) answers "unavailable", never an unhandled error
Deno.test("export-link: a file that couldn't be signed, or a database call that throws, answers unavailable", async () => {
  const w = deps({ data: { business: "Glow Dental", paths: [`${JOB}/manifest.json`, `${JOB}/tables/calls/0001.json`] } });
  w.d.sign = async (paths) => [{ path: paths[0], url: "https://signed.example/a" }];
  assertEquals((await open("POST", body({ job: JOB, token: TOKEN }), w.d)).status, 503);
  const t = deps();
  t.d.rpc = async () => { throw new Error("TimeoutError"); };
  const a = await open("POST", body({ job: JOB, token: TOKEN }), t.d);
  assertEquals([a.status, a.body.reason], [503, "unavailable"]);
});
