-- Zella Voice: the stored files of expired, failed or erased business exports are deleted (PRV-4, D-139), through a
-- queue the database owns: claim (batch limit, legal holds skipped, switch export_file_purge_live off by default),
-- the worker deletes exactly the paths it was handed, then reports; the database checks storage itself before it calls
-- a purge done, retries with a growing delay, alerts after 10 failures and audits each finished purge. Another
-- business's files and a ready export's files are never handed out. Isolated test database only (QA-1).
begin;
do $$
declare
  admin uuid := gen_random_uuid(); a uuid; b uuid; held uuid;
  j_exp uuid; j_fail uuid; j_ready uuid; j_b_ready uuid; j_b_exp uuid; j_held uuid; j_old_ready uuid;
  c jsonb; item jsonb; p text; v text; n integer;
begin
  insert into auth.users (id, email, email_confirmed_at) values (admin, 'admin@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Purge A', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into a;
  insert into public.businesses (name, industry_id, is_active) select 'Purge B', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into b;
  insert into public.businesses (name, industry_id, is_active) select 'Purge held', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into held;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', a, 'Purge A', 'expired', now() - interval '8 days', now() - interval '1 day') returning id into j_exp;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
    values (admin, 'Test export', a, 'Purge A', 'failed', now() - interval '1 day') returning id into j_fail;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', a, 'Purge A', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j_ready;
  -- ready but past its end: expired by the claim, then purged
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', a, 'Purge A', 'ready', now() - interval '9 days', now() - interval '2 days') returning id into j_old_ready;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', b, 'Purge B', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j_b_ready;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', b, 'Purge B', 'expired', now() - interval '8 days', now() - interval '1 day') returning id into j_b_exp;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (admin, 'Test export', held, 'Purge held', 'expired', now() - interval '8 days', now() - interval '1 day') returning id into j_held;
  insert into public.legal_holds (business_id, reason, placed_by) values (held, 'Test hold', admin);
  insert into storage.objects (bucket_id, name)
    select 'business-exports', j || x from unnest(array[j_exp, j_fail, j_ready, j_old_ready, j_b_ready, j_b_exp, j_held]) j,
           unnest(array['/manifest.json', '/tables/customers/0001.json', '/files/record-files/x.jpg']) x;
  -- a file of another bucket whose name starts with an export's id is never handed out
  insert into storage.objects (bucket_id, name) values ('record-files', j_exp || '/manifest.json');
  perform set_config('zer.j_exp', j_exp::text, true); perform set_config('zer.j_fail', j_fail::text, true);
  perform set_config('zer.j_old_ready', j_old_ready::text, true); perform set_config('zer.j_b_exp', j_b_exp::text, true);
  perform set_config('zer.a', a::text, true); perform set_config('zer.b', b::text, true);
  perform set_config('zer.ready', j_ready::text || ',' || j_b_ready::text || ',' || j_held::text, true);

  -- 1. switch off (the default): nothing is handed out or changed; the claim says how many are due
  c := public.zella_export_files_purge_claim(10);
  if (c ->> 'live')::boolean or jsonb_array_length(c -> 'items') <> 0 or (c ->> 'due')::int <> 4 then raise exception 'TEST_FAIL: switch off: %', c; end if;
  if exists (select 1 from public.export_file_purges) then raise exception 'TEST_FAIL: switch off changed the queue'; end if;

  -- 2. switch on: a batch of at most 2
  update public.platform_settings set value = 'true' where key = 'export_file_purge_live';
  c := public.zella_export_files_purge_claim(2);
  if jsonb_array_length(c -> 'items') <> 2 then raise exception 'TEST_FAIL: batch limit: %', c; end if;
  c := c || jsonb_build_object('items', (c -> 'items') || (public.zella_export_files_purge_claim(10) -> 'items'));
  if jsonb_array_length(c -> 'items') <> 4 then raise exception 'TEST_FAIL: second batch: %', c; end if;
  -- exactly the expired, failed, past-end and other business's expired exports; never a ready one or one on hold
  if (select array_agg(x ->> 'job' order by x ->> 'job') from jsonb_array_elements(c -> 'items') x)
     <> (select array_agg(j order by j) from unnest(array[current_setting('zer.j_exp'), current_setting('zer.j_fail'), current_setting('zer.j_old_ready'), current_setting('zer.j_b_exp')]) j) then
    raise exception 'TEST_FAIL: wrong exports handed out: %', c;
  end if;
  if (select status from public.business_export_jobs where id = current_setting('zer.j_old_ready')::uuid) <> 'expired' then raise exception 'TEST_FAIL: past-end export not expired'; end if;
  -- each item carries only its own export's files in the exports bucket
  for item in select x from jsonb_array_elements(c -> 'items') x loop
    if jsonb_array_length(item -> 'paths') <> 3 then raise exception 'TEST_FAIL: paths: %', item; end if;
    for p in select jsonb_array_elements_text(item -> 'paths') loop
      if p not like (item ->> 'job') || '/%' then raise exception 'TEST_FAIL: a path of another export was handed out: % in %', p, item; end if;
    end loop;
  end loop;
  perform set_config('zer.items', (c -> 'items')::text, true);
end $$;

do $$
declare items jsonb := current_setting('zer.items')::jsonb; e jsonb; f jsonb; b_item jsonb; i integer; r text;
begin
  select x into e from jsonb_array_elements(items) x where x ->> 'job' = current_setting('zer.j_exp');
  select x into f from jsonb_array_elements(items) x where x ->> 'job' = current_setting('zer.j_fail');
  select x into b_item from jsonb_array_elements(items) x where x ->> 'job' = current_setting('zer.j_b_exp');
  -- a wrong claim token changes nothing
  if public.zella_export_files_purge_result((e ->> 'job')::uuid, gen_random_uuid(), true, null) <> 'not_this_claim' then raise exception 'TEST_FAIL: wrong token accepted'; end if;
  -- the worker says done but one file is still stored: the database sees it and queues the rest again
  delete from storage.objects where bucket_id = 'business-exports' and name in (select jsonb_array_elements_text(e -> 'paths') limit 2);
  if public.zella_export_files_purge_result((e ->> 'job')::uuid, (e ->> 'token')::uuid, true, null) <> 'more' then raise exception 'TEST_FAIL: a purge with a file left was called done'; end if;
  if (select status from public.export_file_purges where job_id = (e ->> 'job')::uuid) <> 'queued' then raise exception 'TEST_FAIL: not queued again'; end if;
  -- now every file is gone: done, audited once, no personal data or paths in the audit
  delete from storage.objects where bucket_id = 'business-exports' and name like (e ->> 'job') || '/%';
  e := (select x from jsonb_array_elements(public.zella_export_files_purge_claim(10) -> 'items') x where x ->> 'job' = e ->> 'job');
  if e is null or jsonb_array_length(e -> 'paths') <> 0 then raise exception 'TEST_FAIL: requeued item: %', e; end if;
  if public.zella_export_files_purge_result((e ->> 'job')::uuid, (e ->> 'token')::uuid, true, null) <> 'done' then raise exception 'TEST_FAIL: not done'; end if;
  if (select count(*) from public.audit_logs where action = 'export.files_deleted' and entity_id = (e ->> 'job')::uuid and business_id = current_setting('zer.a')::uuid) <> 1 then
    raise exception 'TEST_FAIL: the finished purge was not audited once';
  end if;
  if exists (select 1 from public.audit_logs where action = 'export.files_deleted' and new_data::text like '%/%') then raise exception 'TEST_FAIL: the audit holds file paths'; end if;
  -- the other file with the same name in another bucket is still there
  if not exists (select 1 from storage.objects where bucket_id = 'record-files' and name = (e ->> 'job') || '/manifest.json') then raise exception 'TEST_FAIL: a file of another bucket was touched'; end if;
  -- a failure: retried later with a growing delay; after 10 failures an alert, and no more tries
  if public.zella_export_files_purge_result((f ->> 'job')::uuid, (f ->> 'token')::uuid, false, 'storage said no') <> 'failed' then raise exception 'TEST_FAIL: failure'; end if;
  if (select next_attempt_at from public.export_file_purges where job_id = (f ->> 'job')::uuid) <= now() then raise exception 'TEST_FAIL: no delay after a failure'; end if;
  update public.export_file_purges set failures = 9, next_attempt_at = now() - interval '1 minute' where job_id = (f ->> 'job')::uuid;
  f := (select x from jsonb_array_elements(public.zella_export_files_purge_claim(10) -> 'items') x where x ->> 'job' = f ->> 'job');
  perform public.zella_export_files_purge_result((f ->> 'job')::uuid, (f ->> 'token')::uuid, false, 'storage said no');
  if not exists (select 1 from public.platform_alerts where kind = 'export_file_purge_failed') then raise exception 'TEST_FAIL: no alert after 10 failures'; end if;
  update public.export_file_purges set next_attempt_at = now() - interval '1 minute' where job_id = (f ->> 'job')::uuid;
  if exists (select 1 from jsonb_array_elements(public.zella_export_files_purge_claim(10) -> 'items') x where x ->> 'job' = f ->> 'job') then raise exception 'TEST_FAIL: retried after 10 failures'; end if;
  -- the other business's export: done by its own item only; business A's done purge never touched its files
  if (select count(*) from storage.objects where bucket_id = 'business-exports' and name like (b_item ->> 'job') || '/%') <> 3 then raise exception 'TEST_FAIL: another business''s files changed'; end if;
  -- ready exports and the export on hold still have every file; a ready export is never queued, and the one on hold
  -- waits in the queue, never handed out, until the hold is released
  for r in select unnest(string_to_array(current_setting('zer.ready'), ',')) loop
    if (select count(*) from storage.objects where bucket_id = 'business-exports' and name like r || '/%') <> 3
       or exists (select 1 from public.export_file_purges q join public.business_export_jobs j on j.id = q.job_id where q.job_id = r::uuid and (j.status = 'ready' or q.status <> 'queued')) then
      raise exception 'TEST_FAIL: a ready export or one on legal hold was queued or handed out';
    end if;
  end loop;
end $$;

-- only the server may call the queue
do $$
declare r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    if has_function_privilege(r, 'public.zella_export_files_purge_claim(integer)', 'execute') or has_function_privilege(r, 'public.zella_export_files_purge_result(uuid,uuid,boolean,text)', 'execute')
       or has_table_privilege(r, 'public.export_file_purges', 'select') then
      raise exception 'TEST_FAIL: % can use the purge queue', r;
    end if;
  end loop;
  if not has_function_privilege('service_role', 'public.zella_export_files_purge_claim(integer)', 'execute') then raise exception 'TEST_FAIL: the worker can''t claim'; end if;
end $$;
rollback;
