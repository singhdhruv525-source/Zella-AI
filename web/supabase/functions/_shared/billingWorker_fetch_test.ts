// deno test --no-lock web/supabase/functions/_shared/billingWorker_fetch_test.ts   (no network: Stripe is stubbed)
import { assertEquals } from "jsr:@std/assert@1";
import { fetchEventObject } from "./billingWorker.ts";

function stripe(objects: Record<string, unknown>) {
  const calls: { path: string; query?: unknown }[] = [];
  return { calls, client: { get: (path: string, query?: unknown) => { calls.push({ path, query }); return Promise.resolve(objects[path] as never); } } as never };
}

Deno.test("a subscription is fetched with its saved payment method, so the emails can name the card (brand and last 4)", async () => {
  const s = stripe({ "/v1/subscriptions/sub_1": { id: "sub_1", object: "subscription" } });
  await fetchEventObject(s.client, { type: "customer.subscription.updated", object_type: "subscription", object_id: "sub_1" } as never);
  assertEquals(s.calls[0].query, { expand: ["default_payment_method"] });
});

Deno.test("a failed invoice carries the bank's own decline code from its payment, nothing else of the card", async () => {
  const s = stripe({
    "/v1/invoices/in_1": { id: "in_1", object: "invoice", payments: { data: [{ payment: { payment_intent: "pi_1" } }] } },
    "/v1/payment_intents/pi_1": { id: "pi_1", last_payment_error: { code: "card_declined", decline_code: "insufficient_funds", payment_method: { card: { last4: "4242" } } } },
  });
  const o = await fetchEventObject(s.client, { type: "invoice.payment_failed", object_type: "invoice", object_id: "in_1" } as never) as Record<string, unknown>;
  assertEquals(o.zella_last_payment_error, { code: "card_declined", decline_code: "insufficient_funds" });
  assertEquals(s.calls.map((c) => c.path), ["/v1/invoices/in_1", "/v1/payment_intents/pi_1"]);
});

Deno.test("a paid invoice is fetched as before, with no extra call", async () => {
  const s = stripe({ "/v1/invoices/in_2": { id: "in_2", object: "invoice" } });
  await fetchEventObject(s.client, { type: "invoice.paid", object_type: "invoice", object_id: "in_2" } as never);
  assertEquals(s.calls, [{ path: "/v1/invoices/in_2", query: { expand: ["payments"] } }]);
});

Deno.test("a sign-up hold's PaymentIntent is fetched with its latest charge (capture_before, the fraud check, the card's country)", async () => {
  for (const type of ["payment_intent.amount_capturable_updated", "payment_intent.succeeded"]) {
    const s = stripe({ "/v1/payment_intents/pi_h": { id: "pi_h", object: "payment_intent" } });
    await fetchEventObject(s.client, { type, object_type: "payment_intent", object_id: "pi_h" } as never);
    assertEquals(s.calls, [{ path: "/v1/payment_intents/pi_h", query: { expand: ["latest_charge"] } }]);
  }
});

Deno.test("a cancelled PaymentIntent is fetched plain (nothing of the charge is needed)", async () => {
  const s = stripe({ "/v1/payment_intents/pi_c": { id: "pi_c", object: "payment_intent" } });
  await fetchEventObject(s.client, { type: "payment_intent.canceled", object_type: "payment_intent", object_id: "pi_c" } as never);
  assertEquals(s.calls, [{ path: "/v1/payment_intents/pi_c", query: undefined }]);
});
