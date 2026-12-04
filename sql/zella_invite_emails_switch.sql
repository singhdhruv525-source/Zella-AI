-- Zella Voice: the live switch for team invitation emails (NN-3, ARC-8; PR #169 review, owner approved 3 Dec 2026).
-- Purpose: an invitation email (Supabase Auth's invitation email for a new person, or a sign in link for someone who
-- already has an account) reaches a real address, so it sits behind a live switch like every other channel, off by
-- default. Both paths ask the database before calling Auth: the business app's staff-invite function and the admin
-- page's member_invite (owner-provision-business), which share one sender (staff-invite/logic.ts sendInvitation).
--   platform_settings.auth_invite_emails_live: false unless the Zella Voice owner switches it on. Like every platform
--     setting it is written only by the platform (service role); signed in people and signed out callers can't
--     write platform_settings (row security on, no policy, no grant).
--   zella_invite_email_gate(invitation, actor) -> { live } (server only): live true when the switch is on. When it is
--     off it records the dry run (audit invitation.email_dry_run on the invitation's own business, by the actor, with
--     the reason switch_off and the role; never the email address) and answers live false. The invitation stays as it
--     was (pending, or failed from an earlier try), so nothing reports it as sent. Codes: NOT_FOUND.
-- Who: service_role only (SEC-7); the edge function has already checked the caller (membership, or businesses.manage
-- and a two step sign in) before it asks.
-- Version guard (DB-3): the function absent or exactly this file's version, otherwise VERSION_MISMATCH. The setting is
-- added only if missing; a value the owner set is never changed. Safe to run twice.
-- Verify: tests/invite_emails_switch/run.sh. Rollback: sql/rollback/zella_invite_emails_switch_rollback.sql (drops the
-- function; keeps the setting row and every audit row).
-- Deploy order: deploy the staff-invite and owner-provision-business functions first (they answer NOT_INSTALLED and send
-- nothing until this is applied), then apply this (docs/admin/MANAGE_BACKEND.md, deploy order). Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_invite_email_gate(uuid,uuid)": "bfd08deec930f0267091bac2a10f2ac8",
    "public.zella_invite_send_release(uuid,uuid)": "53ce22e46e38dcdc111e9cacd97466d2"
  }';
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_invitations' and column_name = 'send_claim_until') then
    raise exception 'VERSION_MISMATCH: the send claim columns are missing: apply sql/zella_admin_staff_invite_manage.sql first';
  end if;
  if to_regprocedure('public.zella_setting(text,jsonb)') is null or to_regclass('public.business_invitations') is null
     or to_regclass('public.audit_logs') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

insert into public.platform_settings (key, value) values ('auth_invite_emails_live', 'false'::jsonb) on conflict (key) do nothing;

create or replace function public.zella_invite_email_gate(p_invitation_id uuid, p_actor uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare i public.business_invitations; v_claim uuid;
begin
  select * into i from public.business_invitations where id = p_invitation_id;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  if coalesce(public.zella_setting('auth_invite_emails_live', 'false'::jsonb) = 'true'::jsonb, false) then
    -- the send claim (owner decision 4 Dec 2026): one sender at a time, for 2 minutes; another finds it busy
    update public.business_invitations set send_claim = gen_random_uuid(), send_claim_until = now() + interval '2 minutes'
     where id = i.id and (send_claim_until is null or send_claim_until <= now())
    returning send_claim into v_claim;
    if v_claim is null then return jsonb_build_object('live', true, 'busy', true); end if;
    return jsonb_build_object('live', true, 'claim', v_claim);
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, p_actor, 'invitation.email_dry_run', 'business_invitation', i.id, null,
          jsonb_build_object('reason', 'switch_off', 'role', i.role));
  return jsonb_build_object('live', false, 'reason', 'switch_off');
end $$;

-- the sender ends its claim when it is done (sent, failed or refused); only its own claim
create or replace function public.zella_invite_send_release(p_invitation_id uuid, p_claim uuid)
returns boolean language sql security definer set search_path = public as $$
  with r as (update public.business_invitations set send_claim = null, send_claim_until = null
              where id = p_invitation_id and send_claim = p_claim returning 1)
  select exists (select 1 from r);
$$;

revoke all on function public.zella_invite_email_gate(uuid, uuid), public.zella_invite_send_release(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_invite_email_gate(uuid, uuid), public.zella_invite_send_release(uuid, uuid) to service_role;

commit;
