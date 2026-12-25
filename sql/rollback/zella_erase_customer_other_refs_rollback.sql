-- Zella Voice: undoes sql/zella_erase_customer_other_refs.sql exactly. Ten functions go back to their versions before
-- it, with their owners and grants: zella_erase_customer_records (follow up 3's version), zella_create_charge,
-- zella_recurring_save, zella_relationship_save, zella_consent_record, zella_recurring_generate, zella_set_charge_status,
-- zella_charge_payment_write, zella_relationship_revoke and zella_consent_revoke; zella_refuse_erased_customer is dropped.
-- No row changes. Refuses (ROLLBACK_DRIFT) if any of them changed since; safe to run twice. Run it before
-- sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql, with the owner's approval.
-- REFUSED WHILE AN ERASED CUSTOMER EXISTS (ROLLBACK_BLOCKED, naming the count; nothing changes; found by review): an
-- erased customer has the erasure's 'customer_erased' audit record (server-only), and only this file's writers keep a
-- late charge, plan, relationship, consent, payment note or revoke reason off them (D-232). Rolling back would put the
-- unfenced writers back while they exist. Roll forward instead. The customers table is locked in exclusive mode first,
-- for the short transaction (every lock waits at most 2 seconds, AI-12): an erasure locks its customer row before its
-- first write, so one under way finishes and is counted, and one that starts later waits for the rollback. The count
-- includes customers erased before the file, so this rollback may be unavailable from the day it is applied: check the
-- count read-only before deploying (docs/admin/DEPLOY_ORDER.md, step 5).
-- Rules: DB-4, NN-10, AI-12, D-232.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
lock table public.customers in exclusive mode;
do $$
declare n bigint;
begin
  select count(distinct a.entity_id) into n from public.audit_logs a where a.entity_type = 'customer' and a.action = 'customer_erased';
  if n > 0 then
    raise exception 'ROLLBACK_BLOCKED: % customer(s) were erased; the writers of sql/zella_erase_customer_other_refs.sql keep late details for them out (D-232), so it is not rolled back: roll forward instead', n;
  end if;
end $$;

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('71910c4dab40284f1dbbcc2f47b99831', 'c163796f071d51cfebe9b034f095f7ed') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('71910c4dab40284f1dbbcc2f47b99831', 'c163796f071d51cfebe9b034f095f7ed')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('71910c4dab40284f1dbbcc2f47b99831', 'c163796f071d51cfebe9b034f095f7ed') ? v then
    if (length(d) - length(replace(d, $o$
  -- other customers' rows that point to this customer or their records (D-139 follow up 4): the link ends; the other
  -- customer's own data stays. related_customer_id is NOT NULL, so a relationship naming this customer is revoked (it then
  -- points at the erased, empty customer row); a consent this customer gave for someone else is left as it is (see
  -- docs/admin/DEPLOY_ORDER.md).
  -- an approval the customer gave, directly or through a relationship naming them: both references end
  update public.record_approvals set approver_customer_id = null, approver_relationship_id = null
   where business_id = p_business_id
     and (approver_customer_id = p_customer_id
          or approver_relationship_id in (select r.id from public.customer_relationships r
                                           where r.business_id = p_business_id and r.related_customer_id = p_customer_id));
  update public.appointments set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.appointments set record_suggested_id = null
   where business_id = p_business_id and record_suggested_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_charges set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.recurring_plans set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_relationships set note = null, revoked_at = coalesce(revoked_at, now()), revoked_by = coalesce(revoked_by, auth.uid()),
         -- one ended before keeps who and when; its words, which can be about this customer, go (PRV-5)
         revoke_reason = case when revoked_at is null then 'The related person was erased.' when revoke_reason is not null then '[removed]' end
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
  -- the customer's own recurring plans end (is_active false, a plan's only end state), so zella_recurring_generate
  -- never plans a visit for them again (D-232); their past visits and appointments are handled above
  update public.recurring_plans set is_active = false, updated_at = now()
   where business_id = p_business_id and customer_id = p_customer_id and is_active;
  -- AI text replies (sql/zella_ai_texting.sql, newer than the earlier follow ups): the handover note and the tool log hold
  -- the customer's words. One still waiting or being written is cancelled and its claim ended, so no reply goes out and a
  -- worker that comes back late has nothing to write to (D-232)
  update public.ai_text_replies set handover_note = null, tool_log = '[]'::jsonb, updated_at = now(),
         finished_at = case when status in ('pending', 'claimed') then now() else finished_at end,
         status = case when status in ('pending', 'claimed') then 'cancelled' else status end, claim_token = null, claim_expires_at = null
   where business_id = p_business_id and (customer_id = p_customer_id or conversation_id = any (v_convs));
end
$function$$o$, ''))) / length($o$
  -- other customers' rows that point to this customer or their records (D-139 follow up 4): the link ends; the other
  -- customer's own data stays. related_customer_id is NOT NULL, so a relationship naming this customer is revoked (it then
  -- points at the erased, empty customer row); a consent this customer gave for someone else is left as it is (see
  -- docs/admin/DEPLOY_ORDER.md).
  -- an approval the customer gave, directly or through a relationship naming them: both references end
  update public.record_approvals set approver_customer_id = null, approver_relationship_id = null
   where business_id = p_business_id
     and (approver_customer_id = p_customer_id
          or approver_relationship_id in (select r.id from public.customer_relationships r
                                           where r.business_id = p_business_id and r.related_customer_id = p_customer_id));
  update public.appointments set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.appointments set record_suggested_id = null
   where business_id = p_business_id and record_suggested_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_charges set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.recurring_plans set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_relationships set note = null, revoked_at = coalesce(revoked_at, now()), revoked_by = coalesce(revoked_by, auth.uid()),
         -- one ended before keeps who and when; its words, which can be about this customer, go (PRV-5)
         revoke_reason = case when revoked_at is null then 'The related person was erased.' when revoke_reason is not null then '[removed]' end
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
  -- the customer's own recurring plans end (is_active false, a plan's only end state), so zella_recurring_generate
  -- never plans a visit for them again (D-232); their past visits and appointments are handled above
  update public.recurring_plans set is_active = false, updated_at = now()
   where business_id = p_business_id and customer_id = p_customer_id and is_active;
  -- AI text replies (sql/zella_ai_texting.sql, newer than the earlier follow ups): the handover note and the tool log hold
  -- the customer's words. One still waiting or being written is cancelled and its claim ended, so no reply goes out and a
  -- worker that comes back late has nothing to write to (D-232)
  update public.ai_text_replies set handover_note = null, tool_log = '[]'::jsonb, updated_at = now(),
         finished_at = case when status in ('pending', 'claimed') then now() else finished_at end,
         status = case when status in ('pending', 'claimed') then 'cancelled' else status end, claim_token = null, claim_expires_at = null
   where business_id = p_business_id and (customer_id = p_customer_id or conversation_id = any (v_convs));
end
$function$$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
  -- other customers' rows that point to this customer or their records (D-139 follow up 4): the link ends; the other
  -- customer's own data stays. related_customer_id is NOT NULL, so a relationship naming this customer is revoked (it then
  -- points at the erased, empty customer row); a consent this customer gave for someone else is left as it is (see
  -- docs/admin/DEPLOY_ORDER.md).
  -- an approval the customer gave, directly or through a relationship naming them: both references end
  update public.record_approvals set approver_customer_id = null, approver_relationship_id = null
   where business_id = p_business_id
     and (approver_customer_id = p_customer_id
          or approver_relationship_id in (select r.id from public.customer_relationships r
                                           where r.business_id = p_business_id and r.related_customer_id = p_customer_id));
  update public.appointments set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.appointments set record_suggested_id = null
   where business_id = p_business_id and record_suggested_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_charges set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.recurring_plans set record_id = null
   where business_id = p_business_id and record_id = any (v_records) and customer_id is distinct from p_customer_id;
  update public.customer_relationships set note = null, revoked_at = coalesce(revoked_at, now()), revoked_by = coalesce(revoked_by, auth.uid()),
         -- one ended before keeps who and when; its words, which can be about this customer, go (PRV-5)
         revoke_reason = case when revoked_at is null then 'The related person was erased.' when revoke_reason is not null then '[removed]' end
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
  -- the customer's own recurring plans end (is_active false, a plan's only end state), so zella_recurring_generate
  -- never plans a visit for them again (D-232); their past visits and appointments are handled above
  update public.recurring_plans set is_active = false, updated_at = now()
   where business_id = p_business_id and customer_id = p_customer_id and is_active;
  -- AI text replies (sql/zella_ai_texting.sql, newer than the earlier follow ups): the handover note and the tool log hold
  -- the customer's words. One still waiting or being written is cancelled and its claim ended, so no reply goes out and a
  -- worker that comes back late has nothing to write to (D-232)
  update public.ai_text_replies set handover_note = null, tool_log = '[]'::jsonb, updated_at = now(),
         finished_at = case when status in ('pending', 'claimed') then now() else finished_at end,
         status = case when status in ('pending', 'claimed') then 'cancelled' else status end, claim_token = null, claim_expires_at = null
   where business_id = p_business_id and (customer_id = p_customer_id or conversation_id = any (v_convs));
end
$function$$o$, $n$
end
$function$$n$);
    if md5(d) <> jsonb_build_object('71910c4dab40284f1dbbcc2f47b99831', 'c163796f071d51cfebe9b034f095f7ed') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('71910c4dab40284f1dbbcc2f47b99831', 'c163796f071d51cfebe9b034f095f7ed') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;

-- the late writers go back to their versions before this file, then the helper is dropped (D-232)
-- public.zella_create_charge goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text)');
  known constant jsonb := jsonb_build_object('fd5428a3a409e6fc776f605428c58e13', '4881ffe5cc0f5d984242f1554be786e1');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, ''))) / length($o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, $n$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) differs'; end if;
end $zdo$;

-- public.zella_recurring_save goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_recurring_save(uuid,uuid,jsonb)');
  known constant jsonb := jsonb_build_object('870e5bcf42307ad620c5657ede7d1f36', '9bec358e98e7e20f808e4cc7169d1ea6');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_recurring_save(uuid,uuid,jsonb) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_recurring_save(uuid,uuid,jsonb) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[v_customer], array[v_record]);   -- D-232: after any wait
$o$, ''))) / length($o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[v_customer], array[v_record]);   -- D-232: after any wait
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_recurring_save(uuid,uuid,jsonb): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[v_customer], array[v_record]);   -- D-232: after any wait
$o$, $n$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_recurring_save(uuid,uuid,jsonb) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_recurring_save(uuid,uuid,jsonb) differs'; end if;
end $zdo$;

-- public.zella_relationship_save goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone)');
  known constant jsonb := jsonb_build_object('ce8668113ed81edd06d7a0ed8f460e68', '25a3ec16cea10f49733350d3e104ae51', 'ec3bdba957628561669d70a175211bd5', '8cc289094b62717d1934743ddb43f81e');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after its own checks and any wait
  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$, ''))) / length($o$  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after its own checks and any wait
  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after its own checks and any wait
  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$, $n$  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) differs'; end if;
end $zdo$;

-- public.zella_consent_record goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text)');
  known constant jsonb := jsonb_build_object('b3b0f282d6d78ecfc5551bfb9076b571', 'ec83704e5684ebb34ef43c53f7762ad2', '0ed39fc2dd516700e2ca24dd97ccf8d8', '00674587a6bebf38a210c1e5a0e11e78');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_given_by_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, ''))) / length($o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_given_by_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_given_by_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, $n$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) differs'; end if;
end $zdo$;

-- public.zella_recurring_generate goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_recurring_generate(uuid,uuid,date)');
  known constant jsonb := jsonb_build_object('351e8a982c1608b9e24e2acdfb45a682', '79323a7c672c83c695d3072b07ec4775');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_recurring_generate(uuid,uuid,date) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_recurring_generate(uuid,uuid,date) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  -- D-232: the plans' customers are locked first (FOR SHARE; an erasure takes the customer, then the plans), so an
  -- erasure under way is waited for; its customer's plans are then ended (is_active false), and a plan of a customer
  -- erased before that is skipped by the 'customer_erased' audit record
  perform 1 from public.customers c
   where c.business_id = p_business_id
     and c.id in (select r.customer_id from public.recurring_plans r where r.business_id = p_business_id and r.is_active and (p_plan_id is null or r.id = p_plan_id))
   order by c.id for share;
  for p in select * from public.recurring_plans rp where rp.business_id = p_business_id and rp.is_active and (p_plan_id is null or rp.id = p_plan_id)
             and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'customer'
                               and a.action = 'customer_erased' and a.entity_id = rp.customer_id)
           order by rp.created_at for update loop
$o$, ''))) / length($o$  -- D-232: the plans' customers are locked first (FOR SHARE; an erasure takes the customer, then the plans), so an
  -- erasure under way is waited for; its customer's plans are then ended (is_active false), and a plan of a customer
  -- erased before that is skipped by the 'customer_erased' audit record
  perform 1 from public.customers c
   where c.business_id = p_business_id
     and c.id in (select r.customer_id from public.recurring_plans r where r.business_id = p_business_id and r.is_active and (p_plan_id is null or r.id = p_plan_id))
   order by c.id for share;
  for p in select * from public.recurring_plans rp where rp.business_id = p_business_id and rp.is_active and (p_plan_id is null or rp.id = p_plan_id)
             and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'customer'
                               and a.action = 'customer_erased' and a.entity_id = rp.customer_id)
           order by rp.created_at for update loop
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_recurring_generate(uuid,uuid,date): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  -- D-232: the plans' customers are locked first (FOR SHARE; an erasure takes the customer, then the plans), so an
  -- erasure under way is waited for; its customer's plans are then ended (is_active false), and a plan of a customer
  -- erased before that is skipped by the 'customer_erased' audit record
  perform 1 from public.customers c
   where c.business_id = p_business_id
     and c.id in (select r.customer_id from public.recurring_plans r where r.business_id = p_business_id and r.is_active and (p_plan_id is null or r.id = p_plan_id))
   order by c.id for share;
  for p in select * from public.recurring_plans rp where rp.business_id = p_business_id and rp.is_active and (p_plan_id is null or rp.id = p_plan_id)
             and not exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'customer'
                               and a.action = 'customer_erased' and a.entity_id = rp.customer_id)
           order by rp.created_at for update loop
$o$, $n$  for p in select * from public.recurring_plans where business_id = p_business_id and is_active and (p_plan_id is null or id = p_plan_id) order by created_at for update loop
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_recurring_generate(uuid,uuid,date) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_recurring_generate(uuid,uuid,date) differs'; end if;
end $zdo$;

do $zdo$ begin
  if to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])'))) <> 'a676d2e574633fd259d8eb937e307187' then
    raise exception 'ROLLBACK_DRIFT: public.zella_refuse_erased_customer(uuid,uuid[],uuid[]) changed';
  end if;
end $zdo$;
drop function if exists public.zella_refuse_erased_customer(uuid, uuid[], uuid[]);

-- public.zella_set_charge_status(uuid,text,text) goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_set_charge_status(uuid,text,text)');
  known constant jsonb := jsonb_build_object('a7330a701e5cec7d0b1e6aa96b3bbbf3', '14d97b041c20a3d8bb4ed2aea9300814');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_set_charge_status(uuid,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_set_charge_status(uuid,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: the status of an erased customer's charge still changes; the free-text reason is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_reason := null;
  end if;
$o$, ''))) / length($o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: the status of an erased customer's charge still changes; the free-text reason is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_reason := null;
  end if;
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_set_charge_status(uuid,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: the status of an erased customer's charge still changes; the free-text reason is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_reason := null;
  end if;
$o$, $n$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_set_charge_status(uuid,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_set_charge_status(uuid,text,text) differs'; end if;
end $zdo$;

-- public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text)');
  known constant jsonb := jsonb_build_object('a1e4c0fe2fab9aba848d431f29ed16c1', '41d56c6fdbec6944ffb31285ab1f66cc');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: a payment on an erased customer's charge is still recorded (the money moved; D-139 keeps amounts for taxes),
  -- but its free-text note is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_note := null;
  end if;
$o$, ''))) / length($o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: a payment on an erased customer's charge is still recorded (the money moved; D-139 keeps amounts for taxes),
  -- but its free-text note is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_note := null;
  end if;
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_charges k where k.id = p_charge_id
                  union select r.customer_id from public.customer_charges k join public.crm_records r on r.id = k.record_id where k.id = p_charge_id)
   order by x.id;
  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: a payment on an erased customer's charge is still recorded (the money moved; D-139 keeps amounts for taxes),
  -- but its free-text note is thrown away
  if public.zella_customer_erased(c.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = c.record_id and r.business_id = c.business_id)) then
    p_note := null;
  end if;
$o$, $n$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) differs'; end if;
end $zdo$;

-- public.zella_relationship_revoke(uuid,text) goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_relationship_revoke(uuid,text)');
  known constant jsonb := jsonb_build_object('ff1010768746848ee35b67219975c1df', '8eb44f876e6d4ddfb2fb742ad60cf207');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_revoke(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_revoke(uuid,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_relationships k where k.id = p_id
                  union select r.customer_id from public.customer_relationships k join public.crm_records r on r.id = k.record_id where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's relationship can still be revoked (it ends a permission); the free-text reason is thrown away
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id)) then
    p_reason := null;
  end if;
$o$, ''))) / length($o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_relationships k where k.id = p_id
                  union select r.customer_id from public.customer_relationships k join public.crm_records r on r.id = k.record_id where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's relationship can still be revoked (it ends a permission); the free-text reason is thrown away
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id)) then
    p_reason := null;
  end if;
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_relationship_revoke(uuid,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_relationships k where k.id = p_id
                  union select r.customer_id from public.customer_relationships k join public.crm_records r on r.id = k.record_id where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's relationship can still be revoked (it ends a permission); the free-text reason is thrown away
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id)) then
    p_reason := null;
  end if;
$o$, $n$  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_relationship_revoke(uuid,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_relationship_revoke(uuid,text) differs'; end if;
end $zdo$;

-- public.zella_consent_revoke(uuid,text) goes back to its version before this file (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_consent_revoke(uuid,text)');
  known constant jsonb := jsonb_build_object('2ffc0995ab2937505acacbe4747985b9', '0f7b8718a92b9475b9935e1bde31de78');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_consent_revoke(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_consent_revoke(uuid,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_consents k where k.id = p_id
                  union select r.customer_id from public.customer_consents k join public.crm_records r on r.id = k.record_id where k.id = p_id
                  union select k.given_by_customer_id from public.customer_consents k where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's consent can still be revoked (NN-8); the free-text reason is thrown away. The same when
  -- the person who GAVE it was erased: the consent stays for the other customer and still names the giver, so a reason
  -- typed later could name them (CodeAnt on #698, 25 Dec 2026)
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id))
     or public.zella_customer_erased(cur.given_by_customer_id) then
    p_reason := null;
  end if;
$o$, ''))) / length($o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_consents k where k.id = p_id
                  union select r.customer_id from public.customer_consents k join public.crm_records r on r.id = k.record_id where k.id = p_id
                  union select k.given_by_customer_id from public.customer_consents k where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's consent can still be revoked (NN-8); the free-text reason is thrown away. The same when
  -- the person who GAVE it was erased: the consent stays for the other customer and still names the giver, so a reason
  -- typed later could name them (CodeAnt on #698, 25 Dec 2026)
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id))
     or public.zella_customer_erased(cur.given_by_customer_id) then
    p_reason := null;
  end if;
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_consent_revoke(uuid,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
  -- way locks the customer before this row, so this waits for it, in the same order, and never deadlocks with it
  perform public.zella_customer_erased(x.id) from public.customers x
   where x.id in (select k.customer_id from public.customer_consents k where k.id = p_id
                  union select r.customer_id from public.customer_consents k join public.crm_records r on r.id = k.record_id where k.id = p_id
                  union select k.given_by_customer_id from public.customer_consents k where k.id = p_id)
   order by x.id;
  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- D-232: an erased customer's consent can still be revoked (NN-8); the free-text reason is thrown away. The same when
  -- the person who GAVE it was erased: the consent stays for the other customer and still names the giver, so a reason
  -- typed later could name them (CodeAnt on #698, 25 Dec 2026)
  if public.zella_customer_erased(cur.customer_id)
     or public.zella_customer_erased((select r.customer_id from public.crm_records r where r.id = cur.record_id and r.business_id = cur.business_id))
     or public.zella_customer_erased(cur.given_by_customer_id) then
    p_reason := null;
  end if;
$o$, $n$  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_consent_revoke(uuid,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_consent_revoke(uuid,text) differs'; end if;
end $zdo$;
commit;
