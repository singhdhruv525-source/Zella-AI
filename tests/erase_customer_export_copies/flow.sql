-- Zella Voice: erasing a customer also reaches the copies of them in business exports (D-139 follow-up 2, PRV-5).
-- An export that is ready ends now (no new download link is issued). An export still being made finishes as it is
-- (owner decision D-230, 6 Dec 2026: the task already under way goes first); it is marked, and when it finishes it is ended at once
-- instead of becoming ready, so nothing that holds the erased customer can be downloaded and #700 deletes its files. Exports made before the customer existed, and other businesses'
-- exports, are untouched. Isolated test database only (QA-1); fake values.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; neighbour uuid; elsewhere uuid;
  j_ready uuid; j_lapsed uuid; j_running uuid; j_old uuid; j_other uuid; j_other_running uuid; o_before jsonb; or_before jsonb; old_before jsonb;
  run_before jsonb; tok uuid;
begin
  insert into public.businesses (name, industry_id, is_active) select 'Export copies test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Export copies other', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into other_biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  -- an export finished before the customer existed: it can't hold them
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at, manifest_path)
    values (owner_id, 'Test export', biz, 'Export copies test', 'ready', now() - interval '2 days', now() + interval '5 days', 'old/manifest.json') returning id into j_old;
  insert into public.customers (business_id, first_name, phone, created_at) values (biz, 'TARGETSECRET', '+15555550100', now() - interval '1 day') returning id into target;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550101') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone) values (other_biz, 'OTHERSECRET', '+15555550102') returning id into elsewhere;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at, manifest_path)
    values (owner_id, 'Test export', biz, 'Export copies test', 'ready', now() - interval '1 hour', now() + interval '6 days', 'ready/manifest.json') returning id into j_ready;
  -- a ready export whose 7 days have just run out: the claim hasn't marked it expired yet, so its files are still stored
  -- (CodeAnt on #692: it must be ended and audited too, so #700's purge finds it)
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at, manifest_path)
    values (owner_id, 'Test export', biz, 'Export copies test', 'ready', now() - interval '1 hour', now() - interval '1 minute', 'lapsed/manifest.json') returning id into j_lapsed;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
    values (owner_id, 'Test export', biz, 'Export copies test', 'running', 1, gen_random_uuid(), now(), now(), '{"done": ["customers"]}') returning id into j_running;
  insert into public.business_export_tables (job_id, table_name, row_count) values (j_running, 'customers', 2);
  insert into public.business_export_rows (job_id, table_name, k, r)
    select j_running, 'customers', c.id::text, to_jsonb(c) from public.customers c where c.business_id = biz;
  -- the other business's exports
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at, manifest_path)
    values (owner_id, 'Test export', other_biz, 'Export copies other', 'ready', now() - interval '1 hour', now() + interval '6 days', 'other/manifest.json') returning id into j_other;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
    values (owner_id, 'Test export', other_biz, 'Export copies other', 'running', 1, gen_random_uuid(), now(), now(), '{"done": ["customers"]}') returning id into j_other_running;
  insert into public.business_export_tables (job_id, table_name, row_count) values (j_other_running, 'customers', 1);
  insert into public.business_export_rows (job_id, table_name, k, r) select j_other_running, 'customers', c.id::text, to_jsonb(c) from public.customers c where c.id = elsewhere;
  select to_jsonb(j) into o_before from public.business_export_jobs j where id = j_other;
  select to_jsonb(j) into or_before from public.business_export_jobs j where id = j_other_running;
  select to_jsonb(j) into old_before from public.business_export_jobs j where id = j_old;

  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, target);
    raise exception 'TEST_FAIL: staff erased a customer';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  if (select status from public.business_export_jobs where id = j_ready) <> 'ready' then raise exception 'TEST_FAIL: a refused erasure changed an export'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  select to_jsonb(j) into run_before from public.business_export_jobs j where id = j_running;
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;

  if not exists (select 1 from public.business_export_jobs where id = j_ready and status = 'expired' and expires_at <= now()) then
    raise exception 'TEST_FAIL: a ready export that holds the customer can still issue download links';
  end if;
  if not exists (select 1 from public.business_export_jobs where id = j_lapsed and status = 'expired' and expires_at <= now())
     or (select count(*) from public.audit_logs where business_id = biz and action = 'export.ended_for_erasure' and entity_id = j_lapsed) <> 1 then
    raise exception 'TEST_FAIL: a ready export past its download window was not ended and audited: %', (select status from public.business_export_jobs where id = j_lapsed);
  end if;
  -- the export being made goes on untouched: same status, claim, progress and copies
  if (select to_jsonb(j) from public.business_export_jobs j where id = j_running) is distinct from run_before
     or not exists (select 1 from public.business_export_tables where job_id = j_running) then
    raise exception 'TEST_FAIL: the export being made was stopped or changed by the erasure';
  end if;
  if (select count(*) from public.audit_logs where business_id = biz and action = 'export.erasure_pending' and entity_id = j_running) <> 1
     or exists (select 1 from public.audit_logs where action = 'export.erasure_pending' and entity_id = j_other_running)
     or (select count(*) from public.audit_logs where business_id = biz and action = 'export.ended_for_erasure' and entity_id = j_ready) <> 1 then
    raise exception 'TEST_FAIL: the export changes were not audited';
  end if;
  -- the worker finishes it: it ends at once instead of becoming ready (nothing to download, #700 deletes its files)
  tok := (run_before ->> 'claim_token')::uuid;
  if public.zella_export_finish(j_running, tok, true, j_running || '/manifest.json', null) is distinct from 'expired' then
    raise exception 'TEST_FAIL: the finish answered ready for an export the erasure ended';
  end if;
  if exists (select 1 from public.audit_logs where action = 'export.ready' and entity_id = j_running) then
    raise exception 'TEST_FAIL: the audit says ready for an export the erasure ended';
  end if;
  if not exists (select 1 from public.business_export_jobs where id = j_running and status = 'expired' and expires_at <= now()) then
    raise exception 'TEST_FAIL: an export holding the erased customer became ready: %', (select status from public.business_export_jobs where id = j_running);
  end if;
  if (select count(*) from public.audit_logs where business_id = biz and action = 'export.ended_for_erasure' and entity_id = j_running) <> 1 then
    raise exception 'TEST_FAIL: ending the finished export was not audited';
  end if;
  -- another business's export finishing becomes ready as always
  perform public.zella_export_finish(j_other_running, (or_before ->> 'claim_token')::uuid, true, j_other_running || '/manifest.json', null);
  if (select status from public.business_export_jobs where id = j_other_running) <> 'ready' then
    raise exception 'TEST_FAIL: another business''s export did not become ready';
  end if;
  if exists (select 1 from public.audit_logs where business_id = biz and action like 'export.%_for_erasure' and (new_data::text ~ 'TARGETSECRET|5555550100' or old_data::text ~ 'TARGETSECRET|5555550100')) then
    raise exception 'TEST_FAIL: the audit record holds personal data';
  end if;
  if (select to_jsonb(j) from public.business_export_jobs j where id = j_old) is distinct from old_before then
    raise exception 'TEST_FAIL: an export made before the customer existed changed';
  end if;
  if (select to_jsonb(j) from public.business_export_jobs j where id = j_other) is distinct from o_before
     or (select count(*) from public.audit_logs where action like 'export.%erasure%' and business_id = other_biz) <> 0 then
    raise exception 'TEST_FAIL: another business''s export changed';
  end if;
end $$;
rollback;
