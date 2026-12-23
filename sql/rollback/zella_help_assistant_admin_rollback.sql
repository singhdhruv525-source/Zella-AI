-- Zella Voice: undo sql/zella_help_assistant_admin.sql exactly (D-346, the admin dashboard's Help assistant page): the
-- three replaced functions (the two settings functions and the article save) come back from zella_function_archive as
-- they were, then this file's two functions go. Settings saved through the page stay (they are platform settings the
-- Help chat file owns). Refuses, changing nothing:
--   ROLLBACK_DRIFT   one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_ARCHIVE a replaced function is still this file's version, or missing, and its archived original is
--                    missing (decided by the replaced functions' own versions, never by whether this file's functions
--                    are still there); the archive rows are deleted only after every replaced function is back
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/help_assistant_admin/run.sh.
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
    "public.zella_assistant_model_keys()": "d98589e14178779b283225658fbc13c3",
    "public.zella_admin_assistant_test_begin(text,text,text)": "5588d6f730337baa284b533017a053dc"
  }';
  replaced constant jsonb := '{
    "public.zella_admin_assistant_settings()": ["dc0510861e02fa8fe981b138e2fcc899", "a12dc6a86f3ae3e0f1a6f24575406321"],
    "public.zella_admin_assistant_settings_save(jsonb)": ["0677030534784f11ae4983f4e4be1ee2", "a8d36c7ce7d7b8022d16dd851e5709c3"],
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": ["ebfa78da3790b70342163a98c3b72cc8", "d5d85980a39a7a9bfddc850b4168a5e8"]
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
declare a record; f record;
  replaced constant jsonb := '{
    "public.zella_admin_assistant_settings()": ["dc0510861e02fa8fe981b138e2fcc899", "a12dc6a86f3ae3e0f1a6f24575406321"],
    "public.zella_admin_assistant_settings_save(jsonb)": ["0677030534784f11ae4983f4e4be1ee2", "a8d36c7ce7d7b8022d16dd851e5709c3"],
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": ["ebfa78da3790b70342163a98c3b72cc8", "d5d85980a39a7a9bfddc850b4168a5e8"]
  }';
begin
  -- each replaced function that is still this file's version, or is missing altogether, must come back from its
  -- archived original; a missing one is never skipped (CodeAnt 5005946873 on #931)
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 1 then
      a := null;
      select signature, definition, definition_md5 into a from public.zella_function_archive
       where migration = 'zella_help_assistant_admin' and signature = f.key and definition_md5 = f.value ->> 0;
      if a.signature is null then
        raise exception 'ROLLBACK_ARCHIVE: % is % and its archived original is missing', f.key,
          case when to_regprocedure(f.key) is null then 'missing' else 'this file''s version' end;
      end if;
      execute a.definition;
      -- a function that was dropped comes back without its grants: give it the ones the Help chat file gives it
      execute format('revoke all on function %s from public, anon', f.key);
      execute format('grant execute on function %s to authenticated, service_role', f.key);
      if md5(pg_get_functiondef(f.key::regprocedure)) <> f.value ->> 0 then
        raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', f.key;
      end if;
    end if;
  end loop;
end $$;
do $$
declare f record;
  replaced constant jsonb := '{
    "public.zella_admin_assistant_settings()": "dc0510861e02fa8fe981b138e2fcc899",
    "public.zella_admin_assistant_settings_save(jsonb)": "0677030534784f11ae4983f4e4be1ee2",
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": "ebfa78da3790b70342163a98c3b72cc8"
  }';
begin
  -- the archive goes only once every replaced function is back as its original
  for f in select key, value from jsonb_each_text(replaced) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_ARCHIVE: % is not back as its original', f.key;
    end if;
  end loop;
end $$;
delete from public.zella_function_archive where migration = 'zella_help_assistant_admin';
drop function if exists public.zella_admin_assistant_test_begin(text,text,text);
drop function if exists public.zella_assistant_model_keys();
commit;
