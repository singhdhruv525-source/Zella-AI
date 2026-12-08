-- Rollback of sql/zella_emergency_ack.sql: removes the two functions, the cron job and the open emergencies index.
-- emergency_ack_alerts and every row in it are kept (a rollback never deletes data). Open emergency_unacknowledged
-- platform alerts stay visible until someone resolves them. Refuses (ROLLBACK_DRIFT) if a function differs from that
-- file's version. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- calls carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_emergency_ack_check()": "b09662f7a71a06afa2b88006c8d01a46",
    "public.zella_aiphone_emergencies(uuid,integer)": "d8334f39c9c4faad43dbd9349fc72b37"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_emergency_ack.sql', f.sig;
    end if;
  end loop;
end $$;

do $$ begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_emergency_ack_check') then
      perform cron.unschedule('zella_emergency_ack_check');
    end if;
  end if;
end $$;
drop function if exists public.zella_aiphone_emergencies(uuid, integer);
drop function if exists public.zella_emergency_ack_check();
drop index if exists public.calls_open_emergencies_idx;

commit;
