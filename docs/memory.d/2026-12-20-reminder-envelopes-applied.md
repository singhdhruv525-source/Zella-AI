# 20 Dec 2026: D2 and D3 (the reminder and follow-up text work envelopes) applied (owner approved)

**n8n first.** The owner approved switching the n8n workflow `Zella Voice - Email Sender` off (it was on; emails are off,
so it only ran dry). `SMS Sender` and `Follow-up Texts` were already off. After 5 minutes (their run time limit), with 0
reminders sending and 0 follow-up texts in progress, the files went on. The rebuilt `zella-sms-sender.json`,
`zella-email-sender.json` and `zella-followup-texts.json` are **not imported yet**: with emails and texting off nothing
would be sent, so the three workflows stay off until those go live, then they are imported (keeping credentials and
webhook IDs, AUT-7) and switched on, each with the owner's approval. Until then no reminder or follow-up text is
claimed; the 4 pending demo reminders wait. `Follow-up Emails` (on) uses its own claim, unchanged.

**Live now.** Through the Supabase connection, each after a read-only check that the text sent hashed exactly as the
file from `begin;`: `zella_envelope_reminders` (migration log 20261220170309), `zella_envelope_followup_texts`
(20261220170942) and `zella_reminder_retry_wait` (20261220171710); then `zella_reminder_unknown`, pasted by the owner
(no log row; it carries the owner's decision that a replan never adds a reminder beside an unknown one, #880). Each was
checked read only before and after against an isolated build of the same queue (9, 8, 2 and 8 objects); the old claims
are no longer granted to the service role. Production and that build then had the same text for all 1,915 public
functions (aggregate `3389b679...`) and the same fingerprint (7,397 items, lines `c9610370...`). Switches unchanged.

**Tests** (isolated local test database, production as of D6c plus the queue): `envelope_reminders` 20/0,
`envelope_followup_texts` 21/0, `reminder_retry_wait` ALL PASSED, `reminder_unknown` ALL PASSED (50 checks; the
fixtures fixed in #872); `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,397 items.
