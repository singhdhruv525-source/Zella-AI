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
--      (a person was asked for, then the emergency) and the same number: it is merged the same way, not overwritten by
--      the plain upsert. An emergency that gives another number keeps its own callback to that number (#725).
--      An emergency that gives another number never lands on a callback to a different number, in either order: it keeps
--      or makes its own callback to the number given (#725's rule), and when the call's transfer callback (to the
--      caller ID) came first, its words go to the emergency's note and it stays as it is, as in the other order (CodeAnt
--      on #292).
--   3. zella_create_callback refuses a call that isn't the business's (TENANT_MISMATCH), as it refuses another
--      business's customer or appointment (TEN-5, TEN-7; CodeAnt on #292).
--   4. On the live-callback key's conflict (#725: the same business, number, reason and customer), the note the insert
--      brings (the transfer's words collected for an emergency's own callback, or the moved-time note) is added to the
--      kept callback's note once, never dropped (CodeAnt nitpick on #292). What is lost when the note is full: its
--      oldest words. The note keeps its newest 998 characters behind the marker "… " (once), so the words just added and
--      #235's "The caller also asked for a person." sentence always stay (reviews of #292).
--      Nothing else of the merge changes; a different call or business is never merged.
-- No row is deleted or rewritten; callbacks cancelled before this file stay as they are.
-- VERSION GUARD (DB-3), exact pairs: zella_calls_to_callbacks must be production's d806852d3bbdfa0a6e8e99e80ac7f370 (new
-- 0c55bd05c3063df786fc7606814b6faa), and zella_create_callback zella_one_callback_per_transfer.sql's on #725's key:
-- b4101afb7bd7287d40e8f73e877719b4 (new 0c1142fb262d5883b2b7545d9766ec3f) or, on sql/zella_contact_window.sql's,
-- 2390e0c9ea43b34471c738d53e7aa705 (new 5f43e8e3122f1e88f58bd4f3d1d92bd4). Otherwise VERSION_MISMATCH and nothing
-- changes. The versions replaced are archived first (zella_function_archive, migration
-- 'zella_emergency_callback_late_failure'); a re-run on this file's versions checks that both archived originals are
-- the paired ones, whole, or stops with VERSION_MISMATCH.
-- DEPENDS ON: sql/zella_tool_policy_shared.sql (#235), then sql/zella_one_callback_per_transfer.sql (#278), with #725's
-- sql/zella_callback_customer.sql (on production since 7 Dec 2026) under both; docs/admin/deploy-order.txt lists this
-- file right after #278's, and no later pending file changes either function. Runs at read
-- committed only, under the schema change lock (docs/admin/DEPLOY_ORDER.md, "One schema change at a time").
-- LOCKS: as #278's writer; the merge takes the call's open callback with FOR UPDATE. In the rare case that staff relink
-- that exact callback at the same instant, the zella_callback_combine trigger (#725) can take the same rows in the other
-- order; Postgres then detects the deadlock and cancels one side, which changes nothing and can be retried.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; both functions keep their owner and grants (server only).
-- VERIFY: the two md5s in the constants below (select md5(pg_get_functiondef('public.zella_calls_to_callbacks()'::regprocedure)); ...).
-- TESTS: tests/emergency_callback_late_failure/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_emergency_callback_late_failure_rollback.sql restores both exactly, only
-- from the paired archived originals (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_DRIFT); run it before #278's rollback (newest
-- first).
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
  -- zella_create_callback: the versions this file is written for (#278's, on #235 with #725's callback key, on
  -- production's function and on contact window's) and, at the same place, what each becomes (exact pairs)
  s_from constant text[] := array['b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705'];
  s_to constant text[] := array['0c1142fb262d5883b2b7545d9766ec3f', '5f43e8e3122f1e88f58bd4f3d1d92bd4'];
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
  -- other words land on that callback through the same merge, so the earlier words go to the note. Only for the same
  -- number: an emergency that gives another number to call keeps its own callback to that number, as #725 built it
  -- (tests/callback_customer/behavior.sql case 8), never a note on a callback to the caller ID
  s4 constant text := $o$     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed') and c.reason <> v_reason
$o$;
  s4n constant text := $n$     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed')
       and (c.reason <> v_reason or (coalesce(p_summary, '') like 'EMERGENCY - %' and coalesce(c.summary, '') not like 'EMERGENCY - %'
                                     and public.zella_digits(c.contact_number) is not distinct from public.zella_digits(p_contact_number)))
       -- an emergency that gives another number never lands on a callback to a different number, whatever its reason
       -- (CodeAnt on #292): it keeps its own callback to the number given, as #725 builds it
       and not (coalesce(p_summary, '') like 'EMERGENCY - %'
                and public.zella_digits(c.contact_number) is distinct from public.zella_digits(p_contact_number))
$n$;
  -- the emergency's own callback to the number given takes the words of the call's open transfer callback (to the caller
  -- ID) in its note, as the other order does (case 9); that callback stays as it is (CodeAnt on #292, D-108)
  s5 constant text := $o$  if v_id is null then
  insert into public.callbacks (business_id, customer_id, contact_unverified, call_id, appointment_id, reason, priority, status, contact_number, summary,
$o$;
  s5n constant text := $n$  if v_id is null then
  if v_reason in ('needs_human', 'transfer_failed') and p_call_id is not null and coalesce(p_summary, '') like 'EMERGENCY - %' then
    select nullif(concat_ws(' ', v_note, string_agg('Also: ' || left(trim(c.summary), 500), ' ' order by c.created_at, c.id)), '') into v_note
      from public.callbacks c
     where c.business_id = p_business_id and c.call_id = p_call_id and c.reason in ('needs_human', 'transfer_failed')
       and c.status not in ('completed', 'cancelled', 'needs_review') and coalesce(c.summary, '') not like 'EMERGENCY - %'
       and nullif(trim(coalesce(c.summary, '')), '') is not null
       and public.zella_digits(c.contact_number) is distinct from public.zella_digits(p_contact_number);
  end if;
  insert into public.callbacks (business_id, customer_id, contact_unverified, call_id, appointment_id, reason, priority, status, contact_number, summary,
$n$;
  -- a call named by the writer must be this business's, as a customer and an appointment must (TEN-5, TEN-7; CodeAnt on
  -- #292: another business's writer naming this business's call put a callback under itself)
  s6 constant text := $o$    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the appointment is not one of this business''s';
  end if;
$o$;
  s6n constant text := $n$    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the appointment is not one of this business''s';
  end if;
  if p_call_id is not null and not exists (select 1 from public.calls k where k.id = p_call_id and k.business_id = p_business_id) then
    raise exception using errcode = '23514', message = 'TENANT_MISMATCH: the call is not one of this business''s';
  end if;
$n$;
  -- the live-callback key's conflict (#725: business, number, reason, customer): the note the insert brings (the words
  -- collected above for an emergency's own callback, or the moved-time note) is added to the kept callback's note, once,
  -- never dropped (CodeAnt nitpick on #292). Past 1,000 characters the OLDEST words go: the note keeps its newest 998
  -- characters (the words just added, and #235's "The caller also asked for a person." sentence, are at its end) behind
  -- the marker "… ", which a note already shortened carries only once (reviews of #292)
  s7 constant text := $o$                note = case when callbacks.summary like 'EMERGENCY - %' and coalesce(excluded.summary, '') not like 'EMERGENCY - %'
                             and position('The caller also asked for a person.' in coalesce(callbacks.note, '')) = 0
                            then left(coalesce(callbacks.note || ' ', '') || 'The caller also asked for a person.', 1000) else callbacks.note end,
$o$;
  s7n constant text := $n$                note = (select case when f.t is null or length(f.t) <= 1000 then f.t else '… ' || right(regexp_replace(f.t, '^… ', ''), 998) end
                          from (select nullif(concat_ws(' ', m.n, case when nullif(trim(coalesce(excluded.note, '')), '') is not null and position(excluded.note in coalesce(m.n, '')) = 0 then excluded.note end), '') as t
                                  from (select case when callbacks.summary like 'EMERGENCY - %' and coalesce(excluded.summary, '') not like 'EMERGENCY - %'
                                                     and position('The caller also asked for a person.' in coalesce(callbacks.note, '')) = 0
                                                    then coalesce(callbacks.note || ' ', '') || 'The caller also asked for a person.' else callbacks.note end as n) m) f),   -- zella_emergency_callback_late_failure: excluded.note kept; a full note loses its oldest words
$n$;
  td text; th text; sd text; sh text; i integer; ta record; sa record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(t) is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  td := pg_get_functiondef(t::regprocedure); th := md5(td);
  sd := pg_get_functiondef(s::regprocedure); sh := md5(sd);
  i := array_position(s_to, sh);
  if th = t_new and i is not null then
    -- already this file's: a re-run changes nothing, and only while both archived originals are the ones these versions
    -- were made from (whole: their text matches their checksum), so the rollback can always put them back
    select * into ta from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = t;
    select * into sa from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure' and signature = s;
    if ta.definition is null or ta.definition_md5 is distinct from t_old or md5(ta.definition) is distinct from t_old
       or sa.definition is null or sa.definition_md5 is distinct from s_from[i] or md5(sa.definition) is distinct from s_from[i] then
      raise exception 'VERSION_MISMATCH: the functions are this file''s versions, but their archived originals are missing or are not % and %', t_old, s_from[i];
    end if;
    return;
  end if;
  i := array_position(s_from, sh);
  if th <> t_old or i is null then
    raise exception 'VERSION_MISMATCH: % (%) or % (%) is not a version this file was written for; apply sql/zella_tool_policy_shared.sql and sql/zella_one_callback_per_transfer.sql first', t, th, s, sh;
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure') then
    raise exception 'VERSION_MISMATCH: archived copies from this file are already there, but the functions are not this file''s versions';
  end if;
  if (length(td) - length(replace(td, t1, ''))) / length(t1) <> 1
     or (length(sd) - length(replace(sd, s1, ''))) / length(s1) <> 1
     or (length(sd) - length(replace(sd, s2, ''))) / length(s2) <> 1
     or (length(sd) - length(replace(sd, s3, ''))) / length(s3) <> 1
     or (length(sd) - length(replace(sd, s4, ''))) / length(s4) <> 1
     or (length(sd) - length(replace(sd, s5, ''))) / length(s5) <> 1
     or (length(sd) - length(replace(sd, s6, ''))) / length(s6) <> 1
     or (length(sd) - length(replace(sd, s7, ''))) / length(s7) <> 1 then
    raise exception 'VERSION_MISMATCH: the parts this file changes are not there exactly once';
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5) values
    ('zella_emergency_callback_late_failure', t, td, th), ('zella_emergency_callback_late_failure', s, sd, sh);
  execute replace(td, t1, t1n);
  execute replace(replace(replace(replace(replace(replace(replace(sd, s1, s1n), s2, s2n), s3, s3n), s4, s4n), s5, s5n), s6, s6n), s7, s7n);
  if md5(pg_get_functiondef(t::regprocedure)) is distinct from t_new or md5(pg_get_functiondef(s::regprocedure)) is distinct from s_to[i] then
    raise exception 'PATCH_FAILED: the patched functions are not this file''s versions (%, %)',
      md5(pg_get_functiondef(t::regprocedure)), md5(pg_get_functiondef(s::regprocedure));
  end if;
end $$;
commit;
