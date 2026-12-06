-- Zella Voice: a callback belongs to the right customer, never someone else's (owner-approved fix, 6 Dec 2026; D-128,
-- TEN-4, TEN-5, TEN-11, NN-6, AI-5, SEC-21, ARC-2, ARC-7).
-- WHY:
--   1. zella_create_callback keeps one live callback per business, phone number and reason. A second request on that
--      number was merged into the first whatever its customer: the first callback took the new summary, priority and
--      call, and kept its old customer. Every caller is affected: staff Add callback, missed call, failed transfer,
--      needs a person, new lead, text reschedule, the receptionist.
--   2. A callback with no customer given was linked to whichever customer owns its number. On the receptionist's paths
--      that number can be one the caller only said (args.phone), so anyone who knows a customer's number could put a
--      callback, an urgent "EMERGENCY" one included, on that customer's page (the D-128 hole). The receptionist's
--      emergency path matched the said number itself.
--   3. A customer or appointment given to zella_create_callback was never checked against the business, so a member of
--      one business could link a callback to another business's customer (TEN-5).
-- WHAT (one place, the database: zella_create_callback is the only writer of callbacks):
--   1. Index: callbacks_one_live_idx (business, number digits, reason) becomes callbacks_one_live_customer_idx (business,
--      number digits, reason, customer; an unknown caller counts as one "no customer"). A request merges only into a live
--      callback of the same customer (or, for an unknown caller, the live unlinked one on that number); another
--      customer's request is its own callback. The old index is dropped in the same transaction (the conflict target
--      must name the new one).
--   2. zella_create_callback, two exact text edits:
--      - a given customer, or appointment, must be one of this business's (TENANT_MISMATCH, errcode 23514, otherwise);
--      - with no customer given, a customer is linked from the number only when the number is trusted: on a call, it is
--        that call's verified caller ID; without a call, the business itself entered or verified it (staff, system, a
--        customer's own text reply). A number from the receptionist ('ai', 'phone_assistant') never picks a customer;
--      - the conflict target names the new index.
--   3. zella_ai_voice, emergency: the customer comes from the call's caller ID, never from a number the caller said.
--      What the caller hears is unchanged in every case (AI-5).
--   The message path is #678's (zella_message_customer); this file leaves that block as it finds it.
-- VERSIONS ACCEPTED (DB-3; each is edited by exact text, then checked against the list of results):
--   zella_create_callback: production (f9221c13), sql/zella_contact_window.sql's (d64861c5), sql/zella_tool_policy_shared.sql's
--     on production (0e45263a) and on contact_window (dc595ffe), and #278's sql/zella_one_callback_per_transfer.sql (at
--     c6812efe) on each of those two (601ba496, 320b40c9). #292 (sql/zella_emergency_callback_late_failure.sql) also
--     replaces it; its own guard doesn't accept #278's current head yet, so its versions are added here once it does.
--   zella_ai_voice: production (923639e6), tool_policy_shared's (d1b0fa83), sql/zella_emergency_alert_email.sql's (1e2176ba),
--     and #678's (sql/zella_message_caller_match.sql at ae87f67e) on each of those three (fa8c1422, 6a0e0618, b91f68de);
--     if #678 changes zella_ai_voice again, this list follows it.
--   The old index: if a pre-baseline bootstrap file (sql/zella_run_all.sql, sql/zella_workflows.sql) is ever run again and
--   brings callbacks_one_live_idx back, running this file again drops it (tested); those files are history, never re-run.
--   Anything else: VERSION_MISMATCH, nothing changes. Apply this file after those files (DEPLOY_ORDER); if one of them
--   comes later, its own guard refuses rather than undo this fix.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. The index swap takes a short lock on
--   callbacks (writes wait).
-- WHO CAN DO WHAT AFTER: unchanged. zella_create_callback stays server only; its callers keep their own role checks.
-- VERIFY: tests/callback_customer/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_callback_customer_rollback.sql (exact: both functions back from the archive, the old index
--   back; refuses with CALLBACKS_SPLIT while two live callbacks share a business, number and reason, since the old index
--   can't hold them; a person closes or merges one first).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  cc constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)';
  av constant text := 'public.zella_ai_voice(text,uuid,text,jsonb)';
  cc_from constant text[] := array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403', '601ba49683ccdc4a02ce4d74b2826589', '320b40c91c06d41ecd164f6c3ba1e0fc'];
  cc_to constant text[] := array['896572d849cb2821d0c0c0cdae7c01f0', '52b46c1ca9f65f8aa61b9a793af2769e', 'e1d202717fb4c655955b11b8c0c62323', 'a2f9b4e549fecbd18aac3307967bc374', 'a3a2b3aa16d12ce4931e8882ac359df0', '40677424f04d1fd4dc8e3f5edf52fe85'];
  av_from constant text[] := array['923639e65151324cdeb431e26367fea1', 'd1b0fa83bce646e586692ad4d95a442b', '1e2176ba3a7f0d4f1b6fcadeba49e341',
                                   'fa8c14221eccf54a589ad2b1e43dce8f', '6a0e0618bb735d5b4645b212e7261f1f', 'b91f68de5f1669bb2678902c9db448a3'];
  av_to constant text[] := array['326ed485b5852e34d8ac386afe101f1d', '5916497bbbf86e4e34cc6d7cc23adbc7', '490794f95a853a911fcfc6972e509f68', 'dc8cd0e42bc68870e64612e2c2ff3dec', '4c37393e17587d02d44960a786107af1', 'f99ced7501b50c541b8e9673e680a86f'];
  old_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason) WHERE ((contact_number IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  new_idx constant text := 'CREATE UNIQUE INDEX callbacks_one_live_customer_idx ON public.callbacks USING btree (business_id, zella_digits(contact_number), reason, COALESCE(customer_id, ''00000000-0000-0000-0000-000000000000''::uuid)) WHERE ((contact_number IS NOT NULL) AND (status <> ALL (ARRAY[''completed''::text, ''cancelled''::text, ''needs_review''::text])))';
  d text; v text;
begin
  if to_regprocedure(cc) is null or to_regprocedure(av) is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_match_customer(uuid,text,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := md5(pg_get_functiondef(cc::regprocedure));
  if not (d = any (cc_from) or d = any (cc_to)) then
    raise exception 'VERSION_MISMATCH: zella_create_callback is not a version this file was written for (%)', d;
  end if;
  v := md5(pg_get_functiondef(av::regprocedure));
  if not (v = any (av_from) or v = any (av_to)) then
    raise exception 'VERSION_MISMATCH: zella_ai_voice is not a version this file was written for (%)', v;
  end if;
  -- the index: the old one or this file's, never anything else under either name
  if (to_regclass('public.callbacks_one_live_idx') is not null and pg_get_indexdef(to_regclass('public.callbacks_one_live_idx')) <> old_idx)
     or (to_regclass('public.callbacks_one_live_customer_idx') is not null and pg_get_indexdef(to_regclass('public.callbacks_one_live_customer_idx')) <> new_idx)
     or (to_regclass('public.callbacks_one_live_idx') is null and to_regclass('public.callbacks_one_live_customer_idx') is null) then
    raise exception 'VERSION_MISMATCH: the live callbacks index is not the one this file was written for';
  end if;
  -- an archive row, if any, must be the definition this file found (so the rollback restores exactly)
  if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_callback_customer'
               and (md5(a.definition) <> a.definition_md5 or (a.signature = cc and not a.definition_md5 = any (cc_from))
                    or (a.signature = av and not a.definition_md5 = any (av_from)))) then
    raise exception 'VERSION_MISMATCH: the archived definitions are not ones this file was written for';
  end if;
  if (d = any (cc_to) and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_callback_customer' and a.signature = cc))
     or (v = any (av_to) and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_callback_customer' and a.signature = av)) then
    raise exception 'VERSION_MISMATCH: a function is this file''s version but its original is not archived';
  end if;
end $$;

-- 1. the index: one live callback per business, number, reason and customer (an unknown caller is one "no customer")
create unique index if not exists callbacks_one_live_customer_idx on public.callbacks
  (business_id, (public.zella_digits(contact_number)), reason, (coalesce(customer_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  where contact_number is not null and status not in ('completed', 'cancelled', 'needs_review');
drop index if exists public.callbacks_one_live_idx;

-- 2 and 3. exact text edits of the functions, originals archived first
do $$
declare
  r record; d text; v_new text; e record;
begin
  for r in select * from (values
      ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)',
       array['f9221c13455723bc762b3f20587c5f17', 'd64861c5e50e9318f02336baebd4c7e8', '0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403', '601ba49683ccdc4a02ce4d74b2826589', '320b40c91c06d41ecd164f6c3ba1e0fc'],
       array['896572d849cb2821d0c0c0cdae7c01f0', '52b46c1ca9f65f8aa61b9a793af2769e', 'e1d202717fb4c655955b11b8c0c62323', 'a2f9b4e549fecbd18aac3307967bc374', 'a3a2b3aa16d12ce4931e8882ac359df0', '40677424f04d1fd4dc8e3f5edf52fe85'],
       jsonb_build_array(
         jsonb_build_array(
$o1$  if v_cust is null then select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_contact_number, null) m where m.certainty = 'exact'; end if;$o1$,
$n1$  -- zella_callback_customer: a given customer or appointment must be this business's (TEN-5)
  if v_cust is not null and not exists (select 1 from public.customers c where c.id = v_cust and c.business_id = p_business_id) then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the customer is not one of this business''s';
  end if;
  if p_appointment_id is not null and not exists (select 1 from public.appointments a where a.id = p_appointment_id and a.business_id = p_business_id) then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the appointment is not one of this business''s';
  end if;
  -- a customer is picked from the number only when the number is trusted: on a call, that call's verified caller ID;
  -- without a call, a number the business entered or verified itself (staff, system, the customer's own text). Never a
  -- number the caller only said to the receptionist (D-128, TEN-4).
  if v_cust is null and (case when p_call_id is not null
        then public.zella_digits(p_contact_number) = (select public.zella_digits(k.from_number) from public.calls k where k.id = p_call_id and k.business_id = p_business_id)
        else p_created_by in ('staff', 'system', 'customer_reply') end) is true then
    select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_contact_number, null) m where m.certainty = 'exact';
  end if;$n1$),
         jsonb_build_array(
$o2$  on conflict (business_id, (public.zella_digits(contact_number)), reason) where contact_number is not null and status not in ('completed','cancelled','needs_review')$o2$,
$n2$  -- zella_callback_customer: merged only into a live callback of the same customer (or the unlinked one of an unknown caller)
  on conflict (business_id, (public.zella_digits(contact_number)), reason, (coalesce(customer_id, '00000000-0000-0000-0000-000000000000'::uuid)))
    where contact_number is not null and status not in ('completed', 'cancelled', 'needs_review')$n2$))),
      ('public.zella_ai_voice(text,uuid,text,jsonb)',
       array['923639e65151324cdeb431e26367fea1', 'd1b0fa83bce646e586692ad4d95a442b', '1e2176ba3a7f0d4f1b6fcadeba49e341',
             'fa8c14221eccf54a589ad2b1e43dce8f', '6a0e0618bb735d5b4645b212e7261f1f', 'b91f68de5f1669bb2678902c9db448a3'],
       array['326ed485b5852e34d8ac386afe101f1d', '5916497bbbf86e4e34cc6d7cc23adbc7', '490794f95a853a911fcfc6972e509f68', 'dc8cd0e42bc68870e64612e2c2ff3dec', '4c37393e17587d02d44960a786107af1', 'f99ced7501b50c541b8e9673e680a86f'],
       jsonb_build_array(jsonb_build_array(
$o3$    begin
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_cphone, null) m where m.certainty = 'exact' limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'emergency'$o3$,
$n3$    begin
      -- zella_callback_customer: the customer comes from the call's verified caller ID, never a number the caller said
      select m.customer_id into v_cust from public.zella_match_customer(v_biz, v_call.from_number, null) m
       where m.certainty = 'exact' and public.zella_digits(v_call.from_number) is not null limit 1;
    exception when others then v_cust := null; end;
    insert into public.call_messages (business_id, call_id, customer_id, kind, caller_name, caller_phone, message, after_hours)
    values (v_biz, v_call.id, v_cust, 'emergency'$n3$)))
  ) x(sig, froms, tos, edits)
  loop
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = any (r.tos) then continue; end if;   -- already this file's version
    v_new := d;
    for e in select value ->> 0 as old_text, value ->> 1 as new_text from jsonb_array_elements(r.edits) loop
      if (length(v_new) - length(replace(v_new, e.old_text, ''))) / length(e.old_text) <> 1 then
        raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', r.sig;
      end if;
      v_new := replace(v_new, e.old_text, e.new_text);
    end loop;
    if not md5(v_new) = r.tos[array_position(r.froms, md5(d))] then
      raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', r.sig, md5(v_new);
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_callback_customer', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
commit;
