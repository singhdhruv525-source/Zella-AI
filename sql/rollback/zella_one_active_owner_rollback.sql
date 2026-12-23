-- Undoes sql/zella_one_active_owner.sql exactly: drops its two triggers on business_members and its function
-- zella_one_active_owner_check, so a second active owner is no longer refused. No row is changed (the file changed
-- none). It refuses (ROLLBACK_DRIFT, nothing undone) when the function or a trigger of those names changed after that
-- file. Safe to run twice: with nothing of that file left, it does nothing.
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
  if to_regprocedure('public.zella_one_active_owner_check()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_one_active_owner_check()'))) <> 'b20908a9bc955664a8776f4c8cd3fdc1' then
    raise exception 'ROLLBACK_DRIFT: zella_one_active_owner_check changed after zella_one_active_owner; nothing was undone';
  end if;
  if exists (select 1 from pg_trigger t join pg_proc p on p.oid = t.tgfoid
              where t.tgrelid = 'public.business_members'::regclass
                and t.tgname in ('zella_one_active_owner_ins', 'zella_one_active_owner_upd')
                and p.proname <> 'zella_one_active_owner_check') then
    raise exception 'ROLLBACK_DRIFT: a one active owner trigger is not zella_one_active_owner''s; nothing was undone';
  end if;
end $$;
drop trigger if exists zella_one_active_owner_ins on public.business_members;
drop trigger if exists zella_one_active_owner_upd on public.business_members;
drop function if exists public.zella_one_active_owner_check();
commit;
