-- Undoes sql/zella_brand_name_full.sql exactly: every function it changed gets back the body archived before the
-- change (zella_function_archive, migration 'zella_brand_name_full'), checked by md5, and the archive rows are removed.
-- Staff and owner notices then say "Zella" alone again in those sentences. No other row changes.
-- Each function must be exactly the migration's result, or already its archived body; otherwise ROLLBACK_DRIFT and
-- nothing changes. Runs at read committed under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record; h text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;   -- never applied
  create temp table brand_done (sig text, done text) on commit drop;
  insert into brand_done values
    ('public.zella_admin_message_retry_check(text,uuid)', '1c96546827e051508638022a1a65234c'),
    ('public.zella_business_welcome()', 'fe5bcc00228a29e969a4fa36f7975ef4'),
    ('public.zella_calendar_mark_error(uuid,text,boolean)', '4955e13b26b248a0c6964737b74f0fc4'),
    ('public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)', '38f8b087a0eadc51cbeaa3ead115be72'),
    ('public.zella_check_milestones()', '1ac938452f91529554c183e298d8e625'),
    ('public.zella_config_migration_apply(uuid)', '008927d7239edcd68a0caa6f06aa23c5'),
    ('public.zella_config_migration_apply(uuid)', 'b0bc6b23c7cae962b722e6cd76bd21c2'),
    ('public.zella_detect_transfer_failures()', 'b2ba778bb9783f1919c763fe7b1071be'),
    ('public.zella_finish_calendar_sync(uuid,boolean,text,text)', 'cc0b83c3734547fc323acb360d10ba20'),
    ('public.zella_meta_fail_event(uuid,text,boolean)', '275007922f88f930ad77f8259e28943c'),
    ('public.zella_meta_record_check(text,boolean,text[],boolean,text)', '42bed5c25298a8d707900715ea8d5b04'),
    ('public.zella_performance_review(uuid,integer)', 'ac7d6b2b031b2f9d1bc423fdfbf5660a'),
    ('public.zella_record_callback_attempt(uuid,text,text,text,text)', '3144d213ba3264d63071aedd7b455c70'),
    ('public.zella_remind_integrations()', '94aa4249985cdaedb996903c08d1a103'),
    ('public.zella_report_call_failure(uuid,uuid,text,jsonb,text)', '652489a12e7469db823542a3a239afb6'),
    ('public.zella_website_record_discovery(uuid,text,text[],text[],integer,text)', '7c77fe54151bc57c3b916d28fda84409'),
    ('public.zella_website_record_page(uuid,integer,text,text,text,text,text[],jsonb,text)', '6a711906a7238759d609f158091ec21c');
  -- check everything first, so a problem changes nothing
  for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_brand_name_full' loop
    if to_regprocedure(a.signature) is null then raise exception 'ROLLBACK_DRIFT: % is missing', a.signature; end if;
    h := md5(pg_get_functiondef(a.signature::regprocedure));
    if h <> a.definition_md5 and not exists (select 1 from brand_done where sig = a.signature and done = h) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration (%)', a.signature, h;
    end if;
    if md5(a.definition) <> a.definition_md5 then raise exception 'ROLLBACK_DRIFT: the archived body of % does not match its md5', a.signature; end if;
  end loop;
  for a in select signature, definition, definition_md5 from public.zella_function_archive where migration = 'zella_brand_name_full' loop
    if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
      execute a.definition;
      if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
        raise exception 'ROLLBACK_DRIFT: % was not restored exactly', a.signature;
      end if;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_brand_name_full';
end $$;
commit;
