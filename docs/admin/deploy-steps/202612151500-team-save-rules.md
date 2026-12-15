## The team's details in one rule, in the database (owner, 15 Dec 2026, D-308)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_team_save_rules.sql` checks every team member's name (up to 120 characters), role (up to 80), US phone and
email in the database, for Create Business and the CRM's own team page, and the Create Business team save names the
person it refused. `owner-provision-business` puts the refusals in words and names the person on screen; deploy it in
the same window, after the database file. The web app's team step and CRM team page go with the next web release.

1. Before (read only), on 15 Dec 2026: `a35631a984a4d95995a3470b5c9efa78`, and 0:
   `select md5(pg_get_functiondef('public.zella_setup_save_team(uuid,uuid,jsonb,jsonb)'::regprocedure));`
   `select count(*) from public.staff_members where length(btrim(name)) > 120 or length(coalesce(title, '')) > 80 or (coalesce(phone, '') <> '' and (phone !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(phone) is not null)) or (coalesce(email, '') <> '' and not public.zella_valid_email(email));`
   (a row it counts stays as it is; only a change to that field is checked).
2. Apply `sql/zella_team_save_rules.sql` at read committed. Verify: the first query gives
   `e753df1eb7b63a1bdb1354439791d8f0`, and
   `select tgenabled from pg_trigger where tgname = 'zella_staff_member_rules_trg';` gives `O`. Record it in
   `sql/MANIFEST`, remove `docs/admin/deploy-order.d/202612151500-zella_team_save_rules.txt`, refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_team_save_rules_rollback.sql` (read committed): it restores the save exactly and drops the
   trigger and its two functions; staff saved meanwhile stay. It refuses (`ROLLBACK_DRIFT`) if anything changed since.
