-- Zella Voice: one rule for who approves on the platform: the owner or the owner's partner (owner decisions AA1, AA2,
-- AA12, AA13 and AA14, 2 Dec 2026; proposed rulebook text "Who the owner is", PR #178; rules NN-3, DEC-1, ARC-7, SEC-18).
-- Before this file two rules competed: platform_admins.can_approve (sql/zella_admin_access_safety.sql, R1: any admin
-- the owner marks may approve) and the plans branch's platform_admin_grants "approvals.decide". AA1 replaces R1: only
-- the owner and the partner approve; other admins ask and do the daily work.
--   1. platform_partner: at most one row, the owner's partner (an active platform admin who is not a Zella Voice
--      owner). Set or cleared only by a Zella Voice owner through zella_platform_partner_set, with a reason, audited
--      (admin.partner_set, admin.partner_cleared). Never seeded: no partner exists until the owner names one. The
--      partner can't be made a Zella Voice owner (zella_platform_partner_guard, PARTNER_IS_OWNER): the owner clears or
--      changes the partner first, so one account never holds both places.
--   2. zella_platform_approver_kind(user) is 'owner' for an active Zella Voice owner, 'partner' for the partner (who
--      is not an owner: a partner later made an owner counts as an owner only), else null. zella_platform_is_approver(user) is the one rule (ARC-7). zella_actor_is_approver now asks it, so every
--      existing caller (access requests, live switch cancel) follows it; can_approve no longer makes an approver and
--      zella_admin_access_set refuses to set it (PARTNER_FUNCTION_REQUIRED). The column stays, unread (DB-6: contract later).
--   3. Turning a live switch ON (a platform switch, or a business back to full service) needs the owner AND the
--      partner (AA2, AA13): live_switch_approvals records each yes. One of them asks and the other approves; when
--      another admin asks (platform.configure), both approve. A request with only one of the two is half approved
--      ('waiting_for' says who is missing) and changes nothing. Nobody approves their own request or approves twice.
--      A yes counts only while its giver holds the role they gave it in, and a partner's only from their current
--      appointment (zella_platform_vote_counts); asking is the asker's yes only if they were the owner or the partner
--      when asking. Someone whose earlier yes stopped counting may say yes again. A request waiting from before this
--      file has no recorded yes from its asker, so both approve it (or it is cancelled and asked again).
--      PARTNER_NOT_SET while no partner is named: nothing can be switched on by one person. A decision locks
--      platform_partner (shared) and the voters' platform_admins rows, so a partner or role change can't slip between
--      the count and the switch.
--   4. Turning OFF (a platform switch off, or a business into message only) only by the owner or the partner, with
--      OFF and a reason (AA12). Other admins with platform.configure or platform.on_call "ask to stop"
--      (zella_live_switch_ask_stop): recorded in live_switch_stop_asks and raised as an urgent platform alert for both;
--      switching off closes the ask; the owner or the partner may dismiss it with a reason. Every step is audited.
--      Asking to stop, switching off and the rollback take the same lock (live_switch_stop_asks, share row exclusive)
--      before reading anything, so no ask stays open for a switch already off, or hidden after a rollback.
-- Who can do what after this file: the owner or the partner approve; switching on needs both; switching off is one
-- of them; other admins ask. Business roles (TEN-9) are not touched.
-- The six functions replaced here (zella_actor_is_approver, zella_admin_access_set, zella_live_switch_off,
-- zella_live_switch_request_on, zella_live_switch_decide, zella_live_switches) must be the versions of
-- sql/zella_admin_access_safety.sql and sql/zella_live_switches.sql, or already this file's, otherwise
-- VERSION_MISMATCH; each is archived first (zella_function_archive). No switch changes when this file runs.
-- Needs sql/zella_admin_access_safety.sql and sql/zella_live_switches.sql. Verify: tests/platform_approvers/run.sh.
-- Rollback: sql/rollback/zella_platform_approvers_rollback.sql, only after a Zella Voice owner approved it (owner decision
-- D-119, sql/zella_rollback_approvals.sql). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and platform_settings carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record; d text;
  mine constant jsonb := '{
    "public.zella_platform_approver_kind(uuid)": "c6974862cbbea48883ffd19e390c2304",
    "public.zella_platform_is_approver(uuid)": "dc23571b0009c5e5fd7d2ab807370c5b",
    "public.zella_platform_partner_set(uuid,uuid,text)": "de56bfb81c7e6f539e3c28db8c2684fd",
    "public.zella_platform_approvers(uuid)": "2ee94d48d54632aa6f7d64fef2c61c70",
    "public.zella_live_switch_ask_stop(uuid,text,uuid,text)": "914507697240b38311ce36d79dff7266",
    "public.zella_live_switch_stop_dismiss(uuid,uuid,text)": "ffe524c7e10b9f19f59927a08f210794",
    "public.zella_platform_vote_counts(uuid,text,timestamp with time zone)": "65c4fcf103a5cae18c54e2677ba7ef8b",
    "public.zella_platform_partner_named()": "e3d543349a930db930050a6a8371efcb",
    "public.zella_platform_partner_guard()": "e3191875f67a5478244efdfe9dba6275",
    "public.zella_live_switch_direct_off_trg()": "c8a5829b5f66981c3ba005fba890ce64"
  }';
  -- signature, its version before this file (sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql), this file's
  replaced constant jsonb := '{
    "public.zella_actor_is_approver(uuid)": ["f255e089602bf18745a4d0a2a5deae90", "4a4e3b6de0051cdc1086a097e8162cc2"],
    "public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)": ["97ecd4a86bba3e36992d08098f7d8e04", "e89b14b3cc486389828446775f0a7d92"],
    "public.zella_live_switch_off(uuid,text,uuid,text,text)": ["8244d5d1f3edeb9d5d134761da49ae44", "9b4b56a56de1ded957a81eeaba0dea90"],
    "public.zella_live_switch_request_on(uuid,text,uuid,text)": ["8ade1352b4f6aa5de1577458acc2d44a", "b824d2db878752c0b21849b62680cb49"],
    "public.zella_live_switch_decide(uuid,uuid,boolean,text,text)": ["7460bd96b11a0954306e0df84f77d388", "1625bccb0750bff3bb843a8c94b9d714"],
    "public.zella_live_switches(uuid)": ["3c816a7b46f8f6ded74516cff2f16c92", "c9ffe0b83917c6a3e375c6be5f4cad94"]
  }';
begin
  if to_regclass('public.live_switch_requests') is null or to_regclass('public.platform_access_requests') is null
     or to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_admin_access_safety.sql and sql/zella_live_switches.sql first)';
  end if;
  if to_regclass('public.platform_partner') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.platform_partner') and objsubid = 0 and description like 'Zella Voice owner''s partner%') then
    raise exception 'VERSION_MISMATCH: a different platform_partner table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  for f in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(replaced) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.after then continue; end if;
    if md5(d) <> f.before then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', f.sig; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_platform_approvers', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
  end loop;
end $$;

-- 1
create table if not exists public.platform_partner (
  only_one boolean primary key default true check (only_one),
  user_id uuid not null unique references public.platform_admins (user_id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  set_by uuid not null,
  set_at timestamptz not null default now()
);
comment on table public.platform_partner is 'Zella Voice owner''s partner: at most one, set only by a Zella Voice owner (sql/zella_platform_approvers.sql)';
alter table public.platform_partner enable row level security;
revoke all on table public.platform_partner from public, anon, authenticated, service_role;
grant select on table public.platform_partner to service_role;   -- written only by zella_platform_partner_set

-- 3
create table if not exists public.live_switch_approvals (
  request_id uuid not null references public.live_switch_requests (id) on delete cascade,
  approver uuid not null,
  approver_kind text not null check (approver_kind in ('owner', 'partner')),
  reason text check (reason is null or length(reason) <= 300),
  approved_at timestamptz not null default now(),
  primary key (request_id, approver)
);
comment on table public.live_switch_approvals is 'Zella Voice: each yes to a request to switch on; on needs the owner and the partner (sql/zella_platform_approvers.sql)';
alter table public.live_switch_approvals enable row level security;
revoke all on table public.live_switch_approvals from public, anon, authenticated, service_role;
grant select on table public.live_switch_approvals to service_role;

-- 4
create table if not exists public.live_switch_stop_asks (
  id uuid primary key default gen_random_uuid(),
  switch_key text not null,
  business_id uuid references public.businesses (id) on delete cascade,
  reason text not null check (length(reason) between 3 and 300),
  asked_by uuid not null,
  status text not null default 'open' check (status in ('open', 'switched_off', 'dismissed')),
  closed_by uuid,
  closed_at timestamptz,
  close_reason text check (close_reason is null or length(close_reason) <= 300),
  created_at timestamptz not null default now(),
  constraint live_switch_stop_asks_scope check ((switch_key = 'full_service') = (business_id is not null)),
  constraint live_switch_stop_asks_closed check ((status = 'open') = (closed_at is null))
);
comment on table public.live_switch_stop_asks is 'Zella Voice: an admin''s ask to switch something off, for the owner or the partner (sql/zella_platform_approvers.sql)';
create unique index if not exists live_switch_stop_asks_one_open on public.live_switch_stop_asks (switch_key, coalesce(business_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status = 'open';
create index if not exists live_switch_stop_asks_recent_idx on public.live_switch_stop_asks (created_at desc);
create index if not exists live_switch_stop_asks_business_idx on public.live_switch_stop_asks (business_id) where business_id is not null;
alter table public.live_switch_stop_asks enable row level security;
revoke all on table public.live_switch_stop_asks from public, anon, authenticated, service_role;
grant select on table public.live_switch_stop_asks to service_role;

-- 2
create or replace function public.zella_platform_approver_kind(p_user uuid)
returns text language sql stable security definer set search_path = public as $$
  -- the owner first: a partner later made an owner (an access request) counts as an owner, never as the partner, so two
  -- owner accounts never fill both places
  select case when pa.role = 'zella_owner' then 'owner'
              when exists (select 1 from public.platform_partner pp where pp.user_id = pa.user_id) then 'partner' end
    from public.platform_admins pa where pa.user_id = p_user and pa.is_active;
$$;

-- 3: a yes counts only while its giver still is what they were when they gave it, and a partner's yes only from their
-- current appointment (named again later means saying yes again)
create or replace function public.zella_platform_vote_counts(p_user uuid, p_kind text, p_at timestamptz)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(p_kind = public.zella_platform_approver_kind(p_user)
    and (p_kind = 'owner' or exists (select 1 from public.platform_partner pp where pp.user_id = p_user and pp.set_at <= p_at)), false);
$$;

-- whether a partner who can approve is named (not one made an owner since, not an inactive one)
create or replace function public.zella_platform_partner_named()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.platform_partner pp where public.zella_platform_approver_kind(pp.user_id) = 'partner');
$$;

create or replace function public.zella_platform_is_approver(p_user uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.zella_platform_approver_kind(p_user) is not null;
$$;

create or replace function public.zella_actor_is_approver(p_actor uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.zella_platform_is_approver(p_actor);   -- zella_platform_approvers: the owner or the partner (AA1)
$$;

-- 1: the owner names, changes or clears the partner. p_user null clears it.
create or replace function public.zella_platform_partner_set(p_actor uuid, p_user uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; cur public.platform_partner; t public.platform_admins;
begin
  if public.zella_platform_approver_kind(p_actor) is distinct from 'owner' then raise exception 'OWNER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  lock table public.platform_partner in share row exclusive mode;
  select * into cur from public.platform_partner;
  if p_user is null then
    if cur.user_id is null then return jsonb_build_object('changed', false, 'partner', null); end if;
    delete from public.platform_partner;
    perform public.zella_actor_audit(p_actor, 'admin.partner_cleared', 'platform_admin', cur.user_id, null,
      jsonb_build_object('partner', cur.user_id), jsonb_build_object('partner', null, 'reason', v_reason));
    return jsonb_build_object('changed', true, 'partner', null, 'before', cur.user_id);
  end if;
  if p_user = p_actor then raise exception 'OWN_ACCESS'; end if;
  select * into t from public.platform_admins where user_id = p_user;
  if t.user_id is null or not t.is_active then raise exception 'NOT_FOUND'; end if;
  if t.role = 'zella_owner' then raise exception 'PARTNER_IS_OWNER'; end if;
  if cur.user_id = p_user then return jsonb_build_object('changed', false, 'partner', p_user); end if;
  delete from public.platform_partner;
  insert into public.platform_partner (user_id, reason, set_by) values (p_user, v_reason, p_actor);
  perform public.zella_actor_audit(p_actor, 'admin.partner_set', 'platform_admin', p_user, null,
    jsonb_build_object('partner', cur.user_id), jsonb_build_object('partner', p_user, 'reason', v_reason));
  return jsonb_build_object('changed', true, 'partner', p_user, 'before', cur.user_id);
end $$;

-- 1: the partner is never also a Zella Voice owner. Making the current partner an owner (zella_access_decide, or
-- anything else that writes platform_admins) is refused (PARTNER_IS_OWNER) until the owner clears or changes the
-- partner. It takes the lock zella_platform_partner_set takes, so naming a partner and a promotion never cross.
create or replace function public.zella_platform_partner_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'zella_owner' and old.role is distinct from 'zella_owner' then
    lock table public.platform_partner in share mode;
    if exists (select 1 from public.platform_partner where user_id = new.user_id) then
      raise exception 'PARTNER_IS_OWNER: the partner can''t be made a Zella Voice owner; clear or change the partner first';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists zella_platform_partner_guard on public.platform_admins;
create trigger zella_platform_partner_guard before update of role on public.platform_admins
  for each row execute function public.zella_platform_partner_guard();

-- Who approves, for the Users and access page (security.view, or the owner or the partner). Emails, never ids.
create or replace function public.zella_platform_approvers(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_kind text := public.zella_platform_approver_kind(p_actor);
begin
  if v_kind is null and not public.zella_actor_can(p_actor, 'security.view') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('me', v_kind, 'can_set_partner', v_kind = 'owner',
    'owners', coalesce((select jsonb_agg(u.email order by u.email) from public.platform_admins pa join auth.users u on u.id = pa.user_id
                         where pa.is_active and pa.role = 'zella_owner' and public.zella_platform_approver_kind(pa.user_id) = 'owner'), '[]'::jsonb),
    'partner', (select jsonb_build_object('user_id', pp.user_id, 'email', u.email, 'active', pa.is_active, 'reason', pp.reason, 'set_at', pp.set_at,
                         'set_by_email', (select s.email from auth.users s where s.id = pp.set_by))
                  from public.platform_partner pp join public.platform_admins pa on pa.user_id = pp.user_id left join auth.users u on u.id = pp.user_id));
end $$;

-- 2: can_approve is retired (AA1 replaces R1). Same as sql/zella_admin_access_safety.sql except the marked line.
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
  if p_can_approve then raise exception 'PARTNER_FUNCTION_REQUIRED'; end if;   -- zella_platform_approvers: only the owner and the partner approve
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

-- 4: off is the owner or the partner (AA12). Closes any ask to stop the same switch, and cancels any waiting request
-- to switch it on, also when it already is off.
create or replace function public.zella_live_switch_off(p_actor uuid, p_key text, p_business uuid, p_confirm text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_was jsonb; v_cancelled integer; v_changed boolean;
begin
  -- one at a time with asks to stop (and the rollback): an ask never reads a switch as on while it is being switched
  -- off. Taken first, before anything reads platform_admins, so it never waits on the rollback in the other order.
  lock table public.live_switch_stop_asks in share row exclusive mode;
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if upper(btrim(coalesce(p_confirm, ''))) <> 'OFF' then raise exception 'CONFIRM_MISMATCH'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  -- then the switch's own lock (sql/zella_live_switches.sql), the one an approval takes before anything it reads: an
  -- approval in flight finishes first, also when the setting row doesn't exist yet (review 6182355085)
  perform public.zella_live_switch_lock(p_key, p_business);
  if p_business is not null then
    if p_key is distinct from 'full_service' then raise exception 'UNKNOWN_SWITCH'; end if;
    if not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
    update public.live_switch_stop_asks set status = 'switched_off', closed_by = p_actor, closed_at = now(), close_reason = v_reason
     where switch_key = 'full_service' and business_id = p_business and status = 'open';
    perform public.zella_resolve_platform_alerts('live_switch_stop_asked', p_business, 'full_service', 'Switched off');
    insert into public.business_message_only (business_id, reason, set_by) values (p_business, v_reason, p_actor) on conflict (business_id) do nothing;
    v_changed := found;
    -- a waiting request to return it to full service is cancelled even when it already was in message only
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
  update public.live_switch_stop_asks set status = 'switched_off', closed_by = p_actor, closed_at = now(), close_reason = v_reason
   where switch_key = p_key and business_id is null and status = 'open';
  perform public.zella_resolve_platform_alerts('live_switch_stop_asked', null, p_key, 'Switched off');
  select value into v_was from public.platform_settings where key = p_key for update;
  -- a waiting request to switch it on is cancelled even when the switch already is off
  update public.live_switch_requests set status = 'cancelled', decided_by = p_actor, decided_at = now(), decision_reason = left('Switched off: ' || v_reason, 300)
   where switch_key = p_key and business_id is null and status = 'requested';
  get diagnostics v_cancelled = row_count;
  if v_was is distinct from 'true'::jsonb then return jsonb_build_object('key', p_key, 'on', false, 'changed', false, 'requests_cancelled', v_cancelled); end if;
  update public.platform_settings set value = 'false'::jsonb, updated_at = now() where key = p_key;
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_off', 'platform_setting', null, null,
    jsonb_build_object('key', p_key, 'value', true), jsonb_build_object('key', p_key, 'value', false, 'reason', v_reason));
  return jsonb_build_object('key', p_key, 'on', false, 'changed', true, 'requests_cancelled', v_cancelled);
end $$;

-- 4: another admin asks the owner and the partner to switch something off
create or replace function public.zella_live_switch_ask_stop(p_actor uuid, p_key text, p_business uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; s public.live_switch_stop_asks; v_alert uuid; v_name text; v_new boolean := false;
begin
  -- one at a time with switching off and with the rollback; held until this ask is saved. Taken first, before
  -- anything reads platform_admins (whose trigger the rollback drops), so the two never wait on each other.
  lock table public.live_switch_stop_asks in share row exclusive mode;
  if to_regprocedure('public.zella_live_switch_stop_dismiss(uuid,uuid,text)') is null then raise exception 'NOT_INSTALLED'; end if;
  if not (public.zella_actor_can(p_actor, 'platform.configure') or public.zella_actor_can(p_actor, 'platform.on_call')
          or public.zella_platform_is_approver(p_actor)) then
    raise exception 'NOT_ALLOWED';
  end if;
  v_reason := public.zella_admin_reason(p_reason);
  if p_business is not null then
    if p_key is distinct from 'full_service' then raise exception 'UNKNOWN_SWITCH'; end if;
    select name into v_name from public.businesses where id = p_business;
    if not found then raise exception 'BUSINESS_NOT_FOUND'; end if;
    if public.zella_message_only(p_business) then raise exception 'ALREADY_OFF'; end if;
  else
    if not exists (select 1 from public.live_switch_catalog where key = p_key) then raise exception 'UNKNOWN_SWITCH'; end if;
    if (select value from public.platform_settings where key = p_key) is distinct from 'true'::jsonb then raise exception 'ALREADY_OFF'; end if;
  end if;
  select * into s from public.live_switch_stop_asks where switch_key = p_key and business_id is not distinct from p_business and status = 'open';
  if s.id is null then
    insert into public.live_switch_stop_asks (switch_key, business_id, reason, asked_by) values (p_key, p_business, v_reason, p_actor) returning * into s;
    v_new := true;
  end if;
  v_alert := public.zella_platform_alert('live_switch_stop_asked',
    case when p_business is null then 'Asked to switch off ' || p_key else 'Asked to put ' || v_name || ' in message only' end,
    v_reason, 'urgent', p_business, p_key, jsonb_build_object('stop_ask', s.id, 'for', 'owner_and_partner'));
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_stop_asked', 'live_switch_stop_ask', s.id, p_business, null,
    jsonb_build_object('key', p_key, 'reason', v_reason));
  return jsonb_build_object('id', s.id, 'status', 'open', 'repeated', not v_new, 'alert_id', v_alert);
end $$;

create or replace function public.zella_live_switch_stop_dismiss(p_actor uuid, p_id uuid, p_reason text)
returns text language plpgsql security definer set search_path = public as $$
declare s public.live_switch_stop_asks; v_reason text;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into s from public.live_switch_stop_asks where id = p_id for update;
  if s.id is null then raise exception 'NOT_FOUND'; end if;
  if s.status <> 'open' then raise exception 'NOT_REQUESTED'; end if;
  update public.live_switch_stop_asks set status = 'dismissed', closed_by = p_actor, closed_at = now(), close_reason = v_reason where id = s.id;
  perform public.zella_resolve_platform_alerts('live_switch_stop_asked', s.business_id, s.switch_key, 'Kept on: ' || v_reason);
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_stop_dismissed', 'live_switch_stop_ask', s.id, s.business_id, null,
    jsonb_build_object('key', s.switch_key, 'reason', v_reason));
  return 'dismissed';
end $$;

-- 3: asking to switch on: platform.configure, or the owner or the partner
create or replace function public.zella_live_switch_request_on(p_actor uuid, p_key text, p_business uuid, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reason text; v_id uuid; v_kind text;
begin
  if not (public.zella_actor_can(p_actor, 'platform.configure') or public.zella_platform_is_approver(p_actor)) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  perform public.zella_live_switch_lock(p_key, p_business);
  -- the requests table first, as the rollbacks take it: one in flight finishes first and this request then finds the
  -- switch list gone (NOT_INSTALLED, nothing written)
  lock table public.live_switch_requests in row exclusive mode;
  if to_regclass('public.live_switch_catalog') is null or to_regprocedure('public.zella_live_switch_stop_dismiss(uuid,uuid,text)') is null then
    raise exception 'NOT_INSTALLED';
  end if;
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
  -- asking is the asker's yes only when the asker is the owner or the partner now; it counts only while they still are
  v_kind := public.zella_platform_approver_kind(p_actor);
  if v_kind is not null then
    insert into public.live_switch_approvals (request_id, approver, approver_kind, reason) values (v_id, p_actor, v_kind, v_reason);
  end if;
  perform public.zella_actor_audit(p_actor, 'platform.live_switch_on_requested', 'live_switch_request', v_id, p_business, null,
    jsonb_build_object('key', p_key, 'reason', v_reason, 'requested_by_kind', v_kind));
  return v_id;
end $$;

-- 3: each yes is recorded; the switch goes on only once the owner and the partner have both said yes (asking counts
-- as the asker's yes when the asker was one of them when asking). A yes counts only while its giver still holds the
-- role they gave it in (zella_platform_vote_counts); someone whose earlier yes no longer counts may say yes again.
create or replace function public.zella_live_switch_decide(p_actor uuid, p_id uuid, p_approve boolean, p_confirm text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.live_switch_requests; v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), ''); v_kind text;
        v_owner boolean; v_partner boolean; v_by jsonb; v_prev public.live_switch_approvals;
begin
  -- a partner change waits for this decision, and this decision for a partner change (zella_platform_partner_set)
  lock table public.platform_partner in share mode;
  v_kind := public.zella_platform_approver_kind(p_actor);
  if v_kind is null then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  -- the switch's lock first (the one switching off takes), then the request, read again under it (review 6182355085)
  select * into r from public.live_switch_requests where id = p_id;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- this admin's own row before the switch's lock, so a role change of theirs in flight is waited for here and never
  -- holds up a switch off (review 6195833250); then read who this admin is again
  perform 1 from public.platform_admins where user_id = p_actor for share;
  v_kind := public.zella_platform_approver_kind(p_actor);
  if v_kind is null then raise exception 'APPROVER_REQUIRED'; end if;
  perform public.zella_live_switch_lock(r.switch_key, r.business_id);
  select * into r from public.live_switch_requests where id = p_id for update;
  -- and a role change of anyone whose yes is counted waits too; then read who this admin is again
  perform 1 from public.platform_admins
   where user_id = p_actor or user_id in (select a.approver from public.live_switch_approvals a where a.request_id = r.id) for share;
  v_kind := public.zella_platform_approver_kind(p_actor);
  if v_kind is null then raise exception 'APPROVER_REQUIRED'; end if;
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
  select * into v_prev from public.live_switch_approvals where request_id = r.id and approver = p_actor;
  if v_prev.approver is not null and public.zella_platform_vote_counts(v_prev.approver, v_prev.approver_kind, v_prev.approved_at) then
    raise exception 'ALREADY_APPROVED';
  end if;
  if upper(btrim(coalesce(p_confirm, ''))) <> 'ON' then raise exception 'CONFIRM_MISMATCH'; end if;
  if not public.zella_platform_partner_named() then raise exception 'PARTNER_NOT_SET'; end if;
  insert into public.live_switch_approvals (request_id, approver, approver_kind, reason) values (r.id, p_actor, v_kind, v_reason)
  on conflict (request_id, approver) do update set approver_kind = excluded.approver_kind, reason = excluded.reason, approved_at = now();
  -- the yeses that count: each by the role its giver held when giving it and still holds
  select coalesce(bool_or(a.approver_kind = 'owner'), false), coalesce(bool_or(a.approver_kind = 'partner'), false) into v_owner, v_partner
    from public.live_switch_approvals a
   where a.request_id = r.id and public.zella_platform_vote_counts(a.approver, a.approver_kind, a.approved_at);
  if not (v_owner and v_partner) then
    perform public.zella_actor_audit(p_actor, 'platform.live_switch_on_approved_once', 'live_switch_request', r.id, r.business_id, null,
      jsonb_build_object('key', r.switch_key, 'as', v_kind, 'reason', v_reason));
    return jsonb_build_object('id', r.id, 'status', 'waiting', 'key', r.switch_key, 'business_id', r.business_id,
      'waiting_for', case when v_owner then 'partner' else 'owner' end);
  end if;
  select jsonb_agg(a.approver order by a.approved_at) into v_by from public.live_switch_approvals a   -- the yeses that count, the asker's too
   where a.request_id = r.id and public.zella_platform_vote_counts(a.approver, a.approver_kind, a.approved_at);
  if r.business_id is not null then
    delete from public.business_message_only where business_id = r.business_id;
    perform public.zella_actor_audit(p_actor, 'business.message_only_off', 'business', r.business_id, r.business_id,
      jsonb_build_object('message_only', true), jsonb_build_object('message_only', false, 'request', r.id, 'requested_by', r.requested_by,
        'approved_by', v_by, 'reason', v_reason));
  else
    insert into public.platform_settings (key, value, updated_at) values (r.switch_key, 'true'::jsonb, now())
    on conflict (key) do update set value = 'true'::jsonb, updated_at = now();
    perform public.zella_actor_audit(p_actor, 'platform.live_switch_on', 'platform_setting', null, null,
      jsonb_build_object('key', r.switch_key, 'value', false),
      jsonb_build_object('key', r.switch_key, 'value', true, 'request', r.id, 'requested_by', r.requested_by, 'approved_by', v_by, 'reason', v_reason));
  end if;
  update public.live_switch_requests set status = 'applied', decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
  return jsonb_build_object('id', r.id, 'status', 'applied', 'key', r.switch_key, 'business_id', r.business_id);
end $$;

-- What the Live switches page reads (businesses.view): as before, plus who this admin is (owner, partner or neither),
-- each request's yeses and who is still missing, and the open asks to stop.
create or replace function public.zella_live_switches(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_kind text := public.zella_platform_approver_kind(p_actor); v_approver boolean := v_kind is not null;
        v_partner_set boolean := public.zella_platform_partner_named();
begin
  if not (public.zella_actor_can(p_actor, 'businesses.view') or v_approver) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    'can_turn_off', v_approver,
    'can_ask_stop', public.zella_actor_can(p_actor, 'platform.configure') or public.zella_actor_can(p_actor, 'platform.on_call') or v_approver,
    'can_request', public.zella_actor_can(p_actor, 'platform.configure') or v_approver,
    'approver', v_approver, 'approver_kind', v_kind, 'partner_set', v_partner_set,
    'switches', coalesce((select jsonb_agg(jsonb_build_object('key', c.key, 'on', s.value = 'true'::jsonb, 'set', s.key is not null, 'updated_at', s.updated_at)
                                           order by c.sort, c.key)
                          from public.live_switch_catalog c left join public.platform_settings s on s.key = c.key), '[]'::jsonb),
    'message_only', coalesce((select jsonb_agg(jsonb_build_object('business_id', m.business_id, 'business_name', b.name, 'reason', m.reason, 'since', m.set_at,
                                  'set_by_email', (select u.email from auth.users u where u.id = m.set_by)) order by m.set_at desc)
                              from public.business_message_only m join public.businesses b on b.id = m.business_id), '[]'::jsonb),
    'stop_asks', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'key', s.switch_key, 'business_id', s.business_id,
                              'business_name', (select b.name from public.businesses b where b.id = s.business_id), 'reason', s.reason,
                              'asked_by_email', (select u.email from auth.users u where u.id = s.asked_by), 'created_at', s.created_at,
                              'can_dismiss', v_approver) order by s.created_at)
                           from public.live_switch_stop_asks s where s.status = 'open'), '[]'::jsonb),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'key', r.switch_key, 'business_id', r.business_id,
                              'business_name', (select b.name from public.businesses b where b.id = r.business_id), 'reason', r.reason,
                              'status', case when r.status = 'requested' and r.expires_at < now() then 'expired' else r.status end,
                              'requested_by_email', (select u.email from auth.users u where u.id = r.requested_by),
                              'decided_by_email', (select u.email from auth.users u where u.id = r.decided_by), 'decision_reason', r.decision_reason,
                              'created_at', r.created_at, 'decided_at', r.decided_at, 'expires_at', r.expires_at, 'mine', r.requested_by = p_actor,
                              'approvals', y.approvals,
                              'waiting_for', case when r.status <> 'requested' then null
                                                  when not y.has_owner and not y.has_partner then 'owner_and_partner'
                                                  when not y.has_owner then 'owner' when not y.has_partner then 'partner' end,
                              'can_decide', v_approver and r.status = 'requested' and r.expires_at >= now() and r.requested_by <> p_actor
                                            and not y.approved_by_me)
                            order by (r.status = 'requested') desc, case when r.status = 'requested' then r.created_at end, coalesce(r.decided_at, r.created_at) desc)
                          from (select * from public.live_switch_requests where status = 'requested'
                                union all
                                (select * from public.live_switch_requests where status <> 'requested' order by coalesce(decided_at, created_at) desc limit 20)) r
                          cross join lateral (
                            select coalesce(jsonb_agg(jsonb_build_object('as', a.approver_kind, 'email', (select u.email from auth.users u where u.id = a.approver),
                                                                         'at', a.approved_at, 'counts', a.counts) order by a.approved_at), '[]'::jsonb) approvals,
                                   bool_or(a.approver = p_actor and a.counts) is true approved_by_me,
                                   bool_or(a.approver_kind = 'owner' and a.counts) is true has_owner,
                                   bool_or(a.approver_kind = 'partner' and a.counts) is true has_partner
                              from (select a.*, public.zella_platform_vote_counts(a.approver, a.approver_kind, a.approved_at) counts
                                      from public.live_switch_approvals a where a.request_id = r.id) a) y), '[]'::jsonb));
end $$;

-- a supported direct write that switches a listed switch off (the server key may; off is always safe) closes its open
-- asks to stop and resolves their alert, as zella_live_switch_off does; a write that leaves it on closes nothing. The
-- asks lock first, the order asking to stop takes it (review 6182355085)
create or replace function public.zella_live_switch_direct_off_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.value = 'true'::jsonb or old.value is distinct from 'true'::jsonb then return null; end if;
  if not exists (select 1 from public.live_switch_catalog where key = new.key) then return null; end if;
  lock table public.live_switch_stop_asks in share row exclusive mode;
  update public.live_switch_stop_asks set status = 'switched_off', closed_at = now(), close_reason = 'Switched off directly'
   where switch_key = new.key and business_id is null and status = 'open';
  perform public.zella_resolve_platform_alerts('live_switch_stop_asked', null, new.key, 'Switched off');
  return null;
end $$;
drop trigger if exists zella_live_switch_direct_off on public.platform_settings;
create trigger zella_live_switch_direct_off after update of value on public.platform_settings for each row execute function public.zella_live_switch_direct_off_trg();
revoke all on function public.zella_live_switch_direct_off_trg() from public, anon, authenticated, service_role;

revoke all on function public.zella_platform_partner_guard() from public, anon, authenticated, service_role;
revoke all on function public.zella_platform_approver_kind(uuid), public.zella_platform_is_approver(uuid), public.zella_actor_is_approver(uuid),
  public.zella_platform_vote_counts(uuid, text, timestamptz), public.zella_platform_partner_named(),
  public.zella_platform_partner_set(uuid, uuid, text), public.zella_platform_approvers(uuid),
  public.zella_admin_access_set(uuid, uuid, text, boolean, text, boolean, text, boolean), public.zella_live_switch_off(uuid, text, uuid, text, text),
  public.zella_live_switch_ask_stop(uuid, text, uuid, text), public.zella_live_switch_stop_dismiss(uuid, uuid, text),
  public.zella_live_switch_request_on(uuid, text, uuid, text), public.zella_live_switch_decide(uuid, uuid, boolean, text, text),
  public.zella_live_switches(uuid) from public, anon, authenticated;
grant execute on function public.zella_platform_approver_kind(uuid), public.zella_platform_is_approver(uuid), public.zella_actor_is_approver(uuid),
  public.zella_platform_vote_counts(uuid, text, timestamptz), public.zella_platform_partner_named(),
  public.zella_platform_partner_set(uuid, uuid, text), public.zella_platform_approvers(uuid),
  public.zella_admin_access_set(uuid, uuid, text, boolean, text, boolean, text, boolean), public.zella_live_switch_off(uuid, text, uuid, text, text),
  public.zella_live_switch_ask_stop(uuid, text, uuid, text), public.zella_live_switch_stop_dismiss(uuid, uuid, text),
  public.zella_live_switch_request_on(uuid, text, uuid, text), public.zella_live_switch_decide(uuid, uuid, boolean, text, text),
  public.zella_live_switches(uuid) to service_role;

commit;
