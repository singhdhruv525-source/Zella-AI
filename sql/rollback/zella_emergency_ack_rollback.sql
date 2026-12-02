-- Rollback of sql/zella_emergency_ack.sql: removes the two functions, the cron job and the open emergencies index.
-- emergency_ack_alerts and every row in it are kept (a rollback never deletes data). Open emergency_unacknowledged
-- platform alerts stay visible until someone resolves them. Refuses (ROLLBACK_DRIFT) if a function differs from that
-- file's version. Safe to run twice.
begin;

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_emergency_ack_check()": "4512626912c88ab98e5af6c0c9731416",
    "public.zella_aiphone_emergencies(uuid,integer)": "1150da40641a8e631b0c5fcc9eed6534"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_emergency_ack.sql', f.sig;
    end if;
  end loop;
end $$;

do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_emergency_ack_check') then
    perform cron.unschedule('zella_emergency_ack_check');
  end if;
end $$;
drop function if exists public.zella_aiphone_emergencies(uuid, integer);
drop function if exists public.zella_emergency_ack_check();
drop index if exists public.calls_open_emergencies_idx;

commit;
