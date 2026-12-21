// Zella Voice: Stripe request bodies that the Stripe sandbox refused or mishandled on the pinned version
// (PAYMENTS_ARCHITECTURE §16.8, sandbox results of 21 Dec 2026). These tests read the bodies the renewal checkout queues
// (sql/zella_renewal_checkout.sql, built, not applied) and FAIL until the bodies are fixed. They call nothing.
//   deno test --no-check --allow-read web/supabase/functions/_shared/stripe_sandbox_findings_test.ts
import { assert } from "jsr:@std/assert@1";

const SQL = new URL("../../../../sql/zella_renewal_checkout.sql", import.meta.url);
const text = await Deno.readTextFile(SQL);

// the body of one function's latest definition in the file
function fnBody(name: string): string {
  const start = text.lastIndexOf(`create or replace function public.${name}(`);
  assert(start >= 0, `${name} not found`);
  const end = text.indexOf("end $$;", start);
  return text.slice(start, end);
}

Deno.test("the renewal schedule's new phase uses no phases[iterations] (Stripe refuses it on 2025-09-30.clover and 2026-02-25.clover)", () => {
  const body = fnBody("zella_stripe_after_renewal_schedule");
  // sandbox: POST /v1/subscription_schedules/:id with phases[1][iterations]=1 -> 400 parameter_unknown "phases[iterations]";
  // the same phase with duration[interval] and duration[interval_count]=1 -> 200
  assert(!/'iterations'/.test(body), "renewal_phases still sends phases[iterations]: refused by Stripe, so a downgrade renewing early never applies");
});

Deno.test("the upgrade renewing early never sends proration_date with billing_cycle_anchor now (Stripe refuses the pair)", () => {
  const body = fnBody("zella_stripe_after_renewal_price");
  // sandbox: POST /v1/subscriptions/:id with billing_cycle_anchor=now, proration_behavior=always_invoice and proration_date
  // -> 400 "You cannot specify `proration_date` when `billing_cycle_anchor=now`"
  const both = /'billing_cycle_anchor', 'now'[\s\S]*?'proration_date'/.test(body);
  assert(!both, "renewal_switch (D-330) sends proration_date with billing_cycle_anchor now: refused by Stripe, so an upgrade renewing early never applies");
});

Deno.test("an interval change through the schedule starts the new period at the renewal moment (billing_cycle_anchor phase_start)", () => {
  const body = fnBody("zella_stripe_after_renewal_schedule");
  // sandbox: monthly to yearly through the schedule with proration none and no anchor: no yearly invoice, the period was
  // stretched to a year from the ORIGINAL start and the credit stayed unused; with billing_cycle_anchor phase_start on the
  // new phase: the yearly period starts at the renewal moment, one invoice for the yearly price, settled from the credit
  assert(/'billing_cycle_anchor', 'phase_start'/.test(body), "the new phase has no billing_cycle_anchor phase_start: a monthly to yearly change is not billed");
});
