# Self sign-up part 4, the setup checklist and Submit (ARCHITECTURE §10.21.13; 21 Dec 2026)

Needs the owner's approval (NN-4). Applying it changes nothing anyone sees: sign-up stays behind `self_signup_live`
(off) and test calls behind `setup_test_calls_live` (off). Nothing is bought, called or texted.

1. Apply after `sql/zella_signup_checkout.sql`, at read committed (it refuses otherwise). It refuses with
   `VERSION_MISMATCH` if any of its ten functions exists in another version.
2. Check:
   - `select count(*) from information_schema.columns where table_name = 'signup_applications' and column_name in ('reserved_area_code', 'forward_number_e164', 'forward_carrier');`
     is `3`;
   - `select md5(pg_get_functiondef('public.zella_signup_submit()'::regprocedure));` is `cf47450590f5f813d3785c5add6db443`;
   - `select has_column_privilege('authenticated', 'public.signup_applications', 'forward_number_e164', 'select');` is `false`.
3. Deploy owner-onboarding in the same window (its `signup: true` mode calls the two new ID functions; the owner's own
   uploads are unchanged).
4. Before `self_signup_live` goes on (its own approval): keep `setup_test_calls_live` off for sign-up until the part that
   places the test call exists (this file only records the request).
5. Rollback: `sql/rollback/zella_signup_checklist_rollback.sql` (exact; refuses while `self_signup_live` is on or any
   application holds a phone choice; the ID photos stay in the Verification queue).
