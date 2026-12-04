-- Zella Voice: users from the admin's business page (run a business audit §2 #13; owner controls review, People).
-- Purpose: an admin changes a member's role and invites a staff login for a business, with the rules in the database
-- (TEN-9, SEC-18, SEC-19, DB-13). Deactivate, reactivate and cancelling the owner invitation stay in
-- sql/zella_business_member_admin.sql; the invitation email stays the staff-invite path (staff-invite/logic.ts).
--   zella_admin_member_set_role(business, user, role, expected role, reason) (businesses.manage): roles owner > admin >
--     manager > staff > viewer. Only a Zella Voice owner (platform role zella_owner) makes or removes an owner
--     (OWNER_CHANGE_NOT_ALLOWED), and never the last active owner (LAST_OWNER). The member must be an active member of
--     that business (NOT_FOUND for a member of another business; NOT_ACTIVE for a suspended or invited one). The role must
--     still be the one the page showed (STALE); the same role is NO_CHANGE. It holds the business row, so two changes to
--     one business (and zella_admin_member_set_status) run one at a time. Audit member.role_changed (role before and
--     after, the member, the reason) in the same transaction. Answer { business_id, user_id, role, before }.
--   zella_admin_staff_invite(business, email, name, role, reason) (businesses.manage): admin, manager, staff or viewer
--     (an owner is invited by the owner invitation: OWNER_INVITE_NOT_HERE). The same rules and limits as the business
--     app's zella_invite_staff: the email (lower case) is the only one that can accept (SEC-19), it expires in 14 days,
--     one open invitation per email per business (ALREADY_INVITED), not an active member (ALREADY_A_MEMBER), the same
--     shared rate limits (TOO_MANY_INVITES), the plan's seats (TEAM_LIMIT_REACHED, from zella_team_capacity_trg). Audit
--     staff_invited (email, role, reason, by platform_admin). Answer { id, business_id, email, role, status, expires_at }.
--     Nothing is sent here: the edge action member_invite sends the email next, as staff-invite does.
--   zella_admin_staff_invite_finalize(actor, invitation, auth user, existing account): SERVER ONLY (owner decision of 3
--     Dec 2026, PR #169 review). The staff-invite sender (platform admin mode) calls it with the service key right after
--     the gated email actually went out, naming the admin it acts for; the actor is checked again here by user id (an
--     active platform admin who is a Zella Voice owner, a super admin or holds businesses.manage; the pattern of
--     zella_setup_save_authorize, PR #167), and a signed in caller is refused, so no session can mark an invitation sent
--     without a send. The edge checked that admin's session and two step sign in first. While invitation emails are
--     off (auth_invite_emails_live not true, or missing) the gated sender sends nothing, so it answers SWITCH_OFF and
--     records nothing. Otherwise the same checks and answers as zella_staff_invite_finalize ('sent', NOT_FOUND, CLOSED,
--     EXPIRED, NOT_ALLOWED for an owner invitation, BUSINESS_CLOSED, EMAIL_MISMATCH, ALREADY_MEMBER). Audit
--     staff_invitation.sent, by the actor. invited_at becomes the send time, so the 10 minute resend wait and the
--     invitation reminders (sql/zella_workflows.sql) count from the email itself.
-- Who: the role change and the invitation: signed in platform admins with businesses.manage and a two step sign in
-- (zella_admin_require, zella_mfa_satisfied); business members never pass; not callable signed out (SEC-5, SEC-6,
-- SEC-9). The finalizer: service_role only (SEC-7).
-- Codes (DB-12): NOT_ALLOWED, MFA_REQUIRED, INVALID_ROLE, REASON_REQUIRED, NOT_FOUND, NOT_ACTIVE, STALE, NO_CHANGE,
-- OWNER_CHANGE_NOT_ALLOWED, LAST_OWNER, OWNER_INVITE_NOT_HERE, BAD_EMAIL, BUSINESS_CLOSED, ALREADY_A_MEMBER,
-- ALREADY_INVITED, TOO_MANY_INVITES, TEAM_LIMIT_REACHED.
-- Version guard (DB-3): each function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Safe to run twice.
-- Verify: tests/admin_members/run.sh. Rollback: sql/rollback/zella_admin_members_rollback.sql (drops the three
-- functions; keeps every member, invitation and audit row).
-- Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_member_set_role(uuid,uuid,text,text,text)": "79b039016d804c1378242431124df535",
    "public.zella_admin_staff_invite(uuid,text,text,text,text)": "5a41a85b0400cd1c97d08f7c3889426f",
    "public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)": "2c2f7cc71622bf2bd2e159c8d2685633"
  }';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_role()') is null or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null
     or to_regclass('public.business_members') is null or to_regclass('public.business_invitations') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_member_set_role(p_business_id uuid, p_user_id uuid, p_role text, p_expected_role text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); m public.business_members;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_role is null or p_role not in ('owner', 'admin', 'manager', 'staff', 'viewer') then raise exception 'INVALID_ROLE'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  -- one member change at a time per business (the same lock as zella_admin_member_set_status)
  perform 1 from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into m from public.business_members where business_id = p_business_id and user_id = p_user_id for update;
  if m.id is null then raise exception 'NOT_FOUND'; end if;
  if m.status <> 'active' then raise exception 'NOT_ACTIVE'; end if;
  if m.role is distinct from p_expected_role then raise exception 'STALE'; end if;
  if m.role = p_role then raise exception 'NO_CHANGE'; end if;
  if (m.role = 'owner' or p_role = 'owner') and public.zella_admin_role() is distinct from 'zella_owner' then
    raise exception 'OWNER_CHANGE_NOT_ALLOWED';
  end if;
  if m.role = 'owner' and not exists (select 1 from public.business_members o where o.business_id = p_business_id
                                        and o.role = 'owner' and o.status = 'active' and o.user_id <> p_user_id) then
    raise exception 'LAST_OWNER';
  end if;
  update public.business_members set role = p_role where id = m.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_actor, 'member.role_changed', 'business_member', m.id,
          jsonb_build_object('role', m.role),
          jsonb_build_object('role', p_role, 'member', p_user_id, 'reason', v_reason, 'by', 'platform_admin'));
  return jsonb_build_object('business_id', p_business_id, 'user_id', p_user_id, 'role', p_role, 'before', m.role);
end $$;

create or replace function public.zella_admin_staff_invite(p_business_id uuid, p_email text, p_name text, p_role text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); v_email text := lower(btrim(coalesce(p_email, '')));
  b public.businesses; i public.business_invitations;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_role = 'owner' then raise exception 'OWNER_INVITE_NOT_HERE'; end if;
  if p_role is null or p_role not in ('admin', 'manager', 'staff', 'viewer') then raise exception 'INVALID_ROLE'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 254 then raise exception 'BAD_EMAIL'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  -- the business app's limits (zella_invite_staff, zella_invitation_limits): 20 an hour and 60 a day per business, shared
  if not public.zella_rate_limit('invite:business:' || p_business_id::text || ':h', 20, 3600)
     or not public.zella_rate_limit('invite:business:' || p_business_id::text || ':d', 60, 86400) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id
              where m.business_id = p_business_id and lower(u.email) = v_email and m.status = 'active') then
    raise exception 'ALREADY_A_MEMBER';
  end if;
  if exists (select 1 from public.business_invitations where business_id = p_business_id and lower(email) = v_email and status in ('pending', 'sent')) then
    raise exception 'ALREADY_INVITED';
  end if;
  -- the business app's expiry (zella_invite_staff): 14 days
  insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
  values (p_business_id, v_email, left(coalesce(nullif(btrim(p_name), ''), v_email), 100), v_actor, 'pending', p_role, now(), now() + interval '14 days')
  returning * into i;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, v_actor, 'staff_invited', 'business_invitation', i.id,
          jsonb_build_object('email', v_email, 'role', p_role, 'reason', v_reason, 'by', 'platform_admin'));
  return jsonb_build_object('id', i.id, 'business_id', i.business_id, 'email', i.email, 'role', i.role, 'status', i.status, 'expires_at', i.expires_at);
end $$;

create or replace function public.zella_admin_staff_invite_finalize(p_actor uuid, p_invitation_id uuid, p_auth_user_id uuid, p_existing_account boolean)
returns text language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_role text; i public.business_invitations; v_email text;
begin
  -- the server only, acting for an admin it verified; checked again here by user id, failing closed
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  select pa.role into v_role from public.platform_admins pa where pa.user_id = p_actor and pa.is_active;
  if p_actor is null or v_role is null
     or not (v_role in ('zella_owner', 'super_admin')
             or exists (select 1 from public.platform_role_permissions r where r.role = v_role and r.permission = 'businesses.manage')) then
    raise exception 'NOT_ALLOWED';
  end if;
  v_actor := p_actor;
  -- "sent" only after a real send: the gated sender sends nothing while invitation emails are off
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then
    return 'SWITCH_OFF';
  end if;
  select * into i from public.business_invitations where id = p_invitation_id for update;
  if not found then return 'NOT_FOUND'; end if;
  if i.role = 'owner' then return 'NOT_ALLOWED'; end if;
  if i.status not in ('pending', 'sent', 'failed') then return 'CLOSED'; end if;
  if i.expires_at is not null and i.expires_at <= now() then return 'EXPIRED'; end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then return 'BUSINESS_CLOSED'; end if;
  select lower(u.email) into v_email from auth.users u where u.id = p_auth_user_id;
  if v_email is null or v_email <> lower(i.email) then return 'EMAIL_MISMATCH'; end if;
  if exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = p_auth_user_id and m.status = 'active') then
    return 'ALREADY_MEMBER';
  end if;
  -- invited_at is the send: the 10 minute resend wait and the reminders count from the email (PR #169 review)
  update public.business_invitations set status = 'sent', auth_user_id = p_auth_user_id, last_error = null, invited_at = now(), updated_at = now() where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (i.business_id, v_actor, 'staff_invitation.sent', 'business_invitation', i.id,
          jsonb_build_object('email', lower(i.email), 'role', i.role, 'existing_account', coalesce(p_existing_account, false), 'by', 'platform_admin'));
  return 'sent';
end $$;

revoke all on function public.zella_admin_member_set_role(uuid, uuid, text, text, text), public.zella_admin_staff_invite(uuid, text, text, text, text)
  from public, anon;
grant execute on function public.zella_admin_member_set_role(uuid, uuid, text, text, text), public.zella_admin_staff_invite(uuid, text, text, text, text)
  to authenticated, service_role;
-- the finalizer: the server only (owner decision of 3 Dec 2026)
revoke all on function public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean) to service_role;

commit;
