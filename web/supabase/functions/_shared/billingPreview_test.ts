// deno test --no-lock web/supabase/functions/_shared/billingPreview_test.ts   (no network: the database and Stripe are stubbed)
import { assertEquals } from "jsr:@std/assert@1";
import { refreshNextBill } from "./billingPreview.ts";

function world(target: Record<string, unknown>) {
  const calls: string[] = [];
  const asUser = (fn: string) => { calls.push(`user:${fn}`); return Promise.resolve(fn === "zella_admin_billing_next_bill_target" ? target : { preview: "ready", total_minor: 50310 }); };
  const rpc = (fn: string, args: Record<string, unknown>) => { calls.push(`server:${fn}:${(args.p_preview as { id?: string })?.id ?? ""}`); return Promise.resolve(null); };
  const stripe = { livemode: false, post: (path: string, _p: unknown, key: string) => { calls.push(`stripe:${path}:${key}`); return Promise.resolve({ id: "upcoming_1", object: "invoice" }); },
    get: () => Promise.reject(new Error("no")), del: () => Promise.reject(new Error("no")) };
  return { calls, run: () => refreshNextBill(asUser, rpc, stripe as never, "b1") };
}

Deno.test("payments off: no preview, and Stripe is never asked (ARC-8)", async () => {
  const w = world({ preview: "none", reason: "payments_off" });
  assertEquals(await w.run(), { preview: "none", reason: "payments_off" });
  assertEquals(w.calls, ["user:zella_admin_billing_next_bill_target"]);
});

Deno.test("a fresh cached preview is returned without asking Stripe", async () => {
  const w = world({ preview: "ready", stale: false, total_minor: 50310 });
  assertEquals((await w.run()).total_minor, 50310);
  assertEquals(w.calls.filter((c) => c.startsWith("stripe:")).length, 0);
});

Deno.test("otherwise one preview read from Stripe, stored by the server after its binding check, then read back", async () => {
  const w = world({ fetch: true, customer: "cus_A", subscription: "sub_A", key_minute: 29936000 });
  assertEquals((await w.run()).preview, "ready");
  assertEquals(w.calls, ["user:zella_admin_billing_next_bill_target", "stripe:/v1/invoices/create_preview:next_bill:sub_A:29936000",
    "server:zella_billing_next_bill_store:upcoming_1", "user:zella_admin_billing_next_bill"]);
});

Deno.test("an odd customer or subscription id from the database is never sent to Stripe", async () => {
  const w = world({ fetch: true, customer: "cus A; drop", subscription: "sub_A" });
  assertEquals(await w.run(), { preview: "none", reason: "no_subscription" });
  assertEquals(w.calls.filter((c) => c.startsWith("stripe:")).length, 0);
});
