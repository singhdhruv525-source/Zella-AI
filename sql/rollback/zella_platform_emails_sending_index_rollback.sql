-- Zella Voice: undo sql/zella_platform_emails_sending_index.sql exactly: drops staff_notifications_sending_idx only when
-- that file built it (its "created: index staff_notifications_sending_idx" record in zella_function_archive, naming that
-- index's OID), and removes the record. An index the file found already there (the owner's concurrent prebuild), or one
-- prebuilt after the file's own was dropped by hand (another OID: the record is stale), is kept, as it was before the
-- file; a stale record is removed. No row and no function is changed. Refuses (ROLLBACK_DRIFT, nothing changed) when
-- the record is there but the index is missing, invalid or not exactly the file's definition. Without the record there
-- is nothing to do (safe to run twice).
-- DROP INDEX takes ACCESS EXCLUSIVE on staff_notifications for a moment: a wait longer than 2 seconds stops the rollback
-- with "lock timeout", nothing changed (AI-12; run it again). Read committed only, under the zella_schema_change lock.
-- Verify: tests/platform_emails_sending_index/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare
  want constant text := 'CREATE INDEX staff_notifications_sending_idx ON public.staff_notifications USING btree (claimed_at) WHERE (delivery_status = ''sending''::text)';
  ix regclass := to_regclass('public.staff_notifications_sending_idx');
  rec text;
begin
  if to_regclass('public.zella_function_archive') is null then
    return;   -- no record can exist: the file did not build it
  end if;
  select definition into rec from public.zella_function_archive
   where migration = 'zella_platform_emails_sending_index' and signature = 'created: index staff_notifications_sending_idx';
  if rec is null then
    return;   -- the file did not build it (or this rollback already ran): nothing to undo
  end if;
  if ix is not null and rec is distinct from format('%s; oid %s', want, ix::oid) and pg_get_indexdef(ix) = want
     and exists (select 1 from pg_index i where i.indexrelid = ix and i.indisvalid) then
    -- exactly the file's index, valid, but not the one the file built (its own was dropped and this one prebuilt): kept
    delete from public.zella_function_archive
     where migration = 'zella_platform_emails_sending_index' and signature = 'created: index staff_notifications_sending_idx';
    return;
  end if;
  if ix is null or pg_get_indexdef(ix) is distinct from want
     or not exists (select 1 from pg_index i where i.indexrelid = ix and i.indrelid = 'public.staff_notifications'::regclass and i.indisvalid) then
    raise exception 'ROLLBACK_DRIFT: staff_notifications_sending_idx is not the index sql/zella_platform_emails_sending_index.sql built (%); nothing was changed', coalesce(pg_get_indexdef(ix), 'missing');
  end if;
  drop index public.staff_notifications_sending_idx;
  delete from public.zella_function_archive
   where migration = 'zella_platform_emails_sending_index' and signature = 'created: index staff_notifications_sending_idx';
end $$;
commit;
