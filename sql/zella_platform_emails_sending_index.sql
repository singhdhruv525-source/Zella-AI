-- Zella Voice: an index for the platform email wake-up's stuck-send check (9 Dec 2026 follow-up; SCL-4, REL-1).
-- Why: zella_dispatch_platform_emails() (sql/zella_email_delivery.sql) runs every minute and on every new notification.
-- It counts staff_notifications that are pending (indexed by staff_notifications_pending_idx) or stuck sending
-- (delivery_status = 'sending' and claimed_at older than 30 minutes). The second half had no index, so as the table
-- grows each wake-up would read every row. This file adds the partial index that half needs:
--   staff_notifications_sending_idx on public.staff_notifications (claimed_at) where delivery_status = 'sending'.
-- Only rows being sent are in it, so it stays small. No row and no function is changed.
-- Lock: a plain CREATE INDEX inside this file's transaction (every pending file is one transaction, QA-5), so it
-- holds SHARE on staff_notifications while it builds: inserts of new notifications wait for that short build. It waits
-- at most 2 seconds for the lock (lock_timeout, AI-12) and then stops, changing nothing: run it again. To avoid even
-- that wait, the owner may first run, outside any transaction,
--   create index concurrently if not exists staff_notifications_sending_idx on public.staff_notifications (claimed_at)
--     where delivery_status = 'sending';
-- and this file then takes that index over as it is (recorded as found, so its rollback keeps it).
-- Version guard (VERSION_MISMATCH, nothing changed): staff_notifications must have delivery_status text and
-- claimed_at timestamptz; zella_function_archive must exist; an index under this name must be exactly this one and
-- valid (an invalid one left by a failed concurrent build: drop it and run again).
-- Records "created: index staff_notifications_sending_idx" in zella_function_archive only when it built the index,
-- with that index's OID. A re-run that finds the index with another OID (the file's own index dropped by hand and
-- prebuilt again) drops that stale record, so the rollback never drops an index the file did not build (CodeAnt on #770).
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Needs the owner's approval before it is applied to production (NN-4). Rollback:
-- sql/rollback/zella_platform_emails_sending_index_rollback.sql. Verify: tests/platform_emails_sending_index/run.sh.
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
begin
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: public.zella_function_archive is missing; nothing was changed';
  end if;
  if (select format_type(a.atttypid, a.atttypmod) from pg_attribute a
       where a.attrelid = 'public.staff_notifications'::regclass and a.attname = 'delivery_status' and not a.attisdropped) is distinct from 'text'
     or (select format_type(a.atttypid, a.atttypmod) from pg_attribute a
          where a.attrelid = 'public.staff_notifications'::regclass and a.attname = 'claimed_at' and not a.attisdropped) is distinct from 'timestamp with time zone' then
    raise exception 'VERSION_MISMATCH: staff_notifications.delivery_status (text) or claimed_at (timestamptz) is missing or of another type; nothing was changed';
  end if;
  if ix is not null then
    if pg_get_indexdef(ix) is distinct from want
       or not exists (select 1 from pg_index i where i.indexrelid = ix and i.indrelid = 'public.staff_notifications'::regclass and i.indisvalid) then
      raise exception 'VERSION_MISMATCH: an index staff_notifications_sending_idx exists and is not exactly this file''s valid index (%); drop it and run again; nothing was changed', pg_get_indexdef(ix);
    end if;
    -- already there: this file's earlier run (its record, same OID, stays) or the owner's concurrent prebuild (kept); a
    -- record naming another OID is stale (the file's index was dropped and this one prebuilt) and goes
    delete from public.zella_function_archive
     where migration = 'zella_platform_emails_sending_index' and signature = 'created: index staff_notifications_sending_idx'
       and definition is distinct from format('%s; oid %s', want, ix::oid);
    return;
  end if;
  create index staff_notifications_sending_idx on public.staff_notifications (claimed_at) where delivery_status = 'sending';
  ix := to_regclass('public.staff_notifications_sending_idx');
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_platform_emails_sending_index', 'created: index staff_notifications_sending_idx',
            format('%s; oid %s', want, ix::oid), md5(format('%s; oid %s', want, ix::oid)))
    on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5;
  if pg_get_indexdef(ix) is distinct from want then
    raise exception 'PATCH_FAILED: staff_notifications_sending_idx is not the expected index after the build';
  end if;
end $$;
commit;
