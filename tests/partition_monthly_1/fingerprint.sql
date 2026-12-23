-- One line per table describing everything the migration must keep: columns, keys and indexes (definitions), foreign
-- keys, row security, policies, grants, triggers, comment, and the rows themselves. Pass -v mode=parent to compare the
-- partitioned parent with the plain table (its primary key and relkind differ by design and are left out then).
select t, md5(concat_ws(' | ',
  (select string_agg(attname || ':' || format_type(atttypid, atttypmod) || ':' || attnotnull || ':' || coalesce(pg_get_expr(d.adbin, d.adrelid), '')
                     || ':' || coalesce(col_description(c.oid, attnum), ''), ',' order by attnum)
     from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
    where a.attrelid = c.oid and attnum > 0 and not attisdropped),
  (select string_agg(regexp_replace(pg_get_indexdef(indexrelid), ' ON ONLY ', ' ON '), ',' order by 1) from pg_index where indrelid = c.oid and not indisprimary),
  (select string_agg(conname || ' ' || pg_get_constraintdef(oid), ',' order by conname) from pg_constraint where conrelid = c.oid and contype in ('f', 'c')),
  (select string_agg(policyname || permissive || array_to_string(roles, ',') || cmd || coalesce(qual, '') || coalesce(with_check, ''), ',' order by policyname)
     from pg_policies where schemaname = 'public' and tablename = c.relname),
  (select string_agg(x::text, ',' order by x::text) from unnest(c.relacl) x),
  (select string_agg(tgname || pg_get_triggerdef(oid), ',' order by tgname) from pg_trigger where tgrelid = c.oid and not tgisinternal and tgname <> 'zella_partition_id_guard'),
  c.relrowsecurity, c.relforcerowsecurity, obj_description(c.oid, 'pg_class'),
  case when :'mode' = 'parent' then '' else c.relkind::text || (select pg_get_constraintdef(oid) from pg_constraint where conrelid = c.oid and contype = 'p') end
)) || ' rows=' || (xpath('/row/n/text()', query_to_xml(format('select count(*) as n from public.%I', t), false, true, '')))[1]::text
   || ' data=' || (xpath('/row/h/text()', query_to_xml(format('select md5(coalesce(string_agg(x::text, '','' order by x.id), '''')) as h from public.%I x', t), false, true, '')))[1]::text
from unnest(array['audit_logs', 'notifications', 'automation_runs']) t join pg_class c on c.oid = ('public.' || t)::regclass
order by 1;
