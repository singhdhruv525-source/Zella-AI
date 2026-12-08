// deno test --no-lock web/supabase/functions/_shared/billingWorker_sweep_test.ts   (no network: the database and Stripe are stubbed)
// D-121 (owner, 5 Dec 2026): every worker run asks the database to release "preparing" checkouts that never reached
// Stripe (zella_billing_checkout_sweep_preparing, server only, batch of 50); the database decides which ones.
import { assertEquals } from "jsr:@std/assert@1";
import { runWorkerOnce } from "./billingWorker.ts";

function db(failSweep = false) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const rpc = (fn: string, args: Record<string, unknown>) => {
    calls.push({ fn, args });
    if (fn === "zella_billing_checkout_sweep_preparing") return failSweep ? Promise.reject(new Error("PGRST202")) : Promise.resolve(2);
    if (fn.endsWith("_claim") || fn === "zella_stripe_claim_events") return Promise.resolve([]);
    return Promise.resolve(null);
  };
  return { calls, rpc };
}
const stripe = { get: () => Promise.reject(new Error("no Stripe call expected")), post: () => Promise.reject(new Error("no Stripe call expected")) } as never;

Deno.test("each worker run releases the checkouts that never reached Stripe, with a batch limit, and reports the count", async () => {
  const d = db();
  const out = await runWorkerOnce(d.rpc, stripe) as Record<string, unknown>;
  assertEquals(d.calls.filter((c) => c.fn === "zella_billing_checkout_sweep_preparing").map((c) => c.args), [{ p_limit: 50 }]);
  assertEquals(out.checkout_sweep, 2);
});

Deno.test("a sweep that fails (the file not applied yet) never stops the other steps", async () => {
  const d = db(true);
  const out = await runWorkerOnce(d.rpc, stripe) as Record<string, unknown>;
  assertEquals(out.checkout_sweep, null);
  assertEquals(d.calls.some((c) => c.fn === "zella_billing_email_sweep"), true);
});
