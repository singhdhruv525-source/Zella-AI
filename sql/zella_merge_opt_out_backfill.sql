-- Zella Voice: a customer merge made before sql/zella_merge_keeps_opt_out.sql never undoes an opt-out (owner decision
-- D-261, 8 Dec 2026, which applies D-247 to merges made before #728; NN-8). ONE-TIME DATA CHANGE (DB-5): applied only
-- with an owner's approval of its own deploy card, after a backup of the rows it can change (docs/admin/DEPLOY_ORDER.md).
-- WHY: production's zella_merge_customers (08ab5747) moved the dropped record's contact_consents rows onto the kept
--   customer with their original dates, marked only with evidence.merged_from, and carried no opt-out. So where the
--   dropped record opted out and the kept record opted in later (or the other way round), the kept customer's latest
--   row is the opt-in and the person can be contacted again. sql/zella_merge_keeps_opt_out.sql fixes every merge from
--   then on and fills the merge ledger (zella_customer_merges) from earlier merges' audit records, but it leaves those
--   earlier merges' consent rows as they are (CodeAnt on #728, thread 4836152514).
-- WHAT, for each merge in the ledger whose moved rows carry no merge time (merged_from without merge_of, that is, made
--   by production's merge), in merge time order:
--   1. MARK: each moved opt-in dated after that merge gets the merge's time (merged_at, merge_of), exactly as the merge
--      marks the rows it moves, so the one consent rule (zella_consent_latest) never counts it; the values written are
--      also kept in evidence.backfill_mark for the rollback. Only rows with none of merged_at, merge_of, backfill_mark.
--   2. CARRY: for each channel and purpose of those moved rows, when the dropped record's latest row dated at or before
--      the merge (its moved rows) or the kept record's (its own rows and its current number's and address's, not this
--      merge's moved ones; with an opt-out this file carried at an earlier merge into the same customer) is an opt-out
--      (an opt-out wins a tie), and nothing was recorded for the kept customer on that channel and purpose after the
--      merge (a later choice counts as usual, option B; a row another merge moved is not one, it is judged at its own
--      merge: the backend review of bba58d3e, a customer that absorbed more than one record), and the kept customer does not
--      already read as opted out (zella_consent_latest): one opt-out row on the customer at the end of the kept record's
--      chain, source 'system', dated at the merge time, evidence {carried_by_merge, from (the record whose opt-out it
--      carries), backfill: "zella_merge_opt_out_backfill", backfill_merge (the dropped record)}. That is the row the
--      merge itself now writes.
--   Never another business's row: every read and write is within the merge's own business (TEN-1).
-- KNOWN LIMITS (each one misses an opt-out: they fail open, NN-11; listed in docs/admin/DEPLOY_ORDER.md):
--   - an opt-out recorded only on the dropped record's number or address is missed where production's merge cleared
--     that number or address (it nulls them) and the kept customer doesn't hold them now;
--   - the kept record's own opt-in dated after the merge can't be told apart from a later START (no row has an insert
--     time), so it counts as a later choice and nothing is carried for that channel and purpose;
--   - a chain of earlier merges whose rows production re-marked (merged_from names the last record they moved from) is
--     judged on that last merge only, so an opt-out only an earlier merge of the chain would have carried is missed.
-- NEEDS: sql/zella_merge_keeps_opt_out.sql applied (its zella_merge_customers 9b47e868, the ledger it filled, and
--   sql/zella_consent_tie_opt_out.sql's zella_consent_latest 5791cc91 and zella_evidence_uuid 89a958a9); before it,
--   VERSION_MISMATCH naming it, nothing changed. It creates no table, function or trigger (one temporary table of the
--   moved rows, zella_mob_moved, dropped at commit).
-- SIZE FIRST (read only): sql/checks/merge_opt_out_backfill_count.sql gives, on production before #728, the merges and
--   the rows this file would mark and add (tested to agree with this file on isolated copies).
-- LOCK: read committed only (ISOLATION_REQUIRED), the zella_schema_change lock, then, in business id order, the
--   customer-structure lock (exclusive) of every business with work to do (a row a production merge moved, or this
--   file's mark), so no merge or consent writer of those businesses runs beside it; every lock waits at most 2 seconds
--   (lock_timeout; customers is on the voice path, AI-12): if one is busy the file fails, changing nothing; retry at a
--   quiet moment. Those businesses' STOP and unsubscribe writes wait while it runs: the moved rows are read once into an
--   indexed temporary table, so the run time grows with the rows, not their square (expected run time on the deploy
--   card, docs/admin/DEPLOY_ORDER.md, from the sizing counts).
-- THIS FILE'S ROWS (the tenant specialist's probe on #728; TEN-3, NN-10): the evidence keys backfill, backfill_mark and
--   backfill_merge are reserved to this file (the consent write guard strips them from every other insert). A row is
--   this file's only when it matches the merge ledger in its own business: an added row, backfill =
--   "zella_merge_opt_out_backfill" and backfill_merge naming a ledger merge's dropped record; a marked row, backfill_mark
--   naming a ledger merge's dropped record (merge_of) and its exact time (merged_at). PRECONDITION: before anything, any
--   other row holding one of those keys (written before #728's guard, which can't be told apart) stops the file,
--   changing nothing, and is reported to the owner.
-- SAFE TO RUN TWICE (DB-2): a second run marks and adds nothing (tested).
-- WHO CAN DO WHAT AFTER: unchanged (no grant, function or policy changes).
-- VERIFY: tests/merge_opt_out_backfill/run.sh (isolated Postgres only). On production, after the apply:
--   select count(*) from public.contact_consents where evidence ->> 'backfill' = 'zella_merge_opt_out_backfill';
--   select count(*) from public.contact_consents where evidence ? 'backfill_mark';
--   equal the counts the sizing check gave.
-- ROLLBACK: sql/rollback/zella_merge_opt_out_backfill_rollback.sql (exact: deletes only the rows this file added, and
--   takes off only the marks it wrote, each matched to the ledger as above; refuses, changing nothing, if any of them
--   changed since; any other row with those keys is left exactly as it is).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
set local lock_timeout = '2s';
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
begin
  if to_regclass('public.zella_customer_merges') is null then raise exception 'VERSION_MISMATCH: apply sql/zella_merge_keeps_opt_out.sql first'; end if;
  -- each function this file calls or relies on, exactly the version #728's files make; a missing one is a mismatch too,
  -- never Postgres's own error
  for f in select * from (values
             ('public.zella_merge_customers(uuid,uuid,uuid)', '9b47e868a406369c17e50877fb7e96aa'),
             ('public.zella_consent_latest(uuid,uuid,text,text,text,text)', '5791cc918f23bada18dd2f38f277cd4d'),
             ('public.zella_evidence_uuid(jsonb,text)', '89a958a990a398060903a33883097f1d'),
             ('public.zella_customer_resolve_merged(uuid,uuid)', 'a07d55009ead53e616f250035b325167'),
             ('public.zella_consent_customer_guard()', '30babf8b810c8bf6a20b1f6e2860ff19'),
             ('public.zella_evidence_time(jsonb,text)', '4be8b3fa9720cedf95afbadd48ab86ee')) v(sig, want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: apply sql/zella_merge_keeps_opt_out.sql first (% is missing or another version)', f.sig;
    end if;
  end loop;
end $$;

-- PRECONDITION: every row already holding a key reserved to this file is this file's own (a second run), matched to
-- the merge ledger in its own business; anything else stops the file, changing nothing
do $$
declare v_n integer;
begin
  select count(*) into v_n from public.contact_consents c
   where jsonb_typeof(c.evidence) = 'object' and c.evidence ?| array['backfill', 'backfill_mark', 'backfill_merge']
     and not (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill' and not (c.evidence ? 'backfill_mark')
              and exists (select 1 from public.zella_customer_merges m
                           where m.business_id = c.business_id and m.dropped_id = public.zella_evidence_uuid(c.evidence, 'backfill_merge')))
     and not (jsonb_typeof(c.evidence -> 'backfill_mark') = 'object' and not (c.evidence ?| array['backfill', 'backfill_merge'])
              and exists (select 1 from public.zella_customer_merges m
                           where m.business_id = c.business_id and m.dropped_id = public.zella_evidence_uuid(c.evidence -> 'backfill_mark', 'merge_of')
                             and m.merged_at = public.zella_evidence_time(c.evidence -> 'backfill_mark', 'merged_at')));
  if v_n > 0 then
    raise exception 'PRECONDITION: % consent row(s) already hold backfill, backfill_mark or backfill_merge and are not this file''s; nothing changed (report them to the owner)', v_n;
  end if;
end $$;

do $$
declare
  b record; m record; p record; v_bs uuid[] := '{}'; v_t uuid; v_tp text; v_tm text; v_d text; v_k text; v_marked integer := 0; v_carried integer := 0; v_n integer;
begin
  -- the businesses with work to do: a row a production merge moved (merged_from without merge_of) or this file's mark
  -- (a second run), with a merge in the ledger. Only those are locked (the backend review of bba58d3e). The set can't
  -- grow before the locks: since sql/zella_merge_keeps_opt_out.sql (checked above) every merge marks merge_of, and only
  -- this file writes backfill_mark
  for b in select distinct c.business_id from public.contact_consents c
            where jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'merged_from'
              and (not (c.evidence ? 'merge_of') or c.evidence ? 'backfill_mark')
              and exists (select 1 from public.zella_customer_merges x where x.business_id = c.business_id)
            order by c.business_id loop
    -- its customer-structure lock, exclusive, in business id order (the order the multi-business writers take it in),
    -- before any row is read for the work or locked
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || b.business_id::text, 0));
    v_bs := v_bs || b.business_id;
  end loop;
  -- every moved row of those businesses, read once under their locks into an indexed temporary table (dropped at
  -- commit): which record it was moved from (zella_evidence_uuid, called once per row, not once per row per merge) and
  -- what the steps below need. Every merge then reads only its own rows (the backend review of bba58d3e: the run time
  -- grew with the square of the work while every merged business's lock was held)
  create temporary table zella_mob_moved on commit drop as
    select c.id, c.business_id, public.zella_evidence_uuid(c.evidence, 'merged_from') as moved_from, c.channel, c.purpose,
           c.status, c.recorded_at, c.evidence ? 'merge_of' as has_merge_of, c.evidence ? 'backfill_mark' as has_mark
      from public.contact_consents c
     where c.business_id = any (v_bs) and jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'merged_from';
  delete from zella_mob_moved where moved_from is null;
  create index on zella_mob_moved (business_id, moved_from);
  analyze zella_mob_moved;
  -- the merges production made: some row it moved (merged_from names the dropped record) has no merge time of #728's
  -- merge (merge_of), or has this file's mark (a second run)
  for m in select x.business_id, x.dropped_id, x.kept_id, x.merged_at from public.zella_customer_merges x
            where exists (select 1 from zella_mob_moved t
                           where t.business_id = x.business_id and t.moved_from = x.dropped_id and (not t.has_merge_of or t.has_mark))
            order by x.merged_at, x.business_id, x.dropped_id loop
    -- 1. MARK the moved opt-ins dated after the merge, as the merge marks the rows it moves
    update public.contact_consents c
       set evidence = c.evidence || jsonb_build_object('merged_at', m.merged_at, 'merge_of', m.dropped_id,
                                                       'backfill_mark', jsonb_build_object('merged_at', m.merged_at, 'merge_of', m.dropped_id))
      from zella_mob_moved t
     where t.business_id = m.business_id and t.moved_from = m.dropped_id and c.id = t.id and c.business_id = m.business_id
       and not (c.evidence ?| array['merged_at', 'merge_of', 'backfill_mark'])
       and c.status = 'opted_in' and c.recorded_at > m.merged_at;
    get diagnostics v_n = row_count; v_marked := v_marked + v_n;
    -- 2. CARRY onto the customer at the end of the kept record's chain, in the same business
    v_t := public.zella_customer_resolve_merged(m.business_id, m.kept_id);
    select public.zella_digits(x.phone), lower(x.email) into v_tp, v_tm from public.customers x where x.id = v_t and x.business_id = m.business_id;
    if not found then continue; end if;
    for p in select distinct t.channel, t.purpose from zella_mob_moved t
              where t.business_id = m.business_id and t.moved_from = m.dropped_id
              order by 1, 2 loop
      -- the dropped record's latest state at the merge: its moved rows; an opt-out wins a tie
      select t.status into v_d from zella_mob_moved t
       where t.business_id = m.business_id and t.moved_from = m.dropped_id and t.channel = p.channel and t.purpose = p.purpose
         and t.recorded_at <= m.merged_at
       order by t.recorded_at desc, (t.status = 'opted_out') desc limit 1;
      -- the kept record's at the merge: its own rows and its number's and address's, not this merge's moved ones, and
      -- the opt-outs this file carried at an earlier merge into the same customer (the backend review of bba58d3e: a
      -- customer that absorbed more than one record keeps the first merge's opt-out at the next)
      select c.status into v_k from public.contact_consents c
       where c.business_id = m.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at <= m.merged_at
         and (c.customer_id = v_t or (v_tp is not null and c.phone_digits = v_tp) or (v_tm is not null and c.email_lower = v_tm))
         and not exists (select 1 from zella_mob_moved t
                          where t.business_id = m.business_id and t.moved_from = m.dropped_id and t.id = c.id)
       order by c.recorded_at desc, (c.status = 'opted_out') desc limit 1;
      continue when v_d is distinct from 'opted_out' and v_k is distinct from 'opted_out';
      -- a choice recorded after the merge counts as usual (option B): nothing is carried over it. A row another merge
      -- moved (merged_from) is not one: it is judged at its own merge (the backend review of bba58d3e)
      continue when exists (select 1 from public.contact_consents c
                             where c.business_id = m.business_id and c.channel = p.channel and c.purpose = p.purpose and c.recorded_at > m.merged_at
                               and (c.customer_id = v_t or (v_tp is not null and c.phone_digits = v_tp) or (v_tm is not null and c.email_lower = v_tm))
                               and not (jsonb_typeof(c.evidence) = 'object' and c.evidence ? 'merged_from')
                               and coalesce(c.evidence ->> 'backfill', '') <> 'zella_merge_opt_out_backfill');
      continue when public.zella_consent_latest(m.business_id, v_t, v_tp, v_tm, p.channel, p.purpose) = 'opted_out';
      continue when exists (select 1 from public.contact_consents c
                             where c.business_id = m.business_id and c.customer_id = v_t and c.channel = p.channel and c.purpose = p.purpose
                               and c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill' and c.evidence ->> 'backfill_merge' = m.dropped_id::text);
      -- the merge's own signal to the consent write guard, so carried_by_merge is kept (reserved evidence keys)
      perform pg_catalog.set_config('zella.consent_merge', v_t::text, true);
      insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, evidence, recorded_by, recorded_at)
      values (m.business_id, v_t, p.channel, p.purpose, 'opted_out', 'system',
              jsonb_build_object('carried_by_merge', true, 'from', case when v_d = 'opted_out' then m.dropped_id else m.kept_id end,
                                 'backfill', 'zella_merge_opt_out_backfill', 'backfill_merge', m.dropped_id),
              null, m.merged_at);
      perform pg_catalog.set_config('zella.consent_merge', '', true);
      v_carried := v_carried + 1;
    end loop;
  end loop;
  raise notice 'zella_merge_opt_out_backfill: % opt-in rows marked, % opt-out rows carried', v_marked, v_carried;
end $$;

commit;
