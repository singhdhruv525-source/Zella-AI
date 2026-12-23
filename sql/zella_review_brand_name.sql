-- Zella Voice: the two Google review notices name the brand in full, "Zella Voice", never "Zella" alone (NN-12, BRD-1).
-- WHY: sql/zella_brand_name_full.sql left zella_review_ingest and zella_review_post_result to pull requests #267 and #270. Those are
--   still open, so owners would still read "Zella could not read your Google reviews" and "Zella tried 5 times to post".
-- WHAT: the exact phrases below get "Zella Voice". Nothing else in either body changes; signatures and grants stay (CREATE OR REPLACE).
--   No other function in public says "Zella" alone (production, read only, 22 Dec 2026), except zella_brand_name_pairs, the retired
--   list of old and new phrases, which nobody reads. #267 and #270 were written before this file: their guards need this version.
-- VERSION GUARD (DB-3): each function is production's version (read only, 22 Dec 2026) or this file's result, each phrase is
--   there once; otherwise VERSION_MISMATCH and nothing changes. The original bodies are archived first
--   (zella_function_archive, 'zella_review_brand_name'). Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- TESTS: tests/db_index_brand_fixes/run.sh (isolated Postgres only). ROLLBACK (exact): sql/rollback/zella_review_brand_name_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4), after sql/zella_brand_name_full.sql (applied) and before sql/zella_send_unknown.sql,
--   whose steps publish the Review Replies workflow that calls both functions.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare f record; d text; h text; n int;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for f in select * from (values
      ('public.zella_review_ingest(uuid,integer,jsonb)', '6a30e27a2bca2377eb3964298ae91109', '68a20cbc260f8672091f7f826465579b',
       '''Zella could not read your Google reviews 5 times in a row. Check that Zella is still a manager',
       '''Zella Voice could not read your Google reviews 5 times in a row. Check that Zella Voice is still a manager'),
      ('public.zella_review_post_result(uuid,integer)', '1d925f2bb1c774a3fd2989c576e0484e', '03f2987bcf4586cc04b4775e10f5ce74',
       '''Zella tried 5 times to post', '''Zella Voice tried 5 times to post')) v(sig, base, done, old, new) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure); h := md5(d);
    continue when h = f.done;
    n := (length(d) - length(replace(d, f.old, ''))) / length(f.old);
    if h <> f.base or n <> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', f.sig, h; end if;
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_review_brand_name' and a.signature = f.sig and a.definition_md5 <> h) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file', f.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_review_brand_name', f.sig, d, h) on conflict (migration, signature) do nothing;
    execute replace(d, f.old, f.new);
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    if h <> f.done then raise exception 'VERSION_MISMATCH: % did not end as recorded (%)', f.sig, h; end if;
  end loop;
end $do$;
commit;
