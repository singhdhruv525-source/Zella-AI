-- Zella Voice: undo sql/zella_delivery_summary_outcomes.sql exactly. zella_admin_agent_deliveries_summary goes back to
-- the archived definition (sql/zella_agent_delivery_admin.sql's, md5 39670a0a9cf1cc2c70d8002f30bd5e98) with the grants
-- recorded before the change (every grantee, privilege and grant option), checked; then the archive rows go. No row of
-- any other table changes. It runs the archived text only when it is exactly the paired original (its stored md5 and
-- the md5 of its text): a missing archive row or grant record stops it with ROLLBACK_ARCHIVE_MISSING, another text with
-- ROLLBACK_DRIFT; a function that is neither version stops it with ROLLBACK_DRIFT. With the original already in place
-- and no archive row, nothing is done (safe to run twice). Read committed only, under the zella_schema_change lock.
-- Verify: tests/delivery_summary_outcomes/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_admin_agent_deliveries_summary(uuid[])';
  old_md5 constant text := '39670a0a9cf1cc2c70d8002f30bd5e98';
  new_md5 constant text := 'ad61819d3985ebf03d1bac3df36ea7a8';
  f regprocedure := to_regprocedure(sig); a record; want jsonb; got jsonb; e jsonb;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: % is missing; it is never recreated here', sig; end if;
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.zella_migration_values') is null then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: zella_function_archive or zella_migration_values is missing';
  end if;
  select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_delivery_summary_outcomes' and signature = sig;
  select value into want from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes' and key = 'acl';
  if md5(pg_get_functiondef(f)) = old_md5 and a.definition is null and want is null then return; end if;   -- nothing to undo
  if md5(pg_get_functiondef(f)) <> new_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_delivery_summary_outcomes.sql installed', sig;
  end if;
  if a.definition is null or want is null then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % or its grants are missing; nothing was changed', sig;
  end if;
  if a.definition_md5 is distinct from old_md5 or md5(a.definition) is distinct from old_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived text of % is not the original (md5 %); nothing was changed', sig, md5(a.definition);
  end if;
  execute format('drop function %s', f);
  execute a.definition;
  f := to_regprocedure(sig);
  for e in select jsonb_build_object('oid', x.grantee) from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
            where p.oid = f and x.grantee <> p.proowner loop
    execute format('revoke all on function %s from %s', f, case when (e ->> 'oid')::oid = 0 then 'public' else quote_ident((e ->> 'oid')::oid::regrole::text) end);
  end loop;
  for e in select * from jsonb_array_elements(want) loop
    if (e ->> 'grantee_oid')::oid = (select proowner from pg_proc where oid = f) then continue; end if;
    execute format('grant %s on function %s to %s%s', e ->> 'privilege', f,
                   case when (e ->> 'grantee_oid')::oid = 0 then 'public' else quote_ident(e ->> 'grantee') end,
                   case when (e ->> 'grantable')::boolean then ' with grant option' else '' end);
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('grantee', x.grantee::regrole::text, 'grantee_oid', x.grantee, 'privilege', x.privilege_type,
                                               'grantable', x.is_grantable) order by x.grantee, x.privilege_type), '[]')
    into got from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x where p.oid = f;
  if md5(pg_get_functiondef(f)) <> old_md5 or got is distinct from want then
    raise exception 'ROLLBACK_DRIFT: % did not come back exactly (md5 %, grants %); nothing was changed', sig, md5(pg_get_functiondef(f)), got;
  end if;
  delete from public.zella_function_archive where migration = 'zella_delivery_summary_outcomes';
  delete from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes';
end $$;
commit;
