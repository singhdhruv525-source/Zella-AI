-- Run by tests/export_staff_access/run.sh on an ISOLATED copy of production's database. Synthetic rows, rolled back.
-- Owner decision (4 Dec 2026): a business's export is its own; Zella Voice staff can never open or see its content.
-- Proves, for a signed-in Zella Voice owner and super admin with a code-verified session (the strongest staff
-- sessions), for the business's own members, and for another business's owner: no read of the export jobs or the
-- export's copied rows, no read of the private export bucket, no call of the export functions. Only server code
-- (the worker, with the server key) reaches them.
begin;
set local session_replication_role = replica;   -- fixtures only
insert into public.businesses (id, name) values
  ('e1000000-0000-4000-8000-000000000001', 'Export owner business'), ('e1000000-0000-4000-8000-000000000002', 'Other business');
insert into public.platform_admins (user_id, role, is_active) values
  ('e2000000-0000-4000-8000-000000000001', 'zella_owner', true), ('e2000000-0000-4000-8000-000000000002', 'super_admin', true),
  ('e2000000-0000-4000-8000-000000000003', 'support_admin', true);
insert into public.business_members (business_id, user_id, role, status) values
  ('e1000000-0000-4000-8000-000000000001', 'e2000000-0000-4000-8000-000000000011', 'owner', 'active'),
  ('e1000000-0000-4000-8000-000000000002', 'e2000000-0000-4000-8000-000000000012', 'owner', 'active');
insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, manifest_path, expires_at)
  values ('e3000000-0000-4000-8000-000000000001', 'e1000000-0000-4000-8000-000000000001', 'Export owner business', 'ready',
          'e2000000-0000-4000-8000-000000000003', 'test export', 'e3000000-0000-4000-8000-000000000001/manifest.json', now() + interval '7 days');
insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason)
  values ('e3000000-0000-4000-8000-000000000002', 'e1000000-0000-4000-8000-000000000001', 'Export owner business', 'requested',
          'e2000000-0000-4000-8000-000000000003', 'test export');
insert into public.business_export_tables (job_id, table_name, row_count) values ('e3000000-0000-4000-8000-000000000001', 'calls', 1);
insert into public.business_export_rows (job_id, table_name, k, r) values
  ('e3000000-0000-4000-8000-000000000001', 'calls', 'k1', '{"transcript":"private-call-content"}');
insert into storage.objects (bucket_id, name) values ('business-exports', 'e3000000-0000-4000-8000-000000000001/manifest.json');
set local session_replication_role = origin;

create temp table probe (who text, what text, outcome text) on commit drop;
grant insert on probe to authenticated;
do $$
declare
  u record; t text; n bigint; outcome text;
begin
  for u in select * from (values
      ('Zella Voice owner', 'e2000000-0000-4000-8000-000000000001'), ('super admin', 'e2000000-0000-4000-8000-000000000002'),
      ('support admin who asked', 'e2000000-0000-4000-8000-000000000003'),
      ('the business''s owner', 'e2000000-0000-4000-8000-000000000011'), ('another business''s owner', 'e2000000-0000-4000-8000-000000000012')) v(who, uid) loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', u.uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    execute 'set local role authenticated';
    foreach t in array array[
        'select count(*) from public.business_export_rows',
        'select count(*) from public.business_export_tables',
        'select count(*) from public.business_export_jobs',
        'select count(*) from public.business_export_links',
        'select count(*) from storage.objects where bucket_id = ''business-exports''',
        'select count(*) from (select public.zella_export_rows(''e3000000-0000-4000-8000-000000000001'', gen_random_uuid(), ''calls'', null, 10)) x',
        'select count(*) from (select public.zella_export_files(''e3000000-0000-4000-8000-000000000001'', gen_random_uuid())) x',
        -- these two take the acting admin's id as an argument and trust it: a signed-in caller could name any owner
        'select count(*) from (select public.zella_export_request(''e1000000-0000-4000-8000-000000000002'', ''e2000000-0000-4000-8000-000000000003'', ''test export'')) x',
        'select count(*) from (select public.zella_export_decide(''e3000000-0000-4000-8000-000000000002'', ''e2000000-0000-4000-8000-000000000001'', true, ''test export'')) x'] loop
      begin
        execute t into n;
        outcome := case when n = 0 then 'none' else 'READ ' || n end;
      exception when insufficient_privilege then outcome := 'refused';   -- anything else, a missing function too, fails the test
                when undefined_table then outcome := 'none';   -- the link table exists only once D-92 is applied
      end;
      insert into probe values (u.who, t, outcome);
    end loop;
    execute 'reset role';
  end loop;
end $$;

do $$
declare p record;
begin
  for p in select * from probe where outcome not in ('refused', 'none') loop
    raise exception '% reached export content: % -> %', p.who, p.what, p.outcome;
  end loop;
  assert (select count(*) from probe) = 45, 'not every probe ran';
end $$;

-- what the probes rest on: no signed-in or anonymous grant on the export tables or functions, and no storage policy
-- that names the export bucket (so only the server key reads it)
do $$ begin
  assert not exists (select 1 from unnest(array['business_export_jobs', 'business_export_tables', 'business_export_rows']) t, unnest(array['anon', 'authenticated']) r
                      where has_table_privilege(r, 'public.' || t, 'select')), 'a signed-in or anonymous role can read an export table';
  -- every export function, by name, so a new one is covered too: zella_export_request and zella_export_decide trust the
  -- acting admin's id they are given (CodeAnt, #258). zella_export_customer_data is another feature (a business's own
  -- manager copies one customer's data) and checks the signed-in member itself.
  assert (select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_export_rows', 'zella_export_files',
            'zella_export_claim', 'zella_export_progress', 'zella_export_finish', 'zella_export_pause', 'zella_export_tables', 'zella_export_request',
            'zella_export_decide')) = 9, 'an export function is missing: name it here again';
  assert not exists (select 1 from pg_proc p, unnest(array['anon', 'authenticated']) r
                      where p.pronamespace = 'public'::regnamespace and p.proname like 'zella\_export\_%'
                         -- (the last two are the storage policy's own check of D-88: they say only whether the caller may open an export they
                         -- asked for themselves as the business's owner, tests/export_owner_delivery/cases.sql)
                         and p.proname not in ('zella_export_customer_data', 'zella_export_may_open', 'zella_export_object_ok')
                        and has_function_privilege(r, p.oid, 'execute')), 'a signed-in or anonymous role can call an export function';
  -- the one storage policy that may name the bucket is D-88's: read only, for the owner who asked
  -- (sql/zella_export_owner_delivery.sql); no other policy names it
  assert not exists (select 1 from pg_policy where polrelid = 'storage.objects'::regclass
                      and coalesce(pg_get_expr(polqual, polrelid), '') || coalesce(pg_get_expr(polwithcheck, polrelid), '') like '%business-exports%'
                      and not (polname = 'business_exports_owner_select' and polcmd = 'r' and polwithcheck is null
                               and pg_get_expr(polqual, polrelid) = '((bucket_id = ''business-exports''::text) AND zella_export_object_ok(name))')),
    'a storage policy other than the owner''s read policy names the export bucket';
  assert (select not public from storage.buckets where id = 'business-exports'), 'the export bucket is public';
end $$;
rollback;
