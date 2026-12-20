-- Rollback of sql/zella_number_order_assign.sql: zella_number_order_finish and zella_number_order_resolve back to the
-- versions archived when the file was applied (each only while it is still this file's: ROLLBACK_DRIFT otherwise), and
-- zella_number_order_assign_bought removed (only while it is this file's version: ROLLBACK_DRIFT otherwise). Keeps number_orders.assigned_number_id and assign_error and what they
-- recorded (DB-4: a rollback never deletes data). Read committed, under the zella_schema_change lock. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; a record;
begin
  -- the assignment step must still be this file's: a changed one is never dropped silently
  if to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)') is not null then
    if md5(pg_get_functiondef(to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)'))) <> '09bcedd7e094c3cf1fc4b2cc6851bb0f' then
      raise exception 'ROLLBACK_DRIFT: zella_number_order_assign_bought changed since this file; nothing was rolled back';
    end if;
  end if;
  for f in select * from (values
      ('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', '7e1281c8031f1d540d83137c96779e81'),
      ('public.zella_number_order_resolve(uuid,uuid,text,text,text,text)', '301ec23960f2f75382b496e650526b02')) v(sig, mine) loop
    select * into a from public.zella_function_archive where migration = 'zella_number_order_assign' and signature = f.sig;
    if a.signature is null then continue; end if;   -- not applied, or already rolled back
    if md5(a.definition) <> a.definition_md5 then raise exception 'ROLLBACK_DRIFT: the archived % changed; nothing was rolled back', f.sig; end if;
    if md5(pg_get_functiondef(f.sig::regprocedure)) not in (f.mine, a.definition_md5) then
      raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', '7e1281c8031f1d540d83137c96779e81'),
      ('public.zella_number_order_resolve(uuid,uuid,text,text,text,text)', '301ec23960f2f75382b496e650526b02')) v(sig, mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) = f.mine then
      execute (select z.definition from public.zella_function_archive z where z.migration = 'zella_number_order_assign' and z.signature = f.sig);
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_number_order_assign';
end $$;
drop function if exists public.zella_number_order_assign_bought(uuid, uuid);
commit;
