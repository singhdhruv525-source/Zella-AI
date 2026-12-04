-- Zella Voice: the owners' alert after 5 failed Google reply posts names the brand in full: "Zella Voice tried 5 times
-- ..." instead of "Zella tried 5 times ..." (NN-12, BRD-1; owner request with the Google profile sign-in work, D-87).
-- One exact text change in zella_review_post_result; nothing else in it changes. The function is archived first
-- (zella_function_archive) for the exact rollback.
-- Version guard (DB-3): production's version (md5 1d925f2b..., from a tests/lib/build_live.sh copy matching
-- production's fingerprint; confirm read only on production before applying), or this file's own (already applied:
-- nothing happens). Anything else: VERSION_MISMATCH and nothing changes. Independent of
-- sql/zella_google_profile_sign_in.sql, which doesn't change this function.
-- Safe to run twice. Runs only at read committed, under the schema change lock.
-- Verify: tests/review_post_result_brand/run.sh. Rollback: sql/rollback/zella_review_post_result_brand_rollback.sql
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md): read committed, then the project's schema change lock
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  s constant text := 'public.zella_review_post_result(uuid,integer)'; d text; n integer;
  base constant text := '1d925f2bb1c774a3fd2989c576e0484e';
  mine constant text := '03f2987bcf4586cc04b4775e10f5ce74';
  anchor constant text := $a$'Zella tried 5 times$a$;
  edit constant text := $e$'Zella Voice tried 5 times$e$;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = mine then return; end if;
  if md5(d) <> base then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
  n := (length(d) - length(replace(d, anchor, ''))) / length(anchor);
  if n <> 1 then raise exception 'VERSION_MISMATCH: % anchor found % times', s, n; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_review_post_result_brand', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, anchor, edit);
  if md5(pg_get_functiondef(s::regprocedure)) <> mine then
    raise exception 'VERSION_MISMATCH: % did not come out as this file''s version (md5 %)', s, md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;

commit;
