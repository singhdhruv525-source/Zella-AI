-- DB-15: every foreign key in public with no index that serves it. No rows is right.
-- An index serves a key when it is usable (valid, ready, live) and starts with the key's columns, in any order. A partial index serves
-- it in one case only: its whole condition is "<one of the key's columns> is not null", because a lookup by the key always gives that
-- column a value. Any other condition (a status, another column) leaves rows out that the lookup needs, so it doesn't count.
select c.conrelid::regclass || '.' || c.conname
  from pg_constraint c join pg_class t on t.oid = c.conrelid
 where c.contype = 'f' and t.relnamespace = 'public'::regnamespace and t.relkind in ('r', 'p') and c.conparentid = 0
   and not exists (select 1 from pg_index i where i.indrelid = c.conrelid and i.indisvalid and i.indisready and i.indislive
         and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] @> c.conkey and (i.indkey::int2[])[0:cardinality(c.conkey) - 1] <@ c.conkey
         and (i.indpred is null or pg_get_expr(i.indpred, i.indrelid) in
               (select format('(%I IS NOT NULL)', a.attname) from pg_attribute a where a.attrelid = c.conrelid and a.attnum = any (c.conkey))))
 order by 1;
