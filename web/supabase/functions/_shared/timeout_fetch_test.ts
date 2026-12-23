import { DB_TIMEOUT_MS, fetchWithTimeout } from "./timeout_fetch.ts";

function eq(a: unknown, b: unknown, m: string) { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(m + ": " + JSON.stringify(a) + " !== " + JSON.stringify(b)); }

// a fake fetch that never answers on its own, only when its signal aborts
const hanging = (seen: { init?: RequestInit }) => ((_input: unknown, init?: RequestInit) => {
  seen.init = init;
  return new Promise<Response>((_, reject) => init?.signal?.addEventListener("abort", () => reject(init.signal!.reason)));
}) as typeof fetch;

Deno.test("a call that hangs gives up after its time limit with an error, never an answer", async () => {
  const seen: { init?: RequestInit } = {};
  const f = fetchWithTimeout(30, hanging(seen));
  const started = Date.now();
  let failed = false;
  try { await f("https://db.example/rest/v1/rpc/x", { method: "POST", body: "{}" }); } catch { failed = true; }
  eq(failed, true, "rejected");
  eq(Date.now() - started < 2000, true, "gave up quickly");
  eq(seen.init?.method, "POST", "other settings kept");
});

Deno.test("a caller's own signal still cancels the call", async () => {
  const seen: { init?: RequestInit } = {};
  const own = new AbortController();
  const f = fetchWithTimeout(60_000, hanging(seen));
  const p = f("https://db.example/x", { signal: own.signal }).then(() => "answered", () => "cancelled");
  own.abort();
  eq(await p, "cancelled", "own signal");
});

Deno.test("the default limit is set and finite", () => {
  eq(Number.isFinite(DB_TIMEOUT_MS) && DB_TIMEOUT_MS >= 5_000 && DB_TIMEOUT_MS <= 30_000, true, String(DB_TIMEOUT_MS));
});

Deno.test("every database client these functions make has the time limit (BE-3)", async () => {
  for (const f of ["reschedule-appointment/index.ts", "staff-invite/index.ts", "platform-emails/index.ts", "continue-plan/index.ts", "owner-provision-business/index.ts"]) {
    const src = await Deno.readTextFile(new URL("../" + f, import.meta.url));
    const calls = src.split("createClient(").slice(1);
    if (!calls.length) throw new Error("no client in " + f);
    calls.forEach((c, i) => {
      let depth = 1, end = 0;   // the call's own arguments, up to its matching parenthesis
      for (; end < c.length && depth > 0; end++) depth += c[end] === "(" ? 1 : c[end] === ")" ? -1 : 0;
      const args = c.slice(0, end);
      if (!args.includes("fetch: fetchWithTimeout()")) throw new Error(`${f}: client ${i + 1} has no time limit`);
    });
  }
});

Deno.test("a Request's own signal still cancels the call", async () => {
  const seen: { init?: RequestInit } = {};
  const own = new AbortController();
  const f = fetchWithTimeout(3_000, hanging(seen));
  const started = Date.now();
  const p = f(new Request("https://db.example/x", { signal: own.signal })).then(() => "answered", () => "cancelled");
  own.abort();
  eq(await p, "cancelled", "request signal");
  eq(Date.now() - started < 2000, true, "cancelled at once, not at the time limit");
});
