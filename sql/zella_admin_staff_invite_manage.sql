-- Zella Voice: Send again and Cancel for a staff invitation from the admin business page (#169 rebuild R8,
-- docs/admin/PR169_REBUILD_PLAN.md item 7; owner decisions D-113 and D-115 of 5 Dec 2026; rules TEN-3, TEN-7, SEC-7,
-- SEC-18, DB-8, DB-13, NN-3).
-- Before this file only a member of the business could send a staff invitation again or cancel it
-- (zella_resend_invitation, zella_cancel_invitation), so one whose email was held (invitation emails off), failed or
-- never finished had no way out from the admin page.
--   zella_admin_staff_invite_resend(actor, business, invitation, reason, send limits): the admin page's Send again step.
--     staff-invite (asPlatformAdmin, resend) runs it right before the email, after its first switch check (D-199 and
--     D-187 on the admin path: a switch turned off before it changes nothing), and hands it the email limits. It reopens
--     the invitation the way the business app's step does (pending, error and reminders cleared, invited now, 14 days
--     to accept), all or nothing: only an invitation made on the admin page (NOT_ADMIN_INVITATION), never an Admin one
--     (ADMIN_OWNER_ONLY, D-173); INVITE_EMAILS_OFF under the switch's shared lock; D-150 (PAUSED_FOR_PAYMENT, or
--     PAYMENT_STOP_UNKNOWN when the answer can't be read); RESEND_TOO_SOON within 10 minutes of an email that went
--     out; ALREADY_INVITED; the plan's seats for a failed or expired one (TEAM_LIMIT_REACHED, checked again under the
--     business row's lock); the business's shared counters of 20 an hour and 60 a day (TOO_MANY_INVITES) and the
--     email limits (TOO_MANY_EMAILS). Locks in one order with every invitation writer: the invitation, the switch's
--     shared lock, the hour and day counters, the business row. Audit staff_invitation.resend_requested (status before
--     and after, role, reason_given, by platform_admin; the reason text in staff_invitation_admin_reasons, TEN-9).
--     Answer { id, business_id, role, status, expires_at }.
--   zella_admin_staff_invite_cancel(actor, business, invitation, reason): revoked (as zella_cancel_invitation), so its
--     link stops working. Audit invitation_revoked (status before, role, reason_given, by platform_admin; the text
--     in staff_invitation_admin_reasons).
--     Answer { id, business_id, status: 'revoked', before }.
-- Both: server only (staff-invite's Send again and the edge action member_invite_cancel, which checked the admin's
-- session and two step sign in; the database checks the admin again: businesses.manage, NOT_ALLOWED). The invitation must
-- belong to the business named (NOT_FOUND otherwise; TEN-3), must not be an owner invitation (OWNER_NOT_HERE: it has its
-- own Resend and Cancel, D-115) and must still be open (pending, sent, failed or expired; CLOSED otherwise). A cancelled
-- business is BUSINESS_CLOSED. A reason of 10 to 300 characters (REASON_REQUIRED). The invitation row is held, so two
-- changes to one invitation run one at a time. No email address is copied into the audit rows (PRV-1, PRV-7).
-- Who can do what after it: admins with businesses.manage, through the edge; signed in and signed out callers can't
-- run either function (SEC-7). The business app is unchanged.
-- Dependencies: sql/zella_admin_staff_invite.sql (its unique index), sql/zella_number_orders.sql (zella_actor_can),
-- sql/zella_invite_email_gate.sql (the auth_invite_emails_live switch), sql/zella_resend_lock_order.sql (#722: the
-- business app's Send again counts hour then day, as this file's does; the file stops with RESEND_ORDER_MISSING before).
-- Version guard (DB-3): each function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Deploy: after sql/zella_admin_staff_invite.sql, then owner-provision-business and the web build. Verify:
-- tests/admin_staff_invite_manage/run.sh.
-- Rollback: sql/rollback/zella_admin_staff_invite_manage_rollback.sql (drops both functions; keeps every invitation and
-- audit row). Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite_resend(uuid,uuid,uuid,text,jsonb)": "95bdfb4818cb94e4ba406440b8e23436",
    "public.zella_admin_staff_invite_cancel(uuid,uuid,uuid,text)": "74c1f73941762aeaa85ab2c3d7906e4e"
  }';
begin
  -- D-150 is a hard gate, not only a written hold: nothing here applies until the failed payment stop check exists
  if to_regprocedure('public.zella_payment_stop(uuid)') is null or to_regprocedure('public.zella_payment_stop_note(uuid,text)') is null then
    raise exception 'PAYMENT_STOP_MISSING: D-150 needs the failed payment stop check (sql/zella_payment_stop.sql, #671) applied first';
  end if;
  if to_regclass('public.business_invitations_one_open_staff') is null or to_regclass('public.staff_invitation_admin_reasons') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null
     or to_regprocedure('public.zella_rate_limit_day(text,integer,uuid)') is null
     or to_regprocedure('public.zella_entitlement_allows(uuid,text,numeric)') is null
     or to_regprocedure('public.zella_admin_staff_invite_hold_subscription(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_admin_staff_invite.sql first';
  end if;
  -- an earlier 4 argument draft of Send again would be a second callable overload: never left next to this one
  if to_regprocedure('public.zella_admin_staff_invite_resend(uuid,uuid,uuid,text)') is not null then
    raise exception 'OLD_RESEND_SIGNATURE: zella_admin_staff_invite_resend(uuid, uuid, uuid, text) exists; a person drops it first';
  end if;
  if not exists (select 1 from public.platform_settings where key = 'auth_invite_emails_live') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_invite_email_gate.sql first';
  end if;
  -- the business app's Send again must count the invitation limits hour then day, as this file does
  -- (sql/zella_resend_lock_order.sql, #722): with opposite orders the two could deadlock (CodeAnt on #705). Checked by
  -- what the function does, not by a version: its hour counter comes before its day counter
  if to_regprocedure('public.zella_staff_invite_resend(uuid,uuid,jsonb)') is null
     or strpos(pg_get_functiondef(to_regprocedure('public.zella_staff_invite_resend(uuid,uuid,jsonb)')), ''':h''') = 0
     or strpos(pg_get_functiondef(to_regprocedure('public.zella_staff_invite_resend(uuid,uuid,jsonb)')), ''':h''')
        > strpos(pg_get_functiondef(to_regprocedure('public.zella_staff_invite_resend(uuid,uuid,jsonb)')), ''':d''') then
    raise exception 'RESEND_ORDER_MISSING: apply sql/zella_resend_lock_order.sql (#722) first, so every Send again counts hour then day';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_staff_invite_resend(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text,
                                                                   p_send_limits jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text := btrim(coalesce(p_reason, '')); i public.business_invitations; x public.business_invitations; v_stop jsonb; l jsonb;
  v_audit uuid;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_reason) not between 10 and 300 then raise exception 'REASON_REQUIRED'; end if;
  -- the invitation first, held, as the business app's Send again does (zella_staff_invite_resend: the invitation, then
  -- the switch's lock, then the counters), so the two can't deadlock around a switch change (CodeAnt on #705); only the
  -- business named is looked at (TEN-3), and a refusal below counts nothing
  select * into i from public.business_invitations where id = p_invitation and business_id = p_business for update;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  if i.role = 'owner' then raise exception 'OWNER_NOT_HERE'; end if;
  -- D-173: an Admin invitation the business app made is never sent again from the admin path; nothing changes
  if i.role = 'admin' then raise exception 'ADMIN_OWNER_ONLY'; end if;
  -- only an invitation made on the admin business page (its staff_invited audit row by platform_admin, written with it):
  -- one the business app made is sent again from there, and the admin email path would refuse it (CodeAnt on #705)
  if not exists (select 1 from public.audit_logs a where a.business_id = i.business_id and a.entity_type = 'business_invitation'
                   and a.entity_id = i.id and a.action = 'staff_invited' and a.new_data ->> 'by' = 'platform_admin') then
    raise exception 'NOT_ADMIN_INVITATION';
  end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then raise exception 'CLOSED'; end if;
  -- D-150: refused while the business is paused for payment (a dry run is recorded and goes ahead, D-125)
  -- an answer that can't be read refuses (fails closed, CodeAnt on #705)
  v_stop := public.zella_payment_stop_note(i.business_id, 'writes');
  if v_stop is null or jsonb_typeof(v_stop -> 'enforced') is distinct from 'boolean' then raise exception 'PAYMENT_STOP_UNKNOWN'; end if;
  if (v_stop ->> 'enforced')::boolean then raise exception 'PAUSED_FOR_PAYMENT'; end if;
  -- D-187: while invitation emails are off, Send again changes nothing (no row change, no audit row, no limit counted).
  -- The switch's own lock, shared, as zella_resend_invitation takes it (sql/zella_invite_email_gate.sql)
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then
    raise exception 'INVITE_EMAILS_OFF';
  end if;
  -- the business app's resend rule (zella_invitation_limits): only after an email actually went out
  if i.status = 'sent' and i.invited_at is not null and i.invited_at > now() - interval '10 minutes' then raise exception 'RESEND_TOO_SOON'; end if;
  if i.status in ('failed', 'expired') and exists (select 1 from public.business_invitations o where o.business_id = i.business_id
       and lower(o.email) = lower(i.email) and o.id <> i.id and o.status in ('pending', 'sent')) then
    raise exception 'ALREADY_INVITED';
  end if;
  -- reopening takes a seat again (only open invitations count); zella_team_capacity_trg checks inserts only. Checked
  -- here so a full plan counts nothing, and again below under the lock
  if i.status in ('failed', 'expired') and not public.zella_entitlement_allows(i.business_id, 'team_members', 1) then
    raise exception 'TEAM_LIMIT_REACHED';
  end if;
  -- one lock order for every invitation writer: the invitation (held above), the switch's shared lock, then the hour
  -- and day counters (as zella_invite_staff and, after #722, zella_staff_invite_resend count them), then the business
  -- row, as the seat check holds it for every writer, so no two paths can deadlock (CodeAnt on #705)
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600)
     or not public.zella_rate_limit_day('invite:business:' || i.business_id::text || ':d', 60, i.business_id) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  -- the email limits staff-invite hands this step (it runs right before the email, D-199 and D-187 on the admin path):
  -- counted here with everything else, so a refusal changes and counts nothing
  for l in select * from jsonb_array_elements(coalesce(p_send_limits, '[]'::jsonb)) loop
    if not public.zella_rate_limit(l ->> 0, (l ->> 1)::integer, (l ->> 2)::integer) then raise exception 'TOO_MANY_EMAILS'; end if;
  end loop;
  perform 1 from public.businesses b where b.id = i.business_id for update of b;
  -- a cancellation meanwhile is honored, as the admin invite does
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  -- D-150 once more under the lock: a stop that began while this waited is honored, and nothing is saved or counted
  -- (the whole call is undone). Read only here; the first check recorded it (CodeAnt on #705)
  -- the subscription row too, shared, after the business row and without ever waiting on it (CodeAnt on #705)
  perform public.zella_admin_staff_invite_hold_subscription(i.business_id);
  -- the payment stop switch's own lock, shared, as #676's write guard and the invitation email gate take it, held to
  -- commit: a switch change waits for this check, and this read sees one that committed first (CodeAnt P1 on #705).
  -- Last in the lock order: the invitation, the emails switch, the counters, the business row, the subscription, then this
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
  v_stop := public.zella_payment_stop(i.business_id);
  if v_stop is null or jsonb_typeof(v_stop -> 'enforced') is distinct from 'boolean' then raise exception 'PAYMENT_STOP_UNKNOWN'; end if;
  if (v_stop ->> 'enforced')::boolean then raise exception 'PAUSED_FOR_PAYMENT'; end if;
  if i.status in ('failed', 'expired') and not public.zella_entitlement_allows(i.business_id, 'team_members', 1) then
    raise exception 'TEAM_LIMIT_REACHED';
  end if;
  begin
    update public.business_invitations set status = 'pending', reminder_count = 0, last_reminded_at = null, last_error = null,
           invited_at = now(), expires_at = now() + interval '14 days', updated_at = now()
     where id = i.id returning * into x;
  exception when unique_violation then
    raise exception 'ALREADY_INVITED';   -- the business app opened one for this email at the same moment
  end;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, p_actor, 'staff_invitation.resend_requested', 'business_invitation', i.id,
          jsonb_build_object('status', i.status),
          jsonb_build_object('status', 'pending', 'role', i.role, 'reason_given', true, 'by', 'platform_admin'))
  returning id into v_audit;
  -- the reason text where business members never read it (TEN-9; sql/zella_admin_staff_invite.sql)
  insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason)
  values (i.business_id, i.id, v_audit, 'staff_invitation.resend_requested', p_actor, v_reason);
  return jsonb_build_object('id', x.id, 'business_id', x.business_id, 'role', x.role, 'status', x.status, 'expires_at', x.expires_at);
end $$;

create or replace function public.zella_admin_staff_invite_cancel(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text := btrim(coalesce(p_reason, '')); i public.business_invitations; v_audit uuid;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_reason) not between 10 and 300 then raise exception 'REASON_REQUIRED'; end if;
  select * into i from public.business_invitations where id = p_invitation for update;
  if i.id is null or i.business_id is distinct from p_business then raise exception 'NOT_FOUND'; end if;
  if i.role = 'owner' then raise exception 'OWNER_NOT_HERE'; end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then raise exception 'CLOSED'; end if;
  update public.business_invitations set status = 'revoked', updated_at = now() where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, p_actor, 'invitation_revoked', 'business_invitation', i.id,
          jsonb_build_object('status', i.status),
          jsonb_build_object('status', 'revoked', 'role', i.role, 'reason_given', true, 'by', 'platform_admin'))
  returning id into v_audit;
  insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason)
  values (i.business_id, i.id, v_audit, 'invitation_revoked', p_actor, v_reason);
  return jsonb_build_object('id', i.id, 'business_id', i.business_id, 'status', 'revoked', 'before', i.status);
end $$;

revoke all on function public.zella_admin_staff_invite_resend(uuid, uuid, uuid, text, jsonb), public.zella_admin_staff_invite_cancel(uuid, uuid, uuid, text)
  from public, anon, authenticated;
grant execute on function public.zella_admin_staff_invite_resend(uuid, uuid, uuid, text, jsonb), public.zella_admin_staff_invite_cancel(uuid, uuid, uuid, text)
  to service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_admin_staff_invite_resend(uuid,uuid,uuid,text,jsonb)'::regprocedure)) <> '95bdfb4818cb94e4ba406440b8e23436'
     or md5(pg_get_functiondef('public.zella_admin_staff_invite_cancel(uuid,uuid,uuid,text)'::regprocedure)) <> '74c1f73941762aeaa85ab2c3d7906e4e' then
    raise exception 'VERSION_MISMATCH: a function after the change is not this file''s version';
  end if;
end $$;
commit;
