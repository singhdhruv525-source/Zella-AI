# A dead letter's retry never runs an event twice; "Mark as reviewed" works; Health counts open dead letters (25 Dec 2026, AUT-3)

One file, database only, with the owner's approval of its own (NN-4). No app deploy is needed before it. It applies before or after
`sql/zella_erase_customer_unkeyed_copies.sql` (pull request #696): that file replaces none of the three functions.

1. Check (read): `select md5(pg_get_functiondef('public.zella_retry_event(uuid,text)'::regprocedure))` is
   `7684599b2e92746009cba061d7e034d4`. The file copies that function's rule and stops if it has changed. The three functions it
   replaces are production's own: `public.zella_retry_dead_letter(uuid)` reads `105644f8f8ef2967df706687e2d8d71a`,
   `public.zella_admin_run_reviewed(text,uuid,text)` reads `bf8c049cf183522c82e3cffb05bd7fd7` and
   `public.zella_admin_automation_overview(timestamptz,timestamptz)` reads `a70eb26fdbedbbc9eacf3ee4d8e976a6` (all from the schema
   baseline; no later file replaced them).
2. Check (read): `select status, count(*) from public.automation_dead_letters group by 1`. Only `open`, `retried` and `dismissed`
   can be there. No row is changed by the file. Keep the numbers: before the file the Health tab's "Unresolved dead letters" is
   their sum, after it the `open` number.
3. Apply `sql/zella_dead_letter_retry.sql` at read committed. `VERSION_MISMATCH` changes nothing.
4. Prove it (read): `select md5(pg_get_functiondef('public.zella_retry_dead_letter(uuid)'::regprocedure))` is
   `3650ab4eb18d876fc0f14137cfc95966`, for `public.zella_admin_run_reviewed(text,uuid,text)` it is
   `d5f4b5c98194a13bc3fd07c58d411467`, and for `public.zella_admin_automation_overview(timestamptz,timestamptz)` it is
   `5c2b889619d5486aa2996b268a3ec93a`. Operations, Health then shows the `open` number of step 2.
5. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint
   captured again, and `tests/dead_letter_retry/run.sh` moved to `tests/lib/own_state.sh` (`tests/README.md`).

After it, a dead letter left open on an event that has since been handled can no longer be retried. A manager dismisses it, or an
admin marks its run reviewed on Operations, Automations, Failed runs.

Rollback: `sql/rollback/zella_dead_letter_retry_rollback.sql` (exact, safe to run twice). It brings the three faults back, so only for a
fault in the file. A dead letter that "Mark as reviewed" dismissed stays dismissed.
