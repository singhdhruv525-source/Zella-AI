-- Zella Voice: take back the service role grants production's default privileges added on the 8 Dec 2026 deploy
-- (cards 08 and 09; docs/admin/handoff/deploy-8dec/).
-- WHY (SEC-7, least privilege; DB-14): on production, Supabase's default privileges give service_role EXECUTE on every
-- new function in public and every privilege on every new table there, unless the file revokes it from service_role by
-- name. sql/zella_dispatch_destination.sql revokes only from public, anon and authenticated, so production's three
-- dispatch destination functions are {postgres=X,service_role=X}; its isolated copy has no such default, so the card
-- expected postgres only. sql/zella_auto_reload_cap_max.sql grants service_role only select on
-- auto_reload_cap_overrides, but production's table ACL gives service_role arwdDxtm. No tenant exposure (service_role is
-- already the server's full-access role); this puts production where the two files meant it to be.
-- WHAT CHANGES:
--   1. revoke execute from service_role on zella_sms_destination(text), zella_dispatch_destination_ok(uuid,uuid,text,
--      text) and zella_dispatch_destination_guard(). They stay callable by their owner only, which is all they need:
--      the triggers on sms_messages and email_messages run the guard; the guard and zella_dispatch_destination_ok are
--      security definer (owner postgres), so the calls they make to the other two run as the owner. No other function
--      in sql/ calls any of the three (main, 8 Dec 2026).
--   2. revoke insert, update, delete, truncate, references and trigger on public.auto_reload_cap_overrides from
--      service_role, and maintain too on Postgres 17 and later (production; that privilege does not exist before 17).
--      service_role keeps select, as sql/zella_auto_reload_cap_max.sql grants, but never WITH GRANT OPTION: where it
--      holds select with the option, only the option is revoked (CodeAnt round 3 on #744: else service_role could pass
--      reads on to any role). The table is written only by zella_admin_set_auto_reload_cap_max, which runs as its owner.
--   No function body, table, row or other grantee changes.
-- DEPENDS ON: sql/zella_dispatch_destination.sql and sql/zella_auto_reload_cap_max.sql (applied 8 Dec 2026).
-- VERSION GUARD (DB-3): each of the three functions must be md5(pg_get_functiondef) zella_sms_destination
-- 0b8f40ab34fb826c9e231c59169c18f1, zella_dispatch_destination_ok 7cbefabbb16b2faf013b3413bd3d7ef9,
-- zella_dispatch_destination_guard 4f212ddbbd84ed4cf6c923a84843f47e (production's, read 8 Dec 2026; the same on
-- Postgres 16 and 17). Owner: postgres, of each function and the table. Grants: no grantee but the owner and service_role; service_role holds EXECUTE or nothing on
-- each function, and on the table either production's set (select plus everything revoked here) or select only.
-- No column grant on the table (pg_attribute.attacl), which a table ACL check would not see. Every grant to service_role
-- made by postgres (the grantor; CodeAnt round 5 on #744): a grant service_role made itself, with a grant option, is
-- not this file's to revoke, and the rollback could not give it back as it was (it grants as postgres).
-- Anything else stops with VERSION_MISMATCH and nothing changes. After the revoke it checks the result (a grant made
-- by another role would survive a revoke) and stops with VERSION_MISMATCH, changing nothing, if service_role still
-- holds any of it, or holds select WITH GRANT OPTION (the option is checked, not only the privilege names).
-- WHAT IT RECORDS: exactly what it revoked, its grantor (always postgres, checked above), and which of it service_role held WITH GRANT OPTION (functions_grantable,
-- table_grantable; CodeAnt nitpick on #744), and select_grantable: true when it took select's grant option, in zella_migration_values (migration 'zella_service_role_default_grants',
-- key 'revoked'), which is all the rollback grants back. Where there is nothing to revoke (a database without
-- production's default privileges, such as the isolated copy) it changes and records nothing.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- SAFE TO RUN TWICE (DB-2): a second run finds its record and the result, and changes nothing.
-- WHO CAN DO WHAT AFTER: service_role can no longer call the three functions or write the overrides table directly;
-- it still reads the table. anon, authenticated and public: unchanged (nothing).
-- VERIFY (read only):
--   select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)), p.proacl from pg_proc p
--    where p.oid in ('public.zella_sms_destination(text)'::regprocedure,
--      'public.zella_dispatch_destination_ok(uuid,uuid,text,text)'::regprocedure,
--      'public.zella_dispatch_destination_guard()'::regprocedure);           -- each {postgres=X/postgres}
--   select relacl from pg_class where oid = 'public.auto_reload_cap_overrides'::regclass;
--                                                       -- {postgres=arwdDxtm/postgres,service_role=r/postgres}
--   select value from public.zella_migration_values where migration = 'zella_service_role_default_grants';
-- TESTS: tests/service_role_default_grants/run.sh (isolated Postgres only; it grants service_role first, as production).
-- ROLLBACK: sql/rollback/zella_service_role_default_grants_rollback.sql (exact: grants back what this file recorded).
-- Rules: SEC-7, DB-1 to DB-4, DB-7, DB-14, NN-4, NN-10.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $grants$
declare
  fns constant text[] := array['public.zella_sms_destination(text)',
                               'public.zella_dispatch_destination_ok(uuid,uuid,text,text)',
                               'public.zella_dispatch_destination_guard()'];
  fn_md5 constant text[] := array['0b8f40ab34fb826c9e231c59169c18f1',
                                  '7cbefabbb16b2faf013b3413bd3d7ef9',
                                  '4f212ddbbd84ed4cf6c923a84843f47e'];
  tbl constant regclass := to_regclass('public.auto_reload_cap_overrides');
  sr oid := (select oid from pg_roles where rolname = 'service_role');
  -- the owner the file was written for (CodeAnt round 4): the grant checks leave the owner out, so it is checked itself
  own oid := (select oid from pg_roles where rolname = 'postgres');
  -- what production's default privileges add beyond the file's select (maintain exists from Postgres 17)
  extra text[] := array['DELETE','INSERT','REFERENCES','TRIGGER','TRUNCATE','UPDATE']
                  || case when current_setting('server_version_num')::int >= 170000 then array['MAINTAIN'] else '{}'::text[] end;
  t_pre text[]; t_post constant text[] := array['SELECT'];
  f regprocedure; i int; held text[]; others int;
  fn_with text[] := '{}'; t_held text[]; t_revoke text[] := '{}';
  fn_go text[] := '{}'; t_go text[] := '{}';   -- what of it service_role held WITH GRANT OPTION (CodeAnt nitpick on #744)
  sel_go boolean;   -- service_role holds SELECT WITH GRANT OPTION: it keeps SELECT, never the option (CodeAnt round 3)
  done_before boolean;
begin
  select array_agg(x order by x) into t_pre from unnest(extra || array['SELECT']) x;
  if sr is null or tbl is null or to_regclass('public.zella_migration_values') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (service_role, auto_reload_cap_overrides, zella_migration_values)';
  end if;
  for i in 1 .. array_length(fns, 1) loop
    f := to_regprocedure(fns[i]);
    if f is null or md5(pg_get_functiondef(f)) is distinct from fn_md5[i] then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)',
        fns[i], case when f is null then 'absent' else md5(pg_get_functiondef(f)) end;
    end if;
    if (select proowner from pg_proc where oid = f) is distinct from own then
      raise exception 'VERSION_MISMATCH: % is not owned by postgres (owner %)', fns[i], (select pg_get_userbyid(proowner) from pg_proc where oid = f);
    end if;
    -- only postgres's grants are this file's to revoke, and the rollback grants as postgres (CodeAnt round 5 on #744)
    if exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = f and a.grantee = sr and a.grantor <> own) then
      raise exception 'VERSION_MISMATCH: % has a grant to service_role made by %, not postgres (%)', fns[i],
        (select string_agg(distinct pg_get_userbyid(a.grantor), ', ') from pg_proc p, aclexplode(p.proacl) a where p.oid = f and a.grantee = sr and a.grantor <> own),
        (select proacl from pg_proc where oid = f);
    end if;
    select array_agg(a.privilege_type order by a.privilege_type) filter (where a.grantee = sr),
           count(*) filter (where a.grantee not in (p.proowner, sr))
      into held, others
      from pg_proc p left join lateral aclexplode(p.proacl) a on true where p.oid = f;
    if others > 0 or coalesce(held, '{}') not in ('{}'::text[], array['EXECUTE']) then
      raise exception 'VERSION_MISMATCH: % has grants this file was not written for (%)', fns[i],
        (select proacl from pg_proc where oid = f);
    end if;
    if held is not null then fn_with := fn_with || fns[i]; end if;
    if exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = f and a.grantee = sr and a.is_grantable) then
      fn_go := fn_go || fns[i];
    end if;
  end loop;
  if (select relowner from pg_class where oid = tbl) is distinct from own then
    raise exception 'VERSION_MISMATCH: public.auto_reload_cap_overrides is not owned by postgres (owner %)', (select pg_get_userbyid(relowner) from pg_class where oid = tbl);
  end if;
  if exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and a.grantor <> own) then
    raise exception 'VERSION_MISMATCH: public.auto_reload_cap_overrides has a grant to service_role made by %, not postgres (%)',
      (select string_agg(distinct pg_get_userbyid(a.grantor), ', ') from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and a.grantor <> own),
      (select relacl from pg_class where oid = tbl);
  end if;
  select array_agg(a.privilege_type order by a.privilege_type) filter (where a.grantee = sr),
         count(*) filter (where a.grantee not in (c.relowner, sr))
    into t_held, others
    from pg_class c left join lateral aclexplode(c.relacl) a on true where c.oid = tbl;
  if others > 0 or coalesce(t_held, '{}') not in (t_pre, t_post) then
    raise exception 'VERSION_MISMATCH: public.auto_reload_cap_overrides has grants this file was not written for (%)',
      (select relacl from pg_class where oid = tbl);
  end if;
  -- column grants (pg_attribute.attacl) are not in the table's ACL: there must be none (CodeAnt on #744)
  if exists (select 1 from pg_attribute a, aclexplode(a.attacl) x
              where a.attrelid = tbl and a.attnum > 0 and not a.attisdropped and x.grantee <> (select relowner from pg_class where oid = tbl)) then
    raise exception 'VERSION_MISMATCH: public.auto_reload_cap_overrides has column grants this file was not written for (%)', (select string_agg(a.attname || ' ' || a.attacl::text, ', ')
      from pg_attribute a where a.attrelid = tbl and a.attnum > 0 and a.attacl is not null);
  end if;
  if t_held = t_pre then t_revoke := extra; end if;
  select coalesce(array_agg(a.privilege_type order by a.privilege_type), '{}') into t_go
    from pg_class c, aclexplode(c.relacl) a
   where c.oid = tbl and a.grantee = sr and a.is_grantable and a.privilege_type = any (t_revoke);
  sel_go := exists (select 1 from pg_class c, aclexplode(c.relacl) a
                     where c.oid = tbl and a.grantee = sr and a.is_grantable and a.privilege_type = 'SELECT');
  done_before := exists (select 1 from public.zella_migration_values
                          where migration = 'zella_service_role_default_grants' and key = 'revoked');
  if done_before then
    if fn_with <> '{}' or t_revoke <> '{}' or sel_go then
      raise exception 'VERSION_MISMATCH: service_role was granted again after this file ran; ask the owner';
    end if;
    return;   -- already applied
  end if;
  if fn_with = '{}' and t_revoke = '{}' and not sel_go then return; end if;   -- nothing to revoke here (no default privileges)

  foreach f in array fn_with::regprocedure[] loop
    execute format('revoke execute on function %s from service_role', f);
  end loop;
  if t_revoke <> '{}' then
    execute format('revoke %s on table public.auto_reload_cap_overrides from service_role', array_to_string(t_revoke, ', '));
  end if;
  if sel_go then   -- keeps SELECT; only the right to pass it on goes (no cascade: the guard above allowed no other grantee)
    revoke grant option for select on table public.auto_reload_cap_overrides from service_role;
  end if;
  insert into public.zella_migration_values (migration, key, value)
    values ('zella_service_role_default_grants', 'revoked', jsonb_build_object('functions', to_jsonb(fn_with), 'table', to_jsonb(t_revoke), 'grantor', 'postgres',
                                                                   'functions_grantable', to_jsonb(fn_go), 'table_grantable', to_jsonb(t_go))
                                                || case when sel_go then jsonb_build_object('select_grantable', true) else '{}'::jsonb end);

  -- the result, checked: a grant another role made survives a revoke, so nothing counts until this holds
  for i in 1 .. array_length(fns, 1) loop
    if exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = to_regprocedure(fns[i]) and a.grantee = sr) then
      raise exception 'VERSION_MISMATCH: service_role still has EXECUTE on % (%); nothing was changed', fns[i],
        (select proacl from pg_proc where oid = to_regprocedure(fns[i]));
    end if;
  end loop;
  select array_agg(a.privilege_type order by a.privilege_type) into t_held
    from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr;
  if t_held is distinct from t_post then
    raise exception 'VERSION_MISMATCH: service_role holds % on public.auto_reload_cap_overrides, not select only; nothing was changed', t_held;
  end if;
  -- and none of it WITH GRANT OPTION: privilege names alone don't show the option (CodeAnt round 3 on #744)
  if exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and a.is_grantable) then
    raise exception 'VERSION_MISMATCH: service_role can still pass on % on public.auto_reload_cap_overrides (grant option); nothing was changed',
      (select relacl from pg_class where oid = tbl);
  end if;
end $grants$;
commit;
