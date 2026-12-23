-- Zella Voice: a dedicated receptionist for every business, step 2c part 1 (owner decision D-276, 9 Dec 2026; spec
-- docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §4.1, §4.2, §4.4, §7.2). Server-only records and
-- the switch; nothing here talks to Vapi, and nothing changes what a call gets.
--   business_assistants        one row per business: its saved Vapi assistant's lifecycle and sync state, the work item
--                              (ARC-4) the assistant-sync worker claims. Row security on, no member policy, only the two
--                              step sign in restrictive policy; no grant to anon or members, the server key reads only.
--   business_assistant_events  append only (an update, delete or truncate is refused for every role; only a business
--                              purge's cascade removes a business's events); codes and paths, never configuration
--                              text, values or a provider body (SEC-14).
--   Settings (recorded in zella_migration_settings, so the rollback removes only them; a value already there is kept):
--     dedicated_receptionist_live  false. Off = dry run: payloads are prepared and recorded, nothing is sent (§7.2).
--     dedicated_receptionist_scope {"mode":"pilot","business_ids":[]} (or {"mode":"all"}).
--     assistant_sync_per_minute    30, the platform-wide Vapi request rate for the worker (§3.6).
--   The switch is listed in live_switch_catalog (sql/zella_live_switches.sql, in production since 9 Dec 2026): two
--   people to turn it on, one to turn it off, like every listed switch. Where that table doesn't exist (a fresh
--   database), the row is skipped; apply this file again after that file to list it.
--   Both tables are listed in payment_stop_tables as not guarded ("server record": only the server key writes them).
--   zella_dedicated_receptionist_live()            server only: the switch.
--   zella_assistant_in_scope(business)             server only: the scope names the business (pilot list, or all).
--   zella_admin_dedicated_receptionist_scope(scope, reason)
--                                                  either Zella Voice owner (D-80, once sql/zella_platform_approvers.sql
--                                                  is applied; before it, role zella_owner) with two step sign in; one
--                                                  platform audit row (receptionist.scope_set: before, after, reason).
--                                                  NOT_ALLOWED, MFA_REQUIRED, BAD_INPUT, NOT_FOUND, REASON_REQUIRED.
--   zella_admin_business_assistant(business)       a Zella Voice admin with businesses.view and two step sign in: state,
--   zella_admin_business_assistant_events(business, before_id)
--                                                  times, attempts, the error code, the last 6 characters of the Vapi id;
--                                                  never the id, payload or hashes. Each read writes one platform audit
--                                                  row (receptionist.admin_viewed; TEN-6).
-- The queue functions (claim, dispatch, result, dirty marks) come in sql/zella_assistant_sync_queue.sql; call routing in
-- a later file. Read committed only, under the zella_schema_change lock; 3 second lock wait. Version guard: every
-- function absent or exactly this file's, and each table absent or this file's, otherwise VERSION_MISMATCH. Safe to run
-- twice. Needs the owner's approval before it is applied (NN-4). Verify: tests/dedicated_receptionist/run.sh.
-- Rollback: sql/rollback/zella_dedicated_receptionist_rollback.sql.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_dedicated_receptionist_live()', '640b34c815c70f34876dfa830651dbf2'),
      ('public.zella_assistant_in_scope(uuid)', '9f4003d032a5d96f44da156c71f16e44'),
      ('public.zella_admin_dedicated_receptionist_scope(jsonb,text)', '54dc4e50258aeb02960835e41a625163'),
      ('public.zella_admin_business_assistant(uuid)', '64b3b98c49a66d930c69ebaada47d97d'),
      ('public.zella_admin_business_assistant_events(uuid,bigint)', 'eace9e895925e2a1e6cf8d64c446b011'),
      ('public.zella_business_assistant_events_append_only()', '8243ecf0d399aa2d389d4afc6ca92c99'),
      ('public.zella_business_assistant_events_no_truncate()', '0406f55e5398e98ec57a6be2d3f9d8f3')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.business_assistants') is not null and coalesce(obj_description(to_regclass('public.business_assistants'), 'pg_class'), '') not like 'Zella Voice saved receptionist per business%' then
    raise exception 'VERSION_MISMATCH: a different business_assistants table already exists';
  end if;
  if to_regclass('public.business_assistant_events') is not null and coalesce(obj_description(to_regclass('public.business_assistant_events'), 'pg_class'), '') not like 'Zella Voice saved receptionist events%' then
    raise exception 'VERSION_MISMATCH: a different business_assistant_events table already exists';
  end if;
  if to_regclass('public.agent_config_versions') is null or to_regclass('public.payment_stop_tables') is null
     or to_regclass('public.zella_migration_settings') is null or to_regclass('public.platform_settings') is null
     or to_regprocedure('public.zella_admin_can(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_role()') is null or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: agent_config_versions, payment_stop_tables, zella_migration_settings, platform_settings or an admin helper is missing';
  end if;
end $$;

-- 1. the saved receptionist per business (§4.1). One row per business for now; per location later (§4.1).
create table if not exists public.business_assistants (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  provider text not null default 'vapi' check (provider in ('vapi')),
  vapi_assistant_id text check (vapi_assistant_id ~ '^[A-Za-z0-9_-]{1,200}$'),
  create_key uuid not null default gen_random_uuid(),
  lifecycle text not null default 'wanted' check (lifecycle in ('wanted', 'active', 'retired', 'deletion_queued', 'deleted')),
  sync text not null default 'pending' check (sync in ('in_sync', 'pending', 'claimed', 'sending', 'unknown', 'failed', 'dead_letter', 'drifted', 'dry_run')),
  desired_hash text,
  desired_generation bigint not null default 0 check (desired_generation >= 0),
  desired_version_id uuid references public.agent_config_versions (id) on delete set null,
  synced_hash text,
  synced_generation bigint not null default 0 check (synced_generation >= 0),
  synced_version_id uuid references public.agent_config_versions (id) on delete set null,
  synced_at timestamptz,
  synced_payload jsonb,
  echo_hash text,
  vapi_updated_at timestamptz,
  verified_at timestamptz,
  verify_due_at timestamptz,
  in_flight_generation bigint,
  in_flight_operation text check (in_flight_operation in ('create', 'update', 'verify', 'reconcile')),
  in_flight_hash text,
  in_flight_version_id uuid,
  in_flight_payload jsonb,
  claim_token uuid,
  claimed_at timestamptz,
  sent_at timestamptz,
  reconcile_reads smallint not null default 0 check (reconcile_reads >= 0),
  attempts integer not null default 0 check (attempts >= 0),
  next_attempt_at timestamptz not null default now(),
  last_error_code text check (last_error_code ~ '^[a-z0-9_]{1,40}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint business_assistants_business_id_key unique (business_id),
  constraint business_assistants_vapi_assistant_id_key unique (vapi_assistant_id),
  -- a worker holds the row exactly while it is claimed or sending (ARC-4)
  constraint business_assistants_claim_check check ((sync in ('claimed', 'sending')) = (claim_token is not null)),
  constraint business_assistants_active_id_check check (lifecycle <> 'active' or vapi_assistant_id is not null),
  constraint business_assistants_wanted_id_check check (lifecycle <> 'wanted' or vapi_assistant_id is null)
);
comment on table public.business_assistants is 'Zella Voice saved receptionist per business: the Vapi assistant''s lifecycle and sync state, the assistant-sync work item (sql/zella_dedicated_receptionist.sql, D-276)';
comment on column public.business_assistants.synced_payload is 'Exactly what Vapi holds (business configuration only); for repair and evidence, never returned to the browser';
comment on column public.business_assistants.last_error_code is 'A code such as vapi_422, never a provider body (SEC-14)';
create unique index if not exists business_assistants_claim_token_key on public.business_assistants (claim_token) where sync in ('claimed', 'sending');
create index if not exists business_assistants_queue_idx on public.business_assistants (sync, next_attempt_at) where lifecycle in ('wanted', 'active');
create index if not exists business_assistants_lifecycle_idx on public.business_assistants (lifecycle);
alter table public.business_assistants enable row level security;
revoke all on table public.business_assistants from public, anon, authenticated, service_role;
grant select on table public.business_assistants to service_role;
drop policy if exists zella_mfa_required on public.business_assistants;
create policy zella_mfa_required on public.business_assistants as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));

-- 2. its events, append only (§4.2)
create table if not exists public.business_assistant_events (
  id bigint generated always as identity primary key,
  business_id uuid not null references public.businesses (id) on delete cascade,
  assistant_row uuid,
  kind text not null check (kind in ('wanted', 'created', 'updated', 'skipped_same', 'verified', 'drift_found', 'drift_repaired', 'retired',
    'reactivated', 'deletion_queued', 'deleted', 'refused', 'lost', 'reconciled', 'deferred', 'dead_letter', 'requeued', 'dry_run')),
  generation bigint,
  hash text,
  http_status smallint check (http_status between 100 and 599),
  actor uuid,
  detail jsonb not null default '{}'::jsonb check (jsonb_typeof(detail) = 'object'),
  created_at timestamptz not null default now()
);
comment on table public.business_assistant_events is 'Zella Voice saved receptionist events, append only: codes and paths, never configuration text, values or a provider body (sql/zella_dedicated_receptionist.sql, D-276)';
create index if not exists business_assistant_events_business_idx on public.business_assistant_events (business_id, id desc);
create index if not exists business_assistant_events_recent_idx on public.business_assistant_events (created_at, kind);
alter table public.business_assistant_events enable row level security;
revoke all on table public.business_assistant_events from public, anon, authenticated, service_role;
grant select on table public.business_assistant_events to service_role;
drop policy if exists zella_mfa_required on public.business_assistant_events;
create policy zella_mfa_required on public.business_assistant_events as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));

CREATE OR REPLACE FUNCTION public.zella_business_assistant_events_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  -- a business purge's cascade is the only delete: the business row is already gone when it runs
  if tg_op = 'DELETE' and not exists (select 1 from public.businesses b where b.id = old.business_id) then
    return old;
  end if;
  raise exception 'APPEND_ONLY: business_assistant_events rows are never changed or deleted';
end $function$;
revoke all on function public.zella_business_assistant_events_append_only() from public, anon, authenticated, service_role;
drop trigger if exists zella_business_assistant_events_append_only_trg on public.business_assistant_events;
create trigger zella_business_assistant_events_append_only_trg before update or delete on public.business_assistant_events
  for each row execute function public.zella_business_assistant_events_append_only();

CREATE OR REPLACE FUNCTION public.zella_business_assistant_events_no_truncate()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  raise exception 'APPEND_ONLY: business_assistant_events is never truncated';
end $function$;
revoke all on function public.zella_business_assistant_events_no_truncate() from public, anon, authenticated, service_role;
drop trigger if exists zella_business_assistant_events_no_truncate_trg on public.business_assistant_events;
create trigger zella_business_assistant_events_no_truncate_trg before truncate on public.business_assistant_events
  for each statement execute function public.zella_business_assistant_events_no_truncate();

-- 3. listed for the payment stop's completeness check (R12b): server records, not guarded
insert into public.payment_stop_tables (table_name, guarded, why)
select t, false, 'server record: only the server key writes it (assistant-sync, sql/zella_dedicated_receptionist.sql)'
  from unnest(array['business_assistants', 'business_assistant_events']) t
 where not exists (select 1 from public.payment_stop_tables p where p.table_name = t);

-- 4. the switch (off), the scope and the rate, recorded so the rollback removes only them
with i as (
  insert into public.platform_settings (key, value) values
    ('dedicated_receptionist_live', 'false'::jsonb),
    ('dedicated_receptionist_scope', '{"mode": "pilot", "business_ids": []}'::jsonb),
    ('assistant_sync_per_minute', '30'::jsonb)
  on conflict (key) do nothing returning key)
insert into public.zella_migration_settings (migration, key) select 'zella_dedicated_receptionist', key from i on conflict do nothing;
do $$ begin
  if to_regclass('public.live_switch_catalog') is not null then
    execute 'insert into public.live_switch_catalog (key, sort) values (''dedicated_receptionist_live'', 180) on conflict (key) do nothing';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_dedicated_receptionist_live()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select s.value = 'true'::jsonb from public.platform_settings s where s.key = 'dedicated_receptionist_live'), false)
$function$;
revoke all on function public.zella_dedicated_receptionist_live() from public, anon, authenticated;
grant execute on function public.zella_dedicated_receptionist_live() to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_in_scope(p_business_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select case s.value ->> 'mode'
                            when 'all' then true
                            when 'pilot' then coalesce(s.value -> 'business_ids', '[]'::jsonb) ? p_business_id::text
                            else false end
                     from public.platform_settings s where s.key = 'dedicated_receptionist_scope'), false)
$function$;
revoke all on function public.zella_assistant_in_scope(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_in_scope(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_admin_dedicated_receptionist_scope(p_scope jsonb, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); v_owner boolean; v_old jsonb; v_new jsonb; v_ids jsonb; v_reason text; e jsonb; v_missing int;
begin
  if v_uid is null then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  -- either of the two Zella Voice owners (D-80) once sql/zella_platform_approvers.sql is applied, else role zella_owner
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    execute 'select public.zella_platform_approver_kind($1) in (''owner'', ''partner'')' into v_owner using v_uid;
  else
    v_owner := public.zella_admin_role() = 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  if p_scope is null or jsonb_typeof(p_scope) <> 'object' then raise exception 'BAD_INPUT' using detail = 'scope'; end if;
  if p_scope ->> 'mode' = 'all' and (select array_agg(k order by k) from jsonb_object_keys(p_scope) k) = array['mode'] then
    v_new := '{"mode": "all"}'::jsonb;
  elsif p_scope ->> 'mode' = 'pilot' and (select array_agg(k order by k) from jsonb_object_keys(p_scope) k) = array['business_ids', 'mode']
        and jsonb_typeof(p_scope -> 'business_ids') = 'array' and jsonb_array_length(p_scope -> 'business_ids') <= 100 then
    for e in select x from jsonb_array_elements(p_scope -> 'business_ids') x loop
      if jsonb_typeof(e) <> 'string' or (e #>> '{}') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
        raise exception 'BAD_INPUT' using detail = 'business_ids';
      end if;
    end loop;
    -- each business once, in the order given
    select coalesce(jsonb_agg(to_jsonb(id::text) order by n), '[]'::jsonb) into v_ids
      from (select (x #>> '{}')::uuid id, min(o) n from jsonb_array_elements(p_scope -> 'business_ids') with ordinality t(x, o) group by 1) d;
    select count(*) into v_missing from jsonb_array_elements_text(v_ids) x where not exists (select 1 from public.businesses b where b.id = x::uuid);
    if v_missing > 0 then raise exception 'NOT_FOUND' using detail = 'business_ids'; end if;
    v_new := jsonb_build_object('mode', 'pilot', 'business_ids', v_ids);
  else
    raise exception 'BAD_INPUT' using detail = 'scope';
  end if;
  v_reason := public.zella_admin_reason(p_reason);
  select s.value into v_old from public.platform_settings s where s.key = 'dedicated_receptionist_scope' for update;
  if not found then raise exception 'NOT_FOUND' using detail = 'dedicated_receptionist_scope'; end if;
  update public.platform_settings set value = v_new, updated_at = now() where key = 'dedicated_receptionist_scope';
  -- a platform audit row: no business, so no member reads it
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_uid, 'receptionist.scope_set', 'platform_setting', null,
          jsonb_build_object('scope', v_old), jsonb_build_object('scope', v_new, 'reason', v_reason));
  return jsonb_build_object('scope', v_new, 'previous', v_old);
end $function$;
revoke all on function public.zella_admin_dedicated_receptionist_scope(jsonb, text) from public, anon;
grant execute on function public.zella_admin_dedicated_receptionist_scope(jsonb, text) to authenticated;

CREATE OR REPLACE FUNCTION public.zella_admin_business_assistant(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); r public.business_assistants;
begin
  if v_uid is null or not public.zella_admin_can('businesses.view') then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  if not exists (select 1 from public.businesses b where b.id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  select * into r from public.business_assistants a where a.business_id = p_business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_uid, 'receptionist.admin_viewed', 'business', p_business_id, null, jsonb_build_object('read', 'state'));
  -- codes, times and the id's last 6 characters only: never the id, payload or hashes (SEC-14, §4.4)
  return jsonb_build_object('business_id', p_business_id, 'exists', r.id is not null,
    'lifecycle', r.lifecycle, 'sync', r.sync, 'desired_generation', r.desired_generation, 'synced_generation', r.synced_generation,
    'synced_at', r.synced_at, 'verified_at', r.verified_at, 'attempts', r.attempts, 'next_attempt_at', r.next_attempt_at,
    'last_error_code', r.last_error_code, 'vapi_id_tail', right(r.vapi_assistant_id, 6), 'updated_at', r.updated_at,
    'in_scope', public.zella_assistant_in_scope(p_business_id), 'switch_on', public.zella_dedicated_receptionist_live());
end $function$;
revoke all on function public.zella_admin_business_assistant(uuid) from public, anon;
grant execute on function public.zella_admin_business_assistant(uuid) to authenticated;

CREATE OR REPLACE FUNCTION public.zella_admin_business_assistant_events(p_business_id uuid, p_before_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := auth.uid(); v_events jsonb; v_last bigint; v_n int;
begin
  if v_uid is null or not public.zella_admin_can('businesses.view') then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  if not exists (select 1 from public.businesses b where b.id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'generation', e.generation, 'http_status', e.http_status,
                                               'by_person', e.actor is not null, 'detail', e.detail, 'created_at', e.created_at) order by e.id desc), '[]'::jsonb),
         min(e.id), count(*)
    into v_events, v_last, v_n
    from (select * from public.business_assistant_events x
           where x.business_id = p_business_id and (p_before_id is null or x.id < p_before_id)
           order by x.id desc limit 50) e;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_uid, 'receptionist.admin_viewed', 'business', p_business_id, null, jsonb_build_object('read', 'events', 'before_id', p_before_id));
  return jsonb_build_object('business_id', p_business_id, 'events', v_events,
    'next_before_id', case when v_n = 50 and exists (select 1 from public.business_assistant_events x where x.business_id = p_business_id and x.id < v_last) then v_last end);
end $function$;
revoke all on function public.zella_admin_business_assistant_events(uuid, bigint) from public, anon;
grant execute on function public.zella_admin_business_assistant_events(uuid, bigint) to authenticated;

commit;
