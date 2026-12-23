-- Zella Voice: the retention run removes real transcripts only, and never the same call twice (found 22 Dec 2026; PRV-4,
-- D-13, D-27, NN-11, ARC-7).
-- WHY: a call whose transcript was never kept, or was already removed, holds a short marker instead ("Not kept. ...",
--   "Removed under the retention policy."). zella_retention_candidates knew only the last one, so it listed a "Not kept."
--   call as a transcript to remove; zella_recording_calls_trg wrote the marker straight back, and the daily run took the
--   same oldest 1000 calls 50 times every night. It recorded removals that did not happen, and with 1000 such calls it
--   never reached a real transcript behind them, which then stayed past its 90 days. Nothing was affected in
--   production: retention_purge_enabled is off.
-- WHAT:
--   1. zella_transcript_kept(text) (new, server only): whether a transcript holds words of the call: not blank, and not
--      exactly one of the four markers. Words that only start like a marker are a transcript and still go.
--   2. zella_retention_candidates: the call_transcripts part lists only those. The dry run (zella_retention_preview) and
--      the approved purge runs (zella_retention_run_request, zella_retention_run_execute) read it too, so their counts and
--      their limit of 1000 are right as well; a run asked for before this file skips the marker rows it listed.
--   3. zella_retention_auto_run: each batch starts after the last call of the batch before, so one run can't take the same
--      call twice whatever is written back; it counts and audits only what is really gone after the update.
-- UNCHANGED: the switch, the legal approval per kind, the periods, the legal hold (and its lock), the 50 batches of 1000,
--   and which calls are queued for deletion at the voice provider (D-291). Applying it removes nothing.
-- WHO CAN DO WHAT AFTER: as before (create or replace keeps owner and grants; the new function is for the server only).
-- VERSION GUARD (DB-3): both functions are production's version (archived first) or this file's, and the new one is absent
--   or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change
--   lock. Safe to run twice (DB-2). No table is changed or locked.
-- VERIFY: tests/retention_real_transcripts/run.sh (isolated database only).
-- ROLLBACK: sql/rollback/zella_retention_real_transcripts_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4), and is needed before retention_purge_enabled is
-- turned on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_retention_candidates(text,timestamp with time zone)": ["ff113528f6cb3638216e8d9ccad55f26", "676e0ec9566fd3d43cebcd5d8158819a"],
    "public.zella_retention_auto_run()": ["28be9e3396fbe993c2925160a9424db5", "6c517b8953125620b79408d9ec584854"]
  }';
  c_helper constant text := '8be27c5a02e34453ada4e10d1bef6d28';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_transcript_kept(text)'))) <> c_helper then   -- absent: null, passes
    raise exception 'VERSION_MISMATCH: a different zella_transcript_kept already exists';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_retention_real_transcripts', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_retention_real_transcripts' and z.signature = s
                    and z.definition_md5 = known -> s ->> 0 and md5(z.definition) = known -> s ->> 0) then
      raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', s;
    end if;
  end loop;
end $$;

-- 1. what counts as a transcript
create or replace function public.zella_transcript_kept(p_transcript text) returns boolean
language sql immutable set search_path = '' as $$
  -- the one place that says which transcripts hold no words of the call: the exact texts the code writes in place of one
  -- (zella_recording_calls_trg, zella_call_recording_optout, zella_retention_auto_run, zella_retention_run_execute). The
  -- whole text must be one of them: a call whose own words only start the same way is a transcript
  select length(btrim(coalesce(p_transcript, ''))) > 0 and p_transcript not in (
    'Removed under the retention policy.',
    'Not kept. Call transcripts are off for this business.',
    'Not kept. The caller asked not to be recorded.',
    'Not kept. The call ended before the opening finished.')
$$;
revoke all on function public.zella_transcript_kept(text) from public, anon, authenticated;
grant execute on function public.zella_transcript_kept(text) to service_role;

-- 2. what is past its period (only the call_transcripts part changes)
CREATE OR REPLACE FUNCTION public.zella_retention_candidates(p_class text, p_cutoff timestamp with time zone)
 RETURNS TABLE(source text, row_id uuid, business_id uuid, dated timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select 'calls', c.id, c.business_id, coalesce(c.ended_at, c.created_at) from public.calls c
   where p_class = 'call_recordings' and c.recording_url is not null and coalesce(c.ended_at, c.created_at) < p_cutoff
     and public.zella_recording_past_period(c.business_id, coalesce(c.ended_at, c.created_at))
     and not public.zella_retention_on_hold(c.business_id)
  union all
  select 'calls', c.id, c.business_id, coalesce(c.ended_at, c.created_at) from public.calls c
   where p_class = 'call_transcripts' and public.zella_transcript_kept(c.transcript)   -- zella_retention_real_transcripts: never a marker or a blank one
     and coalesce(c.ended_at, c.created_at) < p_cutoff
     and not public.zella_retention_on_hold(c.business_id)
  union all
  select 'sms_messages', m.id, m.business_id, m.created_at from public.sms_messages m
   where p_class = 'message_bodies' and m.message_body is not null and m.created_at < p_cutoff and not public.zella_retention_on_hold(m.business_id)
  union all
  select 'email_messages', m.id, m.business_id, m.created_at from public.email_messages m
   where p_class = 'message_bodies' and (m.body_text is not null or m.body_html is not null) and m.created_at < p_cutoff
     and not public.zella_retention_on_hold(m.business_id)
  union all
  select 'conversation_messages', m.id, m.business_id, m.created_at from public.conversation_messages m
   where p_class = 'message_bodies' and m.content is not null and m.created_at < p_cutoff and not public.zella_retention_on_hold(m.business_id)
  union all
  select 'audit_logs', a.id, a.business_id, a.created_at from public.audit_logs a
   where p_class = 'audit_logs' and a.created_at < p_cutoff and (a.business_id is null or not public.zella_retention_on_hold(a.business_id))
  union all
  select 'business_verification_documents', d.id, d.business_id, d.updated_at from public.business_verification_documents d
   where p_class = 'documents_replaced' and d.status = 'replaced' and d.updated_at < p_cutoff and not public.zella_retention_on_hold(d.business_id)
     and not exists (select 1 from public.retention_removed_files f where f.document_id = d.id)
  union all
  select 'business_verification_documents', d.id, d.business_id, d.reviewed_at from public.business_verification_documents d
   where p_class = 'documents_owner_id_verified' and d.kind = 'owner_identity' and d.status = 'verified' and d.reviewed_at < p_cutoff
     and not public.zella_retention_on_hold(d.business_id) and not exists (select 1 from public.retention_removed_files f where f.document_id = d.id)
  union all
  select 'business_verification_documents', d.id, d.business_id, b.cancelled_at from public.business_verification_documents d
    join public.businesses b on b.id = d.business_id
   where p_class = 'documents_cancelled_business' and b.cancelled_at is not null and b.cancelled_at < p_cutoff
     and not public.zella_retention_on_hold(d.business_id) and not exists (select 1 from public.retention_removed_files f where f.document_id = d.id)
  union all
  select 'businesses', b.id, b.id, b.cancelled_at from public.businesses b
   where p_class = 'cancelled_business' and b.cancelled_at is not null and b.cancelled_at < p_cutoff
     and (b.retention_until is null or b.retention_until < now()) and not public.zella_retention_on_hold(b.id);
$function$;

-- 3. the daily run
CREATE OR REPLACE FUNCTION public.zella_retention_auto_run()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare k text; p public.data_retention_policies; v_ids uuid[]; v_out jsonb := '{}'::jsonb; v_n integer; v_total integer; v_batch integer; v_at timestamptz; v_id uuid;
        pr public.data_retention_policies; pt public.data_retention_policies; v_q integer := 0;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'retention_purge_enabled'), false) then
    return jsonb_build_object('skipped', 'switched_off');
  end if;
  -- the same lock as lane G's purges and zella_legal_hold_place: a hold never lands between the selection and the removal
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  foreach k in array array['call_recordings', 'call_transcripts'] loop
    select * into p from public.data_retention_policies where data_class = k;
    if p.data_class is null or p.legal_status <> 'approved' then v_out := v_out || jsonb_build_object(k, 'legal_review_pending'); continue; end if;
    v_total := 0; v_at := null; v_id := null;
    -- batches of 1000 until nothing is due, at most 50 a run (50 000 calls), so a backlog clears within the run
    for v_batch in 1..50 loop
      /* zella_retention_real_transcripts: each batch starts after the last call of the one before, so a run never takes the
         same call twice, whatever a trigger writes back */
      select coalesce(array_agg(c.row_id), '{}'), (array_agg(c.dated order by c.dated desc, c.row_id desc))[1], (array_agg(c.row_id order by c.dated desc, c.row_id desc))[1]
        into v_ids, v_at, v_id from (
        select x.row_id, x.dated from public.zella_retention_candidates(k, now() - make_interval(days => p.days)) x
         where x.source = 'calls' and (v_id is null or (x.dated, x.row_id) > (v_at, v_id)) order by x.dated, x.row_id limit 1000) c;
      exit when cardinality(v_ids) = 0;
      if k = 'call_recordings' then
        with u as (update public.calls set recording_url = null where id = any (v_ids) and recording_url is not null returning recording_url)
        select count(*) into v_n from u where u.recording_url is null;
      else
        with u as (update public.calls set transcript = 'Removed under the retention policy.'
                    where id = any (v_ids) and public.zella_transcript_kept(transcript) returning transcript)
        select count(*) into v_n from u where not public.zella_transcript_kept(u.transcript);   -- only what is really gone
      end if;
      v_total := v_total + v_n;
    end loop;
    v_out := v_out || jsonb_build_object(k, v_total);
    if v_total > 0 then
      insert into public.audit_logs (business_id, user_id, action, entity_type, new_data)
      values (null, null, 'retention.auto_purge', 'data_retention_policy', jsonb_build_object('data_class', k, 'days', p.days, 'removed', v_total));
    end if;
  end loop;
  -- the copy at Vapi is deleted when the business's recording period passes (owner, 13 Dec 2026, D-291: no own copy of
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
         and not public.zella_retention_on_hold(c.business_id)
         and not exists (select 1 from public.provider_deletions d where d.provider = 'vapi' and d.object_kind = 'call' and d.external_id = c.external_call_id)
       limit 50000)
    select count(*) filter (where queued) into v_q from q;
    v_out := v_out || jsonb_build_object('vapi_queued', v_q);
  end if;
  return v_out;
end $function$;

-- each came out as this file's version, or nothing changes
do $$
declare s text;
  known constant jsonb := '{
    "public.zella_retention_candidates(text,timestamp with time zone)": ["ff113528f6cb3638216e8d9ccad55f26", "676e0ec9566fd3d43cebcd5d8158819a"],
    "public.zella_retention_auto_run()": ["28be9e3396fbe993c2925160a9424db5", "6c517b8953125620b79408d9ec584854"]
  }';
  c_helper constant text := '8be27c5a02e34453ada4e10d1bef6d28';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_transcript_kept(text)'::regprocedure)) <> c_helper then raise exception 'VERSION_MISMATCH: zella_transcript_kept came out different'; end if;
end $$;
commit;
