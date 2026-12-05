// The worker's run asks the database for the 7-day early bills each time (D-138, A7.2): zella_prepaid_bill_sweep is
// called after the commands and events, and a failure there never stops the steps after it. Stubs only: no database,
// no Stripe.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { type Rpc, runWorkerOnce } from "./billingWorker.ts";
import type { StripeClient } from "./stripe.ts";

const stripe = {
  livemode: false,
  get: () => Promise.resolve({ object: "list", data: [], has_more: false }),
  post: () => Promise.reject(new Error("no post expected")),
  del: () => Promise.reject(new Error("no delete expected")),
} as unknown as StripeClient;

function recorder(failOn?: string): { rpc: Rpc; calls: string[] } {
  const calls: string[] = [];
  const rpc: Rpc = (fn) => {
    calls.push(fn);
    if (fn === failOn) return Promise.reject(new Error("down"));
    if (fn === "zella_billing_events_cursor") return Promise.resolve(0);
    if (fn === "zella_billing_reconcile_due") return Promise.resolve(false);
    if (fn === "zella_prepaid_bill_sweep") return Promise.resolve({ issued: 1, reminded: 0 });
    return Promise.resolve(fn.includes("claim") ? [] : null);
  };
  return { rpc, calls };
}

Deno.test("each run asks the database for the early bills that are due", async () => {
  const { rpc, calls } = recorder();
  const out = await runWorkerOnce(rpc, stripe);
  assert(calls.includes("zella_prepaid_bill_sweep"));
  assert(calls.indexOf("zella_prepaid_bill_sweep") > calls.indexOf("zella_stripe_claim_events"));
  assertEquals(out.prepaid, { issued: 1, reminded: 0 });
});

Deno.test("a failed early bill step never stops the email step after it", async () => {
  const { rpc, calls } = recorder("zella_prepaid_bill_sweep");
  const out = await runWorkerOnce(rpc, stripe);
  assertEquals(out.prepaid, null);
  assert(calls.indexOf("zella_billing_email_sweep") > calls.indexOf("zella_prepaid_bill_sweep"));
});
