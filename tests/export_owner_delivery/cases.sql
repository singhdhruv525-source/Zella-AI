-- Run by tests/export_owner_delivery/run.sh on an ISOLATED copy of production's database. Synthetic rows, rolled back.
-- D-88, D-175 (owner, 4 and 5 Dec 2026): only the business's owner asks, with a fresh two step code; it runs at once with no
-- Zella Voice approval, the Zella Voice owners are told, and they can never open the file;
-- it goes only to the owner who asked, by email (dry run while email is off); "mailed" only once the email is really
-- on its way; every step audited. No email is sent: the outbox is only written.
begin;
set local session_replication_role = replica;   -- fixtures only
insert into auth.users (id, email) values
  ('d1000000-0000-4000-8000-000000000001', 'owner-a@example.com'), ('d1000000-0000-4000-8000-000000000002', 'admin-a@example.com'),
  ('d1000000-0000-4000-8000-000000000003', 'manager-a@example.com'), ('d1000000-0000-4000-8000-000000000004', 'staff-a@example.com'),
  ('d1000000-0000-4000-8000-000000000005', 'viewer-a@example.com'), ('d1000000-0000-4000-8000-000000000006', 'coowner-a@example.com'),
  ('d1000000-0000-4000-8000-000000000011', 'owner-b@example.com'),
  ('d1000000-0000-4000-8000-000000000021', 'zv-owner@example.com'), ('d1000000-0000-4000-8000-000000000022', 'zv-super@example.com');
insert into public.businesses (id, name) values
  ('d2000000-0000-4000-8000-000000000001', 'Delivery A'), ('d2000000-0000-4000-8000-000000000002', 'Delivery B');
insert into public.business_members (business_id, user_id, role, status) values
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000001', 'owner', 'active'),
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000002', 'admin', 'active'),
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000003', 'manager', 'active'),
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000004', 'staff', 'active'),
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000005', 'viewer', 'active'),
  ('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000006', 'owner', 'active'),
  ('d2000000-0000-4000-8000-000000000002', 'd1000000-0000-4000-8000-000000000011', 'owner', 'active');
insert into public.platform_admins (user_id, role, is_active) values
  ('d1000000-0000-4000-8000-000000000021', 'zella_owner', true), ('d1000000-0000-4000-8000-000000000022', 'super_admin', true);
set local session_replication_role = origin;
delete from public.platform_settings where key = 'email_live';
insert into public.platform_settings (key, value) values ('email_live', 'false');

create temp table t (k text primary key, v text) on commit drop;
grant all on t to authenticated;
create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p, 'role', 'authenticated', 'aal', 'aal2')::text, true); $$;
create function pg_temp.try(p_sql text) returns text language plpgsql as $$
declare r text;
begin execute p_sql into r; return coalesce(r, 'ok');
exception when others then return sqlerrm; end $$;
grant execute on function pg_temp.try(text) to authenticated;

-- 1. who may ask: only the business's owner; the server refuses every other role, another business and Zella Voice
do $$
declare who record; r text;
begin
  for who in select * from (values ('admin', 'd1000000-0000-4000-8000-000000000002'), ('manager', 'd1000000-0000-4000-8000-000000000003'),
      ('staff', 'd1000000-0000-4000-8000-000000000004'), ('viewer', 'd1000000-0000-4000-8000-000000000005'),
      ('another business''s owner', 'd1000000-0000-4000-8000-000000000011'), ('Zella Voice owner', 'd1000000-0000-4000-8000-000000000021'),
      ('super admin', 'd1000000-0000-4000-8000-000000000022')) v(n, u) loop
    perform pg_temp.as_user(who.u::uuid); set local role authenticated;
    r := pg_temp.try($q$select public.zella_owner_export_request('d2000000-0000-4000-8000-000000000001')::text$q$);
    reset role;
    assert r = 'NOT_ALLOWED', format('%s asked for an export: %s', who.n, r);
  end loop;
  -- the old admin path (server only) refuses everyone now
  r := pg_temp.try($q$select public.zella_export_request('d2000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000022', 'Owner asked for a copy')::text$q$);
  assert r = 'OWNER_ONLY', format('the admin request path still works: %s', r);
  assert not exists (select 1 from public.business_export_jobs where business_id = 'd2000000-0000-4000-8000-000000000001'), 'a refused request made a job';
end $$;

-- a code entered some minutes ago, in the sign in's own record (amr), as Supabase puts it there
create function pg_temp.with_code(p uuid, p_age integer) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p, 'role', 'authenticated', 'aal', 'aal2',
    'amr', jsonb_build_array(jsonb_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - p_age)))::text, true); $$;
do $$
declare r text; ask constant text := $q$select public.zella_owner_export_request('d2000000-0000-4000-8000-000000000001')::text$q$; v_old uuid;
begin
  -- D-175: no authenticator, or no code in the last 5 minutes: refused, and nothing is made
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001'); set local role authenticated;
  assert pg_temp.try(ask) = 'TWO_STEP_REQUIRED', 'an owner with no authenticator could ask';
  reset role;
  insert into auth.mfa_factors (user_id, status) values ('d1000000-0000-4000-8000-000000000001', 'verified');
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001'); set local role authenticated;
  assert pg_temp.try(ask) = 'FRESH_CODE_REQUIRED', 'no code was asked for';
  perform pg_temp.with_code('d1000000-0000-4000-8000-000000000001', 400);
  assert pg_temp.try(ask) = 'FRESH_CODE_REQUIRED', 'an old code was taken';
  reset role;
  assert not exists (select 1 from public.business_export_jobs where business_id = 'd2000000-0000-4000-8000-000000000001'), 'a refused request made a job';
  -- a request a Zella Voice admin made the old way, still waiting for an approval, makes room
  insert into public.business_export_jobs (business_id, business_name, requested_by, request_reason, status)
    values ('d2000000-0000-4000-8000-000000000001', 'Delivery A', 'd1000000-0000-4000-8000-000000000022', 'The old way', 'requested') returning id into v_old;
  perform pg_temp.with_code('d1000000-0000-4000-8000-000000000001', 30); set local role authenticated;
  r := pg_temp.try(ask);
  insert into t values ('job', r);
  assert pg_temp.try(ask) = 'EXPORT_OPEN', 'a second open export';
  reset role;
  assert r ~ '^[0-9a-f-]{36}$', format('the owner could not ask: %s', r);
  assert (select status = 'approved' and decided_by is null and requested_by = 'd1000000-0000-4000-8000-000000000001' from public.business_export_jobs where id = r::uuid),
    'the export waits for somebody instead of running at once';
  assert (select status from public.business_export_jobs where id = v_old) = 'rejected', 'the old request still waits';
  assert exists (select 1 from public.audit_logs where entity_id = r::uuid and action = 'export.requested'
                   and user_id = 'd1000000-0000-4000-8000-000000000001'), 'the request is not audited';
  assert (select count(*) from public.platform_alerts where kind = 'business_export_asked' and business_id = 'd2000000-0000-4000-8000-000000000001') = 1,
    'the Zella Voice owners are not told';
  assert (select title || coalesce(detail, '') !~* 'owner-a|@' from public.platform_alerts where kind = 'business_export_asked'), 'the alert carries an address';
  delete from auth.mfa_factors where user_id = 'd1000000-0000-4000-8000-000000000001';
end $$;

-- 2. the worker takes it with no approval, and makes it ready (the rest simulated); its files exist
do $$
declare j uuid := (select v::uuid from t where k = 'job');
begin
  assert public.zella_export_claim()::text like '%' || j || '%', 'the worker does not take it';
  update public.business_export_jobs set status = 'ready', finished_at = now(), expires_at = now() + interval '7 days',
         manifest_path = j || '/manifest.json', progress = jsonb_build_object('parts', jsonb_build_array(j || '/tables/calls/0001.json', 'elsewhere/x.json'))
   where id = j;
  insert into storage.objects (bucket_id, name) values ('business-exports', j || '/manifest.json'), ('business-exports', j || '/tables/calls/0001.json');
end $$;

-- 3. the worker mails it: the database picks the address; one email per export; audited; nothing sent while email is off
do $$
declare j uuid := (select v::uuid from t where k = 'job'); e1 uuid; e2 uuid; u jsonb;
begin
  u := public.zella_export_unmailed(10);
  assert u @> jsonb_build_array(jsonb_build_object('id', j)), format('the ready export is not listed for mailing: %s', u);
  -- D-92/D-84: the outbox copy holds only the placeholder; a body with no placeholder is refused
  assert pg_temp.try(format($q$select public.zella_export_mail_owner(%L, 'Your data export is ready', '<a href="https://app.example.com/export?t=abc">x</a>', 'x')::text$q$, j)) = 'LINK_PLACEHOLDER_REQUIRED',
    'a body without the placeholder was queued';
  -- a real link, in the fragment form the sender now makes (#j=&t=), next to the placeholder: refused too
  assert pg_temp.try(format($q$select public.zella_export_mail_owner(%L, 'Your data export is ready', '<a href="https://export-link.zella-voice.invalid/">x</a> https://app.example.com/export#j=x&t=abc', 'https://export-link.zella-voice.invalid/')::text$q$, j)) = 'LINK_PLACEHOLDER_REQUIRED',
    'a body with a real fragment link was queued';
  e1 := public.zella_export_mail_owner(j, 'Your data export is ready', '<a href="https://export-link.zella-voice.invalid/">Download your export</a>', 'Download your export: https://export-link.zella-voice.invalid/');
  e2 := public.zella_export_mail_owner(j, 'Your data export is ready', '<a href="https://export-link.zella-voice.invalid/">Download your export</a>', 'Download your export: https://export-link.zella-voice.invalid/');
  assert e1 = e2, 'a second email for the same export';
  assert (select to_email = 'owner-a@example.com' and code = 'V6' and status = 'queued' and mandatory from public.platform_emails where id = e1),
    'the email is not the V6 email to the owner who asked';
  assert (select count(*) from public.platform_emails where dedupe_key = 'email:V6:' || j) = 1, 'more than one email row';
  assert not (public.zella_export_unmailed(10) @> jsonb_build_array(jsonb_build_object('id', j))), 'still listed after mailing';
  assert exists (select 1 from public.audit_logs where entity_id = j and action = 'export.mail_queued'), 'queueing the email is not audited as export.mail_queued';
  insert into t values ('email', e1);
end $$;

-- 4. the pop-up: "mailed" only when the email is really on its way (UX-2)
do $$
declare j uuid := (select v::uuid from t where k = 'job'); e uuid := (select v::uuid from t where k = 'email'); st text;
begin
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001'); set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'not_sent_email_off', format('queued while email is off must not read as mailed: %s', st);
  update public.platform_settings set value = 'true' where key = 'email_live';
  set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'queued', format('queued while email is live: %s', st);
  -- CodeAnt (#269): queued before email was switched on, the sender finishes it as a dry run (email_live_on_at,
  -- sql/zella_email_switch_on_cutoff.sql), so it is not on its way even while email is live now
  insert into public.platform_settings (key, value) values ('email_live_on_at', to_jsonb(now() + interval '1 minute'))
  on conflict (key) do update set value = excluded.value;
  set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'not_sent_email_off', format('queued before email was switched on must not read as mailed: %s', st);
  update public.platform_settings set value = to_jsonb(now() - interval '1 hour') where key = 'email_live_on_at';
  set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'queued', format('queued after email was switched on: %s', st);
  delete from public.platform_settings where key = 'email_live_on_at';
  update public.platform_emails set status = 'dry_run' where id = e;
  set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'not_sent_email_off', format('a dry run is not mailed: %s', st);
  update public.platform_emails set status = 'sent', sent_at = now() where id = e;
  set local role authenticated;
  st := (select x ->> 'email' from jsonb_array_elements(public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')) x where x ->> 'id' = j::text);
  reset role;
  assert st = 'sent', format('sent: %s', st);
  update public.platform_settings set value = 'false' where key = 'email_live';
  -- only the owner who asked closes the pop-up; other roles and other businesses can't
  for st in select unnest(array['d1000000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000011', 'd1000000-0000-4000-8000-000000000006']) loop
    perform pg_temp.as_user(st::uuid); set local role authenticated;
    assert pg_temp.try(format('select public.zella_owner_export_seen(%L)::text', j)) = 'NOT_ALLOWED', format('%s closed the owner''s pop-up', st);
    reset role;
  end loop;
  -- review of 25 Dec 2026: with a verified second factor, a session that hasn't used it (aal1) can't close the pop-up
  -- either, as the owner's other functions already refuse it; nothing is recorded, so the owner still sees it
  insert into auth.mfa_factors (user_id, status) values ('d1000000-0000-4000-8000-000000000001', 'verified');
  perform set_config('request.jwt.claims', jsonb_build_object('sub', 'd1000000-0000-4000-8000-000000000001', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  st := pg_temp.try(format('select public.zella_owner_export_seen(%L)::text', j));
  reset role;
  assert st = 'NOT_ALLOWED', format('an owner signed in with a password only closed the pop-up: %s', st);
  assert (select owner_notice_seen_at is null from public.business_export_jobs where id = j)
     and not exists (select 1 from public.audit_logs where entity_id = j and action = 'export.notice_seen'), 'a refused close was recorded';
  delete from auth.mfa_factors where user_id = 'd1000000-0000-4000-8000-000000000001';
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001'); set local role authenticated;
  assert pg_temp.try(format('select public.zella_owner_export_seen(%L)::text', j)) = 'true', 'the owner could not close it';
  reset role;
  assert exists (select 1 from public.audit_logs where entity_id = j and action = 'export.notice_seen'), 'closing is not audited';
  -- the list is the owner's only: staff, another business and Zella Voice are refused
  for st in select unnest(array['d1000000-0000-4000-8000-000000000004', 'd1000000-0000-4000-8000-000000000011', 'd1000000-0000-4000-8000-000000000021']) loop
    perform pg_temp.as_user(st::uuid); set local role authenticated;
    assert pg_temp.try($q$select public.zella_owner_exports('d2000000-0000-4000-8000-000000000001')::text$q$) = 'NOT_ALLOWED', format('%s read the export list', st);
    reset role;
  end loop;
end $$;

-- 5. who can open the files: only the owner who asked; never a Zella Voice owner, another business, a co-owner or admin
do $$
declare j uuid := (select v::uuid from t where k = 'job'); who record; r text; n int;
begin
  for who in select * from (values ('Zella Voice owner', 'd1000000-0000-4000-8000-000000000021'), ('super admin', 'd1000000-0000-4000-8000-000000000022'),
      ('another business''s owner', 'd1000000-0000-4000-8000-000000000011'), ('the other owner of the business', 'd1000000-0000-4000-8000-000000000006'),
      ('admin', 'd1000000-0000-4000-8000-000000000002'), ('staff', 'd1000000-0000-4000-8000-000000000004')) v(n, u) loop
    perform pg_temp.as_user(who.u::uuid); set local role authenticated;
    r := pg_temp.try(format('select public.zella_owner_export_files(%L)::text', j));
    select count(*) into n from storage.objects where bucket_id = 'business-exports';
    reset role;
    assert r = 'NOT_ALLOWED', format('%s opened the export: %s', who.n, left(r, 80));
    assert n = 0, format('%s sees %s export file(s) in storage', who.n, n);
  end loop;
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001'); set local role authenticated;
  r := public.zella_owner_export_files(j)::text;
  select count(*) into n from storage.objects where bucket_id = 'business-exports';
  reset role;
  assert r like '%' || j || '/manifest.json%' and r like '%' || j || '/tables/calls/0001.json%' and r not like '%elsewhere%', format('the owner''s files: %s', r);
  assert n = 2, format('the owner sees %s export files', n);
  -- CodeAnt P1 (#269): with a verified second factor, a session that hasn't used it (aal1) can't reach the files
  -- through storage either, as the RPC already refuses it
  insert into auth.mfa_factors (user_id, status) values ('d1000000-0000-4000-8000-000000000001', 'verified');
  perform set_config('request.jwt.claims', jsonb_build_object('sub', 'd1000000-0000-4000-8000-000000000001', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  set local role authenticated;
  select count(*) into n from storage.objects where bucket_id = 'business-exports';
  reset role;
  assert n = 0, format('an owner without the second factor sees %s export files in storage', n);
  delete from auth.mfa_factors where user_id = 'd1000000-0000-4000-8000-000000000001';
  perform pg_temp.as_user('d1000000-0000-4000-8000-000000000001');
  assert exists (select 1 from public.audit_logs where entity_id = j and action = 'export.downloaded' and user_id = 'd1000000-0000-4000-8000-000000000001'),
    'opening is not audited';
  -- an expired link fails, for the owner too, in the function and in storage
  update public.business_export_jobs set expires_at = now() - interval '1 minute' where id = j;
  set local role authenticated;
  r := pg_temp.try(format('select public.zella_owner_export_files(%L)::text', j));
  select count(*) into n from storage.objects where bucket_id = 'business-exports';
  reset role;
  assert r = 'EXPIRED', format('an expired export opened: %s', left(r, 80));
  assert n = 0, 'an expired export''s files are still readable';
  -- an owner who is no longer an owner can't open it either
  update public.business_export_jobs set expires_at = now() + interval '1 day' where id = j;
  update public.business_members set role = 'admin' where user_id = 'd1000000-0000-4000-8000-000000000001';
  set local role authenticated;
  r := pg_temp.try(format('select public.zella_owner_export_files(%L)::text', j));
  reset role;
  assert r = 'NOT_ALLOWED', format('a former owner opened it: %s', left(r, 80));
end $$;

-- 6. D-92: the email link. Only a hash is kept; the sender mints it at send time; it opens with no sign in, for one
-- export of one business, 24 hours from the send (D-368); it stops when the export is gone or the asker is no longer an owner.
do $$
declare j uuid := (select v::uuid from t where k = 'job'); e uuid := (select v::uuid from t where k = 'email');
  tok constant text := repeat('ab', 32); h text := encode(sha256(convert_to(repeat('ab', 32), 'UTF8')), 'hex');
  r jsonb; m jsonb; other_job uuid := gen_random_uuid(); other_h text := encode(sha256(convert_to(repeat('cd', 32), 'UTF8')), 'hex'); who text;
begin
  update public.business_members set role = 'owner' where user_id = 'd1000000-0000-4000-8000-000000000001';
  update public.business_export_jobs set status = 'ready', expires_at = now() + interval '2 days' where id = j;
  -- the stored email copy never holds a usable code: only the placeholder, no 64 character code, no export page link
  assert (select html not like '%/export?%' and text_body not like '%/export?%' and html not like '%/export#%' and text_body not like '%/export#%'
                and html !~ '[0-9a-f]{64}' and text_body !~ '[0-9a-f]{64}'
                and html like '%export-link.zella-voice.invalid%' and text_body like '%export-link.zella-voice.invalid%'
            from public.platform_emails where id = e), 'the stored email copy holds a link';
  -- signed-in people (staff, owners, Zella Voice) can't mint or open: server only
  for who in select unnest(array['d1000000-0000-4000-8000-000000000021', 'd1000000-0000-4000-8000-000000000001', 'd1000000-0000-4000-8000-000000000004']) loop
    perform pg_temp.as_user(who::uuid); set local role authenticated;
    assert pg_temp.try(format('select public.zella_export_link_mint(%L, %L)::text', e, h)) like '%permission denied%', format('%s minted a link', who);
    assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) like '%permission denied%', format('%s opened a link', who);
    reset role;
  end loop;
  -- the sender mints with the hash only; the link lasts 24 hours from now (D-368); the export's own end doesn't move
  m := public.zella_export_link_mint(e, h);
  assert m ->> 'job' = j::text and m ->> 'business' = 'd2000000-0000-4000-8000-000000000001', format('mint: %s', m);
  assert (select count(*) = 1 and bool_and(token_hash = h) and bool_and(expires_at between now() + interval '23 hours 59 minutes' and now() + interval '24 hours 1 minute')
            from public.business_export_links where job_id = j), 'the link is not stored as a hash for 24 hours';
  assert (select expires_at between now() + interval '1 day 23 hours' and now() + interval '2 days 1 minute' from public.business_export_jobs where id = j), 'the link moved the export''s own end';
  assert not exists (select 1 from public.business_export_links where token_hash = tok), 'the code itself is stored';
  assert pg_temp.try(format('select public.zella_export_link_mint(gen_random_uuid(), %L)::text', h)) = 'NOT_FOUND', 'minted for an unknown email';
  assert pg_temp.try($q$select public.zella_export_link_mint(gen_random_uuid(), 'nothex')::text$q$) = 'INVALID_INPUT', 'minted a bad hash';
  -- the same email tried again carries the same code: still one link, 24 hours from now; another export can't take it
  perform public.zella_export_link_mint(e, h);
  assert (select count(*) from public.business_export_links where job_id = j) = 1, 'a retry made a second link';
  -- the right link opens with no sign in; the download is audited with its time, never the code or its hash
  r := public.zella_export_link_open(j, h);
  assert r::text like '%' || j || '/manifest.json%' and r::text not like '%elsewhere%', format('open: %s', r);
  assert exists (select 1 from public.audit_logs where entity_id = j and action = 'export.downloaded' and new_data ->> 'via' = 'email_link'
                   and created_at is not null and new_data::text not like '%' || h || '%' and new_data::text not like '%' || tok || '%'), 'the download is not audited, or the audit holds the code';
  -- a wrong code, and another export's (another business's) code, both fail the same way
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, other_h)) = 'LINK_INVALID', 'a wrong code opened';
  insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, expires_at)
  values (other_job, 'd2000000-0000-4000-8000-000000000002', 'Delivery B', 'ready', 'd1000000-0000-4000-8000-000000000011', 'Asked by the business owner', now() + interval '7 days');
  insert into public.business_export_links (business_id, job_id, token_hash, expires_at) values ('d2000000-0000-4000-8000-000000000002', other_job, other_h, now() + interval '7 days');
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, other_h)) = 'LINK_INVALID', 'another business''s code opened this export';
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', other_job, h)) = 'LINK_INVALID', 'this code opened another business''s export';
  assert pg_temp.try(format('select public.zella_export_link_mint(%L, %L)::text', e, other_h)) = 'INVALID_INPUT', 'a code of another export was taken over';
  -- an expired link fails
  update public.business_export_links set expires_at = now() - interval '1 minute' where job_id = j;
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) = 'LINK_EXPIRED', 'an expired link opened';
  -- the 24 hours exactly (D-368), on the server's clock and never the reader's: a send stores the end 24 hours later, to
  -- the moment. now() stands still inside this transaction, so the stored end is moved in place of the clock: with one
  -- second left the link opens; at the 24 hours, and one second after, it does not
  perform public.zella_export_link_mint(e, h);
  assert (select expires_at = now() + interval '24 hours' from public.business_export_links where job_id = j), 'a send does not end the link exactly 24 hours later';
  update public.business_export_links set expires_at = now() + interval '1 second' where job_id = j;   -- 23:59:59 after the send
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) like '%' || j || '/manifest.json%', 'the link did not open one second before its 24 hours';
  update public.business_export_links set expires_at = now() where job_id = j;                         -- 24:00:00 after the send
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) = 'LINK_EXPIRED', 'the link opened at its 24 hours';
  update public.business_export_links set expires_at = now() - interval '1 second' where job_id = j;   -- 24:00:01 after the send
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) = 'LINK_EXPIRED', 'the link opened one second after its 24 hours';
  update public.business_export_links set expires_at = now() + interval '1 day' where job_id = j;
  -- the asker is no longer an owner: it stops
  update public.business_members set role = 'admin' where user_id = 'd1000000-0000-4000-8000-000000000001';
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) = 'LINK_INVALID', 'opened for a former owner';
  update public.business_members set role = 'owner' where user_id = 'd1000000-0000-4000-8000-000000000001';
  -- the export is gone (expired, or deleted): it stops
  update public.business_export_jobs set status = 'expired' where id = j;
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, h)) = 'LINK_ENDED', 'an ended export does not say so';
  assert pg_temp.try(format('select public.zella_export_link_open(%L, %L)::text', j, other_h)) = 'LINK_INVALID', 'a wrong code was told the export ended';
  update public.business_export_jobs set status = 'ready' where id = j;
  assert pg_temp.try($q$select public.zella_export_link_open(gen_random_uuid(), 'zz')::text$q$) = 'LINK_INVALID', 'a malformed code was looked up';
  -- the email named on an export is always one of the same business's; deleting the business leaves the export's row with neither (D-229)
  begin
    update public.business_export_jobs set owner_email_id = e where id = other_job;
    raise exception 'TEST: an export took another business''s email';
  exception when foreign_key_violation then null; end;
  update public.business_members set role = 'owner' where user_id = 'd1000000-0000-4000-8000-000000000001';
  delete from public.billing_email_intents where business_id = 'd2000000-0000-4000-8000-000000000001';   -- the test's own rows, which hold the business on purpose
  delete from public.businesses where id = 'd2000000-0000-4000-8000-000000000001';
  assert (select business_id is null and owner_email_id is null from public.business_export_jobs where id = j) and not exists (select 1 from public.business_export_links where job_id = j),
    'deleting the business did not leave the export alone';
end $$;
rollback;
