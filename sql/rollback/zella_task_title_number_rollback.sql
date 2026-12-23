-- Rollback of sql/zella_task_title_number.sql: drops its trigger and function. No row is changed: a title already cleaned stays so,
-- with its number in the details. Refuses (ROLLBACK_DRIFT, nothing changed) a version that isn't that file's. Read committed only,
-- under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$ declare mine oid := to_regprocedure('public.zella_task_title_number()'); begin
  if mine is not null and md5(pg_get_functiondef(mine)) <> '95479439a4d1751b2b5bb8483294f877' then raise exception 'ROLLBACK_DRIFT: zella_task_title_number is not this file''s version'; end if;
end $$;
drop trigger if exists zella_task_title_number on public.crm_tasks;
drop function if exists public.zella_task_title_number();
commit;
