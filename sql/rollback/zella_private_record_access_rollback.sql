-- Exact rollback of sql/zella_private_record_access.sql: drops its trigger on crm_records and its two functions, so
-- production's structure is back exactly. This reopens the gap the file closes (staff could again give themselves
-- access to private record details); run it only with the owner's approval. No data changes: assignments made while
-- the file was applied stay. Safe to run twice. Refuses (VERSION_MISMATCH, nothing changes) when either function or
-- the trigger is no longer this file's version.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_record_private_grants(public.crm_records)', '5fcf06b075773331b29d5c173bf4ab78'),
      ('public.zella_private_record_access_trg()', '25ce17534d2d871ee6f8a024ae989304')) t(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: % has changed since zella_private_record_access', f.sig;
    end if;
  end loop;
  if exists (select 1 from pg_trigger where tgrelid = 'public.crm_records'::regclass and tgname = 'zella_private_record_access'
             and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_private_record_access BEFORE INSERT OR UPDATE ON public.crm_records FOR EACH ROW EXECUTE FUNCTION zella_private_record_access_trg()') then
    raise exception 'VERSION_MISMATCH: trigger zella_private_record_access has changed since zella_private_record_access';
  end if;
end $$;
-- crm_records is read and written while calls are handled: wait at most 2 seconds for its lock, then stop, changing
-- nothing (AI-12); run the file again at a quiet moment
set local lock_timeout = '2s';
drop trigger if exists zella_private_record_access on public.crm_records;
drop function if exists public.zella_private_record_access_trg();
drop function if exists public.zella_record_private_grants(public.crm_records);
commit;
