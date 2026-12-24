-- Zella Voice: the failed payment stop's list decides outbound_call_attempts (D-124, D-125; BIL-6). Found by tests/payment_stop_writes on
--   production now, 23 Dec 2026.
-- WHY: payment_stop_tables names every table with a business's rows and says whether a member's write to it is refused while the business is
--   stopped. sql/zella_send_unknown.sql made outbound_call_attempts after that list was written, and nobody decided it.
-- WHAT: one row: not guarded, "written by the server, or a record of another write", like appointment_reminders and ai_tool_calls. It is one
--   row per call the server asks the phone company for; members can't write it (no grant), so there is nothing to refuse. The
--   calls themselves are stopped where they are claimed (sql/zella_payment_stop_calls.sql); the server must still be able to write
--   down how a call that was under way ended. No trigger, function, permission or other row changes.
-- VERSION GUARD (DB-3): the row is absent or exactly this one, and no guard trigger is on the table; otherwise VERSION_MISMATCH and nothing
--   changes. Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- NEEDS: sql/zella_payment_stop_writes.sql and sql/zella_send_unknown.sql (both applied).
-- TESTS: tests/payment_stop_call_attempts/run.sh, tests/payment_stop_writes/run.sh. Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_payment_stop_call_attempts_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). Database only.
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
  if to_regclass('public.payment_stop_tables') is null or to_regclass('public.outbound_call_attempts') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if has_table_privilege('authenticated', 'public.outbound_call_attempts', 'insert, update, delete')
     or has_any_column_privilege('authenticated', 'public.outbound_call_attempts', 'insert, update')   -- a right to one column too
     or exists (select 1 from pg_trigger where tgrelid = 'public.outbound_call_attempts'::regclass and tgname = 'zella_payment_stop_guard')
     or exists (select 1 from public.payment_stop_tables where table_name = 'outbound_call_attempts' and (table_name, guarded, why) is distinct from ('outbound_call_attempts', false, 'written by the server, or a record of another write')) then
    raise exception 'VERSION_MISMATCH: outbound_call_attempts is decided another way, or a member can write it';
  end if;
end $do$;
insert into public.payment_stop_tables (table_name, guarded, why) values ('outbound_call_attempts', false, 'written by the server, or a record of another write') on conflict (table_name) do nothing;
commit;
