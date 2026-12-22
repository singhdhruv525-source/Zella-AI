# Webhook secrets (audit R2, 22 Dec 2026)

## R2: no secret means refused

- **The audit was partly out of date.** `zella_resend_signature_ok` does answer `off` with no secret, but nothing has
  called it since `sql/zella_n8n_webhook_auth.sql` (applied): production already refuses an email webhook whose signing
  secret is missing. What was missing was anyone being told.
- **Decision: refuse always,** not only while `email_live` is on. Nothing depends on `off`, and refusing is already live.
- `sql/zella_webhook_secret_missing.sql` (built, not applied): one alert naming the missing secret, only after the address
  key was right, closed by the first signed event accepted; the unused check answers `bad`.
- **Production, by name only (read only, 22 Dec 2026):** `zella_resend_webhook_key` and `zella_resend_signing_secret`
  exist; `zella_resend_inbound_signing_secret` is **missing**, so emails from customers are refused until it is saved.
- **Every inbound webhook, with its secret missing** (from the code and the function definitions in the isolated copy of production): none is open.

| Webhook | Proof it checks | Secret missing |
|---|---|---|
| Resend delivery events, inbound email (n8n) | address key, then signature | refused, 401 |
| Stripe (`billing-webhook`) | signature | 503 |
| Identity provider (`identity-webhook`) | signature, off by default | 503 |
| Vapi (`voice-rules`, n8n) | HMAC or bearer in the database; n8n header key too | refused, 401 |
| Meta (n8n) | HMAC in the database; the set-up word | refused, 403 |
| Google lead forms (`google-lead`) | each business's own key, stored as a hash | refused, 401 |
| Website forms (`website-lead`) | public form key, allowed addresses, limits, hidden field | unknown form refused; public by design, no secret |
| n8n event gateway and Run now | n8n header key | n8n refuses |
| Workers (billing, assistant sync, platform emails, business email jobs) | shared secret, checked in the database | refused, 401 |
| Calendar, business email and store sign-ins | session or signed state | refused |
| Customer links (continue plan, reschedule, documents) | signed or random token | refused |
| Telnyx | not built yet | none exists |

- **Lesson:** a function PostgREST calls must be volatile to raise an alert; a stable one runs read only.
