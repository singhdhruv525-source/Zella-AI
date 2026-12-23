-- applies: sql/zella_envelope_reminders.sql
-- F-06 (TEN-13), queue 1: appointment reminders are claimed with a work envelope and finished only with it. A worker
-- for Business A can never finish Business B's reminder; a stale, replayed or replaced claim changes nothing; a late
-- answer with the current token is still recorded (BIZ-5); a completion without a token is refused at once.
-- Reminders ...0005c{a,b,c}, one per business, due now, on the fixture's appointments.
-- it is midday at each business whatever time the suite runs: a reminder is claimed only inside the contact window
update public.businesses set timezone = (select 'Etc/GMT' || case when h > 0 then '+' || h when h < 0 then h::text else '' end
                                           from (select extract(hour from now() at time zone 'UTC')::int - 12 h) x)
 where id in ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-00000000000c');
insert into public.automations (business_id, name, trigger_type, status)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Reminders', 'appointment_reminder', 'active' from unnest(array['a', 'b', 'c']) b;
update public.appointment_reminders set status = 'cancelled' where status in ('pending', 'sending');   -- only this test's reminders are due
insert into public.appointment_reminders (id, business_id, appointment_id, customer_id, kind, channel, hours_before, due_at)
select ('7e000000-0000-4000-8000-0000000005c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid,
       ('7e000000-0000-4000-8000-0000000002c' || b)::uuid, ('7e000000-0000-4000-8000-0000000000c' || b)::uuid, 'reminder', 'sms', 24, now() - interval '1 minute'
  from unnest(array['a', 'b', 'c']) b;
create temp table zt4_env (biz text primary key, reminder_id uuid, business_id uuid, token text) on commit drop;
grant all on zt4_env to service_role;
create or replace function pg_temp.zt4_refused(p_sql text, p_like text) returns boolean language plpgsql as $$
begin execute p_sql; return false; exception when others then if sqlerrm like p_like then return true; end if; raise; end $$;
grant execute on function pg_temp.zt4_refused(text, text) to service_role;

set local role service_role;
-- the claim hands out one envelope per reminder, each bound to the reminder's own business
do $$ declare j jsonb; x jsonb; begin
  j := public.zella_claim_reminders_enveloped(20, 'sms');
  assert jsonb_array_length(j) = 3, 'three reminders claimed, got ' || jsonb_array_length(j);
  assert j::text not like '%claim_token_hash%', 'the claim never returns the stored hash';
  for x in select value from jsonb_array_elements(j) loop
    assert x #>> '{envelope,business_id}' = x #>> '{business,id}', 'envelope business is the reminder''s business';
    assert x #>> '{envelope,work_item_id}' = x ->> 'reminder_id' and x #>> '{envelope,kind}' = 'appointment_reminder'
       and x #>> '{envelope,subject_id}' = x #>> '{appointment,id}' and x #>> '{envelope,idempotency_key}' = 'reminder:' || (x ->> 'reminder_id'), 'envelope fields';
    assert x #>> '{envelope,claim_token}' ~ '^[0-9a-f]{64}$', '32 random bytes';
    insert into zt4_env values (right(x ->> 'reminder_id', 1), (x ->> 'reminder_id')::uuid, (x #>> '{envelope,business_id}')::uuid, x #>> '{envelope,claim_token}');
  end loop;
  assert (select count(distinct token) from zt4_env) = 3, 'every claim has its own token';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.appointment_reminders r join zt4_env e on e.reminder_id = r.id
           where r.status = 'sending' and r.claim_token_hash = encode(sha256(convert_to(e.token, 'UTF8')), 'hex')
             and r.claim_token_hash <> e.token and r.claim_expires_at > now() + interval '14 minutes') = 3, 'only the sha256 of each token is stored, with a 15 minute expiry';
end $$;

set local role service_role;
-- the old claim and the old completions are closed for this queue
do $$ declare b uuid := '7e000000-0000-4000-8000-0000000005cb'; begin
  assert pg_temp.zt4_refused('select public.zella_claim_reminders(20, ''sms'')', '%permission denied%'), 'old claim is not callable by the service role';
  assert pg_temp.zt4_refused(format('select public.zella_complete_reminder(%L, true, null)', b), 'CLAIM_TOKEN_REQUIRED%'), 'old complete refused';
  assert pg_temp.zt4_refused(format('select public.zella_skip_reminder(%L, %L)', b, 'x'), 'CLAIM_TOKEN_REQUIRED%'), 'old skip refused';
end $$;
-- mixed businesses: A's envelope on B's reminder, and B's reminder named under A, are refused and change nothing
do $$ declare a zt4_env; b zt4_env; v text; begin
  select * into a from zt4_env where biz = 'a'; select * into b from zt4_env where biz = 'b';
  assert pg_temp.zt4_refused(format('select public.zella_complete_reminder(%L, %L, %L, true)', b.reminder_id, a.business_id, a.token), 'TENANT_MISMATCH%'), 'A''s envelope on B''s reminder';
  assert pg_temp.zt4_refused(format('select public.zella_complete_reminder(%L, %L, %L, true)', b.reminder_id, a.business_id, b.token), 'TENANT_MISMATCH%'), 'B''s token under A';
  assert pg_temp.zt4_refused(format('select public.zella_skip_reminder(%L, %L, %L, %L)', b.reminder_id, a.business_id, a.token, 'x'), 'TENANT_MISMATCH%'), 'A skips B''s reminder';
  begin perform public.zella_complete_reminder(b.reminder_id, a.business_id, a.token, true); exception when others then
    assert sqlstate = '23514', 'TENANT_MISMATCH uses errcode 23514, got ' || sqlstate; end;
  assert public.zella_complete_reminder(b.reminder_id, b.business_id, a.token, true) = 'CLAIM_LOST', 'A''s token on B''s own envelope';
  assert public.zella_complete_reminder(b.reminder_id, b.business_id, null, true) = 'CLAIM_LOST', 'no token';
  assert public.zella_skip_reminder(b.reminder_id, b.business_id, repeat('0', 64), 'x') = 'CLAIM_LOST', 'made up token';
  select status into v from public.appointment_reminders where id = b.reminder_id;
  assert v = 'sending', 'B''s reminder is untouched, still ' || v;
end $$;
reset role;
update public.appointment_reminders set claim_expires_at = now() - interval '1 minute' where id = '7e000000-0000-4000-8000-0000000005cb';
set local role service_role;
-- a late answer with the current token is recorded (the text was really sent); its replay changes nothing
do $$ declare b zt4_env; begin
  select * into b from zt4_env where biz = 'b';
  assert public.zella_complete_reminder(b.reminder_id, b.business_id, b.token, true) = 'sent', 'late completion with the current token is recorded';
  assert public.zella_complete_reminder(b.reminder_id, b.business_id, b.token, false, 'replay') = 'CLAIM_LOST', 'replay';
  assert (select status = 'sent' and claim_token_hash is null from public.appointment_reminders where id = b.reminder_id), 'B sent, hash cleared';
end $$;
-- a claim replaced by a newer one: the old token is lost, the new one finishes it
do $$ declare a zt4_env; j jsonb; v_new text; begin
  select * into a from zt4_env where biz = 'a';
  assert public.zella_complete_reminder(a.reminder_id, a.business_id, a.token, false, 'provider down') = 'retry', 'first failure retries';
  update public.appointment_reminders set due_at = now() - interval '1 minute' where id = a.reminder_id;
  j := public.zella_claim_reminders_enveloped(20, 'sms');
  assert jsonb_array_length(j) = 1 and j -> 0 ->> 'reminder_id' = a.reminder_id::text, 'A reclaimed';
  v_new := j -> 0 #>> '{envelope,claim_token}';
  assert v_new <> a.token, 'a new token';
  assert public.zella_complete_reminder(a.reminder_id, a.business_id, a.token, true) = 'CLAIM_LOST', 'stale worker';
  assert public.zella_skip_reminder(a.reminder_id, a.business_id, a.token, 'x') = 'CLAIM_LOST', 'stale worker skip';
  assert (select status from public.appointment_reminders where id = a.reminder_id) = 'sending', 'stale worker changed nothing';
  assert public.zella_skip_reminder(a.reminder_id, a.business_id, v_new, 'dry_run: no text was sent') = 'skipped', 'current claim skips';
end $$;
reset role;
update public.appointment_reminders set attempts = 2 where id = '7e000000-0000-4000-8000-0000000005cc';
set local role service_role;
-- C, working at the same time, finishes its own reminder as failed; the business is told
do $$ declare c zt4_env; begin
  select * into c from zt4_env where biz = 'c';
  assert public.zella_complete_reminder(c.reminder_id, c.business_id, c.token, false, 'provider down') = 'failed', 'C fails after its attempts';
end $$;
reset role;
do $$ begin
  assert exists (select 1 from public.staff_notifications where business_id = '7e000000-0000-4000-8000-00000000000c' and kind = 'reminder_failed'), 'C is told';
  assert not exists (select 1 from public.staff_notifications where business_id in ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-00000000000b') and kind = 'reminder_failed'), 'A and B are not told about C';
end $$;
-- signed in people and anon can run none of it
do $$ declare r text; s text; begin
  foreach r in array array['anon', 'authenticated'] loop
    foreach s in array array['public.zella_claim_reminders_enveloped(integer,text)', 'public.zella_complete_reminder(uuid,uuid,text,boolean,text)',
                             'public.zella_skip_reminder(uuid,uuid,text,text)', 'public.zella_claim_reminders(integer,text)'] loop
      assert not has_function_privilege(r, s, 'execute'), r || ' can run ' || s;
    end loop;
  end loop;
end $$;
select 'PASS F-06 work envelope, reminders: A''s envelope never finishes B''s reminder; stale, replayed and replaced claims change nothing; a late answer with the current token is recorded; no token is refused; C fails only its own';
