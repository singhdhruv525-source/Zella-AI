-- Read only (catalogs). Links whose delete depends on the order foreign keys fire in: one key to the parent clears or removes the row when the
-- parent goes, another over the same column only checks. Expect no rows. A new second key takes the first one's delete rule:
-- ON DELETE CASCADE, or ON DELETE SET NULL (column).
select c.conrelid::regclass || '.' || c.conname
  from pg_constraint a join pg_constraint c on c.conrelid = a.conrelid and c.confrelid = a.confrelid and c.oid <> a.oid and c.contype = 'f' and c.conkey @> a.conkey
 where a.contype = 'f' and a.connamespace = 'public'::regnamespace and a.confdeltype in ('n', 'c', 'd') and c.confdeltype in ('a', 'r') order by 1;
