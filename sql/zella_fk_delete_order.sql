-- Zella Voice: deleting a row never depends on the order its foreign keys fire in (TEN-5, DB-4). Built 23 Dec 2026.
-- WHY: 120 links have two keys to the same parent: the first clears the link or removes the row when the parent goes (ON DELETE SET
--   NULL or CASCADE), the second, on (business_id, column), only checked that nothing pointed at the parent any more (NO ACTION). Postgres
--   fires a table's keys in the order of their triggers' names, and that name ends in an internal object number AS TEXT, so 100001 comes
--   before 99999. Where the check came first, deleting the parent failed with a foreign key error (23503). The numbers are given when a
--   database is made, restored or moved to a new major version, so the same schema works in one copy and fails in another. Production,
--   read only, 23 Dec 2026: 2 links are in the wrong order (business_assistants.desired_version_id and synced_version_id).
-- WHAT CHANGES: the second key gets the first one's rule: ON DELETE CASCADE, or ON DELETE SET NULL (the link's column only, never
--   business_id). Whichever fires first does the work, and the other finds nothing left. As many keys already are (callbacks, lead_submissions).
-- WHAT DOES NOT: every key stays, under its own name, on the same columns, so a link to another business's row is refused by the same key, with
--   the same code (23503) and at the same moment (the end of the statement; nothing is deferrable). What a delete removes or clears is what
--   the first key already did. Links whose first key itself only checks or restricts are left alone: both of their keys refuse.
-- WHICH: found from the catalog, so links added later by another file are covered by running this again. Each changed key carries a comment,
--   which is what the rollback looks for.
-- LOCKS: the new keys are added NOT VALID beside the old ones and then validated (writes to those tables wait, reads don't); then
--   each old key is dropped and the new one takes its name (reads wait too, for that moment). At most 3 seconds for any lock and 20 for the
--   whole change, then nothing has changed: run it again at a quiet moment. The partitioned automation_runs can't have a NOT VALID key: its key
--   is dropped and added in one step.
-- VERSION GUARD (DB-3): a second key that isn't exactly the one expected (columns, validated, not deferrable), or a first key with a rule
--   this file doesn't know, stops it (VERSION_MISMATCH, nothing changed). Read committed, zella_schema_change lock, safe to run twice.
-- CHECK (expect no rows): tests/fk_delete_order/depends.sql.
-- TESTS: tests/fk_delete_order/run.sh (isolated Postgres only, 16 and 17).
-- ROLLBACK: sql/rollback/zella_fk_delete_order_rollback.sql.
-- DEPLOY: with the owner's approval (NN-4). No data, permission or function changes. Rules: TEN-5, DB-2, DB-3, DB-4.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local statement_timeout = '20s';
do $do$
declare r record; v_bad text;
begin
  create temp table zz_pairs on commit drop as
  select c.conrelid::regclass::text as child, c.confrelid::regclass::text as parent, c.conname as con, a.conname as first_con, a.confdeltype as rule,
         ca.attname as col, pa.attname as pcol, k.relkind = 'p' as parted, c.oid as con_oid,
         c.confupdtype = 'a' and a.confupdtype = 'a' and c.confmatchtype = 's' and c.convalidated and a.convalidated and not c.condeferrable and not a.condeferrable
           and cardinality(c.conkey) = 2 and a.confdeltype in ('n', 'c')
           and pg_get_constraintdef(c.oid) = format('FOREIGN KEY (business_id, %I) REFERENCES %s(business_id, %I)', ca.attname, c.confrelid::regclass, pa.attname) as known
    from pg_constraint a
    join pg_constraint c on c.conrelid = a.conrelid and c.confrelid = a.confrelid and c.oid <> a.oid and c.contype = 'f' and c.conkey @> a.conkey
    join pg_class k on k.oid = a.conrelid
    join pg_attribute ca on ca.attrelid = a.conrelid and ca.attnum = a.conkey[1]
    join pg_attribute pa on pa.attrelid = a.confrelid and pa.attnum = a.confkey[1]
   where a.contype = 'f' and k.relnamespace = 'public'::regnamespace and a.conparentid = 0 and c.conparentid = 0
     and cardinality(a.conkey) = 1 and cardinality(c.conkey) > 1 and ca.attname <> 'business_id'
     and a.confdeltype in ('n', 'c', 'd') and c.confdeltype in ('a', 'r');
  select string_agg(child || '.' || con, ', ' order by child, con) into v_bad from zz_pairs where not known;
  if v_bad is not null then raise exception 'VERSION_MISMATCH: not the keys this file expects: %', v_bad; end if;
  if exists (select 1 from zz_pairs group by con_oid having count(*) > 1) then raise exception 'VERSION_MISMATCH: a link has two first keys'; end if;

  for r in select * from zz_pairs where not parted order by child, con loop
    execute format('alter table %s add constraint %I foreign key (business_id, %I) references %s (business_id, %I) on delete %s not valid', r.child,
                   'zz_new_' || r.con_oid, r.col, r.parent, r.pcol, case r.rule when 'c' then 'cascade' else format('set null (%I)', r.col) end);
    execute format('alter table %s validate constraint %I', r.child, 'zz_new_' || r.con_oid);
  end loop;
  for r in select * from zz_pairs order by child, con loop
    execute format('alter table %s drop constraint %I', r.child, r.con);
    if r.parted then
      execute format('alter table %s add constraint %I foreign key (business_id, %I) references %s (business_id, %I) on delete %s', r.child,
                     r.con, r.col, r.parent, r.pcol, case r.rule when 'c' then 'cascade' else format('set null (%I)', r.col) end);
    else
      execute format('alter table %s rename constraint %I to %I', r.child, 'zz_new_' || r.con_oid, r.con);
    end if;
    execute format('comment on constraint %I on %s is %L', r.con, r.child,
                   'Same delete rule as ' || r.first_con || ', so either may fire first; only checked before sql/zella_fk_delete_order.sql');
  end loop;
end $do$;
commit;
