-- Zella Voice: undo sql/zella_staff_joined_owners.sql exactly (#169 rebuild R8): puts back production's
-- zella_accept_staff_invitations_v2 (sql/zella_invitation_hardening.sql, md5 3f72c3b4acbe1033233f804cdf380285), which
-- tells only the person who invited. Every member, invitation and notification is kept (DB-4). A function that is
-- neither version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Verify: tests/staff_joined_owners/run.sh.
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
    raise exception 'ROLLBACK_DRIFT: zella_accept_staff_invitations_v2 is not the version sql/zella_staff_joined_owners.sql installed (%)', v;
  end if;
end $$;

create or replace function public.zella_accept_staff_invitations_v2() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_user uuid := auth.uid(); v_email text; v_proved boolean := public.zella_session_proved_email();
  i record; n_ok integer := 0; n_wait integer := 0; n_exp integer := 0; v_errors jsonb := '[]'::jsonb;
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

    begin
      insert into public.business_members (business_id, user_id, role, status) values (i.business_id, v_user, i.role, 'active')
      on conflict (business_id, user_id) do update set status = 'active', role = excluded.role
        where public.business_members.status <> 'active';   -- a removed member comes back with the invited role
      update public.business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
      values (i.business_id, v_user, 'invitation.accepted', 'business_invitation', i.id, jsonb_build_object('email', i.email, 'role', i.role));
      if i.invited_by is not null then
        perform public.zella_notify(i.business_id, 'staff_joined', i.owner_name || ' joined your team', 'They signed in as ' || i.role || '.', 'info', 'settings', null, i.invited_by);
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
  if md5(pg_get_functiondef('public.zella_accept_staff_invitations_v2()'::regprocedure)) <> '3f72c3b4acbe1033233f804cdf380285' then
    raise exception 'ROLLBACK_DRIFT: the function after the rollback is not production''s version';
  end if;
end $$;
commit;
