-- applies: sql/zella_envelope_followup_texts.sql
-- F-06 (TEN-13), queue 2: follow-up texts are claimed with a work envelope and finished only with it. A worker for
-- Business A can never finish Business B's text; a stale, replayed or replaced claim changes nothing; a late answer with
-- the current token is still recorded (BIZ-5); a finish without a token is refused at once on a claimed text, while
-- every other writer of followup_tasks.status keeps working (emails, calls, reapers, staff, erasure, deletion).
-- Text tasks ...0006c{a,b,c} (kind reply_help: a reply, so the calling window never delays the claim).
update public.followup_tasks set status = 'cancelled' where status in ('pending', 'in_progress');   -- only this test's tasks are due
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts)
select ('7e000000-0000-4000-8000-0000000006c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid,
       ('7e000000-0000-4000-8000-0000000000c' || b)::uuid, 'reply_help', 'sms', now() - interval '1 minute', 2
  from unnest(array['a', 'b', 'c']) b;
create temp table zt4_env (biz text primary key, task_id uuid, business_id uuid, token text) on commit drop;
grant all on zt4_env to service_role, authenticated;
create or replace function pg_temp.zt4_refused(p_sql text, p_like text) returns boolean language plpgsql as $$
begin execute p_sql; return false; exception when others then if sqlerrm like p_like then return true; end if; raise; end $$;
grant execute on function pg_temp.zt4_refused(text, text) to service_role, authenticated;
create or replace function pg_temp.zt4_task(p uuid) returns text language plpgsql as $$
begin return (select status || '/' || case when to_jsonb(t) ->> 'claim_token_hash' is null then 'nohash' else 'hash' end from public.followup_tasks t where id = p); end $$;
grant execute on function pg_temp.zt4_task(uuid) to service_role, authenticated;

-- red today: B's text task finished by ID alone
do $$ begin
  update public.followup_tasks set status = 'in_progress', attempts = 1, claimed_at = now() where id = '7e000000-0000-4000-8000-0000000006cb';
  if to_regprocedure('public.zella_claim_followup_texts_enveloped(integer,text[])') is null then
    perform public.zella_complete_followup_task('7e000000-0000-4000-8000-0000000006cb', 'sms_sent');
    raise exception 'B''s text task was finished by ID alone, no envelope';
  end if;
  update public.followup_tasks set status = 'pending', attempts = 0, claimed_at = null where id = '7e000000-0000-4000-8000-0000000006cb';
end $$;

set local role service_role;
-- the claim hands out one envelope per text task, each bound to the task's own business
do $$ declare j jsonb; x jsonb; begin
  j := public.zella_claim_followup_texts_enveloped(20, null);
  assert jsonb_array_length(j) = 3, 'three text tasks claimed, got ' || jsonb_array_length(j);
  assert j::text not like '%claim_token_hash%', 'the claim never returns the stored hash';
  for x in select value from jsonb_array_elements(j) loop
    assert x #>> '{envelope,business_id}' = x #>> '{business,id}', 'envelope business is the task''s business';
    assert x #>> '{envelope,work_item_id}' = x ->> 'task_id' and x #>> '{envelope,kind}' = 'followup_text'
       and x #>> '{envelope,subject_id}' = x #>> '{customer,id}' and x #>> '{envelope,idempotency_key}' = 'task:' || (x ->> 'task_id'), 'envelope fields';
    assert x #>> '{envelope,claim_token}' ~ '^[0-9a-f]{64}$', '32 random bytes';
    insert into zt4_env values (right(x ->> 'task_id', 1), (x ->> 'task_id')::uuid, (x #>> '{envelope,business_id}')::uuid, x #>> '{envelope,claim_token}');
  end loop;
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.followup_tasks t join zt4_env e on e.task_id = t.id
           where t.status = 'in_progress' and t.claim_token_hash = encode(sha256(convert_to(e.token, 'UTF8')), 'hex')
             and t.claim_expires_at > now() + interval '14 minutes') = 3, 'only the sha256 of each token is stored, with a 15 minute expiry';
end $$;

set local role service_role;
-- the old text claim is closed, and the old completions are refused on a claimed text task
do $$ declare b uuid := '7e000000-0000-4000-8000-0000000006cb'; begin
  assert pg_temp.zt4_refused('select public.zella_claim_followup_texts(20, null)', '%permission denied%'), 'old text claim is not callable by the service role';
  -- every other way to claim a text without an envelope is closed too: the text claim's inner base and the generic
  -- claim of every channel (CodeAnt, PR #716); a task they claimed would hold no claim hash, so the guard couldn't help
  assert pg_temp.zt4_refused('select public.zella_claim_followup_texts_base(20, null)', '%permission denied%'), 'text claim base is not callable by the service role';
  assert pg_temp.zt4_refused('select public.zella_claim_followup_tasks(20, null)', '%permission denied%'), 'generic follow-up claim is not callable by the service role';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L, %L)', b, 'sms_sent'), 'CLAIM_TOKEN_REQUIRED%'), 'old complete refused';
  assert pg_temp.zt4_refused(format('select public.zella_skip_followup_task(%L, %L)', b, 'x'), 'CLAIM_TOKEN_REQUIRED%'), 'old skip refused';
  assert pg_temp.zt4_task(b) = 'in_progress/hash', 'untouched';
end $$;
-- mixed businesses: refused, nothing changes
do $$ declare a zt4_env; b zt4_env; begin
  select * into a from zt4_env where biz = 'a'; select * into b from zt4_env where biz = 'b';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(p_task_id => %L, p_business_id => %L, p_claim_token => %L, p_outcome => %L)', b.task_id, a.business_id, a.token, 'sms_sent'), 'TENANT_MISMATCH%'), 'A''s envelope on B''s task';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(p_task_id => %L, p_business_id => %L, p_claim_token => %L, p_outcome => %L)', b.task_id, a.business_id, b.token, 'sms_sent'), 'TENANT_MISMATCH%'), 'B''s token under A';
  assert pg_temp.zt4_refused(format('select public.zella_skip_followup_task(p_task_id => %L, p_business_id => %L, p_claim_token => %L, p_reason => %L)', b.task_id, a.business_id, a.token, 'x'), 'TENANT_MISMATCH%'), 'A skips B''s task';
  begin perform public.zella_complete_followup_task(b.task_id, a.business_id, a.token, 'sms_sent'); exception when others then
    assert sqlstate = '23514', 'TENANT_MISMATCH uses errcode 23514, got ' || sqlstate; end;
  assert public.zella_complete_followup_task(b.task_id, b.business_id, a.token, 'sms_sent') = 'CLAIM_LOST', 'A''s token on B''s own envelope';
  assert public.zella_complete_followup_task(b.task_id, b.business_id, null, 'sms_sent') = 'CLAIM_LOST', 'no token';
  assert public.zella_skip_followup_task(b.task_id, b.business_id, repeat('0', 64), 'x') = 'CLAIM_LOST', 'made up token';
  assert pg_temp.zt4_task(b.task_id) = 'in_progress/hash', 'B''s task untouched';
  -- the old function refuses the outcome: everything rolls back, the claim stays
  begin perform public.zella_complete_followup_task(b.task_id, b.business_id, b.token, 'not_an_outcome'); raise exception 'bad outcome accepted';
  exception when others then if sqlerrm not like '%BAD_OUTCOME%' then raise; end if; end;
  assert pg_temp.zt4_task(b.task_id) = 'in_progress/hash', 'a refused outcome leaves the claim in place';
end $$;
reset role;
update public.followup_tasks set claim_expires_at = now() - interval '1 minute' where id = '7e000000-0000-4000-8000-0000000006cb';
set local role service_role;
-- a late answer with the current token is recorded; its replay changes nothing
do $$ declare b zt4_env; begin
  select * into b from zt4_env where biz = 'b';
  assert public.zella_complete_followup_task(b.task_id, b.business_id, b.token, 'sms_sent') = 'done', 'late completion with the current token is recorded';
  assert public.zella_complete_followup_task(b.task_id, b.business_id, b.token, 'failed', 'replay') = 'CLAIM_LOST', 'replay';
  assert pg_temp.zt4_task(b.task_id) = 'done/nohash', 'B done, hash cleared';
end $$;
-- a claim replaced by a newer one: the old token is lost, the new one finishes it
do $$ declare a zt4_env; j jsonb; v_new text; begin
  select * into a from zt4_env where biz = 'a';
  assert public.zella_complete_followup_task(a.task_id, a.business_id, a.token, 'failed', 'provider down', 5) = 'retry_scheduled', 'first failure retries';
  update public.followup_tasks set due_at = now() - interval '1 minute' where id = a.task_id;
  j := public.zella_claim_followup_texts_enveloped(20, null);
  assert jsonb_array_length(j) = 1 and j -> 0 ->> 'task_id' = a.task_id::text, 'A reclaimed';
  v_new := j -> 0 #>> '{envelope,claim_token}';
  assert public.zella_complete_followup_task(a.task_id, a.business_id, a.token, 'sms_sent') = 'CLAIM_LOST', 'stale worker';
  assert public.zella_skip_followup_task(a.task_id, a.business_id, a.token, 'x') = 'CLAIM_LOST', 'stale worker skip';
  assert pg_temp.zt4_task(a.task_id) = 'in_progress/hash', 'stale worker changed nothing';
  update zt4_env set token = v_new where biz = 'a';
end $$;
reset role;

-- other writers of followup_tasks.status on a claimed text task
-- staff (A's admin): cancel and lead stage touch only pending tasks; never CLAIM_TOKEN_REQUIRED for a person
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a2');
do $$ begin
  perform public.zella_cancel_followup_task('7e000000-0000-4000-8000-0000000006ca');
  perform public.zella_set_lead_stage('7e000000-0000-4000-8000-0000000000ca', 'contacted');
  assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006ca') = 'in_progress/hash', 'staff paths leave the claimed text alone, without an error';
end $$;
reset role;
-- an unexpired claim can't be moved by a direct write either
do $$ begin
  assert pg_temp.zt4_refused('update public.followup_tasks set status = ''pending'' where id = ''7e000000-0000-4000-8000-0000000006ca''', 'CLAIM_TOKEN_REQUIRED%'), 'unexpired claim';
end $$;
-- the claim fields of a held claim can't be written directly either: clearing the hash, moving the expiry or backdating
-- the claim time (to fake a reaper's takeover) is refused, so an ID-only finish can't follow (CodeAnt, PR #716)
set local role service_role;
do $$ declare a uuid := '7e000000-0000-4000-8000-0000000006ca'; begin
  assert pg_temp.zt4_refused(format('update public.followup_tasks set claim_token_hash = null where id = %L', a), 'CLAIM_TOKEN_REQUIRED%'), 'hash cleared directly';
  assert pg_temp.zt4_refused(format('update public.followup_tasks set claim_expires_at = now() - interval ''1 hour'' where id = %L', a), 'CLAIM_TOKEN_REQUIRED%'), 'expiry moved directly';
  assert pg_temp.zt4_refused(format('update public.followup_tasks set claimed_at = now() - interval ''2 hours'' where id = %L', a), 'CLAIM_TOKEN_REQUIRED%'), 'claim time backdated directly';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L, %L)', a, 'sms_sent'), 'CLAIM_TOKEN_REQUIRED%'), 'still no ID-only finish';
  assert pg_temp.zt4_task(a) = 'in_progress/hash', 'held claim untouched: ' || pg_temp.zt4_task(a);
end $$;
reset role;
-- an expired claim that no reaper has taken over yet (15 to 30 minutes after the claim): still finished only with the
-- envelope. Only the reapers' own moves (back to pending with the result untouched, or failed as 'stuck') take it over.
update public.followup_tasks set claimed_at = now() - interval '20 minutes', claim_expires_at = now() - interval '5 minutes' where id = '7e000000-0000-4000-8000-0000000006ca';
set local role service_role;
do $$ declare a uuid := '7e000000-0000-4000-8000-0000000006ca'; begin
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L, %L)', a, 'sms_sent'), 'CLAIM_TOKEN_REQUIRED%'), 'old complete on an expired claim';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L, %L)', a, 'failed'), 'CLAIM_TOKEN_REQUIRED%'), 'old complete, failed, on an expired claim';
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L::uuid, %L::text, %L::text, null::text, null::uuid, 5)', a, 'no_answer', 'id only'), 'CLAIM_TOKEN_REQUIRED%'), 'old retry on an expired claim';
  assert pg_temp.zt4_refused(format('select public.zella_skip_followup_task(%L, %L)', a, 'x'), 'CLAIM_TOKEN_REQUIRED%'), 'old skip on an expired claim';
  assert pg_temp.zt4_refused(format('select public.zella_release_call(%L, %L)', 'task', a), 'CLAIM_TOKEN_REQUIRED%'), 'call release on an expired text claim';
  assert pg_temp.zt4_task(a) = 'in_progress/hash', 'expired claim untouched: ' || pg_temp.zt4_task(a);
end $$;
reset role;
do $$ begin
  assert pg_temp.zt4_refused('update public.followup_tasks set status = ''done'', outcome = ''sms_sent'' where id = ''7e000000-0000-4000-8000-0000000006ca''', 'CLAIM_TOKEN_REQUIRED%'), 'direct finish of an expired claim';
  assert pg_temp.zt4_refused('update public.followup_tasks set status = ''failed'', outcome = ''failed'' where id = ''7e000000-0000-4000-8000-0000000006ca''', 'CLAIM_TOKEN_REQUIRED%'), 'direct fail of an expired claim';
end $$;
-- the reaper takes an expired claim over and the late worker's finish is CLAIM_LOST
update public.followup_tasks set claimed_at = now() - interval '31 minutes', claim_expires_at = now() - interval '16 minutes' where id = '7e000000-0000-4000-8000-0000000006ca';
-- past the reapers' threshold, a finish by ID alone is still refused: only a reaper's own move is allowed
set local role service_role;
do $$ declare a uuid := '7e000000-0000-4000-8000-0000000006ca'; begin
  assert pg_temp.zt4_refused(format('select public.zella_complete_followup_task(%L, %L)', a, 'sms_sent'), 'CLAIM_TOKEN_REQUIRED%'), 'old complete after 30 minutes';
  assert pg_temp.zt4_refused(format('select public.zella_skip_followup_task(%L, %L)', a, 'x'), 'CLAIM_TOKEN_REQUIRED%'), 'old skip after 30 minutes';
  assert pg_temp.zt4_task(a) = 'in_progress/hash', 'still claimed: ' || pg_temp.zt4_task(a);
end $$;
reset role;
select public.zella_recover_orphaned_work();
do $$ declare a zt4_env; begin
  select * into a from zt4_env where biz = 'a';
  assert pg_temp.zt4_task(a.task_id) in ('pending/nohash', 'failed/nohash'), 'reaper took the expired claim over: ' || pg_temp.zt4_task(a.task_id);
  assert public.zella_complete_followup_task(a.task_id, a.business_id, a.token, 'sms_sent') = 'CLAIM_LOST', 'late worker after takeover';
end $$;
-- cancellation always wins: C's claimed text is cancelled (an opt-out or booking change path), C's worker gets CLAIM_LOST
update public.followup_tasks set status = 'cancelled', outcome = 'do_not_contact' where id = '7e000000-0000-4000-8000-0000000006cc';
do $$ declare c zt4_env; begin
  select * into c from zt4_env where biz = 'c';
  assert pg_temp.zt4_task(c.task_id) = 'cancelled/nohash', 'cancelled, hash cleared';
  assert public.zella_skip_followup_task(c.task_id, c.business_id, c.token, 'x') = 'CLAIM_LOST', 'C''s worker after the cancel';
end $$;
-- erasure (DSR) while a text task is claimed: A's owner erases A's customer
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts)
values ('7e000000-0000-4000-8000-0000000006da', '7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'reply_help', 'sms', now() - interval '1 minute', 2);
set local role service_role;
do $$ declare j jsonb; begin
  j := public.zella_claim_followup_texts_enveloped(20, null);
  assert jsonb_array_length(j) = 1, 'the erasure case is claimed';
end $$;
reset role;
insert into public.sensitive_approvals (business_id, action, entity_id, status, decided_by, decided_at)
values ('7e000000-0000-4000-8000-00000000000a', 'erase_customer', '7e000000-0000-4000-8000-0000000000ca', 'approved', '7e000000-0000-4000-8000-0000000000a2', now());
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');
-- The erasure cancels the customer's pending and in_progress tasks first. On production's structure it then stops at a
-- separate, pre-existing defect (it sets customers.qualification to null, a NOT NULL column; reported, not in scope).
-- What this test proves: the envelope guard never refuses the erasure's task step.
do $$ begin
  perform public.zella_erase_customer('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca');
exception when others then
  if sqlerrm like 'CLAIM_TOKEN_REQUIRED%' then raise exception 'erasure was refused by the envelope guard'; end if;
  if sqlerrm not like '%"qualification"%' then raise; end if;
end $$;
reset role;
-- the erasure's task step, exactly as zella_erase_customer runs it, on the claimed text
update public.followup_tasks set status = 'cancelled', updated_at = now()
 where customer_id = '7e000000-0000-4000-8000-0000000000ca' and business_id = '7e000000-0000-4000-8000-00000000000a' and status in ('pending','in_progress');
do $$ begin
  assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006da') = 'cancelled/nohash', 'erasure cancels the claimed text: ' || pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006da');
end $$;
-- deleting a claimed row (business purge, erasure) is never blocked
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts, status, claim_token_hash, claim_expires_at)
values ('7e000000-0000-4000-8000-0000000006db', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000cb', 'reply_help', 'sms', now(), 2, 'in_progress', repeat('c', 64), now() + interval '10 minutes');
delete from public.followup_tasks where id = '7e000000-0000-4000-8000-0000000006db';
do $$ begin assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006db') is null, 'claimed row deleted'; end $$;

-- the engine health check (the other 30 minute reaper) takes an expired claim over too
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts, status, attempts, claimed_at, claim_token_hash, claim_expires_at)
values ('7e000000-0000-4000-8000-0000000006dc', '7e000000-0000-4000-8000-00000000000c', '7e000000-0000-4000-8000-0000000000cc', 'reply_help', 'sms', now(), 2,
        'in_progress', 1, now() - interval '31 minutes', repeat('d', 64), now() - interval '16 minutes');
select public.zella_check_engine_health();
do $$ begin
  assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006dc') = 'pending/nohash', 'engine health took the expired claim over: ' || pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006dc');
end $$;
-- and its "attempts used up" move: failed, never a token-less done
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts, status, attempts, claimed_at, claim_token_hash, claim_expires_at)
values ('7e000000-0000-4000-8000-0000000006dd', '7e000000-0000-4000-8000-00000000000c', '7e000000-0000-4000-8000-0000000000cc', 'reply_help', 'sms', now(), 2,
        'in_progress', 2, now() - interval '31 minutes', repeat('e', 64), now() - interval '16 minutes');
select public.zella_check_engine_health();
do $$ begin
  assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006dd') = 'failed/nohash', 'engine health ended the used-up claim: ' || pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006dd');
end $$;
-- the other workers on the same table are not affected: an email task and a call task claimed the old way
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts, status, attempts, claimed_at) values
 ('7e000000-0000-4000-8000-0000000006eb', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000cb', 'feedback_request', 'email', now(), 2, 'in_progress', 1, now()),
 ('7e000000-0000-4000-8000-0000000006fb', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000cb', 'no_show_follow_up', 'call', now(), 1, 'in_progress', 1, now() - interval '1 hour');
set local role service_role;
do $$ begin
  assert public.zella_complete_followup_task('7e000000-0000-4000-8000-0000000006eb', 'email_sent') = 'done', 'old completion still finishes an email task';
  perform public.zella_sweep_stuck_calls();
  assert pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006fb') = 'failed/nohash', 'the call reaper still finishes a call task: ' || pg_temp.zt4_task('7e000000-0000-4000-8000-0000000006fb');
end $$;
reset role;
-- signed in people and anon can run none of it
do $$ declare r text; s text; begin
  foreach r in array array['anon', 'authenticated'] loop
    foreach s in array array['public.zella_claim_followup_texts_enveloped(integer,text[])', 'public.zella_complete_followup_task(uuid,uuid,text,text,text,integer)',
                             'public.zella_skip_followup_task(uuid,uuid,text,text)', 'public.zella_claim_followup_texts(integer,text[])', 'public.zella_followup_envelope_guard()'] loop
      assert not has_function_privilege(r, s, 'execute'), r || ' can run ' || s;
    end loop;
  end loop;
end $$;
select 'PASS F-06 work envelope, follow-up texts: A''s envelope never finishes B''s text; stale, replayed and replaced claims change nothing; a late answer is recorded; no token is refused on a claimed text; staff, reapers, cancellation, erasure, deletion, emails and calls keep working';
