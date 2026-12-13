// The record-files function with the database and storage mocked: who can call it, what it does with each verdict.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { handle } from "./index.ts";

Deno.env.set("SUPABASE_URL", "http://db.test");
Deno.env.set("ZELLA_SERVER_SECRET_KEY", "server-key");
Deno.env.set("SUPABASE_ANON_KEY", "anon-key");
const realFetch = globalThis.fetch;
const ID = "11111111-2222-3333-4444-555555555555";
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3]);
type Call = { url: string; method: string; headers: Record<string, string>; body: string };
const USER = "a0000000-0000-0000-0000-000000000002";
// Auth (who is signing in) answers USER for any token unless a test passes its own answer, and the shared rate limit
// counter (zella_rate_limit) allows every request unless a test passes its own limiter. Their calls are kept apart
// (limits), so `calls` holds only the work the function does; `all` holds every call, in order.
function mock(routes: (c: Call) => Response, fn: (calls: Call[], limits: Call[], all: Call[]) => Promise<void>,
  limiter: (c: Call) => Response = () => j(true), who: (c: Call) => Response = () => j({ id: USER })) {
  return async () => {
    const calls: Call[] = [], limits: Call[] = [], all: Call[] = [];
    globalThis.fetch = (async (url: string, init: RequestInit = {}) => {
      const c = { url, method: init.method ?? "GET", headers: (init.headers ?? {}) as Record<string, string>, body: typeof init.body === "string" ? init.body : "" };
      all.push(c);
      if (c.url.endsWith("/auth/v1/user")) return who(c);
      if (c.url.endsWith("/rpc/zella_rate_limit")) { limits.push(c); return limiter(c); }
      calls.push(c); return routes(c);
    }) as typeof fetch;
    try { await fn(calls, limits, all); } finally { globalThis.fetch = realFetch; }
  };
}
const j = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status });
const call = (body: unknown, auth?: string) => handle(new Request("http://fn/record-files", { method: "POST", body: JSON.stringify(body),
  headers: { "content-type": "application/json", ...(auth ? { authorization: auth } : {}) } }));
const finished = (mime = "image/png") => j({ id: ID, status: "checking", path: "b/r/f.png", mime_type: mime, size_bytes: 11 });
function storage(bytes: Uint8Array) {
  return (c: Call) => c.url.endsWith("zella_finish_record_file") ? finished()
    : c.url.startsWith("http://db.test/storage/v1/object/record-files/") && c.method === "GET" ? new Response(bytes as Uint8Array<ArrayBuffer>)
    : c.url.endsWith("zella_record_file_checked") ? j({ ok: true })
    : c.method === "DELETE" ? j([]) : j({}, 404);
}

Deno.test("a real PNG: finished as the uploader, read and judged as the server, ready", mock(storage(PNG), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
  assertEquals(r.status, 200); assertEquals(await r.json(), { ok: true, status: "ready" });
  assertEquals(calls[0].headers.Authorization, "Bearer user-jwt"); // the uploader's own permissions
  assertEquals(calls[0].headers.apikey, "anon-key");
  assertEquals(calls[1].headers.Authorization, "Bearer server-key");
  const v = JSON.parse(calls[2].body); assertEquals([v.p_ok, v.p_size, v.p_sha256.length], [true, 11, 64]);
  assertEquals(calls.some((c) => c.method === "DELETE"), false);
}));
Deno.test("a script renamed .png: rejected, verdict recorded, stored copy deleted", mock(storage(new TextEncoder().encode("<script>x</script>")), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
  assertEquals(r.status, 422); assertEquals((await r.json()).status, "rejected");
  assertEquals(JSON.parse(calls[2].body).p_ok, false);
  const del = calls.find((c) => c.method === "DELETE")!; assertEquals(JSON.parse(del.body), { prefixes: ["b/r/f.png"] });
  assertEquals(del.headers.Authorization, "Bearer server-key");
}));
Deno.test("not signed in, or presenting the server key as a user: refused before anything", mock(() => j({}), async (calls) => {
  assertEquals((await call({ action: "check", file_id: ID })).status, 401);
  assertEquals((await call({ action: "check", file_id: ID }, "Bearer server-key")).status, 401);
  assertEquals(calls.length, 0);
}));
Deno.test("someone else's file (database says no): 403, nothing read", mock((c) => c.url.endsWith("zella_finish_record_file") ? j({ message: "NOT_ALLOWED" }, 400) : j({}, 500), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer other-user");
  assertEquals(r.status, 403); assertEquals(calls.length, 1);
}));
Deno.test("expired or forged sign-in (the database refuses the token): 401", mock(() => j({ message: "JWT expired" }, 401), async (calls) => {
  assertEquals((await call({ action: "check", file_id: ID }, "Bearer forged")).status, 401); assertEquals(calls.length, 1);
}));
Deno.test("upload never arrived: 400", mock((c) => j({ message: "UPLOAD_MISSING" }, 400), async () => {
  assertEquals((await call({ action: "check", file_id: ID }, "Bearer u")).status, 400);
}));
Deno.test("already judged: answers with its status, no second check", mock(() => j({ id: ID, status: "ready" }), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer u");
  assertEquals(await r.json(), { ok: true, status: "ready" }); assertEquals(calls.length, 1);
}));
Deno.test("storage unreachable: 503 and the file stays checking (retry later)", mock((c) => c.url.endsWith("zella_finish_record_file") ? finished() : j({}, 500), async (calls) => {
  assertEquals((await call({ action: "check", file_id: ID }, "Bearer u")).status, 503);
  assertEquals(calls.some((c) => c.url.endsWith("zella_record_file_checked")), false);
}));
Deno.test("bad requests", mock(() => j({}), async () => {
  assertEquals((await call({ action: "check", file_id: "x" }, "Bearer u")).status, 400);
  assertEquals((await call({ action: "nope" }, "Bearer u")).status, 400);
  assertEquals((await handle(new Request("http://fn/record-files", { method: "GET" }))).status, 405);
  assertEquals((await handle(new Request("http://fn/record-files", { method: "POST", body: "{" }))).status, 400);
}));
Deno.test("cleanup: server only; deletes listed objects then records them purged", mock((c) =>
  c.url.endsWith("zella_record_file_cleanup") ? j(["b/r/old.pdf", "b/r/orphan.png"]) : c.method === "DELETE" ? j([]) : j(null), async (calls) => {
  assertEquals((await call({ action: "cleanup" }, "Bearer user-jwt")).status, 403);
  assertEquals(calls.length, 0);
  const r = await call({ action: "cleanup" }, "Bearer server-key");
  assertEquals(await r.json(), { ok: true, deleted: 2 });
  assertEquals(calls.map((c) => c.url.split("/").pop()), ["zella_record_file_cleanup", "record-files", "zella_record_files_purged"]);
  assertEquals(JSON.parse(calls[2].body).p_paths, ["b/r/old.pdf", "b/r/orphan.png"]);
}));
Deno.test("cleanup: storage delete fails, nothing marked purged (next run retries)", mock((c) =>
  c.url.endsWith("zella_record_file_cleanup") ? j(["b/r/old.pdf"]) : c.method === "DELETE" ? j({}, 500) : j(null), async (calls) => {
  assertEquals((await call({ action: "cleanup" }, "Bearer server-key")).status, 503);
  assertEquals(calls.some((c) => c.url.endsWith("zella_record_files_purged")), false);
}));

Deno.test("cleanup: purge record failure is distinct and retryable", mock((c) =>
  c.url.endsWith("zella_record_file_cleanup") ? j(["b/r/old.pdf"]) : c.method === "DELETE" ? j([]) : j({}, 500), async () => {
  const r = await call({ action: "cleanup" }, "Bearer server-key");
  assertEquals(r.status, 503);
  assertEquals(await r.json(), { ok: false, error: "purge_record_failed" });
}));
Deno.test("an outbound call that times out answers 503 try_again with CORS, not an unhandled error (BE-3)", async () => {
  let signal: AbortSignal | undefined;
  globalThis.fetch = ((_url: string, init: RequestInit = {}) => { signal = init.signal ?? undefined; return Promise.reject(new DOMException("timed out", "TimeoutError")); }) as typeof fetch;
  try {
    const r = await handle(new Request("http://fn/record-files", { method: "POST", body: JSON.stringify({ action: "check", file_id: ID }),
      headers: { "content-type": "application/json", authorization: "Bearer member-jwt", origin: "http://localhost:5173" } }));
    assertEquals(r.status, 503);
    assertEquals(await r.json(), { ok: false, error: "try_again" });
    assertEquals(r.headers.get("access-control-allow-origin"), "http://localhost:5173");   // a known origin (SEC-15)
    assertEquals(signal instanceof AbortSignal, true);
  } finally { globalThis.fetch = realFetch; }
});
Deno.test("a body over the size limit answers 413 (SEC-12)", async () => {
  const r = await handle(new Request("http://fn/record-files", { method: "POST", body: JSON.stringify({ action: "check", pad: "x".repeat(20_000) }), headers: { "content-type": "application/json" } }));
  assertEquals(r.status, 413);
});

// BIZ-18a: never confirmed verification uploads, server only
const BIZ = "b1000000-0000-0000-0000-000000000001";
const orphans = (list: unknown[], opts: { del?: number; note?: number } = {}) => (c: Call) =>
  c.url.endsWith("zella_document_orphans") ? j(list)
  : c.url.endsWith("zella_document_orphans_removed") ? j(null, opts.note ?? 200)
  : c.method === "DELETE" ? j([], opts.del ?? 200) : j({}, 404);
Deno.test("documents_cleanup: only with the server key, nothing read otherwise", mock(orphans([`${BIZ}/owner_identity/a.pdf`]), async (calls) => {
  for (const auth of [undefined, "Bearer user-jwt", "Bearer anon-key"]) assertEquals((await call({ action: "documents_cleanup" }, auth)).status, 403);
  assertEquals(calls.length, 0);
}));
Deno.test("documents_cleanup: deletes the listed orphans from business-documents and audits the run", mock(orphans([`${BIZ}/owner_identity/a.pdf`, `${BIZ}/business_registration/b.png`, "../escape", "no-folder.pdf"]), async (calls) => {
  const r = await call({ action: "documents_cleanup" }, "Bearer server-key");
  assertEquals(r.status, 200); assertEquals(await r.json(), { ok: true, deleted: 2 });
  const del = calls.find((c) => c.method === "DELETE")!;
  assertEquals(del.url, "http://db.test/storage/v1/object/business-documents");
  assertEquals(JSON.parse(del.body), { prefixes: [`${BIZ}/owner_identity/a.pdf`, `${BIZ}/business_registration/b.png`] });
  assertEquals(JSON.parse(calls.find((c) => c.url.endsWith("zella_document_orphans_removed"))!.body), { p_paths: [`${BIZ}/owner_identity/a.pdf`, `${BIZ}/business_registration/b.png`] });
}));
Deno.test("documents_cleanup: nothing to do writes nothing; a failed delete is not audited", async () => {
  await mock(orphans([]), async (calls) => {
    assertEquals(await (await call({ action: "documents_cleanup" }, "Bearer server-key")).json(), { ok: true, deleted: 0 });
    assertEquals(calls.length, 1);
  })();
  await mock(orphans([`${BIZ}/owner_identity/a.pdf`], { del: 500 }), async (calls) => {
    const r = await call({ action: "documents_cleanup" }, "Bearer server-key");
    assertEquals(r.status, 503); assertEquals(calls.some((c) => c.url.endsWith("zella_document_orphans_removed")), false);
  })();
});

// SEC-15: the shared CORS rule (_shared/cors.ts), not "*": only known origins get Access-Control-Allow-Origin
Deno.test("CORS: a known origin is answered with its own origin, an unknown one gets no Allow-Origin, even on errors", mock(() => j({}), async () => {
  const ask = (origin: string, method = "POST") => handle(new Request("http://fn/record-files", method === "OPTIONS" ? { method, headers: { origin } }
    : { method, body: JSON.stringify({ action: "check", file_id: "x" }), headers: { "content-type": "application/json", authorization: "Bearer u", origin } }));
  const known = await ask("http://localhost:5173"), unknown = await ask("https://evil.example");
  assertEquals([known.status, known.headers.get("access-control-allow-origin")], [400, "http://localhost:5173"]);
  assertEquals([unknown.status, unknown.headers.get("access-control-allow-origin")], [400, null]);
  const pre = await ask("https://evil.example", "OPTIONS"), preKnown = await ask("http://localhost:5173", "OPTIONS");
  assertEquals([pre.headers.get("access-control-allow-origin"), preKnown.headers.get("access-control-allow-origin")], [null, "http://localhost:5173"]);
}));

// The server key is compared in constant time (_shared/same_text.ts), never with === or !==
Deno.test("cleanup and documents_cleanup compare the server key with sameText, not a plain comparison", () => {
  const src = Deno.readTextFileSync(new URL("./index.ts", import.meta.url));
  assert(!/[!=]==\s*`Bearer \$\{server\}`/.test(src), "plain comparison of the server key");
  assertEquals(src.match(/!sameText\(userAuth, `Bearer \$\{server\}`\)/g)?.length, 2);
});

// SEC-12: "check" is rate limited by the shared counter (_shared/rate_limit.ts), per signed-in person before anything
// is read, then per business once the database has confirmed the uploader may finish this file. Fails closed.
const BIZ_PATH = "c0000000-0000-0000-0000-000000000004/r/f.png";
const finishedIn = (path: string) => (c: Call) => c.url.endsWith("zella_finish_record_file") ? j({ id: ID, status: "checking", path, mime_type: "image/png", size_bytes: 11 })
  : c.url.startsWith("http://db.test/storage/v1/object/record-files/") && c.method === "GET" ? new Response(PNG.buffer as ArrayBuffer)
  : c.url.endsWith("zella_record_file_checked") ? j({ ok: true }) : j({}, 404);
Deno.test("rate limits, check: per person (30 a minute) then per business (120 a minute), with the server key, in order", mock(finishedIn(BIZ_PATH), async (calls, limits, all) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
  assertEquals(r.status, 200);
  assertEquals(limits.map((c) => JSON.parse(c.body)), [{ p_key: `record-files:user:${USER}`, p_max: 30, p_window_seconds: 60 },
    { p_key: "record-files:business:c0000000-0000-0000-0000-000000000004", p_max: 120, p_window_seconds: 60 }]);
  assert(limits.every((c) => c.headers.Authorization === "Bearer server-key"));
  assert(all.indexOf(limits[0]) < all.indexOf(calls[0]));   // the person is counted before the database is asked
  assert(all.indexOf(limits[1]) < all.indexOf(calls[1]));   // the business before its stored bytes are read
}));
Deno.test("rate limits, check: a person over the limit gets 429 with the app's wording; nothing is read", mock(finishedIn(BIZ_PATH), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
  assertEquals([r.status, await r.json()], [429, { ok: false, error: "rate_limited", message: "Too many attempts. Wait a minute and try again." }]);
  assertEquals(calls.length, 0);
}, () => j(false)));
Deno.test("rate limits, check: a business over the limit gets 429; its stored bytes are not read", mock(finishedIn(BIZ_PATH), async (calls) => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
  assertEquals(r.status, 429);
  assertEquals(calls.map((c) => c.url.split("/").pop()), ["zella_finish_record_file"]);
}, (c) => j(!JSON.parse(c.body).p_key.startsWith("record-files:business:"))));
Deno.test("rate limits, check: a counter that can't be checked refuses (fails closed)", async () => {
  for (const limiter of [() => j({ message: "boom" }, 500), () => j(null)]) {
    await mock(finishedIn(BIZ_PATH), async (calls) => {
      const r = await call({ action: "check", file_id: ID }, "Bearer user-jwt");
      assertEquals([r.status, await r.json()], [503, { ok: false, error: "try_again" }]);
      assertEquals(calls.length, 0);
    }, limiter)();
  }
});
Deno.test("rate limits, check: a sign-in Auth refuses is 401 and counts nothing", mock(finishedIn(BIZ_PATH), async (calls, limits) => {
  assertEquals((await call({ action: "check", file_id: ID }, "Bearer forged")).status, 401);
  assertEquals([calls.length, limits.length], [0, 0]);
}, () => j(true), () => j({ message: "invalid JWT" }, 401)));
Deno.test("check: a file_id that isn't a UUID (all hyphens, wrong groups) is a bad request, nothing is asked", mock(() => j({}), async (calls) => {
  for (const id of ["-".repeat(36), "1111111122223333444455555555555555-5", "11111111-2222-3333-4444-55555555555g"]) {
    assertEquals((await call({ action: "check", file_id: id }, "Bearer user-token")).status, 400, id);
  }
  assertEquals(calls.length, 0);
}));
Deno.test("check: a file removed while its bytes were read answers removed, not ready", mock((c) =>
  c.url.endsWith("zella_record_file_checked") ? j({ id: ID, status: "removed" }) : storage(PNG)(c), async () => {
  const r = await call({ action: "check", file_id: ID }, "Bearer user-token");
  assertEquals([r.status, await r.json()], [200, { ok: false, status: "removed" }]);
}));
