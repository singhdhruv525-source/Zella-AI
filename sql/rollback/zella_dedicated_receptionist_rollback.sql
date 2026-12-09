-- Zella Voice: rollback of sql/zella_dedicated_receptionist.sql. Removes the seven functions, the append-only triggers,
-- the two tables, their payment_stop_tables rows, its catalog row (when live_switch_catalog exists) and only the
-- settings it recorded in zella_migration_settings. A rollback never deletes data: refuses (ROWS_EXIST) while
-- business_assistants or business_assistant_events has a row, and (SWITCH_ON) while dedicated_receptionist_live is on
-- (turn it off first: that alone puts every call back on today's per-call build). Refuses (VERSION_MISMATCH) when a
-- function isn't the file's. Roll back sql/zella_assistant_sync_queue.sql first when it is applied (VERSION_MISMATCH
-- otherwise: its functions need these tables). Read committed only, under the zella_schema_change lock; 3 second lock
-- wait. Safe to run twice. Verify: tests/dedicated_receptionist/run.sh.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare f record; v_rows boolean := false;
begin
  for f in select * from (values
      ('public.zella_dedicated_receptionist_live()', '640b34c815c70f34876dfa830651dbf2'),
      ('public.zella_assistant_in_scope(uuid)', '9f4003d032a5d96f44da156c71f16e44'),
      ('public.zella_admin_dedicated_receptionist_scope(jsonb,text)', '54dc4e50258aeb02960835e41a625163'),
      ('public.zella_admin_business_assistant(uuid)', '64b3b98c49a66d930c69ebaada47d97d'),
      ('public.zella_admin_business_assistant_events(uuid,bigint)', 'eace9e895925e2a1e6cf8d64c446b011'),
      ('public.zella_business_assistant_events_append_only()', '8243ecf0d399aa2d389d4afc6ca92c99'),
      ('public.zella_business_assistant_events_no_truncate()', '0406f55e5398e98ec57a6be2d3f9d8f3')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_dedicated_receptionist.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_assistant_sync_claim(integer)') is not null then
    raise exception 'VERSION_MISMATCH: sql/zella_assistant_sync_queue.sql is applied; roll it back first. Nothing was rolled back';
  end if;
  -- dynamic: after a first rollback the tables are gone
  if to_regclass('public.business_assistants') is not null then
    execute 'select exists (select 1 from public.business_assistants) or exists (select 1 from public.business_assistant_events)' into v_rows;
  end if;
  if v_rows then
    raise exception 'ROWS_EXIST: business_assistants or business_assistant_events has rows; a rollback never deletes them. Nothing was rolled back';
  end if;
  if exists (select 1 from public.platform_settings s where s.key = 'dedicated_receptionist_live' and s.value = 'true'::jsonb) then
    raise exception 'SWITCH_ON: dedicated_receptionist_live is on; turn it off first. Nothing was rolled back';
  end if;
  if to_regclass('public.live_switch_catalog') is not null then
    execute 'delete from public.live_switch_catalog where key = ''dedicated_receptionist_live''';
  end if;
end $$;
drop function if exists public.zella_admin_business_assistant_events(uuid, bigint);
drop function if exists public.zella_admin_business_assistant(uuid);
drop function if exists public.zella_admin_dedicated_receptionist_scope(jsonb, text);
drop function if exists public.zella_assistant_in_scope(uuid);
drop function if exists public.zella_dedicated_receptionist_live();
drop table if exists public.business_assistant_events;
drop table if exists public.business_assistants;
drop function if exists public.zella_business_assistant_events_append_only();
drop function if exists public.zella_business_assistant_events_no_truncate();
delete from public.payment_stop_tables where table_name in ('business_assistants', 'business_assistant_events');
delete from public.platform_settings where key in (select key from public.zella_migration_settings where migration = 'zella_dedicated_receptionist');
delete from public.zella_migration_settings where migration = 'zella_dedicated_receptionist';
commit;
