-- Rollback of sql/zella_merge_keeps_opt_out.sql: exact. zella_merge_customers goes back to the definition that file found
-- (from zella_function_archive); the consent write guard and the flag carry triggers and their functions are dropped.
-- Opt-out rows a merge carried or redirected meanwhile stay: they are the business's consent records.
-- After it, a merge can again leave an opted-out customer contactable (the gap that file closed).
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
  v_to constant text := '999a576b84eae4f5f20cc8415cb98d16';
  cur text; a record; v_extra_applied boolean; v_extra_absent boolean;
begin
  if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing. Nothing was changed.', s; end if;
  cur := md5(pg_get_functiondef(s::regprocedure));
  select * into a from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = s;
  -- the consent write guard and the flag carry (this file's): exactly this file's, or not there at all
  v_extra_applied := md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_consent_customer_guard()')), '')) = '365cd81655d8fd2bad21ad9ad145522d'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_merged_flag_carry()')), '')) = 'c91d6f5123b4f5805a8d9831396097e2'
    and exists (select 1 from pg_trigger where tgrelid = 'public.contact_consents'::regclass and tgname = 'zella_consent_customer_guard' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_consent_customer_guard BEFORE INSERT OR UPDATE OF customer_id ON public.contact_consents FOR EACH ROW EXECUTE FUNCTION zella_consent_customer_guard()')
    and exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname = 'zella_merged_flag_carry' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_merged_flag_carry AFTER UPDATE OF do_not_contact, do_not_sms, do_not_call, do_not_email ON public.customers FOR EACH ROW EXECUTE FUNCTION zella_merged_flag_carry()');
  v_extra_absent := to_regprocedure('public.zella_consent_customer_guard()') is null and to_regprocedure('public.zella_merged_flag_carry()') is null
    and not exists (select 1 from pg_trigger where tgname in ('zella_consent_customer_guard', 'zella_merged_flag_carry')
                      and tgrelid in ('public.contact_consents'::regclass, 'public.customers'::regclass));
  if cur = v_from and a.definition is null and v_extra_absent then return; end if;   -- already rolled back
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from and v_extra_applied) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original, or the consent guard or flag carry, is not what zella_merge_keeps_opt_out.sql made or found. Nothing was changed.', s;
  end if;
  drop trigger zella_consent_customer_guard on public.contact_consents;
  drop trigger zella_merged_flag_carry on public.customers;
  drop function public.zella_consent_customer_guard();
  drop function public.zella_merged_flag_carry();
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out';
  if md5(pg_get_functiondef(s::regprocedure)) <> v_from then raise exception 'ROLLBACK_DRIFT: % was not restored to the version the file found', s; end if;
end $$;
commit;
