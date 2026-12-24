-- Exact rollback of sql/zella_clients.sql: brings zella_export_tables and zella_export_customer_data back from zella_function_archive and drops
-- what it made: its functions, the index on appointments, and customer_notes with every note in it. Nothing else about a person changes, and
-- the audit trail stays. Roll the web app back first, and sql/zella_client_files.sql if it is applied.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an archived original is missing
-- or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_export_tables()', 'e455022d5985aaa5afd8b9423b3f2e22'),
  ('public.zella_export_customer_data(uuid,uuid)', 'a99efaea8b3089bfacdee3276594eb2d'),
  ('public.zella_client_notes_erased()', '719c700246a7da1ecb2a7bff71c45492'),
  ('public.zella_clients_gate(uuid)', 'a0ea02c09ed13b8c40edc66458d78310'),
  ('public.zella_client_words(text,integer)', '9ad495f9e65820b0e425215dd0f5badd'),
  ('public.zella_client_rows(uuid,text,uuid[])', 'de1e0f3c9882ac1ad3e4894fda3d1c4a'),
  ('public.zella_client_extras(uuid,text,uuid[])', '90707cee144b6f19680f43f174877f97'),
  ('public.zella_clients_groups(uuid)', 'fc495a8919eb313b351f1b8a37ea4d82'),
  ('public.zella_clients_list(uuid,text,text,text,text,uuid,text,text,jsonb,integer)', '84d11c1d4df41c74cca61c73de12891f'),
  ('public.zella_client_one(uuid,uuid)', '9fcdda4a8d6742522a89a0fcb0f7c335'),
  ('public.zella_client_card(uuid,uuid)', '4a898850bc40aa396259140b459c0268'),
  ('public.zella_client_files(uuid,uuid)', '04127732408a7d7eafbfd70e9eef614c'),
  ('public.zella_client_story(uuid,uuid,text,jsonb,integer)', '209f37306c4e86c29a2808f71e9570af'),
  ('public.zella_client_note(uuid,text)', 'b260c133589c23f787595d68f8f28490'),
  ('public.zella_client_note_remove(uuid)', '01c6fb53dc533690459376cffc509c75'),
  ('public.zella_leads_board(uuid,integer)', '252693f019e879e2852699e4870bab60')
/*end*/ $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
/*olds*/
  ('public.zella_export_tables()', '46ff4df534dcf7c13563687da657d0cd'),
  ('public.zella_export_customer_data(uuid,uuid)', '7a8465080a749ac93b98bfbe361a3cd7')
/*end*/ $$;
do $$
declare a public.zella_function_archive; r record;
begin
  if not exists (select 1 from pg_temp.olds() o where md5(pg_get_functiondef(to_regprocedure(o.sig))) is distinct from o.want) and to_regclass('public.customer_notes') is null then return; end if;
  for r in select * from pg_temp.mine() loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  for r in select * from pg_temp.olds() loop
    select * into a from public.zella_function_archive z where z.migration = 'zella_clients' and z.signature = r.sig;
    if not found or a.definition_md5 <> r.want or md5(a.definition) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop trigger zella_client_notes_erased on public.audit_logs;
  for r in select m.sig from pg_temp.mine() m where not exists (select 1 from pg_temp.olds() o where o.sig = m.sig) loop execute 'drop function ' || r.sig; end loop;
  drop table public.customer_notes;
  drop index public.appointments_visits_idx;
  delete from public.payment_stop_tables where table_name = 'customer_notes';
  delete from public.zella_function_archive where migration = 'zella_clients';
end $$;
commit;
