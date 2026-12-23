-- Zella Voice: an invitation never changes an owner's or Admin's role (tenant isolation audit F-23; TEN-9, D-115, D-173, SEC-18).
-- WHY: zella_invite_staff refused only an active member's email, so an Admin could invite a suspended owner as a viewer; when
--   the owner accepted, the owner role was replaced, with no ownership transfer and no owner's decision. The business could be
--   left with no owner.
-- WHAT IT CHANGES:
--   zella_invite_staff: refuses MEMBER_ROLE_PROTECTED for the email of someone who is an owner of the business (any status), or an
--     Admin invited into another role. A suspended Admin may still be invited as Admin, which only an owner can do.
--   zella_accept_staff_invitations_v2: such an invitation sent before this file is not accepted: the role stays, and the answer
--     lists it under errors with MEMBER_ROLE_PROTECTED. Everyone else's acceptance is unchanged.
-- VERSION GUARD (DB-3): each function is production's or this file's. Originals in zella_function_archive. Read committed,
--   zella_schema_change lock, safe to run twice (DB-2). Grants unchanged. #705 (open) replaces the acceptance function too:
--   whichever lands second is rebuilt on the other.
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-23). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_invitation_keeps_role_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4). The web app's words for the new code
--   may ship before or after.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_invite_staff(uuid,text,text,text)', '8b480d541fd8029546b18ce828bdd688', '81c3bb25200248554758125556f57ad0', true, true,
     $o$m.status = 'active') then raise exception 'ALREADY_A_MEMBER'; end if;
$o$,
     $n$m.status = 'active') then raise exception 'ALREADY_A_MEMBER'; end if;
  /* zella_invitation_keeps_role: an owner or Admin of this business (suspended, or not in yet) is never invited into another role */
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id where m.business_id = p_business_id and lower(u.email) = v_email
               and (m.role = 'owner' or (m.role = 'admin' and p_role <> 'admin'))) then raise exception 'MEMBER_ROLE_PROTECTED'; end if;
$n$),
    (2, 'public.zella_accept_staff_invitations_v2()', 'c448d01ee3f05993abc1bb5473594b1e', '205dcae8f464882c9d41c3b21ac027aa', true, false,
     $o$    begin
      insert into public.business_members$o$,
     $n$    begin
      /* zella_invitation_keeps_role: an invitation never changes an owner's or Admin's role; only an owner or an ownership
         transfer does. The row is locked, so a role given at the same moment is seen */
      perform 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user for update;
      if exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                   and m.status <> 'active' and m.role in ('owner', 'admin') and m.role <> i.role) then
        raise exception 'MEMBER_ROLE_PROTECTED';
      end if;
      insert into public.business_members$n$),
    (3, 'public.zella_accept_staff_invitations_v2()', 'c448d01ee3f05993abc1bb5473594b1e', '205dcae8f464882c9d41c3b21ac027aa', false, true,
     $o$        where public.business_members.status <> 'active';$o$,
     $n$        where public.business_members.status <> 'active'
          and (public.business_members.role not in ('owner', 'admin') or public.business_members.role = excluded.role);$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_invitation_keeps_role', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
commit;
