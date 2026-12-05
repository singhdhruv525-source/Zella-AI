-- Zella Voice: erasing a customer also redacts the copies of them in tables with no customer key (owner decision D-139,
-- follow up 3; PRV-5). Stacked on sql/zella_erase_customer_export_copies.sql (follow up 2).
--
-- PURPOSE: some tables hold a customer's words or numbers without a customer_id: staff alerts, the older notifications,
-- event payloads, workflow run steps, Meta events, usage problems and audit records. #686 left them.
-- WHAT (zella_erase_customer_records, first, in the erasing business only): a row is touched only when it carries one of
-- the customer's ids (the customer, their calls, conversations, appointments, records, callbacks, charges, messages,
-- requests, tasks and the like); a row with no such id is never guessed at (listed in docs/admin/DEPLOY_ORDER.md).
--   - staff_notifications (by entity_id): title '[removed]', body cleared; an alert not yet sent is skipped.
--   - notifications (by an id in metadata or action_url): title '[removed]', message cleared, metadata redacted.
--   - automation_events (by an id key in the payload): payload redacted; an event not yet processed is rejected; and the
--     workflow_executions those events started: steps redacted, error_message cleared.
--   - meta_events (by the customer's Meta sender id, read from meta_contacts before #686's erasure replaces it):
--     payload redacted; a pending one is ignored.
--   - usage_processing_issues (by call_id): detail redacted, last_error cleared.
--   - audit_logs (by entity_id): user_id, action, entity, created_at kept; old_data and new_data redacted.
--   Redacted means zella_erase_redact_json, a new server internal function (no grants): the same JSON shape and keys,
--   keeping ids, times, statuses and kinds; every other value becomes '[removed]', including a sender's or recipient's id.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 2's version 369ffeb0a72ebe6216a1118c2a4fb1a1
-- (-> 5abcb8f485460cf3b5e5f069ba494750) or this file's; zella_erase_redact_json absent or this file's (3b6446d42ed6bf3a7f6574a225824322).
-- Otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: right after sql/zella_erase_customer_export_copies.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged; nobody can call zella_erase_redact_json directly.
-- TESTS: tests/erase_customer_unkeyed_copies/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql restores the function exactly and
-- drops zella_erase_redact_json; run it before follow up 2's rollback. DEPLOY: database only, owner's approval (NN-4).
-- Rules: PRV-5, PRV-7, DB-13, TEN-7, SEC-7, DB-1 to DB-4, QA-3. Owner decision: D-139.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- the JSON redaction helper: absent or exactly this file's version (no grants)
do $zdo$ begin
  if to_regprocedure('public.zella_erase_redact_json(jsonb)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb)'))) <> '3b6446d42ed6bf3a7f6574a225824322' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_redact_json(jsonb) exists with another definition';
  end if;
end $zdo$;
create or replace function public.zella_erase_redact_json(p jsonb)
 returns jsonb
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3: a JSON value with the same shape and keys, keeping only ids, times, statuses and kinds; every
  -- other value becomes '[removed]' (DB-13 style: which field, not what was in it). A sender's or recipient's id is
  -- removed too, since it identifies the person. Used only by zella_erase_customer_records; no grants.
  select case jsonb_typeof(p)
    when 'object' then coalesce((select jsonb_object_agg(e.key,
           case when e.key ~ '^(id|[a-z_]*_id|[a-z_]*_at|status|kind|type|role|channel|direction|source|outcome|field|action|currency|event_type|attempts)$'
                 and e.key !~ '^(sender|from|recipient|to|contact)_id$' and jsonb_typeof(e.value) not in ('object', 'array') then e.value
                else public.zella_erase_redact_json(e.value) end) from jsonb_each(p) e), '{}'::jsonb)
    when 'array' then coalesce((select jsonb_agg(public.zella_erase_redact_json(x.v) order by x.n) from jsonb_array_elements(p) with ordinality x(v, n)), '[]'::jsonb)
    when 'string' then to_jsonb('[removed]'::text)
    when 'number' then to_jsonb('[removed]'::text)
    else p
  end
$function$;
revoke all on function public.zella_erase_redact_json(jsonb) from public, anon, authenticated, service_role;

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('369ffeb0a72ebe6216a1118c2a4fb1a1', '5abcb8f485460cf3b5e5f069ba494750') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('369ffeb0a72ebe6216a1118c2a4fb1a1', '5abcb8f485460cf3b5e5f069ba494750')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('369ffeb0a72ebe6216a1118c2a4fb1a1', '5abcb8f485460cf3b5e5f069ba494750') ? v then
    if (length(d) - length(replace(d, $o$  -- the customer's own rows
$o$, ''))) / length($o$  -- the customer's own rows
$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  -- the customer's own rows
$o$, $n$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
  -- only rows that carry one of the customer's ids are touched; a row with no such id is never guessed at
  declare
    v_all text[]; v_psids text[]; v_events uuid[];
  begin
    v_all := array[p_customer_id::text] || v_calls::text[] || v_convs::text[] || v_appts::text[] || v_records::text[]
      || v_callbacks::text[] || v_charges::text[] || v_spam::text[] || v_emails::text[] || v_plans::text[]
      || array(select id::text from public.sms_messages where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.call_messages where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_requests where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.crm_tasks where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.followup_tasks where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.waitlist_entries where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.quotes where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.message_drafts where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.data_rights_requests where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.lead_submissions where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.knowledge_gaps where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.automation_runs where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_consents where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_relationships where customer_id = p_customer_id and business_id = p_business_id);
    select coalesce(array_agg(external_id), '{}') into v_psids from public.meta_contacts where customer_id = p_customer_id and business_id = p_business_id;
    -- staff alerts and the older notifications: words removed; an alert not yet sent is skipped
    update public.staff_notifications set title = '[removed]', body = null, delivery_error = null,
           delivery_status = case when delivery_status = 'pending' then 'skipped' else delivery_status end,
           sms_status = case when sms_status = 'pending' then 'skipped' else sms_status end
     where business_id = p_business_id and entity_id::text = any (v_all);
    update public.notifications n set title = '[removed]', message = null, metadata = public.zella_erase_redact_json(n.metadata)
     where n.business_id = p_business_id
       and (exists (select 1 from jsonb_each_text(n.metadata) e where e.key ~ '(^id$|_id$)' and e.value = any (v_all))
            or exists (select 1 from unnest(v_all) x where n.action_url like '%' || x || '%'));
    -- events and the workflow runs they started: values removed; an event not yet processed is rejected
    select coalesce(array_agg(e.id), '{}') into v_events from public.automation_events e
     where e.business_id = p_business_id and exists (select 1 from jsonb_each_text(e.payload) k where k.key ~ '(^id$|_id$)' and k.value = any (v_all));
    update public.automation_events set payload = public.zella_erase_redact_json(payload), error_message = null,
           status = case when status = 'received' then 'rejected' else status end
     where id = any (v_events) and business_id = p_business_id;
    update public.workflow_executions set steps = public.zella_erase_redact_json(steps), error_message = null
     where event_id = any (v_events) and business_id = p_business_id;
    update public.meta_events m set payload = public.zella_erase_redact_json(m.payload), last_error = null,
           status = case when m.status = 'pending' then 'ignored' else m.status end
     where m.business_id = p_business_id and (m.payload ->> 'sender_id' = any (v_psids) or m.payload ->> 'from_id' = any (v_psids));
    update public.usage_processing_issues set detail = public.zella_erase_redact_json(detail), last_error = null
     where call_id = any (v_calls) and business_id = p_business_id;
    -- audit records about the customer's rows: who did what and when stay; each value becomes '[removed]' (DB-13)
    update public.audit_logs set old_data = public.zella_erase_redact_json(old_data), new_data = public.zella_erase_redact_json(new_data)
     where business_id = p_business_id and entity_id::text = any (v_all);
  end;

  -- the customer's own rows
$n$);
    if md5(d) <> jsonb_build_object('369ffeb0a72ebe6216a1118c2a4fb1a1', '5abcb8f485460cf3b5e5f069ba494750') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('369ffeb0a72ebe6216a1118c2a4fb1a1', '5abcb8f485460cf3b5e5f069ba494750') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
commit;
