-- For the test only: makes every first key of a pair again, so its number is higher than its second key's and the check fires first (with
-- numbers of one length). Never production.
do $$ declare k record; begin
  for k in select a.conrelid::regclass t, a.conname, pg_get_constraintdef(a.oid) d, obj_description(a.oid, 'pg_constraint') c from pg_constraint a
            where a.contype = 'f' and a.connamespace = 'public'::regnamespace and a.conparentid = 0 and cardinality(a.conkey) = 1 and a.confdeltype in ('n', 'c')
              and exists (select 1 from pg_constraint s where s.conrelid = a.conrelid and s.confrelid = a.confrelid and s.contype = 'f' and s.oid <> a.oid and s.conkey @> a.conkey) loop
    execute format('alter table %s drop constraint %I', k.t, k.conname); execute format('alter table %s add constraint %I %s', k.t, k.conname, k.d);
    if k.c is not null then execute format('comment on constraint %I on %s is %L', k.conname, k.t, k.c); end if;
  end loop; end $$;
