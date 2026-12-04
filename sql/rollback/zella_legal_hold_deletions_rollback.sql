-- Undoes sql/zella_legal_hold_deletions.sql exactly: zella_legal_hold_place comes back from zella_function_archive
-- (production's md5 36b7984955df89696bdd811d92048c21) with its grants, the trigger zella_provider_deletion_hold and its
-- function are dropped, and provider_deletions_status_check goes back to production's list.
-- It refuses (ROLLBACK_BLOCKED) while any deletion is cancelled: those are recordings a hold kept, and the old status
-- list has no place for them; a person decides about each first (they are never turned back into queued deletions
-- here). It refuses (ROLLBACK_DRIFT) when the function or trigger function changed since. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$
declare s constant text := 'public.zella_legal_hold_place(uuid,uuid,text)'; h text; a text;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h = '36b7984955df89696bdd811d92048c21' and to_regprocedure('public.zella_provider_deletion_hold_trg()') is null
     and not exists (select 1 from pg_constraint where conname = 'provider_deletions_status_check' and pg_get_constraintdef(oid) like '%cancelled%') then
    return;   -- not applied, or already rolled back
  end if;
  if h <> '8107baea50eff8d34e6047185ae0dbe5' then raise exception 'ROLLBACK_DRIFT: % has changed since the migration (%)', s, h; end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> '6234b1f89aca389812fb2d605c069ea4' then
    raise exception 'ROLLBACK_DRIFT: zella_provider_deletion_hold_trg() has changed since the migration';
  end if;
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
  alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
    check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found']));
  delete from public.zella_function_archive where migration = 'zella_legal_hold_deletions';
end $$;
commit;
