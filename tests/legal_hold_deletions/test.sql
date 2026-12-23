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
  assert not has_function_privilege('authenticated', 'public.zella_provider_deletion_dispatch(uuid,bigint)', 'execute')
     and not has_function_privilege('anon', 'public.zella_provider_deletion_dispatch(uuid,bigint)', 'execute'), 'dispatch is callable by people';
  select id into st from public.provider_deletions where external_id = 'zt-b1';
  assert public.zella_provider_deletion_dispatch(st::uuid, (select claim_seq from public.provider_deletions where id = st::uuid)) = 'go', 'B''s claimed row was not let go';
  assert (select dispatched_at is not null from public.provider_deletions where external_id = 'zt-b1'), 'the dispatch was not stamped';
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000a7', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000a7')) = 'not_sending', 'a cancelled row was let go';
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-0000000000a8', 'vapi', 'call', 'zt-a8', 'd2000000-0000-0000-0000-00000000000a', 'retention', 'sending', 1);
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000a8', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000a8')) = 'cancelled', 'a row of a business on hold was let go';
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

-- review 6201847052 on #232: attempts count only requests the worker let go; a retry's stamp is its own; a hold is remembered on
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
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000e1', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1')) = 'go', 'e1 not let go';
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
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000e1', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000e1')) = 'not_sending', 'a cancelled retry was let go after the release';

  -- 3. a reclaim after a lost answer, then a hold: cancelled and alerted as may have been sent (the earlier request is
  --    still out); its late answer is recorded truthfully: done stays done, failed stays cancelled
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-0000000000f1', 'vapi', 'call', 'zt-f1', 'd2000000-0000-0000-0000-00000000000f', 'retention', 'sending', 1),
    ('d3000000-0000-0000-0000-0000000000f2', 'vapi', 'call', 'zt-f2', 'd2000000-0000-0000-0000-00000000000f', 'retention', 'sending', 1);
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000f1', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000f1')) || public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-0000000000f2', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-0000000000f2')) = 'gogo', 'f not let go';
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
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000101', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000101')), public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000102', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000102'));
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
select 'PASS attempts count only requests the worker let go; a retry never let go is cancelled by a hold, not alerted, refused after the release; a reclaim after a lost answer is cancelled and alerted, its late answer recorded truthfully; a row left in flight is remembered as held after the release';


-- reviews on #232 (comments 4810197774, 4810199561): a deletion that reaches the cap becomes a visible dead letter a
-- person can retry (ARC-4, AUT-4, AUT-5); a row a hold left in flight is never let go again by the worker, only by a
-- person, while its late answer is still recorded
insert into public.businesses (id, name) values
  ('d2000000-0000-0000-0000-000000000011', 'Dead letter K'), ('d2000000-0000-0000-0000-000000000012', 'On hold L'),
  ('d2000000-0000-0000-0000-000000000013', 'Released M');
do $$
declare v jsonb; st text; h uuid;
begin
  -- 5. the tenth failed request: dead letter with its reason and an actionable alert; never claimed again by itself;
  --    only a Zella Voice owner retries it (owner decision D-118: the owner or the partner, D-80; audited); an admin with
  --    security.manage or a read-only admin can't
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts, next_attempt_at) values
    ('d3000000-0000-0000-0000-000000000111', 'vapi', 'call', 'zt-k1', 'd2000000-0000-0000-0000-000000000011', 'retention', 'failed', 9, now() - interval '1 minute'),
    -- (b) an old counter ran up attempts with no request (the worker-first window): the first real failure is a dead letter
    ('d3000000-0000-0000-0000-000000000112', 'vapi', 'call', 'zt-k2', 'd2000000-0000-0000-0000-000000000011', 'retention', 'sending', 12, now() - interval '11 minutes');
  perform public.zella_provider_deletions_claim(100);
  assert (select string_agg(external_id || '=' || attempts, ',' order by external_id) from public.provider_deletions
           where business_id = 'd2000000-0000-0000-0000-000000000011') = 'zt-k1=10,zt-k2=12', 'K claims';
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000111', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000111')) || public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000112', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000112')) = 'gogo', 'K not let go';
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000111', 'failed', 'vapi 503'),
          public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000112', 'failed', 'vapi 500');
  select string_agg(external_id || '=' || status || '/' || last_error, ',' order by external_id) into st from public.provider_deletions
   where business_id = 'd2000000-0000-0000-0000-000000000011';
  assert st = 'zt-k1=dead_letter/attempts_exhausted: vapi 503,zt-k2=dead_letter/attempts_exhausted: vapi 500', 'dead letters: ' || coalesce(st, 'none');
  assert (select count(*) from public.platform_alerts where kind = 'provider_deletion_failed'
            and dedupe_key in ('d3000000-0000-0000-0000-000000000111', 'd3000000-0000-0000-0000-000000000112')
            and detail like 'Stopped after 10 attempts%' and detail like '%zella_provider_deletion_retry%') = 2, 'no actionable alert for the dead letters';
  update public.provider_deletions set next_attempt_at = now() - interval '1 hour' where business_id = 'd2000000-0000-0000-0000-000000000011';
  assert not exists (select 1 from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' like 'zt-k%'), 'a dead letter was claimed';
  begin
    perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000002', 'd3000000-0000-0000-0000-000000000111', 'Checked at Vapi');
    raise exception 'a read only admin retried a dead letter';
  exception when raise_exception then if sqlerrm <> 'OWNER_REQUIRED' then raise; end if;
  end;
  begin
    perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000111', 'Checked at Vapi');
    raise exception 'an admin with security.manage who is not an owner retried a dead letter';
  exception when raise_exception then if sqlerrm <> 'OWNER_REQUIRED' then raise; end if;
  end;
  assert public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000111', 'Checked at Vapi') = 'queued', 'retry';
  select status || '/' || attempts || '/' || (dispatched_attempt is null) into st from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000111';
  assert st = 'queued/0/true', 'after the retry: ' || st;
  assert exists (select 1 from public.audit_logs where action = 'provider_deletion.retried' and entity_id = 'd3000000-0000-0000-0000-000000000111'
                  and new_data ->> 'reason' = 'Checked at Vapi'), 'the retry is not audited';
  assert exists (select 1 from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' = 'zt-k1'), 'the retried row is not claimed';
  begin
    perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000111', 'Again');
    raise exception 'a row in sending was retried';
  exception when raise_exception then if sqlerrm <> 'NOT_RETRYABLE' then raise; end if;
  end;

  -- 6. a hold cancels a dead letter; one the hold doesn't see (written meanwhile) can't be retried while on hold; a held
  --    row's tenth failure is cancelled, never a dead letter
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-000000000121', 'vapi', 'call', 'zt-l1', 'd2000000-0000-0000-0000-000000000012', 'retention', 'dead_letter', 10),
    ('d3000000-0000-0000-0000-000000000122', 'vapi', 'call', 'zt-l2', 'd2000000-0000-0000-0000-000000000012', 'retention', 'sending', 10);
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000122', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000122'));
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000012', 'Counsel asked');
  assert (select status from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000121') = 'cancelled', 'a hold left a dead letter';
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000122', 'failed', 'vapi 503');
  assert (select status from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000122') = 'cancelled', 'a held row became a dead letter';
  update public.provider_deletions set status = 'dead_letter' where id = 'd3000000-0000-0000-0000-000000000121';
  begin
    perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000121', 'Checked at Vapi');
    raise exception 'a dead letter was retried while the business is on hold';
  exception when raise_exception then if sqlerrm <> 'LEGAL_HOLD' then raise; end if;
  end;

  -- 7. after the release, a row the hold left in flight with no answer yet: never claimed again, the dispatch step
  --    refuses it ('held'); its late answer is still recorded; only a person puts it back (retry, audited)
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
    ('d3000000-0000-0000-0000-000000000131', 'vapi', 'call', 'zt-m1', 'd2000000-0000-0000-0000-000000000013', 'retention', 'sending', 1),
    ('d3000000-0000-0000-0000-000000000132', 'vapi', 'call', 'zt-m2', 'd2000000-0000-0000-0000-000000000013', 'retention', 'sending', 1);
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000131', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000131')), public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000132', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000132'));
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000013', 'Counsel asked');
  perform public.zella_legal_hold_release('d1000000-0000-0000-0000-000000000003', (v ->> 'id')::uuid, 'Counsel released it');
  update public.provider_deletions set next_attempt_at = now() - interval '11 minutes' where business_id = 'd2000000-0000-0000-0000-000000000013';
  assert not exists (select 1 from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' like 'zt-m%'), 'a held row was claimed again';
  assert public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000131', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000131')) = 'held', 'a held row was let go again';
  assert (select status = 'sending' and held_at is not null from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000131'), 'the refused dispatch changed the row';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000131', 'done', null) = 'done', 'the late done was not recorded';
  assert public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000003', 'd3000000-0000-0000-0000-000000000132', 'Asked counsel; send it again') = 'queued', 'an owner retry of a held row';
  assert (select status = 'queued' and held_at is null and attempts = 0 from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000132'), 'the held row after the retry';
end $$;
-- 8. the D-80 rule, where it exists (sql/zella_platform_approvers.sql: the owner or the partner): the partner retries;
--    an admin who is neither still can't. Before that file a stand in for the rule is made, rolled back with the rest.
insert into auth.users (id, email, invited_at) values ('d1000000-0000-0000-0000-000000000004', 'partner@example.com', now());
insert into public.platform_admins (user_id, role) values ('d1000000-0000-0000-0000-000000000004', 'security_admin');
select to_regprocedure('public.zella_platform_is_approver(uuid)') is not null as has_rule \gset
\if :has_rule
-- production now has the real rule: the owner names the partner
select 1 as named from public.zella_platform_partner_set('d1000000-0000-0000-0000-000000000003', 'd1000000-0000-0000-0000-000000000004', 'Business partner') r where (r ->> 'changed')::boolean \gset
\else
create function public.zella_platform_is_approver(p_user uuid) returns boolean language sql stable as $$
  select p_user in ('d1000000-0000-0000-0000-000000000003', 'd1000000-0000-0000-0000-000000000004') $$;
\endif
do $$
begin
  update public.provider_deletions set status = 'dead_letter' where id = 'd3000000-0000-0000-0000-000000000112';
  begin
    perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000001', 'd3000000-0000-0000-0000-000000000112', 'Checked at Vapi');
    raise exception 'an admin who is not an owner retried under the D-80 rule';
  exception when raise_exception then if sqlerrm <> 'OWNER_REQUIRED' then raise; end if;
  end;
  assert public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000004', 'd3000000-0000-0000-0000-000000000112', 'Checked at Vapi') = 'queued', 'the partner could not retry';
  assert (select user_id = 'd1000000-0000-0000-0000-000000000004' from public.audit_logs where action = 'provider_deletion.retried'
           and entity_id = 'd3000000-0000-0000-0000-000000000112'), 'the partner retry is not audited with the partner';
end $$;
select 'PASS the tenth failed request is a dead letter with an actionable alert, retried only by a Zella Voice owner, the owner or the partner (D-118, audited), never while on hold; a hold cancels a dead letter and a held row never becomes one; after the release a held row is never let go again by the worker, its late answer still recorded, and only a person retries it';


-- reviews on #232 (comments 4810239565, 4810240787): each claim has its own number (claim), passed back with the
-- result: a late answer from an earlier claim is recorded as that claim, never counted against the current one
insert into public.businesses (id, name) values ('d2000000-0000-0000-0000-000000000014', 'Late answers N'), ('d2000000-0000-0000-0000-000000000015', 'Cap P');
do $$
declare v jsonb; c1 bigint; c2 bigint; st text;
begin
  -- 9a. a held row an owner retried before its first request answered: the late done is recorded (Vapi no longer has
  --     it), a late failed is stale (the queued row is untouched, no attempt counted)
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts, next_attempt_at) values
    ('d3000000-0000-0000-0000-000000000141', 'vapi', 'call', 'zt-n1', 'd2000000-0000-0000-0000-000000000014', 'retention', 'queued', 0, now() - interval '1 minute'),
    ('d3000000-0000-0000-0000-000000000142', 'vapi', 'call', 'zt-n2', 'd2000000-0000-0000-0000-000000000014', 'retention', 'queued', 0, now() - interval '1 minute'),
    ('d3000000-0000-0000-0000-000000000143', 'vapi', 'call', 'zt-n3', 'd2000000-0000-0000-0000-000000000014', 'retention', 'queued', 0, now() - interval '1 minute');
  v := public.zella_provider_deletions_claim(100);
  select (x ->> 'claim')::bigint into c1 from jsonb_array_elements(v) x where x ->> 'external_id' = 'zt-n1';
  assert c1 is not null, 'the claim does not hand out its number';
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000141', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000141')), public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000142', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000142')),
          public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000143', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000143'));
  v := public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-000000000014', 'Counsel asked');
  perform public.zella_legal_hold_release('d1000000-0000-0000-0000-000000000003', (v ->> 'id')::uuid, 'Counsel released it');
  perform public.zella_provider_deletion_retry('d1000000-0000-0000-0000-000000000003', x, 'Asked counsel; send it again')
     from unnest(array['d3000000-0000-0000-0000-000000000141', 'd3000000-0000-0000-0000-000000000142', 'd3000000-0000-0000-0000-000000000143']::uuid[]) x;
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000141', 'done', null, c1) = 'done', 'the late done before the new claim';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000142', 'failed', 'vapi 503', c1) = 'stale', 'the late failed before the new claim';
  select string_agg(external_id || '=' || status || '/' || attempts, ',' order by external_id) into st
    from public.provider_deletions where external_id in ('zt-n1', 'zt-n2');
  assert st = 'zt-n1=done/0,zt-n2=queued/0', 'late answers before the new claim: ' || st;

  -- 9b. after the new claim: a late failed from the earlier claim is stale (the current attempt keeps its count and
  --     stays in flight); a late done is recorded; the current claim's own answer then finds it done
  update public.provider_deletions set next_attempt_at = now() - interval '1 minute' where external_id = 'zt-n3';
  v := public.zella_provider_deletions_claim(100);
  select (x ->> 'claim')::bigint into c2 from jsonb_array_elements(v) x where x ->> 'external_id' = 'zt-n3';
  assert c2 > c1, 'the new claim has a new number';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000143', 'failed', 'vapi 503', c1) = 'stale', 'the late failed after the new claim';
  assert (select status || '/' || attempts from public.provider_deletions where external_id = 'zt-n3') = 'sending/1', 'the late failed counted against the new attempt';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000143', 'done', null, c1) = 'done', 'the late done after the new claim';
  assert public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000143', 'failed', 'vapi 503', c2) = 'not_sending', 'the current answer after done';
  assert (select status from public.provider_deletions where external_id = 'zt-n3') = 'done', 'zt-n3';

  -- 9c. a lost "go" at the cap: let go at attempt 10, its answer lost, claimed again (attempt 11, it may have been
  --     sent), then a failed answer: a dead letter, never stranded
  insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts, next_attempt_at) values
    ('d3000000-0000-0000-0000-000000000151', 'vapi', 'call', 'zt-p1', 'd2000000-0000-0000-0000-000000000015', 'retention', 'failed', 9, now() - interval '1 minute');
  perform public.zella_provider_deletions_claim(100);
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000151', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000151'));
  update public.provider_deletions set next_attempt_at = now() - interval '11 minutes' where external_id = 'zt-p1';
  v := public.zella_provider_deletions_claim(100);
  select (x ->> 'claim')::bigint into c2 from jsonb_array_elements(v) x where x ->> 'external_id' = 'zt-p1';
  assert (select attempts from public.provider_deletions where external_id = 'zt-p1') = 11, 'a reclaim after a lost go is attempt 11';
  perform public.zella_provider_deletion_dispatch('d3000000-0000-0000-0000-000000000151', (select claim_seq from public.provider_deletions where id = 'd3000000-0000-0000-0000-000000000151'));
  perform public.zella_provider_deletion_result('d3000000-0000-0000-0000-000000000151', 'failed', 'vapi 503', c2);
  assert (select status from public.provider_deletions where external_id = 'zt-p1') = 'dead_letter', 'a lost go at the cap was not a dead letter';
end $$;
select 'PASS each claim has its own number: a late answer from an earlier claim (before or after the new claim) is recorded as that claim, a late failed is stale and never counted against the current attempt; a lost go at the cap ends as a dead letter';

rollback;
