-- Zella Voice: an invited owner seat grants no access after the invitation is rebound.
-- Needs zella_invitation_hardening.sql. Leaves active seats, stored rows and RPC grants unchanged.
-- Authenticated callers still need email proof; only a matching, open owner invitation can activate their seat.
-- Verify with tests/security/invitations_test.sql on an isolated database.
-- Rollback: sql/rollback/zella_owner_invitation_acceptance_rollback.sql.
-- WHY (CodeRabbit security fix, PR #218; TEN-3, SEC-19): production's zella_accept_my_invitations
-- (sql/zella_invitation_hardening.sql, md5 d7649fe0f057b69d8643c4f84ff8dbef) activated an invited owner seat when NO
-- owner invitation for that person existed. When a Zella Voice admin moves an owner invitation to a new recipient,
-- the former recipient's seat is left with no invitation bound to them, so that branch made them an active owner.
-- WHAT: an invited owner seat becomes active only with an open, unexpired owner invitation bound to this account and
-- its current address, locked first; the invitation is marked accepted and audited. Invited seats with no invitation
-- at all (none are created today: every owner seat comes with its invitation) stay invited until a new invitation is
-- sent.
-- VERSION GUARD (DB-3): production's md5 or this file's (cfa4400e99c3dc222b96278e62240057); otherwise VERSION_MISMATCH.
-- WHO CAN DO WHAT AFTER: unchanged grants (authenticated, service_role). VERIFY: md5 above.
begin;
do $$
declare v_version text := md5(pg_get_functiondef(to_regprocedure('public.zella_accept_my_invitations()')));
begin
  if v_version is null or v_version not in ('d7649fe0f057b69d8643c4f84ff8dbef', 'cfa4400e99c3dc222b96278e62240057') then
    raise exception 'VERSION_MISMATCH: zella_accept_my_invitations (%)', v_version;
  end if;
end $$;

create or replace function public.zella_accept_my_invitations() returns integer
language plpgsql security definer set search_path = public as $$
declare v_user uuid := auth.uid(); v_email text; v_count integer := 0; i record;
begin
  if v_user is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_session_proved_email() then return 0; end if;
  select lower(u.email) into v_email from auth.users u where u.id = v_user;

  -- Lock the authorizing invitation before touching the seat, in the same order as cancellation.
  -- A concurrent recipient change or cancellation must win first or wait for acceptance.
  for i in
    select inv.id, inv.business_id, inv.email from business_invitations inv
     where inv.auth_user_id = v_user and inv.role = 'owner' and lower(inv.email) = v_email
       and inv.status in ('pending', 'sent') and (inv.expires_at is null or inv.expires_at > now())
       and exists (select 1 from business_members m where m.business_id = inv.business_id
                   and m.user_id = v_user and m.role = 'owner' and m.status = 'invited')
     order by inv.id for update of inv
  loop
    update business_members m set status = 'active' from businesses b
     where m.business_id = i.business_id and m.business_id = b.id and b.cancelled_at is null
       and m.user_id = v_user and m.role = 'owner' and m.status = 'invited';
    if not found then continue; end if;

    update business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
    insert into audit_logs (user_id, action, business_id, entity_type, new_data)
    values (v_user, 'invitation.accepted', i.business_id, 'business_invitation', jsonb_build_object('email', i.email));
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

commit;
