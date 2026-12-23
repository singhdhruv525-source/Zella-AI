-- Zella Voice: undo sql/zella_google_lead_key_replace.sql exactly: zella_google_lead_key_create comes back from
-- zella_function_archive as sql/zella_google_leads.sql made it (it overwrites a key again, without asking) and
-- zella_google_lead_key_replace is dropped. No row is changed; keys made meanwhile keep working.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT   a function is neither this file's version nor the one before it, or its grants changed
--   ROLLBACK_ARCHIVE the archived original is missing or doesn't come back exactly
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/google_lead_key_replace/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare fn oid := to_regprocedure('public.zella_google_lead_key_create(uuid)'); arch record; f text;
  rep oid := to_regprocedure('public.zella_google_lead_key_replace(uuid,timestamp with time zone)');
  old_md5 constant text := '4a00fb22feb103ac21a171069940118c';
  new_md5 constant text := '23ea085684b860e2c147de0beb61eb2e';
  rep_md5 constant text := '67451425a6223fc19a203ab54e9a9ae3';
begin
  if fn is null then raise exception 'ROLLBACK_DRIFT: zella_google_lead_key_create is missing'; end if;
  -- the grants are part of the version: signed in people and the server, nobody else
  foreach f in array array['public.zella_google_lead_key_create(uuid)', 'public.zella_google_lead_key_replace(uuid,timestamp with time zone)'] loop
    continue when to_regprocedure(f) is null;
    if (select array_agg(a.grantee::regrole::text order by a.grantee::regrole::text) from pg_proc p, aclexplode(p.proacl) a
          where p.oid = to_regprocedure(f) and a.privilege_type = 'EXECUTE' and a.grantee <> 0) is distinct from array['authenticated', 'postgres', 'service_role']
       or exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = to_regprocedure(f) and a.grantee = 0) then
      raise exception 'ROLLBACK_DRIFT: % can be run by other roles than expected', f;
    end if;
  end loop;
  select * into arch from public.zella_function_archive z where z.migration = 'zella_google_lead_key_replace' and z.signature = 'public.zella_google_lead_key_create(uuid)';
  if md5(pg_get_functiondef(fn)) = old_md5 then
    if found or rep is not null then raise exception 'ROLLBACK_DRIFT: the old version is already there, but part of this file still is'; end if;
    return;   -- never applied, or already rolled back
  end if;
  if md5(pg_get_functiondef(fn)) <> new_md5 then
    raise exception 'ROLLBACK_DRIFT: zella_google_lead_key_create is not this file''s version (md5 %)', md5(pg_get_functiondef(fn));
  end if;
  if rep is null or md5(pg_get_functiondef(rep)) <> rep_md5 then raise exception 'ROLLBACK_DRIFT: zella_google_lead_key_replace is not this file''s version'; end if;
  if arch.definition_md5 is distinct from old_md5 then raise exception 'ROLLBACK_ARCHIVE: the archived original is missing'; end if;
  execute arch.definition;
  if md5(pg_get_functiondef(fn)) <> old_md5 then raise exception 'ROLLBACK_ARCHIVE: zella_google_lead_key_create did not come back as archived'; end if;
  drop function public.zella_google_lead_key_replace(uuid, timestamptz);
  delete from public.zella_function_archive where migration = 'zella_google_lead_key_replace';
end $$;
commit;
