-- Rollback of sql/zella_call_search.sql: removes the search function. The audit rows of past searches stay in
-- audit_logs. Refuses (ROLLBACK_DRIFT) if the function differs from that file's version. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_call_search(uuid,text,text,timestamp with time zone,timestamp with time zone,text,integer,integer)": "83e1b469371e4212326aff3180c7673b"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_call_search.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_aiphone_call_search(uuid, text, text, timestamptz, timestamptz, text, integer, integer);

commit;
