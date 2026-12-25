-- Zella Voice: an export made after a customer is erased never lists the erased customer's record files while their
-- stored objects wait for the clean up (CodeAnt Majors on #692, 9 Dec 2026). The erasure marks those files removed
-- (zella_record_file_cleanup deletes the objects later); zella_export_files listed every object under the business, so
-- a new export, or one approved before the erasure that had copied nothing yet, offered them. Now a record file is
-- listed only while its row exists and is ready, that is, it passed its content check (fail closed: an object with no
-- row is never listed, reviewer P3; nor one refused by the check and waiting for the clean up, nor one not checked yet,
-- review of 25 Dec 2026); the business's other files are. Isolated test database only (QA-1); fake values.
begin;
do $$
declare owner_id uuid := gen_random_uuid(); biz uuid; cust uuid; keep uuid; rec uuid; rec2 uuid; j uuid; tok uuid := gen_random_uuid(); files jsonb;
begin
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'files692-' || owner_id || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Export files test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.crm_record_types (business_id, key, singular, plural, statuses) values (biz, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb);
  insert into public.customers (business_id, first_name, created_at) values (biz, 'FILESECRET', now() - interval '1 day') returning id into cust;
  insert into public.customers (business_id, first_name, created_at) values (biz, 'KEEPER', now() - interval '1 day') returning id into keep;
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key)
    values (biz, cust, 'vehicle', 'Erased car', 'open', '{}'::jsonb, 'files692-a') returning id into rec;
  insert into public.crm_records (business_id, customer_id, type_key, title, status, data, unique_key)
    values (biz, keep, 'vehicle', 'Kept car', 'open', '{}'::jsonb, 'files692-b') returning id into rec2;
  insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, status)
    values (biz, rec, biz || '/' || rec || '/erased.jpg', 'erased.jpg', 'image/jpeg', 100, 'photo', 'ready'),
           (biz, rec2, biz || '/' || rec2 || '/kept.jpg', 'kept.jpg', 'image/jpeg', 100, 'photo', 'ready'),
           -- the kept customer's files that did not pass the content check: refused (its object waits for the clean
           -- up), not finished, and waiting for the check (review of 25 Dec 2026)
           (biz, rec2, biz || '/' || rec2 || '/refused.jpg', 'refused.jpg', 'image/jpeg', 100, 'photo', 'rejected'),
           (biz, rec2, biz || '/' || rec2 || '/unfinished.jpg', 'unfinished.jpg', 'image/jpeg', 100, 'photo', 'pending'),
           (biz, rec2, biz || '/' || rec2 || '/unchecked.jpg', 'unchecked.jpg', 'image/jpeg', 100, 'photo', 'checking');
  insert into storage.objects (bucket_id, name) values ('record-files', biz || '/' || rec || '/erased.jpg'), ('record-files', biz || '/' || rec2 || '/kept.jpg'),
    ('business-documents', biz || '/licence.pdf'),
    ('record-files', biz || '/' || rec2 || '/refused.jpg'), ('record-files', biz || '/' || rec2 || '/unfinished.jpg'),
    ('record-files', biz || '/' || rec2 || '/unchecked.jpg'),
    -- a record-files object with no crm_record_files row at all (reviewer P3 on #692): fail closed, never listed
    ('record-files', biz || '/orphan/unknown.jpg');
  -- approved before the erasure, nothing copied yet
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, attempts, claim_token, claimed_at, started_at, progress)
    values (owner_id, 'Files export', biz, 'Export files test', 'running', 1, tok, now(), now(), '{}'::jsonb) returning id into j;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  perform public.zella_erase_customer(biz, cust);
  reset role;
  if (select status from public.crm_record_files where record_id = rec) <> 'removed' then raise exception 'TEST_FAIL: the erasure did not remove the file'; end if;
  -- the object still waits for the clean up; the export's file list never offers it
  files := public.zella_export_files(j, tok);
  if files::text like '%erased.jpg%' then raise exception 'TEST_FAIL: an export lists the erased customer''s removed record file: %', files; end if;
  if files::text like '%unknown.jpg%' then raise exception 'TEST_FAIL: an export lists a record file with no row (not fail closed): %', files; end if;
  if files::text like '%refused.jpg%' then raise exception 'TEST_FAIL: an export lists a record file the content check refused: %', files; end if;
  if files::text like '%unfinished.jpg%' or files::text like '%unchecked.jpg%' then raise exception 'TEST_FAIL: an export lists a record file that has not passed its content check: %', files; end if;
  if files::text not like '%kept.jpg%' or files::text not like '%licence.pdf%' then raise exception 'TEST_FAIL: the business''s other files are missing: %', files; end if;
end $$;
rollback;
