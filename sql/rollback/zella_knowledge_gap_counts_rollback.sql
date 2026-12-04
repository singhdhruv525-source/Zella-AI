-- Rollback of sql/zella_knowledge_gap_counts.sql: removes the read. No data. Refuses (ROLLBACK_DRIFT) if the function
-- differs from that file's version. Safe to run twice.
begin;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_knowledge_gaps(uuid)": "acc24e4ed4b1211f67b8f8f3f7744f66"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_knowledge_gap_counts.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_aiphone_knowledge_gaps(uuid);

commit;
