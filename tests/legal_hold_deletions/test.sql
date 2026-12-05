-- sql/zella_legal_hold_deletions.sql: the legal hold wins over deleting call copies at Vapi. Test rows only; everything
-- is rolled back. Two businesses (TEN-7): a hold on A never touches B.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, invited_at) values
  ('d1000000-0000-0000-0000-000000000001', 'sec@example.com', now()),
  ('d1000000-0000-0000-0000-000000000002', 'readonly@example.com', now()),
  ('d1000000-0000-0000-0000-000000000003', 'owner@example.com', now());
insert into public.platform_admins (user_id, role) values
  ('d1000000-0000-0000-0000-000000000001', 'security_admin'), ('d1000000-0000-0000-0000-000000000002', 'read_only_admin'),
  ('d1000000-0000-0000-0000-000000000003', 'zella_owner');
-- the schema copy has no role permission rows: the security admin gets security.manage, the read only admin only security.view
insert into public.platform_role_permissions (role, permission) values ('security_admin', 'security.manage'), ('read_only_admin', 'security.view')
  on conflict do nothing;
insert into public.businesses (id, name) values
  ('d2000000-0000-0000-0000-00000000000a', 'Hold A'), ('d2000000-0000-0000-0000-00000000000b', 'No hold B'),
  ('d2000000-0000-0000-0000-00000000000c', 'Hold C, nothing sent');
insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
  ('d3000000-0000-0000-0000-0000000000a1', 'vapi', 'call', 'zt-a1', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'queued', 0),
  ('d3000000-0000-0000-0000-0000000000a2', 'vapi', 'call', 'zt-a2', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'failed', 2),
  ('d3000000-0000-0000-0000-0000000000a3', 'vapi', 'call', 'zt-a3', 'd2000000-0000-0000-0000-00000000000a', 'customer_erasure', 'sending', 1),
  ('d3000000-0000-0000-0000-0000000000a4', 'vapi', 'call', 'zt-a4', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'done', 1),
  ('d3000000-0000-0000-0000-0000000000a5', 'vapi', 'call', 'zt-a5', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'sending', 1),
  ('d3000000-0000-0000-0000-0000000000b1', 'vapi', 'call', 'zt-b1', 'd2000000-0000-0000-0000-00000000000b', 'retention', 'queued', 0),
  ('d3000000-0000-0000-0000-0000000000b2', 'vapi', 'call', 'zt-b2', 'd2000000-0000-0000-0000-00000000000b', 'retention', 'sending', 1);
-- a5: a deletion whose answer from Vapi was lost long ago (sending, stale): it must never stop the hold
update public.provider_deletions set next_attempt_at = now() - interval '2 days' where id = 'd3000000-0000-0000-0000-0000000000a5';
-- a3, a5 and b2 were let go by the worker's dispatch step (stamped: they may have been sent); a7 was claimed by the
-- worker but never let go (no stamp; review on #232: a claimed row is not a sent row)
update public.provider_deletions set dispatched_at = now() - interval '1 minute', dispatched_attempt = attempts
 where id in ('d3000000-0000-0000-0000-0000000000a3', 'd3000000-0000-0000-0000-0000000000a5', 'd3000000-0000-0000-0000-0000000000b2');
insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
  ('d3000000-0000-0000-0000-0000000000a7', 'vapi', 'call', 'zt-a7', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'sending', 1);
-- a9: let go earlier, its answer came back failed (stamped and failed): a hold cancels it, it is never retried
insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts, dispatched_at) values
  ('d3000000-0000-0000-0000-0000000000a9', 'vapi', 'call', 'zt-a9', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'failed', 1, now() - interval '1 hour');
insert into public.platform_settings (key, value) values ('vapi_deletion_live', 'true'::jsonb)
  on conflict (key) do update set value = excluded.value;

do $$
declare r text; v jsonb; st text; v_hold uuid;
begin
  -- wrong role: security.view alone can't place a hold, and nothing changes for B
  begin
    perform public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000002', 'd2000000-0000-0000-0000-00000000000b', 'Counsel asked');
    raise exception 'a read only admin placed a hold';
  exception when raise_exception then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;

  -- the hold on A is placed although deletions are in flight, one of them unclear
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-00000000000a', 'Counsel asked to keep everything');
  v_hold := (v ->> 'id')::uuid;
  assert v_hold is not null, 'the hold was not placed';
  select string_agg(external_id || '=' || status, ',' order by external_id) into r from public.provider_deletions where external_id like 'zt-a%';
  assert r = 'zt-a1=cancelled,zt-a2=cancelled,zt-a3=sending,zt-a4=done,zt-a5=sending,zt-a7=cancelled,zt-a9=cancelled', 'A after the hold: ' || r;
  assert (select bool_and(last_error = 'legal_hold' and done_at is not null) from public.provider_deletions where external_id in ('zt-a1', 'zt-a2', 'zt-a7', 'zt-a9')), 'cancelled rows say why';
  select string_agg(external_id || '=' || status, ',' order by external_id) into r from public.provider_deletions where external_id like 'zt-b%';
  assert r = 'zt-b1=queued,zt-b2=sending', 'B was touched: ' || r;
  -- one urgent alert for A naming the count, none for B
  assert (select count(*) from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = 'd2000000-0000-0000-0000-00000000000a'
            and severity = 'urgent' and (meta ->> 'may_have_been_sent')::int = 2
            and title = 'A call deletion may have been sent when a legal hold was placed'
            and detail like '2 call deletion(s) at Vapi may have been sent%' and detail not like '%already sent%') = 1,
    'no alert, or an alert that claims more than we know, for the deletions that may have gone out (NN-11)';
  assert not exists (select 1 from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id <> 'd2000000-0000-0000-0000-00000000000a'), 'alert for another business';
  assert (select new_data -> 'deletions_cancelled' = '4'::jsonb and new_data -> 'deletions_may_have_been_sent' = '2'::jsonb and not new_data ? 'deletions_already_sent' from public.audit_logs
            where action = 'business.legal_hold_placed' and business_id = 'd2000000-0000-0000-0000-00000000000a'), 'the audit has the counts';

  -- the worker only gets B's queued row; nothing of A, also not the stale sending one
  v := public.zella_provider_deletions_claim(100);
  select string_agg(x ->> 'external_id', ',' order by x ->> 'external_id') into r from jsonb_array_elements(v) x where x ->> 'external_id' like 'zt-%';
  assert r = 'zt-b1', 'claimed: ' || coalesce(r, 'nothing');

  -- the worker asks right before each request (zella_provider_deletion_dispatch, server only): B's claimed row may go
  -- and is stamped; A's cancelled row may not; a row of A claimed before the hold and never let go is cancelled
  -- by the dispatch step itself and never goes out
  assert not has_function_privilege('authenticated', 'public.zella_provider_deletion_dispatch(uuid)', 'execute')
     and not has_function_privilege('anon', 'public.zella_provider_deletion_dispatch(uuid)', 'execute'), 'dispatch is callable by people';
  select id into st from public.provider_deletions where external_id = 'zt-b1';
  assert public.zella_provider_deletion_dispatch(st::uuid) = 'go', 'B''s claimed row was not let go';
  assert (select dispatched_at is not null from public.provider_deletions where external_id = 'zt-b1'), 'the dispatch was not stamped';
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000a7') = 'not_sending', 'a cancelled row was let go';
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-0000000000a8', 'vapi', 'call', 'zt-a8', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'sending', 1);
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000a8') = 'cancelled', 'a row of a business on hold was let go';
  select status || '/' || last_error into st from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000a8';
  assert st = 'cancelled/legal_hold', 'the refused dispatch: ' || st;

  -- results of deletions that may have been sent are recorded: done stays done, failed becomes cancelled (never retried)
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-0000000000a3', 'done', null) = 'done', 'result not recorded';
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-0000000000a5', 'failed', 'vapi 503');
  select status || '/' || last_error into st from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000a5';
  assert st = 'cancelled/legal_hold: vapi 503', 'a failed result during the hold: ' || st;
  assert (select status from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000a3') = 'done', 'done not kept';

  -- queued during the hold: cancelled for A, queued for B
  perform public.zella_queue_provider_deletion('d2000000-0000-0000-0000-00000000000a', 'zt-a6', 'retention');
  perform public.zella_queue_provider_deletion('d2000000-0000-0000-0000-00000000000b', 'zt-b3', 'retention');
  assert (select status from public.provider_deletions where external_id = 'zt-a6') = 'cancelled', 'queued during the hold was not cancelled';
  assert (select status from public.provider_deletions where external_id = 'zt-b3') = 'queued', 'B''s new deletion was cancelled';

  -- after the release, cancelled deletions stay cancelled and are never sent
  perform public.zella_legal_hold_release('d1000000-0000-0000-0000-000000000003', v_hold, 'Counsel released it');
  update public.provider_deletions set next_attempt_at = now() - interval '1 hour' where external_id like 'zt-%';
  v := public.zella_provider_deletions_claim(100);
  assert not exists (select 1 from jsonb_array_elements(v) x where x ->> 'external_id' in ('zt-a1', 'zt-a2', 'zt-a5', 'zt-a6', 'zt-a7', 'zt-a8', 'zt-a9')), 'a cancelled deletion was sent after the release';
  assert (select count(*) from public.provider_deletions where external_id like 'zt-a%' and status = 'cancelled') = 7, 'cancelled rows changed after the release';

  -- a hold on a business with nothing sent raises no alert
  perform public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-00000000000c', 'Counsel asked');
  assert not exists (select 1 from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = 'd2000000-0000-0000-0000-00000000000c'), 'alert with nothing sent';
end $$;
select 'PASS legal hold wins: queued, failed and sending never let go on their current attempt cancelled at once, ones let go alerted as may have been sent and recorded, the dispatch step refuses a business on hold, never blocks the hold, other business untouched, roles, release keeps them cancelled';

-- review 6201847052 on #232: attempts count only requests to Vapi; a retry's stamp is its own; a hold is remembered on
-- a row it left in flight, also after the release; a late answer from an earlier request is recorded truthfully
insert into public.businesses (id, name) values
  ('d2000000-0000-0000-0000-00000000000e', 'Attempts E'), ('d2000000-0000-0000-0000-00000000000f', 'Reclaim F'),
  ('d2000000-0000-0000-0000-000000000010', 'Released G');
do $$
declare v jsonb; h uuid; i int; st text;
begin
  -- 1. a claim that ends before any request to Vapi (the dispatch step down) uses no attempt, however often
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts, next_attempt_at) values
    ('d3000000-0000-0000-0000-0000000000e1', 'vapi', 'call', 'zt-e1', 'd2000000-0000-0000-0000-00000000000e', 'retention', 'queued', 0, now() - interval '1 minute');
  for i in 1..12 loop
    perform public.zella_provider_deletions_claim(100);
    update public.provider_deletions set next_attempt_at = now() - interval '11 minutes' where id = 'd3000000-0000-0000-0000-0000000000e1';
  end loop;
  select status || '/' || attempts into st from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1';
  assert st = 'sending/1', 'claims that never reached Vapi used up attempts: ' || st;
  -- its own request counts: let go, answered failed (nothing outstanding then), the next claim is attempt 2
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000e1') = 'go', 'e1 not let go';
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-0000000000e1', 'failed', 'vapi 503');
  assert (select status = 'failed' and dispatched_attempt is null from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1'),
    'a recorded failed answer leaves an outstanding request';
  update public.provider_deletions set next_attempt_at = now() - interval '1 minute' where id = 'd3000000-0000-0000-0000-0000000000e1';
  perform public.zella_provider_deletions_claim(100);
  assert (select attempts from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1') = 2, 'the retry is attempt 2';

  -- 2. that retry, claimed but never let go, then a hold: cancelled, not alerted (its last answer was recorded); the
  --    worker reaching its dispatch step only after the release is refused
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-00000000000e', 'Counsel asked');
  h := (v ->> 'id')::uuid;
  assert (select status from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1') = 'cancelled', 'a retry never let go was not cancelled';
  assert (select new_data ->> 'deletions_cancelled' = '1' and new_data ->> 'deletions_may_have_been_sent' = '0' from public.audit_logs
           where action = 'business.legal_hold_placed' and business_id = 'd2000000-0000-0000-0000-00000000000e'), 'E counts';
  assert not exists (select 1 from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = 'd2000000-0000-0000-0000-00000000000e'), 'E alerted';
  perform public.zella_legal_hold_release('d1000000-0000-0000-0000-000000000003', h, 'Counsel released it');
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000e1') = 'not_sending', 'a cancelled retry was let go after the release';

  -- 3. a reclaim after a lost answer, then a hold: cancelled and alerted as may have been sent (the earlier request is
  --    still out); its late answer is recorded truthfully: done stays done, failed stays cancelled
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-0000000000f1', 'vapi', 'call', 'zt-f1', 'd2000000-0000-0000-0000-00000000000f', 'retention', 'sending', 1),
    ('d3000000-0000-0000-0000-0000000000f2', 'vapi', 'call', 'zt-f2', 'd2000000-0000-0000-0000-00000000000f', 'retention', 'sending', 1);
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000f1') || public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000f2') = 'gogo', 'f not let go';
  update public.provider_deletions set next_attempt_at = now() - interval '11 minutes' where business_id = 'd2000000-0000-0000-0000-00000000000f';
  perform public.zella_provider_deletions_claim(100);
  select string_agg(external_id || '=' || attempts || '/' || dispatched_attempt, ',' order by external_id) into st
    from public.provider_deletions where business_id = 'd2000000-0000-0000-0000-00000000000f';
  assert st = 'zt-f1=2/1,zt-f2=2/1', 'reclaim after a lost answer: ' || st;
  perform public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-00000000000f', 'Counsel asked');
  assert (select count(*) from public.provider_deletions where business_id = 'd2000000-0000-0000-0000-00000000000f' and status = 'cancelled') = 2, 'F reclaims not cancelled';
  assert (select new_data ->> 'deletions_may_have_been_sent' = '2' from public.audit_logs
           where action = 'business.legal_hold_placed' and business_id = 'd2000000-0000-0000-0000-00000000000f'), 'F not counted as may have been sent';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-0000000000f1', 'done', null) = 'done', 'the late done was refused';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-0000000000f2', 'failed', 'vapi 503') = 'cancelled', 'the late failed answer';
  select string_agg(external_id || '=' || status, ',' order by external_id) into st from public.provider_deletions where business_id = 'd2000000-0000-0000-0000-00000000000f';
  assert st = 'zt-f1=done,zt-f2=cancelled', 'F after the late answers: ' || st;

  -- 4. a row let go before a hold stays in flight and is remembered as held: its answer after the release is recorded
  --    (done), but a failed one is cancelled and never retried without a person
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-000000000101', 'vapi', 'call', 'zt-g1', 'd2000000-0000-0000-0000-000000000010', 'retention', 'sending', 1),
    ('d3000000-0000-0000-0000-000000000102', 'vapi', 'call', 'zt-g2', 'd2000000-0000-0000-0000-000000000010', 'retention', 'sending', 1);
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000101'), public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000102');
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000010', 'Counsel asked');
  assert (select bool_and(status = 'sending' and held_at is not null) from public.provider_deletions where business_id = 'd2000000-0000-0000-0000-000000000010'), 'G not left in flight and marked held';
  perform public.zella_legal_hold_release('d1000000-0000-0000-0000-000000000003', (v ->> 'id')::uuid, 'Counsel released it');
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000101', 'done', null) = 'done', 'g1 done after the release';
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000102', 'failed', 'vapi 503');
  select status || '/' || last_error into st from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000102';
  assert st = 'cancelled/legal_hold: vapi 503', 'a failed answer after the release would be retried: ' || st;
  update public.provider_deletions set next_attempt_at = now() - interval '1 hour' where business_id = 'd2000000-0000-0000-0000-000000000010';
  assert not exists (select 1 from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' like 'zt-g%'), 'g claimed again';
end $$;
select 'PASS attempts count only requests to Vapi; a retry never let go is cancelled by a hold, not alerted, refused after the release; a reclaim after a lost answer is cancelled and alerted, its late answer recorded truthfully; a row left in flight is remembered as held after the release';

rollback;
