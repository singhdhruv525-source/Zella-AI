-- Zella Voice: rollback of sql/zella_assistant_sync_worker.sql. Puts back part 2's zella_assistant_sync_claim (8fe09ee4)
-- from zella_function_archive, only when it is this file's version now and its archived text is exactly the original
-- (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING otherwise), and removes zella_assistant_queue_orphans and
-- zella_provider_deletion_assistant_check (each only when it is this file's version: VERSION_MISMATCH). Rows in
-- provider_deletions are kept (a rollback never deletes data): queued assistant deletions wait, and the
-- provider-deletions worker then refuses to send an assistant deletion it can't check (it records it as failed).
-- Read committed only, under the zella_schema_change lock; 3 second lock wait. Safe to run twice.
-- Verify: tests/assistant_sync_worker/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; d text; a record;
  sig constant text := 'public.zella_assistant_sync_claim(integer)';
begin
  for f in select * from (values
      ('public.zella_assistant_queue_orphans(jsonb)', 'eac05361f1557f29ce9254223c7af6e4'),
      ('public.zella_provider_deletion_assistant_check(uuid,bigint,text)', '1f88d91d30dd3038fc8d24993e19c103')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_assistant_sync_worker.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  if to_regprocedure(sig) is not null then
    d := md5(pg_get_functiondef(sig::regprocedure));
    if d = '064078dbbd8b2d8b1c3c1cfce5e414c2' then
      select * into a from public.zella_function_archive z where z.migration = 'zella_assistant_sync_worker' and z.signature = sig;
      if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived original; nothing was rolled back', sig; end if;
      if a.definition_md5 <> '8fe09ee45fd8939d8d6dded136c55011' or md5(a.definition) <> '8fe09ee45fd8939d8d6dded136c55011' then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the original; nothing was rolled back', sig;
      end if;
      execute a.definition;
    elsif d <> '8fe09ee45fd8939d8d6dded136c55011' then
      raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', sig;
    end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_assistant_sync_worker';
end $$;
drop function if exists public.zella_assistant_queue_orphans(jsonb);
drop function if exists public.zella_provider_deletion_assistant_check(uuid, bigint, text);
commit;
