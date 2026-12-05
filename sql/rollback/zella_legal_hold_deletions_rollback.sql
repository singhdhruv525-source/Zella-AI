-- Undoes sql/zella_legal_hold_deletions.sql exactly: zella_legal_hold_place comes back from zella_function_archive
-- (production's md5 36b7984955df89696bdd811d92048c21) with its grants, the trigger zella_provider_deletion_hold and its
-- function and zella_provider_deletion_dispatch are dropped, the column provider_deletions.dispatched_at is dropped
-- (a worker stamp, no customer data), and provider_deletions_status_check goes back to production's list.
-- It refuses (ROLLBACK_BLOCKED) while any deletion is cancelled: those are recordings a hold kept, and the old status
-- list has no place for them; a person decides about each first (they are never turned back into queued deletions
-- here). It refuses (ROLLBACK_DRIFT) when a function, the trigger itself or the status check changed since (review on
-- #232: the trigger's events or a WHEN condition, and the status list, are checked, not only the function bodies).
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock, then the hold lock. Safe to run twice.
-- Run with sql/rollback/run.sh, with the owner's approval. Put the earlier provider-deletions edge function back first:
-- the new one sends nothing without the dispatch step (it fails closed).
begin;
do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
do $$
declare s constant text := 'public.zella_legal_hold_place(uuid,uuid,text)'; h text; a text; c text; t text;
  trg constant text := 'CREATE TRIGGER zella_provider_deletion_hold BEFORE INSERT OR UPDATE OF status ON public.provider_deletions FOR EACH ROW EXECUTE FUNCTION zella_provider_deletion_hold_trg()';
  chk constant text := 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text, ''cancelled''::text])))';
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_status_check';
  select pg_get_triggerdef(oid) into t from pg_trigger where tgrelid = 'public.provider_deletions'::regclass and tgname = 'zella_provider_deletion_hold';
  if h = '36b7984955df89696bdd811d92048c21' and to_regprocedure('public.zella_provider_deletion_hold_trg()') is null
     and to_regprocedure('public.zella_provider_deletion_dispatch(uuid)') is null and t is null and c not like '%cancelled%'
     and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'dispatched_at') then
    return;   -- not applied, or already rolled back
  end if;
  if h <> '6e616ba3d711bb84b8f3220ca280678b' then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', s, h; end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> 'd7f98bb72117e74f50eb4c44091e8cf4' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_hold_trg() has changed since the migration';
  end if;
  if to_regprocedure('public.zella_provider_deletion_dispatch(uuid)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_dispatch(uuid)'))) <> '2e8f9d02c5221549e5e29b2517bef40b' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_dispatch(uuid) has changed since the migration';
  end if;
  if t is distinct from trg then raise exception 'ROLLBACK_DRIFT: the trigger zella_provider_deletion_hold has changed since the migration'; end if;
  if c is distinct from chk then raise exception 'ROLLBACK_DRIFT: provider_deletions_status_check has changed since the migration'; end if;
  lock table public.provider_deletions in share row exclusive mode;
  if exists (select 1 from public.provider_deletions where status = 'cancelled') then
    raise exception 'ROLLBACK_BLOCKED: some call deletions were cancelled by a legal hold; a person decides about them before this rollback';
  end if;
  select definition into a from public.zella_function_archive where migration = 'zella_legal_hold_deletions' and signature = s;
  if a is null or md5(a) <> '36b7984955df89696bdd811d92048c21' then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', s; end if;
  execute a;
  if md5(pg_get_functiondef(s::regprocedure)) <> '36b7984955df89696bdd811d92048c21' then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s; end if;
  drop trigger if exists zella_provider_deletion_hold on public.provider_deletions;
  drop function if exists public.zella_provider_deletion_hold_trg();
  drop function if exists public.zella_provider_deletion_dispatch(uuid);
  alter table public.provider_deletions drop column if exists dispatched_at;
  alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
    check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found']));
  delete from public.zella_function_archive where migration = 'zella_legal_hold_deletions';
end $$;
commit;
