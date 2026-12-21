# Deploy steps: retire the 5-day pause and D5, true words about the payment stop (`sql/zella_billing_stop_words.sql`)

#699 rebuilt on production's state (20 Dec 2026; D-63, D-123, D-136, D-142, D-197). Service stops at the first failed
plan payment through the one check (`zella_payment_stop`), so the 5-day pause and its D5 email are retired, and the
failed payment notice, D1 and D2 say service is stopped only while that stop is really enforced.

Each step needs the owner's approval for that step (NN-4). Never send a real email to test it.

1. **Order:** apply it only once the payment stop that replaces the pause is applied: `zella_payment_stop_writes`,
   `zella_payment_stop_automations` (#682 v2), `zella_payment_stop_notice` (#683 v2) and the renewal stop (#691 v2).
   Today the 5-day pause, run by the billing worker while `payments_live` is on, is production's only nonpayment
   pause; with this file applied and `payment_stop_live` off, an unpaid plan keeps running and only raises the 30-day
   alert for a person. So apply it in the same window as turning `payment_stop_live` on, or after, never long before.
2. **Check first (read only):** each function is production's version this file was written against:
   `zella_billing_nonpayment_sweep()` `3c0ff3871fd640b0a5751034a1cc7473`, `zella_billing_email_subscription_trg()`
   `b3a6976ffb40c3187d3c763c5866f473` (zella_money_dates' version), `zella_stripe_payment_problem(billing_events,jsonb,text)`
   `27fa5c9cc7756be6c83a823ddb5a1865`, `zella_admin_platform_email_release(uuid,text)` `c0fe74e7fde7d1f56e97991dc7022b74`.
   Otherwise the file refuses with VERSION_MISMATCH and changes nothing.
3. **Turn off** the `zella_billing_worker` and `zella_platform_emails` jobs, and wait 10 minutes after the last email
   sender run: the file refuses (D5_IN_FLIGHT) while a D5 copy was claimed in the last 10 minutes. On 20 Dec 2026
   production had no D5 at all (0 intents, 0 outbox copies).
4. **Apply** `sql/zella_billing_stop_words.sql`. It checks each function comes out as its own version:
   sweep `07c64fb3e43fe988346276e5890cc8e8`, trigger `65a458101f2d204a46a392e738a314cb`, payment problem
   `ed60db8b41acccbc93bc7f29e5590b89`, email release `14adb301abe8139b655aecccd26ef63f`.
5. **Deploy** the edge functions that use `_shared/businessEmails.js` (the billing worker and the platform email
   sender), so D1 and D2 use the new words (no "keeps answering calls"; stopped, forwarding and retry facts only when
   the database sent them).
6. **Turn on** the two jobs again.

**Rollback:** `sql/rollback/zella_billing_stop_words_rollback.sql` puts the four functions back exactly from the archive
(ROLLBACK_DRIFT if one changed since), and the D5s the file held go back to how they were. Turn the two jobs off for it
too.
