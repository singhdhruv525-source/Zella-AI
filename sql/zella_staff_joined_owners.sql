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
-- Version guard (DB-3): the function must be a version named under UPDATED below or this
-- file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock.
-- Safe to run twice. Verify: tests/staff_joined_owners/run.sh.
-- Rollback: sql/rollback/zella_staff_joined_owners_rollback.sql (production's function exactly; keeps every row).
-- Needs the owner's approval before production (NN-4).
-- UPDATED 23 Dec 2026: exact text edits of production's function (c448d01e), or of sql/zella_invitation_keeps_role.sql's (205dcae8), which
--   goes first in the deploy order and refuses once this file is applied. Originals in zella_function_archive.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare
  s constant text := 'public.zella_accept_staff_invitations_v2()';
  pairs constant jsonb := '[["c448d01ee3f05993abc1bb5473594b1e", "5ef309c26bc363b845bc8b08413a750d"], ["205dcae8f464882c9d41c3b21ac027aa", "3b8b6574c1cfb14b0cd79dfcc13ab5ba"]]';   -- a version this file accepts, and what it makes of it
  e record; d text; v_live text; v_want text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); v_live := md5(d);
  if exists (select 1 from jsonb_array_elements(pairs) p where p ->> 1 = v_live) then return; end if;   -- already this file's
  select p ->> 1 into v_want from jsonb_array_elements(pairs) p where p ->> 0 = v_live;
  if v_want is null then raise exception 'VERSION_MISMATCH: zella_accept_staff_invitations_v2 is not the version this file was written against (%)', v_live; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_staff_joined_owners', s, d, v_live)
  on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
  for e in select * from (values
    (1, $o$  i record; n_ok integer := 0;$o$,
     $n$  i record; v_admin_page boolean; n_ok integer := 0;$n$),
    (2, $o$    if not v_proved then n_wait := n_wait + 1; continue; end if;
    begin
$o$,
     $n$    if not v_proved then n_wait := n_wait + 1; continue; end if;
    /* zella_staff_joined_owners: an invitation from the admin business page: its staff_invited audit row says by platform_admin */
    v_admin_page := exists (select 1 from public.audit_logs a where a.business_id = i.business_id and a.entity_type = 'business_invitation'
                              and a.entity_id = i.id and a.action = 'staff_invited' and a.new_data ->> 'by' = 'platform_admin');
    begin
      /* it never changes an owner or Admin of this business, whatever their status (D-115, D-173): it stays open and no one is
         told they joined. The person's membership row is held first, so a role change at the same moment is seen */
      perform 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user for update;
      if v_admin_page and exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                                    and m.role in ('owner', 'admin')) then
        raise exception 'MEMBER_ROLE_PROTECTED';
      end if;
$n$),
    (3, $o$      update public.business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
$o$,
     $n$      /* and after the write, which waits for a membership made at the same moment: an owner or Admin made meanwhile undoes it */
      if v_admin_page and exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = v_user
                                    and m.role in ('owner', 'admin')) then
        raise exception 'MEMBER_ROLE_PROTECTED';
      end if;
      update public.business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
$n$),
    (4, $o$      if i.invited_by is not null then
$o$,
     $n$      /* the inviter is told when they are on this team and invited from the business app; an invitation from the admin business
         page, or from someone who has left, tells each active owner instead (D-151) */
      if i.invited_by is not null and not v_admin_page
         and exists (select 1 from public.business_members m where m.business_id = i.business_id
                       and m.user_id = i.invited_by and m.status = 'active') then
$n$),
    (5, $o$'settings', null, i.invited_by);
      end if;
$o$,
     $n$'settings', null, i.invited_by);
      elsif i.invited_by is not null then
        perform public.zella_notify(i.business_id, 'staff_joined', i.owner_name || ' joined your team', 'They signed in as ' || i.role || '.', 'info', 'settings', null, m.user_id)
           from public.business_members m where m.business_id = i.business_id and m.role = 'owner' and m.status = 'active' and m.user_id <> v_user;
      end if;
$n$)) v(n, o, w) order by n loop
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: block % not found once', e.n; end if;
    d := replace(d, e.o, e.w);
  end loop;
  execute d;
  if md5(pg_get_functiondef(s::regprocedure)) <> v_want then raise exception 'PATCH_FAILED: % (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
end $do$;
commit;
