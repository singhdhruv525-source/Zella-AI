-- zella_complete_reminder(uuid, boolean, text, integer) after sql/zella_reminder_retry_wait.sql (test data only; rolled
-- back at the end). Stops with an error on the first wrong answer.
\set ON_ERROR_STOP 1
begin;
insert into public.businesses (id, name) values ('d1290000-0000-0000-0000-000000000002', 'Test Reminder Waits 2');
insert into public.appointments (id, business_id, title, status, start_time, end_time)
  values ('d1290000-0000-0000-0000-0000000000a2', 'd1290000-0000-0000-0000-000000000002', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour');
delete from public.appointment_reminders where appointment_id = 'd1290000-0000-0000-0000-0000000000a2';
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status, attempts)
  select ('d1290000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'd1290000-0000-0000-0000-000000000002',
         'd1290000-0000-0000-0000-0000000000a2', 'reminder', 'email', n, now(), 'sending', case when n = 6 then 2 else 1 end
    from generate_series(1, 7) n;
do $$
declare r text; m numeric;
  w constant uuid[] := array['d1290000-0000-0000-0000-000000000101','d1290000-0000-0000-0000-000000000102','d1290000-0000-0000-0000-000000000103',
                             'd1290000-0000-0000-0000-000000000104','d1290000-0000-0000-0000-000000000105']::uuid[];
  given constant integer[] := array[30, null, 999, 0, -5];
  want constant integer[] := array[30, 10, 60, 1, 1];
begin
  for i in 1..5 loop
    r := public.zella_complete_reminder(w[i], false, 'Rate limited (429); trying again later.', given[i]);
    select round(extract(epoch from due_at - now()) / 60) into m from public.appointment_reminders where id = w[i] and status = 'pending';
    if r <> 'retry' or m is distinct from want[i] then
      raise exception 'FAIL wait % gave % and % minutes, wanted retry and %', given[i], r, m, want[i];
    end if;
  end loop;
  raise notice 'PASS waits: 30 stays 30, none is 10, 999 is 60, 0 and -5 are 1';
  -- the last try fails for good whatever the wait, and the business is told once
  r := public.zella_complete_reminder('d1290000-0000-0000-0000-000000000106', false, 'Rate limited (429); trying again later.', 30);
  if r <> 'failed' or (select count(*) from public.staff_notifications where business_id = 'd1290000-0000-0000-0000-000000000002' and kind = 'reminder_failed') <> 1 then
    raise exception 'FAIL last try: %', r;
  end if;
  raise notice 'PASS the last try fails for good and the business is told once';
  if public.zella_complete_reminder('d1290000-0000-0000-0000-000000000107', true, null, 30) <> 'sent'
     or public.zella_complete_reminder('d1290000-0000-0000-0000-000000000107', false, 'late', 30) <> 'sent' then
    raise exception 'FAIL a sent reminder';
  end if;
  raise notice 'PASS success is sent whatever the wait, and a finished reminder is not changed';
  begin perform public.zella_complete_reminder('d1290000-0000-0000-0000-0000000001ff', false, 'x', 30); raise exception 'FAIL unknown reminder accepted';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if; end;
  raise notice 'PASS an unknown reminder is NOT_FOUND';
end $$;
rollback;
-- server only: no signed in person or visitor may call either version
do $$ begin
  if has_function_privilege('anon', 'public.zella_complete_reminder(uuid,boolean,text,integer)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_complete_reminder(uuid,boolean,text,integer)', 'execute')
     or has_function_privilege('anon', 'public.zella_complete_reminder(uuid,boolean,text)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_complete_reminder(uuid,boolean,text)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_complete_reminder(uuid,boolean,text,integer)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_complete_reminder(uuid,boolean,text)', 'execute') then
    raise exception 'FAIL grants';
  end if;
  raise notice 'PASS both versions are server only';
end $$;
