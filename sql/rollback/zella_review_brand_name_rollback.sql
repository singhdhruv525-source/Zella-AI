-- Undoes sql/zella_review_brand_name.sql exactly: both functions get back the body archived before the change, checked by md5, and the
-- archive rows go. Each must be exactly that file's result or already its archived body; otherwise ROLLBACK_DRIFT and nothing changes.
-- Without the archive rows a changed function can't be restored: ROLLBACK_ARCHIVE. Read committed, zella_schema_change lock, safe to run
-- twice. With the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare f record; a public.zella_function_archive; h text;
begin
  for f in select * from (values
      ('public.zella_review_ingest(uuid,integer,jsonb)', '6a30e27a2bca2377eb3964298ae91109', '68a20cbc260f8672091f7f826465579b'),
      ('public.zella_review_post_result(uuid,integer)', '1d925f2bb1c774a3fd2989c576e0484e', '03f2987bcf4586cc04b4775e10f5ce74')) v(sig, base, done) loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    continue when h = f.base;
    if h <> f.done then raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%)', f.sig, h; end if;
    select * into a from public.zella_function_archive where migration = 'zella_review_brand_name' and signature = f.sig;
    if a.signature is null or md5(a.definition) <> f.base then raise exception 'ROLLBACK_ARCHIVE: the archived body of % is missing or not the original', f.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.base then raise exception 'ROLLBACK_DRIFT: % was not restored exactly', f.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_review_brand_name';
end $do$;
commit;
