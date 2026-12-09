-- Zella Voice: an opt-out wins a tie when a callback to a caller not in the CRM is claimed (owner decision D-247,
-- 6 Dec 2026; NN-8). The same rule as sql/zella_consent_tie_opt_out.sql, for zella_claim_callbacks.
-- WHY: zella_claim_callbacks reads a caller's latest call consent for the number by recorded_at alone, so an opt-in and
--   an opt-out at the same moment left it to chance whether the callback was dialed.
-- WHAT (one exact text edit): that lookup orders `recorded_at desc, (status = 'opted_out') desc`, and an opt-in dated in
--   the future counts only once its time has come while an opt-out always counts (owner ruling on #728, option c), and
--   it never counts an opt-in a customer merge brought in dated after that merge (owner ruling on #728, option B).
--   It reads that merge time through zella_merge_marker_time (sql/zella_merge_ledger.sql): it counts only when the
--   merge ledger confirms it. It reads service-call consent only (purpose 'transactional'), as zella_can_contact does for a customer's callback, so
--   a marketing opt-in never outranks a service opt-out (CodeAnt P1 on #728). Nothing else changes.
-- sql/zella_consent_tie_opt_out.sql makes the same edit itself on contact window's version (it refuses production's and
--   live switches' versions; ruling on #728, CodeAnt 4835721674); when it already did, this file changes nothing
--   (backend review on #728). Production's version with the rule added (994dac91, an earlier build of that file) is not
--   accepted: no file makes it any more.
-- ORDER: after the messaging safety order (docs/admin/DEPLOY_ORDER.md, step 3, sql/zella_contact_window.sql), whose
--   files change zella_claim_callbacks from production's version and refuse any other. This file accepts only contact
--   window's version (a02b3cdd); on production's (f461b104) or live switches' (0852ba59) it refuses (VERSION_MISMATCH,
--   naming the file to apply first) and changes nothing.
-- NEEDS: sql/zella_merge_ledger.sql first (shared with #726: zella_evidence_time, the merge ledger and
--   zella_merge_marker_time, which every merge time below is read through); before it, VERSION_MISMATCH naming it.
-- VERSION GUARD (DB-3): exact text, checked against its result. Original in zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (service role only).
-- VERIFY: tests/consent_tie_opt_out/run.sh (isolated Postgres only).
-- IN FLIGHT: callbacks to a caller not in the CRM that the claim handed to the workflow before this file ('in_progress')
--   and that the new rule refuses are cancelled (do_not_contact), under a 2 second lock wait (CodeAnt on #728; below).
-- ROLLBACK: sql/rollback/zella_consent_tie_callbacks_rollback.sql (exact; the cancelled callbacks stay cancelled, NN-8).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- sql/zella_merge_ledger.sql first (shared with #726): zella_evidence_time, the merge ledger and zella_merge_marker_time,
-- exactly that file's
do $$ begin
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee'
     or to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78'
     or to_regclass('public.zella_customer_merges') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first';
  end if;
end $$;


do $$
declare
  s constant text := 'public.zella_claim_callbacks(integer)';
  v_from constant text := 'a02b3cdd66649320c5037a3447eddec9';
  v_to constant text := '31f7d8005535f2fdec7291af6dd30fe1';
  o constant text := $o$order by k.recorded_at desc limit 1), false);$o$;
  n constant text := $n$and k.purpose = 'transactional' and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                                order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false);   -- zella_consent_tie_callbacks (D-247; #728, c): an opt-out wins a tie, a future-dated opt-in waits for its time$n$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_to then
    -- this file's version, made by this file or by sql/zella_consent_tie_opt_out.sql (which writes the same text on
    -- contact window's version; backend review on #728): its original archived by one of them
    if not exists (select 1 from public.zella_function_archive a where a.migration in ('zella_consent_tie_callbacks', 'zella_consent_tie_opt_out')
                     and a.signature = s and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
    end if;
    return;   -- already applied
  end if;
  if md5(d) = 'f461b104451734eb97ab673d9dcce9e0' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first';
  elsif md5(d) = '0852ba59a692af5bcaf267f21e2655ed' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_contact_window.sql first';
  elsif md5(d) <> v_from then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, md5(d);
  end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
  end if;
  v_new := replace(d, o, n);
  if md5(v_new) <> v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_consent_tie_callbacks', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
-- Calls claimed before this file (CodeAnt on #728): the claim hands a call to the Outbound Calls workflow as
-- 'in_progress', and the workflow dials it with no second check, so a call the old lookup let through could still be
-- dialed, or retried, after this file. Each one the new rule refuses is checked again here, in this transaction:
-- a callback to a caller not in the CRM whose STOP now wins is cancelled, as the claim now does (do_not_contact).
-- Claims wait for this: the tables are locked against row locks and writes (reads go on) until commit, waiting at most 2
-- seconds for the lock (AI-12; past it the file stops, changing nothing, and is run again), so nothing is claimed under
-- the old lookup in between. A call the workflow read in the seconds before this commit may still be dialed once:
-- apply while calls_live is off (docs/admin/DEPLOY_ORDER.md). Not undone by the rollback: an opt-out stays honoured
-- (NN-8). A re-run checks again and changes nothing more.
set local lock_timeout = '2s';
-- the recheck runs while those writes wait, so it has a time limit of its own (review of fec5eaa4, as #285's queued
-- scan): past 2 seconds the file stops and changes nothing
lock table public.callbacks in exclusive mode;
set local statement_timeout = '2s';
update public.callbacks c set status = 'cancelled', outcome = 'do_not_contact', completed_at = now(), updated_at = now()
 where c.status = 'in_progress' and c.auto_call and c.customer_id is null
   and coalesce((select k.status = 'opted_out' from public.contact_consents k
                   where k.business_id = c.business_id and k.channel = 'call' and k.phone_digits = public.zella_digits(c.contact_number)
                     and k.purpose = 'transactional' and (k.status = 'opted_out' or (k.recorded_at <= clock_timestamp() and not coalesce(k.recorded_at > public.zella_merge_marker_time(k.business_id, k.evidence), false)))
                   order by k.recorded_at desc, (k.status = 'opted_out') desc limit 1), false);
set local statement_timeout to default;
commit;
