## Messaging safety order (owner approval, 4 Dec 2026)

`sql/zella_live_switches.sql` (message only, `ARC-8`, `NN-3`) and `sql/zella_contact_window.sql` (contact hours,
`COM-3`) both change `zella_prepare_sms`, `zella_claim_callbacks` and `zella_claim_followup_calls`;
`sql/zella_texting_sender.sql` (each business's own number, owner decision D1, `COM-11`) changes `zella_prepare_sms`
too. They stack in one order, each step with its own approval (`NN-4`, `DEC-1`). **Rebuilt (D-258):** the rebuilds of `sql/zella_live_switches.sql` (#730), `sql/zella_contact_window.sql` (#731, merged 8 Dec 2026), `sql/zella_texting_sender.sql` (#732) and `sql/zella_texting_range_guard.sql` (#736) are merged and apply on top of #727; none is applied.

1. `sql/zella_admin_access_safety.sql`, then `sql/zella_live_switches.sql` (Admin safety steps 1 and 2 above).
   #727 (`sql/zella_contact_key.sql`, `sql/zella_sms_stop_line.sql`, "Every text says how to stop" below) deploys
   before this order (owner decision D-258, 7 Dec 2026). Live switches accepts #727's `zella_prepare_sms` as well as
   production's, as exact pairs: production's `8d7704f5` becomes `d4d29b8c`, #727's `a5e0c67e` becomes `4724dbb5`,
   which is exactly what #727 makes of live switches' version, so both orders end in the same function (stop line and
   message only both hold) and the files above it see one version. Its rollback puts back the version it found
   (archived, md5 checked against its pair) and refuses (`ROLLBACK_DRIFT`) when #727 was applied on top of it; #727's
   rollback refuses while live switches sits on top. Tests: `tests/live_switches/after_stop_line.sh`.
   With #727 first, the steps after this one need their rebuilt files (owner decision D-258; CodeAnt on #730; #731, #732
   and #736 are merged since 8 Dec 2026, so this is history): before #731, #732 and #736 merged, main's `sql/zella_contact_window.sql` accepts only live switches' `d4d29b8c` and refuses
   `4724dbb5` (`VERSION_MISMATCH`, nothing changed), and main's `sql/zella_texting_sender.sql` and
   `sql/zella_texting_range_guard.sql` likewise refuse #727's versions. So merge #730, #731 (contact window), #732 (texting sender) and #736 (range guard) before applying
   any of steps 1 to 4, and apply them in this order: live switches, PR #168's files, contact window, then the texting
   files.
2. `sql/zella_customer_timezone.sql`, `sql/zella_reminder_times.sql`, `sql/zella_usage_month.sql` (PR #168), if not
   applied yet.
3. `sql/zella_contact_window.sql`. Before step 1 it refuses (`VERSION_MISMATCH`, "apply sql/zella_live_switches.sql
   first") and changes nothing. With #727 and #725 applied first (owner decision D-258, 7 Dec 2026) it also accepts
   their versions, as exact pairs: `zella_prepare_sms` `4724dbb5` (#727's with live switches' check) becomes `57a87a76`,
   and `zella_create_callback` `da0bf254` (#725's) becomes `3a3e563f`, exactly what #727 and #725 make of its own
   versions (the stop line and the callback key stay). It archives the version it found and makes its change by exact
   edits, the result checked. With `sql/zella_tool_policy_shared.sql` (#235) applied before it, its
   `zella_create_callback` with #725 (`9285ad0b`) becomes `8786da22`, the same text as #235 applied after it, so the two
   go in either order. Applied before #727 or #725 (its own versions, nothing archived), with them on top, its rollback
   refuses naming the file to roll back first. Tests: `tests/contact_window/after_stop_line.sh`.
4. `sql/zella_texting_registration.sql`, then `sql/zella_texting_sender.sql` (Texting sender steps 1 and 2, below).
   Before step 3 the sender file refuses and changes nothing: on production's `zella_prepare_sms` with
   `VERSION_MISMATCH` "apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first", on live switches'
   with "apply sql/zella_contact_window.sql first". Its `zella_prepare_sms` is contact window's with only the sender
   changed, so message only, opt-out, do not contact, the contact window and the dry run with the texting switch off
   all still hold. Then the rest of the texting list (range guard, inbound) in its own order.
   With #727 applied first (owner decision D-258, 7 Dec 2026) the sender file also accepts #727's versions, as exact
   pairs: `zella_prepare_sms` `57a87a76` (#727's on contact window's) becomes `b99cfa39` and `zella_log_outbound_sms`
   `e33b6272` (#727's on production's) becomes `e0da1b39`, exactly what #727 makes of the sender's own versions, so the
   stop line and the log's 1600-character fit stay. It archives the version it found and makes its change by exact
   edits, the result checked; its rollback puts that archived version back (md5 checked against its pair), and #727's
   rollback refuses while it sits on top. Tests: `tests/texting_sender/after_stop_line.sh`.
   `sql/zella_texting_range_guard.sql` (#736) accepts #727's `e0da1b39` too and gives `4e198fda`.
5. The files on top of contact window, in their own order: `sql/zella_business_clock.sql`, then `sql/zella_ai_dates.sql`
   and the rest of the date and time zone list. None of them changes `zella_prepare_sms`, so step 4 and step 5 don't
   depend on each other.
   After `sql/zella_business_clock.sql`: `sql/zella_check_renewals_stripe.sql` (G-02, G-24: the old daily
   `zella_check_renewals` leaves Stripe subscriptions to Stripe's events and the one payment stop check). It replaces
   business clock's `zella_check_renewals` (`358640b7…` to `7aa2d213…`) and refuses with `VERSION_MISMATCH` before it.
   Apply it before Stripe payments are switched on. Before applying, count the Stripe rows the old job already moved
   (`select count(*) from public.subscriptions where provider = 'stripe' and status = 'renewal_due'`); this file
   doesn't rewrite them (`DB-5`), so any found are reported to the owner (B1 can be skipped once for each). Its
   rollback goes before business clock's (which refuses while it is applied, `ROLLBACK_DRIFT`).

Why live switches first: three other chains already stack on it unchanged (`sql/zella_platform_approvers.sql`, the AI
and phone files, the locations files), while only contact window's own tests and the date and time zone tests apply
contact window. Putting contact window on top changes one migration and its rollback; the other order would change
live switches, its rollback and every chain built on it. With both applied, message only and an opt-out or do not
contact still stop a contact on their own, and the window still moves work, never drops it
(`docs/ARCHITECTURE.md` §18.5a, "Message only and contact hours together").

Rollback, newest first, each refusing (`ROLLBACK_DRIFT`) and changing nothing while a later file is still applied:

1. The texting files above the sender, newest first (`sql/rollback/zella_texting_inbound_rollback.sql`, then
   `sql/rollback/zella_texting_range_guard_rollback.sql`, after re-importing the previous Follow-up Texts and SMS Sender
   workflows: see "Work envelope at the dispatch boundary").
2. `sql/rollback/zella_texting_sender_rollback.sql` puts contact window's `zella_prepare_sms` and production's
   `zella_log_outbound_sms` back exactly (from `zella_function_archive`, md5 checked before and after the restore,
   refuses on drift).
3. `sql/rollback/zella_contact_window_rollback.sql` puts live switches' version of the three functions back exactly (md5
   checked, refuses on drift); where it found #727's `zella_prepare_sms` or #725's `zella_create_callback`, it puts
   that archived version back (md5 checked against its pair).
4. `sql/rollback/zella_live_switches_rollback.sql` puts back the version it found: production's, or with #727 applied
   first (owner decision D-258) #727's `zella_prepare_sms` (`a5e0c67e`), archive md5 checked against its pair. With
   #730 merged (main's rollback before it sets no lock timeout), its trigger drop on `platform_settings` waits at most
   300 ms, so voice-path reads are never held longer: if the table is busy it fails, changing nothing; run it again
   when calls are quiet.

`sql/zella_contact_window.sql`, `sql/zella_texting_sender.sql` and their rollbacks follow "One schema change at a time"
(read committed, then the `zella_schema_change` lock, before their version checks). So contact window's rollback and
the sender's apply, run at the same moment, go one after the other, and the second refuses on what the first committed;
contact window is never rolled back under an applied sender. `sql/zella_live_switches.sql` and its rollback do not take
the lock yet (they are being changed in pull requests #240 and #247).

Rollback step 4 restores #727's `a5e0c67e` from `4724dbb5` only with #730 merged: main's `sql/zella_live_switches.sql`
before #730 does not apply on top of #727 (`VERSION_MISMATCH`), and its rollback refuses `4724dbb5` (`ROLLBACK_DRIFT`).
Rehearsed on main with #730 and #731 (isolated server, 8 Dec 2026): #678, #725 and #727, then live switches
(`4724dbb5`), the three contact hours files and contact window (`57a87a76`); contact window's rollback gave `4724dbb5`
and live switches' rollback `a5e0c67e`.

Tests: `tests/messaging_safety_order/run.sh` (all three files, and both orders of that race),
`tests/messaging_safety_order/target_guard_test.sh` (the test uses only a database it creates), `tests/texting_sender/run.sh`
(the four texting files on top of live switches and contact window).
