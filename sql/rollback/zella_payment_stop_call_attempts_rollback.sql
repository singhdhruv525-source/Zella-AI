-- Exact rollback of sql/zella_payment_stop_call_attempts.sql: its one row leaves payment_stop_tables. ROLLBACK_DRIFT, nothing changed, when the row
-- was changed since. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$ begin
  if exists (select 1 from public.payment_stop_tables where table_name = 'outbound_call_attempts' and (table_name, guarded, why) is distinct from ('outbound_call_attempts', false, 'written by the server, or a record of another write')) then
    raise exception 'ROLLBACK_DRIFT: outbound_call_attempts is decided another way now';
  end if;
end $do$;
delete from public.payment_stop_tables where table_name = 'outbound_call_attempts';
commit;
