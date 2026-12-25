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
--     events started: steps and provider_refs redacted, current_step and error_message cleared (the step and the
--     references are whatever the workflow wrote, as the steps are; review of 25 Dec 2026); a run still going is ended (status cancelled, error_category
--     customer_erased) under its row lock, so a late zella_finish_execution waits, then finds it no longer running and
--     is ignored (false): nothing is written back (D-232; tests/erase_customer_unkeyed_copies/race.sh).
--     No event of the customer is ever run again (review of 25 Dec 2026): with the steps redacted, the retries' check
--     "a step already succeeded" counted none, so a failed event whose run had already sent a text could be sent back.
--     An event that failed is rejected too, each rejected one marked customer_erased; its failed runs are ended as its
--     running ones are (cancelled, customer_erased, needs_manual off); its automation_dead_letters lose their reason (a
--     copy of the event's error) and the open ones are dismissed. So each way back refuses it by its own first check:
--     zella_retry_event (only a failed event), zella_admin_run_retry (only a failed run), zella_retry_dead_letter (only
--     an open one); zella_claim_events never takes a rejected event (tests/erase_customer_unkeyed_copies/retry.sql).
--     And such an event stays as it is: new trigger zella_erased_event_final (before update on automation_events, only
--     for an event that is rejected and customer_erased) refuses a change of its status with NOT_RETRYABLE, so a retry
--     that read the event before the erasure and waited for its lock is refused too (race.sh, retry during).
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
--     So does a key that is, or holds as whole words, the person's own name: first, last, both, the company or the Meta
--     name, whatever the case, accents or spacing (CodeAnt on #696, 23 Dec 2026: {"Maria": ...} was kept word for word).
--     A name that is also a word of our own table or column names (Price, Page) goes only when the key does not start with
--     a small letter, as our own keys do: "Price" goes, "price" and "price_note" stay. "zeldas" is not Zelda.
-- VERSION GUARD (DB-3): zella_erase_customer_records must be follow up 2's version f5575f4fa9f8b20cbc0442d0d0318687
-- (-> c163796f071d51cfebe9b034f095f7ed) or this file's; each of the four new functions absent or this file's: zella_erase_redact_json
-- (jsonb,text[],text[]) 7a7e7efc28dda49c2f20de1bf10bbf70 and (jsonb,boolean,boolean,text[],text[]) 2d0876fe91b0ee190ee0c9529fa74105,
-- zella_erase_name_words c990eefc633d811fa435c2b36749bf33, zella_erase_key_is_name 0f8262f27cba5629a1f96d84f8cce922;
-- the trigger function zella_erased_event_final absent or this file's (bc2863bd3b701c8e495c0a1b21342cae).
-- Otherwise VERSION_MISMATCH and nothing changes.
-- ORDER: right after sql/zella_erase_customer_export_copies.sql. Runs at read committed only, after the schema change
-- lock. SAFE TO RUN TWICE (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged; nobody can call the new functions directly.
-- TESTS: tests/erase_customer_unkeyed_copies/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql restores the function exactly and
-- drops the four new functions; run it before follow up 2's rollback. DEPLOY: database only, owner's approval (NN-4).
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
  if to_regprocedure('public.zella_erase_redact_json(jsonb,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb,text[],text[])'))) <> '7a7e7efc28dda49c2f20de1bf10bbf70' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_redact_json(jsonb,text[],text[]) exists with another definition';
  end if;
  if to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[])'))) <> '2d0876fe91b0ee190ee0c9529fa74105' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_redact_json(jsonb,boolean,boolean,text[],text[]) exists with another definition';
  end if;
  if to_regprocedure('public.zella_erase_name_words(text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_name_words(text)'))) <> 'c990eefc633d811fa435c2b36749bf33' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_name_words(text) exists with another definition';
  end if;
  if to_regprocedure('public.zella_erase_key_is_name(text,text[],text[])') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erase_key_is_name(text,text[],text[])'))) <> '0f8262f27cba5629a1f96d84f8cce922' then
    raise exception 'VERSION_MISMATCH: public.zella_erase_key_is_name(text,text[],text[]) exists with another definition';
  end if;
end $zdo$;
create or replace function public.zella_erase_name_words(p text)
 returns text[]
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3 (CodeAnt on #696): the words of a name or a JSON key, compared whatever the case, accents or spacing:
  -- accents taken off, split at a small letter before a capital, between letters and digits and at anything else, in
  -- lower case ("JoseDiaz_2" is jose, diaz, 2; "O'Brien" is o, brien). No grants.
  select coalesce(array_agg(w.v order by w.n) filter (where w.v <> ''), '{}')
    from regexp_split_to_table(lower(regexp_replace(regexp_replace(
           regexp_replace(normalize(p, NFKD), '[\u0300-\u036f]', '', 'g'),
           '([a-z])([A-Z])', '\1 \2', 'g'), '([0-9])(?=[^0-9])|([^0-9])(?=[0-9])', '\1\2 ', 'g')),
         '[\u0001-\u002f\u003a-\u0040\u005b-\u0060\u007b-\u00bf\u2000-\u206f]+') with ordinality w(v, n)
$function$;
create or replace function public.zella_erase_key_is_name(p_key text, p_names text[], p_common text[])
 returns boolean
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3 (CodeAnt on #696): true when a JSON key is, or holds as whole words, one of the erased person's own names
  -- (zella_erase_name_words, joined: "ZELDA", "zelda_notes" and "notesForZelda" for zelda; never "zeldas"). A name in
  -- p_common is also a word of the product's own table and column names: it counts only when the key starts otherwise than
  -- the product's own keys do, with a small letter ("Price" and "PRICE" go; "price" and "price_note" stay, and say nothing
  -- about anyone: the value is removed either way). No grants.
  select cardinality(p_names) + cardinality(p_common) > 0 and exists (
    select 1 from (select public.zella_erase_name_words(p_key) as w) k
      cross join lateral generate_series(1, least(cardinality(k.w), 40)) i
      cross join lateral generate_series(i, least(cardinality(k.w), i + 11)) j
      cross join lateral (select array_to_string(k.w[i:j], '') as part) x
     where x.part = any (p_names) or (x.part = any (p_common) and p_key !~ '^[a-z]'))
$function$;
create or replace function public.zella_erase_redact_json(p jsonb, p_person boolean, p_birth boolean, p_names text[], p_common text[])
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
  -- becomes '[removed n]', and so does one that is or holds the person's own name (p_names, p_common:
  -- zella_erase_key_is_name; CodeAnt on #696). Used only by zella_erase_redact_json(jsonb, text[], text[]); no grants.
  select case jsonb_typeof(p)
    when 'object' then coalesce((select jsonb_object_agg(
           case when e.key ~ '[@[:space:]]' or e.key ~ '([0-9][^0-9]*){7}' or e.key ~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
                  or public.zella_erase_key_is_name(e.key, p_names, p_common)
                then '[removed ' || e.n || ']' else e.key end,
           case when jsonb_typeof(e.value) = 'string'
                 and ((e.key ~ '^(id|[a-z_]*_id)$' and not c.person
                       and e.value #>> '{}' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
                   or (e.key ~ '^[a-z_]*_at$' and not c.birth
                       and e.value #>> '{}' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]+)?)?(Z|[+-][0-9]{2}(:?[0-9]{2})?)?$'))
                then e.value
                else public.zella_erase_redact_json(e.value, c.person, c.birth, p_names, p_common) end)
        from jsonb_each(p) with ordinality e(key, value, n)
        cross join lateral (select '_' || regexp_replace(lower(regexp_replace(e.key, '([a-z0-9])([A-Z])', '\1_\2', 'g')), '[^a-z]+', '_', 'g') || '_' as words) k
        cross join lateral (select p_person or k.words ~ '_(senders?|from|recipients?|to|contacts?|callers?|participants?|authors?)_'
                                or exists (select 1 from jsonb_each(p) s where jsonb_typeof(s.value) = 'string' and s.key ~* '^(role|type|kind|name|party|field)$'
                                            and s.value #>> '{}' ~* '^(senders?|from|recipients?|to|contacts?|callers?|participants?|authors?)$') as person,
                                   p_birth or k.words ~ '_(birth[a-z]*|born|dob)_' as birth) c), '{}'::jsonb)
    when 'array' then coalesce((select jsonb_agg(public.zella_erase_redact_json(x.v, p_person, p_birth, p_names, p_common) order by x.n) from jsonb_array_elements(p) with ordinality x(v, n)), '[]'::jsonb)
    when 'string' then to_jsonb('[removed]'::text)
    when 'number' then to_jsonb('[removed]'::text)
    when 'boolean' then to_jsonb('[removed]'::text)
    else p
  end
$function$;
create or replace function public.zella_erase_redact_json(p jsonb, p_names text[] default '{}'::text[], p_common text[] default '{}'::text[])
 returns jsonb
 language sql
 immutable strict
 set search_path to ''
as $function$
  -- D-139 follow up 3: a whole JSON value redacted (the rules: zella_erase_redact_json(jsonb, boolean, boolean, text[], text[])).
  -- Used only by zella_erase_customer_records; no grants
  select public.zella_erase_redact_json(p, false, false, p_names, p_common)
$function$;
revoke all on function public.zella_erase_redact_json(jsonb, text[], text[]), public.zella_erase_redact_json(jsonb, boolean, boolean, text[], text[]),
  public.zella_erase_name_words(text), public.zella_erase_key_is_name(text, text[], text[]) from public, anon, authenticated, service_role;

do $zdo$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', 'c163796f071d51cfebe9b034f095f7ed') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', 'c163796f071d51cfebe9b034f095f7ed')) k where k.value = v)) then
    raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', 'c163796f071d51cfebe9b034f095f7ed') ? v then
    if (length(d) - length(replace(d, $o$  -- the customer's own rows
$o$, ''))) / length($o$  -- the customer's own rows
$o$) <> 1 then raise exception 'VERSION_MISMATCH: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  -- the customer's own rows
$o$, $n$  -- copies in tables with no customer key (D-139 follow up 3), done first, while the customer's Meta ids still exist:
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
$n$);
    if md5(d) <> jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', 'c163796f071d51cfebe9b034f095f7ed') ->> v then raise exception 'VERSION_MISMATCH: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('f5575f4fa9f8b20cbc0442d0d0318687', 'c163796f071d51cfebe9b034f095f7ed') ->> v then raise exception 'VERSION_MISMATCH: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
end $zdo$;
-- An event the erasure ended stays ended (review of 25 Dec 2026): a retry that read the event before the erasure and
-- then waited for its row lock would otherwise put the rejected event back (zella_admin_run_retry also takes a
-- rejected event). The function: absent or exactly this file's version
do $$ begin
  if to_regprocedure('public.zella_erased_event_final()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_erased_event_final()'))) <> 'bc2863bd3b701c8e495c0a1b21342cae' then
    raise exception 'VERSION_MISMATCH: public.zella_erased_event_final() exists with another definition';
  end if;
end $$;
create or replace function public.zella_erased_event_final()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
-- D-139 follow up 3, D-232: an event the customer erasure ended (rejected, customer_erased) never changes its status
-- again, whoever asks: an admin's retry, a dead letter retry, a worker. A BEFORE UPDATE trigger runs after the row
-- lock, so a retry that waited for the erasure is refused here, in words the admin page shows as they are. The
-- trigger fires only for such an event (its WHEN), so no other event pays for it.
begin
  raise exception 'NOT_RETRYABLE: This event is about a customer who was erased, so it is never run again.';
end
$function$;
revoke all on function public.zella_erased_event_final() from public, anon, authenticated, service_role;
drop trigger if exists zella_erased_event_final on public.automation_events;
create trigger zella_erased_event_final before update on public.automation_events
  for each row when (old.status = 'rejected' and old.error_category = 'customer_erased'
                     and (new.status is distinct from old.status or new.error_category is distinct from old.error_category))
  execute function public.zella_erased_event_final();
commit;
