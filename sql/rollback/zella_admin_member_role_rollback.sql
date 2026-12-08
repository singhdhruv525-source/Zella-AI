-- Zella Voice: undo sql/zella_admin_member_role.sql exactly (#169 rebuild R7): drops zella_admin_member_set_role. Every
-- member, role and audit row is kept (DB-4): a role changed while it was applied stays as it is. Deploy the previous
-- owner-provision-business and web build first. A function that isn't this file's version stops it (ROLLBACK_DRIFT)
-- and nothing changes. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Verify: tests/admin_member_role/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ begin
  if to_regprocedure('public.zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)'))) <> '0d66faddae749048064ac464f72a6f74' then
    raise exception 'ROLLBACK_DRIFT: zella_admin_member_set_role is not the version sql/zella_admin_member_role.sql installed';
  end if;
end $$;
drop function if exists public.zella_admin_member_set_role(uuid, uuid, uuid, text, text, text);
commit;
