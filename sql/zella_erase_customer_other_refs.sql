-- Zella Voice: erasing a customer also ends other customers' links to them (owner decision D-139, follow up 4; PRV-5).
-- Stacked on sql/zella_erase_customer_unkeyed_copies.sql (follow up 3).
--
-- PURPOSE: rows of other customers in the same business can point to the erased customer or to the erased customer's
-- records: an approval they gave, a relationship naming them, a consent they gave, and an appointment, charge or plan
-- linked to their record. The other customer's own data must stay.
-- WHAT (zella_erase_customer_records, last, in the erasing business only):
--   - record_approvals given by the customer, directly (approver_customer_id) or through a relationship naming them
--     (approver_relationship_id): both references set to null. The approval itself stays (found by review).
--   - appointments.record_id and record_suggested_id, customer_charges.record_id, recurring_plans.record_id of another
--     customer, pointing at one of the erased customer's records: set to null. Amounts, times and titles stay.
--   - customer_relationships naming the customer as related_customer_id (NOT NULL, so it can't be emptied): revoked
--     (revoked_at, revoked_by, revoke_reason 'The related person was erased.'), note cleared. One already revoked keeps who
--     revoked it and when; its reason, staff's free text, becomes '[removed]'. It then points at the
--     erased, empty customer row; the permission it gave (pickup, book, approve) ends.
--   - customer_consents.given_by_customer_id (NOT NULL) is kept (owner decision, 5 Dec 2026): the consent stays valid for
--     the other customer and points at the erased, empty customer row, which holds no personal data; revoking another
--     customer's consent would harm that customer.
--     When it is revoked later, its free-text reason is thrown away, as for an erased customer's own consent: it could
--     name the erased giver (zella_consent_revoke, below; CodeAnt on #698, 25 Dec 2026).
--   - ai_text_replies (sql/zella_ai_texting.sql, newer than follow up 3) of the customer: the handover note and the tool log
--     cleared; one still waiting or being written is cancelled and its claim ended, so no reply goes out.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 3's version c163796f071d51cfebe9b034f095f7ed
-- (-> 71910c4dab40284f1dbbcc2f47b99831) or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- LATE WRITERS (D-232: late details for an erased customer are thrown away; CodeAnt on #698): zella_relationship_save,
-- zella_create_charge, zella_recurring_save and zella_consent_record (the subject, their record, or the giver) refuse a customer who was erased, or a record of one, with
-- CUSTOMER_ERASED. They call the new server internal zella_refuse_erased_customer (no grants), which takes the named
-- customers' rows FOR SHARE, so it waits for an erasure under way (that holds the row FOR UPDATE), and then looks for the
-- 'customer_erased' audit record (the marker zella_set_lead_stage reads). The call sits after each writer's own
-- permission and validity checks. Guards, by md5 (old -> new), or already this file's:
--   zella_create_charge      production's 4881ffe5cc0f5d984242f1554be786e1 -> fd5428a3a409e6fc776f605428c58e13
--   zella_recurring_save     production's 9bec358e98e7e20f808e4cc7169d1ea6 -> 870e5bcf42307ad620c5657ede7d1f36
--   zella_relationship_save  25a3ec16cea10f49733350d3e104ae51 -> ce8668113ed81edd06d7a0ed8f460e68
--                            or production's now (sql/zella_business_clock.sql, applied) 8cc289094b62717d1934743ddb43f81e
--                                                                -> ec3bdba957628561669d70a175211bd5
--   zella_consent_record     ec83704e5684ebb34ef43c53f7762ad2 -> b3b0f282d6d78ecfc5551bfb9076b571
--                            or production's now 00674587a6bebf38a210c1e5a0e11e78 -> 0ed39fc2dd516700e2ca24dd97ccf8d8
--   zella_recurring_generate production's 79323a7c672c83c695d3072b07ec4775 -> 351e8a982c1608b9e24e2acdfb45a682: it locks
--     the plans' customers FOR SHARE first (an erasure takes the customer, then the plans, so no deadlock), then skips a
--     plan whose customer has the 'customer_erased' record. The erasure itself ends the customer's recurring plans
--     (is_active false: recurring_plans has no status column, so that is its only end state).
--   zella_refuse_erased_customer absent or a676d2e574633fd259d8eb937e307187.
--   The other writers of the same families (found by review: a payment note and a consent revoke reason were written
--   for an erased customer) take the customer FOR KEY SHARE before their row lock (#686's zella_customer_erased; the
--   erasure's order, so a writer and an erasure never deadlock), and then throw the free text away for an erased
--   customer while the action itself still happens: a payment is still recorded (the money moved; D-139 keeps amounts
--   for taxes) without its note, a charge's status still changes without its reason, and a relationship or consent can
--   still be revoked (it ends a permission; NN-8) without its reason. Refusing those would lose a payment the provider
--   took, or keep a permission alive. Production's versions only:
--   zella_charge_payment_write 41d56c6fdbec6944ffb31285ab1f66cc -> a1e4c0fe2fab9aba848d431f29ed16c1 (zella_record_charge_payment
--                            and the payment webhooks write through it)
--   zella_set_charge_status  14d97b041c20a3d8bb4ed2aea9300814 -> a7330a701e5cec7d0b1e6aa96b3bbbf3
--   zella_relationship_revoke 8eb44f876e6d4ddfb2fb742ad60cf207 -> ff1010768746848ee35b67219975c1df
--   zella_consent_revoke     0f7b8718a92b9475b9935e1bde31de78 -> 2ffc0995ab2937505acacbe4747985b9
-- ORDER: right after sql/zella_erase_customer_unkeyed_copies.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged, except that nobody can link an erased customer again with those four writers
-- (zella_relationship_save, zella_create_charge, zella_recurring_save, zella_consent_record: CUSTOMER_ERASED); nobody can call zella_refuse_erased_customer directly.
-- TESTS: tests/erase_customer_other_refs/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_other_refs_rollback.sql restores the ten functions it changed
-- exactly and drops zella_refuse_erased_customer; run it before follow up 3's rollback. It refuses (ROLLBACK_BLOCKED) while
-- any erased customer exists. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-5, TEN-5, TEN-7, DB-1 to DB-4, QA-3. Owner decision: D-139.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';   -- every lock waits at most 2 seconds (AI-12)

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', '71910c4dab40284f1dbbcc2f47b99831') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', '71910c4dab40284f1dbbcc2f47b99831')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', '71910c4dab40284f1dbbcc2f47b99831') ? v then
    if (length(d) - length(replace(d, $o$
end
$function$$o$, ''))) / length($o$
end
$function$$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$
end
$function$$o$, $n$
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
$function$$n$);
    if md5(d) <> jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', '71910c4dab40284f1dbbcc2f47b99831') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', '71910c4dab40284f1dbbcc2f47b99831') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;

-- Late writers (D-232: late details for an erased customer are thrown away). zella_relationship_save, zella_create_charge,
-- zella_recurring_save and zella_consent_record refuse a customer who was erased, or a record of one, with CUSTOMER_ERASED, after any wait
-- for an erasure under way (zella_refuse_erased_customer, below). The check runs after each writer's own permission and
-- validity checks, so another business or role still gets NOT_ALLOWED or NOT_VALID and learns nothing.
-- the helper: absent or exactly this file's version (no grants)
do $zdo$ begin
  if to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])'))) <> 'a676d2e574633fd259d8eb937e307187' then
    raise exception 'VERSION_MISMATCH: public.zella_refuse_erased_customer(uuid,uuid[],uuid[]) exists with another definition';
  end if;
end $zdo$;
create or replace function public.zella_refuse_erased_customer(p_business_id uuid, p_customer_ids uuid[], p_record_ids uuid[])
 returns void
 language plpgsql
 set search_path to ''
as $function$
-- D-232 (late details for an erased customer are thrown away): a writer that links a customer, or a record of a
-- customer, refuses one that was erased with CUSTOMER_ERASED. FOR SHARE waits for an erasure under way (it holds the
-- customer row FOR UPDATE until it commits), and the check after it then sees the erasure's 'customer_erased' audit
-- record (the marker zella_set_lead_stage reads). Used only by those writers; no grants.
declare v_ids uuid[];
begin
  select coalesce(array_agg(distinct s.x), '{}') into v_ids from (
    select unnest(coalesce(p_customer_ids, '{}')) x
    union select r.customer_id from public.crm_records r where r.id = any (coalesce(p_record_ids, '{}')) and r.business_id = p_business_id) s
   where s.x is not null;
  if cardinality(v_ids) = 0 then return; end if;
  perform 1 from public.customers c where c.id = any (v_ids) and c.business_id = p_business_id order by c.id for share;
  if exists (select 1 from public.audit_logs a where a.business_id = p_business_id and a.entity_type = 'customer'
              and a.action = 'customer_erased' and a.entity_id = any (v_ids)) then
    raise exception 'CUSTOMER_ERASED';
  end if;
end
$function$;
revoke all on function public.zella_refuse_erased_customer(uuid, uuid[], uuid[]) from public, anon, authenticated, service_role;

-- public.zella_create_charge refuses an erased customer (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text)');
  known constant jsonb := jsonb_build_object('4881ffe5cc0f5d984242f1554be786e1', 'fd5428a3a409e6fc776f605428c58e13');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, ''))) / length($o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, $n$  if p_appointment_id is not null and not exists (select 1 from public.appointments where id = p_appointment_id and business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id], array[p_record_id]);   -- D-232: after any wait
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_create_charge(uuid,text,bigint,text,uuid,uuid,uuid,date,text,text) differs'; end if;
end $zdo$;

-- public.zella_recurring_save refuses an erased customer (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_recurring_save(uuid,uuid,jsonb)');
  known constant jsonb := jsonb_build_object('9bec358e98e7e20f808e4cc7169d1ea6', '870e5bcf42307ad620c5657ede7d1f36');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_recurring_save(uuid,uuid,jsonb) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_recurring_save(uuid,uuid,jsonb) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
$o$, ''))) / length($o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_recurring_save(uuid,uuid,jsonb): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
$o$, $n$  if exists (select 1 from unnest(coalesce(v_res, '{}')) x where not exists (select 1 from public.resources r where r.id = x and r.business_id = p_business_id)) then raise exception 'NOT_VALID'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[v_customer], array[v_record]);   -- D-232: after any wait
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_recurring_save(uuid,uuid,jsonb) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_recurring_save(uuid,uuid,jsonb) differs'; end if;
end $zdo$;

-- public.zella_relationship_save refuses an erased customer (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone)');
  known constant jsonb := jsonb_build_object('25a3ec16cea10f49733350d3e104ae51', 'ce8668113ed81edd06d7a0ed8f460e68', '8cc289094b62717d1934743ddb43f81e', 'ec3bdba957628561669d70a175211bd5');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$, ''))) / length($o$  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$o$, $n$  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after its own checks and any wait
  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) differs'; end if;
end $zdo$;

-- public.zella_consent_record refuses an erased customer (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text)');
  known constant jsonb := jsonb_build_object('ec83704e5684ebb34ef43c53f7762ad2', 'b3b0f282d6d78ecfc5551bfb9076b571', '00674587a6bebf38a210c1e5a0e11e78', '0ed39fc2dd516700e2ca24dd97ccf8d8');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
$o$, ''))) / length($o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
$o$, $n$  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_given_by_customer_id], array[p_record_id]);   -- D-232: after any wait
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_consent_record(uuid,uuid,uuid,text,text,uuid,text,date,text) differs'; end if;
end $zdo$;

-- public.zella_recurring_generate refuses an erased customer (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_recurring_generate(uuid,uuid,date)');
  known constant jsonb := jsonb_build_object('79323a7c672c83c695d3072b07ec4775', '351e8a982c1608b9e24e2acdfb45a682');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_recurring_generate(uuid,uuid,date) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_recurring_generate(uuid,uuid,date) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  for p in select * from public.recurring_plans where business_id = p_business_id and is_active and (p_plan_id is null or id = p_plan_id) order by created_at for update loop
$o$, ''))) / length($o$  for p in select * from public.recurring_plans where business_id = p_business_id and is_active and (p_plan_id is null or id = p_plan_id) order by created_at for update loop
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_recurring_generate(uuid,uuid,date): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  for p in select * from public.recurring_plans where business_id = p_business_id and is_active and (p_plan_id is null or id = p_plan_id) order by created_at for update loop
$o$, $n$  -- D-232: the plans' customers are locked first (FOR SHARE; an erasure takes the customer, then the plans), so an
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
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_recurring_generate(uuid,uuid,date) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_recurring_generate(uuid,uuid,date) differs'; end if;
end $zdo$;



-- public.zella_set_charge_status(uuid,text,text): the customer first; an erased customer's free text is thrown away (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_set_charge_status(uuid,text,text)');
  known constant jsonb := jsonb_build_object('14d97b041c20a3d8bb4ed2aea9300814', 'a7330a701e5cec7d0b1e6aa96b3bbbf3');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_set_charge_status(uuid,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_set_charge_status(uuid,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
$o$, ''))) / length($o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_set_charge_status(uuid,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found or not public.zella_has_role(c.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
$o$, $n$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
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
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_set_charge_status(uuid,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_set_charge_status(uuid,text,text) differs'; end if;
end $zdo$;

-- public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text): the customer first; an erased customer's free text is thrown away (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text)');
  known constant jsonb := jsonb_build_object('41d56c6fdbec6944ffb31285ab1f66cc', 'a1e4c0fe2fab9aba848d431f29ed16c1');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
$o$, ''))) / length($o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  select * into c from public.customer_charges where id = p_charge_id for update;
  if not found then raise exception 'NOT_ALLOWED'; end if;
$o$, $n$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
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
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_charge_payment_write(uuid,text,uuid,text,bigint,text,text,text,text) differs'; end if;
end $zdo$;

-- public.zella_relationship_revoke(uuid,text): the customer first; an erased customer's free text is thrown away (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_relationship_revoke(uuid,text)');
  known constant jsonb := jsonb_build_object('8eb44f876e6d4ddfb2fb742ad60cf207', 'ff1010768746848ee35b67219975c1df');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_relationship_revoke(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_relationship_revoke(uuid,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, ''))) / length($o$  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_relationship_revoke(uuid,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  select * into cur from public.customer_relationships where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, $n$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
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
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_relationship_revoke(uuid,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_relationship_revoke(uuid,text) differs'; end if;
end $zdo$;

-- public.zella_consent_revoke(uuid,text): the customer first; an erased customer's free text is thrown away (D-232)
do $zdo$
declare
  f constant regprocedure := to_regprocedure('public.zella_consent_revoke(uuid,text)');
  known constant jsonb := jsonb_build_object('0f7b8718a92b9475b9935e1bde31de78', '2ffc0995ab2937505acacbe4747985b9');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_consent_revoke(uuid,text) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_consent_revoke(uuid,text) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, ''))) / length($o$  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_consent_revoke(uuid,text): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  select * into cur from public.customer_consents where id = p_id for update;
  if not found or not public.zella_people_can_edit(cur.business_id) then raise exception 'NOT_ALLOWED'; end if;
$o$, $n$  -- D-232 (zella_erase_customer_other_refs): the customer first, FOR KEY SHARE (zella_customer_erased): an erasure under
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
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_consent_revoke(uuid,text) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_consent_revoke(uuid,text) differs'; end if;
end $zdo$;
commit;
