-- Rollback of sql/zella_ai_rollouts.sql: removes the nine functions and the cron job. ai_change_rollouts and every row
-- in it are kept (a rollback never deletes data). Nothing was applied to any receptionist, so nothing is undone there.
-- Refuses (ROLLBACK_DRIFT) while a rollout is open, or if a function differs from that file's version. Safe to run twice.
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
  f record; v_busy boolean;
  mine constant jsonb := '{
    "public.zella_ai_rollout_propose(uuid,text,text,text)": "79631c2093ae76486f7d2c91bec10b6c",
    "public.zella_ai_rollout_approve(uuid,uuid,text)": "57e3be278c3598b59ca6e9a2c0fb2f13",
    "public.zella_ai_rollout_reject(uuid,uuid,text)": "b0bc6bb14d2f8386ad1fa2a0a004eb37",
    "public.zella_ai_rollout_pilot(uuid,uuid,uuid)": "099b06186803797c1a423125031facb6",
    "public.zella_ai_rollout_widen(uuid,uuid)": "4e457db3395a7d7a6132dfd381100254",
    "public.zella_ai_rollout_report(uuid,boolean,text)": "63bb661cf6439be54c22197ab46863c0",
    "public.zella_ai_rollouts_tick()": "6ee7822e9c3f2e36accea434e6c62222",
    "public.zella_ai_rollout_cancel(uuid,uuid,text)": "a0bab41b4a1841f8f95405c7e3689b09",
    "public.zella_ai_rollouts(uuid)": "c57277fc9b851dc51207d380fe2f7be3"
  }';
begin
  if to_regclass('public.ai_change_rollouts') is not null then
    execute 'select exists (select 1 from public.ai_change_rollouts where status in (''proposed'', ''approved_for_pilot'', ''pilot'', ''canary'', ''held'', ''awaiting_owner''))' into v_busy;
    if v_busy then raise exception 'ROLLBACK_DRIFT: a platform AI change rollout is open; cancel or finish it first'; end if;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_ai_rollouts.sql', f.sig;
    end if;
  end loop;
end $$;

do $$ begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_ai_rollouts_tick') then
      perform cron.unschedule('zella_ai_rollouts_tick');
    end if;
  end if;
end $$;
drop function if exists public.zella_ai_rollouts(uuid);
drop function if exists public.zella_ai_rollout_cancel(uuid, uuid, text);
drop function if exists public.zella_ai_rollouts_tick();
drop function if exists public.zella_ai_rollout_report(uuid, boolean, text);
drop function if exists public.zella_ai_rollout_widen(uuid, uuid);
drop function if exists public.zella_ai_rollout_pilot(uuid, uuid, uuid);
drop function if exists public.zella_ai_rollout_reject(uuid, uuid, text);
drop function if exists public.zella_ai_rollout_approve(uuid, uuid, text);
drop function if exists public.zella_ai_rollout_propose(uuid, text, text, text);

commit;
