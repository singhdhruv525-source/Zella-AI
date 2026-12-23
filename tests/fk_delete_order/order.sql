-- Read only (catalogs). Of the links in depends.sql, how many have the check firing first in THIS database: deleting that parent fails here.
select count(*) from pg_constraint a
  join pg_constraint c on c.conrelid = a.conrelid and c.confrelid = a.confrelid and c.oid <> a.oid and c.contype = 'f' and c.conkey @> a.conkey
  join pg_trigger ta on ta.tgconstraint = a.oid and ta.tgrelid = a.confrelid join pg_proc pa on pa.oid = ta.tgfoid and pa.proname ~ '_del$'
  join pg_trigger tc on tc.tgconstraint = c.oid and tc.tgrelid = c.confrelid join pg_proc pc on pc.oid = tc.tgfoid and pc.proname ~ '_del$'
 where a.contype = 'f' and a.connamespace = 'public'::regnamespace and a.confdeltype in ('n', 'c', 'd') and c.confdeltype in ('a', 'r')
   and tc.tgname collate "C" < ta.tgname collate "C";
