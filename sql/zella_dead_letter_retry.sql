-- Zella Voice: a dead letter's retry can't run an event twice, "Mark as reviewed" works on a run that has a dead letter, and the Health tab counts only open dead letters
-- (AUT-3, AUT-4, NN-6, NN-11). Audit of 25 Dec 2026.
-- WHY 1: zella_retry_dead_letter (a business's owner, admin or manager) looked only at the dead letter's own status. It sent the event back to 'received' whatever the event and its
--   runs said: an event that was processed, whose run had sent a message, ran again and the message went out twice. A dead letter stays open after an admin's retry
--   (zella_retry_event, zella_admin_run_retry), so a processed event with an open dead letter is an ordinary state.
-- WHAT 1: it now sends the event back only when zella_retry_event would (sql/zella_retry_event_safe.sql): the event is failed, no run of it is running or succeeded, no step of a run
--   succeeded, no provider received a request. Otherwise NOT_RETRYABLE with zella_retry_event's own words, and nothing changes. The event is locked for the checks, after the dead
--   letter, so a run can't start between the checks and the change (zella_start_execution holds the event). The event must be the dead letter's own business's (TEN-3).
--   The rule is copied, not called: zella_retry_event is for Zella Voice admins with integrations.manage and a reason; this one is for the business's managers, takes no reason and
--   writes its own audit action. So this file stops unless zella_retry_event is exactly the version the rule was copied from, and tests/dead_letter_retry/run.sh fails when a later
--   file changes that function: whoever changes the rule changes it here too.
-- WHY 2: zella_admin_run_reviewed set a dead letter's status to 'resolved', which automation_dead_letters_status_check refuses (open, retried, dismissed), so "Mark as reviewed" on the
--   admin Operations page failed for every run that has a dead letter.
-- WHAT 2: the run's open dead letters become 'dismissed', with who and when (resolved_by, resolved_at), as zella_dismiss_dead_letter leaves them: closed by a person without a retry.
--   One that was retried or dismissed before keeps its own who and when. The table's check is not widened: no reader knows a fourth state, and the "Needs you" count reads "open".
--   The answer, the audit record (automation.failure_reviewed, with the note and the count) and the needs_manual switch stay as they are.
-- WHY 3: zella_admin_automation_overview counted dead_letters_open as every dead letter whose status is not 'resolved'. No dead letter is ever 'resolved', so the Health tab's
--   "Unresolved dead letters" was every dead letter there has been, the retried and dismissed ones too (the same mistake as WHY 2).
-- WHAT 3: it counts the open ones. Nothing else in its answer changes.
-- WHO CAN DO WHAT AFTER: unchanged. zella_admin_automation_overview: a Zella Voice admin with businesses.view. zella_retry_dead_letter: an active owner, admin or manager of the dead letter's business. zella_admin_run_reviewed: a Zella Voice admin with
--   integrations.manage, with a note. Two step sign in is checked for every request already (zella_pre_request). Grants are kept (create or replace).
-- WHAT IS THERE: no row changes. A dead letter left open on an event that has since been handled stays open until a manager dismisses it or an admin marks its run reviewed.
-- WITH sql/zella_erase_customer_unkeyed_copies.sql (pending, either order): that file replaces none of the three functions; it adds a trigger on automation_events that refuses a change to an
--   erased customer's event with NOT_RETRYABLE. Nothing here catches an error, so that refusal reaches the caller as it is.
-- VERSION GUARD (DB-3): each function is production's version (kept in zella_function_archive) or this file's; zella_retry_event is the version the rule was copied from; the status
--   check is the one 'dismissed' was chosen for. Otherwise VERSION_MISMATCH and nothing changes.
-- Safe to run twice (DB-2). TESTS: tests/dead_letter_retry/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_dead_letter_retry_rollback.sql (exact).
-- DEPLOY: database only, with the owner's approval (NN-4). No app change is needed first: the answers the screens read stay the same.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare r record; v text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.automation_dead_letters') is null or to_regclass('public.workflow_executions') is null
     or to_regprocedure('public.zella_can_manage(uuid)') is null or to_regprocedure('public.zella_admin_require(text)') is null
     or to_regprocedure('public.zella_admin_reason(text)') is null or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- the rule below is a copy of this function's: only exactly the version it was copied from
  if md5(pg_get_functiondef(to_regprocedure('public.zella_retry_event(uuid,text)'))) is distinct from '7684599b2e92746009cba061d7e034d4' then
    raise exception 'VERSION_MISMATCH: public.zella_retry_event(uuid,text) is not the version whose rule this file copies';
  end if;
  -- 'dismissed' was chosen for these three states
  if (select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = 'public.automation_dead_letters'::regclass and c.conname = 'automation_dead_letters_status_check')
     is distinct from $c$CHECK ((status = ANY (ARRAY['open'::text, 'retried'::text, 'dismissed'::text])))$c$ then
    raise exception 'VERSION_MISMATCH: automation_dead_letters_status_check is not the check this file was written for';
  end if;
  for r in select * from (values ('public.zella_retry_dead_letter(uuid)', '105644f8f8ef2967df706687e2d8d71a', '3650ab4eb18d876fc0f14137cfc95966'), ('public.zella_admin_run_reviewed(text,uuid,text)', 'bf8c049cf183522c82e3cffb05bd7fd7', 'd5f4b5c98194a13bc3fd07c58d411467'),
                              ('public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)', 'a70eb26fdbedbbc9eacf3ee4d8e976a6', '5c2b889619d5486aa2996b268a3ec93a')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and not exists (select 1 from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = r.sig and definition_md5 = r.old) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original is missing', r.sig; end if;
    if v = r.old then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_dead_letter_retry', r.sig, pg_get_functiondef(to_regprocedure(r.sig)), v) on conflict do nothing;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = r.sig and definition_md5 = r.old) then raise exception 'VERSION_MISMATCH: the archive holds another original of %', r.sig; end if;
    end if;
  end loop;
end $do$;

create or replace function public.zella_retry_dead_letter(p_id uuid) returns boolean
language plpgsql security definer set search_path = 'public' as $function$
declare d public.automation_dead_letters; e public.automation_events; v_done int;
begin
  select * into d from public.automation_dead_letters where id = p_id for update;
  if not found or d.business_id is null or not public.zella_can_manage(d.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if d.status <> 'open' then raise exception 'ALREADY_RESOLVED'; end if;
  if d.source_table <> 'automation_events' then raise exception 'MANUAL_ONLY'; end if;
  -- zella_dead_letter_retry: the event goes back only when zella_retry_event would send it back: the same checks, in the same order, with the same words
  -- (sql/zella_retry_event_safe.sql). The event is locked after the dead letter, the order the customer erasure takes them, and held to the end, so no run
  -- starts between the checks and the change. No error is caught here: a trigger's refusal on the event reaches the caller as it is.
  select * into e from public.automation_events where id = d.source_id and business_id = d.business_id for update;
  if e.id is null or e.status <> 'failed' then raise exception 'NOT_RETRYABLE: Only failed events can be sent back. Reload the page.'; end if;
  if exists (select 1 from public.workflow_executions w where w.event_id = e.id and w.status in ('running', 'succeeded')) then
    raise exception 'NOT_RETRYABLE: A run of this event already ran or is running, so sending it back could repeat what it did.';
  end if;
  select count(*) into v_done from public.workflow_executions w,
         jsonb_array_elements(case when jsonb_typeof(w.steps) = 'array' then w.steps else '[]'::jsonb end) s
   where w.event_id = e.id and s ->> 'status' in ('succeeded', 'done', 'ok', 'sent');
  if v_done > 0 then
    raise exception 'NOT_RETRYABLE: % step(s) of an earlier run already succeeded (for example a message went out). Running it again could repeat them; fix the cause and handle the rest by hand.', v_done;
  end if;
  if exists (select 1 from public.workflow_executions w where w.event_id = e.id
              and jsonb_typeof(w.provider_refs) = 'object' and w.provider_refs <> '{}'::jsonb) then
    raise exception 'NOT_RETRYABLE: A provider already received a request for this event, so it may have acted. Check the provider first.';
  end if;
  update public.automation_events set status = 'received', attempts = 0, next_attempt_at = null, error_category = null, error_message = null, processed_at = null where id = e.id;
  update public.automation_dead_letters set status = 'retried', resolved_by = auth.uid(), resolved_at = now() where id = d.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (d.business_id, auth.uid(), 'automation.dead_letter_retried', 'automation_event', d.source_id, jsonb_build_object('reason', d.reason), '{}'::jsonb);
  return true;
end $function$;

-- Marks a failure as looked at: its open dead letters are dismissed, with who and when (the run itself is never edited).
create or replace function public.zella_admin_run_reviewed(p_kind text, p_id uuid, p_note text)
returns jsonb language plpgsql security definer set search_path = 'public' as $function$
declare v_note text := public.zella_admin_reason(p_note); w public.workflow_executions; v_n int;
begin
  perform public.zella_admin_require('integrations.manage');
  if p_kind <> 'workflow' then raise exception 'INVALID_KIND'; end if;
  select * into w from public.workflow_executions where id = p_id;
  if w.id is null then raise exception 'NOT_FOUND'; end if;
  -- zella_dead_letter_retry: 'dismissed', a state the table has ('resolved' is not one, and the check refused it); only the open ones, so one that
  -- was retried or dismissed before keeps who closed it and when
  update public.automation_dead_letters set status = 'dismissed', resolved_by = auth.uid(), resolved_at = now()
   where event_id = w.event_id and status = 'open';
  get diagnostics v_n = row_count;
  if w.needs_manual then update public.workflow_executions set needs_manual = false where id = w.id; end if;
  perform public.zella_admin_audit('automation.failure_reviewed', 'workflow_execution', w.id, w.business_id, null, jsonb_build_object('dead_letters_resolved', v_n, 'note', v_note));
  return jsonb_build_object('reviewed', true, 'dead_letters_resolved', v_n);
end $function$;

-- The Health tab's numbers. Its dead letter count is the open ones: those nobody has retried, dismissed or reviewed yet.
create or replace function public.zella_admin_automation_overview(p_from timestamptz, p_to timestamptz)
returns jsonb language plpgsql stable security definer set search_path = 'public' as $function$
declare v_from timestamptz := coalesce(p_from, now() - interval '30 days'); v_to timestamptz := coalesce(p_to, now()); w jsonb; r jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  select jsonb_build_object('succeeded', count(*) filter (where status = 'succeeded'), 'failed', count(*) filter (where status = 'failed'),
      'running', count(*) filter (where status = 'running'), 'avg_seconds', round(avg(extract(epoch from finished_at - started_at)) filter (where finished_at is not null)::numeric, 1),
      'needs_manual', count(*) filter (where needs_manual))
    into w from public.workflow_executions where started_at >= v_from and started_at < v_to;
  select jsonb_build_object('completed', count(*) filter (where status = 'completed'), 'failed', count(*) filter (where status = 'failed'),
      'running', count(*) filter (where status in ('running', 'queued', 'waiting')))
    into r from public.automation_runs where created_at >= v_from and created_at < v_to;
  return jsonb_build_object('from', v_from, 'to', v_to,
    'automations', (select jsonb_build_object('total', count(*), 'active', count(*) filter (where status = 'active'), 'paused', count(*) filter (where status = 'paused'),
                                              'disabled', count(*) filter (where status = 'disabled')) from public.automations),
    'workflows', w, 'runs', r,
    'waiting', jsonb_build_object('followups', (select count(*) from public.followup_tasks where status = 'pending'),
                                  'reminders', (select count(*) from public.appointment_reminders where status = 'pending'),
                                  'events', (select count(*) from public.automation_events where status in ('received', 'processing'))),
    'success_rate', case when (w ->> 'succeeded')::int + (w ->> 'failed')::int > 0
                         then round(100.0 * (w ->> 'succeeded')::int / ((w ->> 'succeeded')::int + (w ->> 'failed')::int), 1) end,
    'latest_failure', (select jsonb_build_object('at', started_at, 'workflow', workflow_key, 'error', left(error_message, 200))
                         from public.workflow_executions where status = 'failed' order by started_at desc limit 1),
    -- zella_dead_letter_retry: only the open ones ('resolved' is not a state, so status <> 'resolved' counted every dead letter, the retried and dismissed too)
    'dead_letters_open', (select count(*) from public.automation_dead_letters where status = 'open'));
end $function$;

do $do$ declare r record; begin
  for r in select * from (values ('public.zella_retry_dead_letter(uuid)', '105644f8f8ef2967df706687e2d8d71a', '3650ab4eb18d876fc0f14137cfc95966'), ('public.zella_admin_run_reviewed(text,uuid,text)', 'bf8c049cf183522c82e3cffb05bd7fd7', 'd5f4b5c98194a13bc3fd07c58d411467'),
                              ('public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)', 'a70eb26fdbedbbc9eacf3ee4d8e976a6', '5c2b889619d5486aa2996b268a3ec93a')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.new then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
  end loop;
end $do$;
commit;
