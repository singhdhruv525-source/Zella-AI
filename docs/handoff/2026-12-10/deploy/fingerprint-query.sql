select count(*) as groups, sum(items) as items, md5(string_agg(grp || ' ' || left(hash, 8), ',' order by grp)) as agg from (select left(md5(split_part(x, ':', 1) || split_part(x, ':', 2)), 2) as grp, md5(string_agg(x, ',' order by x)) as hash, count(*) as items
from (
  select 'f:' || p.oid::regprocedure::text || ':' || md5(regexp_replace(regexp_replace(pg_get_functiondef(p.oid), '--[^\n]*', '', 'g'), '\s+', '', 'g')) x
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'
  union all select 'c:' || table_name || '.' || column_name || ':' || data_type
    from information_schema.columns where table_schema = 'public' and table_name !~ '^backup_[0-9]{8}_'
  union all select 't:' || c.relname || '.' || t.tgname
    from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
   where not t.tgisinternal and n.nspname = 'public'
  union all select 'p:' || schemaname || '.' || tablename || '.' || policyname from pg_policies where schemaname in ('public', 'storage')
  union all select 'i:' || indexname from pg_indexes where schemaname = 'public' and tablename !~ '^backup_[0-9]{8}_'
) s
group by 1 order by 1) f
