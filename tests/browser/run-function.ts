// Runs one edge function locally for browser tests (see local-backend.mjs): `deno run -A run-function.ts <name> <port>`.
// The function runs as its own main module, exactly as when it is deployed: the functions serve only then
// (import.meta.main), so that a test can import them. A worker's first module is one, and it stops with this process.
// Deno.serve listens on the given port through DENO_SERVE_ADDRESS; the function's own code is unchanged.
const [name, port] = Deno.args;
Deno.env.set("DENO_SERVE_ADDRESS", `tcp:127.0.0.1:${port}`);
const stop = (why: unknown) => { console.error(`${name} did not start on ${port}: ${why}`); Deno.exit(1); };
const worker = new Worker(new URL(`../../web/supabase/functions/${name}/index.ts`, import.meta.url).href, { type: "module" });
worker.onerror = (e) => { e.preventDefault(); stop(e.message); };
// said only once it answers; one that fails, or isn't listening after 60 seconds (START_SECONDS), ends this process and says so
const seconds = Number(Deno.env.get("START_SECONDS") ?? 60), end = Date.now() + seconds * 1000;
for (;;) {
  try { (await Deno.connect({ hostname: "127.0.0.1", port: Number(port) })).close(); break; }
  catch { if (Date.now() > end) stop(`nothing listens after ${seconds} seconds`); await new Promise((r) => setTimeout(r, 100)); }
}
console.log(`${name} on ${port}`);
