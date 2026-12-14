-- Undoes sql/zella_photo_id_only.sql exactly: the four replaced functions come back from zella_function_archive, so the
-- business registration is required again for the owner's identity, for finishing Create Business and in Verification's
-- Missing list. A function changed after that file is not overwritten (ROLLBACK_DRIFT, nothing undone). Each owner's
-- identity tries that file lowered get back what it took off (a try counted since is kept), from zella_migration_values.
-- Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_now text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_photo_id_only' loop
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    -- a function dropped since (v_now null) is drift too: never recreated by the loop below
    if v_now is distinct from a.definition_md5 and (v_now is null or v_now not in ('033898c435ded84e430e3eef873c3538', '41fd4136bb0612d68e977c131d6d86cf',
                                                                 '3bf3a840a35c59faa585dc0cf428f12f', '48aecc481f0595098d257a987e28c5b0')) then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_photo_id_only; nothing was undone', a.signature;
    end if;
  end loop;
  for a in select * from public.zella_function_archive where migration = 'zella_photo_id_only' loop
    execute a.definition;
  end loop;
  -- the tries step 5 lowered: add back what it took off
  if to_regclass('public.zella_migration_values') is not null then
    update public.owner_onboarding o
       set identity_attempts = least(1000, o.identity_attempts + ((v.value ->> 'was')::integer - (v.value ->> 'set')::integer)), updated_at = now()
      from public.zella_migration_values v
     where v.migration = 'zella_photo_id_only' and v.key = 'identity_attempts:' || o.business_id;
    delete from public.zella_migration_values where migration = 'zella_photo_id_only';
  end if;
  delete from public.zella_function_archive where migration = 'zella_photo_id_only';
end $$;
commit;
