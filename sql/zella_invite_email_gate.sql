-- Zella Voice: the invitation emails switch (#169 rebuild R6, docs/admin/PR169_REBUILD_PLAN.md item 8; owner decision
-- D-113 of 5 Dec 2026; rules NN-3, ARC-8, SEC-7, TEN-1, PRV-7, DB-13).
-- Before this file every team and owner invitation called Supabase Auth's invitation email at once: a real email to a
-- real person with no live switch in front of it (NN-3).
--   1. The live switch auth_invite_emails_live, in the live switch list (sql/zella_live_switches.sql) and off
--      (platform_settings false). It is a normal live switch (D-113): turning it on needs two people (one asks, an
--      approver who didn't ask approves), turning it off is one person, and a direct write can't turn it on. This file
--      never turns it on, and a re-run never changes it.
--   2. zella_invite_email_gate(invitation, actor): server only; every invitation sender asks it right before it would
--      call Auth (staff-invite for the business app's team invitations; owner-provision-business for the owner's
--      invitation at Finish setup and Resend). Answers { live }. While the switch is off it answers live false and
--      records a dry run in the invitation's own business's activity (audit invitation.email_dry_run: who, the role,
--      the kind; never the email address, PRV-7); the sender then sends nothing. While on it answers live true and
--      records nothing. An unknown invitation is NOT_FOUND. The invitation row itself is never changed here.
--   3. zella_resend_invitation (Send again in the business app; owner decision D-187, 5 Dec 2026, UX-1): right after its
--      authorization checks it asks the switch, under the switch's own lock taken shared (a switch change waits for
--      it); while off it refuses INVITE_EMAILS_OFF and changes nothing (no 14 more days, no invitation limit counted).
--      Changed in place at one fixed place; the version it replaced is archived.
--   4. D-199 (owner, 5 Dec 2026): zella_resend_invitation then changes and counts nothing, even while on; Send again's
--      checks, limits and re-dating run in zella_staff_invite_resend(invitation, actor, send limits), server only, which
--      staff-invite calls right before the email (all or nothing; off: INVITE_EMAILS_OFF, nothing changed or counted).
-- Who can do what after it: only the server runs the gate; signed in and signed out callers can't (SEC-7). The switch is
-- turned on and off through the existing live switch functions. Send again: the same owners and admins as before, but
-- while the switch is off it is refused and changes nothing.
-- Dependencies: sql/zella_live_switches.sql and sql/zella_platform_approvers.sql (both built, not applied: apply them
-- first; the second makes turning a switch on take the two Zella Voice owners, D-113; without it this file refuses).
-- Version guard (DB-3): the gate absent or exactly this file's version, and zella_resend_invitation one of main's four
-- versions (production's bc0872cb..., zella_date_cosmetics' a0c7a9e4..., and either with
-- zella_invitation_resend_authorization's check, 9bac27f5... and 96986048...), or already this file's change of it;
-- otherwise VERSION_MISMATCH and nothing changes. Apply those two files first when they are approved: after this one
-- they refuse until their guards are rebuilt (docs/admin/DEPLOY_ORDER.md). Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Deploy: this file, then staff-invite and owner-provision-business (each sends nothing while the gate can't be
-- asked). The switch stays off until launch; at launch the owner turns it on once, its own approval (D-113, D-145,
-- docs/admin/DEPLOY_ORDER.md). While it is off Finish setup still switches the business on and the owner's invitation
-- is saved, not emailed (D-145). Zella Voice's own admin invitations never ask the gate and always send (D-146). Verify: tests/invite_emails_switch/run.sh;
-- select value from platform_settings where key = 'auth_invite_emails_live'; (false).
-- Rollback: sql/rollback/zella_invite_email_gate_rollback.sql (refuses while the switch is on or a request waits; keeps
-- the dry run records; puts zella_resend_invitation back exactly as archived). Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_invite_email_gate(uuid,uuid)": "7bb7a7f7e9a2262a75e0f43209b30f37",
    "public.zella_staff_invite_resend(uuid,uuid,jsonb)": "315b080ec6b9ba43e0ddb1c5b4ebfc0b"
  }';
begin
  if to_regclass('public.live_switch_catalog') is null or to_regclass('public.business_invitations') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql first';
  end if;
  -- D-113: turning this switch on takes the two Zella Voice owners, which zella_platform_approvers.sql provides (without
  -- it any active admin who can approve could turn it on; CodeAnt on #704)
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_platform_approvers.sql first (two owners turn this switch on, D-113)';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1. the switch, off; an existing value (the owners' choice) is never changed
insert into public.live_switch_catalog (key, sort) values ('auth_invite_emails_live', 25) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('auth_invite_emails_live', 'false'::jsonb) on conflict (key) do nothing;

-- 2. the gate every invitation sender asks before calling Auth
create or replace function public.zella_invite_email_gate(p_invitation uuid, p_actor uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare i public.business_invitations; v_live boolean;
begin
  select * into i from public.business_invitations where id = p_invitation;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  -- on only when set to true; missing or anything else is off (a dry run, ARC-8)
  v_live := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false);
  if not v_live then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (i.business_id, p_actor, 'invitation.email_dry_run', 'business_invitation', i.id, null,
            jsonb_build_object('role', i.role, 'kind', case when i.role = 'owner' then 'owner' else 'staff' end,
                               'reason', 'Invitation emails are switched off (auth_invite_emails_live)'));
  end if;
  return jsonb_build_object('live', v_live);
end $$;
revoke all on function public.zella_invite_email_gate(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_invite_email_gate(uuid, uuid) to service_role;

-- 3. Send again checks the switch first (owner decision D-187, 5 Dec 2026; UX-1, NN-3): zella_resend_invitation, right
-- after its authorization checks and before anything else, refuses INVITE_EMAILS_OFF while the switch is off, so a press
-- changes nothing (no 14 more days, no invitation limit counted, no email). Changed in place at one fixed line, as
-- zella_invitation_resend_authorization.sql does; accepted only from main's four versions (production's, date
-- cosmetics', and either with the resend authorization check), each to its own md5; anything else VERSION_MISMATCH.
-- The version it replaced is archived (zella_function_archive) for the rollback. Grants are kept (create or replace).
do $$
declare
  sig constant text := 'public.zella_resend_invitation(uuid)';
  versions constant jsonb := '{"bc0872cbffde6dc83f1bb89943aef9bf":"72d8d381ea0a50575411dcd0ad8bbc22",
                               "a0c7a9e4e89dbbe930f0b1a1aa41781b":"4046c1e0284549bc77c61efcb594df12",
                               "9bac27f52a66cdc8211352dfad9d2396":"8b2784077dd6906ed3be668af5e54171",
                               "969860489ef3702d74d58988c103af75":"f4b829df83ca6d2ae3c2dda6797c5fa1"}';
  anchor constant text := $line$  if i.status not in ('pending', 'sent', 'failed', 'expired')$line$;
  gate constant text := $gate$  /* zella_invite_email_gate (D-187): while invitation emails are off, Send again changes nothing. The switch's own lock,
     shared: a switch change waits for this resend, and this read sees one that committed first (CodeAnt on #704) */
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then raise exception 'INVITE_EMAILS_OFF'; end if;
  /* D-199: Send again's limits and re-dating moved to zella_staff_invite_resend, which staff-invite runs right before the
     email; this call changes and counts nothing */
  return;
$gate$;
  current_def text := pg_get_functiondef(to_regprocedure(sig));
  current_md5 text := md5(current_def);
  archived_md5 text;
  new_def text;
begin
  select definition_md5 into archived_md5 from public.zella_function_archive where migration = 'zella_invite_email_gate' and signature = sig;
  if archived_md5 is not null then
    if versions ->> archived_md5 = current_md5 then return; end if;   -- already applied: a re-run changes nothing
    raise exception 'VERSION_MISMATCH: % was changed after this file replaced it (md5 %)', sig, current_md5;
  end if;
  new_def := replace(current_def, anchor, gate || anchor);
  if versions ->> current_md5 is null or md5(new_def) is distinct from (versions ->> current_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written against (md5 %)', sig, current_md5;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_invite_email_gate', sig, current_def, current_md5);
  execute new_def;
end $$;


-- 4. D-199 (owner, 5 Dec 2026): Send again from the business app runs here, server only, called by staff-invite right
-- before the email: the actor's role in the invitation's own business (TEN-3), the invitation's status, the switch
-- under its own lock taken shared (a switch change waits; off: INVITE_EMAILS_OFF), the 10 minute wait, the business's
-- invitation limits (as zella_resend_invitation counted them) and staff-invite's email limits (p_send_limits, its
-- SEND_LIMITS as [key, max, seconds]), then the re-dating. Any refusal changes and counts nothing (the counters roll
-- back with it), so a Send again while emails are off changes nothing, even when they go off after the press (D-187).
-- Answers ok or a stable code (DB-12). p_actor must always be the verified signed in user (staff-invite passes its session's
-- user id), never a value from a request body (TEN-4).
create or replace function public.zella_staff_invite_resend(p_invitation uuid, p_actor uuid, p_send_limits jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare i public.business_invitations; v_role text; l jsonb; v_day boolean;
begin
  select * into i from public.business_invitations where id = p_invitation for update;
  if i.id is null then return 'NOT_FOUND'; end if;
  select m.role into v_role from public.business_members m
   where m.business_id = i.business_id and m.user_id = p_actor and m.status = 'active';
  if v_role is null or v_role not in ('owner', 'admin') or i.role = 'owner' then return 'NOT_ALLOWED'; end if;
  if i.role = 'admin' and v_role <> 'owner' then return 'ONLY_OWNER_CAN_INVITE_ADMIN'; end if;
  if i.status not in ('pending', 'sent', 'failed', 'expired') then return 'CANNOT_RESEND'; end if;
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then
    return 'INVITE_EMAILS_OFF';
  end if;
  if i.status = 'sent' and i.invited_at is not null and i.invited_at > now() - interval '10 minutes' then return 'RESEND_TOO_SOON'; end if;
  -- the day limit on the business's own day once zella_date_cosmetics.sql gives zella_rate_limit_day (as its
  -- zella_resend_invitation does), until then the rolling day production's does (CodeAnt on #704)
  if to_regprocedure('public.zella_rate_limit_day(text,integer,uuid)') is not null then
    -- called by name at run time: the helper may not exist when this function is made
    execute 'select public.zella_rate_limit_day($1, 60, $2)' into v_day using 'invite:business:' || i.business_id::text || ':d', i.business_id;
  else
    v_day := public.zella_rate_limit('invite:business:' || i.business_id::text || ':d', 60, 86400);
  end if;
  if not public.zella_rate_limit('invite:business:' || i.business_id::text || ':h', 20, 3600) or not v_day then
    raise exception 'TOO_MANY_INVITES';
  end if;
  for l in select * from jsonb_array_elements(coalesce(p_send_limits, '[]'::jsonb)) loop
    if not public.zella_rate_limit(l ->> 0, (l ->> 1)::integer, (l ->> 2)::integer) then raise exception 'TOO_MANY_EMAILS'; end if;
  end loop;
  update public.business_invitations set status = 'pending', reminder_count = 0, last_reminded_at = null, last_error = null,
    invited_at = now(), expires_at = now() + interval '14 days', updated_at = now() where id = i.id;
  return 'ok';
exception when raise_exception then
  if sqlerrm in ('TOO_MANY_INVITES', 'TOO_MANY_EMAILS') then return sqlerrm; end if;
  raise;
end $$;
revoke all on function public.zella_staff_invite_resend(uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.zella_staff_invite_resend(uuid, uuid, jsonb) to service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_staff_invite_resend(uuid,uuid,jsonb)'::regprocedure)) <> '315b080ec6b9ba43e0ddb1c5b4ebfc0b' then
    raise exception 'VERSION_MISMATCH: zella_staff_invite_resend after the change is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure)) <> '7bb7a7f7e9a2262a75e0f43209b30f37' then
    raise exception 'VERSION_MISMATCH: zella_invite_email_gate after the change is not this file''s version';
  end if;
end $$;
commit;
