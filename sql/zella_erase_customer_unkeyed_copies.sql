-- Zella Voice: erasing a customer also redacts the copies of them in tables with no customer key (owner decision D-139,
-- follow up 3; PRV-5). Stacked on sql/zella_erase_customer_export_copies.sql (follow up 2).
--
-- PURPOSE: some tables hold a customer's words or numbers without a customer_id: staff alerts, the older notifications,
-- event payloads, workflow run steps, Meta events, usage problems and audit records. #686 left them.
-- WHAT (zella_erase_customer_records, first, in the erasing business only): a row is touched only when it carries one of
-- the customer's ids (the customer, their calls, conversations, appointments, records, callbacks, charges, messages,
-- requests, tasks and the like); a row with no such id is never guessed at (listed in docs/admin/DEPLOY_ORDER.md).
--   - staff_notifications (by entity_id): title '[removed]', body cleared; an alert not yet sent is skipped. The staff
--     texts zella_claim_staff_sms copied from those alerts (sms_messages, no customer id, dedupe key
--     'staffsms:<alert id>:...'): text '[removed]', a queued one blocked.
--   - notifications (by an id at any depth of metadata, under any key or in a list, or in action_url): title '[removed]', message cleared, metadata
--     redacted. Metadata that is not an object is read without error.
--   - automation_events (by an id at any depth of the payload, under any key or in a list): payload redacted; an event not yet processed
--     (received, or processing: a claim a worker left is never reclaimed) is rejected; and the workflow_executions those
--     events started: steps redacted, error_message cleared; a run still going is ended (status cancelled, error_category
--     customer_erased) under its row lock, so a late zella_finish_execution waits, then finds it no longer running and
--     is ignored (false): nothing is written back (D-232; tests/erase_customer_unkeyed_copies/race.sh).
--   - meta_events (by the customer's Meta sender id, read from meta_contacts before #686's erasure replaces it):
--     payload redacted; a pending one is ignored.
--   - usage_processing_issues (by call_id): detail redacted, last_error cleared.
--   - audit_logs (by entity_id): user_id, action, entity, created_at kept; old_data and new_data redacted; ip_address
--     and user_agent cleared (on a customer link action they are the customer's own).
--   Redacted means zella_erase_redact_json, a new server internal function (no grants): the same JSON shape and keys,
--   keeping only ids whose value is a UUID and times whose value is an ISO date and time; every other value (text,
--   number, true/false, statuses and kinds included: a JSON payload doesn't guarantee what they hold) becomes
--   '[removed]', including a sender's or recipient's id, also when the person is named only by a key around it
--     ({"sender": {"id": ...}}), at any depth (CodeAnt on #696). A key that is itself a detail (an email, a number) goes too.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 2's version 7b92ddf1dc7b981f1dca26a1c505794f
-- (-> 6d530a85b61c04c850f4d0ce534a69f6) or this file's; zella_erase_redact_json absent or this file's (9130de92c69a64e0c851e566f93c1162),
-- and zella_erase_redact_json(jsonb,boolean,boolean) absent or this file's (ab9fa091c063309aad52690b02795caa).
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
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb)'))) <> '9130de92c69a64e0c851e566f93c1162' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_redact_json(jsonb) exists with another definition';
  end if;
  if to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean)'))) <> 'ab9fa091c063309aad52690b02795caa' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_redact_json(jsonb,boolean,boolean) exists with another definition';
  end if;
end $zdo$;
create or replace function public.zella_erase_redact_json(p jsonb, p_person boolean, p_birth boolean)
 returns jsonb
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3: a JSON value with the same shape and keys. Kept only where the value itself is checked safe:
  -- an id (key "id" or "*_id") whose value is a UUID, and a time (key "*_at") whose value is an ISO date and time.
  -- Every other value (text, number, true/false; statuses and kinds too, since a JSON payload doesn't guarantee what
  -- they hold) becomes '[removed]' (DB-13 style: which field, not what was in it). A sender's, recipient's or
  -- contact's id is removed too, under any key that names one (sender_customer_id, from_contact_id; CodeAnt on #696),
  -- and a caller's, participant's or author's, plural words too (reviewer on #696), since it identifies the person;
  -- a time must have its time of day (a date alone is removed), and one under a key naming a birth (birth_at, dob_at)
  -- is removed whatever it holds (a word starting with birth, born or dob).
  -- What a key names counts for everything inside it (CodeAnt on #696): p_person and p_birth say that a key around p
  -- named a person or a birth, at any depth, through lists and in any spelling ({"sender": {"id": ...}},
  -- {"messageSender": {"user": {"id": ...}}}, {"participants": [{"id": ...}]}). An object that says itself that it is one
  -- ({"role": "caller", "id": ...}) counts too. A key that is itself a detail (an email address, a number, an id, words)
  -- becomes '[removed n]'. Used only by zella_erase_redact_json(jsonb); no grants.
  select case jsonb_typeof(p)
    when 'object' then coalesce((select jsonb_object_agg(
           case when e.key ~ '[@[:space:]]' or e.key ~ '([0-9][^0-9]*){7}' or e.key ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
                then '[removed ' || e.n || ']' else e.key end,
           case when jsonb_typeof(e.value) = 'string'
                 and ((e.key ~ '^(id|[a-z_]*_id)$' and not c.person
                       and e.value #>> '{}' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
                   or (e.key ~ '^[a-z_]*_at$' and not c.birth
                       and e.value #>> '{}' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?(Z|[+-][0-9]{2}(:?[0-9]{2})?)?$'))
                then e.value
                else public.zella_erase_redact_json(e.value, c.person, c.birth) end)
        from jsonb_each(p) with ordinality e(key, value, n)
        cross join lateral (select '_' || regexp_replace(lower(regexp_replace(e.key, '([a-z0-9])([A-Z])', '\1_\2', 'g')), '[^a-z]+', '_', 'g') || '_' as words) k
        cross join lateral (select p_person or k.words ~ '_(senders?|from|recipients?|to|contacts?|callers?|participants?|authors?)_'
                                or exists (select 1 from jsonb_each(p) s where jsonb_typeof(s.value) = 'string' and s.key ~* '^(role|type|kind|name|party|field)$'
                                            and s.value #>> '{}' ~* '^(senders?|from|recipients?|to|contacts?|callers?|participants?|authors?)$') as person,
                                   p_birth or k.words ~ '_(birth[a-z]*|born|dob)_' as birth) c), '{}'::jsonb)
    when 'array' then coalesce((select jsonb_agg(public.zella_erase_redact_json(x.v, p_person, p_birth) order by x.n) from jsonb_array_elements(p) with ordinality x(v, n)), '[]'::jsonb)
    when 'string' then to_jsonb('[removed]'::text)
    when 'number' then to_jsonb('[removed]'::text)
    when 'boolean' then to_jsonb('[removed]'::text)
    else p
  end
$function$;
create or replace function public.zella_erase_redact_json(p jsonb)
 returns jsonb
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3: a whole JSON value redacted (the rules: zella_erase_redact_json(jsonb, boolean, boolean)).
  -- Used only by zella_erase_customer_records; no grants
  select public.zella_erase_redact_json(p, false, false)
$function$;
revoke all on function public.zella_erase_redact_json(jsonb), public.zella_erase_redact_json(jsonb, boolean, boolean) from public, anon, authenticated, service_role;

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('7b92ddf1dc7b981f1dca26a1c505794f', '6d530a85b61c04c850f4d0ce534a69f6') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('7b92ddf1dc7b981f1dca26a1c505794f', '6d530a85b61c04c850f4d0ce534a69f6')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('7b92ddf1dc7b981f1dca26a1c505794f', '6d530a85b61c04c850f4d0ce534a69f6') ? v then
    if (length(d) - length(replace(d, $o$  -- the customer's own rows
$o$, ''))) / length($o$  -- the customer's own rows
$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  -- the customer's own rows
$o$, $n$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
  -- only rows that carry one of the customer's ids are touched; a row with no such id is never guessed at
  declare
    v_all text[]; v_ids uuid[]; v_psids text[]; v_events uuid[];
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
    -- the same ids typed, for the uuid columns (staff_notifications.entity_id, audit_logs.entity_id): a typed comparison
    v_ids := v_all::uuid[];
    select coalesce(array_agg(external_id), '{}') into v_psids from public.meta_contacts where customer_id = p_customer_id and business_id = p_business_id;
    -- staff alerts and the older notifications: words removed; an alert not yet sent is skipped
    -- and the staff texts zella_claim_staff_sms copied from them (sms_messages with no customer id, tied by their
    -- dedupe key 'staffsms:<alert id>:<member>'): words removed, a text still queued is blocked
    with alerts as (
      update public.staff_notifications set title = '[removed]', body = null, delivery_error = null,
             delivery_status = case when delivery_status = 'pending' then 'skipped' else delivery_status end,
             sms_status = case when sms_status = 'pending' then 'skipped' else sms_status end
       where business_id = p_business_id and entity_id = any (v_ids)
      returning id)
    update public.sms_messages s set message_body = '[removed]', status = case when s.status = 'queued' then 'blocked' else s.status end
      from alerts
     where s.business_id = p_business_id and s.customer_id is null and s.metadata ->> 'staff_alert' = 'true'
       and s.metadata ->> 'dedupe_key' like 'staffsms:' || alerts.id::text || ':%';
    update public.notifications n set title = '[removed]', message = null, metadata = public.zella_erase_redact_json(n.metadata)
     where n.business_id = p_business_id
       -- an id at any depth, under any key or in a list; metadata that is not an object is read without error
       and (exists (select 1 from jsonb_path_query(n.metadata, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all))
            or exists (select 1 from unnest(v_all) x where n.action_url like '%' || x || '%'));
    -- events and the workflow runs they started: values removed; an event not yet processed (received or processing) is rejected
    select coalesce(array_agg(e.id), '{}') into v_events from public.automation_events e
     where e.business_id = p_business_id
       and exists (select 1 from jsonb_path_query(e.payload, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all));
    update public.automation_events set payload = public.zella_erase_redact_json(payload), error_message = null,
           status = case when status in ('received', 'processing') then 'rejected' else status end
     where id = any (v_events) and business_id = p_business_id;
    -- a run still going is ended here, under this row lock (D-232): zella_finish_execution acts only on a running run,
    -- so a late finish waits for the erasure, is then ignored (false) and writes nothing back; a cancelled run is never retried
    update public.workflow_executions set steps = public.zella_erase_redact_json(steps), error_message = null,
           status = case when status = 'running' then 'cancelled' else status end,
           error_category = case when status = 'running' then 'customer_erased' else error_category end,
           finished_at = case when status = 'running' then now() else finished_at end
     where event_id = any (v_events) and business_id = p_business_id;
    update public.meta_events m set payload = public.zella_erase_redact_json(m.payload), last_error = null,
           status = case when m.status = 'pending' then 'ignored' else m.status end
     where m.business_id = p_business_id and (m.payload ->> 'sender_id' = any (v_psids) or m.payload ->> 'from_id' = any (v_psids));
    update public.usage_processing_issues set detail = public.zella_erase_redact_json(detail), last_error = null
     where call_id = any (v_calls) and business_id = p_business_id;
    -- audit records about the customer's rows: who did what and when stay; each value becomes '[removed]' (DB-13)
    -- (the address and browser go too: on a customer link action they are the customer's own)
    update public.audit_logs set old_data = public.zella_erase_redact_json(old_data), new_data = public.zella_erase_redact_json(new_data),
           ip_address = null, user_agent = null
     where business_id = p_business_id and entity_id = any (v_ids);
  end;

  -- the customer's own rows
$n$);
    if md5(d) <> jsonb_build_object('7b92ddf1dc7b981f1dca26a1c505794f', '6d530a85b61c04c850f4d0ce534a69f6') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('7b92ddf1dc7b981f1dca26a1c505794f', '6d530a85b61c04c850f4d0ce534a69f6') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
commit;
