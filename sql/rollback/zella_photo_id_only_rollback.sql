-- Undoes sql/zella_photo_id_only.sql exactly: the four replaced functions come back from zella_function_archive, so the
-- business registration is required again for the owner's identity, for finishing Create Business and in Verification's
-- Missing list. A function changed after that file is not overwritten (ROLLBACK_DRIFT, nothing undone). Each owner's
-- identity tries that file lowered get back what it took off (a try counted since is kept), from zella_migration_values.
-- It also stops when the archived originals are missing while a function of that file is live (ROLLBACK_ARCHIVE_MISSING).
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
-- each function that file replaced (its fixed list, not only the rows the archive holds), before anything is
-- restored or dropped (CodeAnt 4921774385, 4922103340, 4922103760): the version before that file is already rolled
-- back; that file's version needs its archived original (ROLLBACK_ARCHIVE_MISSING); anything else, dropped included, is
-- a change made since and is never overwritten (ROLLBACK_DRIFT), archive or not
do $$
declare f record; v_live text; v_row boolean;
begin
  for f in select * from (values
      ('public.zella_onboarding_identity(uuid)', array['68ae4ae729e17ea782425786311af38c'], array['033898c435ded84e430e3eef873c3538']),
      ('public.zella_onboarding_document_rejected_trg()', array['2145a330d66b94fa30386e137683b990'], array['41fd4136bb0612d68e977c131d6d86cf']),
      ('public.zella_admin_setup_state(uuid)', array['79b7543c6844aa81db97abb6d56bad5e'], array['3bf3a840a35c59faa585dc0cf428f12f']),
      ('public.zella_admin_documents_page(jsonb)', array['f594edb6f48bd4812d7a54ec7bc6b95e'], array['48aecc481f0595098d257a987e28c5b0'])) v(sig, was, want) loop
    v_live := case when to_regprocedure(f.sig) is not null then md5(pg_get_functiondef(to_regprocedure(f.sig))) end;
    if v_live = any (f.was) then continue; end if;
    if v_live = any (f.want) then
      v_row := false;
      if to_regclass('public.zella_function_archive') is not null then
        v_row := exists (select 1 from public.zella_function_archive where migration = 'zella_photo_id_only' and signature = f.sig);
      end if;
      if not v_row then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was undone', f.sig; end if;
      continue;
    end if;
    raise exception 'ROLLBACK_DRIFT: % changed after zella_photo_id_only; nothing was undone', f.sig;
  end loop;
end $$;
do $$
declare a record; v_now text; v_gone boolean;
begin
  -- a function of this file is live but the archived originals are gone: nothing to restore them from, so never look
  -- done (CodeAnt 4921304038)
  -- (two steps: one query naming a missing table fails before it runs, so the table is checked first)
  if to_regclass('public.zella_function_archive') is null then v_gone := true;
  else v_gone := not exists (select 1 from public.zella_function_archive where migration = 'zella_photo_id_only'); end if;
  if v_gone and exists (select 1 from (values
           ('public.zella_onboarding_identity(uuid)', '033898c435ded84e430e3eef873c3538'),
           ('public.zella_onboarding_document_rejected_trg()', '41fd4136bb0612d68e977c131d6d86cf'),
           ('public.zella_admin_setup_state(uuid)', '3bf3a840a35c59faa585dc0cf428f12f'),
           ('public.zella_admin_documents_page(jsonb)', '48aecc481f0595098d257a987e28c5b0')) v(sig, migrated)
          where to_regprocedure(v.sig) is not null and md5(pg_get_functiondef(to_regprocedure(v.sig))) = v.migrated) then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived originals of zella_photo_id_only are missing; nothing was undone';
  end if;
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_photo_id_only' loop
    -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
    if md5(a.definition) is distinct from a.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
    end if;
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
