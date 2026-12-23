# 21 Dec 2026: self sign-up architecture (web), proposed

- The owner asked, before any sign-up screen is built, for the list of everything a smooth self sign-up needs and the
  complete architecture of the flow, web app first (shadcn UI Kit, Supabase).
- Written into `docs/ARCHITECTURE.md` §10.21, not a separate file (owner: everything architecture lives in the one
  architecture file).
- Read from production (read only) to ground it: `owner_onboarding*`, `provisioning_steps`, `setup_test_calls`,
  `business_verification_documents`, `billing_refunds` exist; switches `payments_live` and `voice_samples_live` are on;
  `number_orders_enabled`, `setup_test_calls_live`, `dedicated_receptionist_live`, `email_live`, `website_crawl_live`
  are off; `zella_mfa_satisfied()` lets an owner without an authenticator factor through, so a passwordless owner is not
  blocked by the data rules.
- Status: proposed, not built. Six open decisions are listed in §10.21.14.
