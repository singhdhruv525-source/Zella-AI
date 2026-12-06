-- zella_hold_reminder (sql/zella_reminder_unknown.sql, after sql/zella_envelope_reminders.sql): a reminder whose provider
-- gave no answer is held as 'unknown' (ARC-4), never retried, never freed by the stuck-work sweep, with one urgent
-- platform alert naming it. Test data only; rolled back at the end. Stops with an error on the first wrong answer.
\set ON_ERROR_STOP 1
begin;
insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-000000000001', 'Test Unknown A'), ('d6770000-0000-0000-0000-000000000002', 'Test Unknown B');
insert into public.appointments (id, business_id, title, status, start_time, end_time)
  values ('d6770000-0000-0000-0000-0000000000a1', 'd6770000-0000-0000-0000-000000000001', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour');
delete from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000a1';
-- claimed with the token 'tok' over an hour ago, as a reminder the sweep would free
insert into public.appointment_reminders (id, business_id, appointment_id, kind, channel, hours_before, due_at, status, attempts, claim_token_hash)
  select ('d6770000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'd6770000-0000-0000-0000-000000000001',
         'd6770000-0000-0000-0000-0000000000a1', 'reminder', 'sms', n, now() - interval '2 hours', 'sending', 1,
         encode(sha256(convert_to('tok', 'UTF8')), 'hex')
    from generate_series(1, 4) n;
do $$
declare r text;
begin
  r := public.zella_hold_reminder('d6770000-0000-0000-0000-000000000101', 'd6770000-0000-0000-0000-000000000001', 'tok', 'No answer from the provider (timed out).');
  if r <> 'unknown' or (select status <> 'unknown' or claim_token_hash is not null or error is null from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') then
    raise exception 'FAIL hold: %', r;
  end if;
  if (select count(*) from public.platform_alerts where kind = 'reminder_unknown' and business_id = 'd6770000-0000-0000-0000-000000000001'
        and meta ->> 'reminder_id' = 'd6770000-0000-0000-0000-000000000101' and severity = 'urgent') <> 1 then
    raise exception 'FAIL the alert does not name the reminder';
  end if;
  raise notice 'PASS a held reminder is unknown, its claim cleared, with one urgent alert naming it';
  -- the same token can't act on it again, and a second hold changes nothing
  r := public.zella_hold_reminder('d6770000-0000-0000-0000-000000000101', 'd6770000-0000-0000-0000-000000000001', 'tok', 'again');
  if r <> 'CLAIM_LOST' then raise exception 'FAIL second hold: %', r; end if;
  raise notice 'PASS a second hold is CLAIM_LOST and changes nothing';
  -- another business's envelope is refused, and a wrong token is CLAIM_LOST
  begin
    perform public.zella_hold_reminder('d6770000-0000-0000-0000-000000000102', 'd6770000-0000-0000-0000-000000000002', 'tok', 'x');
    raise exception 'FAIL another business held it';
  exception when sqlstate '23514' then null;
  end;
  if public.zella_hold_reminder('d6770000-0000-0000-0000-000000000102', 'd6770000-0000-0000-0000-000000000001', 'not-tok', 'x') <> 'CLAIM_LOST' then
    raise exception 'FAIL a wrong token';
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000102') <> 'sending' then raise exception 'FAIL refused holds changed it'; end if;
  raise notice 'PASS another business''s envelope is refused (TENANT_MISMATCH) and a wrong token is CLAIM_LOST';
end $$;
-- the stuck-work sweep frees reminders stuck in sending, never an unknown one; the claim never takes it
select public.zella_check_engine_health();
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') <> 'unknown' then
    raise exception 'FAIL the sweep freed a held reminder';
  end if;
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000103') <> 'pending' then
    raise exception 'FAIL the sweep test is not a real test (a stuck sending reminder was not freed)';
  end if;
  raise notice 'PASS the stuck-work sweep frees a stuck sending reminder but never an unknown one';
end $$;
-- the claim takes the freed one, never the unknown one
select public.zella_claim_reminders_enveloped(50, 'sms');
do $$ begin
  if (select status from public.appointment_reminders where id = 'd6770000-0000-0000-0000-000000000101') <> 'unknown' then
    raise exception 'FAIL the claim took a held reminder';
  end if;
  raise notice 'PASS the claim never takes an unknown reminder';
end $$;
do $$ begin
  if has_function_privilege('authenticated', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute')
     or has_function_privilege('anon', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_hold_reminder(uuid,uuid,text,text)', 'execute') then
    raise exception 'FAIL grants';
  end if;
  raise notice 'PASS server only: never anon or a signed in user';
end $$;
rollback;
