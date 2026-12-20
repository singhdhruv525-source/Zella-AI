# 20 Dec 2026: D6c (team text alerts while texting is off) applied, and every live edge function compared with main (owner approved)

**Production holds demo businesses only.** The owner confirmed (20 Dec 2026) that the 5 businesses on production are all
demo businesses. No real customer was affected by any of today's deploys. The web app is not hosted yet (Cloudflare
Pages planned, `admin.zellavoice.com` and `app.zellavoice.com`); the owner will decide hosting later, before the first
real business signs up.

**D6c live.** `zella_staff_sms_dry_run` (migration log 20261220142749), through the Supabase connection after a
read-only check that the text sent hashed exactly as the file from `begin;`. The concern it was held for (it would make
event dispatch refuse) no longer holds: production's `zella_dispatch_n8n` was `48ebbf41`, the version the file expects.
Read only before: `sms_live` off, the 8 team notifications had no text waiting. Checked read only after against the
tested md5s (7 objects). Production and an isolated build then had the same text for all 1,904 public functions
(aggregate `48a88e57...`) and the same fingerprint (7,380 items, lines `d8b18919...`). Switches unchanged; no
`scheduler_failed` alert. Tests on the isolated copy of today's production: `staff_sms_dry_run` 7 passed and
`event_dispatch` 44 passed, 0 failed; `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,380 items.

**Live edge functions against main `872fc2056`** (read only, every deployed file's md5 compared):
- Equal: `voice-rules` v18, `owner-provision-business` v31, `business-export` v8, `continue-plan` v16 (released today),
  `billing-webhook`, `billing-worker`, `identity-webhook`, `provider-deletions`, `reschedule-appointment`.
- Behind with code fixes from 13 Dec (live from `36fe5e058`, 7 Dec): `calendar-connect` and `record-files` (the shared
  CORS rule, SEC-15; `record-files` also a rate limit, SEC-12, and a constant-time server key check), `google-lead` (a
  malformed database answer is a 503, not a crash), `platform-emails` and `staff-invite` (time limits on database calls).
- Behind only by `_shared/body.ts` (a request body still arriving after a few seconds is given up): `billing-api`,
  `business-email`, `document-link`, `owner-onboarding`, `store-connect`, `voice-sample`, `website-fetch`, `website-lead`.
`billing-api` waits for the billing release. The other 12 can go as one batch, each tested and its RPCs checked first,
with the owner's approval.
