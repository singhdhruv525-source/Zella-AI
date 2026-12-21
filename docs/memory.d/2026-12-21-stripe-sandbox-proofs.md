# Stripe sandbox proofs for the one payments go-live (21 Dec 2026)

- **What ran:** PAYMENTS_ARCHITECTURE §16.8's sandbox checks and the renewal checks 1 to 12 (§6.3), in the owner's Stripe
  sandbox only (`livemode` false), through the Stripe CLI's browser sign-in (the owner clicked Allow; no key typed or
  stored). Stripe's API with our exact request bodies, test clocks, server side confirms with test cards. Not our worker,
  webhook or database against the sandbox. Results table: PAYMENTS_ARCHITECTURE §16.8, "Sandbox results, 21 Dec 2026".
- **Passed:** the sign-up card hold (session body, held, `capture_before` 7 days, capture, the subscription after it makes
  no invoice now, release, refusals in the wrong order), the credit-settled `send_invoice` renewal (amount due 0, never
  sent), cancelling a waiting PaymentIntent, Auto pay off and on, add-ons in the renewal, a declined renewal.
- **Failed, our code:** the renewal schedule's `phases[iterations]` is refused on 2025-09-30.clover and 2026-02-25.clover
  (use `duration`, and `billing_cycle_anchor: phase_start` so a monthly to yearly change is billed); the D-330 upgrade
  sends `proration_date` with `billing_cycle_anchor: now`, which Stripe refuses (needs the owner's decision on how the
  upgrade is priced). Failing tests: `web/supabase/functions/_shared/stripe_sandbox_findings_test.ts`.
- **Open:** Stripe refuses `send_invoice` for a customer with no email, and our Stripe customers are created without one;
  whether Checkout saves the collected email was not proven (needs the browser and the sandbox publishable key).
- **Lesson:** "the API accepts it" can't be taken from an older SDK's types; a parameter can be removed in the same
  release train (`iterations` under clover). Sandbox runs of every queued body catch it before go-live.
