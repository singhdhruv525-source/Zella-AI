-- Zella Voice: "joined your team" goes to the business's active owners when a Zella Voice admin invited the person
-- (#169 rebuild R8; owner decision D-151, relayed by the main session 5 Dec 2026; TEN-1, TEN-7, NN-1, DB-3).
-- Before this file zella_accept_staff_invitations_v2 (sql/zella_invitation_hardening.sql, applied) told only the
-- person who invited. For an invitation from the admin business page (sql/zella_admin_staff_invite.sql) that is a
-- Zella Voice admin, who is not on the business's team, so the business's owners were never told someone joined.
-- Now: the inviter is told when they are an active member of that business and the invitation came from the business
-- app (as before); otherwise each active owner of the business is told, one notification each, never the person who
-- just joined. An invitation from the admin business page is known by its staff_invited audit row (by platform_admin,
-- written in the same transaction as the invitation), never guessed from membership: a Zella Voice admin who is also
-- on the business's team still has the owners told. An admin page invitation never changes an owner or Admin of the
-- business, whatever their status (D-115, D-173): it is left open, reported as MEMBER_ROLE_PROTECTED, and no one is told. The words are unchanged.
-- Nothing else changes; zella_accept_staff_invitations (the old entry point) calls this function, so it follows.
-- Who can do what after it: unchanged (signed in people accept their own invitations).
-- Dependencies: sql/zella_invitation_hardening.sql (applied). Deploy with sql/zella_admin_staff_invite.sql.
-- Version guard (DB-3): the function must be production's version (md5 3f72c3b4acbe1033233f804cdf380285) or this
-- file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock.
-- Safe to run twice. Verify: tests/staff_joined_owners/run.sh.
-- Rollback: sql/rollback/zella_staff_joined_owners_rollback.sql (production's function exactly; keeps every row).
-- Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v text := md5(pg_get_functiondef('public.zella_accept_staff_invitations_v2()'::regprocedure));
begin
  if v not in ('3f72c3b4acbe1033233f804cdf380285', 'ba30cc355ea5335b80b8a70f6284baba') then
    raise exception 'VERSION_MISMATCH: zella_accept_staff_invitations_v2 is not the version this file was written against (%)', v;
  end if;
end $$;

create or replace function public.zella_accept_staff_invitations_v2() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid(); v_email text; v_proved boolean := public.zella_session_proved_email();
  i record; v_admin_page boolean; n_ok integer := 0; n_wait integer := 0; n_exp integer := 0; v_errors jsonb := '[]'::jsonb;
begin
  if v_user is null then raise exception 'NOT_SIGNED_IN'; end if;
  select lower(u.email) into v_email from auth.users u where u.id = v_user;

  -- invitations that ran out while waiting are closed, so the inviter sees "expired" and can send again
  with x as (
    update public.business_invitations set status = 'expired', updated_at = now()
     where auth_user_id = v_user and status in ('pending', 'sent') and role <> 'owner' and expires_at is not null and expires_at <= now()
    returning 1)
  select count(*) into n_exp from x;

  for i in select * from public.business_invitations
            where auth_user_id = v_user and status in ('pending', 'sent') and role <> 'owner'
              and (expires_at is null or expires_at > now())
            order by created_at for update loop
    if v_email is null or v_email <> lower(i.email) then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', 'EMAIL_CHANGED');
      continue;
    end if;
    if exists (select 1 from public.businesses where id = i.business_id and cancelled_at is not null) then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', 'BUSINESS_CLOSED');
      continue;
    end if;
    if not v_proved then n_wait := n_wait + 1; continue; end if;
    -- an invitation from the admin business page: its staff_invited audit row says by platform_admin
    v_admin_page := exists (select 1 from public.audit_logs a where a.business_id = i.business_id and a.entity_type = 'business_invitation'
                              and a.entity_id = i.id and a.action = 'staff_invited' and a.new_data ->> 'by' = 'platform_admin');
    -- it never changes an owner or Admin of this business, whatever their status (D-115, D-173): it stays open, and no
    -- one is told they joined
    if v_admin_page and exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                                  and m.role in ('owner', 'admin')) then
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', 'MEMBER_ROLE_PROTECTED');
      continue;
    end if;

    begin
      -- the person's membership row is held, so a role or status change to it waits; checked again under it (CodeAnt on
      -- #705)
      perform 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user for update;
      if v_admin_page and exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                                    and m.role in ('owner', 'admin')) then
        raise exception 'MEMBER_ROLE_PROTECTED';
      end if;
      insert into public.business_members (business_id, user_id, role, status) values (i.business_id, v_user, i.role, 'active')
      on conflict (business_id, user_id) do update set status = 'active', role = excluded.role
        where public.business_members.status <> 'active';   -- a removed member comes back with the invited role
      -- and after the write, which waits for a membership made at the same moment: an owner or Admin made meanwhile
      -- undoes this acceptance (the invitation stays open, no one is told)
      if v_admin_page and exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                                    and m.role in ('owner', 'admin')) then
        raise exception 'MEMBER_ROLE_PROTECTED';
      end if;
      update public.business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
      values (i.business_id, v_user, 'invitation.accepted', 'business_invitation', i.id, jsonb_build_object('email', i.email, 'role', i.role));
      -- the inviter is told when they are on this business's team and invited from the business app; an invitation
      -- from the admin business page (its staff_invited audit row says by platform_admin, never guessed from who is a
      -- member) or from someone who has left tells each active owner instead (#169 rebuild R8, D-151)
      if i.invited_by is not null
         and not v_admin_page
         and exists (select 1 from public.business_members m where m.business_id = i.business_id
                       and m.user_id = i.invited_by and m.status = 'active') then
        perform public.zella_notify(i.business_id, 'staff_joined', i.owner_name || ' joined your team', 'They signed in as ' || i.role || '.', 'info', 'settings', null, i.invited_by);
      elsif i.invited_by is not null then
        perform public.zella_notify(i.business_id, 'staff_joined', i.owner_name || ' joined your team', 'They signed in as ' || i.role || '.', 'info', 'settings', null, m.user_id)
           from public.business_members m where m.business_id = i.business_id and m.role = 'owner' and m.status = 'active' and m.user_id <> v_user;
      end if;
      n_ok := n_ok + 1;
    exception when others then
      -- e.g. the team is full (zella_team_capacity_trg): this invitation stays open, the others still apply
      v_errors := v_errors || jsonb_build_object('invitation_id', i.id, 'reason', left(sqlerrm, 120));
    end;
  end loop;
  -- owner seats waiting on the same proof (zella_accept_my_invitations activates them) are reported too
  if not v_proved then
    n_wait := n_wait + (select count(*) from public.business_members m join public.businesses b on b.id = m.business_id
                         where m.user_id = v_user and m.status = 'invited' and b.cancelled_at is null);
  end if;
  return jsonb_build_object('accepted', n_ok, 'needs_email_link', n_wait, 'expired', n_exp, 'errors', v_errors);
end $$;

do $$ begin
  if md5(pg_get_functiondef('public.zella_accept_staff_invitations_v2()'::regprocedure)) <> 'ba30cc355ea5335b80b8a70f6284baba' then
    raise exception 'VERSION_MISMATCH: the function after the change is not this file''s version';
  end if;
end $$;
commit;
