-- Undoes sql/zella_sender_setting_rules.sql exactly: the guard trigger on platform_settings and its two functions are
-- dropped, so the sender number and address are written by owner-provision-business directly again. It refuses
-- (ROLLBACK_DRIFT, nothing undone) when either function changed after that file. Setting values and audit rows written
-- meanwhile stay (DB-4). Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$ begin
  if coalesce(md5(pg_get_functiondef(to_regprocedure('public.zella_sender_setting_guard()'))), '8f204e3257ace27454cc8c948663c8a5') <> '8f204e3257ace27454cc8c948663c8a5'
     or coalesce(md5(pg_get_functiondef(to_regprocedure('public.zella_admin_sender_setting_save(uuid,text,text,text)'))), 'ad6c7efdb3cf7cba784fac5a6d8be754') <> 'ad6c7efdb3cf7cba784fac5a6d8be754' then
    raise exception 'ROLLBACK_DRIFT: the sender rules changed after zella_sender_setting_rules; nothing was undone';
  end if;
  drop trigger if exists zella_sender_setting_guard on public.platform_settings;
  drop function if exists public.zella_admin_sender_setting_save(uuid, text, text, text);
  drop function if exists public.zella_sender_setting_guard();
end $$;
commit;
