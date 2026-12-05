-- Exact rollback of sql/zella_callback_call_tenant_fk.sql (DB-4, NN-10): drops the trigger zz_tenant_call_link, the
-- function zella_callback_call_guard, the foreign key callbacks_business_call_fkey, the index callbacks_business_call_idx
-- and the unique key calls_business_id_id_key, which production did not have. No rows are changed. After it, a callback
-- can again be linked to another business's call (the F-01 gap is back).
-- Refuses (ROLLBACK_DRIFT) and changes nothing when one of them differs from what the file adds, or when something
-- added later depends on calls_business_id_id_key. Safe to run twice. Run with sql/rollback/run.sh, with the owner's
-- approval (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the definitions below are compared as Postgres prints them with this search path
set local search_path = public, pg_catalog;

do $$ begin
  if exists (select 1 from pg_constraint where conname = 'calls_business_id_id_key' and conrelid = 'public.calls'::regclass
               and pg_get_constraintdef(oid) <> 'UNIQUE (business_id, id)')
     or exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass
               and pg_get_constraintdef(oid) <> 'FOREIGN KEY (business_id, call_id) REFERENCES calls(business_id, id) ON DELETE SET NULL (call_id)')
     or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'callbacks_business_call_idx'
               and indexdef <> 'CREATE INDEX callbacks_business_call_idx ON public.callbacks USING btree (business_id, call_id) WHERE (call_id IS NOT NULL)')
     or exists (select 1 from pg_trigger where tgname = 'zz_tenant_call_link' and tgrelid = 'public.callbacks'::regclass
               and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zz_tenant_call_link BEFORE INSERT OR UPDATE OF business_id, call_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_call_guard()')
     or md5(pg_get_functiondef(to_regprocedure('public.zella_callback_call_guard()'))) <> '0b6f431f15db2f05d0bdd0a0505cb5e0' then
    raise exception 'ROLLBACK_DRIFT: an object sql/zella_callback_call_tenant_fk.sql adds has changed since it was applied';
  end if;
  if exists (select 1 from pg_constraint f join pg_constraint u on u.conindid = f.conindid
              where u.conname = 'calls_business_id_id_key' and u.conrelid = 'public.calls'::regclass
                and f.contype = 'f' and f.conname <> 'callbacks_business_call_fkey') then
    raise exception 'ROLLBACK_DRIFT: another foreign key now uses calls_business_id_id_key; roll that change back first';
  end if;
end $$;

drop trigger if exists zz_tenant_call_link on public.callbacks;
drop function if exists public.zella_callback_call_guard();
alter table public.callbacks drop constraint if exists callbacks_business_call_fkey;
drop index if exists public.callbacks_business_call_idx;
alter table public.calls drop constraint if exists calls_business_id_id_key;

commit;
