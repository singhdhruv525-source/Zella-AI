-- Zella Voice: an emergency call's one callback keeps its wording when the transfer failure is reported late (owner
-- decision D-108, 5 Dec 2026; AI-20, D-95, ARC-7, DB-8).
--
-- WHY: when an emergency call's transfer failed and the provider reported 'failed' later, the calls trigger
-- (zella_calls_to_callbacks) cancelled the system "EMERGENCY - " needs_human callback of the call before queuing a
-- generic urgent 'transfer_failed' one. One open callback (D-95), but staff saw "The caller asked for a person ..." and
-- the emergency's words were only on the cancelled row. In the other order (the failure first, then the emergency on
-- the same call) zella_create_callback's merge (zella_one_callback_per_transfer.sql) kept the generic words and put the
-- emergency's in the note.
-- WHAT (one place: the shared writer's merge, ARC-7):
--   1. zella_calls_to_callbacks: a failed transfer no longer cancels the call's system needs_human callback; it closes it
--      only when the transfer connected, as before. The urgent 'transfer_failed' then lands on that open callback
--      through zella_create_callback's merge, as 'no_one_available' already did: urgent, its words kept, the transfer's
--      words added to the note once. This also applies to a call that is not an emergency (one urgent callback with
--      both reasons, the same as D-95's other paths), and no callback is cancelled for it any more.
--   2. zella_create_callback's merge: when the new words are an emergency's ("EMERGENCY - ") and the kept callback's are
--      not, the emergency's words become its summary and the earlier words go to the note ("Also: ..."). Priority stays
--      the higher one (urgent). The same happens when the call's open callback has the same reason as the emergency
--      (a person was asked for, then the emergency): it is merged the same way, not overwritten by the plain upsert.
--      Nothing else of the merge changes; a different call or business is never merged.
-- No row is deleted or rewritten; callbacks cancelled before this file stay as they are.
-- VERSION GUARD (DB-3): zella_calls_to_callbacks must be production's d806852d3bbdfa0a6e8e99e80ac7f370 (new
-- 0c55bd05c3063df786fc7606814b6faa), zella_create_callback must be
-- zella_one_callback_per_transfer.sql's (ec3f0e9970104a025bacea3aef99770f, or 2b572c080084f3d1a6e3b9a9bd7e8084 on
-- sql/zella_contact_window.sql's), or already this file's. Otherwise VERSION_MISMATCH and nothing changes. The versions
-- replaced are archived first (zella_function_archive, migration 'zella_emergency_callback_late_failure').
-- DEPENDS ON: sql/zella_tool_policy_shared.sql (#235), then sql/zella_one_callback_per_transfer.sql (#278). Runs at read
-- committed only, under the schema change lock (docs/admin/DEPLOY_ORDER.md, "One schema change at a time").
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; both functions keep their owner and grants (server only).
-- VERIFY: the two md5s in the constants below (select md5(pg_get_functiondef('public.zella_calls_to_callbacks()'::regprocedure)); ...).
-- TESTS: tests/emergency_callback_late_failure/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_emergency_callback_late_failure_rollback.sql restores both exactly; run it
-- before #278's rollback (newest first).
-- DEPLOY: database only, after #235's and #278's files, with the owner's approval (NN-4).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  t constant text := 'public.zella_calls_to_callbacks()';
  s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)';
  t_old constant text := 'd806852d3bbdfa0a6e8e99e80ac7f370';
  t_new constant text := '0c55bd05c3063df786fc7606814b6faa';
  s_map constant jsonb := '{"ec3f0e9970104a025bacea3aef99770f": "390f79e37a3b67eeda87d2761b2a8904", "2b572c080084f3d1a6e3b9a9bd7e8084": "123b04a2f90762fc4b2af5ba5f0806b4"}';
  t1 constant text := $o$  -- connected: a person took the call; failed: the urgent transfer_failed callback below replaces this one
  if coalesce(v_row ->> 'transfer_status', '') in ('connected', 'failed') and coalesce(v_old ->> 'transfer_status', '') not in ('connected', 'failed') then$o$;
  t1n constant text := $n$  -- connected: a person took the call. A failed transfer no longer cancels it (zella_emergency_callback_late_failure,
  -- D-108): zella_create_callback lands the urgent transfer_failed below on it, so an emergency keeps its words
  if coalesce(v_row ->> 'transfer_status', '') = 'connected' and coalesce(v_old ->> 'transfer_status', '') not in ('connected', 'failed') then$n$;
  s1 constant text := $o$         set priority = case when v_priority = 'urgent' or c.priority = 'urgent' then 'urgent' when v_priority = 'high' or c.priority = 'high' then 'high' else 'normal' end,
$o$;
  s1n constant text := $n$         set priority = case when v_priority = 'urgent' or c.priority = 'urgent' then 'urgent' when v_priority = 'high' or c.priority = 'high' then 'high' else 'normal' end,
             -- zella_emergency_callback_late_failure (D-108): an emergency's words become the summary, the earlier words go to the note
             summary = case when x.emergency then left(p_summary, 1000) else c.summary end,
$n$;
  s2 constant text := $o$                       case when nullif(trim(coalesce(p_summary, '')), '') is not null and left(p_summary, 1000) is distinct from b.summary then 'Also: ' || left(trim(p_summary), 500) end,
$o$;
  s2n constant text := $n$                       case when coalesce(p_summary, '') like 'EMERGENCY - %' and coalesce(b.summary, '') not like 'EMERGENCY - %'
                            then case when nullif(trim(coalesce(b.summary, '')), '') is not null then 'Also: ' || left(trim(b.summary), 500) end
                            when nullif(trim(coalesce(p_summary, '')), '') is not null and left(p_summary, 1000) is distinct from b.summary then 'Also: ' || left(trim(p_summary), 500) end,
$n$;
  s3 constant text := $o$                            then 'Number given: ' || left(trim(p_contact_number), 30) || '.' end), '') as also
$o$;
  s3n constant text := $n$                            then 'Number given: ' || left(trim(p_contact_number), 30) || '.' end), '') as also,
                     coalesce(p_summary, '') like 'EMERGENCY - %' and coalesce(b.summary, '') not like 'EMERGENCY - %' as emergency
$n$;
  -- the same reason too (CodeAnt on #292): an emergency's words for a call whose open callback of the same reason has
  -- other words land on that callback through the same merge, so the earlier words go to the note
  s4 constant text := $o$     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed') and c.reason <> v_reason
$o$;
  s4n constant text := $n$     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed')
       and (c.reason <> v_reason or (coalesce(p_summary, '') like 'EMERGENCY - %' and coalesce(c.summary, '') not like 'EMERGENCY - %'))
$n$;
  td text; th text; sd text; sh text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(t) is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  td := pg_get_functiondef(t::regprocedure); th := md5(td);
  sd := pg_get_functiondef(s::regprocedure); sh := md5(sd);
  if th = t_new and sh in (select value from jsonb_each_text(s_map)) then return; end if;   -- already this file's
  if th <> t_old or not s_map ? sh then
    raise exception 'VERSION_MISMATCH: % (%) or % (%) is not a version this file was written for; apply sql/zella_tool_policy_shared.sql and sql/zella_one_callback_per_transfer.sql first', t, th, s, sh;
  end if;
  if (length(td) - length(replace(td, t1, ''))) / length(t1) <> 1
     or (length(sd) - length(replace(sd, s1, ''))) / length(s1) <> 1
     or (length(sd) - length(replace(sd, s2, ''))) / length(s2) <> 1
     or (length(sd) - length(replace(sd, s3, ''))) / length(s3) <> 1
     or (length(sd) - length(replace(sd, s4, ''))) / length(s4) <> 1 then
    raise exception 'VERSION_MISMATCH: the parts this file changes are not there exactly once';
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values
    ('zella_emergency_callback_late_failure', t, td, th), ('zella_emergency_callback_late_failure', s, sd, sh)
  on conflict (migration, signature) do nothing;
  execute replace(td, t1, t1n);
  execute replace(replace(replace(replace(sd, s1, s1n), s2, s2n), s3, s3n), s4, s4n);
  if md5(pg_get_functiondef(t::regprocedure)) <> t_new or md5(pg_get_functiondef(s::regprocedure)) <> s_map ->> sh then
    raise exception 'PATCH_FAILED: the patched functions are not this file''s versions (%, %)',
      md5(pg_get_functiondef(t::regprocedure)), md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;
commit;
