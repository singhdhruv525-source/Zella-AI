-- zella_complete_reminder(uuid, uuid, text, boolean, text, integer), the work envelope completion with a wait, after
-- sql/zella_envelope_reminders.sql and sql/zella_reminder_retry_wait.sql (test data only; rolled
-- back at the end). Stops with an error on the first wrong answer.
\set ON_ERROR_STOP 1
begin;
insert into public.businesses (id, name) values ('d1290000-0000-0000-0000-000000000002', 'Test Reminder Waits 2');
insert into public.appointments (id, business_id, title, status, start_time, end_time)
  values ('d1290000-0000-0000-0000-0000000000a2', 'd1290000-0000-0000-0000-000000000002', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour');
delete from public.appointment_reminders where appointment_id = 'd1290000-0000-0000-0000-0000000000a2';
insert into public.businesses (id, name) values ('d1290000-0000-0000-0000-000000000003', 'Test Reminder Waits 3');
-- each claimed with the token 'tok' (the claim stores only its sha256, sql/zella_envelope_reminders.sql)
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status, attempts, claim_token_hash)
  select ('d1290000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'd1290000-0000-0000-0000-000000000002',
         'd1290000-0000-0000-0000-0000000000a2', 'reminder', 'email', n, now(), 'sending', case when n = 6 then 2 else 1 end,
         encode(sha256(convert_to('tok', 'UTF8')), 'hex')
    from generate_series(1, 9) n;
do $$
declare r text; m numeric;
  w constant uuid[] := array['d1290000-0000-0000-0000-000000000101','d1290000-0000-0000-0000-000000000102','d1290000-0000-0000-0000-000000000103',
                             'd1290000-0000-0000-0000-000000000104','d1290000-0000-0000-0000-000000000105']::uuid[];
  given constant integer[] := array[30, null, 999, 0, -5];
  want constant integer[] := array[30, 10, 60, 1, 1];
begin
  for i in 1..5 loop
    r := public.zella_complete_reminder(w[i], 'd1290000-0000-0000-0000-000000000002', 'tok', false, 'Rate limited (429); trying again later.', given[i]);
    select round(extract(epoch from due_at - now()) / 60) into m from public.appointment_reminders where id = w[i] and status = 'pending';
    if r <> 'retry' or m is distinct from want[i] then
      raise exception 'FAIL wait % gave % and % minutes, wanted retry and %', given[i], r, m, want[i];
    end if;
  end loop;
  raise notice 'PASS waits: 30 stays 30, none is 10, 999 is 60, 0 and -5 are 1';
  -- the last try fails for good whatever the wait, and the business is told once
  r := public.zella_complete_reminder('d1290000-0000-0000-0000-000000000106', 'd1290000-0000-0000-0000-000000000002', 'tok', false, 'Rate limited (429); trying again later.', 30);
  if r <> 'failed' or (select count(*) from public.staff_notifications where business_id = 'd1290000-0000-0000-0000-000000000002' and kind = 'reminder_failed') <> 1 then
    raise exception 'FAIL last try: %', r;
  end if;
  raise notice 'PASS the last try fails for good and the business is told once';
  -- one statement per call, so each sees what the one before it wrote
  r := public.zella_complete_reminder('d1290000-0000-0000-0000-000000000107', 'd1290000-0000-0000-0000-000000000002', 'tok', true, null, 30);
  if r <> 'sent' then raise exception 'FAIL a sent reminder: %', r; end if;
  r := public.zella_complete_reminder('d1290000-0000-0000-0000-000000000107', 'd1290000-0000-0000-0000-000000000002', 'tok', false, 'late', 30);
  if r <> 'CLAIM_LOST' or (select status from public.appointment_reminders where id = 'd1290000-0000-0000-0000-000000000107') <> 'sent' then
    raise exception 'FAIL a finished reminder changed: %', r;
  end if;
  raise notice 'PASS success is sent whatever the wait, and the same token can''t finish it again';
  -- the envelope's checks stay as they are: another business, or a wrong token, changes nothing
  begin perform public.zella_complete_reminder('d1290000-0000-0000-0000-000000000108', 'd1290000-0000-0000-0000-000000000003', 'tok', false, 'x', 30);
    raise exception 'FAIL another business accepted';
  exception when check_violation then if sqlerrm not like 'TENANT_MISMATCH%' then raise; end if; end;
  r := public.zella_complete_reminder('d1290000-0000-0000-0000-000000000109', 'd1290000-0000-0000-0000-000000000002', 'wrong', false, 'x', 30);
  if r <> 'CLAIM_LOST'
     or (select status from public.appointment_reminders where id in ('d1290000-0000-0000-0000-000000000108', 'd1290000-0000-0000-0000-000000000109') group by status) <> 'sending' then
    raise exception 'FAIL envelope checks';
  end if;
  raise notice 'PASS another business is TENANT_MISMATCH and a wrong token is CLAIM_LOST, nothing changes (TEN-13)';
  begin perform public.zella_complete_reminder('d1290000-0000-0000-0000-0000000001ff', 'd1290000-0000-0000-0000-000000000002', 'tok', false, 'x', 30); raise exception 'FAIL unknown reminder accepted';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if; end;
  raise notice 'PASS an unknown reminder is NOT_FOUND';
end $$;
rollback;
-- server only: no signed in person or visitor may call either version
do $$ begin
  if has_function_privilege('anon', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)', 'execute')
     or has_function_privilege('anon', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)', 'execute')
     or has_function_privilege('authenticated', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)', 'execute') then
    raise exception 'FAIL grants';
  end if;
  raise notice 'PASS both versions are server only';
end $$;
