-- Zella Voice: kill switches that switch, and a per-business "message only" mode (owner decisions D2 and R2,
-- 2 Dec 2026; docs/admin/ADMIN_GAPS.md #6; reviews/gaps-C-operations.md OP-1, gaps-B-configuration.md AI-3; rules INC-1,
-- ARC-8, NN-3). Before this file the live switches were read only in the admin ("switched on at go live") and nothing
-- could take one business's receptionist down to taking messages.
--   1. live_switch_catalog: the platform's live switches (platform_settings keys) that the admin can turn off and ask to
--      turn on, in one list. payments_live (zella_payments_switch also runs the billing job) and retention_purge_enabled
--      (owner only, from Data retention) keep their own paths and are not listed.
--   2. business_message_only: a business listed here is in "message only" mode. Its receptionist answers and takes
--      messages, books nothing and changes nothing (zella_setup_disabled_tools also lists check_availability,
--      book_appointment, reschedule_appointment, cancel_appointment, update_caller and request_follow_up), and nothing
--      goes out to its customers: zella_prepare_sms and zella_prepare_email refuse with reason message_only,
--      zella_claim_callbacks puts a due automatic callback to needs_review (a person calls back) and
--      zella_claim_followup_calls skips a due follow up call (outcome message_only). Emergencies, transfers and
--      messages work as before. zella_message_only(business) is the one check.
--   3. Turning OFF (a platform switch off, or a business into message only) is one person: an admin with
--      platform.configure or platform.on_call, a typed confirm word OFF and a reason (INC-1: contain first). Audited
--      (platform.live_switch_off, business.message_only_on). An open request to turn the same switch on is cancelled,
--      also when the switch already was off.
--   4. Turning ON (a platform switch on, or a business back to full service) is two people (R2): a request with a
--      reason from an admin with platform.configure, then an approval from an approver (zella_actor_is_approver: an
--      owner or an approving admin) who did not ask, with the typed word ON. Applied in the same transaction; a request
--      is open for 2 days. Audited (platform.live_switch_on_requested, platform.live_switch_on, business.message_only_off,
--      platform.live_switch_request_rejected, platform.live_switch_request_cancelled).
--   5. A guard on platform_settings: a write the API roles (service_role, authenticated, anon, authenticator) send
--      straight to a catalog switch can't turn it on, nor delete it (SECOND_PERSON_REQUIRED). Turning one off directly
--      still works (off is always safe), as the spam automation page does. A Zella Voice owner working directly in the
--      database at go live is not blocked; zella_audit_privileged still records it.
-- The five functions changed in place (zella_setup_disabled_tools, zella_prepare_sms, zella_prepare_email,
-- zella_claim_callbacks, zella_claim_followup_calls) get one added check each; nothing else in them changes. Each is
-- archived first (zella_function_archive) and must be production's version (md5 read from the isolated copy of
-- production on 2 Dec 2026) or already this file's, otherwise VERSION_MISMATCH. zella_prepare_email may also be the
-- version sql/zella_email_action_buttons.sql leaves (ee7dbc4c..., before this file in docs/admin/deploy-order.txt;
-- added 5 Dec 2026): the same check goes in, on a line those files don't change. No switch changes when this file runs.
-- zella_prepare_sms may also be #727's (sql/zella_sms_stop_line.sql, which deploys first, owner decision D-258,
-- 7 Dec 2026): exact pairs, production's 8d7704f5 becomes d4d29b8c and #727's a5e0c67e becomes 4724dbb5, which is
-- exactly what #727 makes of this file's version, so both orders end in the same function; each result is checked
-- after the edit. #727's rollback refuses while this file sits on top (roll this one back first).
-- Needs sql/zella_admin_access_safety.sql (zella_actor_is_approver). Verify: tests/live_switches/run.sh.
-- Rollback: sql/rollback/zella_live_switches_rollback.sql. Safe to run twice.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings is read on the voice path (zella_vapi_authenticate, zella_assistant_for_call, zella_call_config):
-- every lock below waits at most 5 seconds; when the table is busy the file fails, changing nothing, and is run again
-- when quiet (SCL-4, REL-3; the backend review of #730, as sql/zella_sms_stop_line.sql does)
set local lock_timeout = '5s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_message_only(uuid)": "176ea134ef1067b01619d89c5ff4decd",
    "public.zella_live_switch_guard()": "d32c013132b9b33763ee632ccda26823",
    "public.zella_live_switch_off(uuid,text,uuid,text,text)": "8244d5d1f3edeb9d5d134761da49ae44",
    "public.zella_live_switch_request_on(uuid,text,uuid,text)": "8ade1352b4f6aa5de1577458acc2d44a",
    "public.zella_live_switch_decide(uuid,uuid,boolean,text,text)": "7460bd96b11a0954306e0df84f77d388",
    "public.zella_live_switch_cancel(uuid,uuid)": "3566b95321285bc87f0ed60094f0916a",
    "public.zella_live_switches(uuid)": "3c816a7b46f8f6ded74516cff2f16c92",
    "public.zella_live_switch_lock(text,uuid)": "8da0771cd24d5246589e3ffaf56e6176"
  }';
begin
  if to_regprocedure('public.zella_actor_is_approver(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_admin_access_safety.sql first)';
  end if;
  if to_regclass('public.live_switch_requests') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.live_switch_requests') and objsubid = 0 and description like 'Zella Voice requests to turn a live switch on%') then
    raise exception 'VERSION_MISMATCH: a different live_switch_requests table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1
create table if not exists public.live_switch_catalog (
  key text primary key check (key ~ '^[a-z0-9_]+_(live|enabled)$'),
  sort smallint not null default 100
);
comment on table public.live_switch_catalog is 'Zella Voice live switches the admin turns off and asks to turn on (sql/zella_live_switches.sql)';
alter table public.live_switch_catalog enable row level security;
revoke all on table public.live_switch_catalog from public, anon, authenticated, service_role;
grant select on table public.live_switch_catalog to service_role;
insert into public.live_switch_catalog (key, sort) values
  ('sms_live', 10), ('email_live', 20), ('calls_live', 30), ('n8n_dispatch_enabled', 40), ('provider_checks_live', 50),
  ('call_intel_live', 60), ('knowledge_ai_live', 70), ('reviews_live', 80), ('review_ai_live', 90), ('spam_workflow_live', 100),
  ('spam_ai_live', 110), ('calendar_sync_live', 120), ('call_reconcile_live', 130), ('website_crawl_live', 140),
  ('voice_samples_live', 150), ('vapi_deletion_live', 160), ('number_orders_enabled', 170)
on conflict (key) do nothing;

-- 2
create table if not exists public.business_message_only (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  set_by uuid not null,
  set_at timestamptz not null default now()
);
comment on table public.business_message_only is 'Zella Voice businesses whose receptionist only takes messages (sql/zella_live_switches.sql)';
alter table public.business_message_only enable row level security;
revoke all on table public.business_message_only from public, anon, authenticated, service_role;
grant select on table public.business_message_only to service_role;

create table if not exists public.live_switch_requests (
  id uuid primary key default gen_random_uuid(),
  switch_key text not null,
  business_id uuid references public.businesses (id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  status text not null default 'requested' check (status in ('requested', 'applied', 'rejected', 'cancelled', 'expired')),
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text check (decision_reason is null or length(decision_reason) <= 300),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '2 days',
  constraint live_switch_requests_scope check ((switch_key = 'full_service') = (business_id is not null))
);
comment on table public.live_switch_requests is 'Zella Voice requests to turn a live switch on, or a business back to full service, for a second person (sql/zella_live_switches.sql)';
create unique index if not exists live_switch_requests_one_open on public.live_switch_requests (switch_key, coalesce(business_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status = 'requested';
create index if not exists live_switch_requests_recent_idx on public.live_switch_requests (created_at desc);
create index if not exists live_switch_requests_business_idx on public.live_switch_requests (business_id) where business_id is not null;
alter table public.live_switch_requests enable row level security;
revoke all on table public.live_switch_requests from public, anon, authenticated, service_role;
grant select on table public.live_switch_requests to service_role;

create or replace function public.zella_message_only(p_business uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.business_message_only where business_id = p_business);
$$;

-- 5
create or replace function public.zella_live_switch_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('service_role', 'authenticated', 'anon', 'authenticator') then return coalesce(new, old); end if;
  -- both keys: a listed switch renamed to an unlisted key is still a listed switch
  if not exists (select 1 from public.live_switch_catalog where key in (new.key, old.key)) then return coalesce(new, old); end if;
  if tg_op = 'DELETE' or (tg_op = 'UPDATE' and new.key is distinct from old.key)
     or (new.value = 'true'::jsonb and (tg_op = 'INSERT' or old.value is distinct from 'true'::jsonb)) then
    raise exception 'SECOND_PERSON_REQUIRED: a live switch is turned on only through a request and a second person''s approval';
  end if;
  return new;
end $$;
-- replaced in place (SHARE ROW EXCLUSIVE: readers of platform_settings never wait), never dropped and made again
create or replace trigger zella_live_switch_guard before insert or update or delete on public.platform_settings
  for each row execute function public.zella_live_switch_guard();

-- one lock per switch (or per business's full service), taken before anything about it is read: switching off,
-- asking and approving queue on it, also when the setting row or the business's message only row doesn't exist yet
-- (review 6182355085: no deadlock between off and approval, and an off never reports off while an approval turns it on)
create or replace function public.zella_live_switch_lock(p_key text, p_business uuid)
returns void language sql security definer set search_path = public as $$
  select pg_advisory_xact_lock(hashtextextended('zella_live_switch:' || coalesce(p_key, '') || ':' || coalesce(p_business::text, ''), 0));
$$;

-- 3
create or replace function public.zella_live_switch_off(p_actor uuid, p_key text, p_business uuid, p_confirm text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_was jsonb; v_cancelled integer; v_changed boolean;
begin
  if not (public.zella_actor_can(p_actor, 'platform.configure') or public.zella_actor_can(p_actor, 'platform.on_call')) then raise exception 'NOT_ALLOWED'; end if;
  if upper(btrim(coalesce(p_confirm, ''))) <> 'OFF' then raise exception 'CONFIRM_MISMATCH'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  perform public.zella_live_switch_lock(p_key, p_business);
  if p_business is not null then
    if p_key is distinct from 'full_service' then raise exception 'UNKNOWN_SWITCH'; end if;
    if not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
    insert into public.business_message_only (business_id, reason, set_by) values (p_business, v_reason, p_actor) on conflict (business_id) do nothing;
    v_changed := found;
    -- an open request to return it to full service is cancelled even when it already was in message only
    -- cut to the column's 300 characters: a long reason never stops a switch off (review 6182355085)
    update public.live_switch_requests set status = 'cancelled', decided_by = p_actor, decided_at = now(), decision_reason = left('Switched off: ' || v_reason, 300)
     where switch_key = 'full_service' and business_id = p_business and status = 'requested';
    get diagnostics v_cancelled = row_count;
    if not v_changed then
      return jsonb_build_object('key', p_key, 'business_id', p_business, 'on', false, 'changed', false, 'requests_cancelled', v_cancelled);
    end if;
    perform public.zella_actor_audit(p_actor, 'business.message_only_on', 'business', p_business, p_business,
      jsonb_build_object('message_only', false), jsonb_build_object('message_only', true, 'reason', v_reason));
    return jsonb_build_object('key', p_key, 'business_id', p_business, 'on', false, 'changed', true, 'requests_cancelled', v_cancelled);
  end if;
  if not exists (select 1 from public.live_switch_catalog where key = p_key) then raise exception 'UNKNOWN_SWITCH'; end if;
  select value into v_was from public.platform_settings where key = p_key for update;
  -- an open request to turn it on is cancelled even when the switch already is off
  update public.live_switch_requests set status = 'cancelled', decided_by = p_actor, decided_at = now(), decision_reason = left('Switched off: ' || v_reason, 300)
   where switch_key = p_key and business_id is null and status = 'requested';
  get diagnostics v_cancelled = row_count;
  if v_was is distinct from 'true'::jsonb then return jsonb_build_object('key', p_key, 'on', false, 'changed', false, 'requests_cancelled', v_cancelled); end if;
  update public.platform_settings set value = 'false'::jsonb, updated_at = now() where key = p_key;
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_off', 'platform_setting', null, null,
    jsonb_build_object('key', p_key, 'value', true), jsonb_build_object('key', p_key, 'value', false, 'reason', v_reason));
  return jsonb_build_object('key', p_key, 'on', false, 'changed', true, 'requests_cancelled', v_cancelled);
end $$;

-- 4
create or replace function public.zella_live_switch_request_on(p_actor uuid, p_key text, p_business uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reason text; v_id uuid;
begin
  if not public.zella_actor_can(p_actor, 'platform.configure') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  perform public.zella_live_switch_lock(p_key, p_business);
  -- the requests table first, as the rollback takes it: a rollback in flight finishes first and this request then finds
  -- the switch list gone (NOT_INSTALLED, nothing written); a rollback that comes after waits for this request and refuses
  lock table public.live_switch_requests in row exclusive mode;
  if to_regclass('public.live_switch_catalog') is null or to_regclass('public.business_message_only') is null then raise exception 'NOT_INSTALLED'; end if;
  if p_business is not null then
    if p_key is distinct from 'full_service' then raise exception 'UNKNOWN_SWITCH'; end if;
    if not public.zella_message_only(p_business) then raise exception 'ALREADY_ON'; end if;
  else
    if not exists (select 1 from public.live_switch_catalog where key = p_key) then raise exception 'UNKNOWN_SWITCH'; end if;
    if (select value from public.platform_settings where key = p_key) = 'true'::jsonb then raise exception 'ALREADY_ON'; end if;
  end if;
  update public.live_switch_requests set status = 'expired'
   where switch_key = p_key and business_id is not distinct from p_business and status = 'requested' and expires_at < now();
  if exists (select 1 from public.live_switch_requests where switch_key = p_key and business_id is not distinct from p_business and status = 'requested') then
    raise exception 'REQUEST_OPEN';
  end if;
  insert into public.live_switch_requests (switch_key, business_id, reason, requested_by) values (p_key, p_business, v_reason, p_actor) returning id into v_id;
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_on_requested', 'live_switch_request', v_id, p_business, null,
    jsonb_build_object('key', p_key, 'reason', v_reason));
  return v_id;
end $$;

create or replace function public.zella_live_switch_decide(p_actor uuid, p_id uuid, p_approve boolean, p_confirm text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.live_switch_requests; v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
begin
  if not public.zella_actor_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  -- the switch's lock first (the one switching off takes), then the request, read again under it
  select * into r from public.live_switch_requests where id = p_id;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- Hold the actor's row through the decision so access updates must wait for it to finish. Taken before the switch's
  -- lock, so a revocation in flight is waited for without holding up a switch off (review 6194568225).
  perform 1 from public.platform_admins where user_id = p_actor for share;
  if not found or not public.zella_actor_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  perform public.zella_live_switch_lock(r.switch_key, r.business_id);
  select * into r from public.live_switch_requests where id = p_id for update;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if r.requested_by = p_actor then raise exception 'OWN_REQUEST'; end if;
  if r.expires_at <= clock_timestamp() then   -- the moment of the decision, after the locks (not the call's start)
    update public.live_switch_requests set status = 'expired' where id = r.id;
    return jsonb_build_object('id', r.id, 'status', 'expired');
  end if;
  if not p_approve then
    v_reason := public.zella_admin_reason(p_reason);
    update public.live_switch_requests set status = 'rejected', decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
    perform public.zella_actor_audit(p_actor, 'platform.live_switch_request_rejected', 'live_switch_request', r.id, r.business_id, null,
      jsonb_build_object('key', r.switch_key, 'reason', v_reason));
    return jsonb_build_object('id', r.id, 'status', 'rejected', 'key', r.switch_key, 'business_id', r.business_id);
  end if;
  if upper(btrim(coalesce(p_confirm, ''))) <> 'ON' then raise exception 'CONFIRM_MISMATCH'; end if;
  if r.business_id is not null then
    delete from public.business_message_only where business_id = r.business_id;
    perform public.zella_actor_audit(p_actor, 'business.message_only_off', 'business', r.business_id, r.business_id,
      jsonb_build_object('message_only', true), jsonb_build_object('message_only', false, 'request', r.id, 'requested_by', r.requested_by, 'reason', v_reason));
  else
    insert into public.platform_settings (key, value, updated_at) values (r.switch_key, 'true'::jsonb, now())
    on conflict (key) do update set value = 'true'::jsonb, updated_at = now();
    perform public.zella_actor_audit(p_actor, 'platform.live_switch_on', 'platform_setting', null, null,
      jsonb_build_object('key', r.switch_key, 'value', false),
      jsonb_build_object('key', r.switch_key, 'value', true, 'request', r.id, 'requested_by', r.requested_by, 'reason', v_reason));
  end if;
  update public.live_switch_requests set status = 'applied', decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
  return jsonb_build_object('id', r.id, 'status', 'applied', 'key', r.switch_key, 'business_id', r.business_id);
end $$;

create or replace function public.zella_live_switch_cancel(p_actor uuid, p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare r public.live_switch_requests;
begin
  select * into r from public.live_switch_requests where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- null safe: no actor (or an unknown one) is never the requester and never an approver, so it is refused
  if r.requested_by is distinct from p_actor and not coalesce(public.zella_actor_is_approver(p_actor), false) then raise exception 'NOT_ALLOWED'; end if;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  update public.live_switch_requests set status = 'cancelled', decided_by = p_actor, decided_at = now() where id = r.id;
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_request_cancelled', 'live_switch_request', r.id, r.business_id, null,
    jsonb_build_object('key', r.switch_key));
  return 'cancelled';
end $$;

-- What the Live switches page reads: every catalog switch with its state, the businesses in message only, open
-- requests and the last 20 decided, and what this admin may do. businesses.view.
create or replace function public.zella_live_switches(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_actor_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    'can_turn_off', public.zella_actor_can(p_actor, 'platform.configure') or public.zella_actor_can(p_actor, 'platform.on_call'),
    'can_request', public.zella_actor_can(p_actor, 'platform.configure'),
    'approver', v_approver,
    'switches', coalesce((select jsonb_agg(jsonb_build_object('key', c.key, 'on', s.value = 'true'::jsonb, 'set', s.key is not null, 'updated_at', s.updated_at)
                                           order by c.sort, c.key)
                          from public.live_switch_catalog c left join public.platform_settings s on s.key = c.key), '[]'::jsonb),
    'message_only', coalesce((select jsonb_agg(jsonb_build_object('business_id', m.business_id, 'business_name', b.name, 'reason', m.reason, 'since', m.set_at,
                                  'set_by_email', (select u.email from auth.users u where u.id = m.set_by)) order by m.set_at desc)
                              from public.business_message_only m join public.businesses b on b.id = m.business_id), '[]'::jsonb),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'key', r.switch_key, 'business_id', r.business_id,
                              'business_name', (select b.name from public.businesses b where b.id = r.business_id), 'reason', r.reason,
                              'status', case when r.status = 'requested' and r.expires_at < now() then 'expired' else r.status end,
                              'requested_by_email', (select u.email from auth.users u where u.id = r.requested_by),
                              'decided_by_email', (select u.email from auth.users u where u.id = r.decided_by), 'decision_reason', r.decision_reason,
                              'created_at', r.created_at, 'decided_at', r.decided_at, 'expires_at', r.expires_at, 'mine', r.requested_by = p_actor,
                              'can_decide', v_approver and r.status = 'requested' and r.expires_at >= now() and r.requested_by <> p_actor)
                            order by (r.status = 'requested') desc, case when r.status = 'requested' then r.created_at end, coalesce(r.decided_at, r.created_at) desc)
                          from (select * from public.live_switch_requests where status = 'requested'
                                union all
                                (select * from public.live_switch_requests where status <> 'requested' order by coalesce(decided_at, created_at) desc limit 20)) r), '[]'::jsonb));
end $$;

-- 2: the message only check in five existing functions (one added check each)
do $$
declare f record; d text; n integer; i integer;
begin
  for f in select * from (values
      ('public.zella_setup_disabled_tools(uuid)', array['6db5d471c7e40da81df91ba87cbc1996'], array['df490dd97f8bd4259f861f43e55602ff'],
       $a$    union all select 'cancel_appointment' where r.j ->> 'can_cancel' = 'false') x;$a$,
       $b$    union all select 'cancel_appointment' where r.j ->> 'can_cancel' = 'false'
    union select m from (values ('check_availability'), ('book_appointment'), ('reschedule_appointment'), ('cancel_appointment'), ('update_caller'), ('request_follow_up')) v(m)
     where public.zella_message_only(p_business_id)) x;   /* zella_live_switches: message only */$b$),
      -- production's, or #727's (sql/zella_sms_stop_line.sql on production's, a5e0c67e; owner decision D-258): the same one
      -- check added to either, so the result on #727's is exactly #727's on this file's (4724dbb5), whichever came first
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', array['8d7704f5f3400e7242fe00caede48b90', 'a5e0c67e3eb9bcaa1ad88f13380860f0'],
       array['d4d29b8c4ae326b01873024e20180de1', '4724dbb5adca331d7074fdfdd2b59f17'],
       $a$  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then$a$,
       $b$  if public.zella_message_only(p_business_id) then return jsonb_build_object('allowed', false, 'reason', 'message_only', 'live', v_live); end if;   /* zella_live_switches */
  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then$b$),
      -- production's; and as sql/zella_email_action_buttons.sql leaves it, which comes first in docs/admin/deploy-order.txt
      ('public.zella_prepare_email(uuid,uuid,text,jsonb,text)', array['4e6e89a857b1e3ce073808b3dc4cab32', 'ee7dbc4c20c663f4d72c8abfaecca8de'],
       array['7e84a439c90b9ef1733638854c756d6f', '4e9eeb46d66f80238c3f1c20481fc066'],
       $a$  if not (public.zella_message_gate(p_business_id, 'email', p_template_key) ->> 'allow')::boolean then$a$,
       $b$  if public.zella_message_only(p_business_id) then return jsonb_build_object('allowed', false, 'reason', 'message_only', 'live', v_live); end if;   /* zella_live_switches */
  if not (public.zella_message_gate(p_business_id, 'email', p_template_key) ->> 'allow')::boolean then$b$),
      ('public.zella_claim_callbacks(integer)', array['f461b104451734eb97ab673d9dcce9e0'], array['0852ba59a692af5bcaf267f21e2655ed'],
       $a$    v_next := public.zella_next_call_time(now(), v_biz.tz);$a$,
       $b$    if public.zella_message_only(v_cb.business_id) then   /* zella_live_switches: a person calls back (after do not call) */
      update public.callbacks set status = 'needs_review', outcome = 'message_only', updated_at = now() where id = v_cb.id; continue;
    end if;
    v_next := public.zella_next_call_time(now(), v_biz.tz);$b$),
      ('public.zella_claim_followup_calls(integer,text[])', array['d9c7b21d02cc49765aadeea1a54a2a4d'], array['7fb3dfcf27bb757119632a36cc8a5a4e'],
       $a$    if v_cust.id is null or not public.zella_can_contact(v_task.business_id, v_task.customer_id, 'call', v_purpose)$a$,
       $b$    if public.zella_message_only(v_task.business_id) then   /* zella_live_switches */
      update public.followup_tasks set status = 'skipped', outcome = 'message_only', completed_at = now(), updated_at = now() where id = v_task.id;
      continue;
    end if;
    if v_cust.id is null or not public.zella_can_contact(v_task.business_id, v_task.customer_id, 'call', v_purpose)$b$)
    ) x(sig, md5_before, md5_after, anchor, replacement) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = any (f.md5_after) then continue; end if;   -- already this file's version
    i := array_position(f.md5_before, md5(d));   -- exact pairs: the n-th version accepted becomes the n-th result
    if i is null then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', f.sig; end if;
    n := (length(d) - length(replace(d, f.anchor, ''))) / length(f.anchor);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % has its anchor % times, expected once', f.sig, n; end if;
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_live_switches' and a.signature = f.sig and a.definition_md5 <> md5(d)) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', f.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_live_switches', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute replace(d, f.anchor, f.replacement);
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.md5_after[i] then
      raise exception 'VERSION_MISMATCH: % did not become this file''s version; nothing changed', f.sig;
    end if;
  end loop;
end $$;

revoke all on function public.zella_live_switch_lock(text, uuid) from public, anon, authenticated, service_role;
revoke all on function public.zella_message_only(uuid), public.zella_live_switch_guard(), public.zella_live_switch_off(uuid, text, uuid, text, text),
  public.zella_live_switch_request_on(uuid, text, uuid, text), public.zella_live_switch_decide(uuid, uuid, boolean, text, text),
  public.zella_live_switch_cancel(uuid, uuid), public.zella_live_switches(uuid) from public, anon, authenticated;
grant execute on function public.zella_message_only(uuid), public.zella_live_switch_off(uuid, text, uuid, text, text),
  public.zella_live_switch_request_on(uuid, text, uuid, text), public.zella_live_switch_decide(uuid, uuid, boolean, text, text),
  public.zella_live_switch_cancel(uuid, uuid), public.zella_live_switches(uuid) to service_role;

commit;
