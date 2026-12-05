-- Zella Voice: staff and owner notices name the brand in full, "Zella Voice", never "Zella" alone (BRD-1, NN-12).
--
-- WHY: sql/zella_brand_name.sql (applied) fixed sender names, subjects and set phrases, but left running sentences in
-- the short form ("Zella tried ...", "Zella lost access ..."). The rulebook allows no short form: BRD-1 says "always
-- written in full ... never Zella alone", including everything the business's staff read. A read of every function on
-- an isolated copy of production's structure (tests/lib/build_live.sh, 5 Dec 2026) found 18 functions whose text
-- still says "Zella" alone; 16 are changed here. Function names, headers (X-Zella-Secret) and comments are not
-- brand text and are not touched. zella_claim_owner_emails, named in the request, is retired in production (it returns [] since
-- sql/zella_email_delivery.sql) and has no brand text left.
-- Not here, because open pull requests replace them and already say "Zella Voice": zella_review_ingest (#267) and
-- zella_review_post_result (#270).
--
-- WHAT: in each function, the exact phrase below gets "Zella Voice" in place of "Zella". Nothing else in any body
-- changes; signatures and grants stay (CREATE OR REPLACE). No table data changes.
--
-- VERSION GUARD (DB-3): each function must be production's version (md5 of pg_get_functiondef, read from the isolated
-- copy; confirm production's md5s read only before applying), or the version the built, not yet applied files
-- sql/zella_transfer_numbers_us.sql, sql/zella_contact_window.sql or sql/zella_business_clock.sql leave (accepted so
-- the order doesn't matter for this file; those three already say "Zella Voice" or have no such sentence, except
-- zella_config_migration_apply, which is patched in both versions), or this file's result. Each phrase must appear
-- exactly once. Otherwise VERSION_MISMATCH and nothing changes. Each original body is archived first
-- (zella_function_archive, migration 'zella_brand_name_full'). Read committed, under the zella_schema_change lock.
-- ORDER: apply after the three files above if they are going in soon: their own guards accept only production's
-- versions, so after this file they would refuse (VERSION_MISMATCH, nothing changed) until rebuilt on this version.
-- SAFE TO RUN TWICE (DB-2): a function already at this file's result is skipped.
-- VERIFY: the query in tests/brand_name_full/run.sh (every function at its recorded result md5; no bare "Zella" left).
-- TESTS: tests/brand_name_full/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_brand_name_full_rollback.sql restores each archived body exactly and
-- removes the archive rows. Needs the owner's approval before it is applied (NN-4).
-- Rules: BRD-1, BRD-4, NN-12, DB-1, DB-2, DB-3, DB-4, DB-7, DB-13, NN-4, NN-10, QA-1.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record; x record; d text; h text; n int; v_done text;
begin
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive is missing';
  end if;
  -- (signature, a version this file accepts, the md5 this file leaves from it)
  create temp table brand_versions (sig text, base text, done text) on commit drop;
  insert into brand_versions values
    ('public.zella_admin_message_retry_check(text,uuid)', '3d1d6c387b073960130a38f48c49aa31', '1c96546827e051508638022a1a65234c'),
    ('public.zella_business_welcome()', '82015dc80e603952e98b0c08292bdff0', 'fe5bcc00228a29e969a4fa36f7975ef4'),
    ('public.zella_calendar_mark_error(uuid,text,boolean)', '7f647f65e5c25ba50a13bd1a09b0e737', '4955e13b26b248a0c6964737b74f0fc4'),
    ('public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)', '28b4fdb96a486818eab38e79c04462ca', '38f8b087a0eadc51cbeaa3ead115be72'),
    ('public.zella_check_milestones()', 'e278ee71620f6d58dbb0a01c2dbb2dd3', '1ac938452f91529554c183e298d8e625'),
    ('public.zella_config_migration_apply(uuid)', '0e3657452f967fca3d57aae6a31043e5', '008927d7239edcd68a0caa6f06aa23c5'),
    ('public.zella_config_migration_apply(uuid)', 'edd0318b1634a2ac89bfeb3214d6977a', 'b0bc6b23c7cae962b722e6cd76bd21c2'),
    ('public.zella_detect_transfer_failures()', '5c50f549b49efde6aab096a25d893f47', 'b2ba778bb9783f1919c763fe7b1071be'),
    ('public.zella_finish_calendar_sync(uuid,boolean,text,text)', 'f7012f3004e0d9b7c271563bbd96989f', 'cc0b83c3734547fc323acb360d10ba20'),
    ('public.zella_meta_fail_event(uuid,text,boolean)', '6239e02c83734ae346acfcc36044ac75', '275007922f88f930ad77f8259e28943c'),
    ('public.zella_meta_record_check(text,boolean,text[],boolean,text)', '167359f8ee55e4e9b9f4a79c62d2544d', '42bed5c25298a8d707900715ea8d5b04'),
    ('public.zella_performance_review(uuid,integer)', 'dea7d62b744b35509edd3552d7d8b017', 'ac7d6b2b031b2f9d1bc423fdfbf5660a'),
    ('public.zella_performance_review(uuid,integer)', '09a2c690652f6b526fac4b5a43d882ae', '09a2c690652f6b526fac4b5a43d882ae'),
    ('public.zella_record_callback_attempt(uuid,text,text,text,text)', 'c80bef3bd34071a67f5d4009a211dbac', '3144d213ba3264d63071aedd7b455c70'),
    ('public.zella_record_callback_attempt(uuid,text,text,text,text)', '27cd1c73299d6a92ea83394910abcc52', '27cd1c73299d6a92ea83394910abcc52'),
    ('public.zella_remind_integrations()', 'f716717553685b88b465d62202662405', '94aa4249985cdaedb996903c08d1a103'),
    ('public.zella_remind_integrations()', '7004e9f2d8434665055d196aee2ef1ad', '7004e9f2d8434665055d196aee2ef1ad'),
    ('public.zella_report_call_failure(uuid,uuid,text,jsonb,text)', '163eff9807f5ed395248eff1475ca1b2', '652489a12e7469db823542a3a239afb6'),
    ('public.zella_website_record_discovery(uuid,text,text[],text[],integer,text)', '47264e0bec04ae470093837643d655ad', '7c77fe54151bc57c3b916d28fda84409'),
    ('public.zella_website_record_page(uuid,integer,text,text,text,text,text[],jsonb,text)', '30307659db602beefeaf0f7acecfd521', '6a711906a7238759d609f158091ec21c');
  -- (signature, exact phrase, its replacement): each phrase must appear exactly once in the version being patched
  create temp table brand_phrases (sig text, old text, new text) on commit drop;
  insert into brand_phrases values
    ('public.zella_admin_message_retry_check(text,uuid)', 'Only messages Zella sent can be retried.', 'Only messages Zella Voice sent can be retried.'),
    ('public.zella_business_welcome()', 'open Zella and go to Settings.', 'open Zella Voice and go to Settings.'),
    ('public.zella_calendar_mark_error(uuid,text,boolean)', '''Zella lost access to your calendar', '''Zella Voice lost access to your calendar'),
    ('public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)', '''Zella found more than one possible match', '''Zella Voice found more than one possible match'),
    ('public.zella_check_milestones()', '''Zella is on the line for you.', '''Zella Voice is on the line for you.'),
    ('public.zella_config_migration_apply(uuid)', '''Zella brought these setup answers', '''Zella Voice brought these setup answers'),
    ('public.zella_detect_transfer_failures()', 'so Zella is now sending callers', 'so Zella Voice is now sending callers'),
    ('public.zella_finish_calendar_sync(uuid,boolean,text,text)', '''Zella could not copy a booking', '''Zella Voice could not copy a booking'),
    ('public.zella_meta_fail_event(uuid,text,boolean)', 'the Meta connection in Zella.''', 'the Meta connection in Zella Voice.'''),
    ('public.zella_meta_record_check(text,boolean,text[],boolean,text)', '''Zella lost access to your page', '''Zella Voice lost access to your page'),
    ('public.zella_performance_review(uuid,integer)', ' question(s) Zella could not answer', ' question(s) Zella Voice could not answer'),
    ('public.zella_record_callback_attempt(uuid,text,text,text,text)', '''Zella tried '' ||', '''Zella Voice tried '' ||'),
    ('public.zella_remind_integrations()', '''Zella works best when', '''Zella Voice works best when'),
    ('public.zella_report_call_failure(uuid,uuid,text,jsonb,text)', 'Zella has queued callbacks', 'Zella Voice has queued callbacks'),
    ('public.zella_website_record_discovery(uuid,text,text[],text[],integer,text)', 'Choose which ones Zella may read.', 'Choose which ones Zella Voice may read.'),
    ('public.zella_website_record_page(uuid,integer,text,text,text,text,text[],jsonb,text)', 'Choose which ones Zella may read.', 'Choose which ones Zella Voice may read.'),
    ('public.zella_website_record_page(uuid,integer,text,text,text,text,text[],jsonb,text)', '''Zella found answers on your website''', '''Zella Voice found answers on your website''');

  -- check everything first, so a problem changes nothing
  for f in select distinct sig from brand_versions loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    continue when exists (select 1 from brand_versions where sig = f.sig and done = h);
    if not exists (select 1 from brand_versions where sig = f.sig and base = h) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', f.sig, h;
    end if;
    if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_brand_name_full' and a.signature = f.sig and a.definition_md5 <> h) then
      raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', f.sig;
    end if;
  end loop;

  for f in select distinct sig from brand_versions order by sig loop
    d := pg_get_functiondef(f.sig::regprocedure); h := md5(d);
    continue when exists (select 1 from brand_versions where sig = f.sig and done = h);   -- already this file's, or nothing to change
    select done into v_done from brand_versions where sig = f.sig and base = h;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_brand_name_full', f.sig, d, h) on conflict (migration, signature) do nothing;
    for x in select old, new from brand_phrases where sig = f.sig loop
      n := (length(d) - length(replace(d, x.old, ''))) / length(x.old);
      if n <> 1 then raise exception 'VERSION_MISMATCH: % has the phrase "%" % times, not once', f.sig, x.old, n; end if;
      d := replace(d, x.old, x.new);
    end loop;
    execute d;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> v_done then
      raise exception 'VERSION_MISMATCH: % did not end as recorded (%)', f.sig, md5(pg_get_functiondef(f.sig::regprocedure));
    end if;
  end loop;
end $$;
commit;
