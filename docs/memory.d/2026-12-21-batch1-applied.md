# 21 Dec 2026: ten database files applied and owner-provision-business v34 released (owner approved)

**Database**, through the Supabase connection, each with the owner's yes for the batch, in this order:
`zella_web_crm_gate` (migration log 20261221061149), `zella_offer_approval_always` (20261221061219),
`zella_admin_email_mask` (20261221061310), `zella_sender_setting_rules` (20261221061425), `zella_support_access_mask`
(20261221061543), `zella_one_active_owner` (20261221061643; its WARNING: 1 business, a test business, still has two active
owners, kept; fixing it needs the owner's approval), `zella_payment_stop_automations` (20261221061734),
`zella_payment_stop_sends` (20261221061818), `zella_payment_stop_notice` (20261221061856; its job
`zella_payment_stop_notify` created inactive) and `zella_payment_stop_packs` (20261221061920). Checked read only before
(all public functions equal to the tested build, 1,972, `fa038538`) and after (1,978, `16e5d43b`, the same as an isolated
build with the same files), and the structure fingerprint after: 256 groups, 7,666 items, lines `3b32d543`, equal.
Switches unchanged: only `payments_live` and `voice_samples_live` are on; `payment_stop_live` stays off, so the stop is a
dry run.

**Refused, nothing changed: `zella_pricing_v12`.** Its guard `VERSION_MISMATCH: the v11 rows are not the ones this file
was written against`. The v11 rows are identical (each of the 40 add-on rows has the same md5 on production and on the
isolated build); the guard's content hash sorts without a collation, and production's default collation orders the add-on
rows differently from the isolated server (C.UTF-8). The fix (`collate "C"`) is with the builder. Held with it:
`zella_spend_cap_owner`, `zella_ai_texting`, `zella_automation_plan_rules` and `zella_partition_monthly_1` (last).
Lesson: a guard that hashes rows must name its collation; a rehearsal on a C database can't catch it.

**Edge function.** The owner deployed `owner-provision-business` v34 from `7e87a0635` (before #889's email words, which
wait for `zella_billing_stop_words` with the renewal stop). Read only after: all 47 deployed files equal that commit.
Before (rollback): v33, commit `1f06ea7e0`. It carries the code of #816, #893, #771, #871, #846 and #851; the two-way
texting and automations-step actions answer "not installed" (503) until their database files are applied. Deno 547
passed, 0 failed (`--no-check`).

**Not done, on purpose.** The n8n `zella-ai-text-replies` workflow is not imported: it waits for `zella_ai_texting`.

**Tests** (isolated local test database): the release rehearsal on main passed (20 applied, 85 checks, 0 failed); the
suites of the ten files passed (web_crm_gate 37/0, offer_approval_always, admin_email_mask, sender_setting_rules,
support_access_mask, one_active_owner 26/0, payment_stop_automations 48/0, payment_stop_sends 36/0, payment_stop_notice
40/0, payment_stop_packs 30/0); `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,666 items.
