-- Zella Voice: an opt-out wins a tie when a callback to a caller not in the CRM is claimed (owner decision D-247,
-- 6 Dec 2026; NN-8). The same rule as sql/zella_consent_tie_opt_out.sql, for zella_claim_callbacks.
-- WHY: zella_claim_callbacks reads a caller's latest call consent for the number by recorded_at alone, so an opt-in and
--   an opt-out at the same moment left it to chance whether the callback was dialed.
-- WHAT (one exact text edit): that lookup orders `recorded_at desc, (status = 'opted_out') desc`, and an opt-in dated in
--   the future counts only once its time has come while an opt-out always counts (owner ruling on #728, option c), and
--   it never counts an opt-in a customer merge brought in dated after that merge (owner ruling on #728, option B).
--   It reads that merge time through zella_evidence_time (NULL for a bad value, never an error; created here too, the
--   same text as sql/zella_consent_tie_opt_out.sql's, md5-pinned). It reads service-call consent only (purpose 'transactional'), as zella_can_contact does for a customer's callback, so
--   a marketing opt-in never outranks a service opt-out (CodeAnt P1 on #728). Nothing else changes.
-- sql/zella_consent_tie_opt_out.sql now makes the same edit itself (on production's or contact window's version), so the
--   rule holds in every deploy order; when it already did, this file changes nothing (backend review on #728).
-- ORDER: after the messaging safety order (docs/admin/DEPLOY_ORDER.md, step 3, sql/zella_contact_window.sql), whose
--   files change zella_claim_callbacks from production's version and refuse any other. This file accepts only contact
--   window's version (a02b3cdd); on production's (f461b104) or live switches' (0852ba59) it refuses (VERSION_MISMATCH,
--   naming the file to apply first) and changes nothing.
-- VERSION GUARD (DB-3): exact text, checked against its result. Original in zella_function_archive.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (service role only).
-- VERIFY: tests/consent_tie_opt_out/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_consent_tie_callbacks_rollback.sql (exact).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- the one safe reader of a time in consent evidence or customer metadata (ARC-7; the tenant specialist's probe on #728:
-- NN-8, SEC-13, TEN-3). merged_at, merge_of, carried_by_merge, received_at and redirected_from_merged are reserved: only
-- the merge and the consent write guard write them, the guard strips them from any other insert. A value that is not
-- an ISO time with its offset (as jsonb writes a timestamptz) reads as NULL, never an error, so a bad stored value can
-- neither break a write nor a read. Immutable: with its offset given, the result does not depend on the time zone or
-- date style. Server only (every reader is security definer)
do $$ begin
  if to_regprocedure('public.zella_evidence_time(jsonb,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee' then
    raise exception 'VERSION_MISMATCH: zella_evidence_time is not this file''s';
  end if;
end $$;
create or replace function public.zella_evidence_time(p_evidence jsonb, p_key text) returns timestamptz
language plpgsql immutable set search_path = '' as $f$
declare v text;
begin
  if jsonb_typeof(p_evidence) is distinct from 'object' or jsonb_typeof(p_evidence -> p_key) is distinct from 'string' then return null; end if;
  v := p_evidence ->> p_key;
  if v !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,6})?(Z|[+-][0-9]{2}(:?[0-9]{2}(:?[0-9]{2})?)?)$' then return null; end if;
  begin
    return v::timestamptz;
  exception when data_exception then return null;
  end;
end $f$;
revoke all on function public.zella_evidence_time(jsonb, text) from public, anon, authenticated, service_role;
-- the merge time on a consent row is trusted only when the merge ledger confirms it (CodeAnt P2 on #728, ruling: merge
-- provenance comes from the server-only ledger zella_customer_merges, written only by zella_merge_customers): a row's
-- evidence merged_at counts only when the ledger holds a merge in that business of the record named by its merge_of,
-- at exactly that time. Anything else (a value written around the guard, a legacy row, no ledger yet) is NULL: the
-- opt-in then counts as an ordinary row. Never an error. Server only
do $$ begin
  if to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'VERSION_MISMATCH: zella_merge_marker_time is not this file''s';
  end if;
end $$;
create or replace function public.zella_merge_marker_time(p_business_id uuid, p_evidence jsonb) returns timestamptz
language plpgsql stable set search_path = '' as $f$
declare v_at timestamptz := public.zella_evidence_time(p_evidence, 'merged_at'); v_of uuid;
begin
  if v_at is null or jsonb_typeof(p_evidence -> 'merge_of') is distinct from 'string'
     or (p_evidence ->> 'merge_of') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     or to_regclass('public.zella_customer_merges') is null then
    return null;
  end if;
  v_of := (p_evidence ->> 'merge_of')::uuid;
  if exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = v_of and m.merged_at = v_at) then
    return v_at;
  end if;
  return null;
end $f$;
revoke all on function public.zella_merge_marker_time(uuid, jsonb) from public, anon, authenticated, service_role;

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
  -- sql/zella_consent_tie_opt_out.sql already gave production's version the same rule: nothing to do here
  if md5(d) = '994dac9122ca3eb7f73106a6595aeadd' and exists (select 1 from public.zella_function_archive a where a.migration = 'zella_consent_tie_opt_out'
       and a.signature = s and md5(a.definition) = a.definition_md5 and a.definition_md5 = 'f461b104451734eb97ab673d9dcce9e0') then
    return;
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
commit;
