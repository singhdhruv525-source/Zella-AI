-- Undoes sql/zella_admin_attention.sql: drops zella_admin_attention(), only if it is exactly that file's version
-- (otherwise ROLLBACK_DRIFT and nothing changes). Nothing else is touched: the function only reads. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ begin
  if to_regprocedure('public.zella_admin_attention()') is null then return; end if;
  if md5(pg_get_functiondef('public.zella_admin_attention()'::regprocedure)) <> '2e6e864890c9bac206123b8316b96ea0' then
    raise exception 'ROLLBACK_DRIFT: zella_admin_attention has changed since this migration';
  end if;
  drop function public.zella_admin_attention();
end $$;
commit;
