-- Zella Voice: the export file purge, review cases (CodeAnt on PR #700; PRV-4, ARC-4, AUT-5). Isolated test database
-- only (QA-1); fake values (SEC-4). Rolled back at the end.
--   1. a deleted business's exports are still purged: a job whose business_id became null is queued, and a queue row
--      queued before the business was deleted survives it;
--   2. a legal hold placed after the claim wins: the dispatch step answers 'held' and puts the item back (no files
--      are deleted); a hold placed after 'go' (the delete may already be out) raises an alert;
--   3. failures are counted apart from claims: many partial batches never stop a purge, and a claim the worker
--      abandoned counts as a failure, so the tenth raises the alert.
begin;
do $$
declare
  admin uuid := gen_random_uuid(); gone uuid; gone2 uuid; h uuid; big uuid;
  j_gone uuid; j_gone2 uuid; j_h uuid; j_h2 uuid; j_big uuid; j_lost uuid;
  c jsonb; it jsonb; r text;
begin
  update public.platform_settings set value = 'true' where key = 'export_file_purge_live';
  insert into auth.users (id, email, email_confirmed_at) values (admin, 'admin@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Purge gone', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into gone;
  insert into public.businesses (name, industry_id, is_active) select 'Purge gone 2', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into gone2;
  insert into public.businesses (name, industry_id, is_active) select 'Purge hold race', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into h;
  insert into public.businesses (name, industry_id, is_active) select 'Purge big', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into big;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    select admin, 'Test export', b, n, 'expired', now() - interval '8 days', now() - interval '1 day'
      from (values (gone, 'Purge gone'), (gone2, 'Purge gone 2'), (h, 'Purge hold race'), (h, 'Purge hold race'), (big, 'Purge big'), (big, 'Purge big')) v(b, n);
  select id into j_gone from public.business_export_jobs where business_id = gone;
  select id into j_gone2 from public.business_export_jobs where business_id = gone2;
  select min(id::text)::uuid, max(id::text)::uuid into j_h, j_h2 from public.business_export_jobs where business_id = h;
  select min(id::text)::uuid, max(id::text)::uuid into j_big, j_lost from public.business_export_jobs where business_id = big;
  insert into storage.objects (bucket_id, name)
    select 'business-exports', j || '/manifest.json' from unnest(array[j_gone, j_gone2, j_h, j_h2, j_big, j_lost]) j;

  -- 1. business gone2 has a queue row already, then both businesses are deleted
  insert into public.export_file_purges (job_id, business_id) values (j_gone2, gone2);
  delete from public.businesses where id in (gone, gone2);
  if (select count(*) from public.business_export_jobs where id in (j_gone, j_gone2) and business_id is null) <> 2 then
    raise exception 'setup: the jobs did not lose their business';
  end if;
  if not exists (select 1 from public.export_file_purges where job_id = j_gone2) then
    raise exception 'TEST_FAIL: deleting the business removed its queued purge';
  end if;

  -- 3. setup: an export with many partial batches already, and one whose claim the worker abandoned 9 times
  insert into public.export_file_purges (job_id, business_id, attempts) values (j_big, big, 15);
  insert into public.export_file_purges (job_id, business_id, status, attempts, failures, claim_token, next_attempt_at)
    values (j_lost, big, 'sending', 9, 9, gen_random_uuid(), now() - interval '1 hour');

  c := public.zella_export_files_purge_claim(50);
  -- 1. both deleted businesses' exports are handed out
  if not (c -> 'items') @> jsonb_build_array(jsonb_build_object('job', j_gone), jsonb_build_object('job', j_gone2)) then
    raise exception 'TEST_FAIL: a deleted business''s export files are never purged: %', c;
  end if;
  -- 3. many partial batches: still handed out; the abandoned claim: not handed out, failed, alerted
  if not (c -> 'items') @> jsonb_build_array(jsonb_build_object('job', j_big)) then
    raise exception 'TEST_FAIL: an export with many partial batches is no longer purged';
  end if;
  if (c -> 'items') @> jsonb_build_array(jsonb_build_object('job', j_lost))
     or (select status || ' ' || failures from public.export_file_purges where job_id = j_lost) <> 'failed 10' then
    raise exception 'TEST_FAIL: the abandoned claim was not counted as a failure: %', (select to_jsonb(q) from public.export_file_purges q where job_id = j_lost);
  end if;
  if not exists (select 1 from public.platform_alerts where kind = 'export_file_purge_failed' and business_id = big) then
    raise exception 'TEST_FAIL: no alert for a purge abandoned 10 times';
  end if;
  -- 1. finishing a deleted business's purge: done and audited without a business
  select x into it from jsonb_array_elements(c -> 'items') x where x ->> 'job' = j_gone::text;
  delete from storage.objects where bucket_id = 'business-exports' and name like j_gone || '/%';
  if public.zella_export_files_purge_dispatch((it ->> 'job')::uuid, (it ->> 'token')::uuid) <> 'go' then raise exception 'TEST_FAIL: dispatch for a deleted business'; end if;
  if public.zella_export_files_purge_result((it ->> 'job')::uuid, (it ->> 'token')::uuid, true, null) <> 'done' then raise exception 'TEST_FAIL: not done'; end if;

  -- 2. the hold race: both of business h's exports claimed; then a hold is placed
  select x into it from jsonb_array_elements(c -> 'items') x where x ->> 'job' = j_h::text;
  if public.zella_export_files_purge_dispatch((it ->> 'job')::uuid, (it ->> 'token')::uuid) <> 'go' then raise exception 'TEST_FAIL: dispatch before the hold'; end if;
  insert into public.legal_holds (business_id, reason, placed_by) values (h, 'Test hold', admin);
  -- the one already let go may have been deleted: a person is told
  if not exists (select 1 from public.platform_alerts where kind = 'export_file_purge_during_hold' and business_id = h) then
    raise exception 'TEST_FAIL: a hold placed while a purge was out raised no alert';
  end if;
  -- the one not let go yet: the dispatch step says held, nothing is deleted, the item waits unclaimed
  select x into it from jsonb_array_elements(c -> 'items') x where x ->> 'job' = j_h2::text;
  r := public.zella_export_files_purge_dispatch((it ->> 'job')::uuid, (it ->> 'token')::uuid);
  if r <> 'held' then raise exception 'TEST_FAIL: a claimed purge went ahead after the hold: %', r; end if;
  if (select status || ' ' || (claim_token is null) from public.export_file_purges where job_id = j_h2) <> 'queued true' then
    raise exception 'TEST_FAIL: the held purge was not put back';
  end if;
  if public.zella_export_files_purge_result((it ->> 'job')::uuid, (it ->> 'token')::uuid, true, null) <> 'not_this_claim' then
    raise exception 'TEST_FAIL: a held purge''s old claim was still accepted';
  end if;
  if (select count(*) from storage.objects where bucket_id = 'business-exports' and name like j_h2 || '/%') <> 1 then raise exception 'TEST_FAIL: held files touched'; end if;
  -- a wrong token never goes
  if public.zella_export_files_purge_dispatch(j_big, gen_random_uuid()) <> 'not_this_claim' then raise exception 'TEST_FAIL: wrong token dispatched'; end if;
  -- only the server may call the dispatch step
  foreach r in array array['anon', 'authenticated'] loop
    if has_function_privilege(r, 'public.zella_export_files_purge_dispatch(uuid,uuid)', 'execute') then raise exception 'TEST_FAIL: % can dispatch', r; end if;
  end loop;
end $$;
rollback;
