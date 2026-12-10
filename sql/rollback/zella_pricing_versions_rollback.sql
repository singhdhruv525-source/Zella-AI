-- Rollback of sql/zella_pricing_versions.sql: puts zella_pricing_immutable_trg and zella_offers_tick back exactly as
-- archived (every price list row frozen again; no scheduled publish), drops the owner's price list functions, the
-- notices table and the version lifecycle columns. Refuses (ROLLBACK_WOULD_LOSE_DATA) once any version besides the
-- current one, or any price change notice, exists: they are records (DB-4). Refuses (ROLLBACK_DRIFT) if a function is
-- neither version. Audit rows stay. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; v_has boolean := false;
  known constant jsonb := '{
    "public.zella_pricing_immutable_trg()": ["b3d38bce56cfdb3d4ef25a8cc6f68783", "36761562f15321a3eeda9d9d570b2cae"],
    "public.zella_offers_tick(text)": ["b201020bb3cf8ae10964b90e300993dd", "4d46fdda4548d70e1445c7d0b5e3c46b"]
  }';
begin
  if to_regclass('public.price_change_notices') is not null then
    execute 'select exists (select 1 from public.price_change_notices) or (select count(*) from public.pricing_catalog_versions) > 1' into v_has;
  end if;
  if v_has then raise exception 'ROLLBACK_WOULD_LOSE_DATA: price list versions or price change notices exist'; end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_pricing_versions.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_pricing_versions' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_pricing_versions';
end $$;

drop function if exists public.zella_admin_pricing_history();
drop function if exists public.zella_admin_pricing_review(text);
drop function if exists public.zella_admin_pricing_restore(text, text);
drop function if exists public.zella_admin_pricing_publish(text, text, timestamptz, text, text);
drop function if exists public.zella_pricing_content_hash(text);
drop function if exists public.zella_admin_pricing_draft_discard(text);
drop function if exists public.zella_admin_pricing_draft_save(text, jsonb);
drop function if exists public.zella_admin_pricing_draft_create(text);
drop function if exists public.zella_pricing_publish_due();
drop function if exists public.zella_pricing_publish_now(text, uuid);
drop function if exists public.zella_pricing_copy(text, text);
drop function if exists public.zella_pricing_owner();
drop table if exists public.price_change_notices;
drop index if exists public.pricing_catalog_versions_one_draft_idx;
alter table public.pricing_catalog_versions drop constraint if exists pricing_catalog_versions_status_check;
alter table public.pricing_catalog_versions drop column if exists note, drop column if exists superseded_at, drop column if exists scheduled_for,
  drop column if exists publish_scope, drop column if exists published_by, drop column if exists created_at, drop column if exists created_by,
  drop column if exists based_on, drop column if exists status;

commit;
