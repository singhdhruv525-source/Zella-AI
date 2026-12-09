-- Undoes sql/zella_review_post_result_brand.sql exactly: zella_review_post_result goes back to the archived original,
-- byte for byte (the alert says "Zella tried 5 times" again). Run with sql/rollback/run.sh, with the owner's approval.
-- Refuses (ROLLBACK_DRIFT) when the function is neither this file's version nor the original, for example when another
-- migration changed it since: roll that one back first. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md): read committed, then the project's schema change lock
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s constant text := 'public.zella_review_post_result(uuid,integer)'; d text; v_orig text; v_md5 text;
begin
  -- a function that is missing is never recreated
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if to_regclass('public.zella_function_archive') is not null then
    select definition, definition_md5 into v_orig, v_md5 from public.zella_function_archive
     where migration = 'zella_review_post_result_brand' and signature = s;
  end if;
  -- an archive row is run, or even trusted, only when its stored md5 and the md5 of its text are both the original this
  -- file was made from (production's 1d925f2b...), whatever the function's current version
  if v_md5 is not null and (v_orig is null or md5(v_orig) <> v_md5 or v_md5 <> '1d925f2bb1c774a3fd2989c576e0484e') then
    raise exception 'ROLLBACK_DRIFT: the archived original of % does not match the version this file was made from', s;
  end if;
  if md5(d) = '1d925f2bb1c774a3fd2989c576e0484e' then   -- already the original
    if to_regclass('public.zella_function_archive') is not null then
      delete from public.zella_function_archive where migration = 'zella_review_post_result_brand';
    end if;
    return;
  end if;
  if md5(d) <> '03f2987bcf4586cc04b4775e10f5ce74' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_review_post_result_brand.sql left', s;
  end if;
  if v_md5 is null then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing', s;
  end if;
  if md5(replace(d, 'Zella Voice tried 5 times', 'Zella tried 5 times')) <> v_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived original of % is not the one its current version was made from', s;
  end if;
  execute v_orig;
  if md5(pg_get_functiondef(s::regprocedure)) <> v_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not come back exactly', s;
  end if;
  delete from public.zella_function_archive where migration = 'zella_review_post_result_brand';
end $$;

commit;
