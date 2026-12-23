# A merge never undoes an opt-out (D-247, D-261; #728): deploy steps

## Where this stands (23 Dec 2026): read this first

The text below was written on 9 Dec 2026. Since then production has the merge ledger, the messaging safety order (live switches, contact
window), the caller match, the inbound email sender, the whole erase chain and #726's form lead file, so every "if that file is going
out" below is settled: they are there. Five files are left, in this order, each with its own approval (`NN-4`):

1. `sql/zella_consent_tie_opt_out.sql`
2. `sql/zella_consent_tie_callbacks.sql` (changes nothing after file 1 on today's production, which already carries its edit)
3. `sql/zella_merge_keeps_opt_out.sql`
4. `sql/zella_merge_opt_out_backfill.sql`, after a backup of the consent rows it can change
5. `sql/zella_form_lead_merged_into.sql`, any time after file 1: a customer whose stored merge link isn't an id no longer makes a
   website or Meta lead form, or its review, fail. Roll it back before file 1

Before file 3: `sql/zella_sms_stop_words.sql` (#950, it edits the STOP keyword function), which refuses (`VERSION_MISMATCH`) once file 3 is
applied. `sql/zella_quarantined_events.sql`, which edits the inbound email and erase functions, is on production since 23 Dec 2026. File 3 takes today's versions and
theirs. What `md5(pg_get_functiondef(...))` gives after file 3:

| Function | On today's version | After the file named |
| --- | --- | --- |
| `zella_receive_inbound_email` | 52f17b291be631c0913bbc0822df6678 | eb78a8f901260e8d07fdbae7c521cd53 (quarantined events) |
| `zella_erase_customer` | 12710692940f06df240ac99b6936c802 | 33307a72d828181ed858df33f67d4eda (quarantined events) |
| `zella_handle_inbound_sms_keyword` | c74d488c6228a44c39bf593851810f3f | 3d493d075005bf5d5586d9b53a85f385 (stop words) |
| `zella_resolve_duplicate` | 28b330c6463828d23e237c28ce739145 | the same |
| `zella_queue_lead_reactivation` | cee83c4c1587b4f3e1908af558bd3cc4 | the same |

These replace the values below for the same functions. All of it was tested on isolated copies only (`tests/merge_keeps_opt_out/run.sh`,
`tests/consent_tie_opt_out/run.sh`, `tests/merge_opt_out_backfill/run.sh`).

## A customer merge never undoes an opt-out (owner decision D-247, 6 Dec 2026)

`sql/zella_merge_keeps_opt_out.sql` is built, not applied. When applied it changes no customer or consent row, but it
fills the merge ledger (`zella_customer_merges`) with one row per earlier merge that still stands, read from the
`customer.merged` audit records (CodeAnt on #728); afterwards every merge keeps
an opt-out on either record as the kept record's latest state. It needs the owner's approval (`NN-4`), with a backup of
the definitions of every function it edits before (its archive keeps them too) and proof after.

1. Order: after `sql/zella_consent_tie_opt_out.sql` (below), whose `zella_consent_latest` it uses to read each record's
   effective consent, as `zella_can_contact` does; before it, it refuses (`VERSION_MISMATCH`, naming it) and changes
   nothing. That file goes after the messaging safety order (live switches #730 and contact window #731;
   mandatory, ruling on #728), so this file does too. It accepts production's `zella_merge_customers` only, and no other built file changes it. #678 and #726 call
   it unchanged, before or after. It also edits `zella_receive_inbound_email`: apply `sql/zella_inbound_email_sender.sql`
   (built, the From parse) before it if both are going out; this file accepts that file's version (6a50df02) as well as
   production's, while that file applied after this one refuses (`VERSION_MISMATCH`, changing nothing). The same for
   `sql/zella_message_caller_match.sql` (#678; `zella_resolve_duplicate`, its version da85e9e8) and
   `sql/zella_contact_window.sql` (`zella_queue_lead_reactivation`, its version 055ed70e): if either is going out,
   apply it first; applied after this file, each refuses, changing nothing (tested). It also edits
   `zella_erase_customer` (owner ruling on #728): apply it after all five erase files of "Resolution notes left by
   earlier erasures" and "Customer erasure completes" above that are going out, in their own order. It accepts
   production's version and every version that chain makes (12 in all, tested on each chain state); each of those
   files applied after this one refuses (`VERSION_MISMATCH`, changing nothing; tested for the resolution note, erasure
   hold and qualification files, the three that apply on production today).
   The keyword handler (`zella_handle_inbound_sms_keyword`, CodeAnt P1 on #728): this file accepts production's
   version only (8edd6d1e). Six other files in `sql/` touch it; tested on isolated copies of production, both orders
   (part of the owner's open deploy-order question for #728):
   - `zella_automation_foundation`, `zella_inbound_replies`, `zella_reply_actions`, `zella_reschedule`: files from
     before the schema baseline (`docs/admin/before-baseline.txt`; production's state after them is the baseline, and
     8edd6d1e is the handler it holds), not pending. Each redefines the handler with a plain `create or replace` and no
     version guard, and none has a rollback. Run again before this file, each replaces the handler (and
     `zella_automation_foundation` also `zella_record_consent`), and this file then refuses (`VERSION_MISMATCH`) until
     production's versions are put back. Run again after this file, each applies without refusing and silently
     replaces the handler (1716b88a, 47c5f289, 2c51e5d0, 8e996b76), removing this file's lock and edit;
     `zella_automation_foundation` also replaces `zella_record_consent` (023082ff), removing its lock and merge
     redirect. Never run them again once this file is applied.
   - `zella_after_hours_reply` (before the baseline too): it checks the handler's md5 but doesn't change it; it applies
     in either order and leaves this file's handler (c74d488c) in place.
   - `zella_texting_inbound` (pending; it needs `zella_shared_number_stop` first) only calls the handler. Both apply in
     either order with this file, and the handler stays this file's (c74d488c).
   When `zella_shared_number_stop` is rebuilt on this file: it calls `zella_record_consent` with no customer for every
   other business that holds the number, so each call takes that business's customer-structure lock (shared). It
   should take those locks first, in business id order, before it records any consent, as the other multi-business
   writers do (`zella_recover_orphaned_work`, `zella_rebalance_assignments`).
   The merge ledger (CodeAnt P1 and P2 on #728, ruling): merge provenance comes only from the server-only table
   `zella_customer_merges` (business, dropped and kept record with composite foreign keys that include business_id,
   merge time; row security on, no grants), made by `sql/zella_merge_ledger.sql` (below, shared with #726) and written
   only by `zella_merge_customers`, first in each merge. This file fills it from earlier merges' `customer.merged` audit
   records (read only on customers; only merges whose dropped record is still archived and names that kept record;
   safe to run again). `zella_customer_resolve_merged`, `zella_customer_lock_final`,
   `zella_customer_merged_away(uuid, uuid)`, the flag carry and the consent guard follow links only from it;
   the flag carry (coordinator's ruling on #728) copies a flag on a merged-away record to the kept customer when it
   changes from false to true, or when the write names that column and leaves it true (a re-assert; one trigger per
   flag, `zella_merged_flag_carry_<flag>`, beside `zella_merged_flag_carry` for changes), in the same business only; a
   write naming only another flag carries nothing, so a START after the merge stays (option B). Clearing a flag on a
   merged-away record is refused (`CUSTOMER_MERGED`: change the kept customer), the merge's own write excepted;
   consent recorded with the old id lands on the kept customer. The app's customer profile saves all four flags on
   every save, so saving a merged-away record's profile with a flag set re-asserts it (carried), and unticking one is
   refused;
   `metadata.merged_into` is informational. A consent row's `merged_at` counts only when `zella_merge_marker_time` finds a
   ledger merge of the record its `merge_of` names at exactly that time (else the opt-in counts normally); the merge
   always writes its own marker on the rows it moves.
   Before applying, the owner runs this read-only check on production (the backend specialist on #728; NN-8):
   `select count(*) from public.customers c where c.status <> 'archived' and exists (select 1 from public.audit_logs a
   where a.action = 'customer.merged' and a.entity_type = 'customer' and a.business_id = c.business_id
   and a.new_data ->> 'merged_from' = c.id::text);` It counts records a merge dropped (their `customer.merged` audit
   record names them) that are no longer archived. It never goes by `metadata.merged_into` alone, which a member can
   also write (CodeAnt on #728). A record counted there was merged away and later un-archived (by a member, through
   `update_customer`): this file never links it in
   the ledger (the backfill takes a merge only while its dropped record is still archived and names that very kept
   record), so writes for it stay on it. A count above 0 is reported to the owner before the deploy, with those ids.
   It creates triggers on customers (the voice path), so it and its rollback wait at most 2 seconds for any lock
   (`lock_timeout`; AI-12, REL-1). If either times out it changed nothing: retry at a quiet moment.
2. Apply at read committed. Verify: `select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))`
   gives 9b47e868a406369c17e50877fb7e96aa; `zella_record_consent` bbf0cc40d0cd1b06da0370bc31c3a38c,
   `zella_set_contact_preferences` 25a6580c1364d3b84a484e1f6490b464, `zella_handle_inbound_sms_keyword`
   c74d488c6228a44c39bf593851810f3f (production's 8edd6d1e only), `zella_receive_inbound_email`
   acfa29914d10ac61f4bda3bfb8cd5f21 (dbadd571114e05e76bb6dcb08c351f0f after `sql/zella_inbound_email_sender.sql`), `zella_customer_lock_final` 7290d8abec6de367aceed1b3822c957d,
   `zella_consent_customer_guard` 30babf8b810c8bf6a20b1f6e2860ff19, `zella_customer_merge_keys` 14e317219e817d8ae3d39c98ce0c287d, `zella_customer_resolve_merged`
   a07d55009ead53e616f250035b325167, `zella_merged_flag_carry` 71c7b7c715f08e84f3e4ca1097b9084b; the
   customer-structure lock's writers: `zella_record_email_event` abed357581539357eb13af1049829673,
   `zella_move_open_work` 33218b31fba451ff7befada5e176408a, `zella_offboard_member` 921a37106d55c769148c59a595ff0158,
   `zella_recover_orphaned_work` 8f0d13628ee63e3c3f219a87ec5abd4e, `zella_rebalance_assignments`
   c62827cde695095e451b0daa94493db7, `zella_queue_lead_reactivation` 74fb1f61a03f2967fb724b5ee9c6e0c0
   (cee83c4c1587b4f3e1908af558bd3cc4 after `sql/zella_contact_window.sql`), the shared test
   `zella_customer_merged_away(uuid, uuid)` cd2e1ae360c894ea05cfb028b933e76a, `zella_erase_customer` 2b9208caea05cf2ea99f9141dc5975ff
   on production's version (after the erase chain, the one the file lists for that chain's version; for example
   2b9208caea05cf2ea99f9141dc5975ff after all five), `zella_resolve_duplicate`
   0dc56e097deffebb561e70a6fecaaa04 (28b330c6463828d23e237c28ce739145 after `sql/zella_message_caller_match.sql`),
   `zella_unsubscribe_email` 09857a69481d9a23da4d95555bca5267 (from the tie file's 5a0f48f2: a merged-away record's
   unsubscribe link is still checked by its token, and its repeat-click and over-the-limit checks read the kept
   customer, where its opt-out lands, so a second click writes nothing more; CodeAnt on #728, DB-8).
   After it, each merge's `customer.merged` audit record also lists, by id only, the consent rows the merge gave a
   merge time (`consent_moved_marked`, `consent_kept_marked`, `consent_detail_marked`, `consent_shared_marked`: another
   customer of the business sharing the number or address, whose own future-dated opt-in is then ignored too, a
   fail-safe) and the opt-outs it carried. Reserved evidence keys (the tenant specialist's probe on #728; NN-8,
   SEC-13): `merged_at`, `merge_of`, `carried_by_merge`, `received_at` and `redirected_from_merged` are written only by
   the merge and the consent write guard, and `backfill`, `backfill_mark` and `backfill_merge` only by
   `sql/zella_merge_opt_out_backfill.sql` (D-261); the guard strips them from every other consent insert (a member's evidence
   through `zella_record_consent` included). The merge's carried opt-outs keep theirs through a transaction-local
   setting only the merge sets and clears around that insert. Every reader parses them with `zella_evidence_time`
   (NULL for a bad value, never an error), so a planted value can't make a STOP fail. The same for customers.metadata's
   `merged_into` (ruling on #728): every reader, the merge chain, the lock follow, the flag carry, the merged-away test
   and the merge's own refusal, reads it with `zella_evidence_uuid` (89a958a9; NULL, "not merged", for anything but an
   id, never an error), so a member who wrote `merged_into: "x"` (the table lets members write metadata) can't make a STOP
   or a merge fail. And both keys are reserved (ruling on #728, option A): the new trigger `zella_customer_merge_keys`
   (before insert or update on customers, server only) keeps them as they were on every write but the merge's own (an
   update), strips them (an insert), and refuses to move a record with `merged_into` into or out of 'archived'
   (`CUSTOMER_MERGED`); `update_customer` and an erase keep them. The merge marks its archiving write with the
   transaction-local setting `zella.customer_merge`. Every consent write that finds its customer by phone or email
   (`zella_record_consent` with no customer given, the keyword handler, `zella_receive_inbound_email`) and
   `zella_set_contact_preferences` take the business's customer-structure lock in shared mode before they find or lock
   the customer, so a STOP during a merge waits for it (CodeAnt P1 on #728) Members writing customers columns directly is a logged follow-up
   (ARC-2); grants are unchanged
   (`consent_carried`); never a phone number, address or message (`DB-13`, `PRV-7`).
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_merge_keeps_opt_out_rollback.sql ...` (exact; refuses
   `ROLLBACK_DRIFT` on change, dropping the consent write guard and the flag carry triggers and the helpers it adds), before the tie
   rule's rollback (which refuses while this is applied), and before
   `sql/rollback/zella_inbound_email_sender_rollback.sql` if that file is applied too (it refuses while this file's edit
   of `zella_receive_inbound_email` is there), and before the rollbacks of `sql/zella_message_caller_match.sql` and
   `sql/zella_contact_window.sql` when they are applied too, and before any rollback of the erase chain. It puts every
   function it edited back from its archive.
   Opt-out rows a merge carried meanwhile stay.
   Run again after the whole documented order (this rollback, the callbacks file's, the tie file's), it changes
   nothing (`DB-2`; tested twice).
4. Postgres 17: the md5s were built on the isolated Postgres 16; apply once on an isolated 17 copy before the deploy
   window (never production).
5. After it, a merge whose dropped record is already merged away (or archived) is refused with `MERGE_ALREADY_MERGED`;
   a merge whose kept record is archived is still refused with `KEEP_ARCHIVED`, as before (production's check, from
   `sql/zella_review_sql_fixes.sql`). The app shows its general "That didn't work" message with `MERGE_ALREADY_MERGED`
   until a translation is added (screen work, not in this pull request).
6. The customer-structure lock (backend review on #728; `NN-8`): one transaction advisory lock per business
   (`hashtextextended('zella_merge|' || business_id, 0)`), held to commit. `zella_merge_customers` takes it exclusive
   after its role check and before any row lock, and `zella_resolve_duplicate` (through which the app merges) takes it
   exclusive before it locks its review row, for a member who may edit that business. Every function that writes more
   than one customer row in one transaction takes it shared as soon as the business is known and before its first
   write of any kind, on any table: `zella_record_email_event` (bounce and complaint, before its event row),
   `zella_move_open_work`, `zella_offboard_member`, and `zella_recover_orphaned_work`, `zella_rebalance_assignments`
   and `zella_queue_lead_reactivation`, which take it for every business they change first, in business id order, and
   then change only those businesses (another one is picked up on the next run); `zella_erase_customer` takes it
   shared before its first write. Each multi-row writer also skips merged-away records, through one shared test,
   `zella_customer_merged_away` (owner ruling), so it never meets a flag carry from such a record; an email
   suppression for an address a merged-away record still holds suppresses the customer at the end of its merge chain
   instead. After it: merges in one business run one at a time, and never beside one of those writers or an erase; a
   merge, writer or erase that starts meanwhile waits, then goes on, and nothing is shown to the user. Merges and
   writers in different businesses never wait for each other. Tested, all with no deadlock: two resolutions of one
   duplicate pair at once (the second finds its review already resolved, `ALREADY_RESOLVED`, in either direction);
   merge(K, D) against merge(D, K) (the second is refused, `KEEP_ARCHIVED` or `MERGE_ALREADY_MERGED`); an email
   complaint against a merge of two records with that address (the kept customer is suppressed); a complaint for an
   address a merged-away record holds (the kept customer is suppressed); an erase against a merge of that customer (the
   erase completes, the merge is refused); a lead move against a flag carry (the flag reaches the kept customer); a
   bounce, orphan recovery and rebalancing, each during a merge (the bounce suppresses the kept customer). The
   merge's table loop no longer records a table as skipped on a deadlock, a lock timeout or a cancel: the merge fails
   whole and changes nothing (tested). Not covered (a follow-up the owner logged): a transaction holding foreign-key
   key share locks on several customers at once (for example inserting tasks or messages for many customers) can
   still deadlock with a merge. The rollback removes the lock with the rest of the edits.

### Merges made before this file (owner decision D-261, 8 Dec 2026)

`sql/zella_merge_opt_out_backfill.sql` is built, not applied. It is a one-time data change (`DB-5`): production's
merge moved the dropped record's consent rows with their original dates and carried no opt-out, so a merge made before
`sql/zella_merge_keeps_opt_out.sql` can still leave a merged customer contactable (CodeAnt on #728). It goes on its
own deploy card, only with the owner's approval of that card (`NN-4`), and never in the same step as the merge file.

1. Size it first, read only, only once the owner approves running it on production (an agent never runs it alone):
   `begin read only;` then `sql/checks/merge_opt_out_backfill_count.sql`, then `rollback;`. It needs none of #728's
   files and prints four counts only (earlier merges, opt-ins to mark, opt-outs to carry, businesses), no ids. On the
   isolated copies it gives what the file then does, a customer that absorbed more than one record included (the
   merges into one customer are judged in merge time order, each seeing the earlier ones' carries).
2. Order: right after `sql/zella_merge_keeps_opt_out.sql` (it uses the merge ledger that file fills, the merge's
   version 9b47e868, `zella_consent_latest`, `zella_evidence_uuid` and `zella_customer_resolve_merged`; before it,
   `VERSION_MISMATCH`, nothing changed). It creates no table, function, trigger, grant or policy (one temporary table
   of the moved rows, dropped at commit).
3. Back up first: `select * from public.contact_consents where evidence ? 'merged_from'` and the rows of the customers
   those name (the rows it can change), kept with the deploy record.
4. Apply at read committed (`ISOLATION_REQUIRED` otherwise). It takes the `zella_schema_change` lock, then the
   customer-structure lock of every business with work to do (a row a production merge moved, or the file's own mark),
   in business id order, so no merge or consent writer of those businesses runs beside it; every lock waits at most 2
   seconds (customers is on the voice path, `AI-12`): if one is busy it fails, changing nothing; run it again at a
   quiet moment. Expected run time, while those locks are held (STOP and unsubscribe writes in those businesses wait):
   it grows with the rows (it reads the moved rows once into an indexed temporary table). Measured on the isolated
   copy (8 Dec 2026): 2,000 earlier merges and 48,000 consent rows, about 1 s (the first version took 5 min 05 s for
   the same rows); 10,000 merges and 80,000 rows, about 4 s. Allow about 1 s per 2,000 earlier merges in the sizing
   count, and plan a quiet moment if it is above 50,000. The sizing check itself (read only, no lock held) took 1.5 s
   and 8 s for those two sizes.
   What it does, per earlier merge, in merge time order, within that merge's business only: it marks the dropped
   record's moved opt-ins dated after the merge with the merge's time (`merged_at`, `merge_of`, and `backfill_mark`
   holding what it wrote), so they never count; and for each channel and purpose, where the dropped record's or the
   kept record's latest row at the merge was an opt-out (an opt-out wins a tie; an opt-out it carried at an earlier
   merge into the same customer counts), nothing was recorded for the kept customer after the merge (a row another
   merge moved is not a later choice: it is judged at its own merge), and the kept customer does not already read as
   opted out, it adds one opt-out on the
   customer at the end of the kept record's chain: source `system`, dated at the merge, evidence `carried_by_merge`,
   `from`, `backfill: "zella_merge_opt_out_backfill"`, `backfill_merge`. Safe to run twice (the second run does nothing).
   Its keys (`backfill`, `backfill_mark`, `backfill_merge`) are reserved: the consent write guard strips them from every
   other insert, a member's evidence through `zella_record_consent` included (the tenant specialist's probe on #728).
   A row is the file's own only when it matches the merge ledger in its business (an added row's `backfill_merge`
   names a ledger merge's dropped record; a marked row's `backfill_mark` names a ledger merge and its exact time). Any
   other row already holding one of those keys (written before #728's guard) stops the file first (`PRECONDITION`,
   with the count), changing nothing: report them to the owner before going on.
5. Verify: `select count(*) from public.contact_consents where evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'`
   and `... where evidence ? 'backfill_mark'` equal the sizing counts (carries, marks).
6. Rollback if needed (only with the owner's approval: it takes those opt-outs away again, `NN-8`):
   `sql/rollback/run.sh sql/rollback/zella_merge_opt_out_backfill_rollback.sql ...`, before the merge file's rollback.
   Exact: it deletes only the rows the file added and takes off only the marks it wrote, each matched to the ledger as
   above; it refuses (`ROLLBACK_DRIFT`), changing nothing, if one of those rows changed since (a later merge moved or
   re-marked it; the record a row was moved from is read with `zella_evidence_uuid`, as the apply reads it). A row holding one of the file's keys that matches no ledger merge is never touched and never stops it.
   It holds the same business locks while it runs: its rows are matched once, each by the ledger's primary key, into a
   temporary table dropped at commit. Measured on the isolated copy (8 Dec 2026), 2,000 merges and 991 carried rows:
   0.8 s (d6e1ba41's rollback, which compared the ledger key as text, took 28.1 s), with the same rows as before the
   apply.
7. Known limits. Each one fails open: it misses an opt-out, and the person can be contacted again (`NN-8`, `NN-11`):
   an opt-out on the dropped record's number or address alone is missed where production's merge cleared that detail
   and the kept customer doesn't hold it; the kept record's own opt-in dated after the merge counts as a later choice
   (no row has an insert time), so an opt-out from the merge is not carried over it; a chain of earlier merges whose
   rows were re-marked is judged on its last merge only, so an opt-out only an earlier merge of the chain would have
   carried is missed. A customer that absorbed more than one record is no longer a limit (the backend review of
   bba58d3e: each merge sees the earlier ones' carries, and a row another merge moved is judged at its own merge).

Tests: `tests/merge_opt_out_backfill/run.sh` (isolated Postgres only): merges made with production's own merge
function; the case the finding names (the dropped record opted out, the kept record opted in later) and its mirror,
a choice recorded after the merge, a future-dated moved opt-in, a customer that absorbed two records (T, and V with
a future-dated opt-in), another business's merge and a row planted across
businesses, the number-only limit, a merge made after #728, run twice, the exact rollback twice, drift refusals, a
held lock, the sizing check agreeing with the file, and the reserved keys (a member's are stripped; a row already
holding one stops the file; other rows with them neither stop nor change under the rollback).

### An opt-out wins a tie (D-247, same decision)

`sql/zella_consent_tie_opt_out.sql` and `sql/zella_consent_tie_callbacks.sql` are built, not applied. They change no row.
After them every latest-consent lookup reads an opt-out first when an opt-in and an opt-out carry the same
`recorded_at`, lets an opt-in dated in the future count only once its time has come while an opt-out always
counts (owner ruling on #728, option c), and never counts an opt-in a customer merge brought in dated after that
merge (option B; the merge marks it with `merged_at` in its evidence) (one rule, `ARC-7`). Each needs the owner's approval (`NN-4`), one at a time, with a backup of the
functions' definitions before (the archive keeps them too) and proof after.

1. `sql/zella_consent_tie_opt_out.sql`: `zella_can_contact`, `zella_unsubscribe_email` and `zella_admin_contact_lookup`,
   production's versions only (db66f83d, 90e42430, 35ca7417); no other built file changes them. It also gives
   `zella_update_outbound_sms` the rule, on `sql/zella_sms_stop_words.sql`'s version (64f9c723, live since 23 Dec 2026). It adds the server-only
   `zella_evidence_uuid` (89a958a990a398060903a33883097f1d; the same for an id, customers.metadata's `merged_into`;
   only this file creates it, its rollback drops it once unused); it needs `sql/zella_merge_ledger.sql`'s `zella_evidence_time` (4be8b3fa9720cedf95afbadd48ab86ee; the one safe reader of a merge time in evidence: NULL for a
   bad value, never an error; `sql/zella_consent_tie_callbacks.sql` and #726's `sql/zella_form_lead_match.sql` create the
   same one, md5-pinned; each rollback drops it only once no function uses it) and the server-only
   `zella_consent_latest` (one effective-consent rule, used by `zella_can_contact` and the customer merge; an opt-in dated in the future doesn't count until its time, an opt-out always counts, owner ruling on #728 option c). Apply it
   before `sql/zella_merge_keeps_opt_out.sql` (which edits its `zella_unsubscribe_email` further, to 09857a69; run
   again after that file, this file accepts that version and changes nothing, tested). Verify the md5s: afa07dc5f588757d45e9e7dfccae6f4b,
   5a0f48f280928d329ca5434419f06c5d, 038e18d1c603a35e5b8baa8bf54bfa60, and `zella_consent_latest`
   5791cc918f23bada18dd2f38f277cd4d. It also gives `zella_claim_callbacks`' number read the same rule (backend review
   on #728), on contact window's version only: it becomes 31f7d8005535f2fdec7291af6dd30fe1 (the callbacks file's own
   result). **Order, mandatory (ruling on #728, CodeAnt 4835721674): the messaging safety order goes first, with
   `sql/zella_live_switches.sql` (#730) and `sql/zella_contact_window.sql` (#731), then this file.** Those two change
   `zella_claim_callbacks` from production's version only, so a tie file applied before them would stop them and leave
   callbacks without contact window's checks. On production's version (f461b104) or live switches' (0852ba59) this
   file refuses (`VERSION_MISMATCH: apply sql/zella_live_switches.sql (#730), then sql/zella_contact_window.sql (#731)
   first`) before it changes anything, and so does `sql/zella_merge_keeps_opt_out.sql`, which needs it. On that base,
   this file and the callbacks file give 31f7d800 in either order, and the rollbacks in reverse order give contact
   window's version back exactly (tested). Follow-up (a DB-2 gap in contact window itself, also on main's version):
   running `sql/zella_contact_window.sql` again after the tie files refuses (`VERSION_MISMATCH` on
   `zella_claim_callbacks`, which is then 31f7d800), changing nothing; it should accept that version as done.
2. `sql/zella_consent_tie_callbacks.sql`: `zella_claim_callbacks`, only after the messaging safety order's step 3
   (`sql/zella_contact_window.sql`, version a02b3cdd). Before that it refuses (`VERSION_MISMATCH`, naming the file to
   apply first) and changes nothing, so live switches and contact window still meet production's version. Verify:
   31f7d8005535f2fdec7291af6dd30fe1. When `sql/zella_consent_tie_opt_out.sql` already made that edit, it changes nothing,
   and so does its rollback (that file's rollback restores it). Its rollback comes before contact window's (which
   refuses while it is applied).
   **Calls already claimed (CodeAnt on #728):** the claim hands a call to n8n's Outbound Calls workflow as
   `in_progress`, and the workflow dials it with no second check. So both tie files check those rows again before they
   commit, with the new rule: a callback it refuses is cancelled (`do_not_contact`, as the claim now does), and (tie
   file only, since it also changes `zella_can_contact`) a follow-up call whose customer can't now be called goes back to
   the queue with its attempt given back, so the claim routes it by its own rules. While they do, `callbacks` (and, for
   the tie file, `followup_tasks`) are locked against row locks and writes, reads going on, so nothing is claimed under
   the old lookup in between; each waits at most 2 seconds for that lock (`AI-12`) and otherwise stops, changing
   nothing: run it again. The recheck itself stops after 2 seconds (`statement_timeout`), changing nothing. It reads
   each call's own business only: another business's call to the same number is left alone (`TEN-3`). The rollbacks
   leave those rows as they are (`NN-8`). `sql/zella_merge_keeps_opt_out.sql` makes its triggers on `customers` and
   `contact_consents` with `CREATE OR REPLACE TRIGGER`, so a call reading `customers` never waits for it. **Apply both while `calls_live` is off**
   (it is off on production): a call the workflow read in the seconds before the commit could still be dialed once.
   **For the owner (not done; no live n8n change was made):** closing that last window for good needs a check in the
   workflow itself, a database call right before the Vapi request that confirms the call is still `in_progress` and
   still allowed; today it calls `zella_mark_call_placed` only after Vapi accepts. Tested on the isolated Postgres 16
   (`tests/consent_tie_opt_out/run.sh`: calls in progress before each file, the cancelled and requeued rows, opted-in
   calls untouched, and the 2 second lock wait on each table).
3. Rollbacks: `sql/rollback/zella_consent_tie_callbacks_rollback.sql` and
   `sql/rollback/zella_consent_tie_opt_out_rollback.sql` (exact; refuse `ROLLBACK_DRIFT` on change). The callbacks
   rollback run again after both, on production's version (f461b104) or contact window's (a02b3cdd) with no archive
   row of either file, changes nothing (`DB-2`; tested twice). The second never
   drops `zella_consent_latest` while any function's source mentions it (as written, comments and strings included;
   case-insensitive, whole word) or anything depends on it (`pg_depend`: a BEGIN ATOMIC function, a view); it refuses,
   naming them, and changes nothing (both specialists on #728). The one exception is an allow-list pinned by signature
   and source md5: #726's `zella_form_consent_confirm_trg` as released (it mentions the helper in comments only), so
   with #726's `sql/zella_form_lead_match.sql` applied this rollback runs on its own, without #726's (tested); a changed
   version of that trigger is refused. Known limit: a call built at run time from fragments of the name. It drops
   `zella_evidence_uuid` only when no function's source mentions it (otherwise it keeps it, and the caller keeps
   working); anything the catalog records as depending on it (`pg_depend`: a view, a BEGIN ATOMIC function, which name
   it in no `prosrc`) is refused by name before any change (`ROLLBACK_DRIFT`, CodeAnt on #728; tested).
   Files that redefine a function this file edits (CodeAnt on #728): `sql/zella_unsubscribe_limit.sql` (applied, in
   `sql/MANIFEST`) checks `zella_unsubscribe_email`'s version and refuses to run again after this file, changing nothing
   (tested). The files from before the schema baseline that redefine `zella_can_contact`, `zella_unsubscribe_email` or
   `zella_claim_callbacks` with a plain `create or replace` and no version guard (`zella_automation_foundation`,
   `zella_automation_foundation_fix1`, `zella_messaging_extras`, `zella_run_all`, `zella_workflows`) are not pending and
   are never run again once this file is applied: each would silently restore the older lookup (recorded_at only).
4. #726's form lead functions carry the same rule in their own file; its confirm trigger keeps its own copy of `zella_consent_latest`'s customer reading. Whichever of #726 and #728 merges second replaces that copy with `zella_consent_latest` in a follow-up file (ARC-7). Postgres 17: apply once on an isolated 17 copy
   before the deploy window (never production).
