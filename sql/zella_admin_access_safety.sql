-- Zella Voice: safer admin access (owner decisions C2 and R1, 2 Dec 2026; docs/admin/ADMIN_GAPS.md #5 and #14;
-- reviews/gaps-C-operations.md SE-2 and SE-3; rules SEC-17, SEC-18, DEC-1).
-- Before this file a new platform admin was a Super admin unless the inviter chose otherwise (the column default and
-- the invite form), Super admin needed no reason, and one owner alone could make someone a Zella Voice owner or change
-- what every restricted role may do.
--   1. platform_admins.role now defaults to read_only_admin (a new admin starts read only, C2).
--   2. platform_admins.can_approve (default false): an "approving admin" (R1). Only a Zella Voice owner sets it, through
--      zella_admin_access_set, audited (admin.approver_changed). zella_actor_is_approver(actor) is true for an active
--      owner, or an active admin with can_approve.
--   3. zella_admin_access_set(actor, target, role, active, reason, can_approve, expect_role, expect_active): the one way
--      the server adds an admin or changes their role or access. Owner only, never on their own account. Super admin
--      needs a typed reason (3 to 300 characters), recorded in the audit (admin.super_admin_granted). The owner role is
--      never granted here (SECOND_PERSON_REQUIRED). STALE when the row is not the one the owner saw.
--   4. platform_access_requests: a request for a second person, kind owner_role (make an active admin a Zella Voice
--      owner) or role_permissions (replace what one restricted role may do). Server only (row security on, no
--      policies, no writes granted). zella_access_request (owner, with a reason), zella_access_decide (an approver who
--      is neither the requester nor the person the request is about; approving applies it in the same transaction;
--      rejecting needs a reason; a request is open for 7 days), zella_access_cancel (the requester or an owner) and
--      zella_access_requests (security.view or an approver: open requests and the last 20 decided). Every step is audited.
--   5. Guards: a write that the API roles (service_role, authenticated, anon, authenticator) send straight to
--      platform_admins can't grant the owner role (SECOND_PERSON_REQUIRED), grant Super admin (REASON_REQUIRED) or
--      change can_approve (OWNER_FUNCTION_REQUIRED); one straight to platform_role_permissions is refused
--      (SECOND_PERSON_REQUIRED). The functions above run as the database owner, so they pass. A Zella Voice owner working
--      directly in the database (break glass) is not blocked; zella_audit_privileged still records it.
-- Who can do what after this file: a Zella Voice owner adds admins and changes roles (not the owner role) alone; the
-- owner role and the permission matrix need an owner's request plus an approver's yes. Nothing else changes.
-- Verify: tests/admin_access_safety/run.sh. Rollback: sql/rollback/zella_admin_access_safety_rollback.sql.
-- Each new function must be absent or exactly this file's version, otherwise VERSION_MISMATCH. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_actor_is_approver(uuid)": "f255e089602bf18745a4d0a2a5deae90",
    "public.zella_admin_access_guard()": "a65b10b660c494d59ee9fc6ffc834ecb",
    "public.zella_role_permissions_guard()": "1b6cfbc127b29fea1f732e3d8a64ece6",
    "public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)": "97ecd4a86bba3e36992d08098f7d8e04",
    "public.zella_access_request(uuid,text,uuid,text,text[],text)": "0399c5934496373a09f3c3557582c077",
    "public.zella_access_decide(uuid,uuid,boolean,text)": "b3d7d677a5b5018dcf6e9399d29caade",
    "public.zella_access_cancel(uuid,uuid)": "0d9a183ff690938e2ef1fc8edc9208e5",
    "public.zella_access_requests(uuid)": "0a96038ccb5755f10e31f805aa0a3adc"
  }';
begin
  if to_regprocedure('public.zella_actor_role(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_admin_reason(text)') is null or to_regclass('public.platform_admins') is null
     or to_regclass('public.platform_role_permissions') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regclass('public.platform_access_requests') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.platform_access_requests') and objsubid = 0
          and description like 'Zella Voice requests for a second person%') then
    raise exception 'VERSION_MISMATCH: a different platform_access_requests table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1 and 2
alter table public.platform_admins alter column role set default 'read_only_admin';
alter table public.platform_admins add column if not exists can_approve boolean not null default false;
comment on column public.platform_admins.can_approve is 'An approving admin (owner decision R1): set only by a Zella Voice owner (zella_admin_access_set)';

-- 4
create table if not exists public.platform_access_requests (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('owner_role', 'role_permissions')),
  target_user uuid,
  target_role text,
  permissions text[],
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  status text not null default 'requested' check (status in ('requested', 'applied', 'rejected', 'cancelled', 'expired')),
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text check (decision_reason is null or length(decision_reason) <= 300),
  before_value jsonb,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  constraint platform_access_requests_shape check (
    (kind = 'owner_role' and target_user is not null and target_role is null and permissions is null)
    or (kind = 'role_permissions' and target_user is null and target_role is not null and permissions is not null))
);
comment on table public.platform_access_requests is 'Zella Voice requests for a second person: the owner role and the permission matrix (sql/zella_admin_access_safety.sql)';
create unique index if not exists platform_access_requests_one_open on public.platform_access_requests (kind, coalesce(target_user::text, target_role))
  where status = 'requested';
create index if not exists platform_access_requests_recent_idx on public.platform_access_requests (created_at desc);
alter table public.platform_access_requests enable row level security;
revoke all on table public.platform_access_requests from public, anon, authenticated, service_role;
grant select on table public.platform_access_requests to service_role;   -- every write goes through the functions

create or replace function public.zella_actor_is_approver(p_actor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select pa.role = 'zella_owner' or pa.can_approve from public.platform_admins pa where pa.user_id = p_actor and pa.is_active), false);
$$;

-- 5. The API roles can't grant the owner role or Super admin, or change can_approve, by writing the table directly.
create or replace function public.zella_admin_access_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('service_role', 'authenticated', 'anon', 'authenticator') then return new; end if;
  if new.role = 'zella_owner' and new.is_active and (tg_op = 'INSERT' or not coalesce(old.role = 'zella_owner' and old.is_active, false)) then
    raise exception 'SECOND_PERSON_REQUIRED: the owner role needs a request and a second person''s approval';
  end if;
  if new.role = 'super_admin' and new.is_active and (tg_op = 'INSERT' or not coalesce(old.role = 'super_admin' and old.is_active, false)) then
    raise exception 'REASON_REQUIRED: Super admin needs a reason (zella_admin_access_set)';
  end if;
  if (tg_op = 'INSERT' and new.can_approve) or (tg_op = 'UPDATE' and new.can_approve is distinct from old.can_approve) then
    raise exception 'OWNER_FUNCTION_REQUIRED: only a Zella Voice owner makes an approving admin (zella_admin_access_set)';
  end if;
  return new;
end $$;
drop trigger if exists zella_admin_access_guard on public.platform_admins;
create trigger zella_admin_access_guard before insert or update on public.platform_admins
  for each row execute function public.zella_admin_access_guard();

create or replace function public.zella_role_permissions_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('service_role', 'authenticated', 'anon', 'authenticator') then
    raise exception 'SECOND_PERSON_REQUIRED: what a role may do changes only through a request and a second person''s approval';
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists zella_role_permissions_guard on public.platform_role_permissions;
create trigger zella_role_permissions_guard before insert or update or delete on public.platform_role_permissions
  for each row execute function public.zella_role_permissions_guard();

-- 3
create or replace function public.zella_admin_access_set(p_actor uuid, p_target uuid, p_role text, p_active boolean, p_reason text default null,
  p_can_approve boolean default null, p_expect_role text default null, p_expect_active boolean default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.platform_admins; v_active boolean; v_can boolean; v_reason text; v_created boolean := false; v_super boolean;
begin
  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;
  if p_target is null then raise exception 'NOT_FOUND'; end if;
  if p_target = p_actor then raise exception 'OWN_ACCESS'; end if;
  if p_role is null or p_role not in ('zella_owner', 'super_admin', 'platform_operations', 'billing_admin', 'support_admin', 'security_admin', 'read_only_admin') then
    raise exception 'INVALID_ADMIN_ROLE';
  end if;
  select * into a from public.platform_admins where user_id = p_target for update;
  if p_expect_role is not null and (a.user_id is null or a.role is distinct from p_expect_role or a.is_active is distinct from p_expect_active) then
    raise exception 'STALE';
  end if;
  v_active := coalesce(p_active, a.is_active, true);
  v_can := coalesce(p_can_approve, a.can_approve, false);
  if a.user_id is null and not v_active then raise exception 'NOT_FOUND'; end if;
  if p_role = 'zella_owner' and v_active and not coalesce(a.role = 'zella_owner' and a.is_active, false) then raise exception 'SECOND_PERSON_REQUIRED'; end if;
  v_super := p_role = 'super_admin' and v_active and not coalesce(a.role = 'super_admin' and a.is_active, false);
  if v_super then v_reason := public.zella_admin_reason(p_reason);
  elsif nullif(btrim(coalesce(p_reason, '')), '') is not null then v_reason := left(btrim(p_reason), 300);
  end if;
  if a.user_id is null then
    insert into public.platform_admins (user_id, role, is_active, created_by, can_approve) values (p_target, p_role, v_active, p_actor, v_can);
    v_created := true;
  else
    update public.platform_admins set role = p_role, is_active = v_active, can_approve = v_can where user_id = p_target;
  end if;
  if v_super then
    perform public.zella_actor_audit(p_actor, 'admin.super_admin_granted', 'platform_admin', p_target, null,
      case when a.user_id is null then null else jsonb_build_object('role', a.role, 'is_active', a.is_active) end,
      jsonb_build_object('role', p_role, 'reason', v_reason));
  end if;
  if v_can is distinct from coalesce(a.can_approve, false) then
    perform public.zella_actor_audit(p_actor, 'admin.approver_changed', 'platform_admin', p_target, null,
      jsonb_build_object('can_approve', coalesce(a.can_approve, false)), jsonb_build_object('can_approve', v_can, 'reason', v_reason));
  end if;
  return jsonb_build_object('created', v_created,
    'before', case when a.user_id is null then null else jsonb_build_object('role', a.role, 'is_active', a.is_active, 'can_approve', a.can_approve) end,
    'after', jsonb_build_object('role', p_role, 'is_active', v_active, 'can_approve', v_can), 'reason', v_reason);
end $$;

create or replace function public.zella_access_request(p_actor uuid, p_kind text, p_target uuid, p_role text, p_permissions text[], p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reason text; v_perms text[]; v_now text[]; v_id uuid; t public.platform_admins;
begin
  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if p_kind = 'owner_role' then
    select * into t from public.platform_admins where user_id = p_target;
    if t.user_id is null or not t.is_active then raise exception 'NOT_FOUND'; end if;
    if t.role = 'zella_owner' then raise exception 'ALREADY_OWNER'; end if;
    -- a request nobody decided in 7 days is closed first, so it never blocks a new one
    update public.platform_access_requests set status = 'expired'
     where kind = 'owner_role' and target_user = p_target and status = 'requested' and expires_at < now();
    if exists (select 1 from public.platform_access_requests where kind = 'owner_role' and target_user = p_target and status = 'requested') then
      raise exception 'REQUEST_OPEN';
    end if;
    insert into public.platform_access_requests (kind, target_user, reason, requested_by, before_value)
    values ('owner_role', p_target, v_reason, p_actor, jsonb_build_object('role', t.role)) returning id into v_id;
    perform public.zella_actor_audit(p_actor, 'admin.access_requested', 'platform_access_request', v_id, null, jsonb_build_object('role', t.role),
      jsonb_build_object('kind', 'owner_role', 'target_user', p_target, 'role', 'zella_owner', 'reason', v_reason));
  elsif p_kind = 'role_permissions' then
    if p_role is null or p_role not in ('platform_operations', 'billing_admin', 'support_admin', 'security_admin', 'read_only_admin') then
      raise exception 'INVALID_ROLE';
    end if;
    select coalesce(array_agg(distinct x order by x), '{}') into v_perms from unnest(coalesce(p_permissions, '{}')) x;
    if exists (select 1 from unnest(v_perms) x where x !~ '^[a-z_]+\.[a-z_]+$' or x in ('admins.manage', 'roles.manage')) then
      raise exception 'INVALID_PERMISSION';
    end if;
    select coalesce(array_agg(permission order by permission), '{}') into v_now from public.platform_role_permissions where role = p_role;
    if v_now = v_perms then raise exception 'UNCHANGED'; end if;
    update public.platform_access_requests set status = 'expired'
     where kind = 'role_permissions' and target_role = p_role and status = 'requested' and expires_at < now();
    if exists (select 1 from public.platform_access_requests where kind = 'role_permissions' and target_role = p_role and status = 'requested') then
      raise exception 'REQUEST_OPEN';
    end if;
    insert into public.platform_access_requests (kind, target_role, permissions, reason, requested_by, before_value)
    values ('role_permissions', p_role, v_perms, v_reason, p_actor, jsonb_build_object('permissions', to_jsonb(v_now))) returning id into v_id;
    perform public.zella_actor_audit(p_actor, 'admin.access_requested', 'platform_access_request', v_id, null,
      jsonb_build_object('role', p_role, 'permissions', to_jsonb(v_now)),
      jsonb_build_object('kind', 'role_permissions', 'role', p_role, 'permissions', to_jsonb(v_perms), 'reason', v_reason));
  else
    raise exception 'INVALID_KIND';
  end if;
  return v_id;
end $$;

create or replace function public.zella_access_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.platform_access_requests; t public.platform_admins; v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
        v_before text[]; v_status text;
begin
  if not public.zella_actor_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  select * into r from public.platform_access_requests where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if r.requested_by = p_actor or r.target_user = p_actor then raise exception 'OWN_REQUEST'; end if;
  if r.expires_at < now() then
    update public.platform_access_requests set status = 'expired' where id = r.id;
    return jsonb_build_object('id', r.id, 'status', 'expired');
  end if;
  if not p_approve then
    v_reason := public.zella_admin_reason(p_reason);
    update public.platform_access_requests set status = 'rejected', decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
    perform public.zella_actor_audit(p_actor, 'admin.access_rejected', 'platform_access_request', r.id, null, null,
      jsonb_build_object('kind', r.kind, 'target_user', r.target_user, 'role', r.target_role, 'reason', v_reason));
    return jsonb_build_object('id', r.id, 'status', 'rejected', 'kind', r.kind);
  end if;
  if r.kind = 'owner_role' then
    select * into t from public.platform_admins where user_id = r.target_user for update;
    if t.user_id is null or not t.is_active then raise exception 'TARGET_GONE'; end if;
    update public.platform_admins set role = 'zella_owner' where user_id = t.user_id;
    perform public.zella_actor_audit(p_actor, 'admin.access_approved', 'platform_admin', t.user_id, null, jsonb_build_object('role', t.role),
      jsonb_build_object('role', 'zella_owner', 'request', r.id, 'requested_by', r.requested_by, 'reason', v_reason));
  else
    select coalesce(array_agg(permission order by permission), '{}') into v_before from public.platform_role_permissions where role = r.target_role;
    delete from public.platform_role_permissions where role = r.target_role and not (permission = any (r.permissions));
    insert into public.platform_role_permissions (role, permission, updated_by)
    select r.target_role, x, p_actor from unnest(r.permissions) x on conflict (role, permission) do nothing;
    perform public.zella_actor_audit(p_actor, 'admin.access_approved', 'platform_role', null, null,
      jsonb_build_object('role', r.target_role, 'permissions', to_jsonb(v_before)),
      jsonb_build_object('role', r.target_role, 'permissions', to_jsonb(r.permissions), 'request', r.id, 'requested_by', r.requested_by, 'reason', v_reason));
  end if;
  v_status := 'applied';
  update public.platform_access_requests set status = v_status, decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
  return jsonb_build_object('id', r.id, 'status', v_status, 'kind', r.kind, 'target_user', r.target_user, 'role', r.target_role,
    'before', case when r.kind = 'owner_role' then to_jsonb(t.role) else to_jsonb(v_before) end,
    'after', case when r.kind = 'owner_role' then to_jsonb('zella_owner'::text) else to_jsonb(r.permissions) end);
end $$;

create or replace function public.zella_access_cancel(p_actor uuid, p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare r public.platform_access_requests;
begin
  select * into r from public.platform_access_requests where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- null safe: no actor (or an unknown one) is never the requester and never an owner, so it is refused
  if r.requested_by is distinct from p_actor and public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'NOT_ALLOWED'; end if;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  update public.platform_access_requests set status = 'cancelled', decided_by = p_actor, decided_at = now() where id = r.id;
  perform public.zella_actor_audit(p_actor, 'admin.access_request_cancelled', 'platform_access_request', r.id, null, null,
    jsonb_build_object('kind', r.kind, 'target_user', r.target_user, 'role', r.target_role));
  return 'cancelled';
end $$;

-- Open requests (oldest first) and the last 20 decided, for the Users and access page. Emails, never ids, for people.
create or replace function public.zella_access_requests(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_actor_is_approver(p_actor);
begin
  -- security.view, or an approver: whoever may decide a request may read the list of them
  if not (public.zella_actor_can(p_actor, 'security.view') or v_approver) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('approver', v_approver, 'requests', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'kind', r.kind, 'role', r.target_role, 'permissions', to_jsonb(r.permissions), 'reason', r.reason,
          'status', case when r.status = 'requested' and r.expires_at < now() then 'expired' else r.status end,
          'target_email', (select u.email from auth.users u where u.id = r.target_user),
          'target_role_now', (select pa.role from public.platform_admins pa where pa.user_id = r.target_user),
          'requested_by_email', (select u.email from auth.users u where u.id = r.requested_by),
          'decided_by_email', (select u.email from auth.users u where u.id = r.decided_by),
          'decision_reason', r.decision_reason, 'before', r.before_value, 'created_at', r.created_at, 'decided_at', r.decided_at, 'expires_at', r.expires_at,
          'mine', r.requested_by = p_actor,
          'can_decide', v_approver and r.status = 'requested' and r.expires_at >= now() and r.requested_by <> p_actor and r.target_user is distinct from p_actor)
        order by (r.status = 'requested') desc, case when r.status = 'requested' then r.created_at end, coalesce(r.decided_at, r.created_at) desc)
      from (select * from public.platform_access_requests where status = 'requested'
            union all
            (select * from public.platform_access_requests where status <> 'requested' order by coalesce(decided_at, created_at) desc limit 20)) r
    ), '[]'::jsonb));
end $$;

revoke all on function public.zella_actor_is_approver(uuid), public.zella_admin_access_guard(), public.zella_role_permissions_guard(),
  public.zella_admin_access_set(uuid, uuid, text, boolean, text, boolean, text, boolean), public.zella_access_request(uuid, text, uuid, text, text[], text),
  public.zella_access_decide(uuid, uuid, boolean, text), public.zella_access_cancel(uuid, uuid), public.zella_access_requests(uuid)
  from public, anon, authenticated;
grant execute on function public.zella_actor_is_approver(uuid), public.zella_admin_access_set(uuid, uuid, text, boolean, text, boolean, text, boolean),
  public.zella_access_request(uuid, text, uuid, text, text[], text), public.zella_access_decide(uuid, uuid, boolean, text),
  public.zella_access_cancel(uuid, uuid), public.zella_access_requests(uuid) to service_role;

commit;
