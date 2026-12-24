-- Zella Voice: the call list loads fast (23 Dec 2026). Rules NN-1, TEN-1, SEC-2, DB-3, ARCHITECTURE section 18.4b. Owner, 23 Dec 2026.
-- The gap: calls_view asked its access functions again for every call it looked at: about 2 seconds for a business with 20,000 calls.
-- Purpose: the same view, asking once for each business the signed in person belongs to. Nobody sees anything else than before: the same
-- functions decide (is_business_member, zella_module_on, zella_mfa_satisfied, zella_can_read_call_content), the person's own membership
-- rows are only the list of businesses to ask about, and a caller with no user id still gets nothing. The recording period is one moment
-- for each business (zella_recording_keep_from, new, the same rule and the same silence for outsiders as zella_recording_past_period).
-- The columns, their order, the grants, security_invoker = false and security_barrier = true stay.
-- Version guard (DB-3): the view and the functions it asks are the versions this file was written for, or this file's own; otherwise
-- VERSION_MISMATCH and nothing changes. No table or data change. Read committed only, under the zella_schema_change lock. Safe to run
-- twice. Verify: tests/calls_view_fast/run.sh (isolated database only), which compares every row and column with the old view for every
-- role. Rollback: sql/rollback/zella_calls_view_fast_rollback.sql. Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare v record;
begin
  for v in select * from (values
      ('is_business_member(uuid)', 'af971dc1b6a1e9a0deb91e683239f3b2'),
      ('zella_module_on(uuid,text)', '489c50f7986f99071c7088780bede768'),
      ('zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
      ('zella_can_read_call_content(uuid)', '47cb8ef3617ac1efc978fb39303df1b5'),
      ('zella_recording_past_period(uuid,timestamp with time zone)', '76e8212952008b2e4e6d538036ba319f'),
      ('zella_recording_period_days(uuid)', 'da87fb720fc4048c5b621f8e1f9f8c17')) x(sig, want) loop
    if to_regprocedure('public.' || v.sig) is null or md5(pg_get_functiondef(to_regprocedure('public.' || v.sig))) <> v.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', v.sig;
    end if;
  end loop;
  if to_regclass('public.calls_view') is null or md5(pg_get_viewdef('public.calls_view'::regclass)) not in ('d97d6aaa1c3e7304948e2e4d3302f3f7', 'cfcf3626a9a04c86f077555de95d3522')
     or (select reloptions from pg_class where oid = 'public.calls_view'::regclass) is distinct from array['security_invoker=false', 'security_barrier=true'] then
    raise exception 'VERSION_MISMATCH: calls_view is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_recording_keep_from(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_recording_keep_from(uuid)'))) <> '90520ac4b08e8ccbb9a3af69cacf5369' then
    raise exception 'VERSION_MISMATCH: another zella_recording_keep_from is there';
  end if;
end $$;

create or replace function public.zella_recording_keep_from(p_business uuid)
returns timestamptz
language sql stable security definer set search_path = '' as $$
  -- a recording of this business from this moment on is still kept (zella_recording_period_days); null for a signed in person who is not
  -- a member of that business (nor a platform admin), as zella_recording_past_period, so nothing is offered and no period is revealed
  select case when auth.uid() is not null and not public.is_business_member(p_business) and not public.is_platform_admin() then null
              else now() - make_interval(days => public.zella_recording_period_days(p_business)) end;
$$;
comment on function public.zella_recording_keep_from(uuid) is
  'From when this business''s call recordings are still kept; null for a signed in person outside it. For calls_view (23 Dec 2026).';
revoke all on function public.zella_recording_keep_from(uuid) from public, anon;
grant execute on function public.zella_recording_keep_from(uuid) to authenticated, service_role;

create or replace view public.calls_view with (security_invoker = false, security_barrier = true) as
  select c.id, c.business_id, c.customer_id, c.conversation_id, c.direction, c.status, c.from_number, c.to_number, c.started_at, c.answered_at,
         c.ended_at, c.duration_seconds, c.ai_handled, c.external_call_id, c.metadata, c.created_at, c.updated_at, c.needs_human,
         c.escalation_reason, c.escalated_at, c.escalation_resolved_at, c.escalation_resolved_by, c.summary, c.transfer_status,
         c.failure_reason, c.failure_context, c.assigned_to, c.outcome, c.outcome_note, c.outcome_at, c.escalation_acknowledged_at,
         c.escalation_acknowledged_by, c.escalation_reminded_at,
         -- the businesses whose recordings this person may play, and from when each still keeps them (one list, the same order)
         case when c.business_id = any (array(select m.business_id from public.business_members m
                                               where m.user_id = auth.uid() and public.zella_can_read_call_content(m.business_id)))
               and coalesce(c.ended_at, c.created_at) >=
                   (array(select public.zella_recording_keep_from(m.business_id) from public.business_members m where m.user_id = auth.uid() order by m.business_id))
                   [array_position(array(select m.business_id from public.business_members m where m.user_id = auth.uid() order by m.business_id), c.business_id)]
              then c.recording_url end as recording_url,
         case when c.business_id = any (array(select m.business_id from public.business_members m
                                               where m.user_id = auth.uid() and public.zella_can_read_call_content(m.business_id)))
              then c.transcript end as transcript,
         public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason',
                                    c.caller_spoke, (select public.zella_call_answered_min_seconds())) as answered
    from public.calls c
   -- this person's own memberships are only the list to ask about; the same three functions as before decide, once for each business
   where c.business_id = any (array(select m.business_id from public.business_members m
                                     where m.user_id = auth.uid() and public.is_business_member(m.business_id) and public.zella_module_on(m.business_id, 'calls')))
     and (select public.zella_mfa_satisfied());

do $$ begin
  if md5(pg_get_viewdef('public.calls_view'::regclass)) <> 'cfcf3626a9a04c86f077555de95d3522' then raise exception 'VERSION_MISMATCH: calls_view came out different'; end if;
end $$;
commit;
