-- Rollback of sql/zella_test_line.sql: drops the two functions (each only while it is this file's version:
-- ROLLBACK_DRIFT) and removes the settings this file added (setup_test_line, vapi_telnyx_credential_id); settings that
-- were there before it stay. The audit rows stay (DB-4). Read committed, under the zella_schema_change lock. Safe to run twice.
begin;
set local client_min_messages = warning;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_test_line_record(uuid,text,text,text)', 'e5341a72d7da67e3cf7570b749da38c9'),
      ('public.zella_test_line_get(uuid)', '6440d93b94c261a1015c843908ae73de')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null then
      if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
        raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
      end if;
    end if;
  end loop;
  delete from public.platform_settings where key in (select key from public.zella_migration_settings where migration = 'zella_test_line');
  delete from public.zella_migration_settings where migration = 'zella_test_line';
end $$;
drop function if exists public.zella_test_line_record(uuid, text, text, text);
drop function if exists public.zella_test_line_get(uuid);
commit;
