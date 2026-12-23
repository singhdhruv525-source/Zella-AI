// What the billing worker does with each kind of Stripe answer (audit S2): its own send step (sendOutboxRow) and the
// ISOLATED database, with a local stand in answering as Stripe documents it (docs.stripe.com/error-low-level and
// docs.stripe.com/api/idempotent_requests: a 500 to a POST with a key is saved and answered again). Never Stripe.
import { assertEquals } from "jsr:@std/assert@1";
import { stripeClient } from "../../web/supabase/functions/_shared/stripe.ts";
import { type Rpc, sendOutboxRow } from "../../web/supabase/functions/_shared/billingWorker.ts";

const DB = Deno.env.get("ZS_DB") ?? "", BIZ = Deno.env.get("ZS_BIZ") ?? "";
if (!/^zssp_[a-z0-9_]*$/.test(DB)) throw new Error("REFUSED: this test runs only on a zssp test database");
const psql = async (db: string, text: string) => {
  const out = await new Deno.Command("psql", { args: ["-h", Deno.env.get("ZPG_HOST") ?? "/var/lib/postgresql/zella-sec", "-p", Deno.env.get("ZPG_PORT") ?? "55433", "-U", "postgres", "-d", db, "-qtAX", "-v", "ON_ERROR_STOP=1", "-c", text] }).output();
  if (!out.success) throw new Error(new TextDecoder().decode(out.stderr));
  return new TextDecoder().decode(out.stdout).trim();
};
// one of the two isolated test servers (tests/lib/isolated_guard.sh)
if (!["/var/lib/postgresql/zella-sec/data", "/var/lib/postgresql/zella-sec17/data"].includes(await psql("postgres", "select case when inet_server_addr() is null then current_setting('data_directory') end"))) throw new Error("REFUSED: not the isolated test server");
const sql = (t: string) => psql(DB, t);
const lit = (v: unknown) => `$j$${JSON.stringify(v).replaceAll("$j$", "")}$j$::jsonb`;
const rpc: Rpc = (_fn, a) => sql(`select public.zella_billing_outbox_result((a->>'p_id')::uuid, (a->>'p_ok')::boolean, a->>'p_stripe_id', a->'p_response', a->>'p_error',
  (a->>'p_retryable')::boolean, (a->>'p_conflict')::boolean, (a->>'p_attempt')::int) from (select ${lit(a)} a) s`);

type Answer = { status: number; headers?: Record<string, string>; error?: unknown } | "none";
// sends one command; each send gets the next answer. Returns what happened after each send, the keys used and the alerts
async function run(name: string, answers: Answer[]) {
  const keys: (string | null)[] = [], seen: string[] = [];
  const stripe = stripeClient({ secretKey: "sk_test_unit", baseUrl: "http://127.0.0.1:1", fetchImpl: ((_u: string, i: RequestInit) => {
    const a = answers[Math.min(keys.length, answers.length - 1)];
    keys.push(new Headers(i.headers).get("Idempotency-Key"));
    if (a === "none") return Promise.reject(new TypeError("connection reset"));
    return Promise.resolve(Response.json(a.status < 300 ? { id: "cus_done", object: "customer" } : { error: a.error ?? { type: "api_error" } }, { status: a.status, headers: a.headers }));
  }) as unknown as typeof fetch });
  const id = await sql(`select (public.zella_billing_outbox_add('${BIZ}', 'retry_probe', 'retry-probe:${name}', 'POST', '/v1/customers', '{}'::jsonb)).id`);
  for (let i = 0; i < 4; i++) {
    await sql(`update public.billing_outbox set next_attempt_at = now() where id = '${id}'`);
    const row = JSON.parse(await sql(`select coalesce(jsonb_agg(to_jsonb(t)), '[]') from public.zella_billing_outbox_claim(1, '${id}') t`))[0];
    if (!row) break;
    seen.push(await sendOutboxRow(rpc, stripe, row));
  }
  const alerts = await sql(`select count(*) || ':' || coalesce(sum(occurrences), 0) from public.platform_alerts where business_id = '${BIZ}' and dedupe_key = 'billing_outbox:${id}'`);
  return { seen, sends: keys.length, sameKey: new Set(keys).size === 1, alerts };
}
const HELD = { sameKey: true, alerts: "1:1" }, FINE = { sameKey: true, alerts: "0:0" };

Deno.test("a 500 Stripe saved comes back replayed: one resend finds out, then held with one alert, never sent again", async () => {
  assertEquals(await run("replayed", [{ status: 500 }, { status: 500, headers: { "Idempotent-Replayed": "true" } }]), { seen: ["retry_wait", "held"], sends: 2, ...HELD });
});
Deno.test("Stripe says not to retry a 500: held at once", async () => {
  assertEquals(await run("norety", [{ status: 500, headers: { "Stripe-Should-Retry": "false" } }]), { seen: ["held"], sends: 1, ...HELD });
});
Deno.test("no answer, a rate limit, and a key still in use: the same command goes again with the same key until it is answered", async () => {
  assertEquals(await run("goes-on", ["none", { status: 429, headers: { "Stripe-Should-Retry": "false" }, error: { type: "rate_limit_error" } },
    { status: 409, error: { type: "idempotency_error", code: "idempotency_key_in_use" } }, { status: 200 }]), { seen: ["retry_wait", "retry_wait", "retry_wait", "sent"], sends: 4, ...FINE });
});
Deno.test("Stripe says to retry: it does", async () => {
  assertEquals(await run("lock", [{ status: 409, headers: { "Stripe-Should-Retry": "true" }, error: { type: "invalid_request_error", code: "lock_timeout" } }, { status: 200 }]), { seen: ["retry_wait", "sent"], sends: 2, ...FINE });
});
