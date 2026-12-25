-- Zella Voice: a whole business export goes only to the business's own owner (owner decision D-88, 4 Dec 2026).
-- WHAT THE OWNER DECIDED:
--   * Only the business's owner asks for an export. Business admins and every other role, and Zella Voice staff, can't
--     (the server refuses them).
--   * No Zella Voice approval (D-175, 5 Dec 2026, replacing D-88's): it runs at once after the owner confirms with a fresh
--     two step code (entered in the last 5 minutes), and the Zella Voice owners are told by an alert. They can never open or
--     download the file. An owner with no authenticator is refused (TWO_STEP_REQUIRED). An old request a Zella Voice admin
--     made that is still waiting for an approval is turned down by the owner's own request.
--   * It goes only to the owner who asked: an email (V6, "Your data export is ready") with a link to the business's
--     Data management page. Email stays behind its live switch: while email_live is off the email is a dry run
--     (ARC-8, NN-3).
--   * When it has been mailed, the owner sees "Your export has been mailed." in the app, only once the email is really
--     on its way: sent, or queued while email is live and after it was switched on (UX-2). Every step is audited.
-- THE EMAIL LINK (D-92, owner, 4 Dec 2026; SEC-16, SEC-20, D-84): the email carries a link that downloads with no
-- sign in. It is a 64 character random code made by the sender (platform-emails) at the moment it sends, after the
-- outbox copy was stored (the same code for a retry of the same email, so the provider never gets two different emails
-- for one: CodeAnt on #269): the database keeps only its SHA-256 (business_export_links, made by zella_export_link_mint),
-- and the stored copy in the outbox holds only a dead placeholder (https://export-link.zella-voice.invalid/), so no
-- stored email, log or admin view holds a working link. The link opens a Zella Voice page with one "Download your
-- export" button; the files are handed out only when the button is pressed (a POST to the export-link function, which
-- calls zella_export_link_open), so a mail scanner that opens the link downloads nothing. One export of one business;
-- 24 hours from the send (owner, 23 Dec 2026, D-368, not D-92's 7 days; the export is kept at least that long). It is checked
-- here at each use, so it stops at once when the export ends (a customer in it was erased, sql/zella_erase_customer_export_copies.sql:
-- LINK_ENDED), when the export is gone or the owner who asked is no longer an owner (LINK_INVALID). Each download is audited with its time, never the code or its hash.
-- In the app, the owner who asked can also open the files signed in (zella_owner_export_files, storage policy).
-- WHAT CHANGES:
--   * business_export_jobs: owner_email_id (the V6 email) and owner_notice_seen_at (the pop-up was closed).
--   * zella_export_request (the admin path): replaced so it refuses everyone (OWNER_ONLY). Archived first.
--   * New, for the signed-in owner: zella_owner_export_request, zella_owner_exports, zella_owner_export_seen,
--     zella_owner_export_files. New, server only: zella_export_unmailed, zella_export_mail_owner (the export worker),
--     zella_export_link_mint (the email sender), zella_export_link_open (the export-link function).
--   * New table business_export_links (hashes only; server only: row security on, no grants, only the restrictive two step
--     rule every table has). Named in zella_export_left_out (sql/zella_export_list.sql, D-185), so no export holds it.
--     zella_export_object_ok (the storage check). Storage policy business_exports_owner_select (read only, the bucket's
--     only signed-in policy).
-- NOT HERE: the owner's screens (asking with a code, the list, the notice, the page the email's link opens) wait for the owner's
-- approved mock-up, so this file is applied together with them: from then on only the business's owner can ask. A cancelled
-- business's automatic final export (D-176, D-196) is not built.
-- DEPENDS ON: sql/zella_business_export.sql, sql/zella_platform_emails.sql and sql/zella_signup_approval.sql (all applied), and
-- sql/zella_export_list.sql.
-- VERSION GUARD (DB-3): zella_export_request must be production's (md5 f47b159a55dbc664012efcc5f31a91d3) or this file's;
-- every new function and the policy must be absent or exactly this file's; otherwise VERSION_MISMATCH.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock.
-- TESTS: tests/export_owner_delivery/run.sh. ROLLBACK: sql/rollback/zella_export_owner_delivery_rollback.sql (exact;
-- keeps the two columns once any job uses them, so no record is lost).
-- Rules: D-88, D-368, TEN-3, TEN-7, TEN-9, SEC-5, SEC-16, PRV-3, ARC-8, NN-3, UX-2, DB-1 to DB-4, DB-13.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';   -- every lock waits at most 2 seconds (AI-12); then nothing has changed
set local client_min_messages = warning;

do $$
declare sig constant text := 'public.zella_export_request(uuid,uuid,text)'; d text;
begin
  if to_regclass('public.business_export_jobs') is null or to_regprocedure(sig) is null
     or to_regprocedure('public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])') is null
     or to_regprocedure('public.zella_signup_fresh_code()') is null or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = 'f47b159a55dbc664012efcc5f31a91d3' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_export_owner_delivery', sig, d, md5(d)) on conflict (migration, signature) do nothing;
  elsif md5(d) <> '885cf72b1ade7d6e5c97a9b49c13fc3d' then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', sig, md5(d);
  end if;
end $$;

-- every new function and the storage policy: absent, or exactly this file's (safe to run twice, refuses drift)
do $$
declare f record; d text;
begin
  for f in select * from (values
    ('public.zella_export_link_mint(uuid,text)', 'de2b0399625443dc57c3a82f4adfb8f3'),
    ('public.zella_export_link_open(uuid,text)', '2000d3937a9c911aa0cfc7d51d29cf13'),
    ('public.zella_export_mail_owner(uuid,text,text,text)', 'bc066b6e282b0bd170b1ec21ea04a4fa'),
    ('public.zella_export_may_open(uuid)', '4d18e96082fa136c7390bc495fc0baea'),
    ('public.zella_export_object_ok(text)', '9675303ebf8f0f40f6429707b015ba89'),
    ('public.zella_export_unmailed(integer)', '5884ea490a06288073460ea22c5b92aa'),
    ('public.zella_owner_export_files(uuid)', 'ab1afca87589bbbc24b9caf90df45fdf'),
    ('public.zella_owner_export_request(uuid)', 'de2ab572bddd2db8b2f2d98031c9612a'),
    ('public.zella_owner_export_seen(uuid)', '0836b7194a768ec45387ac71eb4fc601'),
    ('public.zella_owner_exports(uuid)', '34f2533f474d85a5831c05305d6de835')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists but is not this file''s version', f.sig;
    end if;
  end loop;
  select pg_get_expr(polqual, polrelid) into d from pg_policy where polrelid = 'storage.objects'::regclass and polname = 'business_exports_owner_select';
  if d is not null and d <> '((bucket_id = ''business-exports''::text) AND zella_export_object_ok(name))' then
    raise exception 'VERSION_MISMATCH: business_exports_owner_select exists but is not this file''s policy';
  end if;
end $$;

alter table public.business_export_jobs add column if not exists owner_email_id uuid;
alter table public.business_export_jobs add column if not exists owner_notice_seen_at timestamptz;
-- the email is always one of the same business's (F-10): a key with the business in it, and its index (DB-15)
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.platform_emails'::regclass and conname = 'platform_emails_business_id_id_key') then
    alter table public.platform_emails add constraint platform_emails_business_id_id_key unique (business_id, id);
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_export_jobs'::regclass and conname = 'business_export_jobs_owner_email_same_biz') then
    alter table public.business_export_jobs add constraint business_export_jobs_owner_email_same_biz
      foreign key (business_id, owner_email_id) references public.platform_emails (business_id, id) on delete set null (owner_email_id);
  end if;
  -- deleting a business clears the job's business first, so the key above no longer matches it: this one clears the email
  if not exists (select 1 from pg_constraint where conrelid = 'public.business_export_jobs'::regclass and conname = 'business_export_jobs_owner_email_id_fkey') then
    alter table public.business_export_jobs add constraint business_export_jobs_owner_email_id_fkey
      foreign key (owner_email_id) references public.platform_emails (id) on delete set null;
  end if;
end $$;
create index if not exists business_export_jobs_owner_email_idx on public.business_export_jobs (owner_email_id, business_id) where owner_email_id is not null;
comment on column public.business_export_jobs.owner_email_id is 'D-88: the V6 email (platform_emails.id) that tells the owner who asked that the export is ready';
comment on column public.business_export_jobs.owner_notice_seen_at is 'D-88: when the owner closed the "Your export has been mailed." pop-up';

-- the admin path: nobody but the business's owner asks for an export any more (D-88)
CREATE OR REPLACE FUNCTION public.zella_export_request(p_business uuid, p_actor uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- D-88 (owner, 4 Dec 2026): only the business's own owner asks, through zella_owner_export_request
  raise exception 'OWNER_ONLY';
end
$function$;
revoke execute on function public.zella_export_request(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.zella_export_request(uuid, uuid, text) to service_role;

-- the one check for the files: the person who asked, still an active owner, a ready export within its 7 days
create or replace function public.zella_export_may_open(p_job uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (
    select 1 from business_export_jobs j
     where j.id = p_job and j.status = 'ready' and j.expires_at > now() and j.requested_by = auth.uid()
       and exists (select 1 from business_members m where m.business_id = j.business_id and m.user_id = auth.uid()
                     and m.status = 'active' and m.role = 'owner'));
$$;
revoke execute on function public.zella_export_may_open(uuid) from public, anon;
grant execute on function public.zella_export_may_open(uuid) to authenticated, service_role;

-- storage: an object of the export bucket is "<job id>/..."; anything else never opens
create or replace function public.zella_export_object_ok(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select p_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/'
     and public.zella_export_may_open(split_part(p_name, '/', 1)::uuid);
$$;
revoke execute on function public.zella_export_object_ok(text) from public, anon;
grant execute on function public.zella_export_object_ok(text) to authenticated, service_role;

do $$ begin
  if not exists (select 1 from pg_policy where polrelid = 'storage.objects'::regclass and polname = 'business_exports_owner_select') then
    create policy business_exports_owner_select on storage.objects for select to authenticated
      using (bucket_id = 'business-exports' and public.zella_export_object_ok(name));
  end if;
end $$;

-- the owner asks, and confirms with a code from their authenticator entered in the last 5 minutes (D-175); it runs at once
create or replace function public.zella_owner_export_request(p_business uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare b businesses; v_id uuid;
begin
  if auth.uid() is null or not public.zella_mfa_satisfied() or not public.zella_has_role(p_business, array['owner']) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') then raise exception 'TWO_STEP_REQUIRED'; end if;
  if not public.zella_signup_fresh_code() then raise exception 'FRESH_CODE_REQUIRED'; end if;
  select * into b from businesses where id = p_business for update;   -- one request at a time per business
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if exists (select 1 from business_export_jobs where business_id = b.id and status in ('approved', 'running')) then
    raise exception 'EXPORT_OPEN';
  end if;
  if not public.zella_rate_limit('owner_export:' || b.id::text, 3, 86400) then raise exception 'RATE_LIMITED'; end if;
  -- a request from the old way (a Zella Voice admin's, waiting for an approval that is no longer given) makes room
  with old as (
    update business_export_jobs set status = 'rejected', decided_at = now(), decision_reason = 'Replaced by the business owner''s own request'
     where business_id = b.id and status = 'requested' returning id)
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  select b.id, auth.uid(), 'export.rejected', 'business_export', old.id, jsonb_build_object('reason', 'replaced_by_owner_request') from old;
  insert into business_export_jobs (business_id, business_name, requested_by, request_reason, status, decided_at)
  values (b.id, b.name, auth.uid(), 'Asked by the business owner', 'approved', now()) returning id into v_id;
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (b.id, auth.uid(), 'export.requested', 'business_export', v_id, jsonb_build_object('by', 'business_owner', 'confirmed_with', 'two_step_code'));
  perform public.zella_platform_alert('business_export_asked', 'A business''s owner asked for a copy of its data',
    coalesce(b.name, 'A business') || ' gets it by email. Nothing to approve; Zella Voice can''t open it.', 'info', b.id, 'business_export_asked:' || v_id::text,
    jsonb_build_object('export_id', v_id));
  return v_id;
end $$;
revoke execute on function public.zella_owner_export_request(uuid) from public, anon;
grant execute on function public.zella_owner_export_request(uuid) to authenticated;

-- the owner's own list: every export of the business, with whether its email is really on its way
create or replace function public.zella_owner_exports(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_live boolean := coalesce((select value::text = 'true' from platform_settings where key = 'email_live'), false);
  -- the moment email was last switched on (sql/zella_email_switch_on_cutoff.sql): the sender finishes a row still queued
  -- from before it as a dry run, so such a row is never on its way; null before that file or while never on
  v_on_at timestamptz := (select (value #>> '{}')::timestamptz from platform_settings where key = 'email_live_on_at' and jsonb_typeof(value) = 'string');
begin
  if auth.uid() is null or not public.zella_mfa_satisfied() or not public.zella_has_role(p_business, array['owner']) then
    raise exception 'NOT_ALLOWED';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', j.id, 'status', j.status, 'asked_at', j.created_at, 'decided_at', j.decided_at, 'ready_at', j.finished_at,
      'expires_at', j.expires_at, 'mine', j.requested_by = auth.uid(),
      -- mailed only when the email is really on its way: sent, or queued while email is live and after it was switched
      -- on (UX-2); a dry run is not
      'email', case when e.id is null then 'none' when e.status = 'sent' then 'sent'
                    when e.status = 'sending' and v_live then 'queued'
                    when e.status = 'queued' and v_live and (v_on_at is null or e.created_at >= v_on_at) then 'queued'
                    when e.status in ('queued', 'sending', 'dry_run') then 'not_sent_email_off' else 'not_sent' end,
      'email_to', case when j.requested_by = auth.uid() then e.to_email end,
      'notice_seen', j.owner_notice_seen_at is not null,
      'can_open', public.zella_export_may_open(j.id)) order by j.created_at desc)
    from (select * from business_export_jobs where business_id = p_business order by created_at desc limit 20) j
    left join platform_emails e on e.id = j.owner_email_id and e.business_id = j.business_id), '[]'::jsonb);
end $$;
revoke execute on function public.zella_owner_exports(uuid) from public, anon;
grant execute on function public.zella_owner_exports(uuid) to authenticated;

-- the owner who asked closes the pop-up (once). With a second factor set up, only a session that used it, as the
-- owner's other functions here: a password alone never closes it before the owner sees it (review of 25 Dec 2026)
create or replace function public.zella_owner_export_seen(p_id uuid)
returns boolean language plpgsql security definer set search_path = public as $$
declare j business_export_jobs;
begin
  select * into j from business_export_jobs where id = p_id for update;
  if auth.uid() is null or j.id is null or not public.zella_mfa_satisfied() or j.requested_by <> auth.uid()
     or not public.zella_has_role(j.business_id, array['owner']) then
    raise exception 'NOT_ALLOWED';
  end if;
  if j.owner_notice_seen_at is null then
    update business_export_jobs set owner_notice_seen_at = now() where id = j.id;
    insert into audit_logs (business_id, user_id, action, entity_type, entity_id)
    values (j.business_id, auth.uid(), 'export.notice_seen', 'business_export', j.id);
  end if;
  return true;
end $$;
revoke execute on function public.zella_owner_export_seen(uuid) from public, anon;
grant execute on function public.zella_owner_export_seen(uuid) to authenticated;

-- the owner who asked opens the files: the paths, each opened through the storage policy above; audited
create or replace function public.zella_owner_export_files(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare j business_export_jobs; v_paths jsonb;
begin
  select * into j from business_export_jobs where id = p_id;
  if auth.uid() is null or j.id is null or not public.zella_mfa_satisfied() or j.requested_by <> auth.uid()
     or not public.zella_has_role(j.business_id, array['owner']) then
    raise exception 'NOT_ALLOWED';
  end if;
  if j.status <> 'ready' or j.expires_at is null or j.expires_at <= now() then raise exception 'EXPIRED'; end if;
  select coalesce(jsonb_agg(p order by p), '[]'::jsonb) into v_paths from (
    select distinct p from (select j.manifest_path p union all select jsonb_array_elements_text(coalesce(j.progress -> 'parts', '[]'))) x
     where p like j.id::text || '/%') y;
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (j.business_id, auth.uid(), 'export.downloaded', 'business_export', j.id, jsonb_build_object('files', jsonb_array_length(v_paths)));
  return jsonb_build_object('id', j.id, 'expires_at', j.expires_at, 'paths', v_paths);
end $$;
revoke execute on function public.zella_owner_export_files(uuid) from public, anon;
grant execute on function public.zella_owner_export_files(uuid) to authenticated;

-- server only: ready exports an owner asked for that have no email yet (the worker mails them, every run until done)
create or replace function public.zella_export_unmailed(p_limit integer default 10)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', j.id, 'business_id', j.business_id, 'business', j.business_name, 'expires_at', j.expires_at)), '[]'::jsonb)
    from (select j.* from business_export_jobs j
           where j.status = 'ready' and j.owner_email_id is null and j.expires_at > now()
             and exists (select 1 from business_members m where m.business_id = j.business_id and m.user_id = j.requested_by
                           and m.status = 'active' and m.role = 'owner')
           order by j.finished_at limit least(greatest(coalesce(p_limit, 10), 1), 50)) j;
$$;
revoke execute on function public.zella_export_unmailed(integer) from public, anon, authenticated;
grant execute on function public.zella_export_unmailed(integer) to service_role;

-- server only: queue the V6 email to the owner who asked. The database picks the address (TEN-11): the worker only
-- renders the words. One email per export (its key); audited.
create or replace function public.zella_export_mail_owner(p_id uuid, p_subject text, p_html text, p_text text)
returns uuid language plpgsql security definer set search_path = public as $$
declare j business_export_jobs; v_to text; v_email uuid;
begin
  select * into j from business_export_jobs where id = p_id for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  if j.owner_email_id is not null then return j.owner_email_id; end if;
  if j.status <> 'ready' or j.expires_at <= now() then raise exception 'NOT_READY'; end if;
  if not exists (select 1 from business_members m where m.business_id = j.business_id and m.user_id = j.requested_by
                   and m.status = 'active' and m.role = 'owner') then
    raise exception 'NOT_AN_OWNER';
  end if;
  if coalesce(btrim(p_subject), '') = '' or coalesce(btrim(p_html), '') = '' or coalesce(btrim(p_text), '') = '' then raise exception 'INVALID_INPUT'; end if;
  -- D-92/D-84: the stored copy holds only the placeholder; the sender puts the real link in when it sends
  if position('https://export-link.zella-voice.invalid/' in p_html) = 0 or position('https://export-link.zella-voice.invalid/' in p_text) = 0
     or p_html ~ '/export[?#]' or p_text ~ '/export[?#]' then
    raise exception 'LINK_PLACEHOLDER_REQUIRED';
  end if;
  select lower(btrim(email)) into v_to from auth.users where id = j.requested_by;
  if v_to is null or v_to = '' then raise exception 'NO_ADDRESS'; end if;
  v_email := public.zella_queue_platform_email(j.business_id, 'V6', 'email:V6:' || j.id::text, v_to, left(p_subject, 300), p_html, p_text, true, j.requested_by);
  update business_export_jobs set owner_email_id = v_email where id = j.id;
  insert into audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (j.business_id, 'export.mail_queued', 'business_export', j.id, jsonb_build_object('email_id', v_email));
  return v_email;
end $$;
revoke execute on function public.zella_export_mail_owner(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_export_mail_owner(uuid, text, text, text) to service_role;
-- D-92: the email links, as hashes only (server only: row security on, no policies, no grants)
create table if not exists public.business_export_links (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  job_id uuid not null references public.business_export_jobs(id) on delete cascade,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists business_export_links_job_idx on public.business_export_links (job_id);
create index if not exists business_export_links_business_idx on public.business_export_links (business_id);
alter table public.business_export_links enable row level security;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'business_export_links' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.business_export_links as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;
revoke all on public.business_export_links from public, anon, authenticated;
comment on table public.business_export_links is 'D-92: the export email links, SHA-256 only (the code is never stored). Server only.';

-- server only (the email sender, at send time): a link for the export a V6 email is about, given the code's SHA-256;
-- 24 hours from now (D-368), and the export is kept at least that long
create or replace function public.zella_export_link_mint(p_email uuid, p_hash text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e platform_emails; j business_export_jobs; v_until timestamptz := now() + interval '24 hours';
begin
  if p_email is null or coalesce(p_hash, '') !~ '^[0-9a-f]{64}$' then raise exception 'INVALID_INPUT'; end if;
  select * into e from platform_emails where id = p_email;
  if e.id is null or e.code <> 'V6' or e.dedupe_key !~ '^email:V6:[0-9a-f-]{36}$' then raise exception 'NOT_FOUND'; end if;
  select * into j from business_export_jobs where id = split_part(e.dedupe_key, ':', 3)::uuid and business_id = e.business_id and owner_email_id = e.id for update;
  if j.id is null then raise exception 'NOT_FOUND'; end if;
  if j.status <> 'ready' or j.expires_at <= now() or not exists (select 1 from business_members m where m.business_id = j.business_id
       and m.user_id = j.requested_by and m.status = 'active' and m.role = 'owner') then
    raise exception 'NOT_READY';
  end if;
  -- the same email sent again (its first try got no answer) carries the same code: its link just lasts 24 hours from now
  insert into business_export_links as k (business_id, job_id, token_hash, expires_at) values (j.business_id, j.id, p_hash, v_until)
  on conflict (token_hash) do update set expires_at = excluded.expires_at where k.job_id = excluded.job_id;
  if not found then raise exception 'INVALID_INPUT'; end if;
  update business_export_jobs set expires_at = greatest(expires_at, v_until) where id = j.id;
  return jsonb_build_object('job', j.id, 'business', j.business_id, 'expires_at', v_until);
end $$;
revoke execute on function public.zella_export_link_mint(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_export_link_mint(uuid, text) to service_role;

-- server only (the export-link function, after the button is pressed): the files of the export a link was made for.
-- Unknown, another export's or another business's code, or a former owner: LINK_INVALID (one answer). The right code of the
-- owner who asked: LINK_EXPIRED after 24 hours, LINK_ENDED once the export has ended (D-368), so the page can say which
create or replace function public.zella_export_link_open(p_job uuid, p_hash text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k business_export_links; j business_export_jobs; v_paths jsonb;
begin
  if p_job is null or coalesce(p_hash, '') !~ '^[0-9a-f]{64}$' then raise exception 'LINK_INVALID'; end if;
  select * into k from business_export_links where token_hash = p_hash and job_id = p_job;
  if k.id is null then raise exception 'LINK_INVALID'; end if;
  select * into j from business_export_jobs where id = k.job_id and business_id = k.business_id;
  if j.id is null or not exists (select 1 from business_members m where m.business_id = j.business_id and m.user_id = j.requested_by
                                   and m.status = 'active' and m.role = 'owner') then
    raise exception 'LINK_INVALID';
  end if;
  if k.expires_at <= now() then raise exception 'LINK_EXPIRED'; end if;
  if j.status <> 'ready' or j.expires_at is null or j.expires_at <= now() then raise exception 'LINK_ENDED'; end if;
  select coalesce(jsonb_agg(p order by p), '[]'::jsonb) into v_paths from (
    select distinct p from (select j.manifest_path p union all select jsonb_array_elements_text(coalesce(j.progress -> 'parts', '[]'))) x
     where p like j.id::text || '/%') y;
  insert into audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (j.business_id, 'export.downloaded', 'business_export', j.id, jsonb_build_object('via', 'email_link', 'files', jsonb_array_length(v_paths)));
  return jsonb_build_object('business', j.business_name, 'expires_at', k.expires_at, 'paths', v_paths);
end $$;
revoke execute on function public.zella_export_link_open(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_export_link_open(uuid, text) to service_role;
-- the link hashes are secrets, so a business's export leaves them out: named in sql/zella_export_list.sql's
-- list of tables left out (D-185, F-18: every table with a business_id is in one of its two lists)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_export_left_out()');
  known constant jsonb := jsonb_build_object('5ccd91c7ae5c29c98d1f3147a3a3729c', '99e1f67b5e74632b79600f036950ddb3',
    '54d8b9985e8ab4a8df3bd9e401f1c05b', '1f396ffce4e6d2db9559f41c7259276c',
    'd9da95162b4eaafc473479e67ea216a1', '4e1474fad633b1a90b2790a0fc48496f', '2eafec2a063e8797985d36dfe751f32b', '6f736a8eca7d1ac2428de9605f6f6222');   -- as it is, after #700, after #267, after both
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_export_left_out() is missing (sql/zella_export_list.sql goes first)'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) x where x.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_export_left_out() is not a version this file was written for'; end if;
  d := replace(d, $o$'business_email_mailbox_links',$o$, $n$'business_email_mailbox_links', 'business_export_links',$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_export_left_out() definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_export_left_out() differs'; end if;
end $zdo$;
commit;
