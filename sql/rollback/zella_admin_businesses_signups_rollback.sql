-- Zella Voice: undo sql/zella_admin_businesses_signups.sql exactly (D-348): the admin Businesses list comes back from
-- zella_function_archive as it was (self signups listed whatever their state, no cameFrom), then this file's helper
-- goes. No data changes either way. Refuses, changing nothing:
--   ROLLBACK_DRIFT   this file's helper or the list is not this file's version (someone changed it since)
--   ROLLBACK_ARCHIVE the list's archived definition is missing
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/admin_businesses_signups/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_admin_businesses_came_from(text)": "dc9fa27dcd4011b237400acb6daea804"
  }';
  replaced constant jsonb := '{
    "public.zella_admin_businesses_page(jsonb)": ["f3e985fec5d510ab19d1549ec26484f7", "061d558ae1aaf0ca41c1679b16c86d08"]
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is not null and not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'ROLLBACK_DRIFT: % is neither this file''s version nor the one it replaced (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;
do $$
declare a record; v_n int := 0;
begin
  for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_admin_businesses_signups' loop
    if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
      execute a.definition;
      if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
        raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', a.signature;
      end if;
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n not in (0, 1) then raise exception 'ROLLBACK_ARCHIVE: % of 1 archived definitions found', v_n; end if;
  if v_n = 0 and to_regprocedure('public.zella_admin_businesses_came_from(text)') is not null then
    raise exception 'ROLLBACK_ARCHIVE: the archived definition is missing';
  end if;
end $$;
delete from public.zella_function_archive where migration = 'zella_admin_businesses_signups';
drop function if exists public.zella_admin_businesses_came_from(text);
commit;
