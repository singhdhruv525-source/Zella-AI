-- Zella Voice: change a member's role from the admin business page (#169 rebuild R7, docs/admin/PR169_REBUILD_PLAN.md
-- item 6; owner decision D-115 of 5 Dec 2026; rules TEN-9, TEN-7, SEC-7, SEC-18, DB-13).
-- Before this file an admin could deactivate, reactivate and reset a member's two step sign in from the business page
-- (sql/zella_business_member_admin.sql), but not change their role.
--   zella_admin_member_set_role(actor, business, member, role, expected role, reason): server only (the edge action
--   member_set_role, which checked the admin's session and two step sign in; the database checks the admin again:
--   businesses.manage, NOT_ALLOWED). Manager, staff and viewer as the new role, never from or to Admin: nobody is made an owner and an owner is never
--   changed here (D-115: that waits for ownership transfer, G4), OWNER_NOT_HERE. A reason of 10 to 300 characters
--   (REASON_REQUIRED). One change to the business's members at a time (the business row is held), only from the role
--   the page showed (STALE), never to the same role (NO_CHANGE). A member of another business is NOT_MEMBER (TEN-7).
--   Every active owner of the business is told in the app, one notification each (L1, owner 5 Dec 2026, as D-151; no
--   name or email address in it, UX-24).
--   The member's status is kept (a deactivated member stays deactivated). Audit member.role_changed on that business
--   (role before and after, the reason) in the same transaction. Codes: NOT_ALLOWED, BAD_ROLE, OWNER_NOT_HERE,
--   ADMIN_OWNER_ONLY (L2, owner 5 Dec 2026: from here a member is made at most a Manager; only the business owner makes
--   an Admin, REQ-LC-06; and only they change an Admin's role, down included, owner 5 Dec 2026), REASON_REQUIRED,
--   NOT_FOUND, NOT_MEMBER, STALE, NO_CHANGE, OPEN_INVITATION (a member who isn't active has an open
--   invitation to this business: accepting it would give them its role back, so it is closed first). Answer { user_id, role, before, status }.
-- Who can do what after it: admins with businesses.manage change admin, manager, staff and viewer roles through the
-- edge; signed in and signed out callers can't run it (SEC-7). The business app's own team page is unchanged.
-- Dependencies: sql/zella_number_orders.sql (zella_actor_can; applied).
-- Version guard (DB-3): the function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Deploy: this file, then owner-provision-business (member_set_role answers that it needs the update until then), then
-- the web build. Verify: tests/admin_member_role/run.sh.
-- Rollback: sql/rollback/zella_admin_member_role_rollback.sql (drops the function; keeps every member and audit row).
-- Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ begin
  if to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regclass('public.business_members') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_number_orders.sql)';
  end if;
  if to_regprocedure('public.zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)'))) <> '0d66faddae749048064ac464f72a6f74' then
    raise exception 'VERSION_MISMATCH: a different zella_admin_member_set_role already exists';
  end if;
end $$;

create or replace function public.zella_admin_member_set_role(p_actor uuid, p_business uuid, p_user uuid, p_role text, p_expected text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m record; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  -- D-115: owners are made and changed only by ownership transfer
  if p_role = 'owner' then raise exception 'OWNER_NOT_HERE'; end if;
  if p_role is null or p_role not in ('admin', 'manager', 'staff', 'viewer') then raise exception 'BAD_ROLE'; end if;
  -- L2 (owner, 5 Dec 2026, replaces D-115 for this path): only the business owner makes someone an Admin (REQ-LC-06)
  if p_role = 'admin' then raise exception 'ADMIN_OWNER_ONLY'; end if;
  if length(v_reason) not between 10 and 300 then raise exception 'REASON_REQUIRED'; end if;
  -- one change to this business's members at a time
  perform 1 from public.businesses where id = p_business for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select user_id, role, status into m from public.business_members where business_id = p_business and user_id = p_user for update;
  if not found then raise exception 'NOT_MEMBER'; end if;
  if m.role = 'owner' then raise exception 'OWNER_NOT_HERE'; end if;
  -- owner, 5 Dec 2026: only the business owner changes an Admin's role, down included
  if m.role = 'admin' then raise exception 'ADMIN_OWNER_ONLY'; end if;
  -- only from what the page showed
  if m.role is distinct from p_expected then raise exception 'STALE'; end if;
  if m.role = p_role then raise exception 'NO_CHANGE'; end if;
  -- accepting an open invitation gives a member who isn't active the invitation's role back (zella_accept_staff_invitations_v2),
  -- which would silently undo this change: close the invitation first (CodeAnt, #697)
  if m.status <> 'active' and exists (select 1 from public.business_invitations i where i.business_id = p_business and i.auth_user_id = p_user
       and i.status in ('pending', 'sent') and i.role <> 'owner' and (i.expires_at is null or i.expires_at > now())) then
    raise exception 'OPEN_INVITATION';
  end if;
  update public.business_members set role = p_role where business_id = p_business and user_id = p_user;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, p_actor, 'member.role_changed', 'business_member', null,
          jsonb_build_object('user_id', p_user, 'role', m.role, 'status', m.status),
          jsonb_build_object('user_id', p_user, 'role', p_role, 'status', m.status, 'reason', v_reason));
  -- L1 (owner, 5 Dec 2026): the business's owners are always told, in the app, one notification each, as for an
  -- invitation (D-151); no name or email address in it, so a push carries no personal data (UX-24)
  perform public.zella_notify(p_business, 'member_role_changed_by_zella_voice', 'Zella Voice changed a role on your team',
                              -- the role names as the glossary writes them (Admin, Manager, Staff, Viewer); no "and why": the business app shows owners no
                              -- audit reason for a role change (UX-1)
                              'A Zella Voice admin changed a team member''s role from ' || initcap(m.role) || ' to ' || initcap(p_role)
                                || '. Open Team access to see who.',
                              'info', 'settings', p_user, o.user_id)
     from public.business_members o where o.business_id = p_business and o.role = 'owner' and o.status = 'active';
  return jsonb_build_object('user_id', p_user, 'role', p_role, 'before', m.role, 'status', m.status);
end $$;
revoke all on function public.zella_admin_member_set_role(uuid, uuid, uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.zella_admin_member_set_role(uuid, uuid, uuid, text, text, text) to service_role;

do $$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)'))) <> '0d66faddae749048064ac464f72a6f74' then
    raise exception 'VERSION_MISMATCH: zella_admin_member_set_role after the change is not this file''s version';
  end if;
end $$;
commit;
