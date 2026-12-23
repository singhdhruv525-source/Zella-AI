-- Rollback of sql/zella_calls_search_page.sql: drops the one function it added. No data, table or other function is touched. The
-- Calls page then uses zella_calls_page again, without search and days, by itself. Refuses (ROLLBACK_DRIFT, nothing changed)
-- a version that isn't that file's. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ declare mine oid := to_regprocedure('public.zella_calls_search_page(uuid,text,boolean,text,timestamptz,timestamptz,integer,jsonb)'); begin
  if mine is not null and md5(pg_get_functiondef(mine)) <> 'a127bf61f3ee118a2e7eeae42cda77fb' then raise exception 'ROLLBACK_DRIFT: zella_calls_search_page is not this file''s version'; end if;
end $$;
drop function if exists public.zella_calls_search_page(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb);
commit;
