-- Undoes sql/zella_owner_invitation_acceptance.sql exactly: zella_accept_my_invitations() comes back from
-- zella_function_archive (the definition it replaced: production's 13e7b4a7af6cadb5b897d7bb74ac297b, which is
-- zella_invitation_hardening.sql's text without its comments, or that text with them, d7649fe0f057b69d8643c4f84ff8dbef).
-- This reopens the finding: an invited owner seat with no owner invitation bound to it activates again. No data or
-- grant changes; seats already activated stay as they are. Refuses (ROLLBACK_DRIFT) when the live function is neither this migration's version nor
-- production's, or when the archive is missing. Safe to run twice. Run with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_accept_my_invitations()'; d text; a record;
begin
  d := md5(pg_get_functiondef(to_regprocedure(s)));
  if d in ('13e7b4a7af6cadb5b897d7bb74ac297b', 'd7649fe0f057b69d8643c4f84ff8dbef') then return; end if;   -- already rolled back
  if d is distinct from 'c1b954726db8f5d894b93a8901b59f0c' then
    raise exception 'ROLLBACK_DRIFT: % is not this migration''s version', s;
  end if;
  select definition, definition_md5 into a from public.zella_function_archive
   where migration = 'zella_owner_invitation_acceptance' and signature = s;
  if not found or a.definition_md5 not in ('13e7b4a7af6cadb5b897d7bb74ac297b', 'd7649fe0f057b69d8643c4f84ff8dbef')
     or md5(a.definition) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived definition of % is missing or changed', s;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(s::regprocedure)) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not come back as the archived version', s;
  end if;
  delete from public.zella_function_archive where migration = 'zella_owner_invitation_acceptance';
end $$;
commit;
