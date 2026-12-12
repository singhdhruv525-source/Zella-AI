# Admin redesign: deploy order

The order in which the admin redesign (pull requests #163 to #166) reaches production. Each step needs the owner's
approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`). Nothing here has been applied or deployed.
Owner decision E10, 1 Dec 2026.

## Why the order matters

The edge function `owner-provision-business` reads `industries.identity`, the column added by
`sql/zella_industry_identity.sql`:

- `industries_list` (Industry configuration) selects `identity`. Without the column the read fails and the page can't
  list industries.
- `dashboard_data` (the Businesses list fallback) selects `identity` from `industries`. Without the column it fails.
- `business_detail` (the business page) reads the industry name apart from its colors, so it still loads without the
  column (identity is then empty).

So the identity migration is applied **before** that edge function is deployed. The edge function is deployed
**before** the web app: a web app served by an older edge function shows the default colors in the editor, and a save
from there would replace the seeded colors.

## Steps

1. Apply `sql/zella_industry_identity.sql` (#163).
2. Apply `sql/zella_admin_industry_reads.sql` (#163). It refuses to run without step 1 (`VERSION_MISMATCH`).
3. Apply `sql/zella_admin_businesses_page.sql` (#164). The Businesses list falls back to the edge list until it is
   applied.
4. Apply `sql/zella_cancellations_job.sql` (#164). It needs `sql/zella_cancellations_scheduled.sql` (applied). Its
   job `zella_cancellations_due` is created switched off; switching it on is a separate owner approval, one change on
   its own, after this step. The page open path keeps cancelling due businesses until then.
5. Apply `sql/zella_admin_documents.sql` (#166). Until it is applied, the Verification desk says it needs the update
   (the edge answers `NOT_INSTALLED`).
6. Deploy `owner-provision-business` (#163, #164 and #166 change it). Its `identity` selects need step 1.
7. Deploy the web app (#163 to #166; #165 is web only).

Before steps 2, 3 and 5, the pages that need them say they need the latest Zella Voice update; nothing shows a false zero.

## Admin safety (owner decisions C2, R1, R2, D2, E4; 2 Dec 2026)

Each step needs its own approval. None of them turns a switch on or changes a setting's value.

1. Apply `sql/zella_admin_access_safety.sql`. From then on the server can't grant the owner role, Super admin
   without a reason, an approver, or a matrix change by writing the tables directly.
   Until step 4 is deployed, the edge function in production still writes `platform_admins` directly, and its invite
   form starts at Super admin with no reason: after step 1 that write is refused (`REASON_REQUIRED`), while the
   invitation email for a new account has already gone out. So no admin is invited, reactivated or given a new role
   between step 1 and step 4. Any invitation sent in that window is sent again after step 4, so its admin row exists.
2. Apply `sql/zella_live_switches.sql` (needs step 1). **Rebuilt on top of #727 (D-258): merged, not applied** (#730, merged 8 Dec 2026). The spam automation page can no longer switch its alerts on
   alone; that becomes a request on Live switches.
2a. Apply `sql/zella_platform_approvers.sql` (needs step 2). From then on only the two owners (either of them) approve and
   switch off, switching on needs both, and nothing can be switched on until the owner names the partner. Until step 4
   other admins can neither switch off nor ask to stop (the earlier function has no "Ask to stop"), and the partner can
   be named only once step 4 is deployed, so deploy step 4 right after this one.
3. Apply `sql/zella_ai_model_gate.sql`. The model settings can then only change through a request with a passing
   evaluation; there is no evaluation runner yet, so none can apply.
4. Deploy `owner-provision-business`. Adding or changing an admin goes through `zella_admin_access_set`, so it fails
   closed ("needs a database update") if step 1 isn't applied; the Live switches and AI model panels say the same
   before steps 2 and 3.
5. Deploy the web app.
6. Check the audit log for admin invitations or role changes made between step 1 and step 4. Send each such invitation
   again from Users and access, and check the admin appears with the intended role.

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

## Two owners (owner decision D-80, 4 Dec 2026)

The owner and the partner get exactly the same platform rights. Each step needs its own approval (`NN-4`); none turns
a switch on.

1. After "Admin safety" step 2a (`sql/zella_platform_approvers.sql`, with pull request #240): apply
   `sql/zella_partner_equal_owner.sql`. It refuses to run without them (`VERSION_MISMATCH`).
2. Apply `sql/zella_partner_equal_owner_pending.sql`. It changes only the functions whose files are applied and says
   which it skipped (`skipped ...: sql/<file>.sql is not applied yet`).
3. Deploy `owner-provision-business` (it asks the database who is an owner, `owner_flag.ts`), then the web app (it reads
   `platform_owner`). Before step 1 the deployed function treats only the owner role as an owner, as today.
4. **After every later apply of one of these files, run `sql/zella_partner_equal_owner_pending.sql` again** (its own
   approval): `zella_ai_model_gate.sql`, `zella_offers_owner_only.sql`, `zella_plan_discount_rule.sql`,
   `zella_business_staff_notes.sql`, `zella_setup_saves.sql`, `zella_business_email.sql`,
   `zella_business_email_mailbox_link.sql`, `zella_billing_tab_reads.sql`. Until it runs, that file's owner checks let
   in the owner role only (the partner is refused; nobody gains anything).

Rollback, newest first: the previous web build, the previous edge function, then
`sql/rollback/zella_partner_equal_owner_pending_rollback.sql`, then `sql/rollback/zella_partner_equal_owner_rollback.sql`
(it refuses while an `owner_change` request waits, while no active admin holds the owner role, or while a purge run
approved by one owner waits to run). Roll both back before rolling back any file they changed.
**Before the first step**, check read only that an active admin holds the owner role and that no purge run approved by
one owner waits (`select count(*) from platform_admins where role = 'zella_owner' and is_active` is at least 1;
`select count(*) from retention_purge_runs where status = 'approved' and (owner_approved_by is null or
second_approved_by is null)` is 0). The previous web build and edge function already treat only the owner role as an
owner, so if the partner is the only owner, give an admin the owner role first, with the owner's written approval
(review 6194759454). Run or cancel a waiting one approval run first.

## AI and phone (owner decisions AP1 to AP12, AA4 to AA16; 2 Dec 2026)

Each step needs its own approval; none turns a switch or a timed job on. After `zella_platform_approvers.sql`:

1. `sql/zella_setup_test_calls.sql`, `sql/zella_number_order_approvers.sql`, `sql/zella_number_moves.sql`,
   `sql/zella_emergency_ack.sql`, `sql/zella_call_samples.sql`, `sql/zella_call_search.sql`,
   `sql/zella_knowledge_gap_counts.sql`, `sql/zella_ai_rollouts.sql` (needs `zella_ai_model_gate.sql`),
   `sql/zella_provider_rates.sql`, in that order.
2. `sql/zella_aiphone_today.sql` (needs every file in step 1).
3. Deploy `owner-provision-business` (`aiphone.ts`; number order decisions and provider rates now ask the database for
   an owner (either of the two owners)). Provider rates and the usage summary fail closed until step 1 is applied.
4. The four timed jobs (`zella_number_orders_remind`, `zella_emergency_ack_check`, `zella_call_samples_build`,
   `zella_ai_rollouts_tick`) are created switched off; each is switched on separately with the owner's approval.

Rollback: newest first, each file's `sql/rollback/` counterpart, after redeploying the previous edge function.

The AI and phone web build (branch `claude/aiphone-ui`) goes last, after step 3 and with its own approval, so the new
area never runs ahead of its backend. Switching on the timed jobs stays a separate step (step 4). To undo it, redeploy
the previous web build first.

## Calls at the same time from the plan (owner decision PL3, 5 Dec 2026, D-105)

`sql/zella_calls_at_same_time.sql` is built, not applied. It depends only on production (md5 checked) and works before
or after `sql/zella_pricing_v11.sql`. Until the price list is applied, production's plans are `base` or `pro`, and
those keep today's rule (the business's own value, else the platform setting `voice_max_concurrent_calls`, 10), so the
file changes nothing for callers on its own. Each step needs the owner's approval (`NN-4`):

1. Read only, before applying. It lists the businesses whose limit changes: today's limit (the business's own value,
   else the platform setting) next to the one this file gives, counted by plan tier, old limit and new limit. A
   business whose limit stays the same is not listed (CodeAnt on #287). First
   `select to_regclass('public.pricing_plan_limits');`: when it is null, the price list isn't applied, no business is
   on Core, Nova, Apex or Custom, and nothing changes; stop here. Otherwise:
   ```sql
   with plat as (
     select case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                 then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end as v),
   x as (
     select p.tier, coalesce(b.voice_max_concurrent_calls, plat.v) as old_limit,
            case when p.tier = 'custom' and b.voice_max_concurrent_calls is not null then b.voice_max_concurrent_calls
                 else coalesce((select greatest(1, least(l.value, 100))::integer from public.pricing_plan_limits l
                                 where l.catalog_version = coalesce(to_jsonb(p) ->> 'catalog_version',
                                                                    (select c.version from public.pricing_catalog_versions c where c.is_current))
                                   and l.plan_code = 'plan_' || p.tier and l.limit_key = 'concurrent_calls' and not l.unlimited),
                               coalesce(b.voice_max_concurrent_calls, plat.v)) end as new_limit
       from public.businesses b cross join plat
       cross join lateral (select public.zella_billing_period_bounds(b.id, now()) as bnd) w
       cross join lateral (select (case when w.bnd is not null then public.zella_billing_plan_at(b.id, (w.bnd ->> 'from')::timestamptz)
                                        else public.zella_billing_plan_current(b.id) end).*) p
      where p.tier in ('core', 'nova', 'apex', 'custom'))
   select tier, old_limit, new_limit, count(*) from x where old_limit is distinct from new_limit
    group by tier, old_limit, new_limit order by tier, old_limit, new_limit;
   ```
2. Apply `sql/zella_calls_at_same_time.sql`. Verify: the file's VERIFY line.
3. For each Custom business, a Zella Voice owner sets its contract's number with `zella_admin_set_concurrent_calls`
   (until then it gets the price list's 20). There is no admin screen for it yet. The business's audit row says a
   reason was given; the reason itself is read only by a Zella Voice owner (`zella_admin_concurrent_call_reasons`).
4. After step 2, the admin price list page can drop "Calls at the same time" from its not enforced list
   (`web/src/admin/priceList.js`, `NOT_ENFORCED`), in its own web change.
5. Rollback if needed: `sql/rollback/zella_calls_at_same_time_rollback.sql` (refuses on drift; it keeps
   `concurrent_call_limit_reasons` once it holds a reason). While this file is
   applied, `sql/rollback/zella_call_limits_rollback.sql` refuses (`ROLLBACK_DRIFT`): roll this one back first.

## Rollback

In reverse order: redeploy the previous web build, then the previous edge function, then run each migration's file in
`sql/rollback/` (newest first). The identity rollback refuses while an owner has changed an industry's colors
(`ROLLBACK_WOULD_LOSE_EDITS`).

## One schema change at a time (convention for every migration and rollback)

A migration or rollback that checks a definition and then replaces it starts, right after `begin`, by refusing to run
unless the transaction is read committed (`ISOLATION_REQUIRED`), then takes
`select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));` before its version check. Two such files
run at once then queue, and the second checks what the first committed, so nothing slips in between a check and its
change. The lock is held to the end of the transaction. First used by `sql/zella_callback_scheduling_edit.sql` (#238).

The lock orders transactions; it does not decide what the release should be. So one person owns each production change
from start to finish (`NN-4`): the same person runs the migration or its rollback, never both at once and never
alongside someone else's run of the same file, then checks the result (the file's VERIFY query and the function md5s)
and only then records it in `sql/MANIFEST` and `docs/SCHEMA_STATUS.md`. A rollback that ends with "already rolled
back, nothing to do" while an apply of the same file may still be running is not a result: wait for that run to end,
check the md5s again, and record what is there.

## Texting sender (owner decisions D1 and D8, separate from the steps above)

Four migrations, each its own approval (`NN-4`), in this order: `sql/zella_texting_registration.sql`,
`sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql` (which needs
`sql/zella_shared_number_stop.sql` first: see the next section, "STOP to the shared texting number"). Each refuses to
run before the one it needs (`VERSION_MISMATCH`). The sender file needs `sql/zella_live_switches.sql` and then
`sql/zella_contact_window.sql` first (Messaging safety order, above). Before step 2, record the registration of every business that may
text (`zella_admin_set_texting_registration`): from step 2 on, a business without an own active number and an
approved registration has its customer texts skipped with the reason. Rollback newest first; the rollbacks refuse out
of order. Details: `docs/admin/TEXTING_SENDER.md`. **Rebuilt on top of #727 (D-258): merged, not applied** (#732, merged
8 Dec 2026); it needs the owner's approval like every step above.
With #727 (`sql/zella_sms_stop_line.sql`) applied first (owner decision D-258, 7 Dec 2026; rebuild #736, merged 8 Dec 2026, not applied), `sql/zella_texting_range_guard.sql`
also accepts #727's `zella_log_outbound_sms` on the sender's (`e0da1b39`), as an exact pair: it becomes `4e198fda`,
exactly what #727's edit makes of the range guard's own version (`2c1420a6`), so the log keeps the stop line whole. On it
the change is made by exact edits and checked; the found version is archived, and the rollback puts it back (md5
checked against its pair). #727's and the sender's rollbacks refuse while it sits on top. #727 is applied and lists
only the range guard's earlier versions, so applied after the range guard it refuses (`VERSION_MISMATCH`, nothing
changed): #727 first. `sql/zella_texting_inbound.sql` doesn't change this function and still applies after it.
Tests: `tests/texting_sender/range_guard_after_stop_line.sh`.
Rolling back with #727 applied first: the list under "Messaging safety order" runs as written, newest first (inbound,
range guard, sender, contact window, live switches), and each step puts back #727's versions where it found them: range
guard `zella_log_outbound_sms` `4e198fda` to `e0da1b39`; sender `zella_prepare_sms` `b99cfa39` to `57a87a76` and the log
to `e33b6272`; contact window to `4724dbb5`; live switches to `a5e0c67e`. #727 itself is applied in production and is not
in that list: its own rollback (`sql/rollback/zella_sms_stop_line_rollback.sql`) comes only after all of them, and
refuses (`ROLLBACK_DRIFT`, nothing changed) while any of them sits on top. Rehearsed end to end on a local merge of main
with #730, #731, #732 and #736 (isolated server, 8 Dec 2026): every step ran, and #727's rollback, tried right after the
range guard's, refused as described.

**Work envelope at the dispatch boundary (owner ruling on #736, Option A; `TEN-13`, finding F-06).** With
`sql/zella_envelope_reminders.sql` and `sql/zella_envelope_followup_texts.sql` applied, a claimed reminder or follow-up
text is finished only with its claim token. Before this, `zella_text_item_finish` (the sender's) changed the item
without it, so on an enveloped follow-up task the trigger refused (`CLAIM_TOKEN_REQUIRED`) and the whole log call
failed: a held text lost its range hold and alert, and a blocked text (another number) was not skipped. This is #732's
blocked path too: **#732's blocked path is fixed when #736 applies, so the two deploy together, in this order:
`sql/zella_texting_sender.sql` (#732), then `sql/zella_texting_range_guard.sql` (#736)**, each with its own approval
(`NN-4`). The range guard file:
1. Re-creates `zella_text_item_finish` (the sender's `0b4ae294`, archived, becomes `540b2de1`; exact pair): an item
   claimed with an envelope is held or skipped only when the token in `p_meta` matches its `claim_token_hash`, checked
   as `zella_complete_followup_task` and `zella_complete_reminder` check it; the claim is cleared first, then the item
   is finished. No token or a wrong one: `CLAIM_LOST`, the item unchanged; the log still holds or refuses the text, so
   nothing is sent, and the range hold and alert are kept. An item claimed without an envelope is finished as before.
   Only an item of the calling business and of the text's customer (the log passes its own `p_customer_id`), in its
   claimed state, is touched (`TEN-3`), so a right token never holds or skips an item through an unrelated text of the
   same business (review of #736).
2. `zella_log_outbound_sms` removes `claim_token` from `p_meta` before anything is stored, logged or returned.
3. Takes execute on `zella_text_item_finish` from the service role (only the log calls it; repository searched). The
   rollback puts the sender's version and its grant back.
The n8n follow-up texts and SMS sender workflows put the claim token in the log call's `p_meta`
(`n8n/src/sms-decide-result.js`; generated `n8n/workflows/zella-followup-texts.json` and `zella-sms-sender.json`, one
line each). Import both after the range guard file is applied (credentials, webhook ids and published state kept,
`AUT-7`); a worker without the token still never sends a held or blocked text, but its enveloped item is then left
claimed until its claim expires instead of being held or skipped.
**Rolling back: re-import the previous Follow-up Texts and SMS Sender workflows (without the claim token) first, then
run `sql/rollback/zella_texting_range_guard_rollback.sql`** (`NN-10`, `PRV-7`). The rollback puts back the sender's
`zella_log_outbound_sms` exactly as archived (md5 checked), and that version stores `p_meta` whole: a worker still
sending `claim_token` would have it written into `sms_messages.metadata`. The restored log can't strip it instead,
because then it would no longer be the archived version and the rollback would not be exact (`DB-4`).

## STOP to the shared texting number (owner decision D-178, 5 Dec 2026)

One migration and one workflow change, each its own approval (`NN-4`), in this order:

1. `sql/zella_shared_number_stop.sql`. Before: `select to_regprocedure('public.zella_route_inbound_sms_event(uuid)')`
   is null (nothing to check against customer data; it adds functions and an empty table). After: the same query
   returns the function, and the five md5s match the file's guard.
2. The n8n Event Router (`n8n/workflows/zella-event-router.json`, built from `n8n/src/router-route.js`): inbound texts
   go to `zella_route_inbound_sms_event` with the event id only. Deploy only after step 1, or every inbound text
   dead-letters.

`sql/zella_texting_inbound.sql` calls the rule, so in the texting sender order below it needs step 1 first
(`VERSION_MISMATCH` otherwise). Rollback, newest first: the router back to its previous version, then
`sql/rollback/zella_texting_inbound_rollback.sql` if applied, then `sql/rollback/zella_shared_number_stop_rollback.sql`
(refuses with `IN_USE` while another function calls the rule). Opt-outs it recorded stay recorded (`NN-8`).

## Team text alerts (owner decisions, 4 Dec 2026; branch `claude/staff-sms-dry-run`)

One migration, its own approval (`NN-4`): `sql/zella_staff_sms_dry_run.sql`. Once applied, while `sms_live` is off
each urgent alert that would be texted to the team is recorded as a dry run with its reason instead of waiting to
expire, and an emergency is never texted (email and the in-app pop-up only). Alerts already waiting are recorded by the
dispatcher (`zella_dispatch_n8n`) on its next runs; the `zella_dispatch` job that runs it is off in production (last
recorded in `docs/MEMORY.md`), so until the owner turns it on they stay waiting, and nothing wakes Staff Texts either.

**Order with `sql/zella_event_dispatch.sql` (built, not applied):** this file changes `zella_dispatch_n8n`
(48ebbf41 to 49cd9b00), and `zella_event_dispatch.sql` accepts only 48ebbf41. Apply `zella_event_dispatch.sql` first
(it leaves the dispatcher unchanged, so this file's guard still passes). Applied the other way round,
`zella_event_dispatch.sql` stops with `VERSION_MISMATCH` and changes nothing until its guard is updated.

Never re-run `sql/zella_notify_via.sql` or `sql/zella_staff_sms.sql` afterwards: they have no version guard and would
put the old functions back. Rollback: `sql/rollback/zella_staff_sms_dry_run_rollback.sql`.

**Before applying: nothing in flight (D-81).** The file stops new hand-offs, but it can't recall a text the old claim
already handed to n8n: an emergency handed out before it commits could still be texted. So, in order:

1. No new team text claims: `sms_live` is off (off as last recorded in `docs/MEMORY.md`; check it), or, if it is
   on, the owner first deactivates the n8n workflow "Zella Voice - Staff Texts" (its own approval, `NN-3`). Check:
   `select public.zella_setting('sms_live', 'false'::jsonb);`
2. Nothing in flight: n8n shows no running "Zella Voice - Staff Texts" execution, and this query returns no rows. A row
   is a team text handed to n8n for an emergency and not yet reported back: wait for its execution to end, or find its
   execution in n8n and record what happened; never apply while a row remains.

   ```sql
   select m.id, m.created_at, s.business_id
     from public.sms_messages m
     join public.staff_notifications s
       on s.business_id = m.business_id and s.id::text = split_part(m.metadata ->> 'dedupe_key', ':', 2)
    where m.metadata ->> 'staff_alert' = 'true' and m.direction = 'outbound' and m.status = 'queued'
      and s.kind = 'emergency_call';
   ```
3. Apply the file. Then, before saying emergencies are never texted: the query above still returns no rows, and this
   one returns 0. Only then turn Staff Texts back on, if step 1 turned it off.

   ```sql
   select count(*) from public.staff_notifications
    where kind = 'emergency_call' and sms_status in ('pending', 'sending');
   ```

## Billing chain: email fixes, card payment at sign-up, packs last 90 days (owner decisions, 4 Dec 2026)

Every file below is built, not applied. Each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`, `DEC-1`). Where two files change the same function, the later one builds on the earlier one's version
(md5 checked), keeps every change of it and adds its own, and refuses any other version with `VERSION_MISMATCH` and an
"apply ... first" message, so the order is enforced. Each rollback restores the earlier file's version exactly.

0. The prerequisites of step 1, in this order: `zella_admin_plans_page`, `zella_pricing_v11`,
   `zella_admin_access_safety`, `zella_live_switches`, `zella_platform_approvers`, the locations files
   (`zella_locations` to `zella_location_emails`, as in `tests/locations/lib.sh`), `zella_location_number_billing`,
   then, **before** `zella_email_intents_one_queue`, deploy the billing worker and `platform-emails` with the shared
   email worker (`web/supabase/functions/_shared/billingEmails.ts`), then apply `zella_email_intents_one_queue`. That file
   moves every `location_email_intents` row into the one queue and drops that table; an older billing worker would also
   claim the location intents (`docs/SCHEMA_STATUS.md`: "deploy the shared worker first").
1. `sql/zella_billing_email_fixes.sql` (billing email wording, card facts, dates on the business's clock).
2. `sql/zella_stripe_embedded_checkout.sql` (owner-pay needs it).
3. `sql/zella_stripe_owner_pay.sql` (card payment at sign-up). It changes `zella_billing_email_invoice_trg` as step 1
   makes it (`99a227f5…` to `9ed45258…`) and `zella_stripe_on_customer_subscription_updated` as
   `zella_location_number_billing` makes it (`2fb9b506…` to `9042c946…`). On production's versions it refuses with
   `VERSION_MISMATCH: apply sql/zella_billing_email_fixes.sql first` or `... apply sql/zella_location_number_billing.sql first`.
3a. `sql/zella_extra_line_money_rules.sql` (paid extras, R1 to R7). It replaces `zella_stripe_on_customer_subscription_updated`
   from step 3's version (`9042c946…` to `e6430626…`), keeping owner-pay's Auto pay facts and check, with
   `collection_method` kept once and validated (R4). Before step 3 it refuses with
   `VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first`. Apply it before paid extras are switched on.
4. `sql/zella_rollover_minutes_cap.sql` (independent of steps 1 to 3a; any time before step 5).
5. `sql/zella_pack_90_days.sql` (packs last 90 days). It changes `zella_stripe_on_payment_intent_succeeded` as step 3
   makes it (`aa9d3e91…` to `ae205132…`). Before step 3 it refuses with
   `VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first`; before step 4 with `... (apply sql/zella_rollover_minutes_cap.sql first)`.
6. `sql/zella_onboarding_pack_90_days.sql` (pull request #230: add-on packs bought at sign-up last 90 days), after 3 and 5.
7. `sql/zella_billing_email_autopay.sql` (owner decision D-136, G-05: the billing emails get `autoPayOn` from Stripe's
   `collection_method`). Needs step 1 (it replaces email fixes' `zella_billing_email_common`, `6ce59445…` to
   `f90bf266…`) and step 3: owner-pay's `zella_stripe_on_customer_subscription_updated` (`9042c946…`), or step 3a's on
   it (`e6430626…`), is the handler that records `collection_method`. Before step 1 it refuses with
   `VERSION_MISMATCH: ... apply sql/zella_billing_email_fixes.sql first`, before step 3 with
   `VERSION_MISMATCH: ... does not record collection_method yet (apply sql/zella_stripe_owner_pay.sql first)` (CodeAnt on
   #687). A subscription whose applied update recorded no mode (one applied before step 3) gets neutral words in A2,
   A3, B1 and C1 (`autoPayUnknown`), never a card charge. It adds the trigger `zella_billing_mode_new_subscription` on
   `subscriptions` (function md5 `a432439e7988d0081119cc4638d99a0f`): a new Stripe subscription on a row starts with no
   recorded mode. It adds the partial index `billing_events_subscription_reported_idx`, so each email's "reported"
   lookup reads only applied subscription updates. Building it holds webhook writes to `billing_events` for the build,
   at most 5 seconds (`statement_timeout`); a longer build fails the file, nothing changes, and the index is then built
   apart with CREATE INDEX CONCURRENTLY, with the owner's approval. It
   takes the schema change lock and then the chain lock (one lock order, PR #742). It creates the trigger with CREATE OR
   REPLACE TRIGGER (never ACCESS EXCLUSIVE, so the call gate's reads of `subscriptions` never wait behind it); the
   rollback's DROP TRIGGER does take ACCESS EXCLUSIVE. Both wait at most 2 seconds for their locks (`lock_timeout`, as
   the other call-path files): on `lock timeout` nothing changed; run it again when no webhook is mid-update. Its rollback goes first in the chain's rollback (email fixes' rollback refuses while it is applied).

`sql/zella_email_must.sql` (after step 1) already builds on step 1's `zella_billing_usage_email_trg`. Then the
`billing-api` edge function and the web app, as in `docs/PAYMENTS_ARCHITECTURE.md` (apply order, review 5).
`sql/zella_business_addons.sql` comes after step 5 (`docs/admin/ADDONS_BACKEND.md`).

**One lock for the chain.** Every apply and rollback of steps 1 to 6 (3a included) first takes
`pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`. Two that overlap (for example step 5's apply and
step 3's rollback) run one after the other, and the second one's version check sees what the first committed: it
either builds on it or refuses, never half of each. Proof: `tests/billing_migration_order/run.sh`, both orders. Step 6
takes it too (`tests/onboarding_pack_90_days/run.sh`).

**Open, not part of this chain:**
- `sql/zella_money_dates.sql` comes last. It replaces `zella_billing_email_invoice_trg`, `_pack_trg`,
  `_subscription_trg`, `_sweep` and `zella_stripe_on_payment_intent_succeeded` from production's versions, so it
  refuses after steps 1, 3 and 5, and it must be rebuilt on top of their versions before it can be applied. It is
  also waits on its own prerequisites: `zella_contact_window.sql` (needed through `zella_business_clock.sql` and
  `zella_ai_dates.sql`) and `zella_live_switches.sql` (step 0) both replace `zella_prepare_sms` and
  `zella_claim_callbacks`; that order is decided and built in pull request #237 (live switches first, contact window on
  top). money_dates itself is left for later. It is also applied after `sql/zella_payment_stop_calls.sql` (R12c,
  engineering order of 5 Dec 2026): when it is rebuilt, its `zella_call_gate` guard must accept R12c's version
  (`91549aa5a536820f8bc3cd4e1090551a`) and its new gate must keep the payment stop.

Rollback, newest first: `sql/rollback/zella_billing_email_autopay_rollback.sql` (if step 7 was applied), `sql/rollback/zella_onboarding_pack_90_days_rollback.sql` (if step 6 was applied),
`zella_pack_90_days_rollback.sql`, `zella_rollover_minutes_cap_rollback.sql`, `zella_extra_line_money_rules_rollback.sql`
(restores step 3's version of customer.subscription.updated exactly), `zella_stripe_owner_pay_rollback.sql`,
`zella_stripe_embedded_checkout_rollback.sql`, then, if `sql/zella_email_must.sql` was applied (it changes step 1's
`zella_billing_usage_email_trg`), `zella_email_must_rollback.sql` once no Must or usage email (an `M` or `U` code) is in
`billing_email_intents` (with one queued it refuses, `ROLLBACK_BLOCKED`: roll forward instead, and step 1 stays), then
`zella_billing_email_fixes_rollback.sql` (it refuses while email_must is applied, `ROLLBACK_DRIFT`), then step 0's in reverse.
In step 0's reverse, **before** `zella_email_intents_one_queue_rollback.sql`, redeploy the billing worker and
`platform-emails` from the revision deployed before step 0: that rollback moves the location intents back into
`location_email_intents`, which only the earlier workers claim (the new ones claim the one queue through
`zella_billing_email_claim` only). Then run that rollback and the rest of step 0's
(those keep their request tables with every row: `live_switch_*`, `platform_access_requests`, `platform_partner`).
A rollback out of order refuses (`ROLLBACK_DRIFT`), and re-running an earlier file over a later one refuses
(`VERSION_MISMATCH`); both change nothing. No balance, pack, email or customer row is touched (`DB-4`).

**Rolling back owner-pay while paid extras have history.** Once step 3a has been used (a line with an attempt key or a
`VOID_FAILED` reason), its rollback refuses (`ROLLBACK_HAS_DATA`) and keeps that history. Owner-pay's rollback then still
works: it takes only owner-pay's two changes out of `zella_stripe_on_customer_subscription_updated`, leaving step 3a's
own version on `zella_location_number_billing`'s (`3e960066…`, R4 kept), and points step 3a's saved starting version at
`zella_location_number_billing`'s, so step 3a's rollback restores exactly once a person has decided about the history.
No row is touched. Without such history, owner-pay's rollback refuses until step 3a is rolled back (`ROLLBACK_DRIFT`).
The way back (owner ruling, 4 Dec 2026): applying owner-pay again accepts step 3a's retained handler (`3e960066…`), puts
both changes back (`e6430626…`, md5 checked) and restores both saved versions, which is exactly the state before the
selective rollback, history kept. A retry of step 3a's rollback after it has restored location_number_billing's
handler changes nothing. Proof: `tests/billing_migration_order/run.sh`.

## Auto reload cap from the plan (owner decision PL4, 5 Dec 2026, D-106)

`sql/zella_auto_reload_cap_max.sql` is built, not applied. It depends only on production (md5 checked), works before
or after `sql/zella_pricing_v11.sql`, and takes the billing chain's lock, then the schema change lock. Until the price
list is applied, production's plans are `base` or `pro`, and those keep today's highest ($100,000), so the file
changes nothing for saves on its own. It rewrites no saved limit (`DB-5`). Each step needs the owner's approval
(`NN-4`):

1. Read only, before applying: how many saved limits would be above the new maximum. Before the price list is applied
   this is 0 by construction (no plan can be Core, Nova or Apex). Once it is applied, this returns one count and
   nothing else. It reads the plan and price list version as the file does: the plan the current billing period
   started with (else the latest saved), and that plan's own price list version when it records one, else the current:
   ```sql
   with plan_now as (
     select a.monthly_cap_cents,
            case when bnd is not null then public.zella_billing_plan_at(a.business_id, (bnd ->> 'from')::timestamptz)
                 else public.zella_billing_plan_current(a.business_id) end as p
       from public.auto_reload_settings a, lateral public.zella_billing_period_bounds(a.business_id, now()) bnd)
   select count(*) from plan_now n
     join public.pricing_plan_limits l
       on l.catalog_version = coalesce(to_jsonb(n.p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current))
      and l.plan_code = 'plan_' || (n.p).tier and l.limit_key = 'default_spend_cap_cents' and not l.unlimited
    where (n.p).tier in ('core', 'nova', 'apex') and n.monthly_cap_cents > l.value;
   ```
   After step 2 the same count is
   `select count(*) from public.auto_reload_settings a where a.monthly_cap_cents > (public.zella_auto_reload_cap_max_for(a.business_id) ->> 'max_cents')::bigint;`
2. Apply `sql/zella_auto_reload_cap_max.sql`. Verify: the file's VERIFY line.
3. Deploy the web app: Settings > Billing > Auto reload says the plan's highest and checks it before saving.
4. Rollback if needed: `sql/rollback/zella_auto_reload_cap_max_rollback.sql` (refuses on drift, and while a Zella
   Voice owner's raised limit is saved: clear those first).

**Saved limits above the new maximum (proposal, not built; the owner decides).** They are kept as saved and the
settings screen asks the owner to save a lower one; a new save must be within the maximum. Reloads don't run while
payments are off, so nothing is charged on them today. Proposed, before payments are switched on: (a) a reload counts
the lower of the saved limit and the maximum (one change in `zella_billing_maybe_reload` and `zella_call_gate`, in
the billing chain), and (b) each affected owner is told once in the app, with the new highest. Or (c) a Zella Voice
owner raises the maximum for a business that needs its saved limit (`zella_admin_set_auto_reload_cap_max`, audited).

## Plans and offers (branch `claude/plans-offers-backend`, 2 Dec 2026)

Every file below is built, not applied. Each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`, `DEC-1`). Each file refuses to run on the wrong state (`VERSION_MISMATCH`), so the order is enforced.

1. `sql/zella_admin_plans_page.sql` (the page reads).
2. `sql/zella_pricing_v11.sql` (price list v11, setup discount P3).
3. `sql/zella_offers_owner_only.sql` (offers owner only, one discount a year).
4. `sql/zella_offer_payment_confirm.sql` (claims confirmed only by the plan invoice that carried them). It depends only on
   production, so it can go first; it fixes a live defect.
5. `sql/zella_plan_discount_rule.sql` (O1, O2, R1 approvers, effective price; needs 2 and 3).
6. `sql/zella_plan_catalog_lock.sql` (O3, O4, Custom price requests; needs 5).
7. `sql/zella_plans_offers_reads.sql` (every business's discount and price; needs 6).
8. `sql/zella_discount_controls.sql` (claims kept while payments are off, codes, report, preview, support view; needs 7).
9. `sql/zella_pricing_versions.sql` (O5 price list versions; needs 8).
9a. `sql/zella_plan_step_guard.sql` (the plan step; owner approval of the design and owner decisions of 4 Dec 2026;
    needs 9). It supersedes `sql/zella_stripe_plan_guard.sql`, which is never applied: that file and step 6 refuse each
    other in either order (`VERSION_MISMATCH`). It adds the Stripe refusal (`STRIPE_PLAN_MANAGED`) to the save and to
    Custom approval, the plan step's read (`stripe_managed`, `read_only_reason`, `options`, `custom_request`, version
    ids), trials by an approver only (`TRIAL_OWNER_ONLY`), every plan-fee discount approved (threshold 0), costs and
    profit for the Zella Voice owner and the partner only (D-72; the owner only until `sql/zella_platform_approvers.sql`
    is applied), and Custom below the minimum only with a written reason (`CUSTOM_REASON_REQUIRED`). If
    `sql/zella_stripe_plan_guard.sql` was ever applied, run its rollback before step 6. It and its rollback run only at
    read committed (`ISOLATION_REQUIRED`) and take the billing chain lock
    (`pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`) first, so an apply and a rollback that overlap
    run one after the other.
    Before applying (read only): run `tests/plan_step_guard/pre_apply_check.sql`. It lists each waiting Custom request
    that lacks what 9a requires (the business's size and "Why Custom"), with what it lacks, and changes nothing. After
    9a such a request can't be approved as it is. For each one, the owner decides before 9a: approve or decline it now,
    or decline it with a note asking for the request to be sent again with the size and the reason. Apply 9a only when
    the check returns no rows. A missing below-minimum reason alone is not listed: from 9a the approver can write it
    while approving. The check is a snapshot: from the check until 9a commits, no new Custom request is sent (tell the
    billing admins; a request sent in between needs the same decision), and the check is run again right before 9a.
    Known issue (owner decision D-121, 5 Dec 2026): a Stripe Checkout that billing-api refused before reaching Stripe
    (a consent mismatch, an interrupted request) stays "preparing" and holds the plan (`CHECKOUT_IN_PROGRESS`) until the
    owner starts a checkout again. The fix is its own billing PR ("Checkout that never reached Stripe no longer locks
    the plan"): billing-api marks such a checkout failed, and old "preparing" rows that never reached Stripe are cleared.
10. Deploy `owner-provision-business` (the new actions answer `{ "available": false }` or `NOT_INSTALLED` until their
    file is applied, so it may also go before step 1).
11. Deploy the web app (the plan step reads step 9a's answer; without it the step is read only).

Before step 6, check that the web app's plan step sends only `core`, `nova`, `apex` or `custom` (step 6 retires `base`
and `pro` for new plan versions) and reads `result: "pending_approval"` for Custom.

Right after step 5 (it installs `approver_grant`), and before anyone enters a setup discount (from step 9a every
discount above 0% waits for an approver; before it, above 10%) or claims an
offer that needs approval, the owner grants `approvals.decide` to at least one other admin, or every request the owner
makes waits: nobody approves their own request (R1).

Rollback: the web app first, then newest first (9a, 9, 8, ...), each file's `sql/rollback/` script. Each refuses rather than lose a record (approval requests,
approver grants, Custom requests, catalog versions, price notices, a code turned off).

## Industry record field privacy (CodeRabbit Deep Scan, high; branch `claude/industry-field-privacy`, replaces #225 and #250)

Three parts, each with its own approval (`NN-4`), in this order:

1. Read only, before applying: which private fields each industry preset has now. It changes nothing:
   `select p.key, t ->> 'key' as type, f ->> 'key' as field from public.industry_crm_presets p, jsonb_array_elements(p.config -> 'types') t, jsonb_array_elements(t -> 'fields') f where f -> 'sensitive' = 'true'::jsonb order by 1, 2, 3;`
   Compare it with `sql/zella_presets_v2.sql`. A field missing from the list lost its flag in an editor save before
   this fix; putting it back is a separate data change for the owner to approve (the businesses' own fields kept
   theirs).
2. Apply `sql/zella_preset_field_privacy.sql`. Verify: `select tgname from pg_trigger where tgname = 'zella_preset_field_privacy';`
   and `select md5(pg_get_functiondef('public.zella_industry_preset_copy(text,text[],jsonb,timestamptz)'::regprocedure));`
   returns `c2a71db3c18dc61e3499a3a5b8500b49` (the server-only first copy of the general set).
3. Deploy `owner-provision-business`, then the web app. Before step 3, a save from the current editor that would drop a
   flag is refused with a general error and nothing is saved. The new `owner-provision-business` makes an industry's
   first copy through `zella_industry_preset_copy`, so it must come after step 2: before it, a first copy fails with a
   general error and nothing is saved.

Rollback: the web app and `owner-provision-business` may stay; `sql/rollback/zella_preset_field_privacy_rollback.sql`
drops the trigger and `zella_industry_preset_copy` (refuses if either function or the trigger changed since). Roll
`owner-provision-business` back first if industries still need their first copy of the general set.


## Callbacks: at most 2 attempts (owner decision PL2, 5 Dec 2026, D-103)

`sql/zella_call_attempts_cap.sql` is built, not applied. It depends only on production (md5 checked). Each step needs
the owner's approval (`NN-4`).

**Data change approved (owner, 5 Dec 2026, `DB-5`):** on apply, saved callback settings, open callbacks and industry
defaults above 2 are set to 2, with the old values backed up for an exact rollback and one audit row per business.
The same approval also covers turning automatic AI calls off (`auto_call`) on open callbacks that have already used
all their attempts (the fourth count in step 2; owner decision D-195, 5 Dec 2026), backed up and audited the same way.
This approves that data change as part of applying the file. Applying the file itself still needs its own approval
(step 3).

1. Deploy `owner-provision-business` and the web app from this pull request: they offer 1 or 2 tries for missed-call
   and new-lead callbacks. An older app that still sends 3 keeps working after step 3 (3 is saved as 2).
2. Read only, before applying. Four counts, nothing else:
   ```sql
   select count(*) as call_automations_above_2 from public.automations
    where trigger_type in ('missed_call_follow_up', 'new_lead_callback') and jsonb_typeof(trigger_config -> 'max_attempts') = 'number'
      and (trigger_config ->> 'max_attempts')::numeric > 2;
   select count(*) as open_callbacks_above_2 from public.callbacks
    where max_attempts > 2 and status not in ('completed', 'cancelled', 'contacted', 'needs_review');
   select count(*) as waiting_for_a_third_try from public.callbacks
    where max_attempts > 2 and attempts >= 2 and auto_call
      and status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
   select count(*) as at_limit_with_ai_on from public.callbacks
    where auto_call and attempts >= max_attempts and max_attempts <= 2
      and status not in ('completed', 'cancelled', 'contacted', 'needs_review', 'in_progress');
   ```
   The first two are set to 2 by step 3, each recorded for the rollback, with one audit row per business. The fourth
   (callbacks already at their limit with the AI still on, for example one staff reopened) get `auto_call` off in
   step 3, recorded the same way: staff call them, never a third AI call. The third
   must be zero: those callbacks were already promised a third try, and the claim doesn't read `max_attempts`, so the
   file refuses while any exist (`WAITING_FOR_A_THIRD_TRY`, nothing changes). AI callback calls aren't switched on
   today, so it is expected to be zero; otherwise staff close those first.
3. Apply `sql/zella_call_attempts_cap.sql`. Verify: the file's VERIFY lines, and the first, second and fourth counts above read 0.
4. Rollback if needed: `sql/rollback/zella_call_attempts_cap_rollback.sql` (refuses on drift, `ROLLBACK_DRIFT`; puts
   back every lowered value that still reads 2, and `auto_call` on a callback it turned off that is still open and
   off; the audit rows stay).

Step 3 also sets the industries' starting choice for these two automations to at most 2
(`industry_configurations.automation_defaults`, seeded with 3 for some industries by `sql/zella_industry_data.sql`, and
`industry_automation_defaults`), kept in `zella_call_attempts_cap_industry_backup` for the rollback: setup then offers
what the app offers (`BIZ-10`; `web/tests/industryDefaultsSeed.test.mjs` checks the two agree). Read only count:
`select count(*) from public.industry_configurations c, unnest(array['missed_call_follow_up', 'new_lead_callback']) t
where (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::numeric > 2;` (12 in a copy built from the
repository).

## Calendar link guard (owner decision, 4 Dec 2026; pull request #236)

`sql/zella_calendar_link_guard.sql` stops signed in members from setting an appointment's calendar event id or
changing its id or business, from the moment it is applied. It doesn't look at event ids already stored. Each step
needs the owner's approval (`NN-4`):

1. Read only, before applying: run `tests/calendar_link_guard/pre_apply_check.sql` on production. It returns three
   counts and nothing else: appointments with an event id, those whose event id no finished calendar sync recorded,
   and how many businesses they belong to. Zero means every stored link came from calendar sync. Above zero, a person
   looks at those appointments (with the business, through the audited admin tools) before calendar sync is switched
   on for them; the count alone is not proof of misuse. Nothing is changed by the check.
2. Apply `sql/zella_calendar_link_guard.sql`. Verify: `select tgname from pg_trigger where tgname = 'zella_appointment_link_guard';`
3. Rollback if needed: `sql/rollback/zella_calendar_link_guard_rollback.sql` (refuses if the trigger or its function
   changed since).

## Onboarding add-on packs last 90 days (owner decision P9, owner-approved fix 4 Dec 2026)

`sql/zella_onboarding_pack_90_days.sql` is built, not applied. It needs the owner's approval on its own, with a backup
before and proof after (`NN-4`, `DEC-1`). It changes one expression of `zella_billing_checkout_addons_grant`, so a pack
ticked at the onboarding Pay step ends 90 days after purchase instead of with the first period.

1. The owner-pay chain: `sql/zella_billing_email_fixes.sql` on its prerequisites, `sql/zella_stripe_embedded_checkout.sql`,
   then `sql/zella_stripe_owner_pay.sql` (it creates the grant this file changes; owner decisions, 4 Dec 2026, full
   billing chain in pull request #233).
2. `sql/zella_rollover_minutes_cap.sql`, then `sql/zella_pack_90_days.sql` (it carries a pack into each month opened
   before its 90-day end and never uses it after).
3. `sql/zella_onboarding_pack_90_days.sql`. It refuses (`VERSION_MISMATCH`) until steps 1 and 2 are applied, so a 90-day
   end is never recorded for a pack that would not be carried into the next month.

**Builds on pull request #233 (merged 4 Dec 2026).** #233 makes the billing chain apply in the owner's order (email_fixes,
owner-pay, the rollover cap, `zella_pack_90_days.sql` on owner-pay's `zella_stripe_on_payment_intent_succeeded`).
`tests/onboarding_pack_90_days/run.sh` passes on those files and uses the real `zella_pack_90_days.sql` (its stand-in
fallback stays for a state without #233).

Apply and rollback of this file take the billing chain's shared advisory lock (`zella_billing_chain`, the one every file of
the chain takes), so neither sees this file's or another chain file's change half done; while the 90-day grant is active
its saved original must be exact (a second apply rebuilds it, the rollback refuses without it).

Rollback, newest first: `sql/rollback/zella_onboarding_pack_90_days_rollback.sql` before the rollbacks of
`sql/zella_pack_90_days.sql` and `sql/zella_stripe_owner_pay.sql` (the owner-pay rollback refuses while this file is
applied, `ROLLBACK_DRIFT`; the pack-90-days rollback does not check, so keep the order). Packs granted meanwhile keep
their recorded 90-day end. Re-running `sql/zella_stripe_owner_pay.sql` after this file refuses (`VERSION_MISMATCH`), so
it can't silently put the period-end version back.

## Resolution notes left by earlier erasures (branch `claude/erased-notes-cleanup`, 4 Dec 2026)

Built, not applied. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`,
`DEC-1`). Owner approved building it on 4 Dec 2026.

1. `sql/zella_erase_customer_resolution_note.sql` (PR #215, merged; built, not applied): future erasures scrub
   `customer_requests.resolution_note`.
2. `sql/zella_erased_notes_cleanup.sql`: the owner only dry run and clean up for customers erased before step 1. It
   refuses to run until step 1 is applied (`VERSION_MISMATCH`); it works with or without
   `sql/zella_customer_erasure_hold.sql` (PR #223, merged on 4 Dec 2026; built, not applied). Applying it changes no
   data.
3. A separate owner action, not a deploy: signed in as a Zella Voice owner, run
   `zella_admin_erased_notes_dry_run()`, take the backup of the affected column written in the file's header (it holds
   the notes, so it goes only to the owner's encrypted backup store), then run
   `zella_admin_erased_notes_clear('<the confirmation the dry run gave>')`. Clearing **cannot be undone** except from
   that backup.
   - Before clearing, check the backup against the dry run: every row's `confirmation` column equals the dry run's
     confirmation, and the number of rows equals its total. The confirmation is a hash of exactly which requests are
     cleared and the words in each, and can be recomputed from the file alone (the header says how). If they differ,
     run a new dry run and a new backup.
   - The clean up refuses (`CONFIRM_MISMATCH`) if any of those rows or words changed after the dry run, so it never
     clears a note that is not in the backup.

Rollback, newest first:

1. `sql/rollback/zella_erased_notes_cleanup_rollback.sql` (drops the four functions only; cleared notes stay cleared).
2. Only if `sql/zella_customer_erasure_hold.sql` (PR #223, merged on 4 Dec 2026) has been applied to production:
   `sql/rollback/zella_customer_erasure_hold_rollback.sql` first. #215's rollback accepts only #215's version of
   `zella_erase_customer` and stops with `ROLLBACK_DRIFT` (changing nothing) while #223 is on top of it. If #223's file
   is not applied, skip this step.
3. `sql/rollback/zella_erase_customer_resolution_note_rollback.sql` (#215), if needed.

## Customer erasure completes (qualification answers; branch `claude/fix-erase-customer-qualification`, 5 Dec 2026)

Built, not applied. On production `zella_erase_customer` sets `customers.qualification` (NOT NULL) to null, so every
customer erasure, and every erasure request, fails with a not-null violation and changes nothing (PRV-5).
`sql/zella_erase_customer_qualification.sql` sets the column's default `'{}'` instead. The owner approves applying it
(`NN-4`), with a backup of the function's definition before and its md5 after (the header names it).

1. Before applying, two read only checks on production, each needing the owner's approval. **Waiting for the owner;
   not done yet (5 Dec 2026).**
   - The nullability of `customers.qualification`: `select is_nullable from information_schema.columns where
     table_schema = 'public' and table_name = 'customers' and column_name = 'qualification'` (`NO` expected).
   - Erasure requests that failed and still wait: `select count(*), min(created_at) from public.data_rights_requests
     where kind = 'erase' and status = 'open'`. A failed erasure rolls back, so it stays `open`; the owner retries
     them once the file is applied.
2. If `sql/zella_erase_customer_resolution_note.sql` (#215), `sql/zella_erased_notes_cleanup.sql` (#231) or
   `sql/zella_customer_erasure_hold.sql` (#223) ship in the same deploy, apply them first, in the order of the section
   above. Their guards accept only the versions without this fix and refuse (`VERSION_MISMATCH`, nothing changes) after it.
3. `sql/zella_erase_customer_qualification.sql`, at read committed. It accepts production's version and each of
   those versions.
4. `sql/zella_erase_customer_lost_reason.sql` (owner decision D-135), right after step 3, at read committed: erasure
   also clears `customers.lost_reason`, and `zella_set_lead_stage` refuses an erased customer (`CUSTOMER_ERASED`). It
   accepts only step 3's versions and refuses (`VERSION_MISMATCH`) before it.
5. `sql/zella_erase_customer_everything.sql` (owner decision D-139), right after step 4, at read committed: erasure
   clears everything about the customer in 47 tables (`zella_erase_customer_records`). Keeps the consent and opt-out
   records (`contact_consents`, opt-ins included), the request record and money amounts. It accepts only step 4's
   versions, or those versions after #728 (`sql/zella_merge_keeps_opt_out.sql`), and refuses (`VERSION_MISMATCH`)
   before it. With #728: apply #728 first (it accepts step 4's versions today); the two files' edits of
   `zella_erase_customer` and `zella_receive_inbound_email` commute, and #728's merge lock stays before this file's
   customer row lock. If #728 is applied after this file instead, #728 must also accept these versions (old -> what
   #728's own edits make of them): `zella_erase_customer` `739c8cb28ece4783e2048bf53dc67b2b` ->
   `9dac5579d80c192714ec0284a8985207`, `68810614a965fd3270d863e66170431f` -> `40f24df75c483ade4edc19b9d1e17b71`,
   `93b5948fd34fcdf9bb288c5038f629a3` -> `dbbba4c11318d0391333a0b27d52ba75`, `972a3f6cad165091985dcca399d6e217` ->
   `12710692940f06df240ac99b6936c802`; `zella_receive_inbound_email` `d973c3497143a789fb12f26b3c9de270` ->
   `e57768c05626257a21cc961a2cf7db2b`, `d9ab498e48124d06b0f899c1959e1459` -> `a9e56fe215d8ddda76723dc4382a93c6`
   (and step 6's versions, listed there).
   It also changes `zella_fulfil_data_rights_request` so a fulfilled erasure keeps no note (production's version
   `ba75daee` only). In `docs/admin/deploy-order.txt` it is the last line, after `zella_payment_stop_writes`, whose
   trigger lets an erasure through while a business is stopped for payment (it allows writes made inside
   `zella_erase_customer`).
   Late details are refused (D-232): the mark is the erasure's own `customer_erased` audit record (server-only); a new
   message or Meta reply on their conversation, or a row on one of 22 tables that links them, is refused
   (`CUSTOMER_ERASED`); a Meta reply claimed for sending is cancelled; an inbound email replying to their thread starts a
   new conversation. The customer row is locked before the erasure's first write. Its triggers wait at most 2 seconds
   for their tables (`lock_timeout`): on a timeout nothing changed, run it again. Verify:
   `select md5(pg_get_functiondef('public.zella_meta_record_send(uuid,boolean,text,text,boolean,boolean)'::regprocedure));`
   is `80c578ebe51f115fe37042140eaf88fc`.
5a. Then, with the owner's approval, deploy the Meta Sender workflow (`n8n/workflows/zella-meta-sender.json`): its
   "Get token" step calls `zella_meta_send_token` with the reply's id, so an erased customer's reply gets no token and
   is never sent. Until it is deployed, a reply claimed just before an erasure can still be sent (its report then
   cancels it).

Not erased by step 5 (follow-ups for the owner):

- Stored files: the customer's record files are marked removed, and the existing clean up (`zella_record_file_cleanup`, the record-files bucket) deletes the objects when it runs. Copies of the customer inside earlier business exports (`business_export_rows` and the `business-exports` bucket) are not touched.
- Provider copies: Vapi call recordings and transcripts are queued in `provider_deletions` (sent only while `vapi_deletion_live` is on). Not covered: Telnyx (text messages, call records), the email provider (sent emails and their events), Meta (Messenger, Instagram and WhatsApp threads), Google and Microsoft calendar events (the title change is queued for calendar sync; nothing else there is cleared), n8n run data, and database backups (they expire on rotation, PRV-5).
- Not cleared in this change: `calls.metadata`. The billing and usage triggers on `calls` read it (`zella_billing_call_trg`, `zella_calls_usage_trg`, `zella_call_integrity_trg`), so clearing it could charge a call again or mark it missed. It needs a list of keys that are safe to remove.
- Not linked to the customer row by a key, so not cleared: `audit_logs.old_data` and `new_data`, `notifications` and `staff_notifications` text, `automation_events`, `meta_events` and `workflow_executions` payloads, `usage_processing_issues.detail`, and `reviews` (public reviews).
- Other customers' rows that point to this customer: `customer_relationships.related_customer_id`, `customer_consents.given_by_customer_id`, `record_approvals.approver_customer_id`, and appointments of another customer on this customer's record. They are left as they are.
- Kept on purpose, owner to confirm: `contact_consents` untouched, opt-in records as well as opt-outs, with their number, email and `evidence` (NN-8; whether the opt-in records need keeping after an erasure is for counsel), and `spam_list_entries` (a blocked number stays blocked).
- Left open (D-232): a Meta token handed out just before an erasure began can still be used for that one send moments after it commits (the send is outside the database).
- Left open (lock order, third review): `zella_receive_inbound_email` can deadlock with an erasure when an email replies to an old thread of a customer who is being erased: it takes the thread's conversation (share) and then, linking the sender it matched, needs the customer, while the erasure holds the customer and waits for that conversation. PostgreSQL ends one of the two and nothing half done is kept (the provider retries the webhook). The fix later: `zella_receive_inbound_email` takes the matched customer's key share first (`zella_customer_erased`), before any conversation, as the voice-path writers now do (#690).
- Question for counsel: whether a law needs the requester's name and contact kept on `data_rights_requests`. They are cleared now (D-139).

Rollback: first put the Meta Sender workflow back (its "Get token" step on `zella_meta_token`), then
`sql/rollback/zella_erase_customer_everything_rollback.sql` (it restores step 4's version and production's
`zella_fulfil_data_rights_request` and `zella_meta_record_send` and the `zella_receive_inbound_email` it found, and
drops `zella_erase_customer_records` and the D-232 guards). It refuses (`ROLLBACK_BLOCKED`, naming the count, nothing
changed) while any erased customer exists (a `customer_erased` audit record): only step 5's guards keep their late
details out, so roll forward instead. It locks `customers` in exclusive mode for its short transaction (at most 2
seconds' wait): foreign key checks of writers that link a customer wait meanwhile, so run it at a quiet time.
The count includes customers erased before step 5 (production's erasure writes the same record), so the rollback may be
unavailable from the day step 5 is applied. Before deploying, check it read-only:
`select count(distinct entity_id) from public.audit_logs where entity_type = 'customer' and action = 'customer_erased';`
More than 0 means the rollbacks of steps 5, 6 and 9 are refused from the start: deploy only if rolling forward is
acceptable. Then `sql/rollback/zella_erase_customer_lost_reason_rollback.sql` (it restores step 3's
version and production's `zella_set_lead_stage`), then
`sql/rollback/zella_erase_customer_qualification_rollback.sql`, before any rollback of #223, #215 or
`sql/zella_privacy_retention.sql`. It restores the function exactly, so erasures fail again; customers erased in
between stay erased.

## One tool policy and emergencies always on (owner decisions, 4 Dec 2026; pull request #235)

**Rebuilt on top of #678 and #725 (D-256, D-258): merged, not applied** (#733, merged 8 Dec 2026). Its earlier guards
(`zella_ai_voice` `923639e6`, `zella_create_callback` `f9221c13` or `d64861c5`) no longer match production after #678
and #725; the rebuild accepts production's `cf2dacc9` and `da0bf254` (step 2). **It cannot be deployed until the AI
evaluation set exists (`AI-15`, `AI-16`); none exists yet.**

The migration and the web app change together what the receptionist does and what the CRM promises, so the order keeps
the screens honest (UX-1, NN-11). Each step needs the owner's approval (`NN-4`), and the evaluation set runs before
step 2 (AI-15).

1. Deploy the web app (it can go first). Until the migration is applied, `zella_emergencies_always_on` doesn't exist:
   the receptionist settings keep showing the "Treat emergencies as urgent" switch and save it as today, and the
   settings summary says On or Off from it. Nothing about emergencies changes.
2. Apply `sql/zella_tool_policy_shared.sql`. From then on emergencies are always recorded and alerted; the screens ask
   the server, show "always urgent", and the editor stops writing `emergency_enabled` (a stored value is kept as it is).
   Screens already open update after a reload, or when their window comes back into view (they ask again at most every
   30 seconds; a window that comes back sooner asks once when the 30 seconds end); the editor also asks right before every save and writes the setting only if the server still uses it,
   so a screen opened before the migration never saves the old switch afterwards. An emergency never overrides a
   switched off "pass calls to a person" (owner decision D-81, 4 Dec 2026): it is recorded and alerted, and nobody is
   connected, also at the provider's destination check. With passing calls on and the business closed, an emergency
   still tries the on call person (owner decision D-83); if nobody answers, the email, the pop-up and the callback
   remain. If `sql/zella_transfer_numbers_us.sql` or `sql/zella_contact_window.sql` is to be applied too, apply it
   first: each refuses after this file.
   A draft saved in the minutes around this step can still carry an edited emergency flag; it is dormant while
   emergencies are always on, so check a draft staged then before publishing it ahead of a rollback.
   Production has #678 and #725 (D-256), so this file is rebuilt on top of them (owner decision D-258, 7 Dec 2026):
   exact pairs, `zella_ai_voice` `cf2dacc9` becomes `45d405b3` and `zella_create_callback` `da0bf254` becomes
   `9285ad0b` (`3a3e563f`, contact window's with #725, becomes `8786da22`), exactly the md5s #725 lists for this file
   under it, each checked after the edit. #678's and #725's rollbacks refuse while it sits on top; its own rollback
   puts back the version it found (archive md5 checked against its pair); a re-run over its own versions refuses
   (`VERSION_MISMATCH`) when an archived original is missing, changed or not the exact pair of the version found. It runs only at read committed, under the
   schema change lock. Contact window can go after this file only with #731 merged: #731's rebuilt
   `sql/zella_contact_window.sql` accepts `9285ad0b` and gives `8786da22`, the same text as this file on contact window's;
   main's contact window before #731 refuses `9285ad0b` (`VERSION_MISMATCH`). So merge #731 before applying contact
   window after this file; with contact window applied first (the order above), either merge order works. Tests: `tests/tool_policy_shared/after_caller_match.sh`. The AI evaluation set this step needs (AI-15, AI-16) does not
   exist yet in the repository (only knowledge test questions, `sql/zella_ai_eval_admin.sql`): this step waits for it.
   Verify: `select public.zella_emergencies_always_on();` returns true, and
   `select public.zella_tool_refusal(id, 'report_emergency') from public.businesses limit 5;` returns only nulls.
3. Rollback, if needed: `sql/rollback/zella_tool_policy_shared_rollback.sql`. While an emergency call is still in
   progress for a business whose old emergency setting is off, it stops with ROLLBACK_BLOCKED and changes nothing (the
   old destination check would honor that call's emergency marker); run it again once those calls have ended. It drops `zella_emergencies_always_on`,
   so the screens show the switch again and the business's stored setting decides again, matching what the server then
   does (open screens after a reload or when their window comes back into view). The web app can stay; no data needs
   changing either way.

## Emergency alert email (owner decisions, 4 Dec 2026; branch `claude/emergency-alert-email`)

**Rebuilt with #235 on top of #678 and #725 (D-256, D-258): merged, not applied** (#734, merged 8 Dec 2026). It needs
#235 (#733) applied first, so **it cannot be deployed until the AI evaluation set exists (`AI-15`, `AI-16`); none exists
yet.**

Needs #235 first: `sql/zella_tool_policy_shared.sql` must be applied (the file refuses otherwise), and #235 must be
merged before this pull request. Its own approval (`NN-4`). Production has #678 and #725 (D-256), so this file is
rebuilt on top of them (owner decision D-258, 7 Dec 2026): `zella_ai_voice` `45d405b3` (#235's with #678 and #725)
becomes `84dc18a8`, exactly the md5 #725 lists for this file under it, checked after the edit; its rollback puts back
the archived version it was made from, and #678's, #725's and #235's rollbacks refuse while it sits on top. Tests:
`tests/emergency_alert_email/after_caller_match.sh`.

1. Deploy the `platform-emails` edge function with the new N2 email (it still writes every other notification as N1).
   Until step 2 the claim names no N2, so emergencies keep going out as N1 and nothing changes. The worker writes N1
   whenever the claim doesn't name N2 with its time, so after a rollback of step 2 emergencies are still emailed, and
   a copy an earlier worker already queued as N1 is never sent again as N2.
2. Apply `sql/zella_emergency_alert_email.sql`. If `sql/zella_business_clock.sql` is to be applied too, apply it first:
   it refuses after this file. From then on each emergency is emailed to the owners and admins (always; no preference
   stops it), as a dry run while `email_live` is off. Verify: `select public.zella_emergency_email_facts(id, null, now(),
   null, null) from public.businesses limit 1;` returns a time with the zone named (the function takes the business,
   call, time, notification and person; `tests/emergency_alert_email/run.sh` runs this query as written).
3. Deploy the web app (the call view's "Emergency email" section and the link that opens a call). Before step 2 the
   section shows nothing.
4. Rollback, if needed: `sql/rollback/zella_emergency_alert_email_rollback.sql`, before #235's rollback. The web app
   and the edge function can stay.

## One callback per refused or failed transfer (owner decision D-95, 5 Dec 2026)

Applies after the section above (pull request #235), and after `sql/zella_callback_customer.sql` (#725, applied on
production 7 Dec 2026): it builds on #235's `zella_create_callback` with #725's callback key and refuses any other
version (`VERSION_MISMATCH`). Its line in `deploy-order.txt` is after both. **`sql/zella_contact_window.sql` (as rebuilt
in #731) must be applied before this file:** contact window accepts production's `zella_create_callback` and #235's on
it, but not this file's `b4101afb`, so once this file is on, contact window would refuse. In the order, production's
`da0bf254` becomes `3a3e563f` (contact window), then `8786da22` (#235), then `2390e0c9` (this file). Each step needs the
owner's approval (`NN-4`).

1. Apply `sql/zella_one_callback_per_transfer.sql` after `sql/zella_tool_policy_shared.sql` (at read committed; it
   takes the schema change lock). From then on a refused or failed transfer leaves one open callback per call, urgent.
   When the provider reports the failure after an emergency, the emergency's words move to that urgent callback.
   Existing open pairs of callbacks stay as they are (no data is changed).
   Verify: `select md5(pg_get_functiondef('public.zella_create_callback(uuid,text,text,text,text,timestamp with time
   zone,uuid,uuid,uuid,text,text)'::regprocedure));` returns `b4101afb7bd7287d40e8f73e877719b4` (from #235's
   `9285ad0b`), or `2390e0c9ea43b34471c738d53e7aa705` (from `8786da22`, when `sql/zella_contact_window.sql` came first).
2. Rollback, if needed: `sql/rollback/zella_one_callback_per_transfer_rollback.sql`, **before** #235's and #725's
   rollbacks (both refuse with `ROLLBACK_DRIFT` while this file is applied). It runs the archived text only when it is
   exactly the paired original (`ROLLBACK_ARCHIVE_MISSING` when there is none). Callbacks merged meanwhile stay as
   they are.
3. Then `sql/zella_emergency_callback_late_failure.sql` (owner decision D-108; at read committed, schema change lock).
   It builds on step 1's `zella_create_callback` and production's `zella_calls_to_callbacks` and refuses any other
   version (`VERSION_MISMATCH`). From then on an emergency call's one callback keeps its "EMERGENCY - " words and
   urgency when the transfer failure is reported late, and a failed transfer no longer cancels a callback. An
   emergency that gives another number keeps its own callback to that number in either order, and the shared writer
   refuses a call of another business (`TENANT_MISMATCH`). When a callback lands on another live callback with the
   same business, number, reason and customer, the words it brings in its note are added to that callback's note once;
   past 1,000 characters the note loses its oldest words (marked "… "), never the newest.
   Verify: `zella_calls_to_callbacks()` md5 `0c55bd05c3063df786fc7606814b6faa`, `zella_create_callback` md5
   `0c1142fb262d5883b2b7545d9766ec3f` (from step 1's `b4101afb`), or `5f43e8e3122f1e88f58bd4f3d1d92bd4` (from
   `2390e0c9`, contact window's).
   Rollback: `sql/rollback/zella_emergency_callback_late_failure_rollback.sql`, **before** step 2 (step 2 refuses with
   `ROLLBACK_DRIFT` while this file is applied); it runs the archived texts only when they are exactly the paired
   originals (`ROLLBACK_ARCHIVE_MISSING` when one is missing). No callback row changes either way.

## Invitation resend authorization (pull request #239)

`sql/zella_invitation_resend_authorization.sql` is built, not applied. Each step needs the owner's approval on its own,
with a backup before and proof after (`NN-4`, `DEC-1`).

1. `sql/zella_date_cosmetics.sql` first (built, not applied; with the files it needs). It replaces
   `zella_resend_invitation` and accepts only production's current version of it, so applied after this fix it
   refuses (`VERSION_MISMATCH`, nothing changes) and the date cosmetics could not go out without rebuilding its guard.
2. `sql/zella_invitation_resend_authorization.sql`. It accepts production's version or the date cosmetics version, so it
   also applies if step 1 is postponed; then step 1's guard must be rebuilt to keep this check before step 1 is applied.

Both files and both rollbacks run only at read committed (`ISOLATION_REQUIRED` otherwise) and take the project's
schema change lock (`hashtextextended('zella_schema_change', 0)`) before their version checks, so two run at the same
time queue and the second sees the first's result. If this file's archive row is left while the function was
replaced, the file and its rollback refuse and give the recovery: one transaction that takes that lock and removes the
row only while the function is still an earlier version (run late, after someone repaired it, it removes nothing).

Rollback: either file on its own. `sql/rollback/zella_invitation_resend_authorization_rollback.sql` puts back the
version it replaced. `sql/rollback/zella_date_cosmetics_rollback.sql` with the check on top restores its own changes
and keeps the check (production's version plus it), so rolling back the date fixes never removes this security fix.
The date cosmetics rollback decides that from this file's archive row (under the lock), never from a session setting,
and refuses if that row is left over a function without the check.

`sql/zella_invitation_limits.sql` also replaces `zella_resend_invitation`. It is applied, so it is not changed
(DB-7) and does not take the lock: never run it, or anything else that replaces that function without the lock, in the
same window as these files. One person runs these changes, one at a time, from backup to verify. Its rollback,
`sql/rollback/zella_invitation_limits_rollback.sql`, takes the lock (never applied, so it could change), so run with
these files it waits and then refuses (`ROLLBACK_DRIFT`) rather than remove the check.

## Billing audit rows (pull request #257, replacing #211)

`sql/zella_plan_audit_member_reads.sql` is built, not applied, and the `owner-provision-business` change is not
deployed. Owner decisions of 4 Dec 2026: on the admin pages only a Zella Voice owner (the owner or the
partner, D-80) sees plan save rows (D-72);
inside a business, staff and viewers see no billing row. Each step needs the owner's approval on its own, with a backup
before and proof after (`NN-4`, `DEC-1`). The two steps don't depend on each other.

1. Apply `sql/zella_plan_audit_member_reads.sql` (two row security policies, and the team screen's security log
   `zella_security_log` leaves out plan save rows too; no data change). Verify:
   `select polname, pg_get_expr(polqual, polrelid), polpermissive from pg_policy where polrelid = 'public.audit_logs'::regclass and polname like 'zella_audit_%';`
   returns `zella_audit_hide_plan_saves` with `(action <> 'billing.plan_saved'::text)` and `zella_audit_billing_roles`
   with the `starts_with` and `zella_has_role` expression, both `f`; and
   `select md5(pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure));`
   returns `ac7e2be9c71daec569586269d39a92d3`. The file and its rollback wait at most 2 seconds for the ACCESS EXCLUSIVE
   lock on `audit_logs` (`lock_timeout`): a lock held elsewhere stops them with nothing changed; run them again.
2. Deploy `owner-provision-business`. Verify with a harmless read: signed in as an admin who isn't a Zella Voice
   owner, Audit logs filtered to the action `billing.plan_saved` shows no rows; as a Zella Voice owner it shows them.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_plan_audit_member_reads_rollback.sql ...` (reopens the
   exposure and puts production's security log back exactly), and redeploy the previous `owner-provision-business`. It
   refuses, changing nothing, with `ROLLBACK_DRIFT` if either policy or the security log changed since or the security
   log is gone, if the archived text isn't production's (stored md5 and text md5 both `7a694e75`; checked whenever the row is there,
   even when the security log is already production's), or if an archive row
   under this file's name belongs to another function (that row is kept); and with `ROLLBACK_ARCHIVE_MISSING` if the
   security log is this file's version but its archive row is gone. It deletes only its own archive row. The file
   itself refuses an archive row under its name for another function.

Its place in `docs/admin/deploy-order.txt`: at the end (it needs only production).

## Offer code attempts (CodeRabbit finding, PR #219; 4 Dec 2026)

`sql/zella_offer_code_attempts.sql` adds one server-only helper and changes `zella_offer_check_code` and
`zella_offer_claim`. It needs nothing deployed first; the web app needs no change (it already shows the
`too_many_attempts` words). Needs the owner's approval (`NN-4`).

1. Apply it at read committed. It stops with VERSION_MISMATCH unless production still runs the versions it was written
   for (preview `f0d8cf10d922fd242839fecf566b05e4`, claim `a41d5ac3b9f97869574860948e97110d`).
2. Verify: `select md5(pg_get_functiondef('public.zella_offer_check_code(uuid,text)'::regprocedure)),
   md5(pg_get_functiondef('public.zella_offer_claim(uuid,uuid,text,text)'::regprocedure));` returns
   `d3cffabad4780d807fe8d6fbb12702e8` and `194a80a25ba0623e5d2b768bb66044f0`.
3. Rollback if needed: `sql/rollback/zella_offer_code_attempts_rollback.sql` through `sql/rollback/run.sh`.

## Release rehearsal (QA-5; 5 Dec 2026)

The order of every pending file is now also kept machine readable in `docs/admin/deploy-order.txt`, one file per line
in apply order. The sections above stay the explanation in words; the two change together, in the same pull request
as the migration they are about. The sections above give the order only for the files they cover, in prose, so they
can't be parsed reliably; the text file is the one the rehearsal reads.

- **Pending** means a file of `sql/` that is neither in `sql/MANIFEST` (applied after the baseline) nor in
  `docs/admin/before-baseline.txt` (the files from before the 4 Nov 2026 baseline: every file of the repository's
  first import that `sql/MANIFEST` doesn't list; none is "built, not applied" in `docs/SCHEMA_STATUS.md`). On 5 Dec 2026:
  114 pending files, 133 applied, 124 before the baseline. Merging main then added 3 pending files to the order, so 117:
  `zella_tool_policy_shared` (#235) and `zella_emergency_alert_email` (#248) right after `zella_business_clock` (each
  needs the files before it: `zella_transfer_numbers_us`, `zella_contact_window` and `zella_business_clock`), and
  `zella_invitation_resend_authorization` (#239) right after `zella_date_cosmetics`. Merging main bcc1d044 added 5 more,
  so 122 pending (133 applied, 124 before the baseline, 379 files in all), each after its prerequisites and before
  `zella_money_dates`, which stays last: `zella_erased_notes_cleanup` (#231, after
  `zella_erase_customer_resolution_note`), `zella_onboarding_pack_90_days` (#230, after `zella_stripe_owner_pay` and
  `zella_pack_90_days`), `zella_staff_sms_dry_run` (#246, after `zella_event_dispatch`), `zella_partner_equal_owner`
  and `zella_partner_equal_owner_pending` (#247, after `zella_admin_access_safety`, `zella_live_switches` and
  `zella_platform_approvers`; the second after every file whose owner checks it changes). Merging main 9156f3f7 added
  `zella_inbound_email_sender` (#256; it needs only production's receiver), before `zella_money_dates`: 123 pending
  (133 applied, 124 before the baseline, 380 files). Merging main 812766f6 added `zella_plan_step_guard` (#227, step
  9a of Plans and offers, right after `zella_pricing_versions`) and `zella_legal_hold_deletions` (#232; it needs only
  production's retention and legal hold functions), before `zella_money_dates`: 125 pending (133 applied, 124 before
  the baseline, 382 files). Merging main 59e971bb (6 Dec 2026) added 13: `zella_shared_number_stop` right before `zella_texting_inbound`
  (that file calls it); `zella_caller_lead_match_guard` and `zella_callback_call_tenant_fk` right after
  `zella_tool_policy_shared` (both accept its version); `zella_check_renewals_stripe` after `zella_business_clock`'s
  group; `zella_business_number_moves` after `zella_email_number_moves` and `zella_invite_email_gate` after
  `zella_invitation_resend_authorization` (each file says apply those first); and `zella_admin_member_role`,
  `zella_tenant_mismatch_log`, `zella_record_suggestion_tenant`, `zella_voice_model_list`, `zella_call_attempts_cap`,
  `zella_envelope_reminders` and `zella_dispatch_destination` before `zella_money_dates` (each depends only on
  production or on files before it): 138 pending. Merging main again on 6 Dec 2026 added 12, each before
  `zella_money_dates` after its prerequisites (`docs/admin/deploy-order.txt` says why for each): the two erasure fixes,
  `zella_envelope_followup_texts`, `zella_reminder_retry_wait`, `zella_payment_stop` and `zella_payment_stop_writes`,
  `zella_auto_reload_cap_max`, `zella_calls_at_same_time`, `zella_owner_invitation_acceptance`,
  `zella_preset_field_privacy` and `zella_brand_name_full`; and `zella_rollback_approvals` right before
  `zella_platform_approvers`, since it guards that file's rollback and `zella_admin_mfa_enrollment`'s (its DEPLOY line).
  Those two rollbacks need a Zella Voice owner's approval: the rehearsal's fake owner admin gives it, in the run's own
  copy, just before each runs (printed as SEED). 150 pending.
- `tests/release_rehearsal/run.sh` first checks that the order lists every pending file exactly once, and no applied,
  unknown or before-baseline file, each with its rollback. Then, on its own isolated databases (QA-1; dropped on exit),
  it builds production (baseline plus `sql/MANIFEST`, fingerprint checked), applies each file in order in its own
  read committed transaction and runs it a second time (DB-2). `psql -f` wraps nothing, so each file must be one
  transaction itself (its first statement `begin`, its last `commit`, one of each), or it is refused unapplied; a failed
  apply that still left something behind (a commit the check can't see) is reported with what it left, and nothing more
  is applied, even with `--keep-going`. It runs the security suite (on copies named with a short prefix of its own, so every test's database name passes the isolation guard; a suite refused part way is a failure, never a partial result), rolls everything back newest
  first and checks the schema after each rollback against the snapshot taken before that file's apply (functions with
  their md5, tables, columns, constraints, indexes, policies, triggers, grants, scheduled jobs; a file's declared keeps
  hide only its own rollback's items), and applies everything
  again. It names the file, the step and the error. `--keep-going` applies every file to list all failures.
- A line may say `skip: <reason>` (a file that needs data or an external precondition, or one `docs/SCHEMA_STATUS.md`
  marks "never apply"; the reason is printed. Three do: `zella_stripe_plan_guard`, superseded by
  `zella_plan_step_guard`; `zella_callback_customer_backfill`, skipped at the 7 Dec 2026 deploy under D-257 and never to
  be applied (the record stays, #725's step 4); and `zella_voice_model_list`, which needs the owner's platform setting
  `voice_llm_vapi_models`) or
  `keeps: <tables>; <reason>` (what its rollback keeps on purpose, DB-4; only what the rollback leaves of those objects
  is left out of the exact comparison, never a change to them, and they are printed: what the file's apply created is
  expected as that apply left it, and a kept table or column that existed before the apply is expected exactly as it
  was before it with only the declared renames applied, nothing taken from after the apply, so a rollback can't leave it
  with row security off, a grant, a new policy or index (one naming the renamed column included) or a lost one; QA-5,
  SEC-8). Every exit of the rehearsal prints exactly one `RESULT:` line (NN-11). Eleven rollbacks keep a table or
  a column with its rows; each says so in its header.
- What it compares (CodeAnt review of #284): the schema item by item (functions with their md5, owner and grants;
  tables, views, sequences and schemas with their owner; partition keys and strategies; every type's owner and grants,
  enums included; comments, rules, event triggers, publications, extended statistics, extensions, collations and other
  objects with their owners; column storage and statistics; clustering; database and Supabase role settings, attributes
  and memberships; internal (foreign key) triggers and their enabled state; aggregates; grants on built-in objects
  that differ from pg_init_privs; large objects; foreign table, server and wrapper options; the full list is in
  `tests/release_rehearsal/schema.sql`'s header; sequence values are compared by `run.sh`'s `rows()`, so a rollback that leaves a sequence's last value or is_called changed is reported at the second apply) and, for each file's second run and each rollback's second
  run, every table's number of rows (DB-2: a second run adds or removes no row). The copy holds
  no customer rows, so whether a rollback keeps customer data (DB-4) is tested by each file's own suite, not here. A
  security suite that exits without running any test (with an error, or with exit 0 and no PASS line) is a failure of its own, and so is a test whose database copy
  failed (it ran nowhere, so it is never read as failing on production). The suite copies only under the run's own
  prefix (`ZSEC_FROM` without `ZSEC_PREFIX` is refused).
- The texting files follow the order above: registration, sender, range guard, inbound (the sender after contact
  window).
- Where two pending files change the same production function and neither accepts the other's version, one of them
  must be rebuilt on the other. Until then the order puts first the file more others build on: `zella_usage_month` before
  `zella_plan_limits_closed` (`zella_entitlement_allows`), `zella_plan_catalog_lock` before `zella_stripe_plan_guard`
  (`zella_admin_plan_save`), `zella_closures_local_day` before `zella_business_clock` (`zella_brain_context`).
  `zella_texting_sender` (`zella_prepare_sms`) is built on `zella_live_switches` then `zella_contact_window` (#237) and
  comes right after contact window. Which one is rebuilt is the owner's decision.

**Result on origin/main (812766f6, 5 Dec 2026, `--keep-going`): FAILED** (432 checks passed, 21 failed). 107 of 125
files apply, run twice, roll back exactly (with the 11 declared keeps), and apply again to the same state; the schema
after every rollback equals the start. 18 files fail at their apply (8 causes; the other 9 fail because a file they
build on failed), and 3 security tests that pass on production fail after the pending files. Before the rollbacks the
rehearsal adds one fake owner admin to its own copy (`rehearsal-owner@example.com`, role `zella_owner`, an invited
account that has never signed in; printed as SEED every run), because the copy has no data and
`zella_partner_equal_owner`'s rollback refuses on purpose without an active owner admin (`ROLLBACK_NO_OWNER_ROLE`).
`zella_texting_sender` and `zella_texting_range_guard` come right after `zella_contact_window` (messaging safety order,
#237) and apply. Nothing was fixed here; each needs its own pull request:

| File | Step | Cause |
|---|---|---|
| `zella_business_email_send` | apply | `VERSION_MISMATCH` on `zella_prepare_email`: it accepts production's 18 Nov version (169dc4af…) or caller verification's (d0d67a38…), but production has 4e6e89a8… since `zella_message_gate_no_plan` (in `sql/MANIFEST`). Must be rebuilt on production's version |
| `zella_email_action_buttons` | apply | builds on `zella_business_email_send`'s versions of `zella_prepare_email` (follows from the row above) |
| `zella_plan_limits_closed` | apply | `VERSION_MISMATCH` on `zella_entitlement_allows`: it and `zella_usage_month` both change production's version and neither accepts the other's |
| `zella_extra_number_capacity` | apply | needs `zella_plan_limits_closed` |
| `zella_stripe_plan_guard` | apply | `VERSION_MISMATCH` on `zella_admin_plan_save`: it and `zella_plan_catalog_lock` both change production's version and neither accepts the other's |
| `zella_business_clock` | apply | `VERSION_MISMATCH` on `zella_brain_context`: it and `zella_closures_local_day` (earlier in the order) both change production's version (7a874aec…); `zella_closures_local_day` makes dc1b2a02…, which `zella_business_clock` doesn't accept (it takes 7a874aec… or bbbffb62…) |
| `zella_ai_dates`, `zella_calendar_all_day`, `zella_overnight_hours`, `zella_owner_dates`, `zella_date_cosmetics`, `zella_american_dates`, `zella_money_dates` | apply | each needs `zella_business_clock` directly or through `zella_ai_dates` (`zella_money_dates` also needs rebuilding, section "Billing chain") |
| `zella_email_emergency_ack` | apply | `VERSION_MISMATCH` on `zella_emergency_ack_check`: written for the `claude/aiphone-backend` draft (45126269…); main's `zella_emergency_ack.sql` makes b09662f7… (the PR #277 pattern) |
| `zella_email_industry_updates`, `zella_email_safety_lines` | apply | need `sql/zella_admin_industries.sql` (branch `claude/industries-backend`), which is not on main |
| `zella_email_read_only` | apply | needs `sql/zella_billing_read_only.sql` (branch `claude/business-manage-backend`), which is not on main |
| `zella_email_texting_registration` | apply | needs the `claude/fix-texting-sender` version of `zella_admin_set_texting_registration`, not main's |
| `zella_industry_launch_gate` | security suite | `capabilities`, `presets_v2` and `store_orders` (`tests/security`) pass on production and fail with `INDUSTRY_NOT_LAUNCHED` after it (checked with this file alone): their fixtures create businesses in industries that are not launched. The tests or the fixtures need updating; which is the owner's decision |

The security suite (`tests/security/run.sh`) is written for `sql/baseline` plus its own `MIGRATIONS` list, not for
production as `sql/MANIFEST` rebuilds it, and 10 of its tests already fail on production's own state with no pending
file applied: `appointment_records`, `call_privacy`, `callback_scheduling`, `caller_and_courtesy`, `invitations`,
`lifecycle`, `mfa`, `platform_alerts`, `platform_roles`, `record_files`. The rehearsal lists them every run and fails only
on a test that passes on production and fails after the pending files. `callback_scheduling` passes after them.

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
3. `sql/zella_payment_stop_calls.sql` (R12c), after step 1 (in `docs/admin/deploy-order.txt` right after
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
4. The later parts (R12d, R12e) come after step 3, each with its own approval.
5. Turning `payment_stop_live` on is a separate approval by both owners (one asks, the other approves), only after every
   part is applied and its dry run records have been checked.

Rollback, newest part first; `sql/rollback/zella_payment_stop_rollback.sql` last (it refuses with `ROLLBACK_IN_USE` while a
later part still asks the check). Every part's rollback refuses while the switch is on (`ROLLBACK_SWITCH_ON`) or a
request to turn it on waits (`ROLLBACK_REQUEST_WAITING`), under the switch's own lock: an owner turns the switch off
first. R12a's keeps `payment_stop_events` when it has rows.

## Undoing a security rule needs an owner's approval (owner decision D-119, 5 Dec 2026)

`sql/zella_rollback_approvals.sql` is built, not applied. Each step needs the owner's approval (`NN-4`).

1. Apply `sql/zella_rollback_approvals.sql` (read committed; it takes the schema change lock), before
   `sql/zella_admin_mfa_enrollment.sql` and `sql/zella_platform_approvers.sql`. Deploy `owner-provision-business` with
   its `rollback_approve` action (it answers "This isn't installed on the database yet" until then).
2. To run a guarded rollback (`sql/rollback/zella_admin_mfa_enrollment_rollback.sql` and
   `sql/rollback/zella_platform_approvers_rollback.sql`): a Zella Voice owner (the owner or the partner) first approves
   that rollback through owner-provision-business's `rollback_approve` action (a fresh code and a reason; there is no
   screen for it yet). The approval lasts 24 hours (checked at the moment the rollback uses it, so one that expires
   while the rollback waits for its locks doesn't count) and is used once. Then the rollback runs as usual; without an approval it refuses with ROLLBACK_NOT_APPROVED and changes
   nothing. With nothing left to undo it needs no approval. Verify: `select migration, approved_by, used_at, used_by from
   public.rollback_approvals order by approved_at desc limit 1;`, and the audit rows `platform.rollback_approved` and
   `platform.rollback_run`.
3. Rollback of this file: `sql/rollback/zella_rollback_approvals_rollback.sql`. It refuses while a guarded file, or any part
   of one, is still installed (roll those back first, each with an owner's approval).

## Phone routing identity (CodeRabbit finding, PR #243; 4 Dec 2026)

Each step needs the owner's approval (`NN-4`).

1. Apply `sql/zella_phone_routing_identity.sql` at read committed. Verify:
   `select tgname from pg_trigger where tgname = 'zella_phone_routing_identity_guard';` returns one row.
2. Deploy `owner-provision-business` (its `number_assign` refuses the same edits first, in plain words). Before this
   step the deployed function still works; an edit the database refuses comes back as an error without the plain words.
3. Rollback if needed: deploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_phone_routing_identity_rollback.sql` through `sql/rollback/run.sh`. Roll back
   `sql/zella_released_number_moves.sql` (#266) first: this rollback refuses (`ROLLBACK_DRIFT`) while any of its triggers
   or functions is installed.

## Released numbers (owner decision D-89, 4 Dec 2026)

`sql/zella_released_number_moves.sql` needs `sql/zella_phone_routing_identity.sql` applied first (it stops with
VERSION_MISMATCH otherwise). Apply it at read committed, then deploy `owner-provision-business` (it answers the
refusal with a plain 409). Each step needs the owner's approval (`NN-4`).

- Verify: `select tgname from pg_trigger where tgname like 'zella_released_number_%';` returns three rows (the
  release record, the TRUNCATE record and the assignment guard).
- A released number then goes to a different business only through a number move: assign it back to the business it
  left, then prepare the move. If that business is at its plan's number limit, assigning it back is refused: pause
  another of its numbers or raise its plan first (D-127). `sql/zella_number_moves.sql` (built, not applied) must be applied for that path; until
  it is, a released number can only go back to the business it left.
- The voice provider phone ID of a released number is recorded too and is refused for any other business, on a new
  number or as the first voice link of an existing one: calls are routed by that ID alone. That refusal has its own code,
  `PHONE_ID_RELEASED_ELSEWHERE`, and its own words on the admin page ("This voice line ID belongs to a number another
  business released..."), since the number on that row may never have been released.
- Known behavior, by design: a number removed together with its whole business is not recorded, so it is free at once,
  and whoever is given it next receives the removed business's callers. The owner decides whether that should change.
- Numbers released before the apply are not recorded (the release audit rows don't reliably say which business a
  number left), so the database can't stop one of them going straight to another business. The owner decides how
  those are handled.
- Rollback: deploy the previous `owner-provision-business`, then run
  `sql/rollback/zella_released_number_moves_rollback.sql` through `sql/rollback/run.sh`, before rolling back the
  routing identity file (whose rollback refuses while this file's triggers or functions remain). It refuses
  (`ROLLBACK_DRIFT`) while `sql/zella_admin_number_assign.sql` (#607) has a trigger or function installed, so roll that
  back first. It removes the triggers
  and functions only: `released_phone_numbers` and `released_phone_ids` stay with every record (DB-4, declared
  `keeps:` in `docs/admin/deploy-order.txt`), still server only, and are used again if the file is applied again.

## Owner invitation acceptance (CodeRabbit finding, PR #218; 4 Dec 2026)

`sql/zella_owner_invitation_acceptance.sql` replaces one function, `zella_accept_my_invitations()`. It needs nothing
else deployed first and nothing waits for it. Needs the owner's approval (`NN-4`).

1. Apply it at read committed. It stops with VERSION_MISMATCH unless production still runs the
   `zella_invitation_hardening.sql` version (md5 `d7649fe0f057b69d8643c4f84ff8dbef`).
2. Verify: `select md5(pg_get_functiondef('public.zella_accept_my_invitations()'::regprocedure));` returns
   `c1b954726db8f5d894b93a8901b59f0c`.
3. Rollback if needed: `sql/rollback/zella_owner_invitation_acceptance_rollback.sql` through `sql/rollback/run.sh`.

Before applying, the owner may want this read-only count on production: invited owner seats with no open owner
invitation that would activate it (bound to that person, sent to their current address and not expired). Each one stays
invited after the apply, and an admin resends the invitation to let that person in.

```sql
select count(*) from public.business_members m
 where m.role = 'owner' and m.status = 'invited'
   and not exists (select 1 from public.business_invitations i where i.business_id = m.business_id
                    and i.auth_user_id = m.user_id and i.role = 'owner' and i.status in ('pending', 'sent')
                    and lower(i.email) = (select lower(u.email) from auth.users u where u.id = m.user_id)
                    and (i.expires_at is null or i.expires_at > now()));
```

## Assigning a number is a database rule (#169 rebuild R4)

1. `sql/zella_admin_number_assign.sql`, after `sql/zella_number_moves.sql`, and after `sql/zella_phone_routing_identity.sql`
   (#263) and `sql/zella_released_number_moves.sql` (#266) once those are approved (owner decision, 6 Dec 2026, one
   implementation per concern, `ARC-7`). This file refuses a direct write that changes a number's business: only
   `zella_number_move_complete` passes its guard (the move's row locked by the same transaction, the number moved
   paused), so a direct update by the server key or by the database owner is refused, also after the move's hold. It
   can't stop the database owner locking the move's row first or switching the trigger off. #263 also refuses a
   business change made by the server key or a signed-in session outside a database function, and keeps a number and its saved voice id from changing in place, which
   this file's edit now follows too (`PHONE_ROUTING_ID_IMMUTABLE`); #266 records every release, so a number deleted and
   inserted again for another business is refused. The file also checks that `sql/zella_number_orders.sql`'s
   `zella_number_assign_guard` (applied) is enabled and its version, as the assign relies on it for `NUMBER_RELEASE_OPEN`,
   and that the plan limit trigger `zella_phone_capacity_trg` is enabled and production's version,
   `sql/zella_plan_limits_closed.sql`'s or #288's (`VERSION_MISMATCH` otherwise): this file's capacity lock only makes
   two changes to one business wait for each other, the limit is that trigger's. The function is now
   `zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)` (the request's IP address and user agent
   last, both optional, kept in the audit row) and refuses a reason under 3 characters (`REASON_REQUIRED`). Approval
   needed (`NN-4`).
   It also adds a trigger on `number_orders` (`zella_number_release_order_lock`): an open release order takes the
   number's lock and looks again, so a release request made while an assign of that number is open waits and is
   refused (`RELEASE_IN_USE`; CodeAnt Major on #607); the rollback drops it with the rest.
2. Deploy `owner-provision-business` (`settings.ts` `number_assign` calls the function and passes the request's IP
   address and user agent). Deployed before step 1, Assign a
   number answers that it needs the database update and changes nothing (it never falls back to a direct write).

3. `sql/zella_number_move_closed_destination.sql` (D-272), right after step 1: `zella_number_move_complete` cancels a
   move whose receiving business was canceled or paused after approval, leaves the number where it is, audits both
   businesses and raises an admin alert (`number_move_destination_closed`). It replaces only that function, and only
   `sql/zella_number_moves.sql`'s version (`4ab99e2a`) or its own (`50ef298c`), `VERSION_MISMATCH` otherwise. Deploy
   the web app with it or after it (the Numbers view says "Not moved..." for that answer; before it, an old page would
   say "Moved" for a move the database canceled). Approval needed (`NN-4`). Verify: `tests/number_move_closed_destination/run.sh`.

Web: the Numbers view's completion message (step 3). Rollback: the previous edge function first, then
`sql/rollback/zella_number_move_closed_destination_rollback.sql` (puts `4ab99e2a` back exactly; before
`sql/rollback/zella_number_moves_rollback.sql`, which refuses this file's version), then `sql/rollback/zella_admin_number_assign_rollback.sql`.
It checks both triggers as made (definition md5 and enabled) besides the functions, and refuses any change
(`ROLLBACK_DRIFT`); roll it back before `sql/rollback/zella_released_number_moves_rollback.sql`, which refuses while this
file's triggers or functions remain.

## Invitation emails switch (#169 rebuild R6; D-113, D-145, D-146)

1. `sql/zella_live_switches.sql` and `sql/zella_platform_approvers.sql` first (Admin safety steps 2 and 2a: the second
   makes turning a switch on take the two Zella Voice owners, D-113; without it the file refuses), then
   `sql/zella_invite_email_gate.sql`. Approval needed
   (`NN-4`). The switch `auth_invite_emails_live` is added off; the senders still in production keep emailing until
   step 2. The file also changes `zella_resend_invitation` in place (D-187: while off, Send again is refused with
   `INVITE_EMAILS_OFF` and changes nothing). It accepts production's version and the versions `zella_date_cosmetics.sql`
   and `zella_invitation_resend_authorization.sql` make (alone or both), so apply those two first when they are approved;
   applied after this file they refuse (VERSION_MISMATCH, nothing changes) until their guards are rebuilt. From this step
   `zella_resend_invitation` changes nothing (D-199): Send again's checks, limits and re-dating move to the new server
   only `zella_staff_invite_resend`, which the new `staff-invite` calls. So deploy `staff-invite` (step 2) and the web
   build (step 3) right after: until then the old Team page's Send again re-dates nothing.
   `zella_staff_invite_resend` counts the day limit on the business's own day once `zella_date_cosmetics.sql` gives
   `zella_rate_limit_day` (as that file's `zella_resend_invitation` does), and on a rolling day until then.
2. Deploy `staff-invite` and `owner-provision-business` together. From then on no business invitation is emailed while
   the switch is off: Finish setup still switches the business on, the invitation is saved, not emailed, and a dry run
   is recorded (D-145). Deployed before step 1, every business invitation answers that the switch couldn't be checked
   and sends nothing. Zella Voice admin invitations are not affected (D-146).
3. The web build (the "Saved, not emailed" words on the Team page, Create business, the business page and Settings,
   Business onboarding).
4. The switch stays off until launch (D-145): production may be sending owner invitations today, and from step 2 they
   are saved, not emailed. At launch the owner turns it on once (two owners, Live switches), its own approval.

Verify: `select value from platform_settings where key = 'auth_invite_emails_live';` (false). Rollback: the previous
`staff-invite` and `owner-provision-business` first, then `sql/rollback/zella_invite_email_gate_rollback.sql` (refuses
while the switch is on or a request waits; keeps the dry run records; puts `zella_resend_invitation` back exactly as it
archived it, refusing if it was changed since). Roll this file back before rolling back `zella_date_cosmetics.sql` or
`zella_invitation_resend_authorization.sql`.


## Send again and Invite in the same order (owner approved 5 Dec 2026)

`sql/zella_resend_lock_order.sql` makes `zella_staff_invite_resend` count the business's invitation limits hour first,
then day, as `zella_invite_staff` does, so an Invite and a Send again at the same moment can't deadlock. Built, not
applied; needs the owner's approval (`NN-4`).

1. After `sql/zella_invite_email_gate.sql` (above). It accepts only main's version of the function (md5 `315b080e…`).
2. Verify: `select md5(pg_get_functiondef('public.zella_staff_invite_resend(uuid,uuid,jsonb)'::regprocedure));` is
   `f75b284281cd3e9b2abaa5cd0bdd2ec5`. Nothing else changes; no edge function or web change goes with it.
3. Rollback: `sql/rollback/zella_resend_lock_order_rollback.sql` (exact), before rolling back
   `sql/zella_invite_email_gate.sql` (whose rollback refuses the changed function otherwise).
## Caller lead match guard (CodeRabbit finding, PR #241; 4 Dec 2026)

`sql/zella_caller_lead_match_guard.sql` changes one block of `zella_ai_tool` (the phone assistant's `update_caller`).
Nothing needs deploying with it. Needs the owner's approval (`NN-4`).

- It applies to production's `zella_ai_tool` or to PR #235's version (`sql/zella_tool_policy_shared.sql`). #235's file
  accepts only production's version, so if both go in, apply #235's file first, then this one. Applied the other way
  round, #235's file stops with VERSION_MISMATCH and nothing changes.
- Verify: `select md5(pg_get_functiondef('public.zella_ai_tool(text,uuid,text,jsonb,text)'::regprocedure));` returns
  `21a2b3204066d002304eb282cdccea10` (on production's version) or `6de80e5f1af8537c9192fdf2290735e2` (on #235's).
- Rollback if needed: `sql/rollback/zella_caller_lead_match_guard_rollback.sql` through `sql/rollback/run.sh`. Roll it back
  before rolling back #235's file.

## Legal hold wins over Vapi deletions (owner decision, 4 Dec 2026; pull request #232)

`sql/zella_legal_hold_deletions.sql` and the `provider-deletions` edge function ship together. Each step needs the
owner's approval (`NN-4`). `vapi_deletion_live` stays as it is throughout.

1. Deploy the `provider-deletions` and `owner-provision-business` edge functions from this pull request.
   - Until step 3 the worker's dispatch call has no function to ask, so it sends nothing (it fails closed); claimed rows
     are picked up again after 10 minutes, and from step 3 on such a claim uses no attempt.
   - Until step 3 the new `provider_deletion_retry` action fails with a server error (its database function doesn't
     exist yet). From step 3 only a Zella Voice owner can use it, with a fresh two step code (D-118).
2. Wait at least 10 minutes after step 1, so no run of the earlier worker (which sends a claimed row without the
   dispatch step) is still going: it never runs with this file (CodeAnt on #232).
3. Apply `sql/zella_legal_hold_deletions.sql` (read committed; it takes the schema change lock and the legal hold lock).
   Rows already in sending are stamped: they may have been sent (the file can't tell an earlier worker's claim from an
   unsent one, so it assumes the worst: a later hold alerts for them and never cancels them silently). A business
   already on hold has its queued and failed deletions cancelled now, its rows in sending marked held, and one urgent
   "may have been sent" alert raised (D-111). A tenth failure the earlier code left as failed becomes a dead letter with
   its alert, so a Zella Voice owner can retry it (D-118). Verify:
   `select md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure));` returns
   `c9e3588829277923f422ac0e2e3bde52`, and `select count(*) from public.provider_deletions d where d.status in
   ('queued', 'failed') and public.zella_retention_on_hold(d.business_id);` returns 0.
4. Rollback, if needed, in this order (review 6201847052):
   1. `sql/rollback/zella_legal_hold_deletions_rollback.sql` first, while the guarded worker from step 1 stays in place.
      It refuses while any deletion is cancelled or a dead letter (a person decides about those first), while a deletion
      a hold left in flight is still sending, and when a function, the trigger or the status check changed since.
   2. Only if it succeeded: put the earlier `provider-deletions` function back. Until then the guarded worker sends
      nothing (no dispatch step any more, it fails closed).
   3. If the SQL rollback refused: keep the guarded worker. The earlier one would send rows the hold sweep cancelled.

## Inbound email sender (pull request replacing #209)

`sql/zella_inbound_email_sender.sql` is built, not applied. It changes only how `zella_receive_inbound_email` reads
the From address. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`,
`DEC-1`):

1. Read only, before applying: `select md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure));`
   must be `1f3faa7e6a9fe868b8fd87c4cf22c880`. Any other value: stop and report (the file refuses anyway).
2. Apply `sql/zella_inbound_email_sender.sql`. Verify: the same query returns `6a50df0218c690b415494d843fbacdcc`.
   No workflow, edge function or web change goes with it. Inbound email is switched off today, so no live email is
   affected until it is switched on.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_inbound_email_sender_rollback.sql ...` (refuses if the
   function changed since; brings back the loose From parse).

## Checkout that never reached Stripe (owner decision D-121, 5 Dec 2026)

1. `sql/zella_checkout_never_sent.sql` (needs only `billing_checkouts` and `billing_outbox`, both applied). It adds two
   server-only functions plus the hold and unhold pair, and the server-only table `billing_checkout_holds`; it changes
   no existing function; it runs only at read committed and takes the billing chain lock
   (`zella_billing_chain`), so it never overlaps a step of the billing chain above. It builds one unique index on
   `billing_checkouts (business_id, id)` for the holds' composite key; that blocks checkout writes while it builds (the
   table is small), so apply it outside a burst of checkouts. The index is marked as this file's; when the same index
   is already there (made before), it is used as it is, left unmarked and kept by the rollback.
2. Deploy `billing-api` and the billing worker (`billing-worker`, which runs `_shared/billingWorker.ts`). Either order
   is safe: before step 1 their calls to the new functions fail softly and nothing is released.

Rollback: billing-api and the billing worker first, then `sql/rollback/zella_checkout_never_sent_rollback.sql` (drops
the five functions, the holds table and the index if this file made it; every checkout, command and audit row stays as
it is).

## Phone messages from callers not recognized by caller ID (owner decision D-128, 5 Dec 2026)

**Done, 7 Dec 2026 (owner's approval, card 725-1; order D-256).** Steps 1 and 2 ran: the pre-check matched
production's `923639e6` and `4fb68a46`; after the apply `zella_ai_voice` is `fa8c1422`, `zella_resolve_duplicate`
`da85e9e8` and `zella_message_customer` `a5303149`, grants unchanged. The apply tool decoded the file's two `\u`
escapes, so the first apply (migration log `zella_message_caller_match`, 20261207181242) made `zella_message_customer`
`0fdaba66`; a separately approved exact fix (option A, rehearsed on an isolated copy; migration log
`zella_message_caller_match_exact_fix`, 20261207182148) made it the file's `a5303149`. A rollback attempt in between
timed out and took no effect (checked read only). Step 3's rollback was a working way back again after the fix; not
run. Step 4 is not started. Lesson: scan a file for `\u` escapes before applying it through the tool, and check the md5
of every function a file creates.
**What an operator does now: nothing for steps 1 and 2.** They are kept below as the record of the 7 Dec 2026 apply,
not as instructions: their allowed values are production's before it, and production's `zella_ai_voice` is now
`cf2dacc9` (#725's apply, card 725-2, on top), so step 1's check would fail against production today. Step 3's
rollback accepts only this file's own `zella_ai_voice` (`fa8c1422`, `6a0e0618` or `b91f68de`;
`sql/rollback/zella_message_caller_match_rollback.sql`), so while #725's `sql/zella_callback_customer.sql` sits on top it
refuses (`ROLLBACK_DRIFT`, changing nothing): that file's rollback goes first. Step 4 is still a separate, later step.

`sql/zella_message_caller_match.sql` changes two blocks of `zella_ai_voice` (the message
action's match and its callback), one block of `zella_resolve_duplicate` (the review's tasks close on every path) and
adds the server only function `zella_message_customer`. No edge function, workflow, web or voice
assistant change goes with it: the `take_message` tool keeps its fields. Each step needs the owner's approval on its
own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. **Done 7 Dec 2026 (card 725-1); the record, not to run now.** Read only, before applying: `select md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure));`
   must be `923639e65151324cdeb431e26367fea1` (production), `d1b0fa83bce646e586692ad4d95a442b` (after
   `sql/zella_tool_policy_shared.sql`) or `1e2176ba3a7f0d4f1b6fcadeba49e341` (after `sql/zella_emergency_alert_email.sql`),
   and `select md5(pg_get_functiondef('public.zella_resolve_duplicate(uuid,text)'::regprocedure));` must be
   `4fb68a46448421454f1c1b4482f3b4e1` (production).
   Any other value: stop and report (the file refuses anyway). If those two files are to be applied, apply them first.
2. **Done 7 Dec 2026 (card 725-1, then the exact fix); the record, not to run now.** Apply `sql/zella_message_caller_match.sql`. Verify: the same query returns `fa8c14221eccf54a589ad2b1e43dce8f`,
   `6a0e0618bb735d5b4645b212e7261f1f` or `b91f68de5f1669bb2678902c9db448a3` respectively, and
   `select md5(pg_get_functiondef('public.zella_message_customer(uuid,text,text,text)'::regprocedure));` returns
   `a5303149351791ef979a5895888dbe67`, and `zella_resolve_duplicate`'s returns `da85e9e8c0192121b255377403b98609`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_message_caller_match_rollback.sql ...` (refuses if any
   function changed since; brings back linking by the number alone). Leads and duplicate reviews it created stay for
   staff to resolve.
4. Later, a separate approved step (D-128 6a): `take_message` gets fields for a booking confirmation code, date, time
   and service; a matching confirmation code then counts as a detail. It changes the live assistant's tool, so it needs
   the AI evaluation set first (`AI-15`).

## Reminder email retry wait (D-129)

`sql/zella_reminder_retry_wait.sql` is built, not applied. It goes with two workflow changes, node `After send`
only in each: the Email Sender (`n8n/workflows/zella-email-sender.json`) and the SMS Sender
(`n8n/workflows/zella-sms-sender.json`). Each step needs the owner's approval on its own, with
a backup before and proof after (`NN-4`, `DEC-1`):

1. After `sql/zella_envelope_reminders.sql` (the work envelope for reminders; this file builds on its completion,
   CodeAnt on #672). Read only, before applying:
   `select md5(pg_get_functiondef('public.zella_complete_reminder(uuid,uuid,text,boolean,text)'::regprocedure));` must be
   `2e2ebb809de474f6d3a08eb94311081d`. Any other value: stop and report (the file refuses anyway).
2. Apply `sql/zella_reminder_retry_wait.sql` (read committed; it takes the `zella_schema_change` lock). Verify: the five
   argument envelope completion is `7025088afd7ce58a262d91bd63a69960` and
   `zella_complete_reminder(uuid,uuid,text,boolean,text,integer)` is `25b476c429805101d0a146629cbc4e73`. Nothing calls the
   new version yet, so nothing changes for anyone.
3. Then update the Email Sender workflow's `After send` node from the repository (only that node; credentials,
   webhook ids and published state kept, `AUT-7`). From then on a reminder email's 429 is worded as a rate limit and
   waits 30 minutes.
4. Before the SMS Sender, apply `sql/zella_reminder_unknown.sql` (after `sql/zella_envelope_reminders.sql`; read
   committed, schema change lock). Verify: `select md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure));`
   is `4e79415c5342acb84ab4b112f45b7a6d`, `zella_reminder_reconcile(uuid,boolean,text)`'s is `87d1fed406bbe36449f643aa1652fef5`,
   `zella_admin_messaging_overview(timestamptz,timestamptz)`'s is `b9f11dc598915131f450eaaa2fc7a02a` (from production's
   `c845850aab5be0ca467bfb44a9a1eb76`), `appointment_reminders_status_check` lists `'unknown'`, and
   `select pg_get_indexdef('public.appointment_reminders_one_live_idx'::regclass);` ends with
   `ARRAY['pending'::text, 'sending'::text, 'unknown'::text]))` (an unknown reminder keeps its slot, so no replan adds a
   second reminder beside it). `zella_claim_reminders` (production's `dc0b1d2d...`, `sql/zella_reminder_times.sql`'s
   `cbe05693...` or `sql/zella_contact_window.sql`'s `f43db5ae...`, archived first) gains one check. Apply order: the only
   pending files that replace this claim are `zella_reminder_times` and `zella_contact_window`, both before
   `zella_envelope_reminders` in `docs/admin/deploy-order.txt`, so this file meets one of those three versions; a file
   applied after it that replaces the claim would refuse on its own version check, never silently drop this one. The
   check: a reminder on a channel its automation no longer sends with is skipped
   (`channel_changed`), through the new server-only `zella_reminder_channel_stale(uuid)` (md5
   `8095280e7ac228c5bd82bc62aa09a3c1`). Rebuilding that index blocks reminder writes for the moment it takes (the table is
   small); apply outside the reminder burst.
5. Then, as its own step, the SMS Sender workflow from the repository: its `After send` node, the `Send via Telnyx`
   node's error output (now on), the new node `Provider answered` and the `Finish reminder` node (it now also passes
   the envelope to `zella_hold_reminder`) (credentials, webhook ids and published state kept, `AUT-7`). From then on a
   reminder text's 429 is worded as a rate limit and waits 30 minutes, and a Telnyx request that gets no answer holds
   the reminder as `unknown` in the database: no message update, never retried, never freed by the stuck-work sweep,
   and one urgent `reminder_unknown` alert naming it (ARC-4). Until the booking screen has an approved line for
   `unknown` (D-227), do not deploy this step: the screen would read "Not sent" for a text that may have gone out.
6. Rollback if needed, in reverse: both workflows' changed nodes first (the SMS Sender's error output and its new
   node too), then `sql/rollback/zella_reminder_unknown_rollback.sql` (refuses while a reminder is `unknown`: resolve
   those first), then
   `sql/rollback/run.sh sql/rollback/zella_reminder_retry_wait_rollback.sql ...` (refuses if either function changed
   since; restores the envelope's five argument version exactly and drops the new one).

## Brand name in full in staff notices (BRD-1)

`sql/zella_brand_name_full.sql` is built, not applied. Database only; no workflow, edge function or web change goes
with it. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Order: if `sql/zella_transfer_numbers_us.sql`, `sql/zella_contact_window.sql` or `sql/zella_business_clock.sql` is
   going in soon, apply it first. This file accepts their versions, but their guards accept only production's, so
   after this file they would refuse (VERSION_MISMATCH, nothing changed) until rebuilt on this version.
2. Read only, before applying: the md5 of `pg_get_functiondef` for each of the 16 functions listed in the file must be
   one of the versions it accepts. Any other value: stop and report (the file refuses anyway).
3. Apply `sql/zella_brand_name_full.sql` (read committed; it takes the `zella_schema_change` lock). Verify: each
   function is at the result md5 the file records, and no function's code says "Zella" alone except the two left to
   open PRs #267 and #270.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_brand_name_full_rollback.sql ...` (refuses if a function
   changed since; restores every archived body exactly and removes the archive rows).


## Texting registration: "Send it again" (owner decision D-93, 4 Dec 2026)

`sql/zella_texting_registration_send_again.sql` lets an owner or admin ask Zella Voice to send the business's texting
registration again after the carriers ask for a change (M10 "Fix the registration"). The team resubmits by hand; no
provider is called. Each step needs the owner's approval (`NN-4`):

1. Needs `sql/zella_texting_registration.sql` applied first.
2. Apply `sql/zella_texting_registration_send_again.sql` (read committed; it takes the schema change lock). Verify:
   `select count(*) from public.texting_registrations where fix_requested_at is not null;` is 0.
3. Deploy the web app (the Texting registration card on Messaging setup). It reads only the columns it shows: from step 2
   members can't read the request's note or who asked (owners and admins read them through
   `zella_texting_registration_fix_request`), and the card asks `zella_texting_customer_state` whether the business
   has an active number and texting is switched on, so the web app goes after the file.
4. Rollback if needed: the web app first, then `sql/rollback/zella_texting_registration_send_again_rollback.sql`
   (exact, the table's grants included: the file keeps its raw ACL in `zella_migration_values` and the rollback gives
   every role back what it held, in order; refused once a business has asked: roll forward).
5. Operations: a `texting_registration_send_again` alert means a business asked. Check its details, resubmit by hand in
   the carrier provider's dashboard (a live step the owner approves), then record `submitted` with the audited admin
   function.

It sets a 5 second lock timeout for its table lock (AI-12): if the table is busy it refuses, and is run again.
## Refused cross-business requests are recorded (tenant isolation finding F-13, group REC; 5 Dec 2026)

`sql/zella_tenant_mismatch_log.sql` is built, not applied. It adds new objects only: the append only table
`tenant_mismatches` and the functions `zella_record_tenant_mismatch(jsonb)` (record plus one grouped urgent
`tenant_mismatch` alert), `zella_refuse_tenant_mismatch(jsonb)` (raises `TENANT_MISMATCH: <reason>`, errcode 23514)
`zella_tenant_mismatch_clean(jsonb)` and `zella_tenant_mismatches_fingerprint()` (the one table fingerprint the checks below use). It changes no existing function or table. It comes **before** any file
that calls these functions (the tenant isolation groups G1, G3 and G6 that adopt it). Each step needs the owner's
approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: the check below must answer `t|t|t|t` (the dependencies are there, and nothing of this
   file exists yet or it is this file's version; the file checks the same itself and stops with `VERSION_MISMATCH`).

   <!-- tenant-mismatch-log-check -->
   ```sql
   select to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is not null,
          to_regprocedure('public.zella_mfa_satisfied()') is not null,
          -- the table absent, or exactly this file's (its one fingerprint function; run only when it exists)
          case when to_regclass('public.tenant_mismatches') is null then true
               when to_regprocedure('public.zella_tenant_mismatches_fingerprint()') is null then false
               else (xpath('/row/f/text()', query_to_xml('select public.zella_tenant_mismatches_fingerprint() as f', false, true, '')))[1]::text
                    = 'b597dc272cfffb53384cf2cd4d34ae4b' end,
          -- each of the five functions absent, or this file's definition with this file's grants
          not exists (select 1 from (values
              ('public.zella_tenant_mismatch_clean(jsonb)', '4cc72ceeafd01a7478399f20ae7a7122', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_record_tenant_mismatch(jsonb)', '671cb4f5fd591199e643af3e71a9ff57', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_refuse_tenant_mismatch(jsonb)', '106987c74600ecb691f319af8b36d172', 'anon:false,authenticated:false,public:false,service_role:true'),
              ('public.zella_tenant_mismatches_append_only()', '752943699c4cccad80d6af8dbba03891', 'anon:false,authenticated:false,public:false,service_role:false'),
              ('public.zella_tenant_mismatches_fingerprint()', '974317ff96bac6cfbae331650f3bf821', 'anon:false,authenticated:false,public:false,service_role:false')) v(sig, want, grants)
            where to_regprocedure(sig) is not null and (md5(pg_get_functiondef(to_regprocedure(sig))) <> want
              or (select string_agg(r || ':' || has_function_privilege(r, to_regprocedure(sig), 'execute'), ',' order by r)
                    from unnest(array['anon', 'authenticated', 'public', 'service_role']) r) <> grants));
   ```
2. Apply `sql/zella_tenant_mismatch_log.sql` (read committed; it takes the schema change lock). Nothing else waits:
   the new table is empty and nothing calls the functions yet. Verify:
   `select to_regclass('public.tenant_mismatches'), to_regprocedure('public.zella_record_tenant_mismatch(jsonb)');`
   returns both names.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_tenant_mismatch_log_rollback.sql ...`. It refuses
   while another function still calls the log (`IN_USE`: roll those back first), while the log holds records
   (`ROWS_PRESENT`: export them first; then the owner may discard them with `set zella.discard_tenant_mismatches = 'yes'`
   in the same session), and when anything it added changed since (`ROLLBACK_DRIFT`; for the table: columns, constraints, indexes, policies,
   grants, trigger and row security). It waits at most 5 seconds for the table and otherwise stops (`LOCK_BUSY`). Alerts
   already raised stay.

Tests: `tests/tenant_mismatch_log/run.sh`, `tests/security/tenant_mismatch_test.sql` (in `tests/security/run.sh`).

## Change a member's role from the admin business page (#169 rebuild R7, D-115)

1. `sql/zella_admin_member_role.sql` (no other file needed). Approval needed (`NN-4`).
2. Deploy `owner-provision-business` (`detail.ts` `member_set_role`). Deployed before step 1, Change role answers that it
   needs the database update and changes nothing.
3. The web build (People tab: Change role).

Rollback: the previous web build and edge function, then `sql/rollback/zella_admin_member_role_rollback.sql` (roles
already changed stay as they are).

## Work envelope: reminders (tenant isolation F-06, queue 1)

`sql/zella_envelope_reminders.sql` is built, not applied. The database change and the two workflow imports go
together: after the file, the old SMS Sender and Email Sender can no longer claim or finish a reminder. Each step needs
the owner's approval (`NN-4`, `DEC-1`); none of them turns a live switch on.

1. Switch off (deactivate) the n8n workflows `Zella Voice - SMS Sender` and `Zella Voice - Email Sender`, then wait
   5 minutes (their run time limit is 300 seconds), so no run is in the middle of a reminder.
2. Read only, before applying. Each must hold, otherwise stop and report:
   - `select count(*) from public.appointment_reminders where status = 'sending';` returns 0 (a reminder a run left in
     sending can't be finished after the change; a person checks whether it was sent first);
   - `select md5(pg_get_functiondef('public.zella_complete_reminder(uuid,boolean,text)'::regprocedure)),
     md5(pg_get_functiondef('public.zella_skip_reminder(uuid,text)'::regprocedure));` returns
     `d94c4eaa8b17c5d9320d98a8711efd98` and `1145a569071c989b66c511dbd0593016`.
3. Apply `sql/zella_envelope_reminders.sql` (read committed; it takes the schema change lock). Verify:
   `select to_regprocedure('public.zella_claim_reminders_enveloped(integer,text)') is not null,
   has_function_privilege('service_role', 'public.zella_claim_reminders(integer,text)', 'execute');` returns `t`, `f`.
4. Import the rebuilt `n8n/workflows/zella-sms-sender.json` and `n8n/workflows/zella-email-sender.json`, keeping each
   workflow's credentials and webhook IDs (`AUT-7`), then switch both on again. Verify with one run while `sms_live` and
   `email_live` stay off (dry run): its last node, Check finish, reports `outcome: ok`.
5. Rollback, if needed, in this order:
   1. Switch both workflows off and wait 5 minutes (their run time limit is 300 seconds).
   2. Run `sql/rollback/zella_envelope_reminders_rollback.sql`.
   3. Only if it succeeded: import the previous versions of the two workflows and switch them on.
   4. If it refused with `ROWS_CLAIMED`: the envelope is still installed, so never switch the previous workflows on
      (their claim and finish calls are refused). A reminder still in `sending` after the 5 minutes was left by a run
      that stopped. Stop and report it: a person checks whether it was sent (its message log entry
      `reminder:<id>`), and finishing it is a production data change for the owner to approve. Then run step 2
      again. Until then, switch the rebuilt workflows back on if reminders must keep going.

`sql/zella_contact_window.sql` can be applied before or after this file: it replaces the inner claim, which the
enveloped claim runs, and grants nothing on it (tested both ways in `tests/envelope_reminders/run.sh`).

## Work envelope: follow-up texts (tenant isolation F-06, queue 2)

`sql/zella_envelope_followup_texts.sql` is built, not applied. It comes after "Work envelope: reminders" (the rebuilt
Follow-up Texts workflow uses the same Check finish box). The database change and the workflow import go together:
after the file, the old Follow-up Texts workflow can no longer claim. Each step needs the owner's approval (`NN-4`,
`DEC-1`); none of them turns a live switch on. Follow-up Emails and Follow-up Calls are not affected.

1. Switch off (deactivate) the n8n workflow `Zella Voice - Follow-up Texts`, then wait 5 minutes.
2. Read only, before applying: `select count(*) from public.followup_tasks where status = 'in_progress' and channel =
   'sms';` returns 0 (otherwise stop: the reapers return them within 30 minutes, then check again).
3. Apply `sql/zella_envelope_followup_texts.sql` (read committed; it takes the schema change lock). Verify:
   `select to_regprocedure('public.zella_claim_followup_texts_enveloped(integer,text[])') is not null,
   has_function_privilege('service_role', 'public.zella_claim_followup_texts(integer,text[])', 'execute'),
   has_function_privilege('service_role', 'public.zella_claim_followup_texts_base(integer,text[])', 'execute'),
   has_function_privilege('service_role', 'public.zella_claim_followup_tasks(integer,text[])', 'execute'),
   exists (select 1 from pg_trigger where tgname = 'zella_followup_envelope_guard');` returns `t`, `f`, `f`, `f`, `t`.
   No workflow calls the last two (the generic follow-up claim and the text claim's inner base).
4. Import the rebuilt `n8n/workflows/zella-followup-texts.json`, keeping its credentials and webhook IDs (`AUT-7`), and
   switch it on. Also import the rebuilt SMS Sender and Email Sender (their Check finish box only changed its wording).
   Verify with one dry run (`sms_live` off): Check finish reports `outcome: ok`.
5. Rollback, if needed: switch the workflow off, wait 5 minutes, run
   `sql/rollback/zella_envelope_followup_texts_rollback.sql` (it refuses with `ROWS_CLAIMED` while a task holds a
   claim), import the previous Follow-up Texts workflow, and switch it on.

`sql/zella_contact_window.sql` can be applied before or after this file: it replaces the claim base and both old
completions, which this file only wraps (tested both ways in `tests/envelope_followup_texts/run.sh`).

## Callback call links (tenant isolation finding F-01; owner approved the full fix, 5 Dec 2026)

**Rebuilt on top of #725: merged, not applied** (#737, merged 8 Dec 2026). 7 Dec 2026, found after D-258 and covered by D-258, confirmed by the owner on 8 Dec 2026: zella_texting_range_guard.sql (rebuild PR #736, merged, not applied) and zella_callback_call_tenant_fk.sql (rebuild PR #737, merged, not applied). This is the F-01 tenant fix
(`TEN-5`). Before the rebuild its guard accepted `zella_create_callback` only as `f9221c13`, `d64861c5`, `0e45263a` or
`dc595ffe`, and production's is `da0bf254` since #725 (7 Dec 2026); the merged file also accepts #725's versions (below).

`sql/zella_callback_call_tenant_fk.sql` is merged (#737), not applied. A callback can link only to a call of its own business
(`TEN-5`): a composite foreign key `callbacks (business_id, call_id) -> calls (business_id, id)` and a table trigger
that refuses any other call with `TENANT_MISMATCH`. It changes no function, so it does not depend on the order of
`sql/zella_contact_window.sql` or `sql/zella_tool_policy_shared.sql` (its version check accepts `zella_create_callback`
as production has it or as either of them leaves it). Production has #725 (`sql/zella_callback_call_tenant_fk.sql`
refused its `zella_create_callback`), so its check also takes #725's version on each of those, as exact pairs (owner
decision D-258, found by the #729 backend review): `da0bf254` (production now), `3a3e563f` (#731), `9285ad0b` (#733)
and `8786da22` (both). The file never changes that function, so each stays as found (checked at the end), and the
files that change it (#731, #733) apply before or after it. Tests: `tests/callback_call_tenant_fk/after_callback_customer.sh`.
Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: run the check below. It answers two numbers: callbacks linked to another business's
   call, and callbacks linked to a call that does not exist. Both must be 0. Any other answer: stop and show the owner
   the rows (the second query); they are reviewed by a person and never rewritten by the migration (`DB-5`). The
   migration runs the same check itself and stops with `REVIEW_NEEDED`, changing nothing.

   <!-- callback-call-links-check -->
   ```sql
   select count(*) filter (where c.id is not null and c.business_id <> cb.business_id) as other_business,
          count(*) filter (where c.id is null) as missing_call
     from public.callbacks cb left join public.calls c on c.id = cb.call_id
    where cb.call_id is not null;
   ```

   ```sql
   select cb.id, cb.business_id, cb.call_id, c.business_id as call_business_id, cb.status, cb.created_at
     from public.callbacks cb left join public.calls c on c.id = cb.call_id
    where cb.call_id is not null and (c.id is null or c.business_id <> cb.business_id)
    order by cb.created_at limit 100;
   ```
2. Apply `sql/zella_callback_call_tenant_fk.sql` (read committed; it takes the schema change lock), outside busy
   calling hours. It locks `calls` and `callbacks` against writes for its whole transaction (reads are never blocked),
   so call and callback writes, the live call path included, wait while the new unique index on `calls` is built,
   which takes longer the more calls there are: check `select count(*) from public.calls;` read only first. It takes
   those locks without waiting while holding either, so it can't deadlock with a call in progress; if they stay busy
   for 10 seconds it stops with `LOCK_BUSY`, changes nothing, and is run again. Verify: `select convalidated from pg_constraint where
   conname = 'callbacks_business_call_fkey';` returns `true`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_callback_call_tenant_fk_rollback.sql ...` (refuses if
   anything it added changed since; drops the trigger, its function, the foreign key, its index and the calls unique index).
   It takes `calls` and `callbacks` without waiting (NOWAIT, retried every 0.1 s for up to 10 s, holding nothing in
   between), so it never queues behind a reader; if they stay busy it stops with `LOCK_BUSY`, changing nothing: run it
   again when calls are quiet. Once it holds them, reads of `calls` and `callbacks` (the voice path's included) wait
   until it ends: its drops are catalog changes that take milliseconds, and any other lock they need is waited for at
   most 300 ms (`lock_timeout`), else it stops with `LOCK_BUSY`, changing nothing.

Tests: `tests/callback_call_tenant_fk/run.sh`, `tests/security/callback_call_link_test.sql` (in `tests/security/run.sh`).

## A callback belongs to the right customer (owner-approved fix, 6 Dec 2026; D-128)

**Done, 7 Dec 2026 (owner's approval, card 725-2; after #678, D-256; migration log 20261207183111).** Step 1: #678 was
applied first; the pre-check matched (`zella_create_callback` `f9221c13`, `zella_ai_voice` `fa8c1422`, 0 callbacks, 0
calls in progress); the file had no `\u` escapes. Step 2 ran and verified: `callbacks_one_live_customer_idx` in place of
`callbacks_one_live_idx`, `zella_create_callback` `da0bf254`, `zella_ai_voice` `cf2dacc9`, the trigger enabled, grants
unchanged. Step 3 (rollback) not run. Step 4 (the backfill) **skipped** under D-257: production had 0 callbacks at
18:31:51 UTC. #235 and `sql/zella_emergency_alert_email.sql` are to be rebuilt in follow-up pull requests on top of #678 and #725;
their version guards must expect the definitions this step left (see "One tool policy" above; D-256, D-258). On production the file's guards passed (it applied), and the new index's printed text matched the string the file
and its rollback compare against (`fa5a7602`).
**What an operator does now: nothing for steps 2 and 4.** Step 2 (the apply) is kept below as the record, not as an
instruction; step 4 (the backfill) was skipped under D-257 and is not to be run. Step 1's "Now" note, step 3 (the
rollback, its own approval) and step 5 still apply.

`sql/zella_callback_customer.sql` changes no row when applied; afterwards its trigger
`zella_callback_combine` combines two live callbacks of one customer when a customer merge or the end-of-call link
would make them collide. Each step needs the owner's approval (`NN-4`).

1. Order. **Now (since the 7 Dec 2026 apply, D-256, D-258):** this file is applied, and the files that change the same
   functions go on top of it: `sql/zella_contact_window.sql` (#731), `sql/zella_tool_policy_shared.sql` (#733) and
   `sql/zella_emergency_alert_email.sql` (#734) were rebuilt to accept the definitions it left (`zella_create_callback`
   `da0bf254`, `zella_ai_voice` `cf2dacc9`; see the note above and each file's section). Contact window's
   `zella_create_callback` `da0bf254` becomes `3a3e563f`, and this file's rollback refuses while contact window sits on
   top. **As planned before the apply (overtaken):** this file was to come after `sql/zella_contact_window.sql`,
   `sql/zella_tool_policy_shared.sql` (#235), `sql/zella_emergency_alert_email.sql` and
   `sql/zella_message_caller_match.sql` (#678), for whichever of them went in; it accepts their versions of
   `zella_create_callback` and `zella_ai_voice`, and their versions from before the rebuilds refuse with
   `VERSION_MISMATCH` if they come later (tested). **#678 is required first:** without it, `zella_ai_voice`'s message
   path still picks a customer from a number the caller says, so this file refuses (`VERSION_MISMATCH`, tested;
   CodeAnt P1 on #725).
   **Postgres 17 check: overtaken by the 7 Dec 2026 apply.** The guards and the index text (`fa5a7602`) passed on
   production when the file applied, so the check below is no longer needed for this file. As written before: the guards compare exact text built
   on the isolated Postgres 16: the new index's `pg_get_indexdef` (`NULLS NOT DISTINCT`) and the functions' md5s.
   Production runs 17. If 17 prints any of them differently, the file refuses (`VERSION_MISMATCH`, safe, but it blocks
   the deploy). Apply it once on an isolated Postgres 17 copy (never production); if a string differs, add 17's to the
   guard in a reviewed change. Open PRs that change the same functions (#278, #292): the guards list
   main's versions only (conduct 20); whichever of them and this PR merges later adds the others' versions to its own
   guard, in that PR (owner, 6 Dec 2026).
   **#678 (merged first, so this file does it):** #678's message path undoes any merge into a callback with no customer
   (`v_cust is null and cb.created_at <> now()`). This file lets that check keep exactly the owner's case: the existing
   callback is `not contact_unverified` and this call's caller ID is the number (the same unknown caller ID), compared
   null-safely so a withheld caller ID keeps the check strict. Tested:
   two messages from one unknown caller ID, in two transactions, make one callback with the second message. With this
   file applied, #678's cases 16 and 16b change as the owner decided: the earlier callback keeps its words, and the new
   lead (16) or the said number (16b) gets a callback of its own instead of none.
   **Viewers (`TEN-9`):** the viewer fix for Add callback ships with `sql/zella_callback_scheduling_edit.sql` (main's,
   built), not this file (one implementation, `ARC-7`; main, 6 Dec 2026). This file doesn't touch
   `zella_staff_create_callback` or `zella_call_schedule_callback`, so the two apply in either order (tested).
2. **Done 7 Dec 2026 (card 725-2); the record, not to run now.** Apply it at a quiet hour (read committed; it takes the schema change lock; building the new index blocks callback
   writes, the receptionist's included, until it finishes, so the voice path waits: `SCL-4`). Check the size first,
   read only: `select count(*) from public.callbacks;`.
   Verify: `select indexrelid::regclass from pg_index where indrelid = 'public.callbacks'::regclass and indisunique;`
   lists `callbacks_one_live_customer_idx`, not `callbacks_one_live_idx`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_callback_customer_rollback.sql ...`. It refuses with
   `CALLBACKS_SPLIT` while two customers have live callbacks on one number and reason (the old index can't hold them):
   a person closes or merges one first. It refuses with `ROLLBACK_DRIFT` if either function changed since.
4. **Skipped 7 Dec 2026 under D-257 (production had 0 callbacks); the record, not to run now.** The one-time backfill (owner decision, 6 Dec 2026; a data change, `DB-5`): only with the owner's approval at deploy,
   right after step 2 in the same quiet-hour window (it builds a unique index on callbacks (business_id, id), which
   blocks callback writes until it finishes), and after a backup of the rows it touches (the read-only query in the
   file's header).
   Apply `sql/zella_callback_customer_backfill.sql` (read committed; the schema change lock; it holds callback writes
   while it marks). It marks `contact_unverified` on live callbacks with no customer whose number isn't their own call's
   caller ID (a number the caller only said, no call, or another business's call; made before the fix), and records each one
   (with its business) in
   `zella_callback_unverified_backfill`, which it lists in the failed payment stop's `payment_stop_tables` as not guarded
   (it applies before or after #676's `sql/zella_payment_stop_writes.sql`; tested both ways). Nothing else changes. Verify: `select count(*) from
   public.zella_callback_unverified_backfill;` equals the backup's row count. Rollback: run
   `sql/rollback/zella_callback_customer_backfill_rollback.sql` before step 3's rollback (that one refuses while the
   record exists); it turns back exactly the recorded rows, and refuses with `BACKFILL_CONFLICT` if one would then share
   its number and reason with another live callback of an unknown caller.
5. Never re-run the pre-baseline bootstrap files `sql/zella_run_all.sql` or `sql/zella_workflows.sql` after this file:
   they would bring the old index back, and a second customer's callback on a shared number would fail. If it happens,
   running this file again drops the old index (tested).

Tests: `tests/callback_customer/run.sh` (isolated Postgres only).

## Record suggestion stays in its business (tenant isolation finding F-03, Sev1; owner, 5 Dec 2026, D-169)

`sql/zella_record_suggestion_tenant.sql` is built, not applied. It changes `zella_appointment_record_trg`, its trigger,
and `zella_appointments_needing_record` (`TEN-3`, `TEN-5`); no rows change. It does not depend on any other pending
file. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: both must answer as shown, otherwise stop and show the owner.

   ```sql
   select md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure)),
          md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure));
   -- a460bac212eae3a416891bea9425171a, 9d4945b4fc2e810fbf648e8f9f1e2224
   select count(*) from public.appointments a join public.crm_records x on x.id = a.record_suggested_id
    where x.business_id <> a.business_id;
   -- 0 (any other number: list those bookings for the owner; the file stops with SUGGESTION_MISMATCH and changes nothing)
   select tgenabled, pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_appointment_record';
   -- O, CREATE TRIGGER zella_appointment_record BEFORE INSERT OR UPDATE OF record_id, customer_id ON public.appointments ...
   -- (anything else: stop and show the owner; the file stops with VERSION_MISMATCH and changes nothing)
   ```
2. Back up both function definitions (`pg_get_functiondef`) and the trigger definition (`pg_get_triggerdef`).
3. Apply `sql/zella_record_suggestion_tenant.sql` (read committed; it takes the schema change lock, then locks `appointments` against writes until it commits, so no booking change lands between its check and the new trigger; reads go on. If bookings stay busy for 10 seconds it stops with `LOCK_BUSY` and changes nothing: run it again. The trigger change then needs a moment with no reader on `appointments`; it waits at most 10 seconds more for one, else `LOCK_BUSY` and nothing changes. The rollback does the same). Verify: the two
   md5 values are `8c0e127268fba489c45c58d337893f17` and `0b630e56097e73191fceffdd1cf86cf4`.
4. Rollback if needed: `sql/rollback/zella_record_suggestion_tenant_rollback.sql` (refuses drift; restores both functions
   and the trigger exactly).

Tests: `tests/record_suggestion_tenant/run.sh`, `tests/tenant_isolation/suite.sh`.

## Stop a number move: the business (owner decision D-93, 4 Dec 2026)

`sql/zella_business_number_moves.sql` lets an owner or admin of the business stop a move of its own number until
Zella Voice completes it (M8 "Stop the move"), and makes a new move need consent given after the stop. Each step needs
the owner's approval (`NN-4`):

1. Needs `sql/zella_platform_approvers.sql`, then `sql/zella_number_moves.sql`, applied first. If the M8 email file
   (`sql/zella_email_number_moves.sql`) is applied, it goes before this one: this file then changes its consent note
   check to the same rule the business page uses (CodeAnt on #275, TEN-8; `zella_email_number_move_trg` md5 becomes
   `15bad7b4802312397485e53d1ae23b36`, the old version archived). Applied after this file, the M8 file refuses.
2. Apply `sql/zella_business_number_moves.sql` (read committed; it takes the schema change lock). Verify:
   `select md5(pg_get_functiondef('public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)'::regprocedure));`
   is `4d7f021fdbd1f47066300e8941098dfb`, and `select count(*) from public.number_moves where stopped_at is not null;` is 0.
3. Deploy `owner-provision-business` (the admin's words for `CONSENT_BEFORE_STOP`) and the web app (the move card on
   Phone numbers).
4. Rollback if needed: the web app and the function first, then `sql/rollback/zella_business_number_moves_rollback.sql`
   (exact; refused once a business has stopped a move: roll forward; it puts M8's trigger function back as archived,
   only when the archive row is the pair this file made, whole: its stored md5 and the md5 of its text both
   `b44d9626b5121b205e43232d6f5b4a0a`; otherwise `ROLLBACK_DRIFT`, or `ROLLBACK_ARCHIVE_MISSING` without the row).
   Roll this file back before `sql/zella_number_moves.sql` and before `sql/zella_email_number_moves.sql`.

## Voice model list from settings (owner order, 5 Dec 2026; `REL-11`, `AI-19`)

`sql/zella_voice_model_list.sql` is built, not applied. It changes only where `zella_assistant_config` reads the list of
models the voice provider offers: from the platform setting `voice_llm_vapi_models` instead of its own body. Each step
needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. The owner adds the platform setting `voice_llm_vapi_models`: a JSON array of the model ids the function lists today
   (read from production; configuration data, so the ids are not written in the repository). It is read by nothing
   until step 3.
2. Read only: run `tests/voice_model_list/pre_apply_check.sql`. Every column must be true (the list exists, is a
   non-empty array of strings that are model ids, holds the `voice_llm_model` in use, which must be set and not blank, and the function is the expected version).
   Any false: stop and report (the file refuses anyway: `SETTING_MISSING`, `SETTING_MISMATCH` or `VERSION_MISMATCH`).
3. Apply `sql/zella_voice_model_list.sql`. Verify: `md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure))`
   is `6e2b144629b2d5b9adae64d2f0700e98`, and `zella_assistant_config` shows no new problem for a few businesses.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_voice_model_list_rollback.sql ...` restores production's definition exactly
   from `zella_function_archive` (that definition writes the model ids in its body again). It refuses if the function
   changed since.

## A lead form never changes a customer on file (owner, 6 Dec 2026)

`sql/zella_form_lead_match.sql` is built, not applied. It changes no row when applied. Afterwards a website or Meta
lead form whose typed phone or email is on file makes a new lead under duplicate review, records no consent and starts
no call, text or callback; a member who is staff or above resolving the review records the form's consent (D-243),
and in a business whose only active member is the owner a confirmed merge makes the form's callback (D-244 amended).
A form whose typed details match someone with do-not-contact, or are blocked on every channel the form would use, makes
a held lead with none of the details and only a staff task (D-254); with nobody current on file, a partial opt-out
skips just the blocked channels' opt-ins and a blocked call, and staff are told "This customer previously asked not to
be called, so we have not called them." (D-255). It needs the owner's approval
(`NN-4`), with a backup of the two functions' definitions before (its archive keeps them too) and proof after.

0. Owner step before applying (owner decision D-249, 7 Dec 2026): form leads keep a keyed hash of the typed phone and
   email as their idempotency key, keyed with one vault secret, `zella_contact_hash_key`, shared with #727. Order: the
   secret, then `sql/zella_contact_key.sql`, then this file. Skip creating the secret if it already exists (never
   replace it: a new key changes the keys, so a repeat within 10 minutes of a change makes a second lead). Otherwise
   create it once, in the Supabase SQL Editor: `select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
   'zella_contact_hash_key', 'Zella Voice contact hash key (D-249)');`. Nobody sees it and it is never written in a
   file, chat, ticket or log (`NN-2`, `SEC-1`). Never select `decrypted_secret`. Verify it exists without printing it:
   `select count(*) = 1 and min(length(decrypted_secret)) >= 32 from vault.decrypted_secrets where name =
   'zella_contact_hash_key';` returns `true`. Then apply `sql/zella_contact_key.sql` at read committed (if #727 already
   applied it, it checks the version and changes nothing) and verify `select public.zella_contact_key(gen_random_uuid(),
   '1') is not null;` returns `true`. This file refuses (`VERSION_MISMATCH`, naming it) without the helper. Without
   the secret nothing breaks: each form lead gets a random token and is never deduplicated, never an unkeyed hash.
1. Order: after step 0. Otherwise none needed with the other files: it accepts production's `zella_capture_web_lead` and
   `zella_meta_capture_lead` only, and no other built file changes them. #678 (`sql/zella_message_caller_match.sql`)
   may come before or after it (tested): this file closes its own review task when the review is merged, kept
   separate or dismissed, whether or not #678's change to `zella_resolve_duplicate` is applied. A later file that
   changes either function must accept this file's version.
1a. Owner-approved step before applying (`NN-4`; backend review on #726, `SCL-1`, `DB-15`): prebuild the file's three
   partial indexes on customers CONCURRENTLY, so no write to customers is blocked while they build
   (`customers_form_lead_key_idx`, unique; `customers_form_lead_phone_key_idx`; `customers_form_lead_email_key_idx`;
   each holds only form leads with that key). Back up nothing (no row or function changes). Run these in one psql
   session, one at a time, outside a transaction (not in a `begin` block), exactly as in the file's header. For each
   index: note whether it is there, build it if not, and mark it as this change's (a comment) only if this step built
   it; one already there stays unmarked, and the mark refuses (`PREBUILD_UNCHECKED`) if the note was not taken in the
   same session:
   `select set_config('zella.prebuild_customers_form_lead_key_idx', coalesce(to_regclass('public.customers_form_lead_key_idx')::oid::text, 'absent'), false);`
   `create unique index concurrently if not exists customers_form_lead_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_key_idx') <> 'absent' then raise notice 'customers_form_lead_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   `select set_config('zella.prebuild_customers_form_lead_phone_key_idx', coalesce(to_regclass('public.customers_form_lead_phone_key_idx')::oid::text, 'absent'), false);`
   `create index concurrently if not exists customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_phone_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_phone_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_phone_key_idx') <> 'absent' then raise notice 'customers_form_lead_phone_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_phone_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   `select set_config('zella.prebuild_customers_form_lead_email_key_idx', coalesce(to_regclass('public.customers_form_lead_email_key_idx')::oid::text, 'absent'), false);`
   `create index concurrently if not exists customers_form_lead_email_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'email_key')) where ((metadata -> 'form_lead') ? 'email_key');`
   `do $m$ begin if current_setting('zella.prebuild_customers_form_lead_email_key_idx', true) is null then raise exception 'PREBUILD_UNCHECKED: run the check before customers_form_lead_email_key_idx in this session first'; elsif current_setting('zella.prebuild_customers_form_lead_email_key_idx') <> 'absent' then raise notice 'customers_form_lead_email_key_idx was there before this step: not marked'; else comment on index public.customers_form_lead_email_key_idx is 'zella_form_lead_match'; end if; end $m$;`
   Each build waits for transactions already running on customers, then builds. Verify all three are valid:
   `select indexrelid::regclass, indisvalid and indisready, obj_description(indexrelid, 'pg_class') from pg_index where indexrelid::regclass::text like 'customers_form_lead_%';`
   gives three rows, each `true`. One that is not (a failed concurrent build) is dropped with
   `drop index concurrently if exists public.<name>;` and built again; the file refuses while one is invalid
   (`INDEX_INVALID`) or has another definition (`VERSION_MISMATCH`), changing nothing. The file reuses them. If the
   file is then not going to be applied (check `select to_regprocedure('public.zella_form_lead_release_keys(uuid,uuid,text[])') is null;`
   gives `true`), remove the marked ones the same way, one at a time:
   `drop index concurrently if exists public.customers_form_lead_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_phone_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_email_key_idx;`
   Without this step the file builds any missing index itself, inside its transaction: writes to customers are
   blocked while it waits for its lock (at most 2 seconds, then it stops, changing nothing; AI-12, REL-1), and then while it builds
   the indexes, until it commits (79 ms for the whole file on an isolated copy with 50,000 customers; longer on a
   bigger table).
2. Apply: `psql ... -f sql/zella_form_lead_match.sql` at read committed. It waits at most 2 seconds for any lock
   (`lock_timeout`), then stops with "canceling statement due to lock timeout", changing nothing: run it again at a
   quieter moment. Verify: a test submission is not needed;
   `select md5(pg_get_functiondef('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'::regprocedure))`
   gives fcef86b7365a5f4ee87bd87774331211 and the Meta one 1e1ac3ac423ec7d23f6d561d454eccb6.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_form_lead_match_rollback.sql ...` (exact; refuses
   `ROLLBACK_DRIFT` if a function changed since). It runs first: it takes no lock on customers, waits at most 1 second
   for any lock (`lock_timeout`), then stops, changing nothing. It restores the functions and leaves this change's
   indexes in place, then names them in a `NEXT_STEP` notice. Never drop the indexes first: the live
   `zella_form_lead_review` uses the key index (ON CONFLICT) until the rollback removes it, so every form lead with a
   phone or email on file would fail and be lost meanwhile (`AUT-4`; backend review on #726). Then, as its own owner
   step, drop the indexes it named with DROP INDEX CONCURRENTLY (so no read of customers, the voice path's caller
   lookup included, is held up; `REL-1`, `AI-12`), in one session, one at a time, outside a transaction. List the
   marked ones again:
   `select indexrelid::regclass from pg_index where indexrelid::regclass::text like 'customers_form_lead_%' and obj_description(indexrelid, 'pg_class') = 'zella_form_lead_match';`
   and drop each one listed (only those):
   `drop index concurrently if exists public.customers_form_lead_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_phone_key_idx;`
   `drop index concurrently if exists public.customers_form_lead_email_key_idx;`
   After that step the structure is exactly what the file found (tested, with a matched form lead accepted after
   every step). An
   index with the same definition and no mark is not this change's and stays. Leads and reviews made meanwhile stay; a lead's pending form consent
   stays as evidence on it. It keeps `zella_contact_key`; to remove that too, once nothing else uses it (#727 rolled
   back or never applied): `sql/rollback/run.sh sql/rollback/zella_contact_key_rollback.sql ...` (refuses
   `HELPER_IN_USE` while a function calls it; drops it only if `sql/zella_contact_key.sql` created it). The vault
   secret is the owner's and stays.
4. Postgres 17: the md5s were built on the isolated Postgres 16; apply once on an isolated 17 copy before the deploy
   window (never production). If 17 prints a function differently, the file refuses safely and 17's md5 is added in a
   reviewed change.
5. One consent rule (ARC-7): `zella_form_consent_confirm_trg` reads the customer it confirms onto with its own copy of
   the effective-consent lookup (own rows, own phone's and address's; an opt-out wins a tie; an opt-in dated in the future waits for its time, owner
   ruling on #728, option c; an opt-in a customer merge brought in dated after that merge never counts, option B). #728 adds the shared
   `zella_consent_latest` with the same rule. Its callback gate reads the customer the same way (call, service). Whichever of #726 and #728 merges second replaces both copies with
   `zella_consent_latest` in a follow-up file (new md5s, tests rerun). Until then `tests/form_lead_match/behavior.sql`
   checks the copy against `zella_can_contact`, and against `zella_consent_latest` when #728's file is applied.
   Every copy reads a row's merge time only through `zella_merge_marker_time` (f4a0da9805b015bd84fa1830e4cd8f78): it
   counts only when the merge ledger `zella_customer_merges` confirms that merge (#728's ruling; ARC-7, NN-8). Both come
   from `sql/zella_merge_ledger.sql`, shared byte for byte with #728 and applied first (this file refuses without it:
   `VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first`). With #726 alone the ledger is empty, so no merge time
   counts, which is right: no merge has stamped one. Its key on customers is prebuilt CONCURRENTLY by the owner first
   and taken over (`create unique index concurrently if not exists customers_business_id_id_key on public.customers
   (business_id, id);`; a failed build is dropped with `drop index concurrently if exists
   public.customers_business_id_id_key;` and built again), and the file waits at most 2 seconds for its lock on customers (if it times out it changed nothing: retry at a quiet moment)
   (REL-1, SCL-4; the full step is in #728's section of this file). A bad or forged stored `merged_at` never breaks a form's consent
   check or its callback gate, and never makes an opt-in not count. The shared file's rollback comes last and refuses
   while this file is applied (`HELPER_IN_USE`); both apply orders with #728, and the rollbacks in both orders, were run
   on isolated copies and restore production's structure exactly (with the leads' concurrent index drops).
   The callback gate reads the typed phone's call consent rows only through `zella_form_detail_blocked` (service
   purpose; ARC-7): consent rows are purpose-scoped, so a marketing call consent row alone doesn't block the callback.
   The do-not flags are global by design (NN-8, fail safe): `zella_record_consent` sets `do_not_call` for any call
   opt-out, marketing too, and a customer with `do_not_call` (or with that flag on a record matching the typed details)
   is not called; the confirmed review records the reason (`callback_skipped: do_not_contact`) and makes no task
   (CodeAnt P2 on #726).

## Every text says how to stop (owner decisions D-245, 6 Dec 2026, and D-250, 7 Dec 2026)

`sql/zella_sms_stop_line.sql` is applied (7 Dec 2026, card 727-1; see below). It changed no row. Only our exact standard line
counts, word for word, in either English or Spanish (D-250, D-251; templates resolve the default locale by design and add a missing line in English; typed inbox replies use the business's language until the customer-language follow-up (remembering each customer's language for AI replies and the stop line)): " Reply STOP to opt out." or " Responda STOP para cancelar.", and only as
its own sentence (after the start, a line end (CRLF, LF or CR) with optional spaces or tabs, or ". ! ?" and a space; before the end or whitespace; the coordinator's
ruling on #727). A missing line is added after a space, or on its own line when the text has no sentence end. Afterwards
a text template is still saved without it (saves are never refused for it, and the admin functions' earlier
marketing-only `SMS_NEEDS_STOP` refusal is gone), a text without the exact line is sent and previewed with it added,
one that has it never gets a second, and a typed inbox reply carries the line once a day per number, counted only once
a reply with the line was sent or delivered: until then every reply carries it (the day row names the reply that reserved it, and
only that reply failing releases the day). The outbound log refuses a customer text
without the exact line (`SMS_NEEDS_STOP`). It needs the owner's approval (`NN-4`), with a backup of the eight
functions' definitions before (its archive keeps them too) and proof after.

**Step 0 done, 7 Dec 2026 (cards 727-0a and 727-0b, each approved by the owner; D-249, D-258).** 727-0a: the owner
created the vault secret `zella_contact_hash_key` in the Supabase SQL Editor (count before 0, after 1; the deploy agent
never read or printed the value; the owner ran the check). 727-0b: `sql/zella_contact_key.sql` applied (migration log 20261207185009
`zella_contact_key`); verified `zella_contact_key` `1672d9ff20360aff0a7a7c11d1418cfd`, owner only (no execute for
anon, authenticated, service_role or PUBLIC), security definer with an empty `search_path`, and the check query
returned `true`. Rollback not run. List item 0b below (the index prebuild) is card 727-0c, and it was skipped: the file
built the key itself.

**Applied 7 Dec 2026 (card 727-1, owner's approval; D-258).** `sql/zella_sms_stop_line.sql` applied (migration log
20261207185529 `zella_sms_stop_line`, between 18:52:03 and 18:57:16 UTC). All 21 function md5s (the 20 the file adds
or changes, plus `zella_contact_key`) equal the isolated apply's list; the eight edited functions' grants are unchanged
and the 12 new helpers are owner only; constraint `sms_messages_business_id_id_key`, trigger
`zella_sms_stop_line_release` (definition md5 `ed882915`) and table `zella_sms_stop_line_days` (row security on, owner
only) present; the archive holds the eight originals. `payment_stop_tables` is on production now too: the file made
it (it was absent), with one row, `zella_sms_stop_line_days`, not guarded, and grants select on it to `service_role`
(`sql/zella_sms_stop_line.sql`, lines 530 to 547); the archive records both as made by this file. Rollback not run.
**For the owner before texting goes live (`CST-1`, `BIL-9`):** a read-only count at 18:58:09 UTC found 31 active text
templates, 10 of them (all transactional) without the exact stop line, so the send adds it; 2 of those 10 go from one
segment to two by that count, which is not exact: its query treated every letter outside printable ASCII as 70-character
text, so a template with a GSM-7 letter such as `é` (one segment up to 160) that the line pushes past 160, for example
145 characters plus the line, was left out, and it added the line to the body as stored, so a template whose trailing
spaces or line ends the send trims could be counted when the sent text stays one segment (CodeAnt on #729). Recount read only with the corrected query in step 2
before texting goes live: **required, pending** (open owner question; CodeAnt on #729). Nothing was rewritten.
**Rebuilt (D-258):** `sql/zella_contact_window.sql`'s rebuild (#731) is merged. On production it still refuses with
`VERSION_MISMATCH` until `sql/zella_live_switches.sql` is applied first (messaging safety order). Live switches' rebuild
(#730) is merged and applies on top of #727. `sql/zella_texting_sender.sql`'s rebuild (#732) is merged, not applied.
**What an operator does now: nothing for steps 0, 0b, 3 and 5.** They are kept below as the record of the 7 Dec 2026
apply, not as instructions (0b was skipped). Step 1's order still binds the files that go on top, and step 4 (the
rollback, its own approval) and step 6 still apply. **Step 2's recount is required and pending:** it must be run, read
only, and its number shown to the owner before texting goes live (an open owner question; the 7 Dec count is not
exact; CodeAnt on #729).

0. **Done 7 Dec 2026 (cards 727-0a and 727-0b); the record, not to run now.** Owner step before applying (owner decision D-249, 7 Dec 2026): the inbox's once-a-day record keeps a keyed hash of
   the business and the number, keyed with one vault secret, `zella_contact_hash_key`, shared with #726's held lead key.
   Skip this step if the secret already exists (never replace it: a new key makes the day records start over, so at
   worst one extra stop line per number that day, and it changes #726's keys too). Otherwise create it once, in the
   Supabase SQL Editor: `select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'),
   'zella_contact_hash_key', 'Zella Voice contact hash key (D-249)');`. The database makes a random 64 character key
   itself, so nobody sees it and it is never written in a file, chat, ticket or log (`NN-2`, `SEC-1`). Never select
   `decrypted_secret`. Verify it exists without printing it: `select count(*) = 1 and min(length(decrypted_secret)) >= 32
   from vault.decrypted_secrets where name = 'zella_contact_hash_key';` returns `true`. Then apply
   `sql/zella_contact_key.sql` at read committed (one server-only function, `zella_contact_key`; if #726 already applied
   it, it checks the version and changes nothing) and verify `select public.zella_contact_key(gen_random_uuid(), '1')
   is not null;` returns `true` (the key is read; only `true` is printed). Without the secret nothing breaks and nothing
   is weaker: every typed reply carries the stop line and no day is written, never an unkeyed hash.
0b. **Skipped 7 Dec 2026 (card 727-0c; the file built the key itself); the record, not to run now.** Owner step before applying, its own approval (`NN-4`; `TEN-5`, coordinator's rulings on #727): build the index
   for the unique key `sms_messages_business_id_id_key` on `sms_messages (business_id, id)` first, without blocking
   texts. It lets a stop-line day row name only its own business's message; `id` is already the primary key, so no row
   can violate it. First, read only: `select count(*) as rows, pg_size_pretty(pg_total_relation_size('public.sms_messages'))
   as size from public.sms_messages;` (texting isn't live, so it should be small). Then, as its own statement outside any
   transaction (the SQL Editor runs one statement at a time): `create unique index concurrently if not exists
   sms_messages_business_id_id_key on public.sms_messages (business_id, id);`. Check `select indisvalid from pg_index
   where indexrelid = 'public.sms_messages_business_id_id_key'::regclass;` returns `true`; if `false`, run `drop index
   concurrently public.sms_messages_business_id_id_key;` and build it again. The file then takes it over with `alter
   table public.sms_messages add constraint sms_messages_business_id_id_key unique using index
   sms_messages_business_id_id_key;` (no second build). Without this step the file builds the index itself, inside its
   transaction. Either way, adding the constraint takes an ACCESS EXCLUSIVE lock on `sms_messages`, and the foreign key
   and the release trigger lock it too, so reads and writes on `sms_messages` are blocked until the file commits. The
   file waits at most 5 seconds for each lock (`lock_timeout`): if `sms_messages` is busy it fails, changing nothing, and
   you run it again. If the file is then not applied (or you stop here), remove the prebuilt index without blocking:
   `drop index concurrently if exists public.sms_messages_business_id_id_key;` (only while no constraint uses it, that
   is, before the file is applied; after it, the file's rollback drops the key and its index). Either way the file
   records that it added the key, and its rollback drops the key (and its index) only in that case.
1. Order: `sql/zella_contact_key.sql` first (step 0; this file stops with `VERSION_MISMATCH` without it). It accepts production's six template, preview and inbox functions only, and no other built file changes them. It
   edits `zella_prepare_sms` once (the rendered text it returns for sending goes through `zella_sms_fit`, so the
   variables and the confirmation code sentence can't push the stop line off, and a code sentence it added is moved
   right before the exact line, D-250; the coordinator and CodeAnt on #727): production's
   version, `zella_live_switches.sql`'s, `zella_contact_window.sql`'s or `zella_texting_sender.sql`'s (and so
   `zella_texting_range_guard.sql`'s, which leaves it as it is), so it goes after all of them (tested on each). Those
   files guard `zella_prepare_sms` against the versions before them only: applied after this file they refuse
   (`VERSION_MISMATCH`, changing nothing). Owner decision D-258 (7 Dec 2026): this file deploys first, and each of them
   is rebuilt to accept its result, in its own pull request: `sql/zella_live_switches.sql` (#730; `a5e0c67e` to
   `4724dbb5`, Messaging safety order step 1), `sql/zella_contact_window.sql` (#731; `4724dbb5` to `57a87a76`),
   `sql/zella_texting_sender.sql` (#732; `57a87a76` to `b99cfa39`, and the log `e33b6272` to `e0da1b39`) and
   `sql/zella_texting_range_guard.sql` (#736; the log `e0da1b39` to `d44ad95c`). Any file that replaces `zella_prepare_sms` and merges after this one adds
   this file's result versions to its own guard (`a5e0c67e3eb9bcaa1ad88f13380860f0` on production's,
   `4724dbb5adca331d7074fdfdd2b59f17`, `57a87a76d551898afe5d6c8c6ade47e0`, `b99cfa39e0e6d52c9ce7103d8734fb15` on the
   three files' in that order) and keeps the fit (conduct 20). It edits `zella_log_outbound_sms` once (its 1600-character cut
   keeps the stop line, CodeAnt on #727): production's version, `zella_texting_sender.sql`'s or
   `zella_texting_range_guard.sql`'s, so it goes after those two in `docs/admin/deploy-order.txt` (tested on each).
   With the failed payment stop (#676) either order works (tested).
2. **Required before texting goes live; pending (open owner question).** The 7 Dec 2026 count (the note above) used the
   old query and is not exact, so this step is not done until the recount below is run and shown to the owner. The estimate calls the runtime rule itself, `zella_sms_has_stop_line(body, locale)` and `zella_sms_stop_line(locale)`,
   so it matches what is sent exactly (D-250, D-251: any wording but the exact line, English or Spanish, counts as
   missing, such as "Don't reply STOP" or "Reply STOP to stop"; CodeAnt on
   #727). The functions exist only once this file is applied, so run these right after step 3, read only, before
   texting goes live (applying changes no row): how many active text templates lack the line (the send-time line covers
   them; nothing is rewritten): `select purpose, count(*) from public.message_templates where channel = 'sms' and status
   = 'active' and not public.zella_sms_has_stop_line(body, locale) group by purpose;`.
   Cost (CST-1, BIL-9): the line adds 23 characters (29 in Spanish), which can push a text from one segment to two.
   Count those, read only (one segment: GSM-7 text up to 160 units, its extension characters `^{}\[~]|€` and the form feed
   counting two, as `zella_sms_parts` counts them; any other text up to 70 UTF-16 units, an emoji or another character outside the Basic Multilingual Plane
   counting two, as the carrier and billing count it: CodeAnt on #729). The text with the line is `zella_sms_add_stop_line(body, locale)`, the same call
   the send makes, so the body's trailing spaces and line ends are trimmed as they are when sent (CodeAnt on #729).
   Checked on the isolated server against a stand-in table: it counts a 145-character template with `é` that the old
   query missed, and not a 136-character template followed by three spaces and two line ends, which plain
   concatenation counted (2 before, 1 now). Checked again (8 Dec 2026) with emoji: a template of 30 emoji (60 units,
   one segment) that the line pushes to two is counted, which counting characters missed (0 before, 1 now), and one of
   36 emoji (72 units, already two segments) is not. Checked again (9 Dec 2026): a text with a form feed (an extension
   character) is GSM-7 counting it two, which the query before missed (it read it as UCS-2):

   ```sql
   with t as (
     select m.body b, public.zella_sms_add_stop_line(m.body, m.locale) w from public.message_templates m
     where m.channel = 'sms' and m.status = 'active' and not public.zella_sms_has_stop_line(m.body, m.locale))
   select count(*) from t,
     lateral (select x ~ ('^[@£$¥èéùìòÇ' || chr(10) || 'Øø' || chr(13) || 'ÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&''()*+,./0-9:;<=>?¡A-ZÄÖÑÜ§¿a-zäöñüà^{}\\\[~\]|€' || chr(12) || '-]*$') g,
       length(x) + length(regexp_replace(x, '[^\^{}\\\[~\]|€' || chr(12) || ']', '', 'g')) u,
       length(x) + length(regexp_replace(x, '[^\U00010000-\U0010FFFF]', '', 'g')) n from (values (t.b)) v(x)) s1,
     lateral (select x ~ ('^[@£$¥èéùìòÇ' || chr(10) || 'Øø' || chr(13) || 'ÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !"#¤%&''()*+,./0-9:;<=>?¡A-ZÄÖÑÜ§¿a-zäöñüà^{}\\\[~\]|€' || chr(12) || '-]*$') g,
       length(x) + length(regexp_replace(x, '[^\^{}\\\[~\]|€' || chr(12) || ']', '', 'g')) u,
       length(x) + length(regexp_replace(x, '[^\U00010000-\U0010FFFF]', '', 'g')) n from (values (t.w)) v(x)) s2
   where ((s1.g and s1.u <= 160) or (not s1.g and s1.n <= 70)) and not ((s2.g and s2.u <= 160) or (not s2.g and s2.n <= 70));
   ```

   A GSM-7 accented letter such as `é` keeps the 160 limit; letters outside GSM-7, such as `á`, make a text use
   70-character segments. (The earlier query, used on 7 Dec, treated every
   letter outside printable ASCII as 70-character text and counted trailing spaces and line ends the send trims, so its
   count is not exact; CodeAnt on #729.) The count is an estimate even so: it measures each template's own text before
   its placeholders (a name, a date, the confirmation code sentence) are filled in and before the 1600-character cut, so
   a text sent from a template can be longer or shorter than the template. Show the owner the number before go-live,
   as an estimate. (The
   isolated copy holds no text templates, so there is no count from tests; the earlier seed-file figure was made under
   the old detection and is withdrawn.)
3. **Done 7 Dec 2026 (card 727-1); the record, not to run now.** Apply at read committed. Verify: `select public.zella_sms_has_stop_line('Reply STOP to opt out.', 'en-US') and not
   public.zella_sms_has_stop_line('You must not text STOP.', 'en-US') and not
   public.zella_sms_has_stop_line('Don''t Reply STOP to opt out.', 'en-US');` is true.
   After it, a business saving a text over 1600 characters gets `BODY_LENGTH`, and a typed inbox reply over 1600, or
   that would pass 1600 with the line, gets `MESSAGE_TOO_LONG`, and a text over 1600 is shortened before its stop line with three plain
   dots ("...", inside the GSM alphabet, so it never forces the costlier encoding), its last exact line kept whole
   wherever it sat (before a footer, mid line or mid text) and moved to the end, a booking's confirmation code sentence
   kept with it (the screens show the raw code until a message is designed, D-227). No screen words change: the admin
   app's message for `SMS_NEEDS_STOP` (`web/src/admin/adminOps.jsx`) stays as it is and is no longer reached from a
   template save.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_sms_stop_line_rollback.sql ...` (exact; refuses
   `ROLLBACK_DRIFT` on any drift). Templates saved meanwhile stay. It removes the day table's row in `payment_stop_tables`,
   and the list itself, only when the file made them (its "created" records); a list or row that was there before stays
   (CodeAnt P2 on #727; DB-4, NN-10). It keeps `zella_contact_key`. To remove that too, once nothing else
   uses it (#726 rolled back or never applied): `sql/rollback/run.sh sql/rollback/zella_contact_key_rollback.sql ...`
   (refuses `HELPER_IN_USE` while a function calls it; drops it only if `sql/zella_contact_key.sql` created it). The
   vault secret stays; removing it is the owner's own step.
5. **Done before the apply (card P17: Postgres 17 printed every definition as 16 did; the suite passed 58/58 there); the record, not to run now.** Postgres 17: the md5s were built on the isolated Postgres 16; apply once on an isolated 17 copy before the deploy
   window (never production). The phrase detection (`zella_sms_stop_at`, with `regexp_count` and `regexp_instr`) is gone
   (D-250); the rule and the fit use `strpos` and one short regular expression on what comes just before the line. Check there that
   `tests/sms_stop_line/behavior.sql` passes too, including the exact-line and footer cases.
6. Never apply `sql/zella_sms_sender.sql` after this file. It is history from before the schema baseline
   (`docs/admin/before-baseline.txt`; its effect is already in production) and replaces `zella_log_outbound_sms` in
   full, without a version check: run again, it would remove this file's exact-line refusal (`SMS_NEEDS_STOP`) and fit
   at the log.

## Dispatch destination (tenant isolation finding F-05; owner, 5 Dec 2026)

`sql/zella_dispatch_destination.sql` is built, not applied. An outgoing text or email goes only to the verified
customer it names, of the same business, or with no customer to an active member of that business (`TEN-13`,
REQ-AUT-ISO-02). It is a table guard on `sms_messages` and `email_messages` and changes no function, so it has no
place in the messaging safety order: it applies before or after `sql/zella_texting_sender.sql`,
`sql/zella_texting_range_guard.sql` and `sql/zella_business_email_send.sql`, whose version checks it does not touch.
Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Read only, before applying: count the outgoing rows that would not pass today, with a customer (not that customer's
   own number or address in the same business) and without one (not an active member's). The answer is
   `texts|emails`. An email counts unless it is exactly one valid address (`zella_valid_email`). The migration never checks or changes these rows (`DB-5`); it reports the same two numbers as a
   NOTICE (`tests/dispatch_destination/run.sh` checks they agree). A number above 0 is shown to the owner with the rows
   (they show which worker sent where; nothing is rewritten). After step 2 none of them can be made sendable again:
   setting one back to queued is refused (`DESTINATION_MISMATCH`), while receipts on them still record. The query uses the same +E.164 rule as the guard,
   written out because the function doesn't exist yet:

   <!-- dispatch-destination-check -->
   ```sql
   with n as (
     select m.business_id, m.customer_id, d.v as dest
       from public.sms_messages m,
            lateral (select regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') as g) x,
            lateral (select case when coalesce(m.to_number, '') like '+%' and length(x.g) between 8 and 15 then '+' || x.g
                                 when length(x.g) = 10 then '+1' || x.g
                                 when length(x.g) = 11 and left(x.g, 1) = '1' then '+' || x.g end as v) d
      where m.direction = 'outbound'),
   p as (
     select c.business_id, c.id as customer_id, null::uuid as user_id, c.phone as raw from public.customers c
     union all
     select bm.business_id, null, bm.user_id, pr.phone from public.business_members bm join public.profiles pr on pr.id = bm.user_id
      where bm.status = 'active'),
   pn as (
     select p.business_id, p.customer_id, p.user_id, d.v as dest
       from p, lateral (select regexp_replace(coalesce(p.raw, ''), '\D', '', 'g') as g) x,
            lateral (select case when coalesce(p.raw, '') like '+%' and length(x.g) between 8 and 15 then '+' || x.g
                                 when length(x.g) = 10 then '+1' || x.g
                                 when length(x.g) = 11 and left(x.g, 1) = '1' then '+' || x.g end as v) d)
   select (select count(*) from n where n.dest is null or not exists (
             select 1 from pn where pn.business_id = n.business_id and pn.dest = n.dest
                and (pn.customer_id = n.customer_id or (n.customer_id is null and pn.user_id is not null))))
          || '|' ||
          (select count(*) from public.email_messages m
            where m.direction = 'outbound' and (not public.zella_valid_email(m.to_email) or not exists (
              select 1 from public.customers c where m.customer_id is not null and c.id = m.customer_id
                 and c.business_id = m.business_id and lower(trim(c.email)) = lower(trim(m.to_email))
              union all
              select 1 from public.business_members bm join auth.users u on u.id = bm.user_id
               where m.customer_id is null and bm.business_id = m.business_id and bm.status = 'active'
                 and lower(trim(u.email)) = lower(trim(m.to_email)))));
   ```

   Also read only: list the outgoing rows already `queued` (the one status a worker sends) whose destination would
   not pass. Step 2 refuses to apply (`QUEUED_MISMATCH` with the count, nothing changed) while any exists; the owner
   decides about each one (the migration never rewrites them, `DB-5`). Every column is a rule of the guard, written
   out as above:

   <!-- dispatch-destination-queued -->
   ```sql
   with e as (
     select m.id, m.business_id, m.customer_id, m.to_number, m.created_at,
            case when coalesce(m.to_number, '') like '+%' and length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(m.to_number, ''), '\D', '', 'g') end as dest
       from public.sms_messages m where m.direction = 'outbound' and m.status = 'queued')
   select 'sms' as channel, e.id, e.business_id, e.customer_id, right(coalesce(e.to_number, ''), 4) as to_last4, e.created_at
     from e
    where e.dest is null or not exists (
      select 1 from public.customers c
       where e.customer_id is not null and c.id = e.customer_id and c.business_id = e.business_id
         and case when coalesce(c.phone, '') like '+%' and length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(c.phone, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(c.phone, ''), '\D', '', 'g') end = e.dest
      union all
      select 1 from public.business_members bm join public.profiles pr on pr.id = bm.user_id
       where e.customer_id is null and bm.business_id = e.business_id and bm.status = 'active'
         and case when coalesce(pr.phone, '') like '+%' and length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) between 8 and 15
                    then '+' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) = 10 then '+1' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')
                  when length(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g')) = 11 and left(regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g'), 1) = '1'
                    then '+' || regexp_replace(coalesce(pr.phone, ''), '\D', '', 'g') end = e.dest)
   union all
   select 'email', m.id, m.business_id, m.customer_id, null, m.created_at
     from public.email_messages m
    where m.direction = 'outbound' and m.status = 'queued' and (not public.zella_valid_email(m.to_email) or not exists (
      select 1 from public.customers c where m.customer_id is not null and c.id = m.customer_id
         and c.business_id = m.business_id and lower(trim(c.email)) = lower(trim(m.to_email))
      union all
      select 1 from public.business_members bm join auth.users u on u.id = bm.user_id
       where m.customer_id is null and bm.business_id = m.business_id and bm.status = 'active'
         and lower(trim(u.email)) = lower(trim(m.to_email))))
    order by 1, 6;
   ```
   (The same rules as the guard, written out because its functions don't exist yet; the number of rows equals the
   count `QUEUED_MISMATCH` reports.)

   After step 2 the same count is `select count(*) from public.sms_messages m where m.direction = 'outbound' and not
   public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'sms', m.to_number);` (and the same for
   `email_messages` and `to_email`).
2. Apply `sql/zella_dispatch_destination.sql` (read committed; it takes the schema change lock), outside busy
   texting hours. It counts the history (the NOTICE) before taking any table lock, so that scan blocks no writes. Then
   it locks both message tables against writes (reads go on) while it checks the outgoing queued rows and creates the
   triggers; writes wait for that part only. Each lock is waited for at most 10 s, else it stops with `LOCK_BUSY` and
   changes nothing: run it again. `QUEUED_MISMATCH`: see step 1. Verify: the three md5 values in the file's VERIFY line, and
   `select tgrelid::regclass from pg_trigger where tgname = 'zella_dispatch_destination';` returns both tables.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_dispatch_destination_rollback.sql ...` (refuses if a
   function it made changed since; drops the two triggers and three functions; changes no rows).

Tests: `tests/dispatch_destination/run.sh`, `tests/tenant_isolation/suite/dispatch_destination_test.sql`
(`tests/tenant_isolation/suite.sh`), `tests/security/dispatch_destination_test.sql` (in `tests/security/run.sh`).

## Service role grants after the 8 Dec 2026 deploy (cards 08 and 09)

`sql/zella_service_role_default_grants.sql` is built, not applied. On production, Supabase's default privileges gave
`service_role` EXECUTE on the three dispatch destination functions (`zella_sms_destination`,
`zella_dispatch_destination_ok`, `zella_dispatch_destination_guard`) and every privilege on `auto_reload_cap_overrides`
when cards 08 and 09 created them; the files meant postgres only for the functions and select only for the table (the
isolated copy the cards were rehearsed on has no such default). The file revokes those grants and nothing else
(`SEC-7`). No tenant exposure today: `service_role` is the server's full-access role. Its own approval (`NN-4`), at any
time after cards 08 and 09; nothing else depends on it, and no function body, table or row changes.

1. Read only, before: each function's md5 and grants, and the table's grants (the queries in the file's VERIFY header).
   Expected: `0b8f40ab`, `7cbefabb`, `4f212ddb`, each `{postgres=X/postgres,service_role=X/postgres}`; the table
   `{postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}`, and postgres owning each function and the table.
   Anything else: stop (the file would refuse with `VERSION_MISMATCH` and change nothing; it checks the owner itself,
   since its grant checks leave the owner's own entry out: CodeAnt round 4; the rollback refuses another owner with
   `ROLLBACK_DRIFT`). Every grant to `service_role` must be postgres's (the grantor after the `/` in the ACL): a grant
   service_role made itself is refused by name (`VERSION_MISMATCH ... made by service_role, not postgres`), since the
   rollback gives grants back as postgres (CodeAnt round 5 on #744; the record says `grantor: postgres`).
2. Apply the file. It records exactly what it revoked in `zella_migration_values`. Where `service_role` held SELECT
   WITH GRANT OPTION (`r*` in the ACL), it keeps SELECT and loses only the option, so it can't pass reads of the table on
   to another role (CodeAnt, round 3); the record says so (`select_grantable`).
3. Read only, after: each function `{postgres=X/postgres}`, the table `{postgres=arwdDxtm/postgres,service_role=r/postgres}`
   (`r`, never `r*`: the file checks the grant option too, not only the privilege names), the md5s unchanged.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_service_role_default_grants_rollback.sql ...` grants back
   exactly what the file recorded, WITH GRANT OPTION where the right had it (refuses with `ROLLBACK_DRIFT` if the grants or a function changed since).

Tests: `tests/service_role_default_grants/run.sh` (its fixture grants `service_role` first, as production has it).
Checked once by hand on a throwaway Postgres 17 cluster too (8 Dec 2026), where the table privileges include maintain:
apply, second apply, exact rollback twice, apply again.

## Dedicated receptionist (owner decision D-276, 9 Dec 2026)

Built in stacked pull requests (plan: `docs/superpowers/plans/2026-12-09-dedicated-receptionist.md`). Nothing here has
been applied, deployed or switched on; each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`).

1. **AI evaluation runner** (`AI-15`, Q10, built first). Apply `sql/zella_ai_eval_runner.sql` (needs
   `sql/zella_ai_eval_admin.sql`, applied). No edge function or web app change; the admin AI testing tab shows its runs
   with no change. Verify: `select public.zella_eval_rule_checks() is not null;` as the server key, and
   `select count(*) from public.ai_eval_runs where mode = 'harness';` returns 0. Running it on production
   (`web/scripts/ai-eval-run.mjs --business <id>`) reads that business's settings and stores one row: a separate approval.
   Rollback: `sql/rollback/zella_ai_eval_runner_rollback.sql` (refuses while a harness run is stored). Tests:
   `tests/ai_eval_runner/run.sh`, `node --test tests/ai_eval_runner/harness.test.mjs`.
2. **Assistant deletions in the queue** (spec §3.5, §4.3). Apply `sql/zella_provider_deletions_assistant.sql`, then at
   once `sql/zella_provider_deletions_assistant_validate.sql` (the scan, under a weaker lock). Read committed; each gives
   up after a 2 second lock wait, changing nothing. Nothing is queued or sent. Verify:
   `select string_agg(pg_get_constraintdef(oid) || ' ' || convalidated, ' | ') from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname like 'provider_deletions_%_check' and conname in ('provider_deletions_object_kind_check', 'provider_deletions_reason_check');`
   shows `assistant` and `orphan`, both true. Rollback newest first: the validate rollback, then the main rollback
   (refuses while any assistant or orphan deletion row exists, finished ones included). Tests: `tests/provider_deletions_assistant/run.sh`.
3. **Knowledge base cap** (spec §5.6, REQ-KNW-08). Apply `sql/zella_knowledge_cap.sql` (read committed; 3 second lock
   wait). The cap takes effect when this file is applied: the price list v11 is in production (applied 9 Dec 2026 with `zella_pricing_versions.sql`, migrations `zella_max_b2_part2` and `zella_max_b2_part3`), so a
   business on Core, Nova, Apex or Custom is capped from then on; any other tier or no plan has no cap. One more thing
   changes at once: staff can no longer approve a knowledge answer, or edit one that is approved or processing, even to
   shorten it (owner, admin or manager only; owner, 9 Dec 2026, "Owner/admin/manager only"); staff can still archive one. Apply it before the web app with `web/src/knowledgeRoles.js`: an older page
   offers staff "Add an answer", which the server then refuses. Before
   applying, read only: `select count(*) from public.business_members where role = 'staff' and status = 'active';`
   to know who that affects. Verify: `select public.zella_knowledge_limit(id) from public.businesses limit 5;` as the
   server key returns `plan`, `contract` or `custom_default` for a business on Core, Nova, Apex or Custom, `none`
   otherwise. The Knowledge base page's "Words used" comes with the screens step. Rollback:
   `sql/rollback/zella_knowledge_cap_rollback.sql`. Tests: `tests/knowledge_cap/run.sh`.
4. **Saved receptionist records and the switch** (spec §4.1, §4.2, §7.2). Apply `sql/zella_dedicated_receptionist.sql`
   (read committed; 3 second lock wait). It adds the server-only tables `business_assistants` and
   `business_assistant_events`, the settings `dedicated_receptionist_live` (false), `dedicated_receptionist_scope`
   (`{"mode":"pilot","business_ids":[]}`) and `assistant_sync_per_minute` (30), and the admin reads. Nothing writes the
   tables yet and nothing reads the switch on a call: no call, page or provider changes. `live_switch_catalog` is in
   production (`sql/zella_live_switches.sql`, applied 9 Dec 2026 in deploy batch B3), so the first apply lists the
   switch there (two people to turn it on, one to turn it off). On a fresh database without that table, the row is
   skipped; applying this file again after `sql/zella_live_switches.sql` adds it (safe twice). Verify:
   `select key, value from public.platform_settings where key in ('dedicated_receptionist_live', 'dedicated_receptionist_scope', 'assistant_sync_per_minute') order by key;`
   shows `30`, `false` and the empty pilot, `select sort from public.live_switch_catalog where key = 'dedicated_receptionist_live';` returns 180,
   and `select count(*) from public.business_assistants;` returns 0. Turning the
   switch on and setting the scope are separate owner steps (spec §7.3 steps 5 and 9). Rollback:
   `sql/rollback/zella_dedicated_receptionist_rollback.sql` (refuses while a row or event exists, or the switch is on).
   Tests: `tests/dedicated_receptionist/run.sh` (59 checks), `tests/tenant_isolation/suite/dedicated_receptionist_test.sql`.
5. **The sync queue** (spec §3, §4.4). **Do not turn `dedicated_receptionist_live` on with this file alone:** its desired
   hash includes today's date, so every saved assistant would update daily. Part 3
   (`sql/zella_dedicated_receptionist_calls.sql`) removes that; the switch waits for it. Apply `sql/zella_assistant_sync_queue.sql` after step 4 and after
   `sql/zella_provider_deletions_assistant.sql` (step 2; read committed; 3 second lock wait). It adds the server-only
   queue functions and six triggers (on `agent_config_versions`, `knowledge_items`, `businesses` (2),
   `business_deletion_requests` and `provider_deletions`); nothing existing is replaced. The triggers only write
   `business_assistants` for businesses in scope, and the scope is the empty pilot, so nothing changes for any business
   until the owner sets one. A business whose assistant is `active` can't be deleted (`ASSISTANT_ACTIVE`); none is.
   No schedule is created: the `assistant-sync` worker (a later pull request) is what calls claim, dispatch and result,
   and with `dedicated_receptionist_live` off dispatch answers `dry_run`, so nothing is sent. Verify:
   `select public.zella_assistant_sync_claim(20);` as the server key returns `[]`, and
   `select count(*) from public.business_assistants;` returns 0. Rollback:
   `sql/rollback/zella_assistant_sync_queue_rollback.sql` (exact; keeps every row). Tests:
   `tests/assistant_sync_queue/run.sh` (81 checks), `tests/tenant_isolation/suite/assistant_sync_queue_test.sql`.
6. **Calls use the saved assistant** (spec §3.3, §5.1, §5.2). Apply `sql/zella_dedicated_receptionist_calls.sql` after
   step 5 (read committed; **2 second** lock wait, since `assistant_deliveries` is written on every call: on a lock
   timeout nothing changed, run it again when calls are quiet). It builds on production's `zella_assistant_for_call`
   (`c53f11fc`, after `sql/zella_calls_at_same_time.sql`) and refuses any other version (`VERSION_MISMATCH`; `sql/zella_payment_stop_calls.sql` is held, and if
   it is applied first this file must be rebuilt on its version). Expand only: `assistant_deliveries` gains
   `delivery_mode` and `assistant_row` (check `NOT VALID`, no scan). With `dedicated_receptionist_live` off every call
   gets exactly today's answer and the same `config_hash`, now recorded `built`. Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure));` returns
   `957aceb4fca711201dcf5842f934770a`, and the next served delivery has `delivery_mode = 'built'`. Before the switch
   is ever turned on, the `voice-rules` edge function must learn the saved answer (`assistant_id` with `variables`,
   step 3's pull request) and the prompt change must pass the evaluation set (`AI-15`). Rollback:
   `sql/rollback/zella_dedicated_receptionist_calls_rollback.sql` (exact; keeps the two columns while calls recorded
   them). Tests: `tests/dedicated_receptionist_calls/run.sh` (44 checks; on a production-equal template until the deploy
   record reaches `sql/MANIFEST`),
   `tests/tenant_isolation/suite/dedicated_receptionist_calls_test.sql`.
7. **`voice-rules` learns the saved answer** (spec §5.1; step 3 part 1). Deploy `voice-rules` (owner's approval, one
   deploy, `REL-7`) any time after step 6; with `dedicated_receptionist_live` off nothing changes (the database gives
   no saved answer). Verify: the deployed version equals the reviewed source, and a test call's log line reads
   `assistant` (built) as before. Tests: `web/supabase/functions/voice-rules/logic_test.ts`.
   All background work in steps 7 to 12 is **event-based, with a 15-minute safety sweep** (owner direction, 9 Dec
   2026): marking work wakes the worker once per debounced moment (step 12); timers only catch retries, back-off and
   stuck sends, and call nothing when nothing is due.
8. **What the workers need from the database** (spec §3.5 to §3.7). Apply `sql/zella_assistant_sync_worker.sql` after
   step 5 (read committed; 3 second lock wait). It changes `zella_assistant_sync_claim` by one exact text replacement
   (part 2's `8fe09ee4` -> `064078dbbd8b2d8b1c3c1cfce5e414c2`, archived) and adds `zella_assistant_queue_orphans` and
   `zella_provider_deletion_assistant_check` (server only). Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_sync_claim(integer)'::regprocedure));` returns
   `064078dbbd8b2d8b1c3c1cfce5e414c2`. Rollback: `sql/rollback/zella_assistant_sync_worker_rollback.sql` (exact; keeps
   every queued row). Tests: `tests/assistant_sync_worker/run.sh` (44 checks),
   `tests/tenant_isolation/suite/assistant_sync_worker_test.sql`.
9. **Deploy `assistant-sync`** (owner's approval, one deploy, `REL-7`; `verify_jwt` off, the server key is compared in
   the function; secrets `VAPI_API_KEY` and `ZELLA_SERVER_SECRET_KEY` already exist for `provider-deletions`). Nothing
   is sent while `dedicated_receptionist_live` is off (the database answers `dry_run`). A harmless check (`REL-9`): a
   `GET` answers 405. It is woken by events, not polled: step 12 wires the wake and its safety net. No per-minute
   schedule exists or is wanted. Tests: `web/supabase/functions/assistant-sync/*_test.ts` (16) and the end-to-end cases
   in `tests/assistant_sync_worker/run.sh`.
10. **`provider-deletions` learns assistants** (spec §3.5). Deploy `provider-deletions` (owner's approval, one deploy,
   `REL-7`) after step 8: it calls `zella_provider_deletion_assistant_check`, and without step 8 that check can't be
   asked, so no assistant is deleted and the run answers 502 (`dispatch_failed`). How `provider-deletions` is woken is
   not changed by this work. Nothing is sent while `vapi_deletion_live` is off. Calls are
   unchanged. Tests: `web/supabase/functions/provider-deletions/handle_test.ts` (16) and
   `tests/provider_deletions_assistant_worker/run.sh`.
11. **Outgoing calls on the business's own assistant and number** (spec §5.4). Apply
   `sql/zella_dedicated_receptionist_outbound.sql` after step 6 (read committed; 3 second lock wait), then import the
   rebuilt `n8n/workflows/zella-outbound-calls.json` (its Plan node understands `mode: 'dedicated'` and holds). It
   builds on production's `zella_claim_callback_calls` (`6389cceb`) and `zella_claim_followup_calls` (`b5cfa7ee`) and
   refuses any other version. With `dedicated_receptionist_live` off every claim is exactly today's. Verify:
   `select md5(pg_get_functiondef('public.zella_claim_callback_calls(integer)'::regprocedure));` returns
   `d419da9af81ef16164afbc430f625d48` and `zella_claim_followup_calls(integer,text[])` returns
   `9b8bb557461beb30ee463b50401ec3eb`. **Do not have `calls_live` and `dedicated_receptionist_live` on together until the
   saved prompt's outgoing-call section has passed the evaluation set (`AI-15`, spec §7.3 step 10).** Rollback:
   `sql/rollback/zella_dedicated_receptionist_outbound_rollback.sql` (exact). Tests:
   `tests/dedicated_receptionist_outbound/run.sh` (30 checks), `tests/tenant_isolation/suite/dedicated_receptionist_outbound_test.sql`,
   `node n8n/test.mjs`.
12. **Event-based wake of `assistant-sync`, with a 15-minute safety sweep** (owner direction, 9 Dec 2026). Apply
   `sql/zella_assistant_sync_wake.sql` after step 8 (read committed; 3 second lock wait). `zella_assistant_mark_wanted`
   and `zella_assistant_mark_dirty` (part 2's `1e0d7b7d` and `0e63d89c` -> `f55da172` and `0f50335d`, archived) then
   call the function once per debounced moment (`net.http_post`, body `{ task: 'sync', not_before }`, the
   `X-Zella-Secret` made inside Vault as `zella_assistant_sync_secret`); the function answers 202 at once and runs at
   `not_before` (60 s after an edit, 10 s after a publish; a burst of edits makes one call). Nothing is called until
   the owner sets `assistant_sync_url` to the function's https address (owner's step). The safety net is two pg_cron
   jobs created **switched off**: `zella_assistant_sync_safety` (every 15 minutes: the slow sweep, then a call only
   when rows are due: retries, back-off, verifies, a send stuck 10 minutes) and `zella_assistant_sync_orphans` (daily
   03:17, only while `dedicated_receptionist_live` is on); turning each on is the owner's step. Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_mark_dirty(uuid,text)'::regprocedure));` returns
   `0f50335d915e9923e95710e0715a5ca5`. Rollback: `sql/rollback/zella_assistant_sync_wake_rollback.sql` (exact; removes
   the jobs, the secret, the address setting and the wake log). Tests: `tests/assistant_sync_wake/run.sh` (33 checks),
   `web/supabase/functions/assistant-sync/wake_test.ts`. Provider fact to confirm on the first real run: the edge
   runtime keeps a background task (`EdgeRuntime.waitUntil`) alive for up to 70 s after answering.
