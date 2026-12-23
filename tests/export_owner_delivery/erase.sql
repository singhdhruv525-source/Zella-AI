-- D-368 (owner, 23 Dec 2026): a link already emailed stops working in the same step a customer in its export is erased, with
-- the switch that deletes the files off. Untouched: an export made before that customer existed, and another business's.
-- Run by run.sh on an ISOLATED copy with sql/zella_erase_customer_export_copies.sql (#692) and this pull request's file.
-- Fake values; rolled back.
begin;
create function pg_temp.try(p text) returns text language plpgsql as $$ declare r text; begin execute p into r; return coalesce(r, 'null'); exception when others then return sqlerrm; end $$;
do $$
declare o uuid := gen_random_uuid(); biz uuid; other uuid; c uuid; i integer; j uuid[] := '{}'; e uuid; v_id uuid; r text; ind uuid;
begin
  set local session_replication_role = replica;
  select x.id into ind from public.industries x where launch_state = 'launched' order by slug limit 1;
  insert into auth.users (id, email, email_confirmed_at) values (o, 'export-erase-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) values ('Export erase', ind, true) returning businesses.id into biz;
  insert into public.businesses (name, industry_id, is_active) values ('Export erase other', ind, true) returning businesses.id into other;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active'), (other, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, created_at) values (biz, 'TARGETSECRET', now() - interval '2 hours') returning customers.id into c;
  -- 1: holds the customer; 2: made before the customer existed; 3: another business's; 4: holds the customer, its email still waiting
  for i in 1..4 loop
    insert into public.business_export_jobs (business_id, business_name, status, requested_by, request_reason, finished_at, expires_at, manifest_path)
      values (case when i = 3 then other else biz end, 'Export erase', 'ready', o, 'Asked by the business owner', now() - case when i = 2 then interval '3 hours' else interval '1 hour' end, now() + interval '6 days', null)
      returning business_export_jobs.id into v_id;
    update public.business_export_jobs x set manifest_path = v_id || '/manifest.json' where x.id = v_id;
    e := public.zella_queue_platform_email(case when i = 3 then other else biz end, 'V6', 'email:V6:' || v_id, 'export-erase-' || o || '@example.com', 's', 'h', 't', true, o);
    update public.business_export_jobs x set owner_email_id = e where x.id = v_id;
    j := j || v_id;
    if i < 4 then perform public.zella_export_link_mint(e, encode(sha256(convert_to('code' || i, 'UTF8')), 'hex')); end if;
  end loop;
  set local session_replication_role = origin;
  for i in 1..3 loop
    r := pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j[i], encode(sha256(convert_to('code' || i, 'UTF8')), 'hex')));
    if r not like '%manifest.json%' then raise exception 'TEST_FAIL: link % did not open before the erasure: %', i, r; end if;
  end loop;
  if exists (select 1 from public.platform_settings where key = 'export_file_purge_live' and value = 'true'::jsonb) then raise exception 'TEST_FAIL: the purge is on'; end if;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  if public.zella_erase_customer(biz, c) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
  r := pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j[1], encode(sha256(convert_to('code1', 'UTF8')), 'hex')));
  if r is distinct from 'LINK_ENDED' then raise exception 'TEST_FAIL: a link sent before the erasure answers %', r; end if;
  if exists (select 1 from public.audit_logs where entity_id = j[1] and action = 'export.downloaded' having count(*) <> 1) then raise exception 'TEST_FAIL: the refused press was recorded as a download'; end if;
  -- an email still waiting is given no link, so it is never sent
  r := pg_temp.try(format('select public.zella_export_link_mint(%L, %L)::text', e4.id, encode(sha256(convert_to('code4', 'UTF8')), 'hex'))) from (select x.owner_email_id as id from public.business_export_jobs x where x.id = j[4]) e4;
  if r is distinct from 'NOT_READY' then raise exception 'TEST_FAIL: a waiting email was given a link to an ended export: %', r; end if;
  -- the other two still open
  for i in 2..3 loop
    r := pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j[i], encode(sha256(convert_to('code' || i, 'UTF8')), 'hex')));
    if r not like '%manifest.json%' then raise exception 'TEST_FAIL: link % stopped with somebody else''s erasure: %', i, r; end if;
  end loop;
end $$;
rollback;
