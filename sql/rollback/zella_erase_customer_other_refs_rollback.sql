-- Zella Voice: undoes sql/zella_erase_customer_other_refs.sql exactly: zella_erase_customer_records goes back to follow
-- up 3's version, with its owner and grants. No row changes. Refuses (ROLLBACK_DRIFT) if it changed since; safe to run
-- twice. Run it before sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql, with the owner's approval.
-- Rules: DB-4, NN-10.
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
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('b98a64272fe24582fb6e2dc9e5e36d7d', '739ccd15d915594b7ccba5f37515e1c4') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('b98a64272fe24582fb6e2dc9e5e36d7d', '739ccd15d915594b7ccba5f37515e1c4')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('b98a64272fe24582fb6e2dc9e5e36d7d', '739ccd15d915594b7ccba5f37515e1c4') ? v then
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
         revoke_reason = 'The related person was erased.'
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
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
         revoke_reason = 'The related person was erased.'
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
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
         revoke_reason = 'The related person was erased.'
   where business_id = p_business_id and related_customer_id = p_customer_id and customer_id is distinct from p_customer_id;
end
$function$$o$, $n$
end
$function$$n$);
    if md5(d) <> jsonb_build_object('b98a64272fe24582fb6e2dc9e5e36d7d', '739ccd15d915594b7ccba5f37515e1c4') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('b98a64272fe24582fb6e2dc9e5e36d7d', '739ccd15d915594b7ccba5f37515e1c4') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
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
  known constant jsonb := jsonb_build_object('1f3a81840854be44ced785a500a4289f', '25a3ec16cea10f49733350d3e104ae51', 'c573452586a4037e8cede04d1aeebdcb', '8cc289094b62717d1934743ddb43f81e');
  d text; v text;
begin
  if f is null then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is missing'; end if;
  d := pg_get_functiondef(f); v := md5(d);
  if exists (select 1 from jsonb_each_text(known) k where k.value = v) then return; end if;   -- already done
  if not known ? v then raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) is not a version this file was written for'; end if;
  if (length(d) - length(replace(d, $o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, ''))) / length($o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$) <> 1 then
    raise exception 'ROLLBACK_DRIFT: public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone): the text to change was not found exactly once';
  end if;
  d := replace(d, $o$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
  perform public.zella_refuse_erased_customer(p_business_id, array[p_customer_id, p_related_customer_id], array[p_record_id]);   -- D-232: after any wait
$o$, $n$  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
$n$);
  if md5(d) <> known ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) definition'; end if;
  execute d;
  if md5(pg_get_functiondef(f)) <> known ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_relationship_save(uuid,uuid,uuid,uuid,uuid,text,text[],date,text,timestamp with time zone) differs'; end if;
end $zdo$;

do $zdo$ begin
  if to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_refuse_erased_customer(uuid,uuid[],uuid[])'))) <> 'a676d2e574633fd259d8eb937e307187' then
    raise exception 'ROLLBACK_DRIFT: public.zella_refuse_erased_customer(uuid,uuid[],uuid[]) changed';
  end if;
end $zdo$;
drop function if exists public.zella_refuse_erased_customer(uuid, uuid[], uuid[]);
commit;
