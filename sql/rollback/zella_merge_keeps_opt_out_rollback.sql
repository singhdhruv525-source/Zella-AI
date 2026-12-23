-- Rollback of sql/zella_merge_keeps_opt_out.sql: exact. zella_merge_customers goes back to the definition that file found
-- (from zella_function_archive), and so do zella_record_consent, zella_handle_inbound_sms_keyword, zella_set_contact_preferences,
-- zella_receive_inbound_email and the customer-structure lock's writers (zella_record_email_event, zella_move_open_work,
-- zella_offboard_member, zella_recover_orphaned_work, zella_rebalance_assignments, zella_queue_lead_reactivation,
-- zella_erase_customer, zella_resolve_duplicate) and zella_unsubscribe_email; the consent write
-- guard, the flag carry and the customer key (zella_customer_merge_keys) triggers, their functions,
-- zella_customer_lock_final, zella_customer_resolve_merged and zella_customer_merged_away are dropped. Customers' merged_into
-- and merged_at stay as they are (written by merges; the merge's own write is restored with its function).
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
-- it creates or drops triggers on customers, the voice path: wait at most 2 seconds for any lock, then stop, changing
-- nothing (AI-12, REL-1); retry at a quiet moment
set local lock_timeout = '2s';
do $$
declare
  s constant text := 'public.zella_merge_customers(uuid,uuid,uuid)';
  v_from constant text := '08ab5747bb24046eb2e7af03bd623a72';
  v_to constant text := '9b47e868a406369c17e50877fb7e96aa';
  cur text; a record; v_extra_applied boolean; v_extra_absent boolean; r jsonb; ra record;
  -- the functions this file edits besides the merge (the three writers that reach the kept customer, and the
  -- customer-structure lock's writers): from (production's, or another built file's) and to (this file's)
  w constant jsonb := '[
    {"sig": "public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)", "pairs": [["4044d26f09c28639deeffa61a4449beb", "bbf0cc40d0cd1b06da0370bc31c3a38c"]]},
    {"sig": "public.zella_handle_inbound_sms_keyword(uuid,text,text)", "pairs": [["5cf991db95930c55abe90e5e864412a0", "3d493d075005bf5d5586d9b53a85f385"], ["8edd6d1e4963e5c3e1bbb7474b543e00", "c74d488c6228a44c39bf593851810f3f"]]},
    {"sig": "public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)", "pairs": [["9f241bc9f8f1e3ed6c89479e1e701e56", "25a6580c1364d3b84a484e1f6490b464"]]},
    {"sig": "public.zella_receive_inbound_email(text,jsonb)", "pairs": [["0cd356b322b3e8e9b4aa9c84812a0408", "eb78a8f901260e8d07fdbae7c521cd53"], ["d9ab498e48124d06b0f899c1959e1459", "52f17b291be631c0913bbc0822df6678"], ["1f3faa7e6a9fe868b8fd87c4cf22c880", "d4c8f07061f09f3737d77b1ccee9c6bd"], ["6a50df0218c690b415494d843fbacdcc", "505906fa318aae24495f2aecf0b0ad89"]]},
    {"sig": "public.zella_record_email_event(text,jsonb,text)", "pairs": [["4b8ce14641635b9b92e39863625eecb1", "abed357581539357eb13af1049829673"]]},
    {"sig": "public.zella_move_open_work(uuid,uuid,uuid)", "pairs": [["6ff540dd9e9e0154de84011d0036ac83", "33218b31fba451ff7befada5e176408a"]]},
    {"sig": "public.zella_offboard_member(uuid,uuid,uuid)", "pairs": [["65c78ec745b471a153ce7d00e2dba5f4", "921a37106d55c769148c59a595ff0158"]]},
    {"sig": "public.zella_recover_orphaned_work()", "pairs": [["171c8479138ae45bfa9b562722cf7635", "8f0d13628ee63e3c3f219a87ec5abd4e"]]},
    {"sig": "public.zella_rebalance_assignments()", "pairs": [["8e51bd0ca8d789bea6342eb92976d42f", "c62827cde695095e451b0daa94493db7"]]},
    {"sig": "public.zella_queue_lead_reactivation(integer)", "pairs": [["59e6ca6fcdb86322a33fc5105e25f602", "74fb1f61a03f2967fb724b5ee9c6e0c0"], ["055ed70e25443b1030e3546885cbbaef", "cee83c4c1587b4f3e1908af558bd3cc4"]]},
    {"sig": "public.zella_erase_customer(uuid,uuid)", "pairs": [["25fc9e8fe9a4ccd6db286d193dc1769d", "33307a72d828181ed858df33f67d4eda"], ["972a3f6cad165091985dcca399d6e217", "12710692940f06df240ac99b6936c802"], ["10a0c8c72a742121f30d39cdeede5c35", "200f4bc1b16c31dba0101a8eda00f6b0"], ["20720c3001195bfe73048d05f74b2252", "c2be72511db3b9c95bf54ed740901001"], ["2970037ddd43de9697b76db73e8f5d44", "518480900aeb90306250cd9e569e0ce4"], ["358e371d1c5114fc5d0817ef43749387", "0b9e9563bea1f0a1574d1d02d7e4e99b"], ["389b0421fde19766c8f8223e27aeec5b", "a40055607891d7dce7a87492750c6b5a"], ["3d9807c5e2bfdf797159b1d2a67ec0e9", "271472cb3465421de676935fdd28f4a3"], ["580c04d202388b9e9f4e1b01f8e0730c", "bcdbfecaa2d47d0e899a3b8f6335cdfa"], ["5bdfe8bea4e0ab27d041e022aa145540", "7501e3d5861aa4c5647ea28cea529a53"], ["6448460379d947aa784efe481b965caa", "173b9f8328dd2509098020c691c4ba22"], ["7c5d2561f8db45f9f7adcee5d1d054c6", "fb7de46c7ed73a07610c2e9e587aa6e5"], ["ba909e6c5fb325f92c7e943739f322c8", "5ab2f1cfab1bd5cdb6390a4a38bf8866"], ["cb3dea72734a983fefb44551d09f95fe", "2b9208caea05cf2ea99f9141dc5975ff"]]},
    {"sig": "public.zella_unsubscribe_email(text)", "pairs": [["5a0f48f280928d329ca5434419f06c5d", "09857a69481d9a23da4d95555bca5267"]]},
    {"sig": "public.zella_resolve_duplicate(uuid,text)", "pairs": [["4fb68a46448421454f1c1b4482f3b4e1", "0dc56e097deffebb561e70a6fecaaa04"], ["da85e9e8c0192121b255377403b98609", "28b330c6463828d23e237c28ce739145"]]}]';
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
    -- zella_unsubscribe_email after the documented order (this rollback, then the tie file's): production's version
    -- (90e42430) with no archive row of this file or of sql/zella_consent_tie_opt_out.sql is original too, so a second
    -- run changes nothing (DB-2, NN-10; backend review on #728)
    elsif ra.definition is null and r ->> 'sig' = 'public.zella_unsubscribe_email(text)'
          and md5(pg_get_functiondef((r ->> 'sig')::regprocedure)) = '90e424307e1e33acfe9b83c478531325'
          and not exists (select 1 from public.zella_function_archive t where t.migration = 'zella_consent_tie_opt_out' and t.signature = r ->> 'sig') then
      n_w_original := n_w_original + 1;
    elsif ra.definition is not null and md5(ra.definition) = ra.definition_md5
          and exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = ra.definition_md5
                        and p ->> 1 = md5(pg_get_functiondef((r ->> 'sig')::regprocedure))) then
      n_w_applied := n_w_applied + 1;
      v_found := v_found || jsonb_build_object(r ->> 'sig', ra.definition_md5);
    end if;
  end loop;
  v_extra_applied := n_w_applied = jsonb_array_length(w)
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)')), '')) = 'a07d55009ead53e616f250035b325167'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_lock_final(uuid,uuid)')), '')) = '7290d8abec6de367aceed1b3822c957d'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_consent_customer_guard()')), '')) = '30babf8b810c8bf6a20b1f6e2860ff19'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_merged_flag_carry()')), '')) = '71c7b7c715f08e84f3e4ca1097b9084b'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_merged_away(uuid,uuid)')), '')) = 'cd2e1ae360c894ea05cfb028b933e76a'
    and md5(coalesce(pg_get_functiondef(to_regprocedure('public.zella_customer_merge_keys()')), '')) = '14e317219e817d8ae3d39c98ce0c287d'
    and exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname = 'zella_customer_merge_keys' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_customer_merge_keys BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION zella_customer_merge_keys()')
    and exists (select 1 from pg_trigger where tgrelid = 'public.contact_consents'::regclass and tgname = 'zella_consent_customer_guard' and tgenabled = 'O'
                  and pg_get_triggerdef(oid) = 'CREATE TRIGGER zella_consent_customer_guard BEFORE INSERT OR UPDATE OF customer_id ON public.contact_consents FOR EACH ROW EXECUTE FUNCTION zella_consent_customer_guard()')
    -- the flag carry's five triggers, exactly, and no other under that name
    and (select count(*) from pg_trigger where tgrelid = 'public.customers'::regclass and tgname like 'zella\_merged\_flag\_carry%') = 5
    and (select count(*) from pg_trigger where tgrelid = 'public.customers'::regclass and tgname like 'zella\_merged\_flag\_carry%' and tgenabled = 'O'
           and pg_get_triggerdef(oid) = any (array[
                    'CREATE TRIGGER zella_merged_flag_carry AFTER UPDATE ON public.customers FOR EACH ROW WHEN (((old.do_not_contact IS DISTINCT FROM new.do_not_contact) OR (old.do_not_sms IS DISTINCT FROM new.do_not_sms) OR (old.do_not_call IS DISTINCT FROM new.do_not_call) OR (old.do_not_email IS DISTINCT FROM new.do_not_email))) EXECUTE FUNCTION zella_merged_flag_carry(''changed'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_call AFTER UPDATE OF do_not_call ON public.customers FOR EACH ROW WHEN ((old.do_not_call AND new.do_not_call)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_call'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_contact AFTER UPDATE OF do_not_contact ON public.customers FOR EACH ROW WHEN ((old.do_not_contact AND new.do_not_contact)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_contact'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_email AFTER UPDATE OF do_not_email ON public.customers FOR EACH ROW WHEN ((old.do_not_email AND new.do_not_email)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_email'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_sms AFTER UPDATE OF do_not_sms ON public.customers FOR EACH ROW WHEN ((old.do_not_sms AND new.do_not_sms)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_sms'')'])) = 5;
  v_extra_absent := n_w_original = jsonb_array_length(w) and to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)') is null
    and to_regprocedure('public.zella_customer_lock_final(uuid,uuid)') is null
    and to_regprocedure('public.zella_consent_customer_guard()') is null and to_regprocedure('public.zella_merged_flag_carry()') is null
    and to_regprocedure('public.zella_customer_merged_away(uuid,uuid)') is null and to_regprocedure('public.zella_customer_merge_keys()') is null
    and not exists (select 1 from pg_trigger where (tgname in ('zella_consent_customer_guard', 'zella_customer_merge_keys') or tgname like 'zella\_merged\_flag\_carry%')
                      and tgrelid in ('public.contact_consents'::regclass, 'public.customers'::regclass));
  if cur = v_from and a.definition is null and v_extra_absent then return; end if;   -- already rolled back
  if not (cur = v_to and a.definition is not null and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from and v_extra_applied) then
    raise exception 'ROLLBACK_DRIFT: % or its archived original, or the consent guard, the lock helper, the flag carry or the customer key trigger, is not what zella_merge_keeps_opt_out.sql made or found. Nothing was changed.', s;
  end if;
  drop trigger zella_consent_customer_guard on public.contact_consents;
  drop trigger zella_merged_flag_carry on public.customers;
  drop trigger zella_merged_flag_carry_do_not_contact on public.customers;
  drop trigger zella_merged_flag_carry_do_not_sms on public.customers;
  drop trigger zella_merged_flag_carry_do_not_call on public.customers;
  drop trigger zella_merged_flag_carry_do_not_email on public.customers;
  drop trigger zella_customer_merge_keys on public.customers;
  drop function public.zella_customer_merge_keys();
  drop function public.zella_consent_customer_guard();
  drop function public.zella_merged_flag_carry();
  for r in select * from jsonb_array_elements(w) loop
    execute (select definition from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out' and signature = r ->> 'sig');
  end loop;
  drop function public.zella_customer_lock_final(uuid, uuid);
  drop function public.zella_customer_resolve_merged(uuid, uuid);
  drop function public.zella_customer_merged_away(uuid, uuid);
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
