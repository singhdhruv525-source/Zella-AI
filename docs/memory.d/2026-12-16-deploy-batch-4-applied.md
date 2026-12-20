# 16 Dec 2026: deploy batch 4 applied to production (owner approved)

**Live now.** Seven database-only files, run ahead of their place in the queue (tested: they apply ahead of it, and the
32 files still pending apply after them on an isolated copy of production). In this order: `zella_form_lead_match`,
pasted by the owner into the SQL editor (no migration log entry; `sql/MANIFEST` is its record);
`zella_platform_emails_sending_index` (migration log 20261216080055), `zella_crm_sorted_pages` (20261216082914),
`zella_lead_stage_unchanged` (20261216083037), `zella_hide_inbound_email_token` (20261216083853),
`zella_owner_continue_plan_ended` (20261216083932) and `zella_hours_ranges` (20261216084032), through the Supabase
connection, each after a read-only check that the text sent hashed exactly as the file from `begin;`. After each file
its functions, indexes, triggers and grants were compared read only with the tested md5s: all matched. At the end,
production and an isolated build of batch 3 plus these seven had the same text for all 1,817 public functions
(aggregate `6242a36b...`) and the same fingerprint (7,142 items). No business row was written (archive rows only: 4);
no live switch changed; nothing was sent.

**Held back.** `zella_one_callback_per_transfer` and `zella_emergency_callback_late_failure` (database-only too) wait
for the owner's yes in a later batch; their suites needed the template fix of #850 (27/0 and 26/0 with it).

**Until the companion deploys ship.** `zella_hours_ranges`: until `owner-provision-business` is deployed, a refused set
of hours (`HOURS_TOO_MANY`, `HOURS_OVERLAP`) shows the generic message with the code. `zella_owner_continue_plan_ended`:
until the web app with the words for `PLAN_ENDED` is deployed, the same. `zella_crm_sorted_pages` only adds functions
the next web app calls; nothing calls them yet.

**Worth knowing.** Production runs Postgres 17, where `authenticated` also holds MAINTAIN on `businesses` (shown as `m`
in its grants); the isolated build is Postgres 16 and cannot show it. `zella_hide_inbound_email_token` neither checks
nor changes it, and it gives no read access: after the file, app users read 35 of the 36 columns and not the token.
The first call for `zella_platform_emails_sending_index` returned "Bad Gateway"; read only it had changed nothing (no
index, no archive row, no log entry, no query running, no lock held), and the retry applied it once.

**Who it touched.** Production then had 2 customers, none with a form lead key (no duplicate for the new unique index),
no callbacks and no notifications stuck sending. A backup of the replaced functions (exact text, md5s equal to
production's) was kept outside the repository.

**Tests.** `tests/lib/live_check.sh`: PASS, 256 of 256 groups, 7,142 items (isolated local test database). Suites, on
the same queue before applying: form_lead_match 55/0, platform_emails_sending_index 16/0, crm_sorted_pages 9/0,
lead_stage_unchanged 8/0, hide_inbound_email_token 10/0, owner_continue_plan_ended 7/0, hours_ranges 17/0.

**After recording.** Six of these suites built production now, which holds their file since this record, so their
"fails before the file" and "rollback restores" checks failed. They now start from the state just before their file:
`tests/lib/state_before.sh` (crm_sorted_pages, lead_stage_unchanged, hide_inbound_email_token,
owner_continue_plan_ended, which also refuse a database name that is not one word) or `zclaim_build --until`
(hours_ranges, platform_emails_sending_index). form_lead_match already built its own past state. All seven pass again
on the isolated test database (16 Dec 2026).
