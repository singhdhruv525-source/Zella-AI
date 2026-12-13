-- Everything sql/zella_call_answered.sql, sql/zella_call_answered_readers.sql or their rollbacks could change, as one md5: every function of public (full
-- definition, owner, grants and comment), every column, index, trigger and policy of public, and every table's grants.
-- Read only (catalogs).
select md5(concat_ws('|',
  (select string_agg(x, ',' order by x) from (
     select p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || p.proowner::regrole::text || ':'
            || coalesce(p.proacl::text, 'default') || ':' || coalesce(obj_description(p.oid, 'pg_proc'), '') x
       from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') f),
  (select string_agg(x, ',' order by x) from (select table_name || '.' || column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default, '') x
     from information_schema.columns where table_schema = 'public'
       and not (table_name = 'calls' and column_name = 'caller_spoke')) c),   -- kept by the rollback on purpose; checked on its own
  (select string_agg(indexdef, ',' order by indexdef) from pg_indexes where schemaname = 'public'),
  (select string_agg(x, ',' order by x) from (select c.relname || '.' || t.tgname || ':' || pg_get_triggerdef(t.oid) x from pg_trigger t
     join pg_class c on c.oid = t.tgrelid where c.relnamespace = 'public'::regnamespace and not t.tgisinternal) t),
  (select string_agg(x, ',' order by x) from (select tablename || '.' || policyname || ':' || coalesce(qual, '') || ':' || coalesce(with_check, '') x
     from pg_policies where schemaname = 'public') p),
  (select string_agg(x, ',' order by x) from (select c.relname || ':' || coalesce(c.relacl::text, 'default') x from pg_class c
     where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'p')) g)));
