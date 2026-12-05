-- Zella Voice: undo sql/zella_admin_staff_invite.sql exactly (#169 rebuild R8): drops zella_admin_staff_invite,
-- zella_admin_staff_invite_finalize and the index business_invitations_one_open_staff. Every invitation and audit row
-- is kept (DB-4): an invitation made while it was applied stays as it is and can still be accepted, cancelled or sent
-- again from the business app. Roll back sql/zella_admin_staff_invite_manage.sql first (its functions use the index's
-- rule), and deploy the previous owner-provision-business, staff-invite and web build first. A function that isn't
-- this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Verify: tests/admin_staff_invite/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite(uuid,uuid,text,text,text,text)": "d70ecfbcf939b51d5edd4ca6093f554d",
    "public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)": "b485796df023818de861249a7062f0f7"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_staff_invite.sql installed', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_admin_staff_invite(uuid, uuid, text, text, text, text);
drop function if exists public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean);
drop index if exists public.business_invitations_one_open_staff;
commit;
