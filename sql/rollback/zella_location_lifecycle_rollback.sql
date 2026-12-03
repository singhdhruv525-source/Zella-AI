-- Rollback of sql/zella_location_lifecycle.sql: unschedules zella_location_resume_due, drops the plan guard and number left triggers, the
-- functions, location_extra_periods, location_number_holds and location_requests, and the locations columns is_extra
-- and went_live_at. Locations themselves stay (sql/zella_locations.sql owns them).
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since), ROLLBACK_ORDER (sql/zella_location_go_live.sql
-- still applied), ROLLBACK_BLOCKED (a paid location was asked for, a number is or was held, an extra location was live,
-- or a location is marked extra or live: customer and billing data, DB-4; the owner decides). Safe to run twice.
begin;

do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_location_limits(uuid,text,integer)": "918ee0fafde7d593714eae3518d19efe",
    "public.zella_location_allowance(uuid)": "16309d15281aaa6f7fa88c9c0ff5696e",
    "public.zella_location_create(uuid,text,text,jsonb,uuid,uuid,boolean)": "419bdefc1972aa2ab48a037dc3cf8bc7",
    "public.zella_location_add(uuid,text,text,jsonb,uuid,text)": "1ad31e887dc67d1c68e13a5103d83a42",
    "public.zella_location_request_decide(uuid,boolean,text)": "f1992bdc0af16bbc696cdff71d4066e7",
    "public.zella_location_request_cancel(uuid,text)": "538563159b1d967eb25a5e337c14dfab",
    "public.zella_location_requests(uuid)": "ec80df5f433da7ac75f0677dc0053bb0",
    "public.zella_location_rename(uuid,text,text)": "0b30e9f5a47a0398e3f78f60d3bd0754",
    "public.zella_location_pause(uuid,timestamptz,text)": "f51fc152171cfedca781f7260a715088",
    "public.zella_location_resume(uuid,text)": "7d0a0180ada1456794293dcee6cb0b2b",
    "public.zella_location_resume_due()": "d8d92524522b11637daf3d34f457f60a",
    "public.zella_location_make_main(uuid,text)": "9cd5655a927b142eabc4b5ba5f8cb431",
    "public.zella_location_close(uuid,text,text)": "640d9aad66352f784285e22eda71389c",
    "public.zella_location_number_holds(uuid)": "fd42325d2b1e8591e442639cf0d426a5",
    "public.zella_location_number_decide(uuid,text,uuid,text)": "4303e8cbd499189998aa219b63ce4cf4",
    "public.zella_location_extra_open(uuid)": "f0df85e8b789e8050340ed016ee25a97",
    "public.zella_location_extra_days(uuid,date,date)": "5113c729c1ef1283d92b6a849b3e46f5",
    "public.zella_location_plan_guard_trg()": "ae3fa3f915ce978fa0b2204f6bce0331",
    "public.zella_location_hold_number_left_trg()": "8bb8123f993512cf99ac7d232aee85fb"
  }';
begin
  if to_regclass('public.location_go_live_checks') is not null then raise exception 'ROLLBACK_ORDER: roll back sql/zella_location_go_live.sql first'; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_lifecycle.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.location_requests') is null then return; end if;
  -- held to commit: no request, hold, extra period, extra or live location, or plan change is written between the check and the drops
  lock table public.business_plans, public.business_phone_numbers, public.locations, public.location_requests, public.location_number_holds, public.location_extra_periods
    in access exclusive mode;
  execute 'select exists (select 1 from public.location_requests) or exists (select 1 from public.location_number_holds)
             or exists (select 1 from public.location_extra_periods) or exists (select 1 from public.locations where is_extra or went_live_at is not null)' into v;
  if v then raise exception 'ROLLBACK_BLOCKED: paid location requests, number holds, extra periods or live locations exist'; end if;
end $$;

do $$ begin
  if to_regclass('cron.job') is not null then   -- nested: cron.job is read only where pg_cron is installed
    if exists (select 1 from cron.job where jobname = 'zella_location_resume_due') then
      perform cron.unschedule('zella_location_resume_due');
    end if;
  end if;
end $$;
drop trigger if exists zella_location_hold_number_left on public.business_phone_numbers;
drop function if exists public.zella_location_hold_number_left_trg();
drop trigger if exists zella_location_plan_guard on public.business_plans;
drop function if exists public.zella_location_plan_guard_trg();
drop function if exists public.zella_location_extra_days(uuid, date, date);
drop function if exists public.zella_location_extra_open(uuid);
drop function if exists public.zella_location_number_decide(uuid, text, uuid, text);
drop function if exists public.zella_location_number_holds(uuid);
drop function if exists public.zella_location_close(uuid, text, text);
drop function if exists public.zella_location_make_main(uuid, text);
drop function if exists public.zella_location_resume_due();
drop function if exists public.zella_location_resume(uuid, text);
drop function if exists public.zella_location_pause(uuid, timestamptz, text);
drop function if exists public.zella_location_rename(uuid, text, text);
drop function if exists public.zella_location_requests(uuid);
drop function if exists public.zella_location_request_cancel(uuid, text);
drop function if exists public.zella_location_request_decide(uuid, boolean, text);
drop function if exists public.zella_location_add(uuid, text, text, jsonb, uuid, text);
drop function if exists public.zella_location_create(uuid, text, text, jsonb, uuid, uuid, boolean);
drop function if exists public.zella_location_allowance(uuid);
drop function if exists public.zella_location_limits(uuid, text, integer);
drop table if exists public.location_extra_periods;
drop table if exists public.location_number_holds;
drop table if exists public.location_requests;
alter table public.locations drop column if exists went_live_at;
alter table public.locations drop column if exists is_extra;

commit;
