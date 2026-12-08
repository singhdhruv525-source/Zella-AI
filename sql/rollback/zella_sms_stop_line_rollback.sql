-- Rollback of sql/zella_sms_stop_line.sql: exact. zella_save_template, zella_admin_template_save,
-- zella_admin_template_create, zella_inbox_reply, zella_resolve_template, zella_preview_template, zella_log_outbound_sms and zella_prepare_sms go back to the definitions that file found
-- (from zella_function_archive); zella_template_unfilled, zella_sms_finish, zella_sms_log_body, zella_sms_stop_line_at, zella_sms_add_stop_line, zella_sms_stop_last, zella_sms_stop_line_key, zella_sms_stop_line_release_trg (and its trigger on sms_messages), zella_sms_code_before_stop, zella_sms_has_stop_line, zella_sms_stop_line, zella_sms_fit and the table zella_sms_stop_line_days
-- (only the days a reply carried the line) are dropped, and the table's row in payment_stop_tables is removed only
-- when that file made it, and the list itself only when that file made it and it is empty with #676's guard not there
-- (each made one has its "created" record in zella_function_archive; a list or row that was there before is kept,
-- CodeAnt P2 on #727, DB-4, NN-10). Templates saved meanwhile stay.
-- The unique key sms_messages (business_id, id) is dropped only when that file added it (its "created" record in
-- zella_function_archive, also when it took over an index the owner built first); one that was there before is kept.
-- The shared keyed hash zella_contact_key (sql/zella_contact_key.sql, owner D-249) is kept: that file made it, not this
-- one, and #726 may use it too; sql/rollback/zella_contact_key_rollback.sql drops it after this rollback.
-- After it, texts are sent as stored, without the line added (the gap that file closed), and the admin template
-- functions refuse a marketing text with no word containing "stop" again (production's check, which D-250 removed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every object it restores or drops is exactly that file's version
-- (applied) or exactly what it found (already rolled back): the eight functions and their archived originals, the twelve
-- new functions (definition, no grant beyond their owner), the table (columns with their defaults, constraints,
-- indexes, owner, row security on and not forced, no policy, no grant, no trigger, its comment) and its payment stop row. A missing, drifted or mixed state is drift. After restoring it checks the
-- result. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '5s';   -- busy sms_messages: fail and run again, never queue behind it (as the file)

do $$
declare
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_save_template(uuid,text,text,text,text,text)', jsonb_build_array('b837a4c4bc85e55aeb32c5bb5430fb40'), jsonb_build_array('0f9054e997da68c47588b8a8f90863e2')),
    jsonb_build_array('public.zella_admin_template_save(uuid,text,text,text)', jsonb_build_array('f450f6f47333d8198151ae5c5d33523c'), jsonb_build_array('7e6bfc9a7fb6fec7fb1c14ea23b2db80')),
    jsonb_build_array('public.zella_admin_template_create(text,text,uuid,text,text,text,text)', jsonb_build_array('f28fd02113f908cd6f5fee54f274ca19'), jsonb_build_array('4b0fa53fa6abe9521dfcb839884b272b')),
    jsonb_build_array('public.zella_inbox_reply(uuid,text,text)', jsonb_build_array('8b59e8f3657afdc7097cffd4a2bd5932'), jsonb_build_array('de7d6a964ff070b3dc35a71447a165ca')),
    jsonb_build_array('public.zella_resolve_template(uuid,text,text,text)', jsonb_build_array('952a14d561fc8abcb068140a24730370'), jsonb_build_array('0f6401234a05f724230482b58ac6b51f')),
    -- prepare: production's, sql/zella_live_switches.sql's, sql/zella_contact_window.sql's or sql/zella_texting_sender.sql's,
    -- each with this file's edits
    jsonb_build_array('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)',
      jsonb_build_array('8d7704f5f3400e7242fe00caede48b90', 'd4d29b8c4ae326b01873024e20180de1', 'b2189a1192db5b1148e99993408e9c6f', '9e02db2e835824ad6748e66d8293de95'),
      jsonb_build_array('a5e0c67e3eb9bcaa1ad88f13380860f0', '4724dbb5adca331d7074fdfdd2b59f17', '57a87a76d551898afe5d6c8c6ade47e0', 'b99cfa39e0e6d52c9ce7103d8734fb15')),
    jsonb_build_array('public.zella_preview_template(uuid,text,text,jsonb)', jsonb_build_array('3f806488101f268a29e34ed2315bf398'), jsonb_build_array('58bf889ab3f5cbfbaf259080ca1539d1')),
    -- the log: production's, sql/zella_texting_sender.sql's or sql/zella_texting_range_guard.sql's, each with this file's one edit
    jsonb_build_array('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)',
      jsonb_build_array('cd8574c3645cfd3137b0641806a3ae2c', 'd4822732a8572cb7b921278f3398c90f', '38ed4d6c3e7392c555172d4cfcc7f5e0'),
      jsonb_build_array('e33b6272cc3ec06e59685e3ac84c7ae6', 'e0da1b39d78d6334df92c52c1cdb7467', 'd44ad95c09b3895f34601b5c265dae78')));
  news constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_template_unfilled(text)', '061600192c3ae4ec7b1acb21457f6b93'),
    jsonb_build_array('public.zella_sms_finish(text,boolean)', '3b4a12af20c6181d5fdbcff511d0d4de'),
    jsonb_build_array('public.zella_sms_log_body(text)', 'ad22144667a95c5388883ec4084af2fd'),
    jsonb_build_array('public.zella_sms_stop_line_key(uuid,text)', '2250885d191adc68daeb784d0546e75a'),
    jsonb_build_array('public.zella_sms_stop_line_release_trg()', 'dae6f18068adfba72e3f6de2693fe250'),
    jsonb_build_array('public.zella_sms_stop_line_at(text,text)', '70b45e143b2fcec537693fb2092542e5'),
    jsonb_build_array('public.zella_sms_add_stop_line(text,text)', '87c62bc8b15e85df639ba4917bb958ab'),
    jsonb_build_array('public.zella_sms_stop_last(text)', 'f7d03b1cb04747d7439acc18dfe39558'),
    jsonb_build_array('public.zella_sms_code_before_stop(text)', 'fee9b5d4e5e4dde9f10391c69a2ccda1'),
    jsonb_build_array('public.zella_sms_has_stop_line(text,text)', '8bbcfe7e53dac3416816c28b773c14e5'),
    jsonb_build_array('public.zella_sms_stop_line(text)', '9c6de7c9ba3f4b088729f0fa3eb4455d'),
    jsonb_build_array('public.zella_sms_fit(text)', '6c377f609802f067968291fc11cd8b1d'));
  f jsonb; cur text; a record; st text[] := '{}'; t regclass := to_regclass('public.zella_sms_stop_line_days'); v_row text := 'original'; v_empty boolean;
  v_made_key boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = 'created: constraint sms_messages_business_id_id_key');
  -- the payment stop list and its row: this file's to remove only when it made them (CodeAnt P2 on #727)
  v_made_list boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = 'created: table payment_stop_tables');
  v_made_row boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = 'created: payment_stop_tables row zella_sms_stop_line_days');
  v_path text := current_setting('search_path');
begin
  for f in select * from jsonb_array_elements(fns) loop
    if to_regprocedure(f ->> 0) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', f ->> 0; end if;
    cur := md5(pg_get_functiondef((f ->> 0)::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = f ->> 0;
    -- applied: this file's edit of the archived original (the same position in the two lists); original: one of the
    -- versions it edits, with nothing archived
    st := st || case when a.definition is not null and md5(a.definition) = a.definition_md5
                          and exists (select 1 from jsonb_array_elements_text(f -> 1) with ordinality fr(v, i)
                                        join jsonb_array_elements_text(f -> 2) with ordinality t2(v, i) using (i)
                                       where fr.v = a.definition_md5 and t2.v = cur) then 'applied:' || (f ->> 0)
                     when a.definition is null and exists (select 1 from jsonb_array_elements_text(f -> 1) fr(v) where fr.v = cur) then 'original:' || (f ->> 0)
                     else 'drift:' || (f ->> 0) end;
  end loop;
  for f in select * from jsonb_array_elements(news) loop
    st := st || case when to_regprocedure(f ->> 0) is null then 'original:' || (f ->> 0)
                     when md5(pg_get_functiondef(to_regprocedure(f ->> 0))) = f ->> 1
                      and (select coalesce(string_agg(pg_get_userbyid(x.grantee) || ':' || x.privilege_type, ','), '')
                             from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                            where p.oid = to_regprocedure(f ->> 0) and x.grantee <> p.proowner) = '' then 'applied:' || (f ->> 0)
                     else 'drift:' || (f ->> 0) end;
  end loop;
  -- the day table exactly as the file made it: columns (types, not null, defaults), constraints, indexes, no trigger, no
  -- policy, owned by the role running this, row security on and not forced, no grant, its comment (CodeAnt P2 on #727)
  perform set_config('search_path', 'public', true);
  st := st || case when t is null then 'original:table'
    when (select md5(string_agg(fp_item, ',' order by fp_item)) from (
  select 'col:' || za.attname || ':' || format_type(za.atttypid, za.atttypmod) || ':' || za.attnotnull || ':' || coalesce(pg_get_expr(zd.adbin, zd.adrelid), '') as fp_item
    from pg_attribute za left join pg_attrdef zd on zd.adrelid = za.attrelid and zd.adnum = za.attnum
   where za.attrelid = to_regclass('public.zella_sms_stop_line_days') and za.attnum > 0 and not za.attisdropped
  union all select 'con:' || zk.conname || ':' || pg_get_constraintdef(zk.oid) from pg_constraint zk where zk.conrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'idx:' || pg_get_indexdef(zi.indexrelid) from pg_index zi where zi.indrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'trg:' || zg.tgname from pg_trigger zg where zg.tgrelid = to_regclass('public.zella_sms_stop_line_days') and not zg.tgisinternal
  union all select 'pol:' || zp.polname from pg_policy zp where zp.polrelid = to_regclass('public.zella_sms_stop_line_days')
  union all select 'sec:' || (zc.relowner = (select zr.oid from pg_roles zr where zr.rolname = current_user))::text || ':' || zc.relrowsecurity || ':' || zc.relforcerowsecurity
                 || ':' || coalesce((select string_agg(pg_get_userbyid(zx.grantee) || '=' || zx.privilege_type, ',' order by pg_get_userbyid(zx.grantee), zx.privilege_type)
                                      from aclexplode(zc.relacl) zx where zx.grantee <> zc.relowner), '')
                 || ':' || coalesce(obj_description(zc.oid, 'pg_class'), '')
    from pg_class zc where zc.oid = to_regclass('public.zella_sms_stop_line_days')) fp_s) = '19a771bdb800ba689ee721876851948e' then 'applied:table' else 'drift:table' end;
  perform set_config('search_path', v_path, true);
  if to_regclass('public.payment_stop_tables') is not null then   -- dynamic: the list may not exist
    execute $q$select case when count(*) = 0 then 'original' when bool_and(not guarded and why = 'written by the server, or a record of another write') then 'applied' else 'drift' end
                 from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'$q$ into v_row;
  end if;
  -- only a row this file made is checked as this file's; one that was there before is kept and not checked here
  if v_made_row then st := st || (v_row || ':payment_stop_row'); end if;
  -- the release trigger on sms_messages, exactly as the file made it (CodeAnt P2 on #727)
  -- the unique key sms_messages (business_id, id) the day table's foreign key uses (TEN-5): only when this file made it
  -- (its "created" record) is it this file's to drop; one that was already there is kept and not checked here
  if v_made_key then
    st := st || case when exists (select 1 from pg_constraint k where k.conrelid = 'public.sms_messages'::regclass
                                    and k.conname = 'sms_messages_business_id_id_key' and pg_get_constraintdef(k.oid) = 'UNIQUE (business_id, id)')
                     then 'applied:sms_messages_key' else 'drift:sms_messages_key' end;
  end if;
  st := st || (select case when count(*) = 0 then 'original:release_trigger'
                           when bool_and(md5(replace(pg_get_triggerdef(g.oid), 'EXECUTE FUNCTION public.', 'EXECUTE FUNCTION ')) = 'ed8829153b1153f06a2b5f12bdce1f65') then 'applied:release_trigger'
                           else 'drift:release_trigger' end
                 from pg_trigger g where g.tgrelid = 'public.sms_messages'::regclass and g.tgname = 'zella_sms_stop_line_release');
  if exists (select 1 from unnest(st) x where x like 'drift:%')
     or (exists (select 1 from unnest(st) x where x like 'applied:%') and exists (select 1 from unnest(st) x where x like 'original:%')) then
    raise exception 'ROLLBACK_DRIFT: the schema is neither what zella_sms_stop_line.sql made nor what it found (%). Nothing was changed.', array_to_string(st, ', ');
  end if;
  if not exists (select 1 from unnest(st) x where x like 'applied:%') then return; end if;   -- already rolled back
  for f in select * from jsonb_array_elements(fns) loop
    select * into a from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = f ->> 0;
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_sms_stop_line';
  execute 'drop table public.zella_sms_stop_line_days';
  if v_made_key then execute 'alter table public.sms_messages drop constraint sms_messages_business_id_id_key'; end if;
  if v_made_row then execute 'delete from public.payment_stop_tables where table_name = ''zella_sms_stop_line_days'''; end if;
  if v_made_list then
    execute 'select not exists (select 1 from public.payment_stop_tables)' into v_empty;
    if to_regprocedure('public.zella_payment_stop_guard()') is null and v_empty then execute 'drop table public.payment_stop_tables'; end if;
  end if;
  execute 'drop function public.zella_sms_has_stop_line(text, text)';
  execute 'drop function public.zella_sms_stop_line(text)';
  execute 'drop function public.zella_sms_fit(text)';
  execute 'drop trigger zella_sms_stop_line_release on public.sms_messages';
  execute 'drop function public.zella_sms_stop_line_release_trg()';
  execute 'drop function public.zella_sms_stop_line_key(uuid, text)';
  execute 'drop function public.zella_sms_finish(text, boolean)';
  execute 'drop function public.zella_template_unfilled(text)';
  execute 'drop function public.zella_sms_log_body(text)';
  execute 'drop function public.zella_sms_code_before_stop(text)';
  execute 'drop function public.zella_sms_stop_last(text)';
  execute 'drop function public.zella_sms_add_stop_line(text, text)';
  execute 'drop function public.zella_sms_stop_line_at(text, text)';
  -- the result must be exactly what the file found; anything else undoes this whole rollback
  for f in select * from jsonb_array_elements(fns) loop
    if not exists (select 1 from jsonb_array_elements_text(f -> 1) fr(v) where fr.v = md5(pg_get_functiondef((f ->> 0)::regprocedure))) then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', f ->> 0;
    end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(news) n where to_regprocedure(n ->> 0) is not null) or to_regclass('public.zella_sms_stop_line_days') is not null then
    raise exception 'ROLLBACK_DRIFT: the result is not the structure the file found';
  end if;
  if v_made_key and to_regclass('public.sms_messages_business_id_id_key') is not null then
    raise exception 'ROLLBACK_DRIFT: the unique key this file added to sms_messages is still there';
  end if;
end $$;
commit;
