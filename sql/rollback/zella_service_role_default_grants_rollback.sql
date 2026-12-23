-- Rollback of sql/zella_service_role_default_grants.sql: grants service_role back exactly what that file revoked, as it
-- recorded in zella_migration_values (migration 'zella_service_role_default_grants', key 'revoked'), then removes the
-- record. On production that is EXECUTE on zella_sms_destination(text), zella_dispatch_destination_ok(uuid,uuid,text,
-- text) and zella_dispatch_destination_guard(), and insert, update, delete, truncate, references, trigger and maintain on
-- public.auto_reload_cap_overrides next to the select it kept: production's grants of 8 Dec 2026 again. With no record
-- (never applied, already rolled back, or applied where there was nothing to revoke) it changes nothing.
-- Changes no function body, table, row or other grantee. Refuses (ROLLBACK_DRIFT, nothing changed) unless the three
-- functions are still the versions the file checked (md5), each function and the table are still owned by postgres,
-- and the grants are exactly what the file left.
-- Not a guarded rollback (sql/zella_rollback_approvals.sql): it gives back to the server's own full-access role what
-- it held before, and opens nothing to anon, authenticated or any business. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $undo$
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
  rec jsonb; fn_back text[]; t_back text[]; t_want text[]; fn_go text[]; t_go text[]; t_go_want text[];
  sel_go boolean;   -- SELECT was held WITH GRANT OPTION and the file took only the option (CodeAnt round 3 on #744)
  f regprocedure; i int; n int; held text[]; others int;
begin
  if to_regclass('public.zella_migration_values') is null then return; end if;
  select value into rec from public.zella_migration_values
   where migration = 'zella_service_role_default_grants' and key = 'revoked';
  if rec is null then return; end if;   -- nothing this file revoked
  if sr is null or tbl is null then
    raise exception 'ROLLBACK_DRIFT: service_role or public.auto_reload_cap_overrides is missing';
  end if;
  select coalesce(array_agg(x), '{}') into fn_back from jsonb_array_elements_text(rec -> 'functions') x;
  select coalesce(array_agg(x order by x), '{}') into t_back from jsonb_array_elements_text(rec -> 'table') x;
  -- what of it was held WITH GRANT OPTION, given back with it (CodeAnt nitpick on #744); a record without these keys
  -- had none
  select coalesce(array_agg(x), '{}') into fn_go from jsonb_array_elements_text(coalesce(rec -> 'functions_grantable', '[]')) x;
  select coalesce(array_agg(x order by x), '{}') into t_go from jsonb_array_elements_text(coalesce(rec -> 'table_grantable', '[]')) x;
  if jsonb_typeof(coalesce(rec -> 'select_grantable', 'false')) <> 'boolean' then
    raise exception 'ROLLBACK_DRIFT: the record of what the file revoked is not one it writes (%)', rec;
  end if;
  sel_go := coalesce((rec ->> 'select_grantable')::boolean, false);   -- a record without it: SELECT had no option
  -- the grants the file revoked were postgres's, and this gives them back as postgres (CodeAnt round 5 on #744): a
  -- record naming another grantor is not one this can restore exactly (a record without the key is the earlier
  -- file's, whose grants were postgres's too)
  if coalesce(rec ->> 'grantor', 'postgres') <> 'postgres' then
    raise exception 'ROLLBACK_DRIFT: the record names grantor %, and this gives grants back as postgres only', rec ->> 'grantor';
  end if;
  if not (fn_go <@ fn_back) or not (t_go <@ t_back) then
    raise exception 'ROLLBACK_DRIFT: the record of what the file revoked is not one it writes (%)', rec;
  end if;
  if not (fn_back <@ fns) or not (t_back <@ array['DELETE','INSERT','MAINTAIN','REFERENCES','TRIGGER','TRUNCATE','UPDATE']) then
    raise exception 'ROLLBACK_DRIFT: the record of what the file revoked is not one it writes (%)', rec;
  end if;
  -- the state the file left: the same bodies, no service_role EXECUTE, select only on the table, no other grantee
  for i in 1 .. array_length(fns, 1) loop
    f := to_regprocedure(fns[i]);
    if f is null or md5(pg_get_functiondef(f)) is distinct from fn_md5[i] then
      raise exception 'ROLLBACK_DRIFT: % is not the version the file checked (md5 %)',
        fns[i], case when f is null then 'absent' else md5(pg_get_functiondef(f)) end;
    end if;
    if (select proowner from pg_proc where oid = f) is distinct from own then
      raise exception 'ROLLBACK_DRIFT: % is not owned by postgres (owner %)', fns[i], (select pg_get_userbyid(proowner) from pg_proc where oid = f);
    end if;
    select count(*) filter (where a.grantee = sr), count(*) filter (where a.grantee not in (p.proowner, sr))
      into n, others
      from pg_proc p left join lateral aclexplode(p.proacl) a on true where p.oid = f;
    if n > 0 or others > 0 then
      raise exception 'ROLLBACK_DRIFT: % has grants the file did not leave (%)', fns[i], (select proacl from pg_proc where oid = f);
    end if;
  end loop;
  if (select relowner from pg_class where oid = tbl) is distinct from own then
    raise exception 'ROLLBACK_DRIFT: public.auto_reload_cap_overrides is not owned by postgres (owner %)', (select pg_get_userbyid(relowner) from pg_class where oid = tbl);
  end if;
  select array_agg(a.privilege_type order by a.privilege_type) filter (where a.grantee = sr),
         count(*) filter (where a.grantee not in (c.relowner, sr))
    into held, others
    from pg_class c left join lateral aclexplode(c.relacl) a on true where c.oid = tbl;
  if others > 0 or held is distinct from array['SELECT']
     or exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and (a.is_grantable or a.grantor <> own)) then
    raise exception 'ROLLBACK_DRIFT: public.auto_reload_cap_overrides has grants the file did not leave (%)',
      (select relacl from pg_class where oid = tbl);
  end if;
  -- column grants (pg_attribute.attacl) are not in the table's ACL: there must be none (CodeAnt on #744)
  if exists (select 1 from pg_attribute a, aclexplode(a.attacl) x
              where a.attrelid = tbl and a.attnum > 0 and not a.attisdropped and x.grantee <> (select relowner from pg_class where oid = tbl)) then
    raise exception 'ROLLBACK_DRIFT: public.auto_reload_cap_overrides has column grants the file did not leave (%)', (select string_agg(a.attname || ' ' || a.attacl::text, ', ')
      from pg_attribute a where a.attrelid = tbl and a.attnum > 0 and a.attacl is not null);
  end if;

  foreach f in array fn_back::regprocedure[] loop
    execute format('grant execute on function %s to service_role%s', f,
                   case when f = any (fn_go::regprocedure[]) then ' with grant option' else '' end);
  end loop;
  if t_back <> '{}' then
    execute format('grant %s on table public.auto_reload_cap_overrides to service_role', array_to_string(t_back, ', '));
  end if;
  if t_go <> '{}' then
    execute format('grant %s on table public.auto_reload_cap_overrides to service_role with grant option', array_to_string(t_go, ', '));
  end if;
  if sel_go then
    grant select on table public.auto_reload_cap_overrides to service_role with grant option;
  end if;
  delete from public.zella_migration_values where migration = 'zella_service_role_default_grants';

  -- the result, checked
  select array_agg(x order by x) into t_want from unnest(t_back || array['SELECT']) x;
  select array_agg(a.privilege_type order by a.privilege_type) into held
    from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr;
  if held is distinct from t_want
     or (select count(*) from pg_proc p, aclexplode(p.proacl) a
          where p.oid = any (fn_back::regprocedure[]::oid[]) and a.grantee = sr and a.privilege_type = 'EXECUTE')
        <> coalesce(array_length(fn_back, 1), 0)
     or (select count(*) from pg_proc p, aclexplode(p.proacl) a
          where p.oid = any (fn_back::regprocedure[]::oid[]) and a.grantee = sr and a.privilege_type = 'EXECUTE' and a.is_grantable)
        <> coalesce(array_length(fn_go, 1), 0) then
    raise exception 'ROLLBACK_DRIFT: the grants did not return to what the file found';
  end if;
  select coalesce(array_agg(a.privilege_type order by a.privilege_type), '{}') into t_go_want
    from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and a.is_grantable and a.privilege_type = any (t_back);
  if t_go_want is distinct from t_go
     or sel_go is distinct from exists (select 1 from pg_class c, aclexplode(c.relacl) a
                                          where c.oid = tbl and a.grantee = sr and a.is_grantable and a.privilege_type = 'SELECT') then
    raise exception 'ROLLBACK_DRIFT: the grant options did not return to what the file found';
  end if;
  if exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = tbl and a.grantee = sr and a.grantor <> own)
     or exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = any (fns::regprocedure[]::oid[]) and a.grantee = sr and a.grantor <> own) then
    raise exception 'ROLLBACK_DRIFT: a grant to service_role is not postgres''s after the rollback';
  end if;
end $undo$;
commit;
