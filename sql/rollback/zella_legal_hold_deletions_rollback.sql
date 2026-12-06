-- Undoes sql/zella_legal_hold_deletions.sql exactly: zella_legal_hold_place comes back from zella_function_archive
-- (production's md5 36b7984955df89696bdd811d92048c21) with its grants, the trigger zella_provider_deletion_hold and its
-- function and zella_provider_deletion_dispatch are dropped, zella_provider_deletion_result comes back from the archive
-- (production's md5 aa01a2b3657bb4827a934d2f2e4a7275), and so does zella_provider_deletions_claim (production's md5
-- e4051e6ce14eb53580f892df4b359e82); the columns provider_deletions.dispatched_at, dispatched_attempt and held_at are
-- dropped (worker stamps, no customer data), and provider_deletions_status_check goes back to production's list.
-- It refuses (ROLLBACK_BLOCKED) while any deletion is cancelled: those are recordings a hold kept, and the old status
-- list has no place for them; a person decides about each first (they are never turned back into queued deletions
-- here). It also refuses while a deletion a hold left in flight (held_at) is still sending: without held_at a failed
-- answer after the release would be retried. It also refuses while any deletion is a dead letter (a person retries or
-- settles it first; the old status list has no place for it). zella_provider_deletion_retry and the four-argument
-- zella_provider_deletion_result are dropped, and so is the column claim_seq. It refuses (ROLLBACK_DRIFT) when a function, the trigger itself or the status check changed since (review on
-- #232: the trigger's events or a WHEN condition, and the status list, are checked, not only the function bodies).
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock, then the hold lock. Safe to run twice.
-- Run with sql/rollback/run.sh, with the owner's approval, BEFORE the earlier provider-deletions edge function goes back
-- (review 6201847052): the guarded worker stays in place until this rollback succeeds (without the dispatch step it
-- sends nothing, it fails closed); only then is the earlier worker restored. If this rollback refuses, keep the guarded
-- worker: the earlier one would send rows this file's hold sweep cancelled.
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
  rs constant text := 'public.zella_provider_deletion_result(uuid,text,text)'; rh text; ra text;
  cs constant text := 'public.zella_provider_deletions_claim(integer)'; ch text; ca text;
  trg constant text := 'CREATE TRIGGER zella_provider_deletion_hold BEFORE INSERT OR UPDATE OF status ON public.provider_deletions FOR EACH ROW EXECUTE FUNCTION zella_provider_deletion_hold_trg()';
  chk constant text := 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text, ''cancelled''::text, ''dead_letter''::text])))';
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if to_regprocedure(rs) is null then raise exception 'ROLLBACK_DRIFT: % is missing', rs; end if;
  rh := md5(pg_get_functiondef(rs::regprocedure));
  if to_regprocedure(cs) is null then raise exception 'ROLLBACK_DRIFT: % is missing', cs; end if;
  ch := md5(pg_get_functiondef(cs::regprocedure));
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_status_check';
  select pg_get_triggerdef(oid) into t from pg_trigger where tgrelid = 'public.provider_deletions'::regclass and tgname = 'zella_provider_deletion_hold';
  if h = '36b7984955df89696bdd811d92048c21' and rh = 'aa01a2b3657bb4827a934d2f2e4a7275' and ch = 'e4051e6ce14eb53580f892df4b359e82' and to_regprocedure('public.zella_provider_deletion_hold_trg()') is null
     and to_regprocedure('public.zella_provider_deletion_dispatch(uuid,bigint)') is null
     and to_regprocedure('public.zella_provider_deletion_retry(uuid,uuid,text)') is null
     and to_regprocedure('public.zella_provider_deletion_result(uuid,text,text,bigint)') is null and t is null and c not like '%cancelled%'
     and not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions'
                      and column_name in ('dispatched_at', 'dispatched_attempt', 'held_at', 'claim_seq')) then
    return;   -- not applied, or already rolled back
  end if;
  if h <> 'c9e3588829277923f422ac0e2e3bde52' then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', s, h; end if;
  if rh <> '677951d71298282e58991405b6d1f5da' then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', rs, rh; end if;
  if ch <> '0442e14bd66ee8e073e30b02cf2dc787' then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', cs, ch; end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> '2f6c7de3e226cc020e38e50fc3555324' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_hold_trg() has changed since the migration';
  end if;
  if to_regprocedure('public.zella_provider_deletion_result(uuid,text,text,bigint)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_result(uuid,text,text,bigint)'))) <> 'f7d5757a823bfc171324ab490ac236d3' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_result(uuid,text,text,bigint) has changed since the migration';
  end if;
  if to_regprocedure('public.zella_provider_deletion_retry(uuid,uuid,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_retry(uuid,uuid,text)'))) <> '556be9cbbed527505cd526270871e753' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_retry(uuid,uuid,text) has changed since the migration';
  end if;
  if to_regprocedure('public.zella_provider_deletion_dispatch(uuid,bigint)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_dispatch(uuid,bigint)'))) <> 'acf22a8df2b09da073c233716a3fc774' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_dispatch(uuid,bigint) has changed since the migration';
  end if;
  if t is distinct from trg then raise exception 'ROLLBACK_DRIFT: the trigger zella_provider_deletion_hold has changed since the migration'; end if;
  if c is distinct from chk then raise exception 'ROLLBACK_DRIFT: provider_deletions_status_check has changed since the migration'; end if;
  lock table public.provider_deletions in share row exclusive mode;
  if exists (select 1 from public.provider_deletions where status = 'cancelled') then
    raise exception 'ROLLBACK_BLOCKED: some call deletions were cancelled by a legal hold; a person decides about them before this rollback';
  end if;
  if exists (select 1 from public.provider_deletions where status = 'dead_letter') then
    raise exception 'ROLLBACK_BLOCKED: some call deletions are dead letters; a person retries or settles each before this rollback';
  end if;
  if exists (select 1 from public.provider_deletions where status = 'sending' and held_at is not null) then
    raise exception 'ROLLBACK_BLOCKED: a call deletion a legal hold left in flight is still sending; wait for its answer before this rollback';
  end if;
  select definition into a from public.zella_function_archive where migration = 'zella_legal_hold_deletions' and signature = s;
  if a is null or md5(a) <> '36b7984955df89696bdd811d92048c21' then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', s; end if;
  select definition into ra from public.zella_function_archive where migration = 'zella_legal_hold_deletions' and signature = rs;
  if ra is null or md5(ra) <> 'aa01a2b3657bb4827a934d2f2e4a7275' then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', rs; end if;
  select definition into ca from public.zella_function_archive where migration = 'zella_legal_hold_deletions' and signature = cs;
  if ca is null or md5(ca) <> 'e4051e6ce14eb53580f892df4b359e82' then raise exception 'ROLLBACK_DRIFT: the archived % is missing or changed', cs; end if;
  execute a;
  if md5(pg_get_functiondef(s::regprocedure)) <> '36b7984955df89696bdd811d92048c21' then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', s; end if;
  execute ra;
  if md5(pg_get_functiondef(rs::regprocedure)) <> 'aa01a2b3657bb4827a934d2f2e4a7275' then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', rs; end if;
  execute ca;
  if md5(pg_get_functiondef(cs::regprocedure)) <> 'e4051e6ce14eb53580f892df4b359e82' then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', cs; end if;
  drop trigger if exists zella_provider_deletion_hold on public.provider_deletions;
  drop function if exists public.zella_provider_deletion_hold_trg();
  drop function if exists public.zella_provider_deletion_dispatch(uuid, bigint);
  drop function if exists public.zella_provider_deletion_retry(uuid, uuid, text);
  drop function if exists public.zella_provider_deletion_result(uuid, text, text, bigint);
  alter table public.provider_deletions drop column if exists dispatched_at;
  alter table public.provider_deletions drop column if exists dispatched_attempt;
  alter table public.provider_deletions drop column if exists held_at;
  alter table public.provider_deletions drop column if exists claim_seq;
  alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
    check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found']));
  delete from public.zella_function_archive where migration = 'zella_legal_hold_deletions';
end $$;
commit;
