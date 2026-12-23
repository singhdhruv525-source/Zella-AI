-- Rollback of sql/zella_call_mark_spam.sql: drops the one function it added. No data, table or other function is touched: calls already
-- marked keep their outcome and their spam incident, which Spam protection still manages. The Calls page then leaves out Mark as spam by
-- itself. Refuses (ROLLBACK_DRIFT, nothing changed) a version that isn't that file's. Read committed only, under the
-- zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ declare mine oid := to_regprocedure('public.zella_call_mark_spam(uuid,boolean)'); begin
  if mine is not null and md5(pg_get_functiondef(mine)) <> '89146691bc5a0724aeefddf1e62d4f06' then raise exception 'ROLLBACK_DRIFT: zella_call_mark_spam is not this file''s version'; end if;
end $$;
drop function if exists public.zella_call_mark_spam(uuid, boolean);
commit;
