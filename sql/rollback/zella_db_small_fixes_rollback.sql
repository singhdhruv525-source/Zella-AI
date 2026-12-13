-- Exact rollback of sql/zella_db_small_fixes.sql, from what it recorded (public.zella_db_small_fixes_record): drops the
-- indexes it added, restores the six policies' text, the helpers' grants, zella_module_on's body, the search_path and
-- calls_view's options, then drops the record table. Safe to run twice. No data changes.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record; e record; g text;
begin
  if to_regclass('public.zella_db_small_fixes_record') is null then return; end if;
  for r in select * from public.zella_db_small_fixes_record where kind = 'index' loop
    execute format('drop index if exists public.%I', r.name);
  end loop;
  for r in select * from public.zella_db_small_fixes_record where kind = 'policy' loop
    execute format('alter policy %I on public.%I using (%s)', split_part(r.name, '.', 2), split_part(r.name, '.', 1), r.detail ->> 'qual');
  end loop;
  for r in select * from public.zella_db_small_fixes_record where kind = 'acl' loop
    -- clear every entry, the owner's too, then grant again in the recorded order, so the list comes back exactly as
    -- it was (same entries, same order), not only with the same meaning
    execute format('revoke all on function %s from public, anon, authenticated, service_role, %I', r.name,
                   (select pg_get_userbyid(proowner) from pg_proc where oid = r.name::regprocedure));
    for e in select * from aclexplode((r.detail ->> 'acl')::aclitem[]) with ordinality x order by x.ordinality loop
      g := case when e.grantee = 0 then 'public' else quote_ident(pg_get_userbyid(e.grantee)) end;
      execute format('grant execute on function %s to %s%s', r.name, g, case when e.is_grantable then ' with grant option' else '' end);
    end loop;
  end loop;
  for r in select * from public.zella_db_small_fixes_record where kind = 'function' loop
    execute r.detail ->> 'def';
  end loop;
  for r in select * from public.zella_db_small_fixes_record where kind = 'search_path' loop
    execute format('alter function %s reset search_path', r.name);
  end loop;
  for r in select * from public.zella_db_small_fixes_record where kind = 'view_barrier' loop
    execute format('alter view public.%I reset (security_barrier)', r.name);
  end loop;
  drop table public.zella_db_small_fixes_record;
end $$;
commit;
