-- Rollback of sql/zella_template_scope.sql, exact: drops its one check. ROLLBACK_DRIFT, changing nothing, when the check says
-- something else. No data changes. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $$
declare v_def text := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.message_templates'::regclass and conname = 'message_templates_one_scope');
begin
  if v_def is not null and v_def <> 'CHECK (((business_id IS NULL) OR (industry_id IS NULL)))' then raise exception 'ROLLBACK_DRIFT: message_templates_one_scope changed since: %', v_def; end if;
end $$;
alter table public.message_templates drop constraint if exists message_templates_one_scope;
commit;
