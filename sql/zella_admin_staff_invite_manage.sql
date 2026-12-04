-- Zella Voice: resend and cancel a staff invitation from the admin's business page (owner decision, 3 Dec 2026; PR #169
-- review, architecture finding 3; SEC-18, SEC-19, DB-13, TEN-3).
-- Purpose: a platform admin with businesses.manage creates a staff invitation (zella_admin_staff_invite, member_invite),
-- but only a member of the business could resend or cancel it (zella_resend_invitation, zella_cancel_invitation), so an
-- invitation whose email was skipped (invitation emails off), failed or never finished had no platform way out. Now:
--   zella_admin_staff_invite_resend(business, invitation, reason): reopens it the way the business app's resend does
--     (pending, error and reminders cleared, invited now, expires in 14 days). The same limits: RESEND_TOO_SOON within 10
--     minutes of an email that went out, and the business's shared invitation limits (20 an hour, 60 a day:
--     TOO_MANY_INVITES). Audit staff_invitation.resend_requested (status before and after, email, role, reason, by
--     platform_admin). Nothing is sent here: the edge action member_invite_resend then sends it through the one
--     staff-invite path, which asks the invitation email switch first (zella_invite_email_gate: off records a dry run
--     and sends nothing; NN-3, ARC-8). Answer { id, business_id, email, role, status, expires_at }.
--   zella_admin_staff_invite_cancel(business, invitation, reason): revoked (as zella_cancel_invitation), so its link
--     stops working. Audit invitation_revoked (status before, email, role, reason, by platform_admin).
--     Answer { id, business_id, status: 'revoked', before }.
-- Both: businesses.manage and a two step sign in (zella_admin_require, zella_mfa_satisfied; NOT_ALLOWED, MFA_REQUIRED);
-- business members never pass. The invitation must belong to the business named (NOT_FOUND otherwise; TEN-3), must not
-- be an owner invitation (OWNER_INVITE_NOT_HERE: it has its own flow) and must still be open (pending, sent, failed or
-- expired; CLOSED otherwise). A cancelled business is BUSINESS_CLOSED. The reason is 5 to 300 characters
-- (REASON_REQUIRED). The invitation row is held, so two changes to one invitation run one at a time.
-- A resend never reopens an invitation next to another open one for the same business and email (ALREADY_INVITED,
-- as create; PR #169 review), and the partial unique index business_invitations_one_open_staff (business, lower
-- email, open staff invitations: pending or sent) makes two open ones impossible even for requests at the same time,
-- also through the business app (its write is refused with a unique violation). If open duplicates already exist the
-- migration stops with OPEN_DUPLICATES and how many, and changes nothing: they are resolved by a person first.
-- The send claim (owner decision 4 Dec 2026): business_invitations.send_claim and send_claim_until, taken by
-- zella_invite_email_gate (sql/zella_invite_emails_switch.sql, applied later) for 2 minutes right before an email goes
-- out and released by the sender when it ends. Send again is refused (SEND_IN_PROGRESS) while a claim is active, so it
-- never reopens an invitation whose email may be on its way. A claim whose sender was lost lapses by itself.
-- Version guard (DB-3): each function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Safe to run twice.
-- Verify: tests/admin_staff_invite_manage/run.sh. Rollback: sql/rollback/zella_admin_staff_invite_manage_rollback.sql
-- (drops both functions; keeps every invitation and audit row). Needs the owner's approval before it is applied to
-- production.
begin;

do $$
declare s text; n integer;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite_resend(uuid,uuid,text)": "ca186d59d49fcc2983f8847655cfdb53",
    "public.zella_admin_staff_invite_cancel(uuid,uuid,text)": "a29b3a584e079661b2c5a8af746cd649"
  }';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null
     or to_regclass('public.business_invitations') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- the index below needs no two open staff invitations for one business and email; never resolved by guessing
  select count(*) into n from (select 1 from public.business_invitations where status in ('pending', 'sent') and role <> 'owner'
                               group by business_id, lower(email) having count(*) > 1) d;
  if n > 0 and to_regclass('public.business_invitations_one_open_staff') is null then
    raise exception 'OPEN_DUPLICATES: % business and email pairs have more than one open staff invitation; resolve them first', n;
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_staff_invite_resend(p_business_id uuid, p_invitation_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); i public.business_invitations;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  select * into i from public.business_invitations where id = p_invitation_id for update;
  -- the business that owns the row, never only the one the page named (TEN-3)
  if i.id is null or i.business_id is distinct from p_business_id then raise exception 'NOT_FOUND'; end if;
  if i.role = 'owner' then raise exception 'OWNER_INVITE_NOT_HERE'; end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then raise exception 'CLOSED'; end if;
  -- an email of it may be on its way: never reopen it under a sender that holds its claim
  if i.send_claim_until is not null and i.send_claim_until > now() then raise exception 'SEND_IN_PROGRESS'; end if;
  -- the business app's resend rules (zella_invitation_limits): only after an email actually went out
  if i.status = 'sent' and i.invited_at is not null and i.invited_at > now() - interval '10 minutes' then raise exception 'RESEND_TOO_SOON'; end if;
  -- never two open invitations for one email (create's rule); the index below also holds it for requests at once
  if i.status in ('failed', 'expired') and exists (select 1 from public.business_invitations o where o.business_id = i.business_id
       and lower(o.email) = lower(i.email) and o.id <> i.id and o.status in ('pending', 'sent')) then
    raise exception 'ALREADY_INVITED';
  end if;
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600)
     or not public.zella_rate_limit('invite:business:' || i.business_id::text || ':d', 60, 86400) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  update public.business_invitations set status = 'pending', reminder_count = 0, last_reminded_at = null, last_error = null,
         invited_at = now(), expires_at = now() + interval '14 days', updated_at = now()
   where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, v_actor, 'staff_invitation.resend_requested', 'business_invitation', i.id,
          jsonb_build_object('status', i.status),
          jsonb_build_object('status', 'pending', 'email', lower(i.email), 'role', i.role, 'reason', v_reason, 'by', 'platform_admin'));
  return (select jsonb_build_object('id', x.id, 'business_id', x.business_id, 'email', x.email, 'role', x.role, 'status', x.status, 'expires_at', x.expires_at)
            from public.business_invitations x where x.id = i.id);
end $$;

create or replace function public.zella_admin_staff_invite_cancel(p_business_id uuid, p_invitation_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); i public.business_invitations;
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  select * into i from public.business_invitations where id = p_invitation_id for update;
  if i.id is null or i.business_id is distinct from p_business_id then raise exception 'NOT_FOUND'; end if;
  if i.role = 'owner' then raise exception 'OWNER_INVITE_NOT_HERE'; end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then raise exception 'CLOSED'; end if;
  update public.business_invitations set status = 'revoked', updated_at = now() where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, v_actor, 'invitation_revoked', 'business_invitation', i.id,
          jsonb_build_object('status', i.status),
          jsonb_build_object('status', 'revoked', 'email', lower(i.email), 'role', i.role, 'reason', v_reason, 'by', 'platform_admin'));
  return jsonb_build_object('id', i.id, 'business_id', i.business_id, 'status', 'revoked', 'before', i.status);
end $$;

alter table public.business_invitations add column if not exists send_claim uuid;
alter table public.business_invitations add column if not exists send_claim_until timestamptz;

create unique index if not exists business_invitations_one_open_staff on public.business_invitations (business_id, lower(email))
  where status in ('pending', 'sent') and role <> 'owner';

revoke all on function public.zella_admin_staff_invite_resend(uuid, uuid, text), public.zella_admin_staff_invite_cancel(uuid, uuid, text) from public, anon;
grant execute on function public.zella_admin_staff_invite_resend(uuid, uuid, text), public.zella_admin_staff_invite_cancel(uuid, uuid, text) to authenticated, service_role;

commit;
