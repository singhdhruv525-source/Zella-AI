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
  assert r = 'zt-a1=cancelled,zt-a2=cancelled,zt-a3=sending,zt-a4=done,zt-a5=sending', 'A after the hold: ' || r;
  assert (select bool_and(last_error = 'legal_hold' and done_at is not null) from public.provider_deletions where external_id in ('zt-a1', 'zt-a2')), 'cancelled rows say why';
  select string_agg(external_id || '=' || status, ',' order by external_id) into r from public.provider_deletions where external_id like 'zt-b%';
  assert r = 'zt-b1=queued,zt-b2=sending', 'B was touched: ' || r;
  -- one urgent alert for A naming the count, none for B
  assert (select count(*) from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = 'd2000000-0000-0000-0000-00000000000a'
            and severity = 'urgent' and (meta ->> 'sent')::int = 2) = 1, 'no alert for the deletions already sent';
  assert not exists (select 1 from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id <> 'd2000000-0000-0000-0000-00000000000a'), 'alert for another business';
  assert (select new_data -> 'deletions_cancelled' = '2'::jsonb and new_data -> 'deletions_already_sent' = '2'::jsonb from public.audit_logs
            where action = 'business.legal_hold_placed' and business_id = 'd2000000-0000-0000-0000-00000000000a'), 'the audit has the counts';

  -- the worker only gets B's queued row; nothing of A, also not the stale sending one
  v := public.zella_provider_deletions_claim(100);
  select string_agg(x ->> 'external_id', ',' order by x ->> 'external_id') into r from jsonb_array_elements(v) x where x ->> 'external_id' like 'zt-%';
  assert r = 'zt-b1', 'claimed: ' || coalesce(r, 'nothing');

  -- results of deletions already sent are recorded: done stays done, failed becomes cancelled (never retried)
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
  assert not exists (select 1 from jsonb_array_elements(v) x where x ->> 'external_id' in ('zt-a1', 'zt-a2', 'zt-a5', 'zt-a6')), 'a cancelled deletion was sent after the release';
  assert (select count(*) from public.provider_deletions where external_id like 'zt-a%' and status = 'cancelled') = 4, 'cancelled rows changed after the release';

  -- a hold on a business with nothing sent raises no alert
  perform public.zella_legal_hold_place('d1000000-0000-0000-0000-000000000001', 'd2000000-0000-0000-0000-00000000000c', 'Counsel asked');
  assert not exists (select 1 from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = 'd2000000-0000-0000-0000-00000000000c'), 'alert with nothing sent';
end $$;
select 'PASS legal hold wins: queued and failed cancelled at once, in-flight alerted and recorded, never blocks the hold, other business untouched, roles, release keeps them cancelled';
rollback;
