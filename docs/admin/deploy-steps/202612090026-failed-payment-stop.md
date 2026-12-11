## Failed payment stop (D-63, D-112, D-123, D-125; #169 rebuild R12)

Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`). Nothing here
turns the stop on.

1. `sql/zella_payment_stop.sql` (R12a), after `sql/zella_live_switches.sql` and `sql/zella_platform_approvers.sql`
   (it refuses with `VERSION_MISMATCH` before them). It adds the switch `payment_stop_live` switched off, the check
   `zella_payment_stop` and the record `payment_stop_events`. Verify: `select value from public.platform_settings where
   key = 'payment_stop_live';` gives `false`. Before it, check that `payment_stop_live` has no row in
   `platform_settings` or `live_switch_catalog`: on a first install the file refuses with `SWITCH_PRESET` over either,
   so its rollback only removes what it created. A `payment_stop_events` table already there is refused
   (`VERSION_MISMATCH`) unless it is exactly the table this file makes. **The payment stop depends on one subscription
   row per business:** the check reads that row, so the file refuses to install unless `subscriptions_business_id_key`
   (`UNIQUE (business_id)`) is in place, valid and ready. It checks this only when it is applied: never drop or rebuild
   that key while any payment stop part is applied.
2. **Merged, not applied** (#735, merged 8 Dec 2026, under D-258: the fix for the rollback found at the 7 Dec 727-1 deploy,
   which would have dropped #727's `payment_stop_tables` and its row). A full apply on production's current state can't be
   tested until its prerequisites (`zella_live_switches`, `zella_platform_approvers`, `zella_payment_stop`,
   `zella_invite_email_gate`) are applied.
   `sql/zella_payment_stop_writes.sql` (R12b), after step 1 (`VERSION_MISMATCH` before it). It lists the four tables the 8 Dec 2026 deploy made with `business_id` (`inbound_sms_routes`, `auto_reload_cap_overrides`, `billing_checkout_holds`, `concurrent_call_limit_reasons`) as not guarded, each with its reason, so it applies on production since then. It adds the guard on the 89
   tables in `payment_stop_tables`. Production already has that list: #727 made it on 7 Dec 2026 (card 727-1), with
   its one row `zella_sms_stop_line_days` (not guarded). Owner decision D-258: this file accepts an existing list only
   with exactly its shape (the check #727 makes), keeps #727's row, refuses (`VERSION_MISMATCH`) a row for one of its
   own tables with other values, and records the list (if it makes it) and each row it adds as its own
   (`zella_function_archive` markers, as #727 does, each with the values it wrote). Its rollback refuses
   (`ROLLBACK_DRIFT`, nothing changed) when one of those rows has other values since, so a later decision is never
   deleted; otherwise it removes only those rows, and drops the list only when
   this file made it and it is then empty, so #727's list and row stay and #727's own exact rollback still runs; rolled
   back out of order (after #727 added its row to a list this file made), it hands the list on to #727, so #727's
   rollback drops it once empty. The file and its rollback wait at most 5 seconds for each table lock (`lock_timeout`;
   its 89 triggers lock `calls`, `appointments` and the rest, on the voice path): if a table is busy it fails, changing
   nothing; run it again when calls are quiet. `zella_customer_merges` (#726's `sql/zella_merge_ledger.sql`) is listed,
   not guarded, once that table exists; if the ledger is applied after this file, run this file again (safe twice) to
   list it; if the ledger is rolled back after this file listed it, running this file again removes that row (a row
   this file added whose table is gone, with its marker; a row for a missing table it didn't add still stops it). Tests: `tests/payment_stop_writes/after_stop_line.sh`, and `PSW_STATE=727 tests/payment_stop_writes/run.sh`
   (every per-business check on production's state with #727). It refuses (`VERSION_MISMATCH`, naming them) when production has a table with
   `business_id` that the list doesn't decide, for example one added by a file applied after this was built: add it to
   the list in a reviewed change first. Two such tables are known: `concurrent_call_limit_reasons`
   (`sql/zella_calls_at_same_time.sql`, #287) and `staff_invitation_admin_reasons` (#705). Both are written only by
   Zella Voice owners through a server function, so each is added as
   `('<table>', false, 'Zella Voice platform data')`, not guarded, in whichever order they are applied. Verify: `select count(*) from pg_trigger where tgname =
   'zella_payment_stop_guard';` gives 89. It also changes `zella_invite_email_gate` (`7bb7a7f7…` to `c39bee09…`,
   archived first), so no invitation email goes out while the business is stopped: **apply
   `sql/zella_invite_email_gate.sql` first** (otherwise `VERSION_MISMATCH`, nothing changes).
3. `sql/zella_payment_stop_calls.sql` (R12c), after step 1 (in the deploy order (`docs/admin/deploy-order.d/`) right after
   `zella_calls_at_same_time`, applied to production on 8 Dec 2026, card 10). Its change of the outcome check on `assistant_deliveries` (written on every call) waits
   2 seconds at most for that table (`lock_timeout`, `AI-12`): when calls are busy it stops with "lock timeout" and
   changes nothing, so run it again when calls are quiet; the rollback does the same. It replaces `zella_call_gate` and `zella_assistant_for_call`
   from production's versions only (`VERSION_MISMATCH` otherwise): `sql/zella_call_limits.sql`'s, and for
   `zella_assistant_for_call` also card 10's `c53f11fc` (`sql/zella_calls_at_same_time.sql`), on which it makes card
   10's exact change in its own version (`86d2f66d`), so the plan-based limit on calls at the same time is kept; the
   rollback gives back the version it replaced. Verify after the apply: `select md5(pg_get_functiondef(
   'public.zella_assistant_for_call(text,text,text)'::regprocedure));` gives `86d2f66d46f0626718765e594c87ff5c` on
   today's production and comes before
   `sql/zella_money_dates.sql` (see the billing chain notes). No edge function deploy is needed: voice-rules already
   dials `forward_number` and plays the closed message. Forwarding and closing happen only while `payment_stop_live` is
   on; with it off (as applied), calls carry on unchanged and are only counted as a dry run. Verify: `select
   public.zella_call_gate(<business>) ->> 'payment_stopped';` answers. The file adds the outcome check NOT VALID and
   never scans it (each file is one transaction, `QA-5`; the reviewer's P1 on #679).
   Right after it, `sql/zella_payment_stop_calls_validate.sql` (same approval): the scan of that check, in a
   transaction of its own (VALIDATE takes SHARE UPDATE EXCLUSIVE, so calls go on writing `assistant_deliveries` while
   it runs); `VERSION_MISMATCH` unless the check is exactly step 3's; it waits 2 seconds at most (`lock_timeout`), and
   if it stops, run it again (until then new rows are checked all the same). Verify: `select convalidated from
   pg_constraint where conname = 'assistant_deliveries_outcome_check';` gives `t`. Rollback:
   `sql/rollback/zella_payment_stop_calls_validate_rollback.sql` (the check back NOT VALID, same definition), before
   step 3's rollback.
   Then `sql/zella_delivery_summary_outcomes.sql` (CodeAnt round 3 on #679; its own approval): the AI agents page's
   7 day summary (`zella_admin_agent_deliveries_summary`) also counts closed_usage, over_call_limit, forwarded_payment
   and closed_payment calls (four new columns at the end). It only counts, so it needs nothing of step 3, but it is
   listed after it. A new column changes the result type, so the function is dropped and made again in one
   transaction with its grants put back exactly (read before, checked after); `VERSION_MISMATCH` unless the function is
   the applied file's `39670a0a` or this file's `ad61819d`. Deploy the edge (`owner-provision-business`) and the web
   build after it; both work without it (the extra counts are left out). Rollback:
   `sql/rollback/zella_delivery_summary_outcomes_rollback.sql` (the archived definition and grants, exactly), before
   step 3's rollback.
   **Done, 9 Dec 2026 pm (owner's approval, card A3; migration log 20261209103654), ahead of steps 1 to 3 (it needs
   none of them):** `ad61819d…`, grants the same set as before, one archive row, its `acl` record.
4. The later parts (R12d, R12e) come after step 3, each with its own approval.
5. Turning `payment_stop_live` on is a separate approval by both owners (one asks, the other approves), only after every
   part is applied and its dry run records have been checked.

Rollback, newest part first; `sql/rollback/zella_payment_stop_rollback.sql` last (it refuses with `ROLLBACK_IN_USE` while a
later part still asks the check). Every part's rollback refuses while the switch is on (`ROLLBACK_SWITCH_ON`) or a
request to turn it on waits (`ROLLBACK_REQUEST_WAITING`), under the switch's own lock: an owner turns the switch off
first. R12a's keeps `payment_stop_events` when it has rows.
