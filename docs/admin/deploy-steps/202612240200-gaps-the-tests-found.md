# Five gaps the tests found (23 Dec 2026)

Five small files, in any order except that number 3 goes after `sql/zella_google_profile_sign_in.sql`, each with the owner's approval of its own (NN-4). Database only: no app or edge function deploy goes with them.
Apply each at read committed; each stops with `VERSION_MISMATCH`, changing nothing, when production isn't what it was written for.

1. `sql/zella_send_refused_opt_out.sql`, first: it is about an opt-out. Check (a read):
   `select md5(pg_get_functiondef('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'::regprocedure))` is `c7765390c1e6c1e6b084fb84a76f00a1`.
   It must be in before texting or calling is switched on.
2. `sql/zella_tenant_late_links.sql`. It checks the rows itself (`REVIEW_NEEDED` if one names another business's record). Check: the constraints
   `business_addons_checkout_addon_id_fkey_same_biz` and `staff_invitation_admin_reasons_invitation_id_fkey_same_biz` are there and validated.
3. `sql/zella_export_admin_reasons.sql`, after `sql/zella_google_profile_sign_in.sql` (that file checks the exact version of the list this one
   changes, so applied the other way round it stops with `VERSION_MISMATCH`). Check: `select why from public.zella_export_left_out() where table_name = 'staff_invitation_admin_reasons'` says `internal`.
4. `sql/zella_payment_stop_call_attempts.sql`. Check: `select guarded from public.payment_stop_tables where table_name = 'outbound_call_attempts'` is false.
5. `sql/zella_activation_fallback.sql`. Check: `select md5(pg_get_functiondef('public.zella_activation_checks(uuid)'::regprocedure))` is
   `06b35b46f32f33d52688605420265167`. A business that isn't live and has no fallback number now sees the item on its go live card.

Record each: its row to `docs/SCHEMA_STATUS.md`, its name to `sql/MANIFEST`, its order file deleted, and production's fingerprint captured again. When 1 to 4
are in the manifest, the suites that name them in `ZLIVE_PENDING` test production as it is.

Rollback: each file's own in `sql/rollback/` (exact, safe to run twice). Undoing the first lets a number that said STOP be contacted again.
