# Card 725-1: apply #678 sql/zella_message_caller_match.sql (required before #725)

What changes: two blocks of zella_ai_voice (phone message: link a customer only on a real match, D-128) and one block
of zella_resolve_duplicate; adds the server-only function zella_message_customer. No row changes. Where: production
database. Who is affected: every business's phone messages from callers not recognized by caller ID; what the caller
hears is unchanged. No edge function, workflow, web or Vapi change.
Merged: yes (#678, on main 5be84de0). File md5 3f16d065b8dd9a35450e1c36ec7125fc.

Read-only pre-check (done 7 Dec, re-run right before):
  zella_ai_voice md5 = 923639e65151324cdeb431e26367fea1, zella_resolve_duplicate = 4fb68a46448421454f1c1b4482f3b4e1,
  zella_message_customer absent, no zella_function_archive rows for this migration. (All true today.)
Order: D-256 option A, this is step 1 of 2.
Postgres 17: passed (card P17).
Risk: replaces two functions; no table lock; a call in progress keeps the version it started with. Rehearsal: 39 ms.
  Side effect (accepted by the owner, D-256): #235 and the emergency email file then refuse until rebuilt on top of
  #678 in their own PRs.
Backup first (read-only): save pg_get_functiondef of both functions to scratchpad/deploy/backup/725-1/ with their
  md5s; the file also archives both originals in zella_function_archive. Owner confirms today's Supabase backup exists.
Command: Supabase apply_migration, name zella_message_caller_match, query = the exact file at 5be84de0 (md5 above),
  same as earlier migrations in the migration log.
Verify: zella_ai_voice = fa8c14221eccf54a589ad2b1e43dce8f, zella_message_customer = a5303149351791ef979a5895888dbe67,
  zella_resolve_duplicate = da85e9e8c0192121b255377403b98609 (all seen in rehearsal); grants unchanged.
Rollback: run sql/rollback/zella_message_caller_match_rollback.sql (md5 721db06c6fae1acf9417318c8e98a7b0) exactly,
  via execute_sql (the file is built to paste into the SQL editor). Rehearsed: twice, back to production's fingerprint,
  grants and md5s exactly. Leads and duplicate reviews it made stay.
