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
-- Who can do what after it: only the server runs the gate; signed in and signed out callers can't (SEC-7). The switch is
-- turned on and off through the existing live switch functions.
-- Dependencies: sql/zella_live_switches.sql (built, not applied: apply it first).
-- Version guard (DB-3): the gate absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing changes.
-- Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Deploy: this file, then staff-invite and owner-provision-business (each sends nothing while the gate can't be
-- asked). The switch stays off until launch; at launch the owner turns it on once, its own approval (D-113, D-145,
-- docs/admin/DEPLOY_ORDER.md). While it is off Finish setup still switches the business on and the owner's invitation
-- is saved, not emailed (D-145). Zella Voice's own admin invitations never ask the gate and always send (D-146). Verify: tests/invite_emails_switch/run.sh;
-- select value from platform_settings where key = 'auth_invite_emails_live'; (false).
-- Rollback: sql/rollback/zella_invite_email_gate_rollback.sql (refuses while the switch is on or a request waits; keeps
-- the dry run records). Needs the owner's approval before production (NN-4).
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
    "public.zella_invite_email_gate(uuid,uuid)": "7bb7a7f7e9a2262a75e0f43209b30f37"
  }';
begin
  if to_regclass('public.live_switch_catalog') is null or to_regclass('public.business_invitations') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql first';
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

do $$ begin
  if md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure)) <> '7bb7a7f7e9a2262a75e0f43209b30f37' then
    raise exception 'VERSION_MISMATCH: zella_invite_email_gate after the change is not this file''s version';
  end if;
end $$;
commit;
