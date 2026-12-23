-- Zella Voice: an export that includes an erased customer has its files deleted first, on the worker's next run (owner decision D-264,
-- 8 Dec 2026; PRV-5): the erasure queues the exports it ends at the front of the purge queue, and the next claim hands
-- them out before older routine items. Only while export_file_purge_live is on (ARC-8): while it is off the erasure
-- queues nothing. Needs the erasure files and sql/zella_export_file_purge.sql. Isolated test database only (QA-1).
begin;
do $$
declare
  owner_id uuid := gen_random_uuid(); biz uuid; cust uuid; cust2 uuid; j_old uuid; j_first uuid; j_hit uuid; j_off uuid; c jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'now-owner@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Erase now', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name, created_at) values (biz, 'Erase me', now() - interval '3 days') returning id into cust;
  insert into public.customers (business_id, first_name, created_at) values (biz, 'Erase me later', now() - interval '3 days') returning id into cust2;
  -- a routine item: an export that ended long ago, due for a while
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Old export', biz, 'Erase now', 'expired', now() - interval '20 days', now() - interval '13 days') returning id into j_old;
  insert into public.export_file_purges (job_id, business_id, next_attempt_at) values (j_old, biz, now() - interval '1 hour');
  -- a ready export that includes the customer
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Ready export', biz, 'Erase now', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j_first;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);

  -- switched off: the erasure ends the export but queues nothing
  update public.platform_settings set value = 'false' where key = 'export_file_purge_live';
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Ready export 2', biz, 'Erase now', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j_off;
  set local role authenticated;
  perform public.zella_erase_customer(biz, cust2);
  reset role;
  if (select status from public.business_export_jobs where id = j_off) <> 'expired' then raise exception 'TEST_FAIL: the erasure did not end the export'; end if;
  if exists (select 1 from public.export_file_purges where job_id in (j_off, j_first)) then
    raise exception 'TEST_FAIL: the erasure queued a purge while export_file_purge_live is off';
  end if;

  -- switched on: the erasure queues the export it ended now, ahead of the routine item
  update public.platform_settings set value = 'true' where key = 'export_file_purge_live';
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (owner_id, 'Ready export 3', biz, 'Erase now', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j_hit;
  set local role authenticated;
  perform public.zella_erase_customer(biz, cust);
  reset role;
  if not exists (select 1 from public.export_file_purges where job_id = j_hit and status = 'queued' and next_attempt_at <= now()) then
    raise exception 'TEST_FAIL: the export the erasure ended was not queued, due now, for its files to be deleted';
  end if;
  -- the next claim hands out the three exports ended by erasures (this one, queued by the erasure, and the two ended
  -- while the switch was off, queued by the claim's own sweep) before the routine item that was due earlier
  set local role service_role;
  c := public.zella_export_files_purge_claim(3);
  reset role;
  if (select array_agg((x ->> 'job')::uuid order by x ->> 'job') from jsonb_array_elements(c -> 'items') x)
     is distinct from (select array_agg(v order by v::text) from unnest(array[j_first, j_hit, j_off]) v) then
    raise exception 'TEST_FAIL: the claim did not hand out the erased customer''s exports first: %', c;
  end if;
end $$;
rollback;
