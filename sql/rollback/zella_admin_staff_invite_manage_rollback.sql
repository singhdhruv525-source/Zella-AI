-- Zella Voice: undo sql/zella_admin_staff_invite_manage.sql exactly (#169 rebuild R8): drops
-- zella_admin_staff_invite_resend and zella_admin_staff_invite_cancel. Every invitation and audit row is kept (DB-4): an
-- invitation sent again or canceled while it was applied stays as it is. Deploy the previous owner-provision-business
-- and web build first; run this before sql/rollback/zella_admin_staff_invite_rollback.sql. A function that isn't this
-- file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Verify: tests/admin_staff_invite_manage/run.sh.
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
    "public.zella_admin_staff_invite_resend(uuid,uuid,uuid,text,jsonb)": "2ef04f88d872d2569ceb9f73b26b5c09",
    "public.zella_admin_staff_invite_cancel(uuid,uuid,uuid,text)": "74c1f73941762aeaa85ab2c3d7906e4e"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_staff_invite_manage.sql installed', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_admin_staff_invite_resend(uuid, uuid, uuid, text, jsonb);
-- an earlier 4 argument draft of Send again, if one was ever made on this database
drop function if exists public.zella_admin_staff_invite_resend(uuid, uuid, uuid, text);
drop function if exists public.zella_admin_staff_invite_cancel(uuid, uuid, uuid, text);
commit;
