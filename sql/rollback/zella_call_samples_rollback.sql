-- Rollback of sql/zella_call_samples.sql: removes the six functions and the cron job. call_samples and every verdict in
-- it are kept (a rollback never deletes data). Refuses (ROLLBACK_DRIFT) if a function differs from that file's
-- version. Safe to run twice.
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
    "public.zella_mask_call_text(text,uuid)": "a514cf8cc9da6e103844e519e2a8cd18",
    "public.zella_call_samples_build(date)": "97d14f585af829e00c6d142c9e398063",
    "public.zella_call_samples(uuid,date,integer,integer)": "4beaaea183f16b1d9dc23120f53ff831",
    "public.zella_call_sample_open(uuid,uuid,text)": "92b6e3ee888592f00dcc62ea0c1d8e16",
    "public.zella_call_sample_verdict(uuid,uuid,text,text)": "f02107ad741fe312521b83f834795bab",
    "public.zella_call_samples_summary(uuid,date)": "163115d9c931f9a8e2772e562552e673"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_call_samples.sql', f.sig;
    end if;
  end loop;
end $$;

do $$ begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_call_samples_build') then
      perform cron.unschedule('zella_call_samples_build');
    end if;
  end if;
end $$;
drop function if exists public.zella_call_samples_summary(uuid, date);
drop function if exists public.zella_call_sample_verdict(uuid, uuid, text, text);
drop function if exists public.zella_call_sample_open(uuid, uuid, text);
drop function if exists public.zella_call_samples(uuid, date, integer, integer);
drop function if exists public.zella_call_samples_build(date);
drop function if exists public.zella_mask_call_text(text, uuid);

commit;
