# 22 Dec 2026: the missing email webhook secret alert applied, and signup-check v2 deployed (owner approved, #941)

`zella_webhook_secret_missing` was applied through the migration log (20261222133634). It was rehearsed first, with and
without `zella_billing_stop_words`, which still applies cleanly after it. Its own tests passed 33 of 33.

Checked read only after:
- Public functions 2179 `cea5e026`, equal to the isolated build.
- Both replaced functions are archived.
- The fingerprint is 256 groups and 8,311 items, and `tests/lib/live_check.sh` passes.

An email webhook without its signing secret is refused as before. It now also raises one urgent `webhook_secret_missing`
alert. Production has no `zella_resend_inbound_signing_secret` in Vault (checked by name only). Adding it is an owner
step at go-live.

The owner deployed **signup-check v2** from `99dfe3ce2` (TURNSTILE_HOSTNAMES, the `signup_email` action; 28 tests
passed). All 7 deployed files equal git. The tool returned them inline, so each file was copied out and compared by
md5. A first attempt didn't reach Supabase, and the rerun did.

`_shared/catalog.json`'s new alert label rides on owner-provision-business's next deploy, which is held for the number
and texting fixes.

**Holds** from the 22 Dec audit (no switch proposed until each fix is merged and deployed):
- Payments plan changes (S1). `payments_live` has been on since 12 Dec, and there are 0 subscriptions and 0 schedules.
- `sms_live` (T1/T3).
- `number_orders_enabled` (the number reconcile fix).
- `calls_live` (N1).
- `email_live` (R1).

Also: do not turn on Supabase Auth's built-in captcha.
