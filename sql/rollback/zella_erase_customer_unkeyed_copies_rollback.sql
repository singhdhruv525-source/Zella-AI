-- Zella Voice: undoes sql/zella_erase_customer_unkeyed_copies.sql exactly: zella_erase_customer_records goes back to
-- follow up 2's version, with its owner and grants, and the four functions it added, the trigger zella_erased_event_final
-- and its function are dropped. No row changes. Refuses
-- (ROLLBACK_DRIFT) if either changed since; safe to run twice. Run it before
-- sql/rollback/zella_erase_customer_export_copies_rollback.sql, with the owner's approval. Rules: DB-4, NN-10.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $zdo$ begin
  if to_regprocedure('public.zella_erase_redact_json(jsonb,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb,text[],text[])'))) <> '7a7e7efc28dda49c2f20de1bf10bbf70' then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_redact_json(jsonb,text[],text[]) changed';
  end if;
  if to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[])'))) <> '2d0876fe91b0ee190ee0c9529fa74105' then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[]) changed';
  end if;
  if to_regprocedure('public.zella_erase_name_words(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_name_words(text)'))) <> 'c990eefc633d811fa435c2b36749bf33' then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_name_words(text) changed';
  end if;
  if to_regprocedure('public.zella_erase_key_is_name(text,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_key_is_name(text,text[],text[])'))) <> '0f8262f27cba5629a1f96d84f8cce922' then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_key_is_name(text,text[],text[]) changed';
  end if;
  if to_regprocedure('public.zella_erased_event_final()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_event_final()'))) <> 'bc2863bd3b701c8e495c0a1b21342cae' then
    raise exception 'ROLLBACK_DRIFT: public.zella_erased_event_final() changed';
  end if;
end $zdo$;
do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', 'f5575f4fa9f8b20cbc0442d0d0318687') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', 'f5575f4fa9f8b20cbc0442d0d0318687')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', 'f5575f4fa9f8b20cbc0442d0d0318687') ? v then
    if (length(d) - length(replace(d, $o$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
  -- only rows that carry one of the customer's ids are touched; a row with no such id is never guessed at
  declare
    v_all text[]; v_ids uuid[]; v_psids text[]; v_events uuid[]; v_names text[]; v_common text[];
  begin
    v_all := array[p_customer_id::text] || v_calls::text[] || v_convs::text[] || v_appts::text[] || v_records::text[]
      || v_callbacks::text[] || array(select id::text from public.callbacks where customer_id is null and call_id = any (v_calls) and business_id = p_business_id)
      || v_charges::text[] || v_spam::text[] || v_emails::text[] || v_plans::text[]
      || array(select id::text from public.sms_messages where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.call_messages where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.customer_requests where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.crm_tasks where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.followup_tasks where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.waitlist_entries where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.quotes where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.message_drafts where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.data_rights_requests where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.lead_submissions where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.knowledge_gaps where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.automation_runs where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_consents where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_relationships where customer_id = p_customer_id and business_id = p_business_id);
    -- the same ids typed, for the uuid columns (staff_notifications.entity_id, audit_logs.entity_id): a typed comparison
    v_ids := v_all::uuid[];
    select coalesce(array_agg(external_id), '{}') into v_psids from public.meta_contacts where customer_id = p_customer_id and business_id = p_business_id;
    -- the person's own names, for a name used as a JSON key (zella_erase_key_is_name): first, last, both together either way
    -- round, the company's whole name (its LLC or Inc left off too) and their Meta name, with each word of three letters or
    -- more of a person's name; v_common: those that are also a word, or the whole, of one of our own table or column names
    select coalesce(array_agg(n.name) filter (where not n.common), '{}'), coalesce(array_agg(n.name) filter (where n.common), '{}')
      into v_names, v_common
      from (select x.name, exists (select 1 from pg_catalog.pg_class k
                                    left join pg_catalog.pg_attribute a on a.attrelid = k.oid and a.attnum > 0 and not a.attisdropped
                                    cross join lateral (values (k.relname::text), (a.attname::text)) o(v)
                                    where k.relnamespace = 'public'::regnamespace and k.relkind in ('r', 'v', 'p')
                                      and (replace(o.v, '_', '') = x.name or x.name = any (string_to_array(o.v, '_')))) as common
              from (select array_to_string(public.zella_erase_name_words(p.v), '') as name
                      from public.customers c
                      cross join lateral (values (c.first_name), (c.last_name), (c.first_name || ' ' || c.last_name), (c.last_name || ' ' || c.first_name),
                                                 (c.company_name), (regexp_replace(c.company_name, '[,[:space:]]+(llc|inc|ltd|corp|co|company)\.?[[:space:]]*$', '', 'i'))) p(v)
                     where c.id = p_customer_id and c.business_id = p_business_id
                    union select array_to_string(public.zella_erase_name_words(m.display_name), '') from public.meta_contacts m
                           where m.customer_id = p_customer_id and m.business_id = p_business_id
                    union select w.v from (select c.first_name || ' ' || coalesce(c.last_name, '') as v from public.customers c where c.id = p_customer_id and c.business_id = p_business_id
                                           union all select m.display_name from public.meta_contacts m where m.customer_id = p_customer_id and m.business_id = p_business_id) f
                           cross join lateral unnest(public.zella_erase_name_words(f.v)) w(v) where length(w.v) >= 3) x
             where length(x.name) >= 2 and x.name ~ '[^0-9]') n;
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
    update public.notifications n set title = '[removed]', message = null, metadata = public.zella_erase_redact_json(n.metadata, v_names, v_common)
     where n.business_id = p_business_id
       -- an id at any depth, under any key or in a list; metadata that is not an object is read without error
       and (exists (select 1 from jsonb_path_query(n.metadata, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all))
            or exists (select 1 from unnest(v_all) x where n.action_url like '%' || x || '%'));
    -- events and the workflow runs they started: values removed; an event not yet processed (received or processing) is rejected
    -- No event of the customer is ever run again, whatever its redacted steps say (the retries read the steps'
    -- statuses, which are '[removed]' now): an event that failed is rejected too, each marked customer_erased; its
    -- failed runs are ended as its running ones are; its open dead letters are dismissed (first, in the order the dead
    -- letter retry locks) and their reason, a copy of the event's error, goes. So zella_retry_event (only a failed
    -- event), zella_admin_run_retry (only a failed run) and zella_retry_dead_letter (only an open one) all refuse it
    select coalesce(array_agg(e.id), '{}') into v_events from public.automation_events e
     where e.business_id = p_business_id
       and exists (select 1 from jsonb_path_query(e.payload, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all));
    update public.automation_dead_letters d set reason = '[removed]',
           status = case when d.status = 'open' then 'dismissed' else d.status end,
           resolved_at = case when d.status = 'open' then now() else d.resolved_at end
     where d.business_id = p_business_id and (d.event_id = any (v_events) or (d.source_table = 'automation_events' and d.source_id = any (v_events)));
    update public.automation_events set payload = public.zella_erase_redact_json(payload, v_names, v_common), error_message = null,
           error_category = case when status in ('received', 'processing', 'failed') then 'customer_erased' else error_category end,
           status = case when status in ('received', 'processing', 'failed') then 'rejected' else status end
     where id = any (v_events) and business_id = p_business_id;
    -- a run still going is ended here, under this row lock (D-232): zella_finish_execution acts only on a running run,
    -- so a late finish waits for the erasure, is then ignored (false) and writes nothing back; a cancelled run is never retried
    -- the step it stopped at and the provider references are whatever the workflow wrote, as the steps are: the step is
    -- cleared and the references redacted (same shape and keys, so which provider was called stays known)
    update public.workflow_executions set steps = public.zella_erase_redact_json(steps, v_names, v_common), error_message = null,
           current_step = null, provider_refs = public.zella_erase_redact_json(provider_refs, v_names, v_common),
           status = case when status in ('running', 'failed') then 'cancelled' else status end,
           error_category = case when status in ('running', 'failed') then 'customer_erased' else error_category end,
           needs_manual = case when status in ('running', 'failed') then false else needs_manual end,
           finished_at = case when status = 'running' then now() else finished_at end
     where event_id = any (v_events) and business_id = p_business_id;
    update public.meta_events m set payload = public.zella_erase_redact_json(m.payload, v_names, v_common), last_error = null,
           status = case when m.status = 'pending' then 'ignored' else m.status end
     where m.business_id = p_business_id and (m.payload ->> 'sender_id' = any (v_psids) or m.payload ->> 'from_id' = any (v_psids));
    update public.usage_processing_issues set detail = public.zella_erase_redact_json(detail, v_names, v_common), last_error = null
     where call_id = any (v_calls) and business_id = p_business_id;
    -- audit records about the customer's rows: who did what and when stay; each value becomes '[removed]' (DB-13)
    -- (the address and browser go too: on a customer link action they are the customer's own)
    update public.audit_logs set old_data = public.zella_erase_redact_json(old_data, v_names, v_common), new_data = public.zella_erase_redact_json(new_data, v_names, v_common),
           ip_address = null, user_agent = null
     where business_id = p_business_id and entity_id = any (v_ids);
  end;

  -- the customer's own rows
$o$, ''))) / length($o$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
  -- only rows that carry one of the customer's ids are touched; a row with no such id is never guessed at
  declare
    v_all text[]; v_ids uuid[]; v_psids text[]; v_events uuid[]; v_names text[]; v_common text[];
  begin
    v_all := array[p_customer_id::text] || v_calls::text[] || v_convs::text[] || v_appts::text[] || v_records::text[]
      || v_callbacks::text[] || array(select id::text from public.callbacks where customer_id is null and call_id = any (v_calls) and business_id = p_business_id)
      || v_charges::text[] || v_spam::text[] || v_emails::text[] || v_plans::text[]
      || array(select id::text from public.sms_messages where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.call_messages where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.customer_requests where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.crm_tasks where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.followup_tasks where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.waitlist_entries where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.quotes where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.message_drafts where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.data_rights_requests where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.lead_submissions where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.knowledge_gaps where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.automation_runs where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_consents where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_relationships where customer_id = p_customer_id and business_id = p_business_id);
    -- the same ids typed, for the uuid columns (staff_notifications.entity_id, audit_logs.entity_id): a typed comparison
    v_ids := v_all::uuid[];
    select coalesce(array_agg(external_id), '{}') into v_psids from public.meta_contacts where customer_id = p_customer_id and business_id = p_business_id;
    -- the person's own names, for a name used as a JSON key (zella_erase_key_is_name): first, last, both together either way
    -- round, the company's whole name (its LLC or Inc left off too) and their Meta name, with each word of three letters or
    -- more of a person's name; v_common: those that are also a word, or the whole, of one of our own table or column names
    select coalesce(array_agg(n.name) filter (where not n.common), '{}'), coalesce(array_agg(n.name) filter (where n.common), '{}')
      into v_names, v_common
      from (select x.name, exists (select 1 from pg_catalog.pg_class k
                                    left join pg_catalog.pg_attribute a on a.attrelid = k.oid and a.attnum > 0 and not a.attisdropped
                                    cross join lateral (values (k.relname::text), (a.attname::text)) o(v)
                                    where k.relnamespace = 'public'::regnamespace and k.relkind in ('r', 'v', 'p')
                                      and (replace(o.v, '_', '') = x.name or x.name = any (string_to_array(o.v, '_')))) as common
              from (select array_to_string(public.zella_erase_name_words(p.v), '') as name
                      from public.customers c
                      cross join lateral (values (c.first_name), (c.last_name), (c.first_name || ' ' || c.last_name), (c.last_name || ' ' || c.first_name),
                                                 (c.company_name), (regexp_replace(c.company_name, '[,[:space:]]+(llc|inc|ltd|corp|co|company)\.?[[:space:]]*$', '', 'i'))) p(v)
                     where c.id = p_customer_id and c.business_id = p_business_id
                    union select array_to_string(public.zella_erase_name_words(m.display_name), '') from public.meta_contacts m
                           where m.customer_id = p_customer_id and m.business_id = p_business_id
                    union select w.v from (select c.first_name || ' ' || coalesce(c.last_name, '') as v from public.customers c where c.id = p_customer_id and c.business_id = p_business_id
                                           union all select m.display_name from public.meta_contacts m where m.customer_id = p_customer_id and m.business_id = p_business_id) f
                           cross join lateral unnest(public.zella_erase_name_words(f.v)) w(v) where length(w.v) >= 3) x
             where length(x.name) >= 2 and x.name ~ '[^0-9]') n;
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
    update public.notifications n set title = '[removed]', message = null, metadata = public.zella_erase_redact_json(n.metadata, v_names, v_common)
     where n.business_id = p_business_id
       -- an id at any depth, under any key or in a list; metadata that is not an object is read without error
       and (exists (select 1 from jsonb_path_query(n.metadata, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all))
            or exists (select 1 from unnest(v_all) x where n.action_url like '%' || x || '%'));
    -- events and the workflow runs they started: values removed; an event not yet processed (received or processing) is rejected
    -- No event of the customer is ever run again, whatever its redacted steps say (the retries read the steps'
    -- statuses, which are '[removed]' now): an event that failed is rejected too, each marked customer_erased; its
    -- failed runs are ended as its running ones are; its open dead letters are dismissed (first, in the order the dead
    -- letter retry locks) and their reason, a copy of the event's error, goes. So zella_retry_event (only a failed
    -- event), zella_admin_run_retry (only a failed run) and zella_retry_dead_letter (only an open one) all refuse it
    select coalesce(array_agg(e.id), '{}') into v_events from public.automation_events e
     where e.business_id = p_business_id
       and exists (select 1 from jsonb_path_query(e.payload, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all));
    update public.automation_dead_letters d set reason = '[removed]',
           status = case when d.status = 'open' then 'dismissed' else d.status end,
           resolved_at = case when d.status = 'open' then now() else d.resolved_at end
     where d.business_id = p_business_id and (d.event_id = any (v_events) or (d.source_table = 'automation_events' and d.source_id = any (v_events)));
    update public.automation_events set payload = public.zella_erase_redact_json(payload, v_names, v_common), error_message = null,
           error_category = case when status in ('received', 'processing', 'failed') then 'customer_erased' else error_category end,
           status = case when status in ('received', 'processing', 'failed') then 'rejected' else status end
     where id = any (v_events) and business_id = p_business_id;
    -- a run still going is ended here, under this row lock (D-232): zella_finish_execution acts only on a running run,
    -- so a late finish waits for the erasure, is then ignored (false) and writes nothing back; a cancelled run is never retried
    -- the step it stopped at and the provider references are whatever the workflow wrote, as the steps are: the step is
    -- cleared and the references redacted (same shape and keys, so which provider was called stays known)
    update public.workflow_executions set steps = public.zella_erase_redact_json(steps, v_names, v_common), error_message = null,
           current_step = null, provider_refs = public.zella_erase_redact_json(provider_refs, v_names, v_common),
           status = case when status in ('running', 'failed') then 'cancelled' else status end,
           error_category = case when status in ('running', 'failed') then 'customer_erased' else error_category end,
           needs_manual = case when status in ('running', 'failed') then false else needs_manual end,
           finished_at = case when status = 'running' then now() else finished_at end
     where event_id = any (v_events) and business_id = p_business_id;
    update public.meta_events m set payload = public.zella_erase_redact_json(m.payload, v_names, v_common), last_error = null,
           status = case when m.status = 'pending' then 'ignored' else m.status end
     where m.business_id = p_business_id and (m.payload ->> 'sender_id' = any (v_psids) or m.payload ->> 'from_id' = any (v_psids));
    update public.usage_processing_issues set detail = public.zella_erase_redact_json(detail, v_names, v_common), last_error = null
     where call_id = any (v_calls) and business_id = p_business_id;
    -- audit records about the customer's rows: who did what and when stay; each value becomes '[removed]' (DB-13)
    -- (the address and browser go too: on a customer link action they are the customer's own)
    update public.audit_logs set old_data = public.zella_erase_redact_json(old_data, v_names, v_common), new_data = public.zella_erase_redact_json(new_data, v_names, v_common),
           ip_address = null, user_agent = null
     where business_id = p_business_id and entity_id = any (v_ids);
  end;

  -- the customer's own rows
$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
  -- only rows that carry one of the customer's ids are touched; a row with no such id is never guessed at
  declare
    v_all text[]; v_ids uuid[]; v_psids text[]; v_events uuid[]; v_names text[]; v_common text[];
  begin
    v_all := array[p_customer_id::text] || v_calls::text[] || v_convs::text[] || v_appts::text[] || v_records::text[]
      || v_callbacks::text[] || array(select id::text from public.callbacks where customer_id is null and call_id = any (v_calls) and business_id = p_business_id)
      || v_charges::text[] || v_spam::text[] || v_emails::text[] || v_plans::text[]
      || array(select id::text from public.sms_messages where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.call_messages where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.customer_requests where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.crm_tasks where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.followup_tasks where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.waitlist_entries where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.quotes where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.message_drafts where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.data_rights_requests where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.lead_submissions where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.knowledge_gaps where (customer_id = p_customer_id or (customer_id is null and call_id = any (v_calls))) and business_id = p_business_id)
      || array(select id::text from public.automation_runs where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_consents where customer_id = p_customer_id and business_id = p_business_id)
      || array(select id::text from public.customer_relationships where customer_id = p_customer_id and business_id = p_business_id);
    -- the same ids typed, for the uuid columns (staff_notifications.entity_id, audit_logs.entity_id): a typed comparison
    v_ids := v_all::uuid[];
    select coalesce(array_agg(external_id), '{}') into v_psids from public.meta_contacts where customer_id = p_customer_id and business_id = p_business_id;
    -- the person's own names, for a name used as a JSON key (zella_erase_key_is_name): first, last, both together either way
    -- round, the company's whole name (its LLC or Inc left off too) and their Meta name, with each word of three letters or
    -- more of a person's name; v_common: those that are also a word, or the whole, of one of our own table or column names
    select coalesce(array_agg(n.name) filter (where not n.common), '{}'), coalesce(array_agg(n.name) filter (where n.common), '{}')
      into v_names, v_common
      from (select x.name, exists (select 1 from pg_catalog.pg_class k
                                    left join pg_catalog.pg_attribute a on a.attrelid = k.oid and a.attnum > 0 and not a.attisdropped
                                    cross join lateral (values (k.relname::text), (a.attname::text)) o(v)
                                    where k.relnamespace = 'public'::regnamespace and k.relkind in ('r', 'v', 'p')
                                      and (replace(o.v, '_', '') = x.name or x.name = any (string_to_array(o.v, '_')))) as common
              from (select array_to_string(public.zella_erase_name_words(p.v), '') as name
                      from public.customers c
                      cross join lateral (values (c.first_name), (c.last_name), (c.first_name || ' ' || c.last_name), (c.last_name || ' ' || c.first_name),
                                                 (c.company_name), (regexp_replace(c.company_name, '[,[:space:]]+(llc|inc|ltd|corp|co|company)\.?[[:space:]]*$', '', 'i'))) p(v)
                     where c.id = p_customer_id and c.business_id = p_business_id
                    union select array_to_string(public.zella_erase_name_words(m.display_name), '') from public.meta_contacts m
                           where m.customer_id = p_customer_id and m.business_id = p_business_id
                    union select w.v from (select c.first_name || ' ' || coalesce(c.last_name, '') as v from public.customers c where c.id = p_customer_id and c.business_id = p_business_id
                                           union all select m.display_name from public.meta_contacts m where m.customer_id = p_customer_id and m.business_id = p_business_id) f
                           cross join lateral unnest(public.zella_erase_name_words(f.v)) w(v) where length(w.v) >= 3) x
             where length(x.name) >= 2 and x.name ~ '[^0-9]') n;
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
    update public.notifications n set title = '[removed]', message = null, metadata = public.zella_erase_redact_json(n.metadata, v_names, v_common)
     where n.business_id = p_business_id
       -- an id at any depth, under any key or in a list; metadata that is not an object is read without error
       and (exists (select 1 from jsonb_path_query(n.metadata, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all))
            or exists (select 1 from unnest(v_all) x where n.action_url like '%' || x || '%'));
    -- events and the workflow runs they started: values removed; an event not yet processed (received or processing) is rejected
    -- No event of the customer is ever run again, whatever its redacted steps say (the retries read the steps'
    -- statuses, which are '[removed]' now): an event that failed is rejected too, each marked customer_erased; its
    -- failed runs are ended as its running ones are; its open dead letters are dismissed (first, in the order the dead
    -- letter retry locks) and their reason, a copy of the event's error, goes. So zella_retry_event (only a failed
    -- event), zella_admin_run_retry (only a failed run) and zella_retry_dead_letter (only an open one) all refuse it
    select coalesce(array_agg(e.id), '{}') into v_events from public.automation_events e
     where e.business_id = p_business_id
       and exists (select 1 from jsonb_path_query(e.payload, 'strict $.** ? (@.type() == "string")') t where t #>> '{}' = any (v_all));
    update public.automation_dead_letters d set reason = '[removed]',
           status = case when d.status = 'open' then 'dismissed' else d.status end,
           resolved_at = case when d.status = 'open' then now() else d.resolved_at end
     where d.business_id = p_business_id and (d.event_id = any (v_events) or (d.source_table = 'automation_events' and d.source_id = any (v_events)));
    update public.automation_events set payload = public.zella_erase_redact_json(payload, v_names, v_common), error_message = null,
           error_category = case when status in ('received', 'processing', 'failed') then 'customer_erased' else error_category end,
           status = case when status in ('received', 'processing', 'failed') then 'rejected' else status end
     where id = any (v_events) and business_id = p_business_id;
    -- a run still going is ended here, under this row lock (D-232): zella_finish_execution acts only on a running run,
    -- so a late finish waits for the erasure, is then ignored (false) and writes nothing back; a cancelled run is never retried
    -- the step it stopped at and the provider references are whatever the workflow wrote, as the steps are: the step is
    -- cleared and the references redacted (same shape and keys, so which provider was called stays known)
    update public.workflow_executions set steps = public.zella_erase_redact_json(steps, v_names, v_common), error_message = null,
           current_step = null, provider_refs = public.zella_erase_redact_json(provider_refs, v_names, v_common),
           status = case when status in ('running', 'failed') then 'cancelled' else status end,
           error_category = case when status in ('running', 'failed') then 'customer_erased' else error_category end,
           needs_manual = case when status in ('running', 'failed') then false else needs_manual end,
           finished_at = case when status = 'running' then now() else finished_at end
     where event_id = any (v_events) and business_id = p_business_id;
    update public.meta_events m set payload = public.zella_erase_redact_json(m.payload, v_names, v_common), last_error = null,
           status = case when m.status = 'pending' then 'ignored' else m.status end
     where m.business_id = p_business_id and (m.payload ->> 'sender_id' = any (v_psids) or m.payload ->> 'from_id' = any (v_psids));
    update public.usage_processing_issues set detail = public.zella_erase_redact_json(detail, v_names, v_common), last_error = null
     where call_id = any (v_calls) and business_id = p_business_id;
    -- audit records about the customer's rows: who did what and when stay; each value becomes '[removed]' (DB-13)
    -- (the address and browser go too: on a customer link action they are the customer's own)
    update public.audit_logs set old_data = public.zella_erase_redact_json(old_data, v_names, v_common), new_data = public.zella_erase_redact_json(new_data, v_names, v_common),
           ip_address = null, user_agent = null
     where business_id = p_business_id and entity_id = any (v_ids);
  end;

  -- the customer's own rows
$o$, $n$  -- the customer's own rows
$n$);
    if md5(d) <> jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', 'f5575f4fa9f8b20cbc0442d0d0318687') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('c163796f071d51cfebe9b034f095f7ed', 'f5575f4fa9f8b20cbc0442d0d0318687') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
set local client_min_messages = warning;
-- the trigger that keeps an event the erasure ended as it is, and its function. Events ended in between stay ended
-- (rejected, customer_erased, their failed runs cancelled, their dead letters dismissed)
drop trigger if exists zella_erased_event_final on public.automation_events;
drop function if exists public.zella_erased_event_final();
drop function if exists public.zella_erase_redact_json(jsonb, text[], text[]), public.zella_erase_redact_json(jsonb, boolean, boolean, text[], text[]),
  public.zella_erase_key_is_name(text, text[], text[]), public.zella_erase_name_words(text);
commit;
