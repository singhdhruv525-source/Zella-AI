-- Exact rollback of sql/zella_callback_call_tenant_fk.sql (DB-4, NN-10): drops the trigger zz_tenant_call_link, the
-- function zella_callback_call_guard, the foreign key callbacks_business_call_fkey, the index callbacks_business_call_idx
-- and the unique index calls_business_id_id_key, which production did not have. No rows are changed. After it, a callback
-- can again be linked to another business's call (the F-01 gap is back).
-- Refuses (ROLLBACK_DRIFT) and changes nothing when one of them differs from what the file adds, or when something
-- added later depends on calls_business_id_id_key. Takes calls and callbacks without waiting (NOWAIT, retried for up to
-- 10 s); if they stay busy it stops with LOCK_BUSY, changing nothing. Once it holds them, reads of them wait for it to
-- end, so any other lock it needs is waited for at most 300 ms (else LOCK_BUSY, nothing changed). Safe to run twice. Run with sql/rollback/run.sh, with the owner's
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

-- calls and callbacks locked (access exclusive: the drops below need it) before anything is checked or dropped, taken
-- together and never waited for (NOWAIT in a subtransaction, which lets go of a partial lock; retried every 0.1 s for up
-- to 10 s, holding nothing in between), so the rollback never queues behind a reader and never holds the voice path's
-- reads of calls and callbacks behind it; if they stay busy it stops with LOCK_BUSY and changes nothing (backend review
-- of #737; SCL-4, AI-12)
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.calls, public.callbacks in access exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: calls or callbacks stayed busy for 10 seconds. Nothing was changed; run this rollback again, outside busy calling hours.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;

do $$ begin
  if exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'calls_business_id_id_key'
               and indexdef <> 'CREATE UNIQUE INDEX calls_business_id_id_key ON public.calls USING btree (business_id, id)')
     or exists (select 1 from pg_constraint where conname = 'callbacks_business_call_fkey' and conrelid = 'public.callbacks'::regclass
               and pg_get_constraintdef(oid) <> 'FOREIGN KEY (business_id, call_id) REFERENCES calls(business_id, id) ON DELETE SET NULL (call_id)')
     or exists (select 1 from pg_indexes where schemaname = 'public' and indexname = 'callbacks_business_call_idx'
               and indexdef <> 'CREATE INDEX callbacks_business_call_idx ON public.callbacks USING btree (business_id, call_id) WHERE (call_id IS NOT NULL)')
     or exists (select 1 from pg_trigger where tgname = 'zz_tenant_call_link' and tgrelid = 'public.callbacks'::regclass
               and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zz_tenant_call_link BEFORE INSERT OR UPDATE OF business_id, call_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_call_guard()')
     or md5(pg_get_functiondef(to_regprocedure('public.zella_callback_call_guard()'))) <> '0b6f431f15db2f05d0bdd0a0505cb5e0' then
    raise exception 'ROLLBACK_DRIFT: an object sql/zella_callback_call_tenant_fk.sql adds has changed since it was applied';
  end if;
  if exists (select 1 from pg_constraint f where f.contype = 'f' and f.conname <> 'callbacks_business_call_fkey'
                and f.conindid = to_regclass('public.calls_business_id_id_key')) then
    raise exception 'ROLLBACK_DRIFT: another foreign key now uses calls_business_id_id_key; roll that change back first';
  end if;
end $$;

-- from here calls and callbacks are held, so the voice path's reads of them queue behind this transaction until it
-- ends (NOWAIT covers only taking those locks): every other lock it still needs (the guard function, the indexes) is
-- waited for at most 300 ms, and if one is busy it stops with LOCK_BUSY, changing nothing, rather than hold those
-- reads behind it (CodeAnt on #737; AI-12, SCL-4)
set local lock_timeout = '300ms';
do $$ begin
  drop trigger if exists zz_tenant_call_link on public.callbacks;
  drop function if exists public.zella_callback_call_guard();
  alter table public.callbacks drop constraint if exists callbacks_business_call_fkey;
  drop index if exists public.callbacks_business_call_idx;
  drop index if exists public.calls_business_id_id_key;
exception when lock_not_available then
  raise exception 'LOCK_BUSY: an object this rollback drops stayed busy. Nothing was changed; run this rollback again, outside busy calling hours.';
end $$;

commit;
