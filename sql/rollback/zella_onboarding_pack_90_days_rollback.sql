-- Rollback of sql/zella_onboarding_pack_90_days.sql: puts zella_billing_checkout_addons_grant back exactly as archived
-- (an onboarding add-on pack ends with the first period again). Refuses (ROLLBACK_DRIFT) if the grant is neither that
-- file's version nor the original, or if the saved original is missing or its text is not the original (md5 checked),
-- and changes nothing then. Takes the billing chain's shared lock first (zella_billing_chain, as the apply does), so it
-- never sees an apply of this or another chain file half done (and
-- never removes the saved original of a grant an apply is installing). Owner, privileges and search_path are kept
-- (CREATE OR REPLACE). No pack, bucket or period is touched (DB-4): a pack granted while the file was applied keeps the
-- 90-day end recorded on its own row. Safe to run twice. Run it before the rollback of sql/zella_stripe_owner_pay.sql
-- (that rollback refuses while this file is applied) and before that of sql/zella_pack_90_days.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;

select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare
  s constant text := 'public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods)';
  v_old constant text := 'c66d31d7939007d7cf37bcce11241b60';
  v_new constant text := 'ebaee4efe0d85cc0473368e1b5564c83';
  d text;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) not in (v_old, v_new) then raise exception 'ROLLBACK_DRIFT: % is not the version zella_onboarding_pack_90_days.sql made', s; end if;
  if md5(d) = v_new then
    select definition into d from public.zella_function_archive
     where migration = 'zella_onboarding_pack_90_days' and signature = s and definition_md5 = v_old and md5(definition) = v_old;
    if d is null then raise exception 'ROLLBACK_DRIFT: the saved original of % is missing or changed (run the apply file again to rebuild it)', s; end if;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> v_old then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s; end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_onboarding_pack_90_days';
end $$;

commit;
