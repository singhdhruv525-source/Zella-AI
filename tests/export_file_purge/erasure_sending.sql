-- Zella Voice: an export whose files were being purged (a claim 'sending') when the customer was erased (CodeAnt Majors
-- on #700, 8 Dec 2026). Isolated test database only (QA-1); fake values; rolled back.
-- The erasure's own queueing skips an item in flight, so the claim's sweep marks it erased: after its claim times out
-- (or fails) it is retried ahead of routine items, not behind them. Also an item waiting out a failed try, not erased,
-- when the customer was erased with the switch off: it is due at once. Raises TEST_FAIL on the first problem.
begin;
do $$
declare owner_id uuid := gen_random_uuid(); biz uuid; c1 uuid; j_send uuid; j_queued uuid; j_routine uuid; c jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'snd700-' || owner_id || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Erase sending', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, created_at) values (biz, 'SNDSECRET', now() - interval '30 days') returning id into c1;
  -- a failed export being purged right now: claimed 11 minutes ago (the worker stopped), not erased
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
    values (owner_id, 'Sending export', biz, 'Erase sending', 'failed', now() - interval '9 days') returning id into j_send;
  insert into public.export_file_purges (job_id, business_id, status, attempts, claim_token, next_attempt_at)
    values (j_send, biz, 'sending', 1, gen_random_uuid(), now() - interval '11 minutes');
  -- a failed export whose purge failed before, as a routine item, waiting an hour for its next try
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
    values (owner_id, 'Queued export', biz, 'Erase sending', 'failed', now() - interval '8 days') returning id into j_queued;
  insert into public.export_file_purges (job_id, business_id, status, attempts, failures, next_attempt_at) values (j_queued, biz, 'failed', 4, 4, now() + interval '1 hour');
  -- another business's routine item, due long ago
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
    select owner_id, 'Routine export', b.id, 'Routine', 'failed', now() - interval '20 days' from public.businesses b where b.id <> biz limit 1 returning id into j_routine;
  insert into public.export_file_purges (job_id, business_id, status, next_attempt_at)
    select j_routine, business_id, 'queued', now() - interval '3 days' from public.business_export_jobs where id = j_routine;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);

  -- the switch off while the customer is erased: nothing is queued, both are recorded
  update public.platform_settings set value = 'false' where key = 'export_file_purge_live';
  set local role authenticated;
  perform public.zella_erase_customer(biz, c1);
  reset role;
  if (select count(*) from public.audit_logs where action = 'export.erasure_files_due' and entity_id in (j_send, j_queued)) <> 2 then
    raise exception 'TEST_FAIL: the two exports were not recorded';
  end if;
  -- the switch on: the next claim's sweep marks both erased; the abandoned claim is timed out (a failure)
  update public.platform_settings set value = 'true' where key = 'export_file_purge_live';
  set local role service_role;
  c := public.zella_export_files_purge_claim(1);
  reset role;
  if (select bool_and(erased) from public.export_file_purges where job_id in (j_send, j_queued)) is distinct from true then
    raise exception 'TEST_FAIL: an item in flight or already queued when the customer was erased was not marked erased: %',
      (select jsonb_agg(to_jsonb(q)) from public.export_file_purges q where job_id in (j_send, j_queued));
  end if;
  -- the one that was waiting for its next try goes now, ahead of the routine item (CodeAnt on #700)
  if (c -> 'items' -> 0 ->> 'job')::uuid is distinct from j_queued then
    raise exception 'TEST_FAIL: an erased item waiting for its next try was not due at once: %', c;
  end if;
  if (select status || '/' || failures from public.export_file_purges where job_id = j_send) <> 'failed/1' then
    raise exception 'TEST_FAIL: the abandoned claim was not timed out';
  end if;
  -- once its retry is due it goes ahead of the older routine item
  update public.export_file_purges set status = 'failed', next_attempt_at = now() - interval '1 minute' where job_id = j_send;
  update public.export_file_purges set status = 'queued', claim_token = null, next_attempt_at = now() - interval '3 days' where job_id = j_routine;
  update public.export_file_purges set status = 'done', done_at = now() where job_id = j_queued;
  set local role service_role;
  c := public.zella_export_files_purge_claim(1);
  reset role;
  if (c -> 'items' -> 0 ->> 'job')::uuid is distinct from j_send then
    raise exception 'TEST_FAIL: the retried erased item was not handed out before the routine one: %', c;
  end if;
  if (select erased from public.export_file_purges where job_id = j_routine) then raise exception 'TEST_FAIL: the routine item was marked erased'; end if;
end $$;
rollback;
