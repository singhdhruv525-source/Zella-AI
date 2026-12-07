-- Rollback of sql/zella_merge_keeps_opt_out.sql: exact. zella_merge_customers goes back to the definition that file found
-- (from zella_function_archive), and so do zella_record_consent, zella_set_contact_preferences and
-- zella_receive_inbound_email; the consent write
-- guard and the flag carry triggers, their functions, zella_customer_lock_final and zella_customer_resolve_merged are
-- dropped.
-- Opt-out rows a merge carried or redirected meanwhile stay: they are the business's consent records.
-- After it, a merge can again leave an opted-out customer contactable (the gap that file closed), and merges in one
-- business can overlap again (that file's per-business merge lock goes with the edit).
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless the function and its archived original are exactly that file's
-- (applied) or the function is exactly what it found with no archive row (already rolled back). Checks the result.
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
  s constant text := 'public.zella_merge_customers(uuid,uuid,uuid)';
  v_from constant text := '08ab5747bb24046eb2e7af03bd623a72';
  v_to constant text := '8ae898332920a7c2bad51997daabbd70';
  cur text; a record; v_extra_applied boolean; v_extra_absent boolean; r jsonb; ra record;
  -- the three writers this file edits so a merged-away id reaches the kept customer: from (production's) and to (this file's)
  w constant jsonb := '[
    {"sig": "public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)", "pairs": [["4044d26f09c28639deeffa61a4449beb", "ee24be23d3c8283965d95b85d43d6fb7"]]},
    {"sig": "public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)", "pairs": [["9f241bc9f8f1e3ed6c89479e1e701e56", "332357c1782f9ca72de984891b04a4b0"]]},
    {"sig": "public.zella_receive_inbound_email(text,jsonb)", "pairs": [["1f3faa7e6a9fe868b8fd87c4cf22c880", "932cfbf936e7b423c334ecd16f5efd34"], ["6a50df0218c690b415494d843fbacdcc", "3ecb45212ec9bb6f6f82882cd7a6c18a"]]}]';
  n_w_applied integer := 0; n_w_original integer := 0; v_found jsonb := '{}';
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
  cur := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = s;
  -- the consent write guard and the flag carry (this file's): exactly this file's, or not there at all
  for r in select * from jsonb_array_elements(w) loop
    if to_regprocedure(r ->> 'sig') is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', r ->> 'sig'; end if;
    select * into ra from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = r ->> 'sig';
    -- each pair: a version the file accepted, and what it made of it
    if ra.definition is null and exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = md5(pg_get_functiondef((r ->> 'sig')::regprocedure))) then
      n_w_original := n_w_original + 1;
    elsif ra.definition is not null and md5(ra.definition) = ra.definition_md5
          and exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = ra.definition_md5
                        and p ->> 1 = md5(pg_get_functiondef((r ->> 'sig')::regprocedure))) then
      n_w_applied := n_w_applied + 1;
      v_found := v_found || jsonb_build_object(r ->> 'sig', ra.definition_md5);
    end if;
  end loop;
  v_extra_applied := n_w_applied = jsonb_array_length(w)
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)')), '')) = '28a7d3336270539af0bf2b08262b1ad2'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_lock_final(uuid,uuid)')), '')) = '731114ac61433dd47bda4accb6449937'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_consent_customer_guard()')), '')) = '0fc2601ceb17dadd841fcb211b0e2016'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_merged_flag_carry()')), '')) = 'c63806d13c9022b6053cfadfb946b434'
    and exists (select 1 from pg_trigger where tgrelid = 'public.contact_consents'::regclass and tgname = 'zella_consent_customer_guard' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_consent_customer_guard BEFORE INSERT OR UPDATE OF customer_id ON public.contact_consents FOR EACH ROW EXECUTE FUNCTION zella_consent_customer_guard()')
    and exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname = 'zella_merged_flag_carry' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_merged_flag_carry AFTER UPDATE OF do_not_contact, do_not_sms, do_not_call, do_not_email ON public.customers FOR EACH ROW EXECUTE FUNCTION zella_merged_flag_carry()');
  v_extra_absent := n_w_original = jsonb_array_length(w) and to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)') is null
    and to_regprocedure('public.zella_customer_lock_final(uuid,uuid)') is null
    and to_regprocedure('public.zella_consent_customer_guard()') is null and to_regprocedure('public.zella_merged_flag_carry()') is null
    and not exists (select 1 from pg_trigger where tgname in ('zella_consent_customer_guard', 'zella_merged_flag_carry')
                      and tgrelid in ('public.contact_consents'::regclass, 'public.customers'::regclass));
  if cur = v_from and a.definition is null and v_extra_absent then return; end if;   -- already rolled back
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from and v_extra_applied) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original, or the consent guard, the lock helper or flag carry, is not what zella_merge_keeps_opt_out.sql made or found. Nothing was changed.', s;
  end if;
  drop trigger zella_consent_customer_guard on public.contact_consents;
  drop trigger zella_merged_flag_carry on public.customers;
  drop function public.zella_consent_customer_guard();
  drop function public.zella_merged_flag_carry();
  for r in select * from jsonb_array_elements(w) loop
    execute (select definition from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = r ->> 'sig');
  end loop;
  drop function public.zella_customer_lock_final(uuid, uuid);
  drop function public.zella_customer_resolve_merged(uuid, uuid);
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out';
  if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', s; end if;
  for r in select * from jsonb_array_elements(w) loop
    if md5(pg_get_functiondef((r ->> 'sig')::regprocedure)) <> v_found ->> (r ->> 'sig') then
      raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', r ->> 'sig';
    end if;
  end loop;
end $$;
commit;
