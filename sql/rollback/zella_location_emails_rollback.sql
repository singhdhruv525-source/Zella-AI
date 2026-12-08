-- Rollback of sql/zella_location_emails.sql: unschedules the sweep, drops the triggers, the functions and
-- location_email_intents. Emails already written into the platform outbox stay there (the outbox is the record).
-- Refuses, changing nothing: ROLLBACK_DRIFT (a function changed since); ROLLBACK_BLOCKED (an intent is still waiting
-- to be written into the outbox, or held with facts that exist only here: let the worker finish, or the owner decides
-- what to keep first). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_phone_numbers carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
do $$
declare f record; v boolean;
  owned constant jsonb := '{
    "public.zella_location_when(timestamptz,text)": "989aa29e2ea0ef22a37c243d143f20f8",
    "public.zella_location_phone_text(text)": "11f559b73bea301b06671526107f802f",
    "public.zella_location_email(uuid,text,text,jsonb,jsonb)": "3f9527bf66e90683b6429e822d6a5cf7",
    "public.zella_location_email_people(uuid,uuid)": "091fbcb70f7ceaebd5cea4631e397bea",
    "public.zella_location_hours_text(uuid)": "8fc68d8793010d336ec46582c421efd3",
    "public.zella_location_email_locations_trg()": "7b3b5b3129aac89d68d52dbad811955b",
    "public.zella_location_email_requests_trg()": "55afda6e59c05182b774bcc1531fe537",
    "public.zella_location_email_holds_trg()": "dcdab5677a9dc1c16d45755ecda2a5e7",
    "public.zella_location_email_numbers_trg()": "7574191aa581d223a47dfae0401f69b5",
    "public.zella_location_email_phone_trg()": "d4ca352437607622903afc60e3677efd",
    "public.zella_location_email_orders_trg()": "6995734b234b6845afa2aa436928d1ef",
    "public.zella_location_email_people_trg()": "5dd0ce1c58bffb2a2fb6c6273271acea",
    "public.zella_location_email_sweep()": "d502649d18b94b4817b1c744ab6742ca",
    "public.zella_location_email_claim(integer)": "a3d1d13075f4a6c310db3db58a5d5435",
    "public.zella_location_email_done(uuid,text,text)": "2b8765868ee8e797e24aeb6de7f4ee36",
    "public.zella_location_email_requeue(uuid,uuid,text)": "f14fe066aeb62793d6a909999c5f9826"
  }';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'billing_email_intents' and column_name = 'people') then
    raise exception 'ROLLBACK_ORDER: roll back sql/zella_email_intents_one_queue.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_location_emails.sql', f.sig;
    end if;
  end loop;
  if to_regclass('public.location_email_intents') is not null then
    lock table public.location_email_intents in access exclusive mode;   -- held to commit: no intent is written between the check and the drop
    -- a held intent may be the only copy of its facts and recipients (it never reached the outbox): kept, so refused
    execute 'select exists (select 1 from public.location_email_intents where status in (''pending'', ''claimed'', ''held''))' into v;
    if v then raise exception 'ROLLBACK_BLOCKED: location emails are still waiting to be queued or are held'; end if;
  end if;
end $$;
do $$ begin
  if to_regclass('cron.job') is not null then   -- nested: cron.job is read only where pg_cron is installed
    if exists (select 1 from cron.job where jobname = 'zella_location_email_sweep') then
      perform cron.unschedule('zella_location_email_sweep');
    end if;
  end if;
end $$;
drop trigger if exists zella_location_email on public.locations;
drop trigger if exists zella_location_email on public.location_requests;
drop trigger if exists zella_location_email on public.location_number_holds;
drop trigger if exists zella_location_email on public.location_number_choices;
drop trigger if exists zella_location_email on public.business_phone_numbers;
drop trigger if exists zella_location_email on public.number_orders;
drop trigger if exists zella_location_email_ins on public.member_locations;
drop trigger if exists zella_location_email_del on public.member_locations;
drop trigger if exists zella_location_email_ins on public.staff_locations;
drop trigger if exists zella_location_email_del on public.staff_locations;
drop function if exists public.zella_location_email_done(uuid, text, text);
drop function if exists public.zella_location_email_requeue(uuid, uuid, text);
drop function if exists public.zella_location_email_claim(integer);
drop function if exists public.zella_location_email_sweep();
drop function if exists public.zella_location_email_people_trg();
drop function if exists public.zella_location_email_orders_trg();
drop function if exists public.zella_location_email_phone_trg();
drop function if exists public.zella_location_email_numbers_trg();
drop function if exists public.zella_location_email_holds_trg();
drop function if exists public.zella_location_email_requests_trg();
drop function if exists public.zella_location_email_locations_trg();
drop function if exists public.zella_location_hours_text(uuid);
drop function if exists public.zella_location_email(uuid, text, text, jsonb, jsonb);
drop function if exists public.zella_location_email_people(uuid, uuid);
drop function if exists public.zella_location_when(timestamptz, text);
drop function if exists public.zella_location_phone_text(text);
drop sequence if exists public.location_email_event_seq;
drop table if exists public.location_email_intents;
commit;
