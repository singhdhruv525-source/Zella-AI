-- Rollback of sql/zella_provider_rates.sql: removes the three functions. Every rate added through them stays in
-- voice_pricing (a rollback never deletes data). Roll back owner-provision-business first (it calls these). Refuses
-- (ROLLBACK_DRIFT) if a function differs from that file's version. Safe to run twice.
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
    "public.zella_provider_rates(uuid)": "a5e8ee9195f37bfb53f55823633fc88c",
    "public.zella_provider_rate_add(uuid,text,numeric,integer,timestamp with time zone,text,text)": "551afdc9e07effa645deecaf281a9c1d",
    "public.zella_voice_usage(uuid,timestamp with time zone,timestamp with time zone)": "aaf3783b458e826ddb0993fa18963a2c"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_provider_rates.sql', f.sig;
    end if;
  end loop;
end $$;

drop function if exists public.zella_voice_usage(uuid, timestamptz, timestamptz);
drop function if exists public.zella_provider_rate_add(uuid, text, numeric, integer, timestamptz, text, text);
drop function if exists public.zella_provider_rates(uuid);

commit;
