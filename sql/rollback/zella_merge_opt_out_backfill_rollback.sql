-- Rollback of sql/zella_merge_opt_out_backfill.sql (owner decision D-261): exact. It deletes only the opt-out rows that
-- file added and takes off only the marks it wrote (merged_at, merge_of and backfill_mark), each found by its match to
-- the merge ledger in its own business (an added row: backfill_merge names a ledger merge's dropped record; a marked
-- row: backfill_mark names a ledger merge and its exact time), so every other row, and every row it touched, is
-- exactly as before the file. A row holding one of those keys that matches no ledger merge (a member's, written before
-- #728's guard stripped them; the tenant specialist's probe) is never touched and never blocks it. Before changing anything it refuses
-- (ROLLBACK_DRIFT), changing nothing, if any of those rows changed since: an added row with another status, source or
-- evidence (for example a later merge moved it and marked it), or a marked row whose merge time is no longer the one
-- the file wrote. Removing the added rows takes their opt-outs away again: only with the owner's approval, as for the
-- apply (NN-8, DB-5). Safe to run twice (nothing left, nothing done).
-- LOCK: read committed only (ISOLATION_REQUIRED), the zella_schema_change lock, then the customer-structure lock
-- (exclusive) of every business with such a row, in business id order; every lock waits at most 2 seconds.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
set local lock_timeout = '2s';
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare b record; v_bad integer;
begin
  if to_regclass('public.zella_customer_merges') is null or to_regprocedure('public.zella_evidence_time(jsonb,text)') is null
     or to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null then
    raise exception 'ROLLBACK_DRIFT: the merge ledger is missing (roll this file back before sql/zella_merge_ledger.sql); nothing changed';
  end if;
  -- this file's rows only (the tenant specialist's probe on #728): matched to the merge ledger in their own business. Any
  -- other row holding one of its keys is never touched and never blocks the rollback
  for b in select distinct c.business_id from public.contact_consents c
            where jsonb_typeof(c.evidence) = 'object' and ((c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence ->> 'backfill_merge')) or (jsonb_typeof(c.evidence -> 'backfill_mark') = 'object'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence -> 'backfill_mark' ->> 'merge_of'
                           and m.merged_at = public.zella_evidence_time(c.evidence -> 'backfill_mark', 'merged_at'))))
            order by c.business_id loop
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || b.business_id::text, 0));
  end loop;
  -- every check first; the rows are locked, so nothing changes them between the check and the change
  perform 1 from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and ((c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence ->> 'backfill_merge')) or (jsonb_typeof(c.evidence -> 'backfill_mark') = 'object'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence -> 'backfill_mark' ->> 'merge_of'
                           and m.merged_at = public.zella_evidence_time(c.evidence -> 'backfill_mark', 'merged_at'))))
   for update;
  select count(*) into v_bad from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence ->> 'backfill_merge'))
     and (c.status <> 'opted_out' or c.source <> 'system' or c.recorded_by is not null
          or c.evidence - array['carried_by_merge', 'from', 'backfill', 'backfill_merge'] <> '{}'::jsonb
          or c.evidence -> 'carried_by_merge' is distinct from 'true'::jsonb);
  if v_bad > 0 then
    raise exception 'ROLLBACK_DRIFT: % opt-out row(s) this file added changed since (moved or re-marked); nothing changed', v_bad;
  end if;
  -- a marked row must still be as this file left it: its merge time and merge the ones it wrote, the record it was moved
  -- from that merge's (a later merge that moved it again changes these; read with zella_evidence_uuid, as the apply
  -- matched it, so a merged_from in another letter case is the same record), and no added-row key
  select count(*) into v_bad from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and (jsonb_typeof(c.evidence -> 'backfill_mark') = 'object'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence -> 'backfill_mark' ->> 'merge_of'
                           and m.merged_at = public.zella_evidence_time(c.evidence -> 'backfill_mark', 'merged_at')))
     and (c.evidence -> 'merged_at' is distinct from c.evidence -> 'backfill_mark' -> 'merged_at'
          or c.evidence -> 'merge_of' is distinct from c.evidence -> 'backfill_mark' -> 'merge_of'
          or public.zella_evidence_uuid(c.evidence, 'merged_from') is distinct from public.zella_evidence_uuid(c.evidence -> 'backfill_mark', 'merge_of')
          or c.evidence ?| array['backfill', 'backfill_merge']);
  if v_bad > 0 then
    raise exception 'ROLLBACK_DRIFT: % marked row(s) carry another merge time than this file wrote; nothing changed', v_bad;
  end if;
  delete from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence ->> 'backfill_merge'));
  update public.contact_consents c set evidence = c.evidence - array['merged_at', 'merge_of', 'backfill_mark']
   where jsonb_typeof(c.evidence) = 'object' and (jsonb_typeof(c.evidence -> 'backfill_mark') = 'object'
            and exists (select 1 from public.zella_customer_merges m
                         where m.business_id = c.business_id and m.dropped_id::text = c.evidence -> 'backfill_mark' ->> 'merge_of'
                           and m.merged_at = public.zella_evidence_time(c.evidence -> 'backfill_mark', 'merged_at')));
end $$;

commit;
