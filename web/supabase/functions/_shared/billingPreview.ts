// Zella Voice: Stripe's preview of a business's next bill for the Billing tab (sql/zella_billing_tab_reads.sql). A
// provider read, no money moves: the database decides first, as the signed in admin (billing.view or the owner or the
// partner, two step sign in), whether to ask at all: never while payments are off (ARC-8), never for a business
// without a Stripe subscription, never while the cached preview is under 15 minutes old. Stripe's answer is stored
// only after the database checks it is for our customer and subscription; the read then comes from the database.
import type { StripeClient } from "./stripe.ts";

type Json = Record<string, unknown>;
export type AsUser = (fn: string, args: Json) => Promise<unknown>;
export type ServerRpc = (fn: string, args: Json) => Promise<unknown>;
const ID = /^[A-Za-z0-9_]{3,255}$/;

export async function refreshNextBill(asUser: AsUser, rpc: ServerRpc, stripe: StripeClient, business: string): Promise<Json> {
  const t = await asUser("zella_admin_billing_next_bill_target", { p_business_id: business }) as Json;
  if (t?.fetch !== true) return t;   // "none" (payments off, no subscription) or a fresh cached preview
  const customer = String(t.customer ?? ""), subscription = String(t.subscription ?? "");
  if (!ID.test(customer) || !ID.test(subscription)) return { preview: "none", reason: "no_subscription" };
  const inv = await stripe.post("/v1/invoices/create_preview", { customer, subscription }, `next_bill:${subscription}:${String(t.key_minute ?? "")}`);
  await rpc("zella_billing_next_bill_store", { p_business_id: business, p_preview: inv });
  return await asUser("zella_admin_billing_next_bill", { p_business_id: business }) as Json;
}
