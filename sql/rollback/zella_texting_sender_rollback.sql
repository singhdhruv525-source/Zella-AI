-- Undoes sql/zella_texting_sender.sql exactly: restores zella_prepare_sms as sql/zella_contact_window.sql made it and
-- production's zella_log_outbound_sms, or #727's on them when #727 came first (owner decision D-258; exact pairs, the
-- archived copy must be the version the current one was made from), both from zella_function_archive, byte for byte,
-- md5 checked after the restore
-- and drops zella_text_sender and zella_text_item_finish. Customer texts then go from the platform setting
-- sms_from_number again, with message only and the contact window kept. Refuses (ROLLBACK_DRIFT) if any function isn't
-- exactly that file's version (or the one it replaced): roll back sql/zella_texting_range_guard.sql first. Also
-- refuses, changing nothing, if a function still on this file's version has no archived original. Skipped texts stay
-- skipped with their reason. Safe to run twice. Messaging safety order (4 Dec 2026): roll this back before
-- sql/rollback/zella_contact_window_rollback.sql, which refuses (ROLLBACK_DRIFT) while this file sits on top.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed (the
-- messaging safety order: contact window's rollback and the texting sender's apply never pass their checks together)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; p regprocedure; a record; i integer; want jsonb := '{}';
  -- exact pairs, [this file's result, the version it found] (owner decision D-258: #727's versions too)
  pairs constant jsonb := '{
    "public.zella_prepare_sms(uuid,uuid,text,jsonb,text)": [["9e02db2e835824ad6748e66d8293de95", "b99cfa39e0e6d52c9ce7103d8734fb15"], ["b2189a1192db5b1148e99993408e9c6f", "57a87a76d551898afe5d6c8c6ade47e0"]],
    "public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)": [["d4822732a8572cb7b921278f3398c90f", "e0da1b39d78d6334df92c52c1cdb7467"], ["cd8574c3645cfd3137b0641806a3ae2c", "e33b6272cc3ec06e59685e3ac84c7ae6"]]
  }';
begin
  for f in select * from (values
      ('public.zella_text_sender(uuid)', '17b86c9c2803653f762215b0d507de75', ''),
      ('public.zella_text_item_finish(uuid,jsonb,boolean,text)', '0b4ae2948a8595d31741dc8d467c844e', '')) v(sig, mine, prod) loop
    p := to_regprocedure(f.sig);
    if p is not null and md5(pg_get_functiondef(p)) not in (f.mine, f.prod) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig;
    end if;
  end loop;
  for f in select key as sig, array(select jsonb_array_elements_text(value -> 0)) as mine, array(select jsonb_array_elements_text(value -> 1)) as prod
             from jsonb_each(pairs) loop
    p := to_regprocedure(f.sig);
    -- a core function is never absent in a state this file made or found: refuse rather than drop the helpers and
    -- commit without it, whatever the archive holds (CodeAnt on #732)
    if p is null then raise exception 'ROLLBACK_DRIFT: % is missing; nothing changed', f.sig; end if;
    if md5(pg_get_functiondef(p)) = any (f.prod) then want := want || jsonb_build_object(f.sig, md5(pg_get_functiondef(p))); continue; end if;
    i := array_position(f.mine, md5(pg_get_functiondef(p)));
    if i is null then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig; end if;
    want := want || jsonb_build_object(f.sig, f.prod[i]);   -- this result comes back as the version it was made from
  end loop;
  if to_regprocedure('public.zella_sms_range_check(text)') is not null then
    raise exception 'ROLLBACK_DRIFT: sql/zella_texting_range_guard.sql is still applied; roll it back first';
  end if;
  -- every function still on this file's version needs the version it replaced in the archive before anything changes
  for f in select key as sig, value #>> '{}' as prod from jsonb_each(want) loop
    p := to_regprocedure(f.sig);
    if md5(pg_get_functiondef(p)) <> f.prod then
      if to_regclass('public.zella_function_archive') is null then
        raise exception 'ROLLBACK_DRIFT: zella_function_archive is missing, so % can''t be restored; nothing changed', f.sig;
      end if;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_texting_sender' and signature = f.sig
                       and definition_md5 = f.prod and md5(definition) = definition_md5) then
        raise exception 'ROLLBACK_DRIFT: the version before this file of % is missing from zella_function_archive; nothing changed', f.sig;
      end if;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select definition from public.zella_function_archive where migration = 'zella_texting_sender' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_texting_sender';
  end if;
  drop function if exists public.zella_text_item_finish(uuid, jsonb, boolean, text);
  drop function if exists public.zella_text_sender(uuid);
  -- the restored versions, exactly: contact window's zella_prepare_sms and production's zella_log_outbound_sms, or #727's
  -- on them, each the version its result was made from
  for f in select key as sig, value #>> '{}' as prior from jsonb_each(want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.prior then
      raise exception 'ROLLBACK_DRIFT: % did not come back as the version before sql/zella_texting_sender.sql', f.sig;
    end if;
  end loop;
end $$;
commit;
