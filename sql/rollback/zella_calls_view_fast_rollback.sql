-- Rollback of sql/zella_calls_view_fast.sql: production's calls_view back exactly, and the one function it added dropped. Who sees what is
-- the same either way; only the speed changes. No data is touched. Refuses (ROLLBACK_DRIFT, nothing changed) any version that isn't that
-- file's. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$ begin
  if to_regclass('public.calls_view') is null or md5(pg_get_viewdef('public.calls_view'::regclass)) not in ('d97d6aaa1c3e7304948e2e4d3302f3f7', 'cfcf3626a9a04c86f077555de95d3522')
     or (select reloptions from pg_class where oid = 'public.calls_view'::regclass) is distinct from array['security_invoker=false', 'security_barrier=true'] then
    raise exception 'ROLLBACK_DRIFT: calls_view is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_recording_keep_from(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_recording_keep_from(uuid)'))) <> '90520ac4b08e8ccbb9a3af69cacf5369' then
    raise exception 'ROLLBACK_DRIFT: another zella_recording_keep_from is there';
  end if;
end $$;

create or replace view public.calls_view with (security_invoker = false, security_barrier = true) as
 SELECT id,
    business_id,
    customer_id,
    conversation_id,
    direction,
    status,
    from_number,
    to_number,
    started_at,
    answered_at,
    ended_at,
    duration_seconds,
    ai_handled,
    external_call_id,
    metadata,
    created_at,
    updated_at,
    needs_human,
    escalation_reason,
    escalated_at,
    escalation_resolved_at,
    escalation_resolved_by,
    summary,
    transfer_status,
    failure_reason,
    failure_context,
    assigned_to,
    outcome,
    outcome_note,
    outcome_at,
    escalation_acknowledged_at,
    escalation_acknowledged_by,
    escalation_reminded_at,
        CASE
            WHEN (zella_can_read_call_content(business_id) AND (NOT zella_recording_past_period(business_id, COALESCE(ended_at, created_at)))) THEN recording_url
            ELSE NULL::text
        END AS recording_url,
        CASE
            WHEN zella_can_read_call_content(business_id) THEN transcript
            ELSE NULL::text
        END AS transcript,
    zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, (metadata ->> 'ended_reason'::text), caller_spoke, ( SELECT zella_call_answered_min_seconds() AS zella_call_answered_min_seconds)) AS answered
   FROM calls c
  WHERE (is_business_member(business_id) AND zella_module_on(business_id, 'calls'::text) AND zella_mfa_satisfied());
drop function if exists public.zella_recording_keep_from(uuid);
commit;
