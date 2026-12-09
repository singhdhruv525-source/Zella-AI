-- Rollback of sql/zella_callback_customer.sql: exact. zella_create_callback and zella_ai_voice go back to the definitions that file found (from zella_function_archive), the old index callbacks_one_live_idx comes
-- back, callbacks_one_live_customer_idx goes, the combine trigger zella_callback_combine, its function and zella_callback_key_lock go, and the column callbacks.contact_unverified is dropped (it only said which
-- unknown callers' callbacks never merge). No other callback data changes.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless every object it restores, recreates or drops is exactly that file's
-- version (applied) or exactly what it found (already rolled back): the two functions and their archived originals,
-- the new and the old index (exact definitions), the column, the combine trigger (definition, enabled) and its
-- function, and the key-lock function (definition and grants). A missing object, a drifted one or a mix of the two
-- states is drift. After restoring it checks the result is exactly what the file found. Refuses (CALLBACKS_SPLIT) while two live callbacks share a business, number and reason (two customers
-- on one number, or an unknown caller's said number): the old index can't hold them, and a rollback never changes
-- customer data; a person closes or merges one first. After it, a second customer's request on a number is merged into
-- the first again, the receptionist links callbacks from a number the caller says, and a customer merge skips colliding
-- callbacks again (the gaps that file closed).
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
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
  old_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason) WHERE ((contact_number IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  new_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_customer_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason, customer_id, (
CASE
    WHEN contact_unverified THEN id
    ELSE NULL::uuid
END)) NULLS NOT DISTINCT WHERE ((contact_number IS NOT NULL) AND (zella_digits(contact_number) IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  trg constant text := 'CREATE TRIGGER zella_callback_combine BEFORE UPDATE OF customer_id ON public.callbacks FOR EACH ROW EXECUTE FUNCTION zella_callback_combine_trg()';
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)',
      jsonb_build_array('f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403'),
      jsonb_build_array('da0bf254779526bd621399be81e823ed', '3a3e563f928e427288c628068d48d32d', '9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69')),
    jsonb_build_array('public.zella_ai_voice(text,uuid,text,jsonb)',
      jsonb_build_array('fa8c14221eccf54a589ad2b1e43dce8f', '6a0e0618bb735d5b4645b212e7261f1f', 'b91f68de5f1669bb2678902c9db448a3'),
      jsonb_build_array('cf2dacc9d7958f11191ad1307821428c', '45d405b31af1e3115ab2bbabd7ca8296', '84dc18a8196ec588cd2b9141eda69f60')));
  f jsonb; sig text; froms text[]; tos text[]; cur text; a record; st text[] := '{}'; v_new_idx text; v_old_idx text;
begin
  if to_regclass('public.zella_callback_unverified_backfill') is not null then
    raise exception 'ROLLBACK_BLOCKED: roll back sql/zella_callback_customer_backfill.sql first (sql/rollback/zella_callback_customer_backfill_rollback.sql). Nothing was changed.';
  end if;
  -- every object this rollback restores, recreates or drops must be either that file's version ('applied') or
  -- production's ('original'); all applied: roll back; all original: already rolled back, nothing to do; anything
  -- else (drifted, missing, or a mix): ROLLBACK_DRIFT and nothing changes (CodeAnt P2 on #725)
  for f in select * from jsonb_array_elements(fns) loop
    sig := f ->> 0;
    froms := array(select jsonb_array_elements_text(f -> 1)); tos := array(select jsonb_array_elements_text(f -> 2));
    if to_regprocedure(sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', sig; end if;
    cur := md5(pg_get_functiondef(sig::regprocedure));
    select * into a from public.zella_function_archive where migration = 'zella_callback_customer' and signature = sig;
    if cur = any (tos) and a.definition is not null and md5(a.definition) = a.definition_md5
       and a.definition_md5 = froms[array_position(tos, cur)] then
      st := st || ('applied:' || sig);
    elsif cur = any (froms) and a.definition is null then
      st := st || ('original:' || sig);
    else
      raise exception 'ROLLBACK_DRIFT: % or its archived original is not a version zella_callback_customer.sql made or found. Nothing was changed.', sig;
    end if;
  end loop;
  v_new_idx := pg_get_indexdef(to_regclass('public.callbacks_one_live_customer_idx'));
  v_old_idx := pg_get_indexdef(to_regclass('public.callbacks_one_live_idx'));
  st := st || case when v_new_idx = new_idx then 'applied:new_index' when v_new_idx is null then 'original:new_index' else 'drift:new_index' end
           || case when v_old_idx is null then 'applied:old_index' when v_old_idx = old_idx then 'original:old_index' else 'drift:old_index' end
           || case when not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'contact_unverified') then 'original:column'
                   when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'contact_unverified'
                                  and data_type = 'boolean' and is_nullable = 'NO' and column_default = 'false') then 'applied:column'
                   else 'drift:column' end
           || case when to_regprocedure('public.zella_callback_combine_trg()') is null then 'original:combine_function'
                   when md5(pg_get_functiondef(to_regprocedure('public.zella_callback_combine_trg()'))) = '1bcfad54dc53e965a68a734c121f4526'
                    and (select coalesce(string_agg(pg_get_userbyid(x.grantee) || ':' || x.privilege_type, ','), '')
                           from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                          where p.oid = to_regprocedure('public.zella_callback_combine_trg()') and x.grantee <> p.proowner) = '' then 'applied:combine_function'
                   else 'drift:combine_function' end
           || case when not exists (select 1 from pg_trigger where tgrelid = 'public.callbacks'::regclass and tgname = 'zella_callback_combine') then 'original:combine_trigger'
                   when (select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.callbacks'::regclass and tgname = 'zella_callback_combine') = trg
                    and (select tgenabled from pg_trigger where tgrelid = 'public.callbacks'::regclass and tgname = 'zella_callback_combine') = 'O' then 'applied:combine_trigger'
                   else 'drift:combine_trigger' end
           || case when to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)') is null then 'original:key_lock'
                   when md5(pg_get_functiondef(to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)'))) = '502e805307a2948682eb21b4b9366f4e'
                    and (select coalesce(string_agg(pg_get_userbyid(x.grantee) || ':' || x.privilege_type, ',' order by 1), '')
                           from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
                          where p.oid = to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)') and x.grantee <> p.proowner) = 'service_role:EXECUTE' then 'applied:key_lock'
                   else 'drift:key_lock' end;
  if exists (select 1 from unnest(st) o where o like 'drift:%')
     or (exists (select 1 from unnest(st) o where o like 'applied:%') and exists (select 1 from unnest(st) o where o like 'original:%')) then
    raise exception 'ROLLBACK_DRIFT: the schema is neither what zella_callback_customer.sql made nor what it found (%). Nothing was changed.', array_to_string(st, ', ');
  end if;
  if not exists (select 1 from unnest(st) o where o like 'applied:%') then return; end if;   -- already rolled back
  if exists (
       select 1 from public.callbacks where contact_number is not null and public.zella_digits(contact_number) is not null
          and status not in ('completed', 'cancelled', 'needs_review')   -- no digits: never in either index (CodeAnt on #725)
        group by business_id, public.zella_digits(contact_number), reason having count(*) > 1) then
    raise exception 'CALLBACKS_SPLIT: two live callbacks share a business, number and reason (two customers on one number, or an unknown caller''s said number); close or merge one first. Nothing was changed.';
  end if;
  for f in select * from jsonb_array_elements(fns) loop
    select * into a from public.zella_function_archive where migration = 'zella_callback_customer' and signature = f ->> 0;
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_callback_customer';
  execute 'drop trigger zella_callback_combine on public.callbacks';
  execute 'drop function public.zella_callback_combine_trg()';
  execute 'drop function public.zella_callback_key_lock(uuid, text, text, uuid)';
  execute $i$create unique index callbacks_one_live_idx on public.callbacks (business_id, (public.zella_digits(contact_number)), reason)
             where contact_number is not null and status not in ('completed', 'cancelled', 'needs_review')$i$;
  execute 'drop index public.callbacks_one_live_customer_idx';
  execute 'alter table public.callbacks drop column contact_unverified';
  -- the result must be exactly what the file found; anything else undoes this whole rollback
  for f in select * from jsonb_array_elements(fns) loop
    if not md5(pg_get_functiondef((f ->> 0)::regprocedure)) = any (array(select jsonb_array_elements_text(f -> 1))) then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', f ->> 0;
    end if;
  end loop;
  if pg_get_indexdef(to_regclass('public.callbacks_one_live_idx')) is distinct from old_idx or to_regclass('public.callbacks_one_live_customer_idx') is not null
     or exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'contact_unverified')
     or to_regprocedure('public.zella_callback_combine_trg()') is not null or to_regprocedure('public.zella_callback_key_lock(uuid,text,text,uuid)') is not null then
    raise exception 'ROLLBACK_DRIFT: the result is not the structure the file found';
  end if;
end $$;
commit;
