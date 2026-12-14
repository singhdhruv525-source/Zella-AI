-- Undoes sql/zella_number_orders_per_business.sql exactly: zella_number_orders_list(actor, limit, business) goes, and
-- zella_number_orders_list(actor, limit) comes back from zella_function_archive with its grants as before (the server
-- only). A list changed or dropped after that file, or an old list made again meanwhile, is not overwritten
-- (ROLLBACK_DRIFT, nothing undone). No table or row is touched. Roll the owner-provision-business edge function back
-- first: the old list doesn't take a business. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a public.zella_function_archive; v_new text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  select * into a from public.zella_function_archive
   where migration = 'zella_number_orders_per_business' and signature = 'public.zella_number_orders_list(uuid,integer)';
  v_new := md5(pg_get_functiondef(to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)')));
  if a.signature is null then
    -- nothing archived: the file was never applied, or this rollback already ran. A new list without its archive is drift
    if v_new is not null then
      raise exception 'ROLLBACK_DRIFT: zella_number_orders_list(uuid,integer,uuid) exists without its archived original; nothing was undone';
    end if;
    return;
  end if;
  -- the new list must be exactly the file's (a dropped one, md5 null, is drift too), and the old signature still gone
  if v_new is distinct from 'bfe9ce746fdbb21758d62ba4bfa5bacc' or to_regprocedure('public.zella_number_orders_list(uuid,integer)') is not null then
    raise exception 'ROLLBACK_DRIFT: zella_number_orders_list changed after zella_number_orders_per_business; nothing was undone';
  end if;
  drop function public.zella_number_orders_list(uuid, integer, uuid);
  execute a.definition;
  revoke all on function public.zella_number_orders_list(uuid, integer) from public, anon, authenticated;
  grant execute on function public.zella_number_orders_list(uuid, integer) to service_role;
  if md5(pg_get_functiondef('public.zella_number_orders_list(uuid,integer)'::regprocedure)) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: the restored zella_number_orders_list is not the archived one; nothing was undone';
  end if;
  delete from public.zella_function_archive where migration = 'zella_number_orders_per_business';
end $$;
commit;
