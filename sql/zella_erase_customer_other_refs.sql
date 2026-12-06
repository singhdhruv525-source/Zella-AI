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
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 3's version d1acd9345f9fc44b96e161f37c61ecf4
-- (-> 3303c166471b4bd30d0ebfb7e9325149) or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: right after sql/zella_erase_customer_unkeyed_copies.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged.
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
  if not (jsonb_build_object('d1acd9345f9fc44b96e161f37c61ecf4', '3303c166471b4bd30d0ebfb7e9325149') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('d1acd9345f9fc44b96e161f37c61ecf4', '3303c166471b4bd30d0ebfb7e9325149')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('d1acd9345f9fc44b96e161f37c61ecf4', '3303c166471b4bd30d0ebfb7e9325149') ? v then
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
    if md5(d) <> jsonb_build_object('d1acd9345f9fc44b96e161f37c61ecf4', '3303c166471b4bd30d0ebfb7e9325149') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('d1acd9345f9fc44b96e161f37c61ecf4', '3303c166471b4bd30d0ebfb7e9325149') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
commit;
