-- Zella Voice: every customer text is sent from the business's own Zella Voice number, never from the shared platform
-- number (owner decision D1, 1 Dec 2026; docs/admin/ADMIN_GAPS.md #2; COM-11, NN-8, AUT-4). Map of the whole path:
-- docs/admin/TEXTING_SENDER.md.
-- Before: zella_prepare_sms returned "from" = the platform setting sms_from_number for every business, so every
-- business's customers got texts from one shared number, and a STOP to that number could not be tied to one business.
-- Now:
--   - zella_text_sender(p_business_id): the business's own sender. Its oldest active number in business_phone_numbers
--     (there is no locations table yet: E8, multi-location is not sold at launch), and only when its texting
--     registration (texting_registrations, sql/zella_texting_registration.sql) is approved. Otherwise no sender and a
--     reason: no_own_number, or texting_registration_not_approved.
--   - zella_prepare_sms: picks that sender in the database at prepare time. A customer text for a business without
--     one is refused with that reason; the n8n workers already turn a refusal into "skipped" with the reason kept on
--     the reminder (error) or follow-up task (outcome), visible (AUT-4). It is never sent from the shared number.
--     Everything else is exactly sql/zella_contact_window.sql's version (messaging safety order, below).
--   - zella_log_outbound_sms (the last database step before the provider, the dispatch boundary): a live text
--     ('queued') is refused unless "from" is still the business's own sender and its registration still approved;
--     the claimed reminder or task named in p_meta is finished as skipped with the reason, and the answer is
--     {duplicate: true, status: 'blocked'} so that every version of the n8n worker stops without sending. An earlier
--     row with the same dedupe key is still answered as before (never a second send); calls with one key run one at
--     a time and the row is locked while it is checked, so a failed text is requeued only after the same checks, and
--     with the sender it now goes from. Dry runs and blocked rows are logged as before.
--   - zella_text_item_finish(p_business_id, p_meta, p_hold, p_reason): server only. Finishes the claimed reminder
--     (p_meta.reminder_id) or follow-up task (p_meta.task_id) of that business: skipped with the reason, or held
--     (back to pending in 15 minutes, the claim's attempt given back, the reason kept) for
--     sql/zella_texting_range_guard.sql.
-- Unchanged: texts to a business's own team (zella_claim_staff_sms: owner and staff alerts, marked staff_alert) still
-- use the platform number sms_from_number; it is now for Zella Voice alerts only.
-- Who can do what after it: only the server (service_role) runs any of these, as before.
-- Live effect: until a business has an active own number AND an approved registration, its customer texts are
-- skipped (in dry run too). texting_registrations starts empty, so that is every business until an admin records an
-- approval. Texting is off in production (sms_live false), so no real text stops today; dry-run records become skips.
-- Messaging safety order (owner approval, 4 Dec 2026): sql/zella_live_switches.sql (message only) and
-- sql/zella_contact_window.sql (contact hours) change zella_prepare_sms first, in that order, and this file goes on
-- top. Its zella_prepare_sms is contact window's version with only the sender changed: message only still refuses
-- before the plan gate, opt-out and do not contact still refuse (no_consent), a marketing text outside its window is
-- still refused with 'outside_contact_hours' and its retry_at, and the live switch (sms_live) still decides 'live'.
-- Guarded: zella_prepare_sms must be contact window's version (archived for the rollback in zella_function_archive)
-- or this file's; production's or live switches' version stops it with VERSION_MISMATCH naming the file to apply
-- first. zella_log_outbound_sms must be production's version (archived) or this file's (neither earlier file changes
-- it). Owner decision D-258 (7 Dec 2026): #727 (sql/zella_sms_stop_line.sql) goes first, so each may also be #727's
-- version (zella_prepare_sms 57a87a76 on contact window's, zella_log_outbound_sms e33b6272 on production's); this file
-- then makes its change by exact edits, archives what it found, and checks the result: b99cfa39 and e0da1b39, exactly
-- what #727 makes of this file's own versions, so the stop line and the log's fit stay. Exact pairs both ways. New functions absent or this file's; texting_registrations must exist. Otherwise VERSION_MISMATCH and nothing
-- changes. Safe to run twice. Needs the owner's approval before it is applied. Tests also:
-- tests/messaging_safety_order/run.sh.
-- Verify: select public.zella_text_sender(id) from public.businesses limit 5;
-- Rollback: sql/rollback/zella_texting_sender_rollback.sql. Tests: tests/texting_sender/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed (the
-- messaging safety order: contact window's rollback and the texting sender's apply never pass their checks together)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; d text;
begin
  if to_regclass('public.texting_registrations') is null or to_regclass('public.zella_function_archive') is null
     or to_regclass('public.business_phone_numbers') is null then
    raise exception 'VERSION_MISMATCH: texting_registrations (sql/zella_texting_registration.sql) or zella_function_archive is missing';
  end if;
  -- messaging safety order: zella_prepare_sms must be sql/zella_contact_window.sql's version (on sql/zella_live_switches.sql's)
  d := pg_get_functiondef(to_regprocedure('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'));
  if md5(d) = '8d7704f5f3400e7242fe00caede48b90' then
    raise exception 'VERSION_MISMATCH: zella_prepare_sms is production''s version (apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first)';
  elsif md5(d) = 'd4d29b8c4ae326b01873024e20180de1' then
    raise exception 'VERSION_MISMATCH: zella_prepare_sms is sql/zella_live_switches.sql''s version (apply sql/zella_contact_window.sql first)';
  elsif md5(d) = 'a5e0c67e3eb9bcaa1ad88f13380860f0' then
    raise exception 'VERSION_MISMATCH: zella_prepare_sms is #727''s on production''s version (apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first)';
  elsif md5(d) = '4724dbb5adca331d7074fdfdd2b59f17' then
    raise exception 'VERSION_MISMATCH: zella_prepare_sms is #727''s on sql/zella_live_switches.sql''s version (apply sql/zella_contact_window.sql first)';
  end if;
  -- exact pairs (owner decision D-258, 7 Dec 2026): the n-th version found becomes the n-th result. Contact window's
  -- zella_prepare_sms and production's zella_log_outbound_sms, or #727's (sql/zella_sms_stop_line.sql) on them, which
  -- becomes exactly what #727 makes of this file's own versions
  for f in select * from (values
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', array['b2189a1192db5b1148e99993408e9c6f', '57a87a76d551898afe5d6c8c6ade47e0'],
       array['9e02db2e835824ad6748e66d8293de95', 'b99cfa39e0e6d52c9ce7103d8734fb15']),
      ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', array['cd8574c3645cfd3137b0641806a3ae2c', 'e33b6272cc3ec06e59685e3ac84c7ae6'],
       array['d4822732a8572cb7b921278f3398c90f', 'e0da1b39d78d6334df92c52c1cdb7467'])) v(sig, prior, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(to_regprocedure(f.sig));
    if md5(d) = any (f.prior) then
      -- an archived copy must be exactly the version found: its stored checksum and that of its own text (CodeAnt on #731)
      if exists (select 1 from public.zella_function_archive where migration = 'zella_texting_sender' and signature = f.sig
                   and (definition_md5 <> md5(d) or md5(definition) <> definition_md5)) then
        raise exception 'VERSION_MISMATCH: zella_function_archive holds another version of % for this file; nothing changed', f.sig;
      end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_texting_sender', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif not (md5(d) = any (f.mine)) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_text_sender(uuid)', '17b86c9c2803653f762215b0d507de75'),
      ('public.zella_text_item_finish(uuid,jsonb,boolean,text)', '0b4ae2948a8595d31741dc8d467c844e')) v(sig, mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.mine then
      raise exception 'VERSION_MISMATCH: a different % already exists', f.sig;
    end if;
  end loop;
end $$;

-- owner decision D-258: on #727's versions (zella_prepare_sms 57a87a76, zella_log_outbound_sms e33b6272) this file's
-- change is made by exact edits (the same change as its full versions below: the business's own sender, and the
-- dispatch boundary in the log), so the stop line and the log's fit stay. The result is kept aside and put in place
-- after the full versions below, then checked (b99cfa39, e0da1b39), all in this one transaction. Already this file's
-- result on #727's: kept as it is.
create temp table zella_texting_sender_keep (sig text primary key, def text not null, want text not null) on commit drop;
do $$
declare r record; d text; e jsonb;
begin
  for r in select * from (values
      ('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)', '57a87a76d551898afe5d6c8c6ade47e0', 'b99cfa39e0e6d52c9ce7103d8734fb15',
       jsonb_build_array(
       jsonb_build_array($o1$  v_from text := nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '');
$o1$::text, $n1$  v_from text; v_sender jsonb;   /* zella_texting_sender: the business's own number, never the shared one */
$n1$::text),
       jsonb_build_array($o2$  end if;
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
$o2$::text, $n2$  end if;
  /* zella_texting_sender: no own number or no approved registration = no customer texts (owner decision D1) */
  v_sender := public.zella_text_sender(p_business_id);
  if v_sender ->> 'reason' is not null then
    return jsonb_build_object('allowed', false, 'reason', v_sender ->> 'reason', 'live', v_live);
  end if;
  v_from := v_sender ->> 'from';
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
$n2$::text),
       jsonb_build_array($o3$  return jsonb_build_object('allowed', true, 'reason', null, 'live', v_live, 'to', v_to, 'from', v_from,
$o3$::text, $n3$  return jsonb_build_object('allowed', true, 'reason', null, 'live', v_live, 'to', v_to, 'from', v_from, 'sender', 'business_number',
$n3$::text))),
      ('public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)', 'e33b6272cc3ec06e59685e3ac84c7ae6', 'e0da1b39d78d6334df92c52c1cdb7467',
       jsonb_build_array(
       jsonb_build_array($o4$declare r public.sms_messages;
$o4$::text, $n4$declare r public.sms_messages; v_sender jsonb; v_why text;
$n4$::text),
       jsonb_build_array($o5$    raise exception 'TENANT_MISMATCH';
  end if;
$o5$::text, $n5$    raise exception 'TENANT_MISMATCH';
  end if;
  /* one call per text at a time: a second call with the same key waits for the first and is answered as its duplicate */
  perform pg_advisory_xact_lock(hashtextextended('zella_sms_dedupe:' || p_business_id::text || ':' || p_dedupe_key, 0));
  /* zella_texting_sender: the dispatch boundary. A live text goes only from the business's own, registered number. */
  if p_status = 'queued' then
    /* locked: a failure recorded meanwhile can't requeue it past the checks below */
    select * into r from public.sms_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key for update;
    if r.id is null or r.status = 'failed' then
      v_sender := public.zella_text_sender(p_business_id);
      v_why := coalesce(v_sender ->> 'reason', case when p_from is distinct from v_sender ->> 'from' then 'sender_not_business_number' end);
      if v_why is not null then
        perform public.zella_text_item_finish(p_business_id, p_meta, false, v_why);
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'blocked', 'reason', v_why);
      end if;
    end if;
    r := null;
  end if;
$n5$::text),
       jsonb_build_array($o6$    update public.sms_messages set status = 'queued', updated_at = now() where id = r.id;
$o6$::text, $n6$    update public.sms_messages set status = 'queued', from_number = nullif(p_from, ''), updated_at = now() where id = r.id;
$n6$::text)))
    ) v(sig, found, result, edits) loop
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = r.result then
      insert into zella_texting_sender_keep values (r.sig, d, r.result);
    elsif md5(d) = r.found then
      for e in select * from jsonb_array_elements(r.edits) loop
        if (length(d) - length(replace(d, e ->> 0, ''))) / length(e ->> 0) <> 1 then
          raise exception 'VERSION_MISMATCH: % does not have a part this file changes exactly once', r.sig;
        end if;
        d := replace(d, e ->> 0, e ->> 1);
      end loop;
      if md5(d) <> r.result then raise exception 'VERSION_MISMATCH: % would not become this file''s version; nothing changed', r.sig; end if;
      insert into zella_texting_sender_keep values (r.sig, d, r.result);
    end if;
  end loop;
end $$;

-- the business's own sender, or why it has none
create or replace function public.zella_text_sender(p_business_id uuid) returns jsonb
language sql stable security definer set search_path to 'public' as $function$
  select jsonb_build_object(
    'from', case when n.e164 is not null and coalesce(r.status, 'not_started') = 'approved' then n.e164 end,
    'number', n.e164,
    'registration', coalesce(r.status, 'not_started'),
    'reason', case when n.e164 is null then 'no_own_number'
                   when coalesce(r.status, 'not_started') <> 'approved' then 'texting_registration_not_approved' end)
    from (select 1) x
    left join lateral (select b.e164 from public.business_phone_numbers b where b.business_id = p_business_id and b.status = 'active'
                        order by b.created_at, b.id limit 1) n on true
    left join public.texting_registrations r on r.business_id = p_business_id;
$function$;

-- finish one claimed text item of this business: skipped with the reason, or held (back to pending in 15 minutes)
create or replace function public.zella_text_item_finish(p_business_id uuid, p_meta jsonb, p_hold boolean, p_reason text) returns text
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_uuid constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
  v_reason text := coalesce(nullif(trim(p_reason), ''), 'skipped');
begin
  if coalesce(p_meta ->> 'reminder_id', '') ~ v_uuid then
    if p_hold then
      update appointment_reminders set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
             error = left('held: ' || v_reason, 300)
       where id = (p_meta ->> 'reminder_id')::uuid and business_id = p_business_id and status = 'sending';
    else
      update appointment_reminders set status = 'skipped', error = left(v_reason, 300)
       where id = (p_meta ->> 'reminder_id')::uuid and business_id = p_business_id and status = 'sending';
    end if;
  elsif coalesce(p_meta ->> 'task_id', '') ~ v_uuid then
    if p_hold then
      update followup_tasks set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
             outcome = left('held: ' || v_reason, 100), claimed_at = null, updated_at = now()
       where id = (p_meta ->> 'task_id')::uuid and business_id = p_business_id and status = 'in_progress';
    else
      update followup_tasks set status = 'skipped', outcome = left(v_reason, 100), completed_at = now(), updated_at = now()
       where id = (p_meta ->> 'task_id')::uuid and business_id = p_business_id and status = 'in_progress';
    end if;
  else
    return 'none';
  end if;
  if not found then return 'none'; end if;
  return case when p_hold then 'held' else 'skipped' end;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_prepare_sms(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb DEFAULT '{}'::jsonb, p_purpose text DEFAULT 'transactional'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  b public.businesses; c public.customers; t public.message_templates;
  v_body text; v_to text; v_digits text; v_raw text; kv record; v_hour int;
  v_live boolean := coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false);
  v_from text; v_sender jsonb;   /* zella_texting_sender: the business's own number, never the shared one */
  v_purpose text := case when p_purpose = 'marketing' then 'marketing' else 'transactional' end;
begin
  select * into b from public.businesses where id = p_business_id;
  if not found then return jsonb_build_object('allowed', false, 'reason', 'unknown_business', 'live', v_live); end if;
  if b.suspended_at is not null or b.cancelled_at is not null then
    return jsonb_build_object('allowed', false, 'reason', 'business_not_available', 'live', v_live);
  end if;
  if public.zella_message_only(p_business_id) then return jsonb_build_object('allowed', false, 'reason', 'message_only', 'live', v_live); end if;   /* zella_live_switches */
  if not (public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'allow')::boolean then   /* zella_usage_enforcement */
    return jsonb_build_object('allowed', false, 'live', v_live, 'reason',   /* zella_message_gate_no_plan: say why */
      case when public.zella_message_gate(p_business_id, 'sms', p_template_key) ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end);
  end if;
  /* zella_texting_sender: no own number or no approved registration = no customer texts (owner decision D1) */
  v_sender := public.zella_text_sender(p_business_id);
  if v_sender ->> 'reason' is not null then
    return jsonb_build_object('allowed', false, 'reason', v_sender ->> 'reason', 'live', v_live);
  end if;
  v_from := v_sender ->> 'from';
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then return jsonb_build_object('allowed', false, 'reason', 'unknown_customer', 'live', v_live); end if;
  if not public.zella_can_contact(p_business_id, p_customer_id, 'sms', v_purpose) then
    return jsonb_build_object('allowed', false, 'reason', 'no_consent', 'live', v_live);
  end if;

  v_raw := coalesce(c.phone, '');
  v_digits := regexp_replace(v_raw, '\D', '', 'g');
  if v_raw like '+%' and length(v_digits) between 8 and 15 then v_to := '+' || v_digits;
  elsif length(v_digits) = 10 then v_to := '+1' || v_digits;
  elsif length(v_digits) = 11 and left(v_digits, 1) = '1' then v_to := '+' || v_digits;
  end if;
  if v_to is null then return jsonb_build_object('allowed', false, 'reason', 'no_valid_phone', 'live', v_live); end if;

  if v_purpose = 'marketing' and coalesce(public.zella_setting('sms_marketing_allowed', 'false'::jsonb) = 'true'::jsonb, false) = false then
    return jsonb_build_object('allowed', false, 'reason', 'sms_marketing_off', 'live', v_live);
  end if;
  /* zella_contact_window: marketing goes 09:00-19:00 on the business's clock, the customer's night check on top (COM-3);
     outside it the text is moved by zella_skip_followup_task, never dropped */
  if v_purpose = 'marketing' and public.zella_contact_next('marketing', p_business_id, p_customer_id, now()) is null then   /* AA26 */
    return jsonb_build_object('allowed', false, 'reason', 'no_allowed_time', 'live', v_live);
  end if;
  if v_purpose = 'marketing' and public.zella_contact_window('marketing', p_business_id, p_customer_id, now()) > now() then
    return jsonb_build_object('allowed', false, 'reason', 'outside_contact_hours', 'live', v_live,
      'retry_at', public.zella_contact_window('marketing', p_business_id, p_customer_id, now()));
  end if;

  select * into t from public.zella_resolve_template(p_business_id, p_template_key, 'sms', 'en-US');
  if t.id is null then return jsonb_build_object('allowed', false, 'reason', 'no_template', 'live', v_live); end if;

  v_body := t.body;
  v_body := replace(v_body, '{{first_name}}', coalesce(nullif(trim(c.first_name), ''), 'there'));
  v_body := replace(v_body, '{{business}}', b.name);
  for kv in select key, value from jsonb_each_text(coalesce(p_vars, '{}'::jsonb)) loop
    v_body := replace(v_body, '{{' || kv.key || '}}', left(kv.value, 200));
  end loop;
  /* zella_caller_verification: every booking confirmation and reminder shows the confirmation code */
  v_raw := public.zella_code_sentence(p_template_key, t.body, p_vars);
  if v_raw is not null then
    v_body := case when position(' Reply STOP' in v_body) > 0 then regexp_replace(v_body, ' Reply STOP', ' ' || v_raw || ' Reply STOP') else v_body || ' ' || v_raw end;
  end if;
  if v_body ~ '\{\{[^}]*\}\}' then
    return jsonb_build_object('allowed', false, 'reason', 'unfilled_placeholder', 'live', v_live);
  end if;

  return jsonb_build_object('allowed', true, 'reason', null, 'live', v_live, 'to', v_to, 'from', v_from, 'sender', 'business_number',
    'body', v_body, 'template_id', t.id, 'template_version', t.version, 'purpose', v_purpose);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_log_outbound_sms(p_business_id uuid, p_customer_id uuid, p_to text, p_from text, p_body text, p_dedupe_key text, p_status text DEFAULT 'queued'::text, p_meta jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.sms_messages; v_sender jsonb; v_why text;
begin
  if p_dedupe_key is null or length(p_dedupe_key) < 8 then raise exception 'INVALID_DEDUPE_KEY'; end if;
  if p_status not in ('queued', 'dry_run', 'blocked') then raise exception 'INVALID_STATUS'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'INVALID_BUSINESS'; end if;
  if p_customer_id is not null and not exists (select 1 from public.customers where id = p_customer_id and business_id = p_business_id) then
    raise exception 'TENANT_MISMATCH';
  end if;
  /* one call per text at a time: a second call with the same key waits for the first and is answered as its duplicate */
  perform pg_advisory_xact_lock(hashtextextended('zella_sms_dedupe:' || p_business_id::text || ':' || p_dedupe_key, 0));
  /* zella_texting_sender: the dispatch boundary. A live text goes only from the business's own, registered number. */
  if p_status = 'queued' then
    /* locked: a failure recorded meanwhile can't requeue it past the checks below */
    select * into r from public.sms_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key for update;
    if r.id is null or r.status = 'failed' then
      v_sender := public.zella_text_sender(p_business_id);
      v_why := coalesce(v_sender ->> 'reason', case when p_from is distinct from v_sender ->> 'from' then 'sender_not_business_number' end);
      if v_why is not null then
        perform public.zella_text_item_finish(p_business_id, p_meta, false, v_why);
        return jsonb_build_object('id', null, 'duplicate', true, 'status', 'blocked', 'reason', v_why);
      end if;
    end if;
    r := null;
  end if;
  insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, metadata)
  values (p_business_id, p_customer_id, 'outbound', p_status, nullif(p_from, ''), p_to, left(p_body, 1600),
          coalesce(p_meta, '{}'::jsonb) || jsonb_build_object('dedupe_key', p_dedupe_key))
  on conflict (business_id, (metadata ->> 'dedupe_key')) where metadata ->> 'dedupe_key' is not null do nothing
  returning * into r;
  if r.id is not null then return jsonb_build_object('id', r.id, 'duplicate', false, 'status', r.status); end if;

  select * into r from public.sms_messages where business_id = p_business_id and metadata ->> 'dedupe_key' = p_dedupe_key;
  if r.status = 'failed' and p_status = 'queued' then
    update public.sms_messages set status = 'queued', from_number = nullif(p_from, ''), updated_at = now() where id = r.id;
    return jsonb_build_object('id', r.id, 'duplicate', false, 'status', 'queued');
  end if;
  return jsonb_build_object('id', r.id, 'duplicate', true, 'status', r.status);
end $function$;

revoke all on function public.zella_text_sender(uuid) from public, anon, authenticated;
revoke all on function public.zella_text_item_finish(uuid, jsonb, boolean, text) from public, anon, authenticated;
revoke all on function public.zella_prepare_sms(uuid, uuid, text, jsonb, text) from public, anon, authenticated;
revoke all on function public.zella_log_outbound_sms(uuid, uuid, text, text, text, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.zella_text_sender(uuid) to service_role;
grant execute on function public.zella_text_item_finish(uuid, jsonb, boolean, text) to service_role;
grant execute on function public.zella_prepare_sms(uuid, uuid, text, jsonb, text) to service_role;
grant execute on function public.zella_log_outbound_sms(uuid, uuid, text, text, text, text, text, jsonb) to service_role;

do $$   -- owner decision D-258: the versions kept aside above go in place of the full versions, checked (grants are kept)
declare r record;
begin
  for r in select * from zella_texting_sender_keep loop
    execute r.def;
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.want then
      raise exception 'VERSION_MISMATCH: % did not become this file''s version; nothing changed', r.sig;
    end if;
  end loop;
end $$;

commit;
