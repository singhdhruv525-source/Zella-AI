-- Exact rollback of sql/zella_calendar_page.sql: drops the functions and the index it made. Nothing it made holds data; an offer already made stays on its
-- waitlist entry and is answered as before. Roll the web app back first: its Calendar reads these.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version. Read committed only, under the zella_schema_change
-- lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_calendar_words(text,integer)', 'f9f2895df3b2abc537dec54e9f6d6cae'),
  ('public.zella_calendar_place(text)', '8af49156ab9d3a4b4997080e7781197a'),
  ('public.zella_calendar_hours(uuid,date[])', '02b2ae22ce0ce49cc7ad48063a90d4a5'),
  ('public.zella_calendar_work(uuid,date[],uuid)', '326b2ec648b439cd86665e486c1e78a5'),
  ('public.zella_calendar_free(uuid,date[],uuid)', '07b6b8a0c025cff51e98ac91cb947c0b'),
  ('public.zella_calendar_range(uuid,date,date,uuid)', '7d84356d26afbff01d0a99b54a44027c'),
  ('public.zella_calendar_days(uuid,date,date,uuid)', '8ea2667b6366f715cf3568037d87bcff'),
  ('public.zella_calendar_openings(uuid,date)', 'ab2194660d33647fb1eab0fde5ee2d72'),
  ('public.zella_calendar_waiting(uuid)', '5447c12746c6daacbe165c80e0d25f82'),
  ('public.zella_waitlist_offer(uuid,timestamp with time zone,uuid)', '5f04ae4fcea65e2b159d7f8ffa4af98d')
/*end*/ $$;
do $$ declare r record; begin
  if (select count(*) filter (where to_regprocedure(sig) is not null) from pg_temp.mine()) = 0 then return; end if;
  for r in select * from pg_temp.mine() loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  for r in select * from pg_temp.mine() loop execute format('drop function %s', r.sig); end loop;
  drop index if exists public.appointments_requested_idx;
end $$;
commit;
