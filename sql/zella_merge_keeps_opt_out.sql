-- Zella Voice: a customer merge never undoes an opt-out (owner decision D-247, 6 Dec 2026; NN-8, PRV-6).
-- WHY: zella_merge_customers moves the dropped customer's contact_consents rows to the kept customer with their original
--   recorded_at, and consent lookups (zella_can_contact, the claim checks) take the latest row. So if the dropped record
--   opted in after the kept record opted out (or the other way round), the merged customer became contactable again,
--   and an opt-in and an opt-out at the same moment left it to chance. Do-not-contact flags were already kept (the merge
--   joins them with OR).
-- WHAT (one exact edit of zella_merge_customers): before the rows meet, each record's effective latest state per
--   channel and purpose is read exactly as zella_can_contact reads it, through zella_consent_latest (its own rows and
--   its number's and address's, so an opt-out recorded on a number or address alone counts; an opt-out wins a tie;
--   CodeAnt P1 on #728); after the move, for every channel and purpose where either record's state is an opt-out and
--   the kept record, with the number and address it has now, does not already read as opted out, one opt-out row is
--   added for the kept customer ('system', evidence carried_by_merge and the record it came from), dated at the merge
--   time. The dropped record's moved rows carry that merge time in their evidence (merged_at; the first merge's, along a
--   chain), and so does every other opt-in dated after the merge that the kept record now reads: its own, and every row
--   in this business on its number or address or the dropped record's, whoever's. A third customer sharing that number
--   or address then has its own future-dated opt-in ignored too: a fail-safe (NN-8), listed in the audit as
--   consent_shared_marked (CodeAnt P1 on #728); another business's rows are never touched. The one consent rule never
--   counts such an opt-in, so a
--   future-dated opt-in can't undo the opt-out once its time comes, while a consent recorded after the merge (a START)
--   counts as usual (CodeAnt P2 on #728, owner ruling, option B). The customer.merged audit record lists those consent
--   rows and the carried opt-outs by id only, never a phone number, address or message (DB-13, PRV-7; tenant review).
--   Nothing else changes.
--   The merge also refuses a dropped record that is already merged away or archived (MERGE_ALREADY_MERGED, a stable
--   code the app translates, DB-12), checked before it waits for that record and again once it holds it; an archived
--   kept record is still refused (KEEP_ARCHIVED).
-- THE CUSTOMER-STRUCTURE LOCK (backend review on #728): one transaction advisory lock per business,
--   pg_advisory_xact_lock(hashtextextended('zella_merge|' || business_id::text, 0)), held to commit.
--   - Exclusive: zella_merge_customers, after its role check and before any row lock; and zella_resolve_duplicate,
--     before it locks its review row, for a member who may edit that business (the app merges through it). So merges
--     in one business never overlap, and two resolutions of one pair queue: the second finds its review already
--     resolved (ALREADY_RESOLVED), in either direction (tested). Merge(K, D) against merge(D, K): the second waits,
--     then is refused (KEEP_ARCHIVED or MERGE_ALREADY_MERGED; tested).
--   - Shared, as soon as the business is known and before the first write of any kind, on any table (backend review on
--     #728), by every function that writes more than one customer row in one transaction: zella_record_email_event
--     (before its event row; bounce and complaint suppress every customer with the address), zella_move_open_work,
--     zella_offboard_member, and, for every business they change, all taken first in business id order:
--     zella_recover_orphaned_work, zella_rebalance_assignments and zella_queue_lead_reactivation (each then changes
--     only the businesses it locked; another one is picked up on its next run). None of them runs beside a merge of
--     its business, so none holds any row a merge moves while waiting for that merge (tested: a bounce, orphan
--     recovery and rebalancing, each during a merge, no deadlock). An
--     email complaint against a merge of two records with that address: no deadlock, the kept customer is suppressed
--     (tested; before, the complaint could be the deadlock's victim, NN-8). Each of them also skips merged-away
--     records, through one shared test, zella_customer_merged_away (ARC-7; owner ruling), so none waits for a
--     merged-away record while holding a live customer that a flag carry from that record waits for (tested with
--     zella_move_open_work and a carry: no deadlock). The email suppression reaches the customer at the end of a
--     merged-away record's chain instead, so a complaint for an address a merged-away record still holds suppresses
--     the kept customer (tested).
--   - zella_erase_customer takes it shared too, after its role check and before its first write (it writes the
--     customer's messages, calls and tasks before the customer row), in every version on main's erase chain (owner
--     ruling). An erase against a merge of that customer: no deadlock, the erase completes and the merge is refused
--     (tested; before, the erase could be the deadlock's victim).
--   - Not taken by single-row writers (below), which the argument covers as they are.
--   The merge's table loop re-raises a deadlock, a lock timeout or a cancel instead of recording the table as skipped,
--   so the merge fails whole and changes nothing (tested for a lock timeout and a deadlock).
-- LOCK ORDER: every other path that takes customer row locks holds at most one customer:
--   - zella_merged_flag_carry: fires only on a merged-away record (it holds that row) and waits for the live customer
--     at the end of its chain.
--   - zella_consent_customer_guard and zella_customer_lock_final: wait for the given customer with a key share lock
--     released at once (a subtransaction), then lock only the final customer.
--   - zella_record_consent: one customer through the guard, then its flag on the same customer.
--   - zella_set_contact_preferences: zella_customer_lock_final, then updates and consent rows on that same customer.
--   - zella_receive_inbound_email: a key share on the matched customer (its conversation and message rows), then
--     zella_record_consent and zella_customer_lock_final, which end on that customer when it is live (an upgrade of a
--     lock it already holds, which does not queue behind a waiting merge; checked), or on the end of its chain.
--   - a direct flag write: one row; on a merged-away row it is the carry above.
--   While a merge runs, the sessions holding customers of its business are these, and only the carry waits while
--   holding one (a merged-away record, waiting for a live one). The merge waits for keep holding no customer, and for
--   a live drop (only a merge sets merged_into, and no other merge runs), whose holder waits for nothing the merge
--   holds. So no deadlock includes a merge and one of these writers, and none of their opt-outs is a merge's deadlock
--   victim (NN-8). Tested: the two-session and four-session cases in tests/merge_keeps_opt_out/concurrency.sh.
--   Every consent write that finds its customer by phone or email takes this lock in shared mode before it finds the
--   customer (CodeAnt P1 on #728; NN-8): zella_record_consent when no customer is given, the keyword handler
--   (zella_handle_inbound_sms_keyword, which logs the message against the customer it matched) and
--   zella_receive_inbound_email (which matches the sender's address) at their start, and zella_set_contact_preferences
--   before its customer lock. A STOP during a merge then waits for it and finds the customer as the merge left it:
--   before, with a third, older customer on the dropped record's number, it landed on that customer outside the merge.
--   None of them holds a customer lock before the lock (checked statically; concurrency case 32). Writes given their
--   customer (the form captures, a staff consent) keep the merge wait of the consent guard, as before.
--   Not covered (a follow-up the owner logged): a transaction that holds foreign-key key share locks on several
--   customers at once (for example inserting tasks or messages for many customers) can still deadlock with a merge
--   that holds one of them; such a writer takes no customer-structure lock.
-- A START with an old id during an in-flight merge is resolved after the merge wait: zella_record_consent flags the
--   customer its consent row landed on (the consent write guard's choice), and zella_set_contact_preferences waits
--   through zella_customer_lock_final and then reads the customer in a statement of its own (as the merge left it,
--   phone and email included), so a do-not-contact flag set or cleared with a merged-away id, and its opt-out rows,
--   reach the kept customer, even while the merge is still running; an unsubscribe reply by email
--   (zella_receive_inbound_email) suppresses the kept customer's email the same way (CodeAnt P2 on #728). A new row
--   that raced a merge which touched its customer is dated no earlier than the end of its wait (its arrival time kept
--   as received_at), so a START sent during the merge is newer than the merge's carried opt-out and wins, whether it
--   gave the dropped record's id or the kept one's (backend review and CodeAnt P1 on #728, owner ruling; tested). Raced
--   means: the latest merge along its chain, or into the kept customer (read from the rows that merge left on it: the
--   merge time on moved rows, and the carried opt-outs dated at it), is later than the row's date, and the row's
--   transaction began before that merge time. Any other write keeps its own date, a backdated one included, with
--   either id (tenant review on #728; tested); the merge's own move of rows is never re-dated.
--   The archived record's merged_at is that same merge time, the carried opt-outs' date.
-- RESERVED EVIDENCE KEYS (the tenant specialist's probe on #728; NN-8, SEC-13, TEN-3): merged_at, merge_of,
--   carried_by_merge, received_at and redirected_from_merged are written only by the merge and the consent write guard,
--   and backfill, backfill_mark and backfill_merge only by sql/zella_merge_opt_out_backfill.sql (D-261; the tenant
--   specialist's probe: a member's planted backfill_mark could block or bend that file's rollback).
--   The guard strips them from every other consent insert (zella_record_consent passes a member's evidence through), so
--   a member can't fake a merge time to suppress an opt-in, nor plant a bad one: before, {"merged_at": "x"} on one row
--   made every later consent insert for that customer fail in the guard's cast, the server STOP included. The merge's
--   carried opt-outs keep carried_by_merge through the transaction-local setting zella.consent_merge, which only the
--   merge sets (to the kept customer's id) right before that insert and clears right after. Every reader of a merge
--   time, the guard included, parses it with zella_evidence_time (from sql/zella_consent_tie_opt_out.sql; NULL for a
--   bad value, never an error). customers.metadata's merged_into, which members can also write (the table grants them
--   update), is read everywhere here through zella_evidence_uuid (from the same file): anything but an id means not
--   merged for that step, never an error (ruling on #728). Both merged_into and merged_at are reserved to the merge
--   (ruling on #728, option A): the trigger zella_customer_merge_keys keeps them on every other update, strips them on
--   insert and refuses to archive or unarchive a merged-away record (CUSTOMER_MERGED); the merge marks its own write
--   with the transaction-local setting zella.customer_merge (the dropped record's id). Grants are unchanged.
-- THE MERGE LEDGER (CodeAnt P1 and P2 on #728, ruling): every merge link and every consent row's merge time is
--   checked against zella_customer_merges (made by sql/zella_merge_ledger.sql, shared with #726), written only by the merge (first, so its own markers are confirmed) and
--   filled from earlier customer.merged audit records; customers.metadata.merged_into and evidence markers alone are
--   never trusted. The merge always writes its own marker on the rows it moves.
-- THE KEYWORD HANDLER (part of the owner's open deploy-order question for #728): zella_handle_inbound_sms_keyword is
--   accepted at production's version only (8edd6d1e). zella_automation_foundation, zella_inbound_replies,
--   zella_reply_actions and zella_reschedule (before the schema baseline, not pending, no version guard, no rollback)
--   redefine it: run again before this file, this file refuses (VERSION_MISMATCH) until production's version is put
--   back; run again after it, each silently replaces the handler (and zella_automation_foundation zella_record_consent),
--   removing this file's lock, so they must never run again once this file is applied. zella_after_hours_reply checks
--   the handler but doesn't change it, and zella_texting_inbound (pending, after zella_shared_number_stop) only calls
--   it: both apply in either order and keep this file's handler (tested on isolated copies). When
--   zella_shared_number_stop is rebuilt on this file, it should take each other business's customer-structure lock
--   (shared) first, in business id order, before it records any consent (docs/admin/DEPLOY_ORDER.md).
-- NEEDS: sql/zella_merge_ledger.sql, then sql/zella_consent_tie_opt_out.sql first (zella_consent_latest, zella_evidence_time and zella_evidence_uuid); before it, VERSION_MISMATCH naming it.
-- VERSION GUARD (DB-3; main's versions only, conduct 20): zella_merge_customers production's (08ab5747), edited by exact
--   text and checked against its result; anything else VERSION_MISMATCH, nothing changes. Original archived. The
--   writers it edits the same way: production's versions, and also zella_receive_inbound_email after
--   sql/zella_inbound_email_sender.sql, zella_resolve_duplicate after sql/zella_message_caller_match.sql (#678) and
--   zella_queue_lead_reactivation after sql/zella_contact_window.sql, when those go first (each refuses after this file),
--   and zella_erase_customer in production's version and each version main's erase chain makes (the resolution note,
--   notes cleanup, erasure hold, qualification and lost reason files, applied first in their order; each of them
--   refuses after this file).
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2). Every
--   lock waits at most 2 seconds (lock_timeout). Its triggers on customers and contact_consents are made with CREATE OR
--   REPLACE TRIGGER (share row exclusive), so a call reading customers never waits for the file, on the first run or a
--   re-run (review of fec5eaa4, AI-12).
-- WHO CAN DO WHAT AFTER: unchanged (owners, admins and managers merge).
-- VERIFY: tests/merge_keeps_opt_out/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_merge_keeps_opt_out_rollback.sql (exact; carried opt-out rows made meanwhile stay: they
--   are the business's consent records).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- it creates or drops triggers on customers, the voice path: wait at most 2 seconds for any lock, then stop, changing
-- nothing (AI-12, REL-1); retry at a quiet moment
set local lock_timeout = '2s';

-- the merge ledger (CodeAnt P1 and P2 on #728, ruling) comes from sql/zella_merge_ledger.sql, shared with #726, applied
-- before sql/zella_consent_tie_opt_out.sql; this file fills it from earlier merges and its merges write it
do $$ begin
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null or to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)';
  end if;
  if to_regclass('public.zella_customer_merges') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first';
  end if;
end $$;
-- merges made before this file: from their customer.merged audit records only (read only on customers), the latest one
-- for each dropped record whose two customers are both still in that business, and only while that merge still stands:
-- the dropped record is still archived and its metadata names that very kept record (merged_into). A dropped record a
-- member later un-archived (update_customer) is a live customer again and is never linked, so nothing written for it
-- reaches the kept one (the backend specialist's probe on #728; NN-8). Safe to run again (DB-2)
insert into public.zella_customer_merges (business_id, dropped_id, kept_id, merged_at)
select distinct on (a.business_id, d.id) a.business_id, d.id, k.id, a.created_at
  from public.audit_logs a
  join public.customers k on k.id = a.entity_id and k.business_id = a.business_id
  join public.customers d on d.id = public.zella_evidence_uuid(a.new_data, 'merged_from') and d.business_id = a.business_id
 where a.action = 'customer.merged' and a.entity_type = 'customer' and d.id <> k.id and a.created_at is not null
   and d.status = 'archived' and public.zella_evidence_uuid(d.metadata, 'merged_into') = k.id
 order by a.business_id, d.id, a.created_at desc
on conflict (business_id, dropped_id) do nothing;

do $$
declare
  s constant text := 'public.zella_merge_customers(uuid,uuid,uuid)';
  v_from constant text := '08ab5747bb24046eb2e7af03bd623a72';
  v_to constant text := '9b47e868a406369c17e50877fb7e96aa';
  o1 constant text := $o$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer;$o$;
  n1 constant text := $n$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer; v_outs jsonb; v_kp text; v_km text; v_at timestamptz; v_cm jsonb; v_ck jsonb; v_cd jsonb; v_cs jsonb; v_cc jsonb;$n$;
  -- the edits below are written in the order the built function runs them (CodeAnt P1 on #728): the original takes
  -- the kept customer's row lock (o4) before the dropped one's (o3), so the built function runs: 1. the per-business
  -- merge advisory lock (n4), 2. the kept customer FOR UPDATE (n4), 3. the dropped record checks and its FOR UPDATE
  -- (n3). No row lock comes before the advisory lock. The two texts don't overlap, so the replace order below doesn't
  -- matter, and the result is pinned (v_to)
  o4 constant text := $o$  select * into k from public.customers where id = p_keep and business_id = p_business_id for update;$o$;
  n4 constant text := $n$  -- zella_merge_keeps_opt_out: one merge at a time per business, taken before any row lock and held to commit, so
  -- merges never overlap and no lock cycle with the flag carry or a consent writer can form (the lock order note above)
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  select * into k from public.customers where id = p_keep and business_id = p_business_id for update;$n$;
  o3 constant text := $o$  select * into d from public.customers where id = p_drop and business_id = p_business_id for update;$o$;
  n3 constant text := $n$  -- zella_merge_keeps_opt_out: a record already merged away (or archived) can't be merged again
  -- (MERGE_ALREADY_MERGED; CodeAnt P2 on #728): checked before this merge waits for it, and again once it is locked, so
  -- a merge never holds the kept customer while waiting for an archived record (see the lock order note above)
  if exists (select 1 from public.customers x where x.id = p_drop and x.business_id = p_business_id
               and (x.status = 'archived' or exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = x.id))) then
    raise exception 'MERGE_ALREADY_MERGED';
  end if;
  select * into d from public.customers where id = p_drop and business_id = p_business_id for update;
  if d.status = 'archived' or exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = d.id) then raise exception 'MERGE_ALREADY_MERGED'; end if;$n$;
  o5 constant text := $o$    exception when others then v_skipped := v_skipped || t.table_name;$o$;
  n5 constant text := $n$    -- zella_merge_keeps_opt_out: a deadlock, a lock timeout or a cancel is never swallowed as a skipped table; the merge
    -- fails whole and changes nothing (backend review on #728)
    exception when deadlock_detected or lock_not_available or query_canceled then raise;
              when others then v_skipped := v_skipped || t.table_name;$n$;
  o6 constant text := $o$  values (p_business_id, auth.uid(), 'customer.merged', 'customer', p_keep, jsonb_build_object('merged_from', p_drop, 'rows_moved', v_moved, 'tables_skipped', to_jsonb(v_skipped)));$o$;
  n6 constant text := $n$  values (p_business_id, auth.uid(), 'customer.merged', 'customer', p_keep, jsonb_build_object('merged_from', p_drop, 'rows_moved', v_moved, 'tables_skipped', to_jsonb(v_skipped))
          -- zella_merge_keeps_opt_out (DB-13; tenant review on #728): the consent rows this merge gave a merge time, by id
          -- (moved from the dropped record, the kept record's own, number- or address-only, another customer's sharing the
          -- number or address), and the opt-outs it
          -- carried; ids only, never a phone number, an address or a message (PRV-7)
          || jsonb_build_object('consent_moved_marked', v_cm, 'consent_kept_marked', v_ck, 'consent_detail_marked', v_cd, 'consent_shared_marked', v_cs, 'consent_carried', v_cc));$n$;
  o7 constant text := $o$  update public.customers set status = 'archived', phone = null, email = null, notes = null, metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('merged_into', p_keep, 'merged_at', now()), updated_at = now() where id = p_drop;$o$;
  n7 constant text := $n$  -- zella_merge_keeps_opt_out: merged_into and merged_at are reserved (ruling on #728, option A); only this write may set
  -- them, marked by a transaction-local setting the customer key trigger reads, cleared right after
  perform pg_catalog.set_config('zella.customer_merge', p_drop::text, true);
  update public.customers set status = 'archived', phone = null, email = null, notes = null, metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('merged_into', p_keep, 'merged_at', v_at), updated_at = now() where id = p_drop;   -- the one merge time (option B)
  perform pg_catalog.set_config('zella.customer_merge', '', true);$n$;
  o2 constant text := $o$  update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop)
   where business_id = p_business_id and customer_id = p_drop;$o$;
  n2 constant text := $n$  v_at := clock_timestamp();   -- zella_merge_keeps_opt_out: the merge time (CodeAnt P2 on #728, owner ruling, option B)
  -- the merge ledger, the one source of merge provenance (CodeAnt P1 and P2 on #728, ruling): written only here, first,
  -- so every marker this merge leaves below is confirmed by it
  insert into public.zella_customer_merges (business_id, dropped_id, kept_id, merged_at) values (p_business_id, p_drop, p_keep, v_at);
  -- zella_merge_keeps_opt_out (D-247, NN-8): each record's effective latest state per channel and purpose before they
  -- meet, read as zella_can_contact reads it (zella_consent_latest: its own rows and its number's and address's; an
  -- opt-out wins a tie), so an opt-out recorded on a number or address alone counts too (CodeAnt P1 on #728)
  select coalesce(jsonb_agg(jsonb_build_object('channel', p.channel, 'purpose', p.purpose, 'from', r.id)), '[]'::jsonb) into v_outs
    from (select distinct c.channel, c.purpose from public.contact_consents c
           where c.business_id = p_business_id
             and (c.customer_id in (p_keep, p_drop) or c.phone_digits in (public.zella_digits(k.phone), public.zella_digits(d.phone))
                  or c.email_lower in (lower(k.email), lower(d.email)))) p
    cross join (values (k.id, public.zella_digits(k.phone), lower(k.email)), (d.id, public.zella_digits(d.phone), lower(d.email))) r(id, digits, mail)
   where public.zella_consent_latest(p_business_id, r.id, r.digits, r.mail, p.channel, p.purpose) = 'opted_out';
  -- the dropped record's rows move to the kept one, each marked with the merge it came through (the first merge, when a
  -- row is moved again along a chain). The one consent rule (zella_consent_latest and every reader) never counts an
  -- opt-in that a merge brought in dated after that merge, so a future-dated opt-in can't undo the opt-out later, while
  -- a consent recorded after the merge counts as usual (CodeAnt P2 on #728, owner ruling, option B)
  with mv as (
    -- always this merge's marker, never one already there (ruling on #728): the ledger confirms it
    update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop, 'merged_at', v_at, 'merge_of', p_drop)
     where business_id = p_business_id and customer_id = p_drop
    returning id, true as marked_now)
  select coalesce(jsonb_agg(mv.id order by mv.id) filter (where mv.marked_now), '[]'::jsonb) into v_cm from mv;
  -- and every other opt-in dated after the merge that the kept record now reads is marked the same way: its own, and
  -- every row in this business on its number or address or the dropped record's, whoever's (a third customer sharing
  -- the number included: that customer's own future opt-in is then ignored too, a fail-safe, audited; CodeAnt P1 on
  -- #728). Never another business's. It only ever makes contact less likely (NN-8)
  with mk as (
    update public.contact_consents x set evidence = coalesce(x.evidence, '{}'::jsonb) || jsonb_build_object('merged_at', v_at, 'merge_of', p_drop)
     where x.business_id = p_business_id and x.status = 'opted_in' and x.recorded_at > v_at
       and public.zella_merge_marker_time(x.business_id, x.evidence) is null   -- a marker the ledger doesn't confirm counts as none
       and (x.customer_id = p_keep
            or x.phone_digits in (public.zella_digits(k.phone), public.zella_digits(d.phone))
            or x.email_lower in (lower(k.email), lower(d.email)))
    returning x.id, x.customer_id)
  select coalesce(jsonb_agg(mk.id order by mk.id) filter (where mk.customer_id = p_keep), '[]'::jsonb),
         coalesce(jsonb_agg(mk.id order by mk.id) filter (where mk.customer_id is null), '[]'::jsonb),
         coalesce(jsonb_agg(mk.id order by mk.id) filter (where mk.customer_id <> p_keep), '[]'::jsonb) into v_ck, v_cd, v_cs from mk;
  -- an opt-out on either stays the kept record's latest state: unless the kept record, with the number and address it
  -- has now (its own, or the dropped record's it took over above), already reads as opted out, one opt-out row on it,
  -- dated at the merge time
  select c.phone, c.email into v_kp, v_km from public.customers c where c.id = p_keep and c.business_id = p_business_id;
  -- the merge's own signal to the consent write guard (reserved evidence keys, the tenant specialist's probe on #728):
  -- transaction-local, set only here and cleared right after, so only these rows keep carried_by_merge
  perform pg_catalog.set_config('zella.consent_merge', p_keep::text, true);
  with ins as (
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, evidence, recorded_by, recorded_at)
  select p_business_id, p_keep, o.channel, o.purpose, 'opted_out', 'system',
         jsonb_build_object('carried_by_merge', true, 'from', o.src), auth.uid(), v_at
    from (select distinct on (e ->> 'channel', e ->> 'purpose') e ->> 'channel' as channel, e ->> 'purpose' as purpose, e ->> 'from' as src
            from jsonb_array_elements(v_outs) e order by e ->> 'channel', e ->> 'purpose', (e ->> 'from' = p_drop::text) desc) o
   where public.zella_consent_latest(p_business_id, p_keep, public.zella_digits(v_kp), lower(v_km), o.channel, o.purpose) is distinct from 'opted_out'
  returning id)
  select coalesce(jsonb_agg(ins.id order by ins.id), '[]'::jsonb) into v_cc from ins;
  perform pg_catalog.set_config('zella.consent_merge', '', true);$n$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)';
  end if;
  if md5(pg_get_functiondef('public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure)) <> '5791cc918f23bada18dd2f38f277cd4d'
     or to_regprocedure('public.zella_evidence_time(jsonb,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_time(jsonb,text)'))) <> '4be8b3fa9720cedf95afbadd48ab86ee'
     or to_regprocedure('public.zella_evidence_uuid(jsonb,text)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_evidence_uuid(jsonb,text)'))) <> '89a958a990a398060903a33883097f1d'
     or to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)'))) <> 'f4a0da9805b015bd84fa1830e4cd8f78' then
    raise exception 'VERSION_MISMATCH: zella_consent_latest is not sql/zella_consent_tie_opt_out.sql''s version';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_to then
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_merge_keeps_opt_out' and a.signature = s
                     and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
    end if;
    return;   -- already applied
  end if;
  if md5(d) <> v_from then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, md5(d); end if;
  if (length(d) - length(replace(d, o1, ''))) / length(o1) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1
     or (length(d) - length(replace(d, o3, ''))) / length(o3) <> 1 or (length(d) - length(replace(d, o4, ''))) / length(o4) <> 1
     or (length(d) - length(replace(d, o5, ''))) / length(o5) <> 1 or (length(d) - length(replace(d, o6, ''))) / length(o6) <> 1
     or (length(d) - length(replace(d, o7, ''))) / length(o7) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
  end if;
  v_new := replace(replace(replace(replace(replace(replace(replace(d, o1, n1), o2, n2), o3, n3), o4, n4), o5, n5), o6, n6), o7, n7);
  if md5(v_new) <> v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;

-- a consent written while a merge runs, or just after it (CodeAnt P1 on #728; NN-8): every write of a consent row for a
-- customer first waits on that customer, so it waits for a merge in progress (the merge holds both
-- customers for update, then moves their consent: customers first, then consent, the same order here). After the
-- wait, a row for a customer since merged away goes to the customer it was merged into (in the same business), so a
-- late opt-out always lands on the kept record. The merge's own moves and carried rows meet a current customer and pass.
-- It waits for the merge with a key share lock that it releases at once, follows the chain to its end (any length; a
-- cycle is refused), then locks only that customer FOR NO KEY UPDATE, the strongest lock the writer will need (its
-- do-not-contact flag update), so no lock is upgraded later while a merge waits (CodeAnt P1 on #728). That wait,
-- follow and lock is one shared helper, zella_customer_lock_final, which every writer of a consent row or a
-- do-not-contact flag for a given customer id uses (ARC-7; CodeAnt P2 on #728)
do $$ begin
  if (to_regprocedure('public.zella_consent_customer_guard()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_consent_customer_guard()'))) <> '30babf8b810c8bf6a20b1f6e2860ff19')
     or (to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)'))) <> 'a07d55009ead53e616f250035b325167')
     or (to_regprocedure('public.zella_customer_lock_final(uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_lock_final(uuid,uuid)'))) <> '7290d8abec6de367aceed1b3822c957d')
     or (to_regprocedure('public.zella_customer_merged_away(uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_merged_away(uuid,uuid)'))) <> 'cd2e1ae360c894ea05cfb028b933e76a')
     or (to_regprocedure('public.zella_merged_flag_carry()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_merged_flag_carry()'))) <> '71c7b7c715f08e84f3e4ca1097b9084b')
     or exists (select 1 from pg_trigger where tgrelid = 'public.contact_consents'::regclass and tgname = 'zella_consent_customer_guard'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_consent_customer_guard BEFORE INSERT OR UPDATE OF customer_id ON public.contact_consents FOR EACH ROW EXECUTE FUNCTION zella_consent_customer_guard()')
     or (to_regprocedure('public.zella_customer_merge_keys()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_merge_keys()'))) <> '14e317219e817d8ae3d39c98ce0c287d')
     or exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname = 'zella_customer_merge_keys'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_customer_merge_keys BEFORE INSERT OR UPDATE ON public.customers FOR EACH ROW EXECUTE FUNCTION zella_customer_merge_keys()')
     -- the flag carry's triggers (one for a change, one per flag named and left true; ruling on #728)
     or exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname like 'zella\_merged\_flag\_carry%'
                  and pg_get_triggerdef(oid) <> all (array[
                    'CREATE TRIGGER zella_merged_flag_carry AFTER UPDATE ON public.customers FOR EACH ROW WHEN (((old.do_not_contact IS DISTINCT FROM new.do_not_contact) OR (old.do_not_sms IS DISTINCT FROM new.do_not_sms) OR (old.do_not_call IS DISTINCT FROM new.do_not_call) OR (old.do_not_email IS DISTINCT FROM new.do_not_email))) EXECUTE FUNCTION zella_merged_flag_carry(''changed'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_call AFTER UPDATE OF do_not_call ON public.customers FOR EACH ROW WHEN ((old.do_not_call AND new.do_not_call)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_call'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_contact AFTER UPDATE OF do_not_contact ON public.customers FOR EACH ROW WHEN ((old.do_not_contact AND new.do_not_contact)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_contact'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_email AFTER UPDATE OF do_not_email ON public.customers FOR EACH ROW WHEN ((old.do_not_email AND new.do_not_email)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_email'')',
                    'CREATE TRIGGER zella_merged_flag_carry_do_not_sms AFTER UPDATE OF do_not_sms ON public.customers FOR EACH ROW WHEN ((old.do_not_sms AND new.do_not_sms)) EXECUTE FUNCTION zella_merged_flag_carry(''do_not_sms'')'])) then
    raise exception 'VERSION_MISMATCH: zella_customer_resolve_merged, zella_customer_lock_final, zella_consent_customer_guard, zella_merged_flag_carry or zella_customer_merge_keys is not this file''s';
  end if;
end $$;
-- one place that follows a merged-away customer to the one it was merged into, to the end of the chain, within the
-- business (ARC-7); zella_customer_lock_final uses it after the merge wait, so a consent row and its do-not-contact
-- flag always reach the same customer (CodeAnt P2 on #728). A cycle, or a chain that leaves the business (only
-- possible by hand), is refused
create or replace function public.zella_customer_resolve_merged(p_business_id uuid, p_customer_id uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $f$
declare v uuid := p_customer_id; v_seen uuid[] := '{}'; v_next uuid;
begin
  if v is null then return null; end if;
  loop
    -- links come only from the merge ledger (CodeAnt P1 on #728, ruling): metadata.merged_into is informational, so a
    -- legacy or forged value there is never followed; the write stays on this customer
    v_next := null;
    select m.kept_id into v_next from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = v;
    exit when v_next is null;
    if v = any (v_seen) then raise exception 'CONSENT_CUSTOMER_CYCLE'; end if;
    v_seen := v_seen || v;
    if not exists (select 1 from public.customers x where x.id = v_next and x.business_id = p_business_id) then
      raise exception 'MERGE_CHAIN_BROKEN';
    end if;
    v := v_next;
  end loop;
  return v;
end $f$;
revoke all on function public.zella_customer_resolve_merged(uuid, uuid) from public, anon, authenticated, service_role;

-- one test of a merged-away record (ARC-7; owner ruling on #728): the merge ledger holds the merge that archived it, so
-- this is exactly "merged away" (CodeAnt P1 on #728: never metadata, which is informational). Every function that
-- writes more than one customer row skips such records, so it never waits for one while holding a live customer that
-- a flag carry from it waits for
create or replace function public.zella_customer_merged_away(p_business_id uuid, p_customer_id uuid) returns boolean
language sql stable set search_path = '' as $f$
  select exists (select 1 from public.zella_customer_merges m where m.business_id = p_business_id and m.dropped_id = p_customer_id)
$f$;
revoke all on function public.zella_customer_merged_away(uuid, uuid) from public, anon, authenticated, service_role;

-- the customer a write for p_customer_id must reach, locked (CodeAnt P1 and P2 on #728; NN-8). Server only: the consent
-- write guard, zella_record_consent (through that guard) and zella_set_contact_preferences use it, never a caller
--   1. waits for a merge in progress on the customer (its FOR UPDATE), holding nothing after: the lock is taken in a
--      subtransaction that ends at once
--   2. follows merged_into to the end of the chain, within the business (zella_customer_resolve_merged)
--   3. locks only that final customer FOR NO KEY UPDATE, the strongest lock a writer needs (a do-not-contact flag
--      update), so there is no later upgrade while a merge waits; two writers for one customer queue
--   4. merged away while this waited: follows again
-- A customer not in the business comes back as given and nothing is locked (the caller refuses or its foreign key does)
create or replace function public.zella_customer_lock_final(p_business_id uuid, p_customer_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $f$
declare c record; v uuid := p_customer_id;
begin
  if v is null then return null; end if;
  loop
    begin
      perform 1 from public.customers x where x.id = v and x.business_id = p_business_id for key share;
      raise exception 'ZELLA_MERGE_WAITED';
    exception when raise_exception then
      if sqlerrm <> 'ZELLA_MERGE_WAITED' then raise; end if;
    end;
    v := public.zella_customer_resolve_merged(p_business_id, v);
    select x.id into c from public.customers x where x.id = v and x.business_id = p_business_id for no key update;
    exit when c.id is null or not public.zella_customer_merged_away(p_business_id, v);   -- the ledger only (ruling on #728)
  end loop;
  return v;
end $f$;
revoke all on function public.zella_customer_lock_final(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_consent_customer_guard() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_target uuid; v uuid; c record; v_merge_at timestamptz; n integer := 0;
begin
  -- reserved evidence keys (the tenant specialist's probe on #728; NN-8, SEC-13, TEN-3): merged_at, merge_of,
  -- carried_by_merge, received_at and redirected_from_merged are written only by the merge and by this guard, and
  -- backfill, backfill_mark and backfill_merge only by sql/zella_merge_opt_out_backfill.sql (D-261). Every
  -- other insert, whoever makes it (a member through zella_record_consent, an import, a worker), has them stripped
  -- here, before anything reads them; any other evidence is kept. The merge's own carried opt-outs keep theirs: the
  -- merge alone sets the transaction-local setting zella.consent_merge to the kept customer's id right before that
  -- insert and clears it right after. No client can set it: members and providers reach the database only through
  -- PostgREST and these functions, which never set a custom setting from a request; only a direct SQL session (the
  -- platform itself) could, and it is no less trusted than the merge
  if tg_op = 'INSERT' and jsonb_typeof(new.evidence) in ('object', 'array')
     and (new.customer_id is null or current_setting('zella.consent_merge', true) is distinct from new.customer_id::text) then
    new.evidence := new.evidence - array['merged_at', 'merge_of', 'carried_by_merge', 'received_at', 'redirected_from_merged',
                                         'backfill', 'backfill_mark', 'backfill_merge'];
  end if;
  if new.customer_id is null then return new; end if;
  v_target := public.zella_customer_lock_final(new.business_id, new.customer_id);
  if v_target is distinct from new.customer_id then
    new.evidence := coalesce(new.evidence, '{}'::jsonb) || jsonb_build_object('redirected_from_merged', new.customer_id);
    -- the latest merge along the way from the given record to the kept one (its merge time: the merge's carried
    -- opt-outs are dated at it)
    v := new.customer_id;
    while v is distinct from v_target and n < 100 loop
      -- the merge ledger only (ruling on #728): each merge along the way, with its time
      select m.kept_id, m.merged_at into c from public.zella_customer_merges m where m.business_id = new.business_id and m.dropped_id = v;
      exit when c.kept_id is null;
      v_merge_at := greatest(v_merge_at, c.merged_at);
      v := c.kept_id; n := n + 1;
    end loop;
  end if;
  -- and the latest merge into the kept customer itself, whatever id the write gave (CodeAnt P1 on #728, owner ruling):
  -- read from the rows such a merge leaves on it, through its consent index (business, customer), never a scan of the
  -- business's customers: the merge time a merged row carries (merged_at) and the carried opt-outs dated at it. A
  -- merge that left no row on it left nothing a write could lose to. Only for a new row: the merge's own move of
  -- rows (an update of customer_id) is never re-dated
  if tg_op = 'INSERT' and v_target is not null then
    v_merge_at := greatest(v_merge_at, (select max(m.merged_at) from public.zella_customer_merges m
                                          where m.business_id = new.business_id and m.kept_id = v_target));   -- the ledger only
  end if;
  -- a write that raced that merge (its transaction began before the merge time, and it is dated before it) is dated no
  -- earlier than the end of its wait, so a START sent during the merge, with the dropped record's id or the kept one's,
  -- is newer than the carried opt-out (backend review and CodeAnt P1 on #728, NN-8), with the time it arrived kept in
  -- its evidence (received_at). Any other write keeps its own date, a backdated one included (tenant review on #728)
  if v_merge_at is not null and new.recorded_at < v_merge_at and now() < v_merge_at then
    new.evidence := coalesce(new.evidence, '{}'::jsonb) || jsonb_build_object('received_at', new.recorded_at);
    new.recorded_at := greatest(new.recorded_at, clock_timestamp());
  end if;
  new.customer_id := v_target;
  return new;
end $f$;
revoke all on function public.zella_consent_customer_guard() from public, anon, authenticated, service_role;

-- zella_record_consent, zella_set_contact_preferences and zella_receive_inbound_email write a consent row and a do-not-contact flag for one
-- customer: given a merged-away customer's id, both now reach the kept customer, not only the row, also while the merge
-- is still running. zella_record_consent flags the customer its insert returns (the guard's choice after the merge
-- wait); zella_set_contact_preferences waits through zella_customer_lock_final and then reads its customer in a
-- statement of its own, so it sees the customer as the merge left it. zella_receive_inbound_email's unsubscribe
-- suppression goes through the helper too, so it lands on the kept customer (exact text edits, production's versions
-- only, originals archived; CodeAnt P2 on #728, backend review)
do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'pairs', '[["4044d26f09c28639deeffa61a4449beb", "bbf0cc40d0cd1b06da0370bc31c3a38c"]]'::jsonb,
      'edits', jsonb_build_array(
        jsonb_build_array($o$  if v_cust is null and v_digits is not null then$o$,
          $n$  -- zella_merge_keeps_opt_out (CodeAnt P1 on #728; NN-8): a write that finds its customer by phone or email takes the
  -- business's customer-structure lock in shared mode first, so it waits for a merge in progress (which holds it
  -- exclusive) and then finds the customer as the merge left it; it holds no customer lock before it
  if v_cust is null and (v_digits is not null or p_email is not null) then
    perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  end if;
  if v_cust is null and v_digits is not null then$n$),
        jsonb_build_array($o$  returning id into v_id;$o$,
          $n$  returning id, customer_id into v_id, v_cust;   -- zella_merge_keeps_opt_out: the customer the row landed on after any merge wait (a merged-away id means its kept customer), so the flag below reaches the same customer$n$))),
    jsonb_build_object('sig', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)', 'pairs', '[["9f241bc9f8f1e3ed6c89479e1e701e56", "25a6580c1364d3b84a484e1f6490b464"]]'::jsonb,
      'old', $o$declare c record;
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;$o$,
      'new', $n$declare c record; v_cust uuid;
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  -- zella_merge_keeps_opt_out: wait for a merge in progress (a merged-away id means its kept customer, locked), then read
  -- the customer in a statement of its own, so it is read as the merge left it (its phone and email included)
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));   -- the customer-structure lock, shared, before any customer lock (CodeAnt P1 on #728)
  v_cust := public.zella_customer_lock_final(p_business_id, p_customer_id);
  select * into c from public.customers where id = v_cust and business_id = p_business_id;$n$),
    -- production's receiver (d9ab498e, 23 Dec 2026; 1f3faa7e and 6a50df02 before it), or sql/zella_quarantined_events.sql's (0cd356b3) when that file is
    -- applied first, as the deploy order has it. The edit sits after every "no business" answer, which that file rewrites
    jsonb_build_object('sig', 'public.zella_receive_inbound_email(text,jsonb)',
      'pairs', '[["0cd356b322b3e8e9b4aa9c84812a0408", "eb78a8f901260e8d07fdbae7c521cd53"], ["d9ab498e48124d06b0f899c1959e1459", "52f17b291be631c0913bbc0822df6678"], ["1f3faa7e6a9fe868b8fd87c4cf22c880", "d4c8f07061f09f3737d77b1ccee9c6bd"], ["6a50df0218c690b415494d843fbacdcc", "505906fa318aae24495f2aecf0b0ad89"]]'::jsonb,
      'edits', jsonb_build_array(
        jsonb_build_array($o$  if exists (select 1 from public.email_messages e where e.business_id = v_biz and e.direction = 'inbound' and e.external_message_id = v_mid) then$o$,
          $n$  -- zella_merge_keeps_opt_out (CodeAnt P1 on #728; NN-8): it finds its customer by the sender's address and writes rows
  -- that reference it, so it takes the business's customer-structure lock in shared mode first, before any customer
  -- read or lock: a merge in progress finishes first
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_biz::text, 0));
  if exists (select 1 from public.email_messages e where e.business_id = v_biz and e.direction = 'inbound' and e.external_message_id = v_mid) then$n$),
        jsonb_build_array($o$      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$o$,
          $n$      v_cust := public.zella_customer_lock_final(v_biz, v_cust);   -- zella_merge_keeps_opt_out: after any merge wait, the kept customer
      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$n$))),
    -- production's keyword handler (STOP, START): it finds its customer by the number and logs the message against it
    -- (a key lock on that customer) before it records the consent, so it takes the lock first (CodeAnt P1 on #728)
    jsonb_build_object('sig', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'pairs', '[["5cf991db95930c55abe90e5e864412a0", "3d493d075005bf5d5586d9b53a85f385"], ["8edd6d1e4963e5c3e1bbb7474b543e00", "c74d488c6228a44c39bf593851810f3f"]]'::jsonb,
      'edits', jsonb_build_array(
        jsonb_build_array($o$begin
  select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_from, null) m where m.certainty = 'exact' limit 1;$o$,
          $n$begin
  -- zella_merge_keeps_opt_out (CodeAnt P1 on #728; NN-8): the customer-structure lock, shared, before it finds the
  -- customer by the number and before any customer lock, so a STOP during a merge waits for it and lands as it left it
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  select m.customer_id into v_cust from public.zella_match_customer(p_business_id, p_from, null) m where m.certainty = 'exact' limit 1;$n$))));
  r jsonb; e jsonb; s text; d text; v_new text;
begin
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    -- each pair is a version this file accepts and the version it edits it to
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = d) then
      if not exists (select 1 from public.zella_function_archive a, jsonb_array_elements(r -> 'pairs') p
                      where a.migration = 'zella_merge_keeps_opt_out' and a.signature = s and p ->> 1 = d
                        and md5(a.definition) = a.definition_md5 and a.definition_md5 = p ->> 0) then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
      end if;
    elsif not exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = d) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, d;
    end if;
  end loop;
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig'; d := pg_get_functiondef(s::regprocedure);
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = md5(d)) then continue; end if;
    v_new := d;
    for e in select * from jsonb_array_elements(coalesce(r -> 'edits', jsonb_build_array(jsonb_build_array(r ->> 'old', r ->> 'new')))) loop
      if (length(v_new) - length(replace(v_new, e ->> 0, ''))) / length(e ->> 0) <> 1 then
        raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
      end if;
      v_new := replace(v_new, e ->> 0, e ->> 1);
    end loop;
    if md5(v_new) is distinct from (select p ->> 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = md5(d)) then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
-- the customer-structure lock (backend review on #728; NN-8): the merge lock above, per business, is also taken in
-- shared mode, before the first write of any kind, by every function that writes more than one customer row in one
-- transaction,
-- so none of them holds one customer while waiting for another that a merge holds (and a merge never starts while one
-- runs). zella_resolve_duplicate takes it exclusive before it locks its review row, so two resolutions of one pair
-- queue and the second finds its review already resolved. Exact text edits of production's versions (and #678's
-- zella_resolve_duplicate, sql/zella_message_caller_match.sql, when that file is applied first), originals archived
do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_record_email_event(text,jsonb,text)', 'pairs', '[["4b8ce14641635b9b92e39863625eecb1", "abed357581539357eb13af1049829673"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$  v_to := coalesce(v_to, lower(v_msg.to_email));$o$,
        $n$  v_to := coalesce(v_to, lower(v_msg.to_email));
  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, as soon as the business is known and before the
  -- first write of any kind (the event row, the message, then the customers)
  if v_msg.business_id is not null then
    perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_msg.business_id::text, 0));
  end if;$n$),
      jsonb_build_array($o$         where c.business_id = v_msg.business_id and lower(c.email) = v_to and not coalesce(c.do_not_email, false)$o$,
        $n$         -- zella_merge_keeps_opt_out: never a merged-away record (zella_customer_merged_away); one that still has the
         -- address suppresses the customer at the end of its merge chain instead, so the kept customer is suppressed
         where c.business_id = v_msg.business_id and not coalesce(c.do_not_email, false) and not public.zella_customer_merged_away(c.business_id, c.id)
           and (lower(c.email) = v_to
                or c.id in (select public.zella_customer_resolve_merged(r.business_id, r.id) from public.customers r
                             where r.business_id = v_msg.business_id and lower(r.email) = v_to and public.zella_customer_merged_away(r.business_id, r.id)))$n$, 2))),
    jsonb_build_object('sig', 'public.zella_move_open_work(uuid,uuid,uuid)', 'pairs', '[["6ff540dd9e9e0154de84011d0036ac83", "33218b31fba451ff7befada5e176408a"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$begin
  update public.customers set assigned_to = p_to$o$, $n$begin
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));   -- zella_merge_keeps_opt_out: the customer-structure lock, shared, before any customer row
  update public.customers set assigned_to = p_to$n$),
      jsonb_build_array($o$   where business_id = p_business_id and assigned_to = p_from and lead_stage in ('new','contacted','qualified','quote_sent');$o$,
        $n$   where business_id = p_business_id and assigned_to = p_from and lead_stage in ('new','contacted','qualified','quote_sent')
     and not public.zella_customer_merged_away(business_id, id);   -- zella_merge_keeps_opt_out: never a merged-away record$n$))),
    jsonb_build_object('sig', 'public.zella_offboard_member(uuid,uuid,uuid)', 'pairs', '[["65c78ec745b471a153ce7d00e2dba5f4", "921a37106d55c769148c59a595ff0158"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$  update public.business_members set status = 'suspended', accepts_work = false where business_id = p_business_id and user_id = p_user_id;$o$,
        $n$  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));   -- zella_merge_keeps_opt_out: the customer-structure lock, shared, before any customer row
  update public.business_members set status = 'suspended', accepts_work = false where business_id = p_business_id and user_id = p_user_id;$n$),
      jsonb_build_array($o$    update public.customers set assigned_to = null where business_id = p_business_id and assigned_to = p_user_id;$o$,
        $n$    update public.customers set assigned_to = null where business_id = p_business_id and assigned_to = p_user_id
       and not public.zella_customer_merged_away(business_id, id);   -- zella_merge_keeps_opt_out: never a merged-away record$n$))),
    jsonb_build_object('sig', 'public.zella_recover_orphaned_work()', 'pairs', '[["171c8479138ae45bfa9b562722cf7635", "8f0d13628ee63e3c3f219a87ec5abd4e"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$declare a int; b int; c int; d int; e int;
begin
  update public.followup_tasks set status = 'pending', updated_at = now()
   where status = 'in_progress' and claimed_at < now() - interval '30 minutes' and attempts < max_attempts;
  get diagnostics a = row_count;
  update public.followup_tasks set status = 'failed', outcome = 'stuck', completed_at = now(), updated_at = now()
   where status = 'in_progress' and claimed_at < now() - interval '30 minutes' and attempts >= max_attempts;
  get diagnostics b = row_count;
  update public.customers x set assigned_to = null
   where x.assigned_to is not null and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics c = row_count;
  update public.callbacks x set assigned_to = null
   where x.assigned_to is not null and x.status not in ('completed','done','reached','cancelled','failed')
     and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics d = row_count;
  update public.customer_requests x set assigned_to = null
   where x.assigned_to is not null and x.status not in ('resolved','closed','cancelled')
     and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics e = row_count;
  if a + b > 0 then
    perform public.zella_platform_alert('stuck_followups', 'Follow up tasks were stuck', (a + b) || ' tasks were claimed but never finished and were reset or failed.', 'warning', null, 'stuck_followups');
  end if;
  return a + b + c + d + e;
end $o$,
        $n$declare a int; b int; c int; d int; e int; v_biz uuid[]; v_b uuid;
begin
  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, of every business it changes, in business id order,
  -- before the first write of any kind; only those businesses' rows change (another one is picked up on the next
  -- run), and never a merged-away record (zella_customer_merged_away)
  select coalesce(array_agg(distinct q.business_id order by q.business_id), '{}') into v_biz from (
    select f.business_id from public.followup_tasks f where f.status = 'in_progress' and f.claimed_at < now() - interval '30 minutes'
    union select x.business_id from public.customers x
     where x.assigned_to is not null and not public.zella_customer_merged_away(x.business_id, x.id)
       and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active')
    union select x.business_id from public.callbacks x
     where x.assigned_to is not null and x.status not in ('completed','done','reached','cancelled','failed')
       and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active')
    union select x.business_id from public.customer_requests x
     where x.assigned_to is not null and x.status not in ('resolved','closed','cancelled')
       and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active')) q;
  foreach v_b in array v_biz loop
    perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_b::text, 0));
  end loop;
  update public.followup_tasks set status = 'pending', updated_at = now()
   where status = 'in_progress' and claimed_at < now() - interval '30 minutes' and attempts < max_attempts and business_id = any (v_biz);
  get diagnostics a = row_count;
  update public.followup_tasks set status = 'failed', outcome = 'stuck', completed_at = now(), updated_at = now()
   where status = 'in_progress' and claimed_at < now() - interval '30 minutes' and attempts >= max_attempts and business_id = any (v_biz);
  get diagnostics b = row_count;
  update public.customers x set assigned_to = null
   where x.assigned_to is not null and x.business_id = any (v_biz) and not public.zella_customer_merged_away(x.business_id, x.id) and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics c = row_count;
  update public.callbacks x set assigned_to = null
   where x.assigned_to is not null and x.business_id = any (v_biz) and x.status not in ('completed','done','reached','cancelled','failed')
     and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics d = row_count;
  update public.customer_requests x set assigned_to = null
   where x.assigned_to is not null and x.business_id = any (v_biz) and x.status not in ('resolved','closed','cancelled')
     and not exists (select 1 from public.business_members m where m.business_id = x.business_id and m.user_id = x.assigned_to and m.status = 'active');
  get diagnostics e = row_count;
  if a + b > 0 then
    perform public.zella_platform_alert('stuck_followups', 'Follow up tasks were stuck', (a + b) || ' tasks were claimed but never finished and were reset or failed.', 'warning', null, 'stuck_followups');
  end if;
  return a + b + c + d + e;
end $n$))),
    jsonb_build_object('sig', 'public.zella_rebalance_assignments()', 'pairs', '[["8e51bd0ca8d789bea6342eb92976d42f", "c62827cde695095e451b0daa94493db7"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$declare w record; v_user uuid; v_moved integer := 0;
begin
  for w in
    select 'lead' kind, c.id, c.business_id, c.assigned_to from public.customers c
      join public.business_members m on m.business_id = c.business_id and m.user_id = c.assigned_to
     where c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent')
       and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now()))
    union all
    select 'callback', b.id, b.business_id, b.assigned_to from public.callbacks b
      join public.business_members m on m.business_id = b.business_id and m.user_id = b.assigned_to
     where b.status not in ('completed', 'cancelled')
       and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now()))
    limit 200
  loop
    v_user := public.zella_pick_assignee(w.business_id, w.assigned_to);
    if v_user is null then continue; end if;
    if w.kind = 'lead' then update public.customers set assigned_to = v_user, updated_at = now() where id = w.id;
    else update public.callbacks set assigned_to = v_user, updated_at = now() where id = w.id; end if;
    perform public.zella_mark_assigned(w.business_id, v_user);
    perform public.zella_notify(w.business_id, 'work_reassigned', 'Work moved to you', case w.kind when 'lead' then 'A lead was reassigned to you because its owner is away.' else 'A callback was reassigned to you because its owner is away.' end, 'info', case w.kind when 'lead' then 'customers' else 'callbacks' end, w.id, v_user);
    v_moved := v_moved + 1;
  end loop;

  for w in
    select 'lead' kind, c.id, c.business_id from public.customers c left join public.assignment_rules a on a.business_id = c.business_id
     where coalesce(a.mode, 'round_robin') <> 'off' and
      c.assigned_to is null and c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent')
    union all
    select 'callback', b.id, b.business_id from public.callbacks b left join public.assignment_rules a on a.business_id = b.business_id
     where coalesce(a.mode, 'round_robin') <> 'off' and
      b.assigned_to is null and b.status not in ('completed', 'cancelled')
    limit 200
  loop
    v_user := public.zella_pick_assignee(w.business_id);
    if v_user is null then continue; end if;
    if w.kind = 'lead' then update public.customers set assigned_to = v_user, updated_at = now() where id = w.id;
    else update public.callbacks set assigned_to = v_user, updated_at = now() where id = w.id; end if;
    perform public.zella_mark_assigned(w.business_id, v_user);
    v_moved := v_moved + 1;
  end loop;
  return v_moved;
end $o$,
        $n$declare w record; v_user uuid; v_moved integer := 0; v_biz uuid[]; v_b uuid;
begin
  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, of every business the two loops below change, in
  -- business id order, before the first write of any kind; the loops change only those businesses (another one is
  -- picked up on the next run) and never a merged-away record (zella_customer_merged_away)
  select coalesce(array_agg(distinct q.business_id order by q.business_id), '{}') into v_biz from (
    (select c.business_id from public.customers c
       join public.business_members m on m.business_id = c.business_id and m.user_id = c.assigned_to
      where c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent') and not public.zella_customer_merged_away(c.business_id, c.id)
        and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now())) limit 200)
    union all
    (select b.business_id from public.callbacks b
       join public.business_members m on m.business_id = b.business_id and m.user_id = b.assigned_to
      where b.status not in ('completed', 'cancelled')
        and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now())) limit 200)
    union all
    (select c.business_id from public.customers c left join public.assignment_rules a on a.business_id = c.business_id
      where coalesce(a.mode, 'round_robin') <> 'off' and c.assigned_to is null and c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent')
        and not public.zella_customer_merged_away(c.business_id, c.id) limit 200)
    union all
    (select b.business_id from public.callbacks b left join public.assignment_rules a on a.business_id = b.business_id
      where coalesce(a.mode, 'round_robin') <> 'off' and b.assigned_to is null and b.status not in ('completed', 'cancelled') limit 200)) q;
  foreach v_b in array v_biz loop
    perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_b::text, 0));
  end loop;
  for w in
    select 'lead' kind, c.id, c.business_id, c.assigned_to from public.customers c
      join public.business_members m on m.business_id = c.business_id and m.user_id = c.assigned_to
     where c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent') and not public.zella_customer_merged_away(c.business_id, c.id) and c.business_id = any (v_biz)
       and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now()))
    union all
    select 'callback', b.id, b.business_id, b.assigned_to from public.callbacks b
      join public.business_members m on m.business_id = b.business_id and m.user_id = b.assigned_to
     where b.status not in ('completed', 'cancelled') and b.business_id = any (v_biz)
       and (m.status <> 'active' or not m.accepts_work or (m.away_until is not null and m.away_until > now()))
    limit 200
  loop
    v_user := public.zella_pick_assignee(w.business_id, w.assigned_to);
    if v_user is null then continue; end if;
    if w.kind = 'lead' then update public.customers set assigned_to = v_user, updated_at = now() where id = w.id and not public.zella_customer_merged_away(business_id, id);
    else update public.callbacks set assigned_to = v_user, updated_at = now() where id = w.id; end if;
    perform public.zella_mark_assigned(w.business_id, v_user);
    perform public.zella_notify(w.business_id, 'work_reassigned', 'Work moved to you', case w.kind when 'lead' then 'A lead was reassigned to you because its owner is away.' else 'A callback was reassigned to you because its owner is away.' end, 'info', case w.kind when 'lead' then 'customers' else 'callbacks' end, w.id, v_user);
    v_moved := v_moved + 1;
  end loop;

  for w in
    select 'lead' kind, c.id, c.business_id from public.customers c left join public.assignment_rules a on a.business_id = c.business_id
     where coalesce(a.mode, 'round_robin') <> 'off' and
      c.assigned_to is null and c.lead_stage in ('new', 'contacted', 'qualified', 'quote_sent') and not public.zella_customer_merged_away(c.business_id, c.id) and c.business_id = any (v_biz)
    union all
    select 'callback', b.id, b.business_id from public.callbacks b left join public.assignment_rules a on a.business_id = b.business_id
     where coalesce(a.mode, 'round_robin') <> 'off' and
      b.assigned_to is null and b.status not in ('completed', 'cancelled') and b.business_id = any (v_biz)
    limit 200
  loop
    v_user := public.zella_pick_assignee(w.business_id);
    if v_user is null then continue; end if;
    if w.kind = 'lead' then update public.customers set assigned_to = v_user, updated_at = now() where id = w.id and not public.zella_customer_merged_away(business_id, id);
    else update public.callbacks set assigned_to = v_user, updated_at = now() where id = w.id; end if;
    perform public.zella_mark_assigned(w.business_id, v_user);
    v_moved := v_moved + 1;
  end loop;
  return v_moved;
end $n$))),
    jsonb_build_object('sig', 'public.zella_queue_lead_reactivation(integer)', 'pairs', '[["59e6ca6fcdb86322a33fc5105e25f602", "74fb1f61a03f2967fb724b5ee9c6e0c0"], ["055ed70e25443b1030e3546885cbbaef", "cee83c4c1587b4f3e1908af558bd3cc4"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$declare c record; v_auto record; n integer := 0; v_tz text; v_days integer;$o$,
        $n$declare c record; v_auto record; n integer := 0; v_tz text; v_days integer; v_biz uuid[]; v_b uuid;$n$),
      jsonb_build_array($o$  for v_auto in select * from public.automations a where a.trigger_type = 'lead_reactivation' and a.status = 'active' loop$o$,
        $n$  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, of every business with an active reactivation
  -- automation, in business id order, before the first write of any kind; the loop takes only those businesses
  select coalesce(array_agg(distinct a.business_id order by a.business_id), '{}') into v_biz from public.automations a
   where a.trigger_type = 'lead_reactivation' and a.status = 'active';
  foreach v_b in array v_biz loop
    perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || v_b::text, 0));
  end loop;
  for v_auto in select * from public.automations a where a.trigger_type = 'lead_reactivation' and a.status = 'active' and a.business_id = any (v_biz) loop$n$),
      jsonb_build_array($o$              where x.business_id = v_auto.business_id and not coalesce(x.do_not_contact, false)$o$,
        $n$              where x.business_id = v_auto.business_id and not public.zella_customer_merged_away(x.business_id, x.id) and not coalesce(x.do_not_contact, false)$n$),
      jsonb_build_array($o$      update public.customers set reactivate_after = null where id = c.id and reactivate_after is not null;$o$,
        $n$      update public.customers set reactivate_after = null where id = c.id and reactivate_after is not null and not public.zella_customer_merged_away(business_id, id);$n$))),
    -- zella_erase_customer: production's version and each version main's erase chain makes (the resolution note,
    -- erasure hold, qualification and lost reason files, in their DEPLOY_ORDER order; owner ruling on #728)
    jsonb_build_object('sig', 'public.zella_erase_customer(uuid,uuid)', 'pairs', '[["25fc9e8fe9a4ccd6db286d193dc1769d", "33307a72d828181ed858df33f67d4eda"], ["972a3f6cad165091985dcca399d6e217", "12710692940f06df240ac99b6936c802"], ["10a0c8c72a742121f30d39cdeede5c35", "200f4bc1b16c31dba0101a8eda00f6b0"], ["20720c3001195bfe73048d05f74b2252", "c2be72511db3b9c95bf54ed740901001"], ["2970037ddd43de9697b76db73e8f5d44", "518480900aeb90306250cd9e569e0ce4"], ["358e371d1c5114fc5d0817ef43749387", "0b9e9563bea1f0a1574d1d02d7e4e99b"], ["389b0421fde19766c8f8223e27aeec5b", "a40055607891d7dce7a87492750c6b5a"], ["3d9807c5e2bfdf797159b1d2a67ec0e9", "271472cb3465421de676935fdd28f4a3"], ["580c04d202388b9e9f4e1b01f8e0730c", "bcdbfecaa2d47d0e899a3b8f6335cdfa"], ["5bdfe8bea4e0ab27d041e022aa145540", "7501e3d5861aa4c5647ea28cea529a53"], ["6448460379d947aa784efe481b965caa", "173b9f8328dd2509098020c691c4ba22"], ["7c5d2561f8db45f9f7adcee5d1d054c6", "fb7de46c7ed73a07610c2e9e587aa6e5"], ["ba909e6c5fb325f92c7e943739f322c8", "5ab2f1cfab1bd5cdb6390a4a38bf8866"], ["cb3dea72734a983fefb44551d09f95fe", "2b9208caea05cf2ea99f9141dc5975ff"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$o$,
        $n$  -- zella_merge_keeps_opt_out: the customer-structure lock, shared, before the first write (the approval is used
  -- below, then the customer's messages, calls and tasks before the customer row), so an erase never meets a merge
  perform pg_catalog.pg_advisory_xact_lock_shared(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  if not public.zella_approval_ok(p_business_id, 'erase_customer', p_customer_id) then raise exception 'APPROVAL_REQUIRED'; end if;$n$))),
    -- the unsubscribe link of a record since merged away (CodeAnt on #728; DB-8, NN-8): the link is still checked as it
    -- was issued (its token), but its opt-out lands on the kept customer (the consent write guard), so the repeat-click
    -- and over-the-limit checks read the customer at the end of the merge chain, and a second click writes nothing more.
    -- Production's version as the tie file (sql/zella_consent_tie_opt_out.sql, 5a0f48f2) leaves it, edited by exact text
    jsonb_build_object('sig', 'public.zella_unsubscribe_email(text)', 'pairs', '[["5a0f48f280928d329ca5434419f06c5d", "09857a69481d9a23da4d95555bca5267"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$declare t public.email_unsubscribe_tokens; v_name text; v_mail text; v_within boolean;$o$,
        $n$declare t public.email_unsubscribe_tokens; v_name text; v_mail text; v_within boolean; v_final uuid;$n$),
      jsonb_build_array($o$  select name into v_name from public.businesses where id = t.business_id;$o$,
        $n$  select name into v_name from public.businesses where id = t.business_id;
  v_final := public.zella_customer_resolve_merged(t.business_id, t.customer_id);   -- zella_merge_keeps_opt_out: where its opt-out lands$n$),
      jsonb_build_array($o$c.business_id = t.business_id and c.customer_id = t.customer_id$o$,
        $n$c.business_id = t.business_id and c.customer_id = v_final$n$, 2))),
    jsonb_build_object('sig', 'public.zella_resolve_duplicate(uuid,text)', 'pairs', '[["4fb68a46448421454f1c1b4482f3b4e1", "0dc56e097deffebb561e70a6fecaaa04"], ["da85e9e8c0192121b255377403b98609", "28b330c6463828d23e237c28ce739145"]]'::jsonb, 'edits', jsonb_build_array(
      jsonb_build_array($o$declare d record; v_id uuid := null; i jsonb;
begin
  select * into d from public.duplicate_reviews where id = p_review_id for update;$o$,
        $n$declare d record; v_id uuid := null; i jsonb; v_lock uuid;
begin
  -- zella_merge_keeps_opt_out: the customer-structure lock, exclusive, before the review row, for a member who may edit
  -- the review's business (checked again below), so two resolutions of one pair never deadlock: the second waits and
  -- then finds its review resolved (backend review on #728)
  select r.business_id into v_lock from public.duplicate_reviews r where r.id = p_review_id;
  if v_lock is not null and public.zella_can_edit(v_lock) then
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || v_lock::text, 0));
  end if;
  select * into d from public.duplicate_reviews where id = p_review_id for update;$n$))));
  r jsonb; e jsonb; s text; d text; v_new text; v_to text;
begin
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = d) then
      if not exists (select 1 from public.zella_function_archive a, jsonb_array_elements(r -> 'pairs') p
                      where a.migration = 'zella_merge_keeps_opt_out' and a.signature = s and p ->> 1 = d
                        and md5(a.definition) = a.definition_md5 and a.definition_md5 = p ->> 0) then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
      end if;
    elsif not exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = d) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, d;
    end if;
  end loop;
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig'; d := pg_get_functiondef(s::regprocedure);
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = md5(d)) then continue; end if;
    v_new := d;
    for e in select * from jsonb_array_elements(r -> 'edits') loop
      if (length(v_new) - length(replace(v_new, e ->> 0, ''))) / length(e ->> 0) <> coalesce((e ->> 2)::integer, 1) then
        raise exception 'VERSION_MISMATCH: % does not hold the text this file edits the expected number of times', s;
      end if;
      v_new := replace(v_new, e ->> 0, e ->> 1);
    end loop;
    v_to := (select p ->> 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = md5(d));
    if md5(v_new) is distinct from v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
-- every trigger here is made with CREATE OR REPLACE TRIGGER (review of fec5eaa4, AI-12): it takes share row exclusive,
-- which a reader (every call reads customers) never blocks, under the file's 2 second lock_timeout; a drop and create
-- took access exclusive, which waits for every reader and holds every later one
create or replace trigger zella_consent_customer_guard before insert or update of customer_id on public.contact_consents
  for each row execute function public.zella_consent_customer_guard();
-- and a do-not-contact flag written on a customer since merged away (a writer holding its old id) is carried to the
-- customer at the end of its merge chain, in the same business, audited; never cleared (coordinator's ruling on #728,
-- after the tenant review; NN-8). No intent is read from consent history:
--   - a flag that changes from false to true, whatever the write names, is carried (trigger zella_merged_flag_carry);
--   - a flag the write names and leaves true when it was already true (a deliberate re-assert) is carried too (one
--     trigger per flag, zella_merged_flag_carry_<flag>, fired only when the write names that column), so a flag set
--     again reaches a kept customer whose flag was cleared since (CodeAnt on #728), while a write that names only
--     another flag carries nothing (a START after the merge stays; option B);
--   - clearing a flag (true to false) on a merged-away record is refused (CUSTOMER_MERGED, a stable code: change the
--     kept customer) and changes nothing. Only the merge's own write is exempt (zella.customer_merge). Opt-ins and
--     opt-outs recorded with the old id land on the kept customer (the consent write guard), never here, so recording
--     an opt-out is never blocked (TEN-3).
-- It sets that customer directly, never through the records in between (one may already have the flag; CodeAnt P2 on
-- #728). It waits for that customer's lock, so the flag always arrives (NN-8). That wait can't deadlock: it holds only
-- a merged-away record, merges in one business run one at a time, and the one merge never waits for a merged-away
-- record while holding a customer (MERGE_ALREADY_MERGED, KEEP_ARCHIVED; the lock order note at the top of this file)
create or replace function public.zella_merged_flag_carry() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_final uuid; c record; v_contact boolean; v_sms boolean; v_call boolean; v_email boolean;
begin
  if current_setting('zella.customer_merge', true) = old.id::text then return null; end if;   -- the merge's own write
  if not public.zella_customer_merged_away(new.business_id, new.id) then return null; end if;   -- the merge ledger only (ruling on #728)
  if tg_argv[0] = 'changed' then
    if (coalesce(old.do_not_contact, false) and not coalesce(new.do_not_contact, false)) or (coalesce(old.do_not_sms, false) and not coalesce(new.do_not_sms, false))
       or (coalesce(old.do_not_call, false) and not coalesce(new.do_not_call, false)) or (coalesce(old.do_not_email, false) and not coalesce(new.do_not_email, false)) then
      raise exception 'CUSTOMER_MERGED' using detail = 'this customer was merged; change the kept customer';
    end if;
    v_contact := coalesce(new.do_not_contact, false) and not coalesce(old.do_not_contact, false);
    v_sms := coalesce(new.do_not_sms, false) and not coalesce(old.do_not_sms, false);
    v_call := coalesce(new.do_not_call, false) and not coalesce(old.do_not_call, false);
    v_email := coalesce(new.do_not_email, false) and not coalesce(old.do_not_email, false);
  else   -- named by the write and left true: the trigger of that one flag
    v_contact := tg_argv[0] = 'do_not_contact' and coalesce(new.do_not_contact, false);
    v_sms := tg_argv[0] = 'do_not_sms' and coalesce(new.do_not_sms, false);
    v_call := tg_argv[0] = 'do_not_call' and coalesce(new.do_not_call, false);
    v_email := tg_argv[0] = 'do_not_email' and coalesce(new.do_not_email, false);
  end if;
  if not (v_contact or v_sms or v_call or v_email) then return null; end if;
  v_final := public.zella_customer_resolve_merged(new.business_id, new.id);
  loop
    if v_final is null or v_final = new.id or not exists (select 1 from public.customers x where x.id = v_final and x.business_id = new.business_id) then
      return null;
    end if;
    select x.id into c from public.customers x where x.id = v_final and x.business_id = new.business_id for no key update;
    -- merged away while this waited: on to the end of its chain
    exit when c.id is null or not public.zella_customer_merged_away(new.business_id, v_final);
    v_final := public.zella_customer_resolve_merged(new.business_id, v_final);
  end loop;
  update public.customers k set
      do_not_contact = coalesce(k.do_not_contact, false) or v_contact,
      do_not_sms = coalesce(k.do_not_sms, false) or v_sms,
      do_not_call = coalesce(k.do_not_call, false) or v_call,
      do_not_email = coalesce(k.do_not_email, false) or v_email,
      updated_at = now()
   where k.id = v_final and k.business_id = new.business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (new.business_id, auth.uid(), 'customer.merged_flag_carried', 'customer', v_final,
          jsonb_build_object('from', new.id, 'do_not_contact', v_contact, 'do_not_sms', v_sms,
                             'do_not_call', v_call, 'do_not_email', v_email));
  return null;
end $f$;
revoke all on function public.zella_merged_flag_carry() from public, anon, authenticated, service_role;
create or replace trigger zella_merged_flag_carry after update on public.customers for each row
  when (old.do_not_contact is distinct from new.do_not_contact or old.do_not_sms is distinct from new.do_not_sms
        or old.do_not_call is distinct from new.do_not_call or old.do_not_email is distinct from new.do_not_email)
  execute function public.zella_merged_flag_carry('changed');
create or replace trigger zella_merged_flag_carry_do_not_contact after update of do_not_contact on public.customers for each row
  when (old.do_not_contact and new.do_not_contact) execute function public.zella_merged_flag_carry('do_not_contact');
create or replace trigger zella_merged_flag_carry_do_not_sms after update of do_not_sms on public.customers for each row
  when (old.do_not_sms and new.do_not_sms) execute function public.zella_merged_flag_carry('do_not_sms');
create or replace trigger zella_merged_flag_carry_do_not_call after update of do_not_call on public.customers for each row
  when (old.do_not_call and new.do_not_call) execute function public.zella_merged_flag_carry('do_not_call');
create or replace trigger zella_merged_flag_carry_do_not_email after update of do_not_email on public.customers for each row
  when (old.do_not_email and new.do_not_email) execute function public.zella_merged_flag_carry('do_not_email');

-- merged_into and merged_at on customers.metadata are reserved (ruling on #728, option A; NN-8, TEN-3): only the
-- merge writes them. Members can write customers directly (the table grants them update; a wider follow-up), and
-- update_customer replaces metadata whole. So on every other write this trigger keeps both keys as they were (an
-- update) or strips them (an insert), whatever else the write changes, and refuses to move a record the merge ledger
-- holds as merged away into or out of 'archived' (CUSTOMER_MERGED, a stable code; nothing changes). An erase keeps them too:
-- they are not personal data and they keep the merge chain whole. The merge's own write is marked by the
-- transaction-local setting zella.customer_merge (the dropped record's id), which only zella_merge_customers sets,
-- right before that update, and clears right after; no client can set a custom setting. Server only
create or replace function public.zella_customer_merge_keys() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_keys jsonb;
begin
  if tg_op = 'UPDATE' and current_setting('zella.customer_merge', true) = old.id::text then return new; end if;
  if tg_op = 'INSERT' then
    if jsonb_typeof(new.metadata) = 'object' then new.metadata := new.metadata - array['merged_into', 'merged_at']; end if;
    return new;
  end if;
  -- archived or not: refused only for a record the merge ledger holds as merged away (backend review on #728), whatever
  -- its metadata holds now (CodeAnt on #728: one with empty keys passed); the metadata keys are informational, so a
  -- record a member un-archived before the ledger can be archived again
  if (old.status = 'archived') is distinct from (new.status = 'archived') and public.zella_customer_merged_away(old.business_id, old.id) then
    raise exception 'CUSTOMER_MERGED';
  end if;
  v_keys := case when jsonb_typeof(old.metadata) = 'object'
                 then jsonb_strip_nulls(jsonb_build_object('merged_into', old.metadata -> 'merged_into', 'merged_at', old.metadata -> 'merged_at')) else '{}'::jsonb end;
  if v_keys = '{}'::jsonb then
    if jsonb_typeof(new.metadata) = 'object' then new.metadata := new.metadata - array['merged_into', 'merged_at']; end if;
  else
    new.metadata := (case when jsonb_typeof(new.metadata) = 'object' then new.metadata else '{}'::jsonb end) - array['merged_into', 'merged_at'] || v_keys;
  end if;
  return new;
end $f$;
revoke all on function public.zella_customer_merge_keys() from public, anon, authenticated, service_role;
create or replace trigger zella_customer_merge_keys before insert or update on public.customers
  for each row execute function public.zella_customer_merge_keys();
commit;
