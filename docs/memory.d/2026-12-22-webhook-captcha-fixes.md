# Webhook secrets and the bot check (audit R2 and C1, 22 Dec 2026)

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

## C1: a solved bot check must be ours

- `signup-check` accepted any solved Turnstile token. It now also needs one of our own addresses (`TURNSTILE_HOSTNAMES`,
  exact hostnames) and the action `signup_email`, which the widget sends. With no address set: "not available", no token
  spent, no lookup, and the screen goes on to the email code. The 2048 character limit was already there.
- It is the only place in the repository that checks a Turnstile token. Supabase Auth checks its own: same widget, but a
  fresh token for each, since a token works once (already so since #919).
- **Open, must be fixed before Auth's captcha goes on:** that setting covers the whole project, and only the sign-up
  screens send a token. Turning it on now would refuse every other sign in, password reset and invitation link
  (`App.jsx`, `BusinessAuth.jsx`, `PersonalPanels.jsx`, `staff-invite`, `owner-provision-business`).
- Not deployed. The web app has no address yet, so the owner's steps wait for hosting: ARCHITECTURE §10.21.10, step 2.
- Proof: unit tests with Cloudflare mocked. No real Turnstile check has been made.
