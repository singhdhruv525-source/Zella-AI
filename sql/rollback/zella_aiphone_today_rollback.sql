-- Rollback of sql/zella_aiphone_today.sql: removes the read. No data. Refuses (ROLLBACK_DRIFT) if the function differs
-- from that file's version. Safe to run twice.
begin;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_today(uuid)": "6125353ca3042ce74994465ccb8d2a55"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_aiphone_today.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_aiphone_today(uuid);

commit;
