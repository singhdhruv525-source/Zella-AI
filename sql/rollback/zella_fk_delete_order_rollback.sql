-- Undoes sql/zella_fk_delete_order.sql: each key it changed, known by the comment it put there, only checks again (NO ACTION), under the
-- same name. A changed key that is no longer as that file left it stops the rollback (ROLLBACK_DRIFT, nothing changed). No data is touched. Read
-- committed, zella_schema_change lock, safe to run twice; the same short locks as the file. With the owner's approval (NN-4).
-- It brings the fault back: whether deleting a customer, a call or an assistant version works then depends on object numbers again. The keys
-- it makes get new, higher numbers, so check tests/fk_delete_order/order.sql afterwards (expect 0 in the wrong order).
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
  select c.conrelid::regclass::text as child, c.confrelid::regclass::text as parent, c.conname as con, ca.attname as col, pa.attname as pcol,
         k.relkind = 'p' as parted, c.oid as con_oid,
         c.convalidated and not c.condeferrable and cardinality(c.conkey) = 2 and pg_get_constraintdef(c.oid) in (
           format('FOREIGN KEY (business_id, %I) REFERENCES %s(business_id, %I) ON DELETE CASCADE', ca.attname, c.confrelid::regclass, pa.attname),
           format('FOREIGN KEY (business_id, %1$I) REFERENCES %2$s(business_id, %3$I) ON DELETE SET NULL (%1$I)', ca.attname, c.confrelid::regclass, pa.attname)) as known
    from pg_constraint c join pg_class k on k.oid = c.conrelid
    join pg_attribute ca on ca.attrelid = c.conrelid and ca.attnum = c.conkey[2]
    join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = c.confkey[2]
   where c.contype = 'f' and k.relnamespace = 'public'::regnamespace and c.conparentid = 0
     and obj_description(c.oid, 'pg_constraint') like 'Same delete rule as %; only checked before sql/zella\_fk\_delete\_order.sql';
  select string_agg(child || '.' || con, ', ' order by child, con) into v_bad from zz_pairs where not known;
  if v_bad is not null then raise exception 'ROLLBACK_DRIFT: changed since: %', v_bad; end if;

  for r in select * from zz_pairs where not parted order by child, con loop
    execute format('alter table %s add constraint %I foreign key (business_id, %I) references %s (business_id, %I) not valid', r.child,
                   'zz_new_' || r.con_oid, r.col, r.parent, r.pcol);
    execute format('alter table %s validate constraint %I', r.child, 'zz_new_' || r.con_oid);
  end loop;
  for r in select * from zz_pairs order by child, con loop
    execute format('alter table %s drop constraint %I', r.child, r.con);
    if r.parted then
      execute format('alter table %s add constraint %I foreign key (business_id, %I) references %s (business_id, %I)', r.child, r.con, r.col, r.parent, r.pcol);
    else
      execute format('alter table %s rename constraint %I to %I', r.child, 'zz_new_' || r.con_oid, r.con);
    end if;
  end loop;
end $do$;
commit;
