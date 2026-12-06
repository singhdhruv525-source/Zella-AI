-- Rollback of sql/zella_sms_stop_line.sql: exact. zella_save_template, zella_admin_template_save,
-- zella_admin_template_create, zella_inbox_reply and zella_resolve_template go back to the definitions that file found
-- (from zella_function_archive); zella_sms_has_stop_line, zella_sms_stop_line and the table zella_sms_stop_line_days
-- (only the days a reply carried the line) are dropped, and the table's row in payment_stop_tables is removed (the
-- list itself only when that file made it: empty, and #676's guard not there). Templates saved meanwhile stay.
-- After it, a text template can be saved without a stop line again, and texts are sent as stored (the gap that file
-- closed).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every object it restores or drops is exactly that file's version
-- (applied) or exactly what it found (already rolled back): the five functions and their archived originals, the two
-- new functions (definition, no grant beyond their owner), the table (columns, constraints, row security, no grants,
-- no triggers) and its payment stop row. A missing, drifted or mixed state is drift. After restoring it checks the
-- result. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_save_template(uuid,text,text,text,text,text)', 'b837a4c4bc85e55aeb32c5bb5430fb40', 'aef865b544e1e6d01b380d26574cebc9'),
    jsonb_build_array('public.zella_admin_template_save(uuid,text,text,text)', 'f450f6f47333d8198151ae5c5d33523c', '4b8771914922984390a78d65d5cef8fb'),
    jsonb_build_array('public.zella_admin_template_create(text,text,uuid,text,text,text,text)', 'f28fd02113f908cd6f5fee54f274ca19', 'acc0febe6783488d8c1c98f7cda8efde'),
    jsonb_build_array('public.zella_inbox_reply(uuid,text,text)', '8b59e8f3657afdc7097cffd4a2bd5932', '69a1fc7f79536b349490ab0a7814c412'),
    jsonb_build_array('public.zella_resolve_template(uuid,text,text,text)', '952a14d561fc8abcb068140a24730370', 'd3120ca02a7305307c5427b1ec278b34'));
  news constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_sms_has_stop_line(text,text)', '2501e2370c1c3d123bc18be9cd1cf682'),
    jsonb_build_array('public.zella_sms_stop_line(text)', '9c6de7c9ba3f4b088729f0fa3eb4455d'));
  f jsonb; cur text; a record; st text[] := '{}'; t regclass := to_regclass('public.zella_sms_stop_line_days'); v_row text := 'original'; v_empty boolean;
begin
  for f in select * from jsonb_array_elements(fns) loop
    if to_regprocedure(f ->> 0) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', f ->> 0; end if;
    cur := md5(pg_get_functiondef((f ->> 0)::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = f ->> 0;
    st := st || case when cur = f ->> 2 and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = f ->> 1 then 'applied:' || (f ->> 0)
                     when cur = f ->> 1 and a.definition is null then 'original:' || (f ->> 0)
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
  st := st || case when t is null then 'original:table'
    when (select string_agg(c.conname || ':' || pg_get_constraintdef(c.oid), ',' order by c.conname) from pg_constraint c where c.conrelid = t)
           = 'zella_sms_stop_line_days_business_fkey:FOREIGN KEY (business_id) REFERENCES businesses(id) ON DELETE CASCADE,zella_sms_stop_line_days_pkey:PRIMARY KEY (business_id, phone_digits, local_day)'
     and (select string_agg(x.attname || ':' || format_type(x.atttypid, x.atttypmod), ',' order by x.attnum) from pg_attribute x
           where x.attrelid = t and x.attnum > 0 and not x.attisdropped) = 'business_id:uuid,phone_digits:text,local_day:date,created_at:timestamp with time zone'
     and (select string_agg(pg_get_indexdef(i.indexrelid), ',') from pg_index i where i.indrelid = t)
           = 'CREATE UNIQUE INDEX zella_sms_stop_line_days_pkey ON public.zella_sms_stop_line_days USING btree (business_id, phone_digits, local_day)'
     and (select c.relrowsecurity and coalesce((select string_agg(x.privilege_type, ',') from aclexplode(c.relacl) x where x.grantee <> c.relowner), '') = '' from pg_class c where c.oid = t)
     and not exists (select 1 from pg_trigger g where g.tgrelid = t and not g.tgisinternal)
    then 'applied:table' else 'drift:table' end;
  if to_regclass('public.payment_stop_tables') is not null then   -- dynamic: the list may not exist
    execute $q$select case when count(*) = 0 then 'original' when bool_and(not guarded and why = 'written by the server, or a record of another write') then 'applied' else 'drift' end
                 from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'$q$ into v_row;
  end if;
  st := st || (v_row || ':payment_stop_row');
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
  execute 'delete from public.payment_stop_tables where table_name = ''zella_sms_stop_line_days''';
  execute 'select not exists (select 1 from public.payment_stop_tables)' into v_empty;
  if to_regprocedure('public.zella_payment_stop_guard()') is null and v_empty then execute 'drop table public.payment_stop_tables'; end if;
  execute 'drop function public.zella_sms_has_stop_line(text, text)';
  execute 'drop function public.zella_sms_stop_line(text)';
  -- the result must be exactly what the file found; anything else undoes this whole rollback
  for f in select * from jsonb_array_elements(fns) loop
    if md5(pg_get_functiondef((f ->> 0)::regprocedure)) <> f ->> 1 then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', f ->> 0; end if;
  end loop;
  if exists (select 1 from jsonb_array_elements(news) n where to_regprocedure(n ->> 0) is not null) or to_regclass('public.zella_sms_stop_line_days') is not null then
    raise exception 'ROLLBACK_DRIFT: the result is not the structure the file found';
  end if;
end $$;
commit;
