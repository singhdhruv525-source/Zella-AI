# Providers page backend: more health checks, Stripe fees, typed in bills (16 Dec 2026)

- Owner, 16 Dec 2026: "Everything should exist" for the Providers page.
- **Health checks:** production's check functions took only telnyx, vapi and resend. `sql/zella_provider_checks_more.sql`
  (built, not applied) adds stripe, cartesia, elevenlabs, anthropic and n8n (n8n checked by the server through its own API). Anthropic is checked by n8n (its key is an n8n
  credential); the other three by the server action `provider_check` (their keys are Supabase secrets). The workflow is
  never handed the three the server checks. All of it does nothing while `provider_checks_live` is off (production: off).
- **Costs:** `provider_costs` reads Stripe's balance transactions since the 1st of the month (UTC) and sums the fees by
  currency, for the two owners only; it says `complete: false` rather than show a partial total as the whole.
  Services whose bills Zella Voice can't read get a typed in monthly bill (`provider_bills`, audited).
- **Lesson:** an n8n workflow box ships with no credential; adding a check there needs a by hand step at deploy, so the
  deploy steps say what the page shows until it is done (a 401, Needs attention), instead of a silent unknown.
