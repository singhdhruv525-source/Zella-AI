-- Exact rollback of sql/zella_vapi_recording_30_days.sql: Vapi's copy is again queued only once recordings and
-- transcripts are both approved and the call is past both periods with its transcript removed (the old timing);
-- zella_retention_candidates lists recordings past the policy cutoff alone; calls_view and zella_get_call_recording offer
-- a recording whatever its age; zella_recording_period_days and zella_recording_past_period are removed. calls_view comes
-- back from the text the file kept in zella_migration_values, with its grants and options. No row of any table changes
-- (deletions already queued at Vapi stay queued: never lost, DB-4). Refuses (ROLLBACK_DRIFT, nothing changes) if a
-- definition was changed since. Safe to run twice.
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
  c_view_src constant text := 'c989772614930589957e2a0196ef9e22';
  c_view_tgt constant text := 'f4639c304f716753d0a565daad66e4fa';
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
  f jsonb; v_src text; v_view text; v_old text;
begin
  -- ---- check everything first
  for f in select x from jsonb_array_elements(fns) x loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(f ->> 0);
    if v_src is null or md5(v_src) not in (f ->> 1, f ->> 2) then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f ->> 0; end if;
    if md5(v_src) = f ->> 2 and md5(replace(v_src, f ->> 4, f ->> 3)) <> f ->> 1 then raise exception 'ROLLBACK_DRIFT: %', f ->> 0; end if;
  end loop;
  v_view := pg_get_viewdef('public.calls_view'::regclass);
  if md5(v_view) not in (c_view_src, c_view_tgt) then raise exception 'ROLLBACK_DRIFT: calls_view has changed since this migration'; end if;
  if md5(v_view) = c_view_tgt then
    select value #>> '{}' into v_old from public.zella_migration_values where migration = 'zella_vapi_recording_30_days' and key = 'calls_view';
    if v_old is null or md5(v_old) <> c_view_src then raise exception 'ROLLBACK_DRIFT: the earlier calls_view text was not kept'; end if;
  end if;

  -- ---- the three functions, then the view, then the two new functions (nothing uses them any more)
  for f in select x from jsonb_array_elements(fns) x loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(f ->> 0);
    if md5(v_src) = f ->> 2 then
      execute replace(pg_get_functiondef(to_regprocedure(f ->> 0)), f ->> 4, f ->> 3);
    end if;
  end loop;
  if md5(v_view) = c_view_tgt then
    execute 'create or replace view public.calls_view with (security_invoker = false, security_barrier = true) as ' || v_old;
    if md5(pg_get_viewdef('public.calls_view'::regclass)) <> c_view_src then raise exception 'ROLLBACK_DRIFT: calls_view came out different'; end if;
  end if;
  delete from public.zella_migration_values where migration = 'zella_vapi_recording_30_days';
  drop function if exists public.zella_recording_past_period(uuid, timestamptz);
  drop function if exists public.zella_recording_period_days(uuid);
end $$;
commit;
