-- Rollback of sql/zella_call_search.sql: removes the search function. The audit rows of past searches stay in
-- audit_logs. Refuses (ROLLBACK_DRIFT) if the function differs from that file's version. Safe to run twice.
begin;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_call_search(uuid,text,text,timestamp with time zone,timestamp with time zone,text,integer,integer)": "25c730cf5ae14e41037603fb48161d09"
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
