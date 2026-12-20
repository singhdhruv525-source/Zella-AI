# Providers page, round 2: balances, last updates, budgets, status pages, cost history (16 Dec 2026)

- **What (owner: "yes add everything"):** owner-provision-business actions in `provider_more.ts`: `provider_balances`
  (Telnyx credit left, money for the two owners only, low under $20; ElevenLabs characters used, low over 80%;
  Cartesia not read: no read only credits address is documented), `provider_last_seen` (newest time from Zella Voice's
  own records per service: Stripe billing events, inbound texts, calls, email events, Meta events, Google lead events,
  calendar pulls, n8n's processed events; times only), `provider_status_pages` (the services' own public status pages,
  only the confirmed Statuspage ones: Telnyx, Anthropic, Supabase; 5 s each, a slow page reads unknown),
  `provider_budgets` / `provider_budget_set` and `provider_cost_history` over `sql/zella_provider_budgets.sql` (built,
  not applied). `provider_check` now also checks n8n itself through its API and records it (`zella_record_provider_check`
  accepts n8n; its new md5 is `24b0012d34c008cd332d64cd2a6a2a68`).
- **Not checkable by Zella Voice:** Deepgram (chosen inside Vapi; no Deepgram key held), Google and Microsoft (only
  app client IDs held; each business's own tokens are theirs), Meta and Google Business Profile (keys kept in n8n),
  Shopify (each store's own token), Supabase (the page answering is the check). Their pages say where to look instead.
- **Not confirmed:** status page addresses for Vapi, Stripe, Resend, Cartesia, ElevenLabs, n8n, Google, Microsoft,
  Meta and Shopify; they aren't listed until confirmed. Nothing was fetched from here: every outside answer in the tests
  is a stand in.
- **Budgets:** the check runs when an owner opens the budgets (no schedule), raising a `provider_budget` platform alert
  at 80% (warning) and 100% (urgent), once per service, month and level.
