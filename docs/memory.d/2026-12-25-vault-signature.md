# 25 Dec 2026: production refused the Google sign-in file over a Vault function's arguments

**What happened.** At the 25 Dec 2026 deploy, production refused `sql/zella_google_profile_sign_in.sql` with `VERSION_MISMATCH`
before anything changed. Its first check asked for `vault.create_secret(text,text,text)` by exact name. Production's Vault has
`vault.create_secret(new_secret text, new_name text, new_description text, new_key_id uuid)`, the last three optional (read only,
25 Dec 2026), so the exact three-argument name is not there, although the file's own three-argument call works. The Google chain
after it waits: `zella_google_profile_token_kept`, `zella_message_suggestions`, `zella_shared_opt_outs`, `zella_export_admin_reasons`.

**Why no test caught it.** The isolated copy's stand-in for Supabase's Vault (`sql/baseline/00_supabase_stubs.sql`) had only the
older three-argument function, so the suite, `tests/lib/build_live.sh` and the release rehearsal all passed. The same difference
had been met once before (`sql/zella_email_delivery.sql`, whose check takes either), but only that file's own suite swapped the
stand-in, so the next file was not protected.

**What changed.**

- The file's check takes any `vault.create_secret` whose first three arguments are text and whose others are optional, as
  `sql/zella_email_delivery.sql` does. The file was built and not applied, so it was corrected in place; nothing else in it changed,
  and its rollback does not name the function.
- The stand-in has production's arguments for `vault.create_secret` (four) and `vault.update_secret` (five). A check that names the
  three-argument function exactly now fails on the isolated copy and in the rehearsal, as it does in production.
- `tests/google_profile/run.sh`: the copy's Vault has production's arguments; the file accepts production's Vault and the older
  three-argument one; three shapes it could not call stop it before anything changes. With the file as it was, the suite stops at
  the apply.
- `tests/email_delivery/run.sh` and `tests/ai_texting/run.sh` named the three-argument function: the first starts from production's
  now, and the second no longer skips its wake check when the arguments differ.
- Checked, read only: no other pending file or edge function names a Vault function's arguments. The other Supabase functions that
  pending files name are in production as named: `cron.alter_job(bigint,text,text,text,text,boolean)`, `cron.schedule(text,text,text)`,
  `net.http_post`, and the view `vault.decrypted_secrets`. In production the migration role may read and delete `vault.secrets` but not
  insert or update it; no file inserts or updates it directly.

**Also found by the audit, same cause.** The stand-in had no `cron.alter_job` at all. Sixteen files switch a job off through it and fall
back to a direct update of `cron.job` when it is missing (older pg_cron). Production has it and refuses the direct update, so every test
and rehearsal only ever took the fallback, never production's path (`sql/zella_message_suggestions.sql` is the pending one). The stand-in
now has `cron.alter_job(job_id bigint, schedule text, command text, database text, username text, active boolean)`, the last five
optional, as production (read only, 25 Dec 2026); a job that is not there is an error, as in pg_cron.

**And the direct update is refused.** Production's migration role (postgres, not a superuser) has no UPDATE on `cron.job` (deploy session,
read only), so the files' fallback can never work there. The stand-in refuses a direct update too ("permission denied for table job"); only
`cron.schedule` and `cron.alter_job` change a job. Five suites switched a job on or off by a direct update, as an owner could not: they use
`cron.alter_job` now. Also noted from production: postgres may read and delete `vault.secrets`, and may create policies on
`storage.objects` (supautils.policy_grants), which `sql/zella_export_owner_delivery.sql` needs.

**A stale copy of the baseline, found while testing this.** Eight suites (the business email stack) run on a copy of the baseline alone.
They shared one database, `zbase`, restored once and then kept for good, so on a server that had seen an older baseline they went on
testing that one: the new stand-in never reached them (one of them failed with "function cron.alter_job does not exist"). The template is
now named by a fingerprint of what it is built from (`tests/lib/zbase_template.sh`), so a changed baseline gets a new one; it is built
under a lock and renamed when complete.

**Lesson.** A stand-in for something Supabase owns must have production's own shape, read from production, and a difference found by
one file is fixed in the stand-in (`sql/baseline/00_supabase_stubs.sql`), never worked around in one suite. A check for a function
Supabase owns asks for what the file calls (name and the arguments it passes), never the exact list of arguments.
