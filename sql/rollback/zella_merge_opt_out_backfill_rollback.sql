-- Rollback of sql/zella_merge_opt_out_backfill.sql (owner decision D-261): exact. It deletes only the opt-out rows that
-- file added (evidence.backfill = "zella_merge_opt_out_backfill", with exactly the evidence that file wrote) and takes
-- off only the marks it wrote (merged_at, merge_of and backfill_mark, where backfill_mark still equals them), so every
-- other row, and every row it touched, is exactly as before the file. Before changing anything it refuses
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
  for b in select distinct c.business_id from public.contact_consents c
            where jsonb_typeof(c.evidence) = 'object'
              and (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill' or c.evidence ? 'backfill_mark')
            order by c.business_id loop
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || b.business_id::text, 0));
  end loop;
  -- every check first; the rows are locked, so nothing changes them between the check and the change
  perform 1 from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object'
     and (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill' or c.evidence ? 'backfill_mark')
   for update;
  select count(*) into v_bad from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'
     and (c.status <> 'opted_out' or c.source <> 'system' or c.recorded_by is not null
          or c.evidence - array['carried_by_merge', 'from', 'backfill', 'backfill_merge'] <> '{}'::jsonb
          or c.evidence -> 'carried_by_merge' is distinct from 'true'::jsonb);
  if v_bad > 0 then
    raise exception 'ROLLBACK_DRIFT: % opt-out row(s) this file added changed since (moved or re-marked); nothing changed', v_bad;
  end if;
  select count(*) into v_bad from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'backfill_mark'
     and (jsonb_typeof(c.evidence -> 'backfill_mark') <> 'object'
          or c.evidence -> 'merged_at' is distinct from c.evidence -> 'backfill_mark' -> 'merged_at'
          or c.evidence -> 'merge_of' is distinct from c.evidence -> 'backfill_mark' -> 'merge_of');
  if v_bad > 0 then
    raise exception 'ROLLBACK_DRIFT: % marked row(s) carry another merge time than this file wrote; nothing changed', v_bad;
  end if;
  delete from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill';
  update public.contact_consents c set evidence = c.evidence - array['merged_at', 'merge_of', 'backfill_mark']
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'backfill_mark';
end $$;

commit;
