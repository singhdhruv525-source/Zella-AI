-- Zella Voice: review cases of D-264 on #700 (8 Dec 2026). Isolated test database only (QA-1); fake values; rolled back.
-- 1. An export that had already expired by time when the customer was erased (made after the customer existed, files
--    still stored) is recorded (export.erasure_files_due) and handed out as erased, ahead of routine items, also when
--    the switch was off at the erasure: the claim's sweep marks it.
-- 2. An item already in the queue that failed and is waiting for its retry is moved to the front by the erasure, its
--    wait reset (status 'failed' included).
-- 3. An export expired by time before the customer existed is left a routine item.
-- Raises TEST_FAIL on the first problem.
begin;
do $$
declare owner_id uuid := gen_random_uuid(); biz uuid; c1 uuid; c2 uuid; j_exp uuid; j_fail uuid; j_before uuid; c jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'rev700-' || owner_id || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Erase review', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, created_at) values (biz, 'REVSECRET one', now() - interval '30 days') returning id into c1;
  insert into public.customers (business_id, first_name, created_at) values (biz, 'REVSECRET two', now() - interval '30 days') returning id into c2;
  -- expired by time 2 days ago, made 9 days ago: holds both customers
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Expired export', biz, 'Erase review', 'expired', now() - interval '9 days', now() - interval '2 days') returning id into j_exp;
  -- failed 9 days ago, queued as a routine item that failed and waits for its retry in an hour: holds both customers
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
    values (owner_id, 'Failed export', biz, 'Erase review', 'failed', now() - interval '9 days') returning id into j_fail;
  insert into public.export_file_purges (job_id, business_id, status, failures, next_attempt_at, last_error)
    values (j_fail, biz, 'failed', 2, now() + interval '1 hour', 'storage timeout');
  -- expired, made 40 days ago, before either customer existed: a routine item
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Older export', biz, 'Erase review', 'expired', now() - interval '40 days', now() - interval '33 days') returning id into j_before;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);

  -- switch off: the erasure records the exports that held the customer
  update public.platform_settings set value = 'false' where key = 'export_file_purge_live';
  set local role authenticated;
  perform public.zella_erase_customer(biz, c1);
  reset role;
  if (select count(*) from public.audit_logs where entity_type = 'business_export' and action = 'export.erasure_files_due' and entity_id in (j_exp, j_fail)) <> 2
     or exists (select 1 from public.audit_logs where entity_id = j_before and action like 'export.erasure%') then
    raise exception 'TEST_FAIL: the exports that held the erased customer were not recorded, or the older one was';
  end if;
  if (select next_attempt_at > now() from public.export_file_purges where job_id = j_fail) is distinct from true then
    raise exception 'TEST_FAIL: something was queued while the switch was off';
  end if;

  -- switch on: the next erasure moves the failed item to the front, its wait reset
  update public.platform_settings set value = 'true' where key = 'export_file_purge_live';
  set local role authenticated;
  perform public.zella_erase_customer(biz, c2);
  reset role;
  if (select erased and next_attempt_at <= now() and status = 'failed' and failures = 2 from public.export_file_purges where job_id = j_fail) is distinct from true then
    raise exception 'TEST_FAIL: the failed item was not moved to the front: %', (select to_jsonb(q) from public.export_file_purges q where job_id = j_fail);
  end if;
  if (select erased from public.export_file_purges where job_id = j_exp) is distinct from true then
    raise exception 'TEST_FAIL: the export expired by time was not queued as erased';
  end if;
  -- the claim hands out the two erased items before the older routine one
  set local role service_role;
  c := public.zella_export_files_purge_claim(2);
  reset role;
  if (select array_agg((x ->> 'job')::uuid order by x ->> 'job') from jsonb_array_elements(c -> 'items') x)
     is distinct from (select array_agg(v order by v::text) from unnest(array[j_exp, j_fail]) v) then
    raise exception 'TEST_FAIL: the claim did not hand out the erased items first: %', c;
  end if;
  if (select erased from public.export_file_purges where job_id = j_before) then raise exception 'TEST_FAIL: the older export was marked erased'; end if;
end $$;
rollback;
