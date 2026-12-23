-- Exact rollback of sql/zella_partition_monthly_1.sql: audit_logs, notifications and automation_runs become plain tables
-- again, as before. The kept backup first becomes exactly the partitioned table's current rows (rows written after the
-- migration kept, rows deleted after it, such as a retention purge, not brought back), so no data is lost (DB-4); then the partitioned table and its partitions are dropped and the
-- backup takes its old names, indexes, foreign keys, grants and comment back. Drops zella_partitions_extend and zella_partition_id_guard. Safe to run
-- twice; refuses an unexpected state.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare t text; old text; r record; n_new bigint; n_old bigint; c text;
begin
  foreach t in array array['audit_logs', 'notifications', 'automation_runs'] loop
    old := t || '_pre_partition';
    if (select relkind from pg_class where oid = to_regclass('public.' || t)) = 'r' and to_regclass('public.' || old) is null then
      continue;   -- already rolled back
    end if;
    if (select relkind from pg_class where oid = to_regclass('public.' || t)) is distinct from 'p' or to_regclass('public.' || old) is null then
      raise exception 'VERSION_MISMATCH: public.% is neither partitioned with its backup nor a plain table', t;
    end if;
    execute format('lock table public.%I, public.%I in access exclusive mode', t, old);
    -- the backup becomes exactly the partitioned table, the current truth: rows written since are kept, and rows
    -- deleted since (a retention purge, an erasure) stay deleted
    execute format('delete from public.%I', old);
    execute format('insert into public.%I select * from public.%I', old, t);
    execute format('select count(*) from public.%I', t) into n_new;
    execute format('select count(*) from public.%I', old) into n_old;
    if n_new <> n_old then raise exception 'COPY_MISMATCH: % (% rows, copied back %)', t, n_new, n_old; end if;
    -- the grants and comment the table had (the partitioned table kept them)
    execute format('revoke all on public.%I from public, anon, authenticated, service_role', old);
    for r in select (aclexplode(x.relacl)).* from pg_class x where x.oid = ('public.' || t)::regclass loop
      if r.grantee = (select oid from pg_roles where rolname = current_user) then continue; end if;
      execute format('grant %s on public.%I to %s%s', r.privilege_type, old,
        case when r.grantee = 0 then 'public' else quote_ident((select rolname from pg_roles where oid = r.grantee)) end,
        case when r.is_grantable then ' with grant option' else '' end);
    end loop;
    c := obj_description(('public.' || t)::regclass, 'pg_class');
    execute format('comment on table public.%I is %L', old, c);
    execute format('drop table public.%I', t);   -- with its partitions; the rows are in the backup
    execute format('alter table public.%I rename to %I', old, t);
    for r in select i.relname from pg_index x join pg_class i on i.oid = x.indexrelid
              where x.indrelid = ('public.' || t)::regclass and i.relname like '%\_pp' loop
      execute format('alter index public.%I rename to %I', r.relname, left(r.relname, length(r.relname) - 3));
    end loop;
    for r in select conname from pg_constraint where conrelid = ('public.' || t)::regclass and contype = 'f' and conname like '%\_pp' loop
      execute format('alter table public.%I rename constraint %I to %I', t, r.conname, left(r.conname, length(r.conname) - 3));
    end loop;
  end loop;
end $$;
drop function if exists public.zella_partitions_extend(int);
drop function if exists public.zella_partition_id_guard();
commit;
