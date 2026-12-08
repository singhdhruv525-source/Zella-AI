-- Zella Voice: undoes sql/zella_erase_customer_call_metadata.sql exactly: zella_erase_customer_records and
-- zella_erase_customer go back to PR #686's versions, and zella_record_inbound_call, zella_record_call_status and
-- zella_reconcile_call and zella_record_call_result to production's (the D-232 fence), with their owner and grants. No row changes. Refuses
-- (ROLLBACK_DRIFT) if any changed since; safe to run twice. Run it before #686's rollback, with the owner's approval.
-- REFUSED WHILE AN ERASED CALL EXISTS (ROLLBACK_BLOCKED, naming the count; nothing changes; CodeAnt on #690): the
-- erasure marks a call (metadata.erased) and only this file's versions of the late writers ignore a marked call. The
-- production versions this would put back don't, so a late end-of-call report for a call not yet finalised could write
-- the caller's number, summary, transcript and recording back. Chosen over leaving a minimal fence in place: the fence
-- is those four writers themselves, so keeping it would be no rollback of them at all, and a half rolled back state
-- that no file owns is harder to reason about. Roll forward instead. The customers table is locked in exclusive mode for
-- the check (plain reads go on; every lock waits at most 5 seconds, AI-12): an erasure locks its customer row first,
-- so one already running finishes and is counted, and one that starts later runs only after the rollback.
-- Rules: DB-4, NN-10, AI-12, D-232.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '5s';
lock table public.customers in exclusive mode;
do $$
declare n bigint;
begin
  select count(*) into n from public.calls where metadata ->> 'erased' = 'true';
  if n > 0 then
    raise exception 'ROLLBACK_BLOCKED: % erased call(s) exist; this file''s late writers are what keep their details from coming back (D-232), so it is not rolled back: roll forward instead', n;
  end if;
end $$;

do $$
declare d text; v text;
begin
  -- check public.zella_erase_customer_records(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer_records(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('0184108cd86c06e9a09b049ebafd76c9', 'c63e4a461987dc90c41edd5f0e09f75f') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('0184108cd86c06e9a09b049ebafd76c9', 'c63e4a461987dc90c41edd5f0e09f75f')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) is not a version this file was written for';
  end if;
  -- check public.zella_erase_customer(uuid,uuid)
  if to_regprocedure('public.zella_erase_customer(uuid,uuid)') is null then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is missing'; end if;
  v := md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure));
  if not (jsonb_build_object('f405039f5f81f9911f4fb69498429c76', '362cee7b72d23a4a4a094d8b3a4eb5bc', 'd9c6da61a1709ebe3f02eb32c096d806', '60431401cbf06b4109a480359f58a202', '5438933cde6b212d82071f8b294247d8', '01aa3a222348d4e00bb29e853151bb37', '9cfb0157b8bad9df6c06f427bdd926cd', '90914265f389d48ccfe63932befee835') ? v or exists (select 1 from jsonb_each_text(jsonb_build_object('f405039f5f81f9911f4fb69498429c76', '362cee7b72d23a4a4a094d8b3a4eb5bc', 'd9c6da61a1709ebe3f02eb32c096d806', '60431401cbf06b4109a480359f58a202', '5438933cde6b212d82071f8b294247d8', '01aa3a222348d4e00bb29e853151bb37', '9cfb0157b8bad9df6c06f427bdd926cd', '90914265f389d48ccfe63932befee835')) k where k.value = v)) then
    raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) is not a version this file was written for';
  end if;
  -- change public.zella_erase_customer_records(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('0184108cd86c06e9a09b049ebafd76c9', 'c63e4a461987dc90c41edd5f0e09f75f') ? v then
    if (length(d) - length(replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank', 'erased'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
                    -- every call is marked: a late report or status event for it is thrown away (D-232)
                    || jsonb_build_object('erased', true)
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');
  -- the customer's open callbacks, and those made from their calls, are closed as the do-not-contact trigger closes
  -- them (that trigger does not fire for a customer who was already do not contact), so none is dialed or worked
  -- again, and a late result for one is ignored (D-232)
  update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', completed_at = coalesce(completed_at, now()),
         auto_call = false, locked_at = null, updated_at = now()
   where business_id = p_business_id and (id = any (v_callbacks) or call_id = any (v_calls)) and status not in ('completed', 'cancelled');
  -- a callback made from their call before the caller was linked to them has no customer key, so zella_erase_customer
  -- leaves its number and words: cleared here, with its attempts' notes and errors
  update public.callback_attempts a set notes = null, error = null from public.callbacks b
   where b.id = a.callback_id and b.business_id = p_business_id and b.call_id = any (v_calls) and b.customer_id is null
     and a.business_id = p_business_id;
  update public.callbacks set contact_number = null, summary = null, note = null,
         outcome = case when outcome in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time')
                        then outcome when outcome is null then null else '[removed]' end
   where business_id = p_business_id and call_id = any (v_calls) and customer_id is null;$o$, ''))) / length($o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank', 'erased'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
                    -- every call is marked: a late report or status event for it is thrown away (D-232)
                    || jsonb_build_object('erased', true)
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');
  -- the customer's open callbacks, and those made from their calls, are closed as the do-not-contact trigger closes
  -- them (that trigger does not fire for a customer who was already do not contact), so none is dialed or worked
  -- again, and a late result for one is ignored (D-232)
  update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', completed_at = coalesce(completed_at, now()),
         auto_call = false, locked_at = null, updated_at = now()
   where business_id = p_business_id and (id = any (v_callbacks) or call_id = any (v_calls)) and status not in ('completed', 'cancelled');
  -- a callback made from their call before the caller was linked to them has no customer key, so zella_erase_customer
  -- leaves its number and words: cleared here, with its attempts' notes and errors
  update public.callback_attempts a set notes = null, error = null from public.callbacks b
   where b.id = a.callback_id and b.business_id = p_business_id and b.call_id = any (v_calls) and b.customer_id is null
     and a.business_id = p_business_id;
  update public.callbacks set contact_number = null, summary = null, note = null,
         outcome = case when outcome in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time')
                        then outcome when outcome is null then null else '[removed]' end
   where business_id = p_business_id and call_id = any (v_calls) and customer_id is null;$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer_records(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end,
         -- only the keys the call triggers and reconciliation read; a call still waiting for its report is closed for
         -- reconciliation, so the provider's copy is never fetched and written back
         metadata = (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(metadata) e
                      where e.key in ('ended_reason', 'awaiting_report', 'ai_failure_handled', 'spam', 'is_spam', 'ended_at_source',
                                      'reconcile_attempts', 'reconcile_claimed_at', 'reconcile_status', 'provider_status_rank', 'erased'))
                    || case when external_call_id is not null and outcome_at is null
                                 and (metadata ->> 'awaiting_report' = 'true' or ended_at is null)
                            then jsonb_build_object('reconcile_attempts', 6, 'reconcile_status', 'erased') else '{}'::jsonb end
                    -- every call is marked: a late report or status event for it is thrown away (D-232)
                    || jsonb_build_object('erased', true)
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');
  -- the customer's open callbacks, and those made from their calls, are closed as the do-not-contact trigger closes
  -- them (that trigger does not fire for a customer who was already do not contact), so none is dialed or worked
  -- again, and a late result for one is ignored (D-232)
  update public.callbacks set status = 'cancelled', outcome = 'do_not_contact', completed_at = coalesce(completed_at, now()),
         auto_call = false, locked_at = null, updated_at = now()
   where business_id = p_business_id and (id = any (v_callbacks) or call_id = any (v_calls)) and status not in ('completed', 'cancelled');
  -- a callback made from their call before the caller was linked to them has no customer key, so zella_erase_customer
  -- leaves its number and words: cleared here, with its attempts' notes and errors
  update public.callback_attempts a set notes = null, error = null from public.callbacks b
   where b.id = a.callback_id and b.business_id = p_business_id and b.call_id = any (v_calls) and b.customer_id is null
     and a.business_id = p_business_id;
  update public.callbacks set contact_number = null, summary = null, note = null,
         outcome = case when outcome in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time')
                        then outcome when outcome is null then null else '[removed]' end
   where business_id = p_business_id and call_id = any (v_calls) and customer_id is null;$o$, $n$  update public.calls set escalation_reason = null, outcome_note = null, failure_context = null,
         failure_reason = case when failure_reason is null then null else '[removed]' end
   where id = any (v_calls) and business_id = p_business_id;
  -- callbacks: contact number, summary and note are cleared by zella_erase_customer; an outcome that is not one of the
  -- codes the database itself writes becomes '[removed]' (zella_stop_callbacks_for stores its p_reason there and
  -- zella_update_callback a staff note, either of which can look like a code)
  update public.callbacks set outcome = '[removed]' where id = any (v_callbacks) and business_id = p_business_id
     and outcome not in ('booked', 'business_cancelled', 'business_inactive', 'business_suspended', 'cancelled', 'completed',
                         'customer_responded', 'do_not_contact', 'lead_lost', 'lead_won', 'message_only', 'no_allowed_time');$n$);
    if md5(d) <> jsonb_build_object('0184108cd86c06e9a09b049ebafd76c9', 'c63e4a461987dc90c41edd5f0e09f75f') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer_records(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure)) <> jsonb_build_object('0184108cd86c06e9a09b049ebafd76c9', 'c63e4a461987dc90c41edd5f0e09f75f') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer_records(uuid,uuid) differs'; end if;
  end if;
  -- change public.zella_erase_customer(uuid,uuid) (skipped when it is already this file's version)
  d := pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure); v := md5(d);
  if jsonb_build_object('f405039f5f81f9911f4fb69498429c76', '362cee7b72d23a4a4a094d8b3a4eb5bc', 'd9c6da61a1709ebe3f02eb32c096d806', '60431401cbf06b4109a480359f58a202', '5438933cde6b212d82071f8b294247d8', '01aa3a222348d4e00bb29e853151bb37', '9cfb0157b8bad9df6c06f427bdd926cd', '90914265f389d48ccfe63932befee835') ? v then
    if (length(d) - length(replace(d, $o$recording_url = null, summary = '[removed]', from_number = null$o$, ''))) / length($o$recording_url = null, summary = '[removed]', from_number = null$o$) <> 1 then raise exception 'ROLLBACK_DRIFT: public.zella_erase_customer(uuid,uuid) block not found once'; end if;
    d := replace(d, $o$recording_url = null, summary = '[removed]', from_number = null$o$, $n$recording_url = null, summary = null, from_number = null$n$);
    if md5(d) <> jsonb_build_object('f405039f5f81f9911f4fb69498429c76', '362cee7b72d23a4a4a094d8b3a4eb5bc', 'd9c6da61a1709ebe3f02eb32c096d806', '60431401cbf06b4109a480359f58a202', '5438933cde6b212d82071f8b294247d8', '01aa3a222348d4e00bb29e853151bb37', '9cfb0157b8bad9df6c06f427bdd926cd', '90914265f389d48ccfe63932befee835') ->> v then raise exception 'ROLLBACK_DRIFT: unexpected new public.zella_erase_customer(uuid,uuid) definition'; end if;
    execute d;
    if md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure)) <> jsonb_build_object('f405039f5f81f9911f4fb69498429c76', '362cee7b72d23a4a4a094d8b3a4eb5bc', 'd9c6da61a1709ebe3f02eb32c096d806', '60431401cbf06b4109a480359f58a202', '5438933cde6b212d82071f8b294247d8', '01aa3a222348d4e00bb29e853151bb37', '9cfb0157b8bad9df6c06f427bdd926cd', '90914265f389d48ccfe63932befee835') ->> v then raise exception 'ROLLBACK_DRIFT: stored public.zella_erase_customer(uuid,uuid) differs'; end if;
  end if;
end $$;

-- the provider's late writers back to production's versions (D-232 fence removed)
set local lock_timeout = '5s';
do $$
declare p record; d text; v text; f regprocedure;
begin
  for p in select * from (values
    ('public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean)', '91756805fb56d94e0d57f8657d77bc4a', '0433ab15543896cf928ce57e09803140', $o$  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  -- D-232: a late report for a call of an erased customer is thrown away (the erasure marked the call; the row lock
  -- above waits for an erasure in progress, so nothing is written back and no callback or lead is made)
  if found and c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;$o$, $n$  select * into c from public.calls where external_call_id = p_provider_call_id for update;
  if found and c.outcome_at is not null and c.ended_at is not null then return 'ignored'; end if;$n$),
    ('public.zella_record_call_status(text,text,text,text,text,text,timestamp with time zone,text)', '4b9b7bacbf9dd67a289a5b889fba3811', 'c4ac79f28fbb18da79ac49839f278236', $o$  -- D-232: a late status event for a call of an erased customer is thrown away (the erasure marked the call; the
  -- row lock above waits for an erasure in progress)
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;
  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$o$, $n$  v_cur := coalesce((c.metadata ->> 'provider_status_rank')::integer, 0);$n$),
    ('public.zella_reconcile_call(text,integer,jsonb)', '5c1dd2c5d4b24c8f13aee8c7afec9cf6', '3ce8361c504180cd05c1def66c7914a1', $o$  if c.id is null then return 'unknown_call'; end if;
  -- D-232: an erased customer's call is never reconciled; a worker that read the call before the erasure is stopped
  -- by zella_record_inbound_call's own check under the row lock
  if c.metadata ->> 'erased' = 'true' then return 'ignored'; end if;$o$, $n$  if c.id is null then return 'unknown_call'; end if;$n$),
    ('public.zella_record_call_result(text,uuid,text,text,text)', 'c04ea71c946470da8a9bc709a4bf7088', 'ee730b23207e031ccd62063f63a579d2', $o$    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    -- D-232: nothing is written for an erased customer's callback. The erasure closes the customer's open callbacks
    -- under this row lock, so a result that arrives while it runs waits and then finds the callback closed; and a
    -- callback made from a call the erasure marked is ignored whatever its status.
    if exists (select 1 from public.callbacks b join public.calls k on k.id = b.call_id and k.business_id = b.business_id
                where b.id = p_id and k.metadata ->> 'erased' = 'true') then return 'ignored'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$o$, $n$    select status into v_status from public.callbacks where id = p_id for update;
    if v_status is null then return 'not_found'; end if;
    if v_status <> 'in_progress' then return 'ignored'; end if;$n$)
  ) t(sig, from_md5, to_md5, old_text, new_text) loop
    f := to_regprocedure(p.sig);
    if f is null then raise exception 'ROLLBACK_DRIFT: % is missing', p.sig; end if;
    d := pg_get_functiondef(f); v := md5(d);
    continue when v = p.to_md5;   -- already rolled back
    if v <> p.from_md5 then raise exception 'ROLLBACK_DRIFT: % is not a version this file was written for', p.sig; end if;
    if (length(d) - length(replace(d, p.old_text, ''))) / length(p.old_text) <> 1 then
      raise exception 'ROLLBACK_DRIFT: % block not found once', p.sig;
    end if;
    d := replace(d, p.old_text, p.new_text);
    if md5(d) <> p.to_md5 then raise exception 'ROLLBACK_DRIFT: unexpected new % definition', p.sig; end if;
    execute d;
    if md5(pg_get_functiondef(f)) <> p.to_md5 then raise exception 'ROLLBACK_DRIFT: stored % differs', p.sig; end if;
  end loop;
end $$;
commit;
