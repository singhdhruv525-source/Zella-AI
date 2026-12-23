-- Zella Voice: one fingerprint of the database structure the app owns. Read only: it only reads catalog tables.
-- Every function in public (body with comments and spacing removed, so Postgres 16 and 17 print the same), every
-- column of public tables, triggers on public tables, row security policies (public and storage) and public indexes.
-- Left out on purpose: Supabase's own schemas (auth, storage internals, realtime, cron triggers) and the manual
-- backup_YYYYMMDD_* tables, which are data copies, not schema, and the monthly partitions (<table>_yYYYYmMM, from
-- sql/zella_partition_monthly_1.sql): which months exist depends on the oldest row, so an empty build has fewer of them;
-- their parent table, its default partition and every rule on them are still covered.
-- Returns one row per group of 256 (by item name): the group, the md5 of its items, and how many items it has.
-- Used by tests/lib/live_check.sh (on the isolated build) and, read only, on production to refresh
-- sql/live/production.fingerprint. Change it only together with that file.
select left(md5(split_part(x, ':', 1) || split_part(x, ':', 2)), 2) as grp, md5(string_agg(x, ',' order by x)) as hash, count(*) as items
from (
  select 'f:' || p.oid::regprocedure::text || ':' || md5(regexp_replace(regexp_replace(pg_get_functiondef(p.oid), '--[^\n]*', '', 'g'), '\s+', '', 'g')) x
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
  union all select 'c:' || table_name || '.' || column_name || ':' || data_type
    from information_schema.columns where table_schema = 'public' and table_name !~ '^backup_[0-9]{8}_' and table_name !~ '_y\d{4}m\d{2}$'
  union all select 't:' || c.relname || '.' || t.tgname
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
   where not t.tgisinternal and n.nspname = 'public' and c.relname !~ '_y\d{4}m\d{2}$'
  union all select 'p:' || schemaname || '.' || tablename || '.' || policyname from pg_policies where schemaname in ('public', 'storage')
  union all select 'i:' || indexname from pg_indexes where schemaname = 'public' and tablename !~ '^backup_[0-9]{8}_' and tablename !~ '_y\d{4}m\d{2}$'
) s
group by 1 order by 1;
