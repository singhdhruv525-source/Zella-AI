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
--     (revoked_at, revoked_by, revoke_reason 'The related person was erased.'), note cleared. It then points at the
--     erased, empty customer row; the permission it gave (pickup, book, approve) ends.
--   - customer_consents.given_by_customer_id (NOT NULL) is kept (owner decision, 5 Dec 2026): the consent stays valid for
--     the other customer and points at the erased, empty customer row, which holds no personal data; revoking another
--     customer's consent would harm that customer.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 3's version 739ccd15d915594b7ccba5f37515e1c4
-- (-> b98a64272fe24582fb6e2dc9e5e36d7d) or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- LATE WRITERS (D-232: late details for an erased customer are thrown away; CodeAnt on #698): zella_relationship_save,
-- zella_create_charge and zella_recurring_save refuse a customer who was erased, or a record of one, with
-- CUSTOMER_ERASED. They call the new server internal zella_refuse_erased_customer (no grants), which takes the named
-- customers' rows FOR SHARE, so it waits for an erasure under way (that holds the row FOR UPDATE), and then looks for the
-- 'customer_erased' audit record (the marker zella_set_lead_stage reads). The call sits after each writer's own
-- permission and validity checks. Guards, by md5 (old -> new), or already this file's:
--   zella_create_charge      production's 4881ffe5cc0f5d984242f1554be786e1 -> fd5428a3a409e6fc776f605428c58e13
--   zella_recurring_save     production's 9bec358e98e7e20f808e4cc7169d1ea6 -> 870e5bcf42307ad620c5657ede7d1f36
--   zella_relationship_save  production's 25a3ec16cea10f49733350d3e104ae51 -> 1f3a81840854be44ced785a500a4289f
--                            or sql/zella_business_clock.sql's (not applied) 8cc289094b62717d1934743ddb43f81e
--                                                                -> c573452586a4037e8cede04d1aeebdcb
--   zella_refuse_erased_customer absent or a676d2e574633fd259d8eb937e307187.
--   sql/zella_business_clock.sql accepts only production's zella_relationship_save, so apply it before this file, or
--   rebuild its guard to accept 1f3a8184 too.
-- ORDER: right after sql/zella_erase_customer_unkeyed_copies.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged, except that nobody can link an erased customer again with those three writers
-- (CUSTOMER_ERASED); nobody can call zella_refuse_erased_customer directly.
-- TESTS: tests/erase_customer_other_refs/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_other_refs_rollback.sql restores the function exactly; run it
-- before follow up 3's rollback. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-5, TEN-5, TEN-7, DB-1 to DB-4, QA-3. Owner decision: D-139.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('739ccd15d915594b7ccba5f37515e1c4', 'b98a64272fe24582fb6e2dc9e5e36d7d') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('739ccd15d915594b7ccba5f37515e1c4', 'b98a64272fe24582fb6e2dc9e5e36d7d')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('739ccd15d915594b7ccba5f37515e1c4', 'b98a64272fe24582fb6e2dc9e5e36d7d') ? v then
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
         revoke_reason = 'The related person was erased.'
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
end
$function$$n$);
    if md5(d) <> jsonb_build_object('739ccd15d915594b7ccba5f37515e1c4', 'b98a64272fe24582fb6e2dc9e5e36d7d') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('739ccd15d915594b7ccba5f37515e1c4', 'b98a64272fe24582fb6e2dc9e5e36d7d') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;

-- Late writers (D-232: late details for an erased customer are thrown away). zella_relationship_save, zella_create_charge
-- and zella_recurring_save refuse a customer who was erased, or a record of one, with CUSTOMER_ERASED, after any wait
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
  known constant jsonb := jsonb_build_object('25a3ec16cea10f49733350d3e104ae51', '1f3a81840854be44ced785a500a4289f', '8cc289094b62717d1934743ddb43f81e', 'c573452586a4037e8cede04d1aeebdcb');
  d text; v text;
begin
  if f is null then raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
$o$, ''))) / length($o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
$o$) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
$o$, $n$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after any wait
$n$);
  if md5(d) <> known ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) differs'; end if;
end $zdo$;

commit;
