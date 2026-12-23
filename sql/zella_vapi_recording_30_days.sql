-- Zella Voice: no own copy of recordings; Vapi's copy is deleted when the business's recording period passes (owner,
-- 13 Dec 2026, D-291; PRV-4). Vapi holds the call audio and we hold only its link; the transcript text is ours, in
-- calls.transcript, with its own 90 day period. The recording period is 30 days by default (Core, Nova); a plan or add-on
-- may set a longer one from the owner's price list (Apex 90 days, Custom and the longer recording storage add-on 1 year;
-- owner, 13 Dec 2026). Safe to run twice. Never production without the owner's approval (NN-4).
-- Rollback: sql/rollback/zella_vapi_recording_30_days_rollback.sql. Tests: tests/vapi_recording_30_days/run.sh
-- (ISOLATED copy only). Goes after sql/zella_retention_30_days.sql (the 30 day call_recordings period).
--
-- WHAT CHANGES (DB-1)
--   1. zella_recording_period_days(business) (new, server only): the business's recording period in days, the one
--      place it is decided (ARC-7): the largest of the call_recordings policy (30), its plan's recording_retention_days
--      in the price list (pricing_plan_limits: Nova 30, Apex 90, Custom 365; the plan in force as
--      zella_concurrent_call_limit reads it) and 365 while it has the recording_storage_1_year add-on
--      (zella_business_addons_extra). A business with no plan gets the policy's period.
--   2. zella_recording_past_period(business, at) (new): true once a call made at that time is past its business's
--      period. Signed in people get a real answer only for their own businesses (else true: withheld, fail closed).
--      authenticated and service_role.
--   3. zella_retention_candidates: a recording is listed for removal only once it is past its business's period (and,
--      as before, past the policy cutoff and not on a legal hold). The dry run, the manual purge runs and the daily job
--      all read it.
--   4. zella_retention_auto_run: a call is queued for deletion at Vapi once recordings are legally approved and the call
--      is past its business's recording period, with no recording link left here (the same job removes it first).
--      Before: only once recordings and transcripts were both approved and the call was past both periods with its
--      transcript removed too. Our transcript is never touched by this: it keeps its own period.
--   5. calls_view: recording_url only while the call is within its business's period (and, as before, only for people
--      who may read call content), so the CRM no longer offers an older recording, even before the purge or Vapi's
--      confirmation; zella_call_row's has_recording and recording_allowed follow. Columns, grants, security_barrier kept.
--   6. zella_get_call_recording: the same rule; past the period it returns no recording_url (still audited).
-- WHAT DOES NOT CHANGE: legal hold always wins (the job takes the legal hold lock and leaves held businesses out; a hold
-- still cancels queued deletions, D-111); vapi_deletion_live and retention_purge_enabled stay as they are (off), so
-- nothing is sent or purged; no row of any table is written; transcripts; exports (never carry recording_url); the
-- audited admin call detail (zella_admin_call_detail, telephony.manage).
-- VERSION GUARD (DB-3), production's (sql/MANIFEST, on tests/lib/build_live.sh's copy, 13 Dec 2026) or this file's,
-- else VERSION_MISMATCH and nothing changes:
--   zella_retention_candidates  md5(prosrc) 137b17437685034c5661ad1b7ddd33f9 -> 729da95407656d0cd3715b64aa7884f7
--   zella_retention_auto_run    md5(prosrc) 98fe3e5396dbc437b1e4b27eab0ddfce -> 0c394263bae5701206d9a3c31f77b312
--   zella_get_call_recording    md5(prosrc) d90f8af52715cb3f6c817bc5932e9ef4 -> a2341f7b659aa908bec6d0cce6d6bfb1
--   calls_view                  md5(pg_get_viewdef) 982045c8236a407b76eebbf03dbfe8c8 (after zella_call_answered_readers) -> d97d6aaa1c3e7304948e2e4d3302f3f7
-- The earlier view text is kept in zella_migration_values for the rollback.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local search_path = public;

do $$
declare
  c_view_src constant text := '982045c8236a407b76eebbf03dbfe8c8';
  c_view_tgt constant text := 'd97d6aaa1c3e7304948e2e4d3302f3f7';
  c_view_old constant text := $s$WHEN zella_can_read_call_content(business_id) THEN recording_url$s$;
  c_view_new constant text := $t$WHEN zella_can_read_call_content(business_id) AND NOT zella_recording_past_period(business_id, COALESCE(ended_at, created_at)) THEN recording_url$t$;
  c_period_md5 constant text := '5188d5f773aa693272b0d03b69bd0dee';
  c_past_md5 constant text := '65d0170cbc7410cd74375b0ed0fbb668';
  -- function, source hash, target hash, source text, target text
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_retention_candidates(text,timestamp with time zone)', '137b17437685034c5661ad1b7ddd33f9', '729da95407656d0cd3715b64aa7884f7',
      $s$where p_class = 'call_recordings' and c.recording_url is not null and coalesce(c.ended_at, c.created_at) < p_cutoff
$s$,
      $t$where p_class = 'call_recordings' and c.recording_url is not null and coalesce(c.ended_at, c.created_at) < p_cutoff
     and public.zella_recording_past_period(c.business_id, coalesce(c.ended_at, c.created_at))
$t$),
    jsonb_build_array('public.zella_retention_auto_run()', '98fe3e5396dbc437b1e4b27eab0ddfce', '0c394263bae5701206d9a3c31f77b312',
$s$  -- the copy at Vapi holds the recording and the transcript together, so the whole call is queued for deletion only when
  -- both kinds are approved and the call is past both periods with neither left here (whoever removed them: this job
  -- or a manual purge run); a business on a legal hold is left out
  select * into pr from public.data_retention_policies where data_class = 'call_recordings';
  select * into pt from public.data_retention_policies where data_class = 'call_transcripts';
  if pr.legal_status = 'approved' and pt.legal_status = 'approved' then
    with q as (
      select public.zella_queue_provider_deletion(c.business_id, c.external_call_id, 'retention') as queued from public.calls c
       where c.external_call_id is not null and c.recording_url is null
         and (c.transcript is null or c.transcript = 'Removed under the retention policy.')
         and coalesce(c.ended_at, c.created_at) < now() - make_interval(days => greatest(pr.days, pt.days))
$s$,
$t$  -- the copy at Vapi is deleted when the business's recording period passes (owner, 13 Dec 2026, D-291: no own copy of
  -- recordings; our transcript keeps its own period in calls.transcript): the whole call is queued once recordings are
  -- approved and the call is past its business's period (zella_recording_period_days) with no recording link left here
  -- (whoever removed it: this job or a manual purge run); a business on a legal hold is left out
  select * into pr from public.data_retention_policies where data_class = 'call_recordings';
  select * into pt from public.data_retention_policies where data_class = 'call_transcripts';
  if pr.legal_status = 'approved' then
    with q as (
      select public.zella_queue_provider_deletion(c.business_id, c.external_call_id, 'retention') as queued from public.calls c
       where c.external_call_id is not null and c.recording_url is null
         and coalesce(c.ended_at, c.created_at) < now() - make_interval(days => pr.days)
         and public.zella_recording_past_period(c.business_id, coalesce(c.ended_at, c.created_at))
$t$),
    jsonb_build_array('public.zella_get_call_recording(uuid)', 'd90f8af52715cb3f6c817bc5932e9ef4', 'a2341f7b659aa908bec6d0cce6d6bfb1',
      $s$select id, business_id, recording_url, transcript into k from public.calls where id = p_call_id;$s$,
      $t$select id, business_id, case when not public.zella_recording_past_period(business_id, coalesce(ended_at, created_at)) then recording_url end as recording_url, transcript into k from public.calls where id = p_call_id;$t$));
  f jsonb; v_src text; v_view text; v_new_fns boolean;
begin
  if to_regclass('public.zella_migration_values') is null or to_regclass('public.data_retention_policies') is null
     or to_regclass('public.pricing_plan_limits') is null or to_regprocedure('public.zella_business_addons_extra(uuid,text)') is null
     or to_regprocedure('public.zella_billing_plan_at(uuid,timestamp with time zone)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (privacy retention, the price list and add-ons first)';
  end if;
  -- ---- check everything first
  for f in select x from jsonb_array_elements(fns) x loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(f ->> 0);
    if v_src is null or md5(v_src) not in (f ->> 1, f ->> 2) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', f ->> 0;
    end if;
    if md5(v_src) = f ->> 1 and md5(replace(v_src, f ->> 3, f ->> 4)) <> f ->> 2 then raise exception 'VERSION_MISMATCH: %', f ->> 0; end if;
  end loop;
  v_view := pg_get_viewdef('public.calls_view'::regclass);
  if md5(v_view) not in (c_view_src, c_view_tgt) then raise exception 'VERSION_MISMATCH: calls_view is not the version this file was written against'; end if;
  if (to_regprocedure('public.zella_recording_period_days(uuid)') is not null
        and md5((select prosrc from pg_proc where oid = to_regprocedure('public.zella_recording_period_days(uuid)'))) <> c_period_md5)
     or (to_regprocedure('public.zella_recording_past_period(uuid,timestamp with time zone)') is not null
        and md5((select prosrc from pg_proc where oid = to_regprocedure('public.zella_recording_past_period(uuid,timestamp with time zone)'))) <> c_past_md5) then
    raise exception 'VERSION_MISMATCH: a different zella_recording_period_days or zella_recording_past_period already exists';
  end if;

  -- ---- 1, 2. the period, in one place
  execute $fn$create or replace function public.zella_recording_period_days(p_business uuid) returns integer
language plpgsql stable security definer set search_path = '' as $b$
declare v_policy integer; v_own bigint := 0; p public.business_plans; bnd jsonb; v_cv text; v_lim bigint;
begin
  -- the platform's period (call_recordings policy, 30 days); 30 if the row is missing
  v_policy := coalesce((select d.days from public.data_retention_policies d where d.data_class = 'call_recordings'), 30);
  if p_business is null then return v_policy; end if;
  -- the longer recording storage add-on keeps recordings 1 year (owner's price list, P4; owner, 13 Dec 2026)
  if public.zella_business_addons_extra(p_business, 'recording_storage_1_year') > 0 then v_own := 365; end if;
  -- the plan in force, as zella_concurrent_call_limit reads it, and its recording_retention_days in the price list
  bnd := public.zella_billing_period_bounds(p_business, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business) end;
  if p.tier in ('core', 'nova', 'apex', 'custom') then
    v_cv := coalesce(to_jsonb(p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current));
    select l.value into v_lim from public.pricing_plan_limits l
     where l.catalog_version = v_cv and l.plan_code = 'plan_' || p.tier and l.limit_key = 'recording_retention_days' and not l.unlimited;
    v_own := greatest(v_own, coalesce(v_lim, 0));
  end if;
  return greatest(v_policy, least(v_own, 36500))::integer;
end $b$ $fn$;
  revoke all on function public.zella_recording_period_days(uuid) from public, anon, authenticated;
  grant execute on function public.zella_recording_period_days(uuid) to service_role;

  execute $fn$create or replace function public.zella_recording_past_period(p_business uuid, p_at timestamptz) returns boolean
language sql stable security definer set search_path = '' as $b$
  -- past its business's recording period (zella_recording_period_days); for a signed in person who is not a member of
  -- that business (nor a platform admin) always true, so nothing is offered and no period is revealed
  select case when auth.uid() is not null and not public.is_business_member(p_business) and not public.is_platform_admin() then true
              else p_at < now() - make_interval(days => public.zella_recording_period_days(p_business)) end;
$b$ $fn$;
  revoke all on function public.zella_recording_past_period(uuid, timestamptz) from public, anon;
  grant execute on function public.zella_recording_past_period(uuid, timestamptz) to authenticated, service_role;

  -- ---- 5. calls_view (the earlier text kept once for the rollback)
  if md5(v_view) = c_view_src then
    insert into public.zella_migration_values (migration, key, value) values ('zella_vapi_recording_30_days', 'calls_view', to_jsonb(v_view))
    on conflict (migration, key) do nothing;
    if position(c_view_old in v_view) = 0 then raise exception 'VERSION_MISMATCH: calls_view'; end if;
    execute 'create or replace view public.calls_view with (security_invoker = false, security_barrier = true) as ' || replace(v_view, c_view_old, c_view_new);
    if md5(pg_get_viewdef('public.calls_view'::regclass)) <> c_view_tgt then raise exception 'VERSION_MISMATCH: calls_view came out different'; end if;
  end if;

  -- ---- 3, 4, 6. the three functions
  for f in select x from jsonb_array_elements(fns) x loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(f ->> 0);
    if md5(v_src) = f ->> 1 then
      execute replace(pg_get_functiondef(to_regprocedure(f ->> 0)), f ->> 3, f ->> 4);
    end if;
  end loop;
end $$;
commit;
