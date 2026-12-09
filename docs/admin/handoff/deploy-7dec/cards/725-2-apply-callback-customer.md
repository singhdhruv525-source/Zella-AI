# Card 725-2: apply sql/zella_callback_customer.sql (#725)

Needs: card 725-1 done and verified. Card P17 passed (17: 69/69 suite, 29/29 chain, definitions identical).
Order: D-256 option A, step 2 of 2.
What changes: new column callbacks.contact_unverified (default false); index callbacks_one_live_idx replaced by
callbacks_one_live_customer_idx; zella_create_callback and zella_ai_voice edited (a callback is never merged across
customers or linked from a number the caller only said; TENANT_MISMATCH on another business's customer or
appointment); new zella_callback_key_lock and trigger zella_callback_combine. No row changes.
Who is affected: every callback writer (staff Add callback, missed call, receptionist, texts). Merged: yes (#725,
5be84de0). File md5 cf9278763e5e0f7e657768d30f411145.

Read-only pre-check (done 7 Dec, re-run right before): zella_create_callback = f9221c13455723bc762b3f20587c5f17;
  zella_ai_voice = fa8c14221eccf54a589ad2b1e43dce8f (after 725-1); old index text exactly as the file expects (true
  today); column, trigger, key lock absent; callbacks rows (0 today), calls in progress (0 today).
Risk: ACCESS EXCLUSIVE on callbacks for the transaction (add column is metadata only; index built on 0 rows).
  Callback writes, including the receptionist's, wait until commit. Rehearsal: 49 ms on 5 test rows. Run at a quiet
  hour with no call in progress.
Backup first (read-only): pg_get_functiondef of both functions and pg_get_indexdef of the old index into
  scratchpad/deploy/backup/725-2/; callbacks row count (0 today, so no row copy). The file archives both functions.
Command: Supabase apply_migration, name zella_callback_customer, query = the exact file at 5be84de0.
Verify: the unique indexes on callbacks list callbacks_one_live_customer_idx and not callbacks_one_live_idx;
  zella_create_callback = da0bf254779526bd621399be81e823ed; zella_ai_voice = cf2dacc9d7958f11191ad1307821428c;
  zella_callback_combine_trg = 1bcfad54dc53e965a68a734c121f4526; zella_callback_key_lock = 502e805307a2948682eb21b4b9366f4e;
  0 rows marked contact_unverified; grants of the edited functions unchanged.
Rollback: sql/rollback/zella_callback_customer_rollback.sql (md5 c2e6e0ff833b9972fdf546a877dd3178), exactly, via
  execute_sql. Rehearsed: twice, back to the #678 state exactly. It refuses CALLBACKS_SPLIT while two customers have
  live callbacks on one number (a person closes one first). Proven on 17 too (card P17).
