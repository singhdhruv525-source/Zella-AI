#!/usr/bin/env bash
# The payment stop on the renewal date with automatic payment off (owner decisions D-137 as changed by D-218, D-136,
# D-142, D-153; restated by the owner 20 Dec 2026; rebuilt from #691 on production's state),
# sql/zella_payment_stop_renewal.sql: the one check zella_payment_stop also answers stopped (reason renewal_unpaid, since
# the renewal moment) for a Stripe subscription with automatic payment off (collection_method send_invoice) whose renewal
# moment has passed without the renewal checkout completed (completing it moves current_period_end). Automatic payment
# on is unchanged: it stops only when the charge fails (D-142). The file refuses (CHECKOUT_MISSING) until the renewal
# checkout's entry point exists (no stop without a way back); this suite then stands one in, a stub, to test the rest.
# BEFORE=1 runs the same checks with a file that changes nothing, to show they fail without the change.
# Checks: before (the defect: not stopped); refuses repeatable read; applies, twice; off and past the renewal: stopped at
# once (active and renewal_due), not before the renewal moment; on, a mode not reported yet, cancelling at period end,
# trial, suspended_dispute, a non-Stripe subscription: not stopped; auto pay on stops only on the failed charge (G-04);
# paying moves the period: not stopped at once; past_due and paused_nonpayment unchanged; enforced only while the switch
# is on; the record (dry run, reason renewal_unpaid); the notice job finds the business and says the bill is unpaid, not
# that a payment failed, once per stop; zella_payment_stop_state gives the reason to members; server only; rollback
# (exact; a record with the new reason keeps the wider check), twice, applies again; drift refused both ways.
# Auto pay turned back on while paused keeps the stop until the renewal is paid (D-153); turned on before the renewal
# moment it is the charge window (D-142).
# D-210 (sql/zella_payment_stop_packs.sql): while paused, renewal_unpaid and past_due, the owner's pack purchase is refused
# PAYMENT_REQUIRED (nothing left behind) and auto reload buys nothing (counted); a repeat of an earlier purchase answers it; another business unaffected; switch off a counted dry run;
# paying ends it; grants unchanged; exact rollback, twice; drift refused both ways.
# AI-12: with a write or a call's read held open on payment_stop_events or subscriptions, the file and its rollback
# each give up with a lock timeout within 2 to 4 seconds, changing nothing (lock waits read pg_locks, no sleeps). Both
# rollbacks refuse (ROLLBACK_ARCHIVE_MISSING) when the archive table itself is missing while their functions are
# installed, and succeed without it when nothing of theirs is.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zpb_stop_renewal_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_stop_renewal_tpl_$$_$RANDOM}
# The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740): a database that already exists is refused, a name another run holds is refused (tests/lib/build_live.sh
# refuses any other build of a claimed name), and only what this run made is dropped, by its OID, in the library's
# rename-then-drop step; a lost claim session, a failed drop or a failed fingerprint fails the run (CodeAnt on #679:
# no harness keeps its own drop)
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_renewal zella_renewal_checkout   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
# the billing chain to sql/zella_stripe_owner_pay.sql first: only its customer.subscription.updated handler records Stripe's
# collection_method, which this file reads (CodeAnt on #691); then the payment stop files R12a, R12d and R12e
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_admin_plans_page zella_pricing_v11 zella_locations zella_location_reservations zella_location_pilot zella_location_lifecycle \
  zella_location_go_live zella_location_book_anyway zella_location_time_zone zella_location_screens zella_location_close_choices \
  zella_location_numbers zella_location_emails zella_location_number_billing zella_plan_limits_closed zella_email_intents_one_queue \
  zella_billing_email_fixes zella_stripe_embedded_checkout zella_stripe_owner_pay zella_extra_line_money_rules \
  zella_payment_stop zella_payment_stop_automations zella_payment_stop_notice
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { zclaim_fail "the template's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_payment_stop_renewal.sql"; RB="$REPO/sql/rollback/zella_payment_stop_renewal_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
# Lock proofs (AI-12; CodeAnt on #679): a session with a run-unique application name holds its locks in an open
# transaction, fed through a FIFO so it stays open without any sleep; every wait reads pg_locks after
# pg_stat_clear_snapshot(), only for this run's own application names, for 20 seconds at most
. "$REPO/tests/lib/lock_proof.sh"   # lk_begin, lk_end, lk_seen, the cleanup, and the switch checks (#682)
lk_kill() {   # this run's own sessions of the given application names
  q "select count(pg_terminate_backend(pid)) from pg_stat_activity where application_name in ($(printf "'%s'," "$@" | sed 's/,$//'))" > /dev/null; }
lk_try() {   # file: its output, run with a 20 second cap, then the seconds it took
  local t0=$SECONDS out; out=$(PGAPPNAME=$LK_RUN timeout 20 "${P[@]}" -f "$1" 2>&1); echo "$out"; echo "took $((SECONDS - t0))"; }
lk_quick() { [[ "$(tail -1 <<< "$1")" =~ ^took\ [0-4]$ ]]; }   # gave up within about 2 to 4 seconds (the files wait 2)
stop() { q "select coalesce(public.zella_payment_stop('$1') ->> '$2', '')"; }
note() { srv "select public.zella_payment_stop_note('$1', '$2') ->> 'enforced'"; }
rec() { q "select coalesce((select mode || '|' || reason || '|' || to_char(stop_since, 'YYYYMMDDHH24MI') from public.payment_stop_events where business_id = '$1'), 'none')"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
fp() { q "select md5(string_agg(x, '|' order by x)) from (
    select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop(uuid)'),
      to_regprocedure('public.zella_payment_stop_notify_due(integer)'), to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select coalesce(array_to_string(p.proacl, ','), '') from pg_proc p where p.oid in (to_regprocedure('public.zella_payment_stop(uuid)'),
      to_regprocedure('public.zella_payment_stop_notify_due(integer)'), to_regprocedure('public.zella_payment_stop_state(uuid)'))
    union all select conname || pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.payment_stop_events'::regclass
    union all select indexname || indexdef from pg_indexes where tablename = 'subscriptions'
    union all select 'archive:' || signature || definition_md5 from public.zella_function_archive where migration = 'zella_payment_stop_renewal') s"; }
mk() { q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$1', '$2', (select id from public.industries where slug = 'beauty-salon'), 'active', '+1512555$3', 'America/Chicago')" > /dev/null; }
sub() { # business, status, provider, collection_method ('' = not reported), period end (from now), [cancel at period end]
  local m='{}'; [ -n "$4" ] && m="{\"collection_method\":\"$4\"}"; [ -n "${6:-}" ] && m="{\"collection_method\":\"$4\",\"cancel_at_period_end\":true}"
  q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', '$2', nullif('$3', ''), case when '$3' = 'stripe' then 'sub_' || left('$1', 8) || right('$1', 4) end,
             now() + interval '$5' - interval '30 days', now() + interval '$5', '$m'::jsonb)" > /dev/null || bad "sub $1"
}
B2=ca000000-0000-0000-0000-0000000000e2; B3=ca000000-0000-0000-0000-0000000000e3; B4=ca000000-0000-0000-0000-0000000000e4
B5=ca000000-0000-0000-0000-0000000000e5; B6=ca000000-0000-0000-0000-0000000000e6; B7=ca000000-0000-0000-0000-0000000000e7
B8=ca000000-0000-0000-0000-0000000000e8; B9=ca000000-0000-0000-0000-0000000000e9
mk $B2 'Test Two Salon' 0112; mk $B3 'Test Three Salon' 0113; mk $B4 'Test Four Salon' 0114; mk $B5 'Test Five Salon' 0115
mk $B6 'Test Six Salon' 0116; mk $B7 'Test Seven Salon' 0117; mk $B8 'Test Eight Salon' 0118; mk $B9 'Test Nine Salon' 0119
sub "$A" active stripe send_invoice '-10 minutes'           # off, renewal passed, unpaid
sub "$B" active stripe charge_automatically '-10 minutes'   # on, renewal passed (Stripe is charging)
sub "$C" active stripe send_invoice '2 days'                # off, renewal not yet
sub "$S" active stripe '' '-10 minutes'                     # mode not reported yet (Checkout charges automatically)
sub "$B2" renewal_due stripe send_invoice '-1 hour'         # off, marked renewal due by the old daily job
sub "$B3" active stripe send_invoice '-1 hour' cancel       # off, cancelling at period end
sub "$B4" trial stripe send_invoice '-1 hour'
sub "$B5" suspended_dispute stripe send_invoice '-1 hour'
sub "$B6" active '' send_invoice '-1 hour'                  # not a Stripe subscription
q "insert into public.subscriptions (business_id, status, past_due_since) values ('$B7', 'past_due', now() - interval '1 hour'), ('$B8', 'paused_nonpayment', now() - interval '6 days')" > /dev/null
OWN=${U}8; STF=ca000000-0000-0000-0000-000000000010
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$STF', 'stf@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active'), ('$A', '$STF', 'staff', 'active')" > /dev/null
switch false
as_member() { "${P[@]}" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\": \"$1\", \"role\": \"authenticated\"}', false)" -c "$2" 2>&1 | grep -v '^CONTEXT\|^PL/pgSQL\|^SQL ' | tail -1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/'; }

if ! zown_now; then
# ---- before: the defect (D-137)
[ "$(stop "$A" stopped)" = false ] && ok "before: auto pay off, renewal passed, not renewed: not stopped (the defect)" || bad "before $(stop "$A" stopped)"
[ -f "$F" ] || { bad "sql/zella_payment_stop_renewal.sql does not exist yet"; finish; exit 1; }
FP0=$(fp)
# owner, 20 Dec 2026: no stop without a way back. Until the renewal checkout (D-217, D-218) is applied, the file refuses
# (CHECKOUT_MISSING), changing nothing; then a stub stands in for the checkout's entry point for the rest of the suite
[ "$(q "select to_regprocedure('public.zella_owner_renewal_checkout(uuid)') is null")" = t ] || bad "the checkout's entry point is already there"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *CHECKOUT_MISSING* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses while the renewal checkout is missing (CHECKOUT_MISSING), changing nothing" || bad "checkout gate: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "create function public.zella_owner_renewal_checkout(uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null || bad "checkout stub"
# the entry point alone isn't enough: the stop reads the checkouts (D-327), so the file still refuses without their table
[[ "$("${P[@]}" -f "$F" 2>&1)" == *CHECKOUT_MISSING* ]] && [ "$(fp)" = "$FP0" ] && ok "refuses while the checkouts' table is missing too (D-327)" || bad "table gate: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# a stand in for sql/zella_renewal_checkout.sql's table: only the columns the stop reads
q "create table public.renewal_checkouts (id uuid primary key default gen_random_uuid(), subscription_id uuid not null, status text not null,
     period_start timestamptz not null, period_end timestamptz not null)" > /dev/null || bad "checkouts stub"
# CodeAnt on #691 (P1): the stop reads collection_method, which only the owner-pay handler records. With an older handler
# (the one owner-pay archived) the file refuses, changing nothing, so auto pay off can't silently never stop
CSU='public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'
CSU_DEF=$(q "select pg_get_functiondef('$CSU'::regprocedure)")
q "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_stripe_owner_pay' and signature = '$CSU'); end \$\$" > /dev/null || bad "old handler"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*zella_stripe_owner_pay* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses while the subscription handler does not record collection_method (apply owner-pay first), changing nothing" || bad "handler prerequisite: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# CodeAnt round 2 on #691: only an exact handler version that writes it counts, never the text in a comment
q "do \$\$ begin execute replace((select definition from public.zella_function_archive where migration = 'zella_stripe_owner_pay' and signature = '$CSU'), 'AS \$function\$', 'AS \$function\$ /* ''collection_method'' is only mentioned here */'); end \$\$" > /dev/null || bad "comment handler"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*zella_stripe_owner_pay* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "a handler that only mentions collection_method (in a comment) is refused too: exact versions only" || bad "comment handler accepted"
q "$CSU_DEF" > /dev/null || bad "handler put back"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$FP0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
# AI-12 (CodeAnt on #691): the file's ALTER takes ACCESS EXCLUSIVE on payment_stop_events (calls to a stopped business
# write it) and each CREATE INDEX takes SHARE on subscriptions (Stripe's webhooks write it). With a write held open on
# either table, the file gives up with a lock timeout within 4 seconds (never queued, holding up every later call or write
# behind it), changing nothing
LK_RUN=zpr_ddl_$ZCLAIM_DB; LK_EV=zpr_events_$ZCLAIM_DB; LK_SUB=zpr_subs_$ZCLAIM_DB; LK_GATE=zpr_gate_$ZCLAIM_DB
NARC() { q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_renewal'"; }
lk_case() {   # name, application name, statements held open, relation, lock mode it must hold, file, fingerprint before
  local held out
  lk_begin "$2" "$3"
  held=$(lk_seen "$2" "l.granted and l.relation = '$4'::regclass and l.mode = '$5'")
  out=$(lk_try "$6"); lk_end rollback; lk_kill "$2" "$LK_RUN"
  [ "$held" = t ] && [[ "$out" == *"lock timeout"* ]] && lk_quick "$out" && [ "$(fp)" = "$7" ] && ok "$1" \
    || bad "lock wait ($1): held $held; $(grep -m1 ERROR <<< "$out") $(tail -1 <<< "$out"); fingerprint $([ "$(fp)" = "$7" ] && echo same || echo changed)"; }
NA0=$(NARC)
lk_case "with a write held open on payment_stop_events, the file gives up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  "$LK_EV" "lock table public.payment_stop_events in row exclusive mode;" public.payment_stop_events RowExclusiveLock "$F" "$FP0"
lk_case "with a write held open on subscriptions, the file's CREATE INDEX gives up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  "$LK_SUB" "update public.subscriptions set updated_at = updated_at where business_id = '$A';" public.subscriptions RowExclusiveLock "$F" "$FP0"
[ "$(NARC)" = "$NA0" ] || bad "lock waits left archived copies: $(NARC)"
# CodeAnt on #691 (P3): an archive row of this file already there that is not the live original (a stale or changed
# copy) is refused, never kept by ON CONFLICT DO NOTHING for the rollback to restore the wrong text; nothing changes
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_payment_stop_renewal', 'public.zella_payment_stop(uuid)', 'stale copy', md5('stale copy'))" > /dev/null || bad "stale row"
FPS=$(fp); OUT=$("${P[@]}" -f "$F" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*archive*zella_payment_stop_renewal* ]] && [ "$(fp)" = "$FPS" ] \
  && ok "an archived copy already there that is not the live original: refused (VERSION_MISMATCH), changing nothing" || bad "stale archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_renewal' and definition = 'stale copy'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$FP0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
FP1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again, changing nothing (DB-2)" || bad "second apply"
# CodeAnt on #691 (P3): a re-run checks the archived originals the rollback restores: one whose text changed, or one
# gone, is refused (VERSION_MISMATCH), changing nothing, never applied over silently
ARCT() { q "select string_agg(signature || md5(definition) || definition_md5, ',' order by signature) from public.zella_function_archive where migration in ('zella_payment_stop_renewal', 'zpr_hidden')"; }
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop_state(uuid)'" > /dev/null
AT=$(ARCT); OUT=$("${P[@]}" -f "$F" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_payment_stop_state*archived* ]] && [ "$(fp)" = "$FP1" ] && [ "$(ARCT)" = "$AT" ] \
  && ok "re-run with an archived original whose text changed: refused (VERSION_MISMATCH), changing nothing" || bad "changed archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop_state(uuid)'" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('x') where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop(uuid)'" > /dev/null
FPD=$(fp); OUT=$("${P[@]}" -f "$F" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_payment_stop\(uuid\)*archived* ]] && [ "$(fp)" = "$FPD" ] \
  && ok "re-run with an archived original whose stored md5 changed: refused (VERSION_MISMATCH), changing nothing" || bad "changed archive md5 accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop(uuid)'" > /dev/null
q "update public.zella_function_archive set migration = 'zpr_hidden' where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop_notify_due(integer)'" > /dev/null
FPM=$(fp); OUT=$("${P[@]}" -f "$F" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_payment_stop_notify_due*archived* ]] && [ "$(fp)" = "$FPM" ] \
  && ok "re-run with an archived original gone: refused (VERSION_MISMATCH), changing nothing (never re-archives this file's own version)" || bad "missing archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set migration = 'zella_payment_stop_renewal' where migration = 'zpr_hidden'" > /dev/null
[ "$(fp)" = "$FP1" ] || bad "archive not put back: $(fp)"
# AI-12: the rollback's reason check (ACCESS EXCLUSIVE on payment_stop_events, no renewal_unpaid record yet) and its
# DROP INDEX (ACCESS EXCLUSIVE on subscriptions, which every call's gate reads through zella_payment_stop) each give up
# with a lock timeout within 4 seconds while a call's read or a write is held open, changing nothing
lk_case "with a write held open on payment_stop_events, the rollback gives up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  "$LK_EV" "lock table public.payment_stop_events in row exclusive mode;" public.payment_stop_events RowExclusiveLock "$RB" "$FP1"
lk_case "with a call's read of subscriptions held open (the gate's zella_payment_stop), the rollback's DROP INDEX gives up with a lock timeout within 4 seconds, changing nothing (AI-12)" \
  "$LK_GATE" "select public.zella_payment_stop('$A') is not null;" public.subscriptions AccessShareLock "$RB" "$FP1"
fi

# ---- the check (D-137)
[ "$(stop "$A" stopped)/$(stop "$A" reason)/$(stop "$A" enforced)" = "true/renewal_unpaid/false" ] \
  && ok "auto pay off, renewal passed, bill unpaid: stopped at once (renewal_unpaid); a dry run while the switch is off" || bad "A $(stop "$A" reason)"
[ "$(q "select (public.zella_payment_stop('$A') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$A'")" = t ] \
  && ok "since is the renewal moment" || bad "since"
[ "$(stop "$B2" stopped)/$(stop "$B2" reason)" = "true/renewal_unpaid" ] && ok "the same when the old daily job marked it renewal_due" || bad "B2"
[ "$(stop "$C" stopped)" = false ] && ok "auto pay off before the renewal moment: not stopped (the early bill can be paid then, D-138)" || bad "C"
[ "$(stop "$B" stopped)" = false ] && ok "auto pay on, renewal passed: not stopped while Stripe charges (D-136, D-142)" || bad "B"
[ "$(stop "$S" stopped)" = false ] && ok "a mode Stripe hasn't reported yet is auto pay on: not stopped" || bad "S"
[ "$(stop "$B3" stopped)/$(stop "$B4" stopped)/$(stop "$B5" stopped)/$(stop "$B6" stopped)" = "false/false/false/false" ] \
  && ok "cancelling at period end, trial, suspended_dispute and a non-Stripe subscription: not stopped by this rule" || bad "others"
[ "$(stop "$B7" reason)/$(stop "$B8" reason)/$(stop "$B9" stopped)" = "past_due/paused_nonpayment/false" ] && ok "past_due and paused_nonpayment unchanged; no subscription not stopped" || bad "old reasons"
[ "$(stop "$B" reason)" = "" ] && ok "no reason when not stopped" || bad "reason"

# ---- G-04 / D-142: auto pay on stops on the failed charge, never at the renewal moment
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$B'" > /dev/null
[ "$(stop "$B" stopped)/$(stop "$B" reason)" = "true/past_due" ] && ok "auto pay on: the stop starts when the charge fails (invoice.payment_failed makes it past_due), D-142" || bad "B failed"
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$B'" > /dev/null

# ---- the record and the switch
[ "$(note "$A" calls)" = false ] && [[ "$(rec "$A")" == dry_run\|renewal_unpaid\|* ]] && ok "the record: a dry run with reason renewal_unpaid" || bad "record $(rec "$A")"
switch true
[ "$(stop "$A" enforced)/$(stop "$C" enforced)" = "true/false" ] && ok "enforced only while payment_stop_live is on, and only for the stopped business" || bad "enforced"
[ "$(as_member "$OWN" "select public.zella_payment_stop_state('$A') ->> 'reason'")" = renewal_unpaid ] \
  && [ "$(as_member "$STF" "select public.zella_payment_stop_state('$A') ->> 'paused'")" = true ] && ok "zella_payment_stop_state gives an owner the reason, staff the pause" || bad "state"
# D-152: staff (and managers and viewers) see the pause, never its reason, renewal_unpaid included
[ "$(as_member "$STF" "select coalesce(public.zella_payment_stop_state('$A') ->> 'reason', 'none')")" = none ] && ok "staff get no reason (D-152)" || bad "staff reason: $(as_member "$STF" "select public.zella_payment_stop_state('$A') ->> 'reason'")"
[ "$(as_member "$OWN" "select public.zella_payment_stop_state('$B') ->> 'paused'")" = NOT_ALLOWED ] && ok "another business's state is refused (TEN-3)" || bad "state cross"

# ---- the notice job
N=$(srv "select public.zella_payment_stop_notify_due(50)")
T=$(q "select title || ' ' || coalesce(body, '') from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped' and user_id = '$OWN'")
[ -n "$T" ] && [[ "$T" == *"renewal wasn't paid"* ]] && [[ "$T" == *"Renew your plan"* ]] && [[ "$T" != *"payment failed"* ]] && [[ "$T" != *bill* ]] \
  && ok "the notice job finds the unrenewed plan and says the renewal wasn't paid: never that a payment failed, never a bill (D-218)" || bad "notice: $T ($N)"
[ "$(q "select page_key from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped' and user_id = '$OWN'")" = settings/billing/renew ] \
  && [ "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped' and user_id = '$OWN' and title || coalesce(body, '') ~* 'bill[^i]'")" = 0 ] \
  && ok "the owner's notification opens the renewal checkout (settings/billing/renew)" || bad "notice link $(q "select page_key from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped' and user_id = '$OWN'")"
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$A' and mode = 'sent' and stop_since = (select current_period_end from public.subscriptions where business_id = '$A')")" = 1 ] \
  && ok "one notice for this stop, keyed on the renewal moment" || bad "notice row"
C1=$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped'")
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'payment_stopped'")" = "$C1" ] && ok "never told twice for the same stop (AUT-3)" || bad "twice"
[ "$(q "select count(*) from public.payment_stop_notices where business_id in ('$B', '$C', '$S', '$B3', '$B4', '$B5', '$B6')")" = 0 ] && ok "nobody else is told" || bad "others told"
T7=$(q "select title from public.staff_notifications where business_id = '$B7' and kind = 'payment_stopped' limit 1")
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B7'")" = 1 ] && ok "a failed payment is still found by the job" || bad "B7 $T7"

# ---- the batch isn't filled by rows the one check rejects (cancelling at period end), CodeAnt nitpick
B10=ca000000-0000-0000-0000-0000000000ea; mk $B10 'Test Ten Salon' 0120
sub "$B10" active stripe send_invoice '-5 minutes'
q "insert into public.business_members (business_id, user_id, role, status) values ('$B10', '$OWN', 'owner', 'active')" > /dev/null
srv "select public.zella_payment_stop_notify_due(1)" > /dev/null
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")" = 1 ] \
  && ok "with a batch of 1, a cancelling row the check rejects doesn't hold back a newer unpaid renewal" || bad "starved"
# ---- Stripe later marks the unpaid renewal past due: the same stop, never a second "payment failed" notice (NN-11)
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$B10'" > /dev/null
[ "$(stop "$B10" reason)" = renewal_unpaid ] && [ "$(q "select (public.zella_payment_stop('$B10') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$B10'")" = t ] \
  && ok "auto pay off, the unpaid renewal turned past_due by Stripe: still renewal_unpaid since the renewal moment" || bad "B10 $(stop "$B10" reason)"
# CodeAnt on #891: 7 days on, the old daily job moves that past_due subscription to grace_period. It is the same unpaid
# renewal, so it keeps renewal_unpaid since the renewal moment, as past_due does; turning to past_due since it went past
# due would change the stop's reason and start mid-stop and send a second, "payment failed" notice (NN-11)
NG0=$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")
# (it went past due after the renewal moment, as it does when the renewal isn't paid: past_due_since after the period end)
q "update public.subscriptions set status = 'grace_period', past_due_since = current_period_end + interval '1 minute' where business_id = '$B10'" > /dev/null
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(stop "$B10" stopped)/$(stop "$B10" reason)" = "true/renewal_unpaid" ] \
  && [ "$(q "select (public.zella_payment_stop('$B10') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$B10'")" = t ] \
  && [ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")" = "$NG0" ] \
  && ok "the unpaid renewal moved on to grace_period by the old daily job: still renewal_unpaid since the renewal moment, no second notice" \
  || bad "B10 grace_period $(stop "$B10" reason) notices $NG0/$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$B10'" > /dev/null
# CodeAnt on #891 (second pass): auto pay off, but it went past due INSIDE the period (past_due_since before the period
# end, a charge of something else that failed): a past_due stop that started then. When the period end then passes it
# stays past_due since it went past due; reclassifying it as renewal_unpaid would change its reason and start mid-stop
BI=ca000000-0000-0000-0000-0000000000f9; mk $BI 'Test Inside Salon' 0195
sub "$BI" past_due stripe send_invoice '-1 day'
q "update public.subscriptions set past_due_since = current_period_end - interval '2 days' where business_id = '$BI'" > /dev/null
[ "$(stop "$BI" stopped)/$(stop "$BI" reason)" = "true/past_due" ] \
  && [ "$(q "select (public.zella_payment_stop('$BI') ->> 'since')::timestamptz = past_due_since from public.subscriptions where business_id = '$BI'")" = t ] \
  && ok "auto pay off, past due inside the period: after the period end it stays past_due since it went past due (never reclassified mid-stop)" \
  || bad "inside the period: $(stop "$BI" reason)"
q "update public.subscriptions set status = 'grace_period' where business_id = '$BI'" > /dev/null
[ "$(stop "$BI" reason)" = past_due ] && ok "and moved on to grace_period: still past_due" || bad "inside grace: $(stop "$BI" reason)"
# CodeAnt on #891 (third pass): the notice job picks its candidates with the same rule, so once that stop is told it is
# never picked again (a candidate start the check doesn't give would be picked every run, taking a place in the batch)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BI', '$OWN', 'owner', 'active')" > /dev/null
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
BN=ca000000-0000-0000-0000-0000000000f8; mk $BN 'Test Newer Salon' 0194
sub "$BN" past_due stripe charge_automatically '20 days'
q "update public.subscriptions set past_due_since = now() where business_id = '$BN'" > /dev/null
srv "select public.zella_payment_stop_notify_due(1)" > /dev/null
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$BI'")/$(q "select count(*) from public.payment_stop_notices where business_id = '$BN'")" = "1/1" ] \
  && ok "the notice job: a stop past due inside the period, once told, never takes a place in a later batch (one notice, the next business told)" \
  || bad "notice candidate: BI $(q "select count(*) from public.payment_stop_notices where business_id = '$BI'") BN $(q "select count(*) from public.payment_stop_notices where business_id = '$BN'")"
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.staff_notifications where business_id = '$B10' and kind = 'payment_stopped'")/$(q "select count(*) from public.staff_notifications where business_id = '$B10' and title like '%payment failed%'")" = "1/0" ] \
  && [ "$(q "select count(*) from public.payment_stop_notices where business_id = '$B10'")" = 1 ] && ok "no second notice, and never 'payment failed', for that stop" || bad "B10 second notice"
q "update public.subscriptions set status = 'past_due', past_due_since = now(), current_period_end = now() + interval '20 days' where business_id = '$B10'" > /dev/null
[ "$(stop "$B10" reason)" = past_due ] && ok "auto pay off, a bill past due inside the period (not the renewal): past_due as before" || bad "B10 mid $(stop "$B10" reason)"
# ---- D-327 (owner, 20 Dec 2026): a paid renewal checkout covering now is a paid renewal, even before Stripe's period
# moves (its event can be late); a waiting, failed or ended one is not
SA=$(q "select id from public.subscriptions where business_id = '$A'")
if zown_now; then   # the real table, a whole checkout (part 1 has a stand in with only the columns the stop reads)
  q "insert into public.renewal_checkouts (business_id, subscription_id, kind, tier, billing_interval, amount_minor, plan_amount_minor, status, period_start, period_end, idempotency_key, consent_sha256)
     values ('$A', '$SA', 'resume', 'nova', 'monthly', 49900, 49900, 'pending', now() - interval '10 minutes', now() + interval '30 days', 'stop-seed-0001', repeat('0', 64))" > /dev/null || bad "checkout seed"
else
  q "insert into public.renewal_checkouts (subscription_id, status, period_start, period_end) values ('$SA', 'pending', now() - interval '10 minutes', now() + interval '30 days')" > /dev/null
fi
[ "$(stop "$A" reason)" = renewal_unpaid ] && ok "a renewal checkout not paid yet: still stopped" || bad "pending checkout $(stop "$A" reason)"
q "update public.renewal_checkouts set status = 'paid', period_start = now() - interval '40 days', period_end = now() - interval '10 minutes' where subscription_id = '$SA'" > /dev/null
[ "$(stop "$A" reason)" = renewal_unpaid ] && ok "a paid checkout whose period has ended: still stopped" || bad "ended checkout $(stop "$A" reason)"
q "update public.renewal_checkouts set status = 'paid', period_start = now() - interval '10 minutes', period_end = now() + interval '30 days' where subscription_id = '$SA'" > /dev/null
[ "$(stop "$A" stopped)" = false ] && ok "a paid checkout covering now, Stripe's period not moved yet: not stopped (D-327)" || bad "paid checkout $(stop "$A")"
# in every branch (CodeAnt on #904): Stripe's past_due arriving late, inside the old period or after it, or the old
# policy's grace_period or paused_nonpayment, never stops a business whose covering checkout is paid
SAVE=$(q "select status || '|' || coalesce(past_due_since::text, '') from public.subscriptions where business_id = '$A'")
for st in "past_due|now() - interval '3 days'" "past_due|now() - interval '1 minute'" "grace_period|now() - interval '8 days'" "paused_nonpayment|now() - interval '2 days'"; do
  q "update public.subscriptions set status = '${st%%|*}', past_due_since = ${st#*|} where business_id = '$A'" > /dev/null
  [ "$(stop "$A" stopped)" = false ] && ok "a paid checkout covering now, Stripe says ${st%%|*} (since ${st#*|}): not stopped (D-327)" || bad "paid checkout, ${st%%|*}: $(stop "$A")"
done
q "update public.subscriptions set status = '${SAVE%%|*}', past_due_since = nullif('${SAVE#*|}', '')::timestamptz where business_id = '$A'" > /dev/null
q "delete from public.renewal_checkouts where subscription_id = '$SA'" > /dev/null
[ "$(stop "$A" reason)" = renewal_unpaid ] && ok "without it, the same unpaid renewal is stopped again" || bad "after delete $(stop "$A" reason)"
# ---- renewing ends it at once (the completed checkout moves the period)
q "update public.subscriptions set current_period_start = current_period_end, current_period_end = current_period_end + interval '30 days' where business_id = '$A'" > /dev/null
[ "$(stop "$A" stopped)" = false ] && ok "renewed: the period moves and the stop ends at once (D-136, D-218)" || bad "paid"

# ---- server only
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_payment_stop('$A')" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run the check (SEC-7)" || bad "auth"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_notify_due(1)" 2>&1)" == *"permission denied"* ]] && ok "a signed out caller can't run the job" || bad "anon"

# ---- end to end: Stripe's customer.subscription.updated, through the real handler, turns auto pay off, and the stop
# follows it (CodeAnt on #691: the checks above seed collection_method directly)
BE=ca000000-0000-0000-0000-0000000000fe; mk $BE 'Test Event Salon' 0199
q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
   values ('$BE', 'active', 'stripe', 'sub_test_event', now() - interval '30 days', now() - interval '10 minutes', '{}'::jsonb)" 2>&1 | grep -m1 ERROR && bad "e2e subscription"
SID=$(q "select external_subscription_id from public.subscriptions where business_id = '$BE'")
q "select public.zella_stripe_link_add('$SID', 'subscription', '$BE', false, 'checkout', null, null)" > /dev/null || bad "link"
[ "$(stop "$BE" stopped)" = false ] && ok "end to end: auto pay not reported yet, renewal passed: not stopped" || bad "e2e before: $(q "select public.zella_payment_stop('$BE')::text || ' ' || (select status || ' ' || coalesce(past_due_since::text, '-') || ' ' || metadata::text from public.subscriptions where business_id = '$BE')")"
R=$(q "select public.zella_stripe_on_customer_subscription_updated(jsonb_populate_record(null::public.billing_events, jsonb_build_object('event_created_at', now())),
       jsonb_build_object('id', '$SID', 'status', 'active', 'collection_method', 'send_invoice', 'days_until_due', 3, 'cancel_at_period_end', false, 'items', jsonb_build_object('data', '[]'::jsonb)))")
[ "$(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BE'")/$(stop "$BE" reason)" = "send_invoice/renewal_unpaid" ] \
  && ok "end to end: the handler records auto pay off from Stripe's event, and the stop follows it (renewal_unpaid)" || bad "e2e: $R / $(stop "$BE" reason)"
# D-153 and BIL-6 (lead 2's check, 6 Dec 2026): the owner turning auto pay back on while paused never lifts the stop by
# itself. Stripe's open renewal invoice keeps its own collection method and is not charged by the switch, so service
# stays stopped until that renewal is paid (paying it moves the period). Through the real owner function and the real
# customer.subscription.updated handler.
AO=ca000000-0000-0000-0000-0000000000fd
q "insert into auth.users (id, email, invited_at) values ('$AO', 'autopayown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$BE', '$AO', 'owner', 'active');
   update public.platform_settings set value = 'true'::jsonb where key = 'payments_live';
   update public.subscriptions set metadata = metadata || '{\"default_payment_method\":\"pm_test_autopay\"}', card_checked_pm = 'pm_test_autopay', card_checked_at = now()
    where business_id = '$BE'" > /dev/null || bad "autopay setup"
AP=$("${P[@]}" -c "select set_config('request.jwt.claims', '{\"sub\": \"$AO\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', false)" \
       -c "select public.zella_owner_autopay_set('$BE', true, 'autopay-key-0001') ->> 'desired'" 2>&1 | tail -1)
q "select public.zella_stripe_on_customer_subscription_updated(jsonb_populate_record(null::public.billing_events, jsonb_build_object('event_created_at', now())),
     jsonb_build_object('id', '$SID', 'status', 'active', 'collection_method', 'charge_automatically', 'cancel_at_period_end', false, 'items', jsonb_build_object('data', '[]'::jsonb)))" > /dev/null
[ "$(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BE'")" = charge_automatically ] \
  && [ "$(stop "$BE" stopped)/$(stop "$BE" reason)" = "true/renewal_unpaid" ] \
  && [ "$(q "select (public.zella_payment_stop('$BE') ->> 'since')::timestamptz = current_period_end from public.subscriptions where business_id = '$BE'")" = t ] \
  && ok "auto pay turned back on while paused (Stripe confirmed): still stopped, renewal_unpaid since the renewal moment, until the renewal is paid (D-153, BIL-6)" \
  || bad "autopay on lifted the stop: set=$AP mode=$(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BE'") stop=$(stop "$BE" stopped)/$(stop "$BE" reason)"
N0=$(q "select count(*) from public.payment_stop_notices where business_id = '$BE'")
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$BE'")" -ge 1 ] && ok "the notice job still finds that business" || bad "notice after autopay on ($N0)"
# auto pay turned on BEFORE the renewal moment is ordinary auto pay: Stripe's charge window, not stopped (D-142)
q "update public.audit_logs set created_at = (select current_period_end - interval '1 day' from public.subscriptions where business_id = '$BE')
    where business_id = '$BE' and action = 'billing.autopay_changed'" > /dev/null
[ "$(stop "$BE" stopped)" = false ] && ok "auto pay turned on before the renewal moment: Stripe's charge window, not stopped (D-142)" || bad "on before renewal: $(stop "$BE" reason)"
q "update public.audit_logs set created_at = now() where business_id = '$BE' and action = 'billing.autopay_changed'" > /dev/null
# paying the renewal moves the period and ends the stop at once
q "update public.subscriptions set current_period_start = current_period_end, current_period_end = current_period_end + interval '30 days' where business_id = '$BE'" > /dev/null
[ "$(stop "$BE" stopped)" = false ] && ok "the renewal paid: the stop ends at once, auto pay now on" || bad "paid after autopay on"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payments_live'" > /dev/null
# tenant specialist (6 Dec 2026): another business's audit row naming this subscription never counts. Auto pay on, in
# Stripe's charge window, its own audit clean: not stopped, even with B's row that names its subscription
BX=ca000000-0000-0000-0000-0000000000fa; mk $BX 'Test Window Salon' 0196
sub "$BX" active stripe charge_automatically '-10 minutes'
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   select '$B', null, 'billing.autopay_changed', 'subscription', s.id, '{\"autopay\": true}'::jsonb from public.subscriptions s where s.business_id = '$BX'" > /dev/null || bad "foreign audit seed"
[ "$(stop "$BX" stopped)" = false ] && ok "another business's audit row naming this subscription changes nothing (TEN-3): charge window, not stopped" || bad "foreign audit: $(stop "$BX" reason)"
# CodeAnt on #671 (P1): the daily zella_apply_payment_policy job (production) moves a past_due subscription to
# grace_period after 7 days, still unpaid. It stays stopped (reason past_due, since it went past due), and the notice
# job finds it
BG=ca000000-0000-0000-0000-0000000000fb; mk $BG 'Test Grace Salon' 0197
q "insert into public.subscriptions (business_id, status, past_due_since, current_period_end) values ('$BG', 'grace_period', now() - interval '8 days', now() + interval '20 days')" > /dev/null
[ "$(stop "$BG" stopped)/$(stop "$BG" reason)" = "true/past_due" ] \
  && [ "$(q "select (public.zella_payment_stop('$BG') ->> 'since')::timestamptz = past_due_since from public.subscriptions where business_id = '$BG'")" = t ] \
  && ok "grace_period (moved there by the old daily job, still unpaid): stopped, reason past_due, since it went past due" || bad "grace_period: $(stop "$BG" stopped)/$(stop "$BG" reason)"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BG', '$OWN', 'owner', 'active')" > /dev/null
srv "select public.zella_payment_stop_notify_due(50)" > /dev/null
[ "$(q "select count(*) from public.payment_stop_notices where business_id = '$BG'")" = 1 ] && ok "the notice job finds a grace_period stop" || bad "grace_period notice"
# CodeAnt on #691 (P2): a subscription cancelling at period end is never reclassified as renewal_unpaid, also once Stripe
# marks it past due: it keeps its past_due stop and start
BC=ca000000-0000-0000-0000-0000000000fc; mk $BC 'Test Cancel Salon' 0198
sub "$BC" past_due stripe send_invoice '-1 hour' cancel
q "update public.subscriptions set past_due_since = now() - interval '5 minutes' where business_id = '$BC'" > /dev/null
[ "$(stop "$BC" stopped)/$(stop "$BC" reason)" = "true/past_due" ] \
  && [ "$(q "select (public.zella_payment_stop('$BC') ->> 'since')::timestamptz = past_due_since from public.subscriptions where business_id = '$BC'")" = t ] \
  && ok "cancelling at period end and past due: stays past_due with its own start, never renewal_unpaid" || bad "cancel past_due: $(stop "$BC" reason)"

# ---- D-210: no pack purchase or auto reload while paused, renewal_unpaid included (sql/zella_payment_stop_packs.sql).
# The old check refused a pack only when the subscription was not 'active', so with auto pay off an unpaid renewal
# (still 'active') could buy one, or have auto reload buy one, whenever a billing period was open (backend check G, 5 Dec)
PF="$REPO/sql/zella_payment_stop_packs.sql"; PRB="$REPO/sql/rollback/zella_payment_stop_packs_rollback.sql"
BP=ca000000-0000-0000-0000-0000000000f1; BQ=ca000000-0000-0000-0000-0000000000f3; PO=ca000000-0000-0000-0000-0000000000f2
mk $BP 'Test Pack Salon' 0191; mk $BQ 'Test Paid Salon' 0193
q "insert into auth.users (id, email, invited_at) values ('$PO', 'packown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$BP', '$PO', 'owner', 'active'), ('$BQ', '$PO', 'owner', 'active')" > /dev/null
sub "$BP" active stripe send_invoice '-10 minutes'   # auto pay off, renewal passed, bill unpaid: renewal_unpaid
sub "$BQ" active stripe send_invoice '20 days'       # paid up: not stopped
for b in $BP $BQ; do   # a saved card and a period open now (as the renewal hour in the new period, D-201), so a purchase reaches Stripe's queue
  q "update public.subscriptions set metadata = metadata || '{\"default_payment_method\":\"pm_test_pack\"}' where business_id = '$b'" > /dev/null
  q "select public.zella_stripe_link_add('cus_test_' || right('$b', 4), 'customer', '$b', false, 'checkout', null, null)" > /dev/null || bad "customer $b"
  q "with p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails, team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings, effective_from, idempotency_key, values_hash)
       values ('$b', 1, 'base', 'monthly', 29900, 0, 'USD', 500, 200, 200, 3, 1, 1, array['en'], false, 20, '{}', '{}', '[]', now() - interval '40 days', 'plan-key-' || right('$b', 4), md5('$b')) returning id)
     insert into public.billing_periods (business_id, subscription_id, business_plan_id, period_start, period_end)
     select '$b', s.id, p.id, now() - interval '1 hour', now() + interval '29 days' from public.subscriptions s, p where s.business_id = '$b';
     insert into public.auto_reload_settings (business_id, resource, enabled, threshold, pack_code, monthly_cap_cents) values ('$b', 'minutes', true, 50, 'minutes_100', 100000)" > /dev/null || bad "pack setup $b"
done
q "update public.platform_settings set value = 'true'::jsonb where key = 'payments_live'" > /dev/null
buy() { "${P[@]}" -c "select set_config('request.jwt.claims', '{\"sub\": \"$PO\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', false)" \
          -c "select public.zella_owner_pack_buy('$1', 'minutes_100', '$2') ->> 'status'" 2>&1 | grep -v '^CONTEXT\|^PL/pgSQL\|^SQL \|^ ' | tail -1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/'; }
reload() { srv "select coalesce(public.zella_billing_maybe_reload('$1', 'minutes')::text, 'none')"; }
packs() { q "select count(*) || '/' || (select count(*) from public.billing_outbox where business_id = '$1' and local_kind = 'pack') from public.pack_purchases where business_id = '$1'"; }
cnt() { q "select coalesce((select counts #>> '{$2,$3}' from public.payment_stop_events where business_id = '$1'), '0')"; }
pfp() { q "select md5(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure)) || md5(pg_get_functiondef('public.zella_billing_maybe_reload(uuid,text)'::regprocedure))
           || coalesce((select string_agg(signature || definition_md5, ',' order by signature) from public.zella_function_archive where migration = 'zella_payment_stop_packs'), '')"; }
switch true
q "begin; select public.zella_payment_stop('$BP'); rollback" > /dev/null
[ "$(stop "$BP" reason)/$(stop "$BP" enforced)" = "renewal_unpaid/true" ] && ok "packs: the business is paused (renewal_unpaid, enforced)" || bad "packs setup $(stop "$BP" reason)"
if ! zown_now; then
# sql/zella_payment_stop_packs.sql is applied on production since 21 Dec 2026 (sql/MANIFEST, #907), so the build holds it:
# its own exact rollback takes the database back to the state before it (refused on any drift), so every check below
# runs on the state the file was written for, unchanged; when the build does not hold it, nothing is rolled back
if [ -n "$(q "select 1 from public.zella_function_archive where migration = 'zella_payment_stop_packs' limit 1")" ]; then
  switch false   # the rollback refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON), as a real rollback would
  "${P[@]}" -f "$PRB" > /dev/null 2>&1 \
    && [ -z "$(q "select 1 from public.zella_function_archive where migration = 'zella_payment_stop_packs' limit 1")" ] \
    && ok "(set up) packs is applied in the build (sql/MANIFEST): its exact rollback returns to the state before it" \
    || { bad "(set up) packs rollback to the state before it: $("${P[@]}" -f "$PRB" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
  switch true
fi
# the defect, in a transaction rolled back: the paused owner's purchase and an auto reload both queue a Stripe charge
[ "$(q "begin; select set_config('request.jwt.claims', '{\"sub\": \"$PO\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', true);
        select public.zella_owner_pack_buy('$BP', 'minutes_100', 'packs-before-0001') ->> 'status'; rollback" | grep -v '^{' | tail -1)" = pending ] \
  && ok "before: a paused (renewal_unpaid) owner's pack purchase goes to Stripe's queue (the defect, D-210)" || bad "before buy"
[ "$(q "begin; set local role service_role; select (public.zella_billing_maybe_reload('$BP', 'minutes') is not null)::text; rollback")" = true ] \
  && ok "before: auto reload buys a pack for the paused business (the defect)" || bad "before reload"
[ -f "$PF" ] || { bad "sql/zella_payment_stop_packs.sql does not exist yet"; finish; exit 1; }
PFP0=$(pfp)
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$PF" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(pfp)" = "$PFP0" ] \
  && ok "packs: refuses to run at repeatable read, changing nothing" || bad "packs isolation"
# CodeAnt on #691 (P3): an archive row already there that is not the live original is refused, changing nothing
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   values ('zella_payment_stop_packs', 'public.zella_owner_pack_buy(uuid,text,text)', 'stale copy', md5('stale copy'))" > /dev/null || bad "packs stale row"
PFS=$(pfp); OUT=$("${P[@]}" -f "$PF" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*archive*zella_payment_stop_packs* ]] && [ "$(pfp)" = "$PFS" ] \
  && ok "packs: an archived copy already there that is not the live original: refused (VERSION_MISMATCH), changing nothing" || bad "packs stale archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_packs' and definition = 'stale copy'" > /dev/null
"${P[@]}" -f "$PF" > /dev/null 2>&1 && [ "$(pfp)" != "$PFP0" ] && ok "packs: applies" || { bad "packs apply: $("${P[@]}" -f "$PF" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
PFP1=$(pfp)
"${P[@]}" -f "$PF" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP1" ] && ok "packs: applies again, changing nothing (DB-2)" || bad "packs second apply"
# CodeAnt on #691 (P3): a re-run checks the archived originals: one whose text or stored md5 changed, or one gone, is
# refused (VERSION_MISMATCH), changing nothing
PART() { q "select string_agg(signature || md5(definition) || definition_md5, ',' order by signature) from public.zella_function_archive where migration in ('zella_payment_stop_packs', 'zpp_hidden')"; }
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_payment_stop_packs' and signature = 'public.zella_billing_maybe_reload(uuid,text)'" > /dev/null
PT=$(PART); OUT=$("${P[@]}" -f "$PF" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_billing_maybe_reload*archived* ]] && [ "$(pfp)" = "$PFP1" ] && [ "$(PART)" = "$PT" ] \
  && ok "packs: re-run with an archived original whose text changed: refused (VERSION_MISMATCH), changing nothing" || bad "packs changed archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_payment_stop_packs' and signature = 'public.zella_billing_maybe_reload(uuid,text)'" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('x') where migration = 'zella_payment_stop_packs' and signature = 'public.zella_owner_pack_buy(uuid,text,text)'" > /dev/null
PFD=$(pfp); OUT=$("${P[@]}" -f "$PF" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_owner_pack_buy*archived* ]] && [ "$(pfp)" = "$PFD" ] \
  && ok "packs: re-run with an archived original whose stored md5 changed: refused (VERSION_MISMATCH), changing nothing" || bad "packs changed archive md5 accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_payment_stop_packs' and signature = 'public.zella_owner_pack_buy(uuid,text,text)'" > /dev/null
q "update public.zella_function_archive set migration = 'zpp_hidden' where migration = 'zella_payment_stop_packs' and signature = 'public.zella_billing_maybe_reload(uuid,text)'" > /dev/null
PFM=$(pfp); OUT=$("${P[@]}" -f "$PF" 2>&1)
[[ "$OUT" == *VERSION_MISMATCH*zella_billing_maybe_reload*archived* ]] && [ "$(pfp)" = "$PFM" ] \
  && ok "packs: re-run with an archived original gone: refused (VERSION_MISMATCH), changing nothing" || bad "packs missing archive accepted: $(grep -m1 ERROR <<< "$OUT")"
q "update public.zella_function_archive set migration = 'zella_payment_stop_packs' where migration = 'zpp_hidden'" > /dev/null
[ "$(pfp)" = "$PFP1" ] || bad "packs archive not put back: $(pfp)"
fi
W0=$(cnt "$BP" stopped writes); A0=$(cnt "$BP" stopped automations)
[ "$(buy "$BP" packs-key-0001)/$(packs "$BP")" = "PAYMENT_REQUIRED/0/0" ] && ok "paused (renewal_unpaid): the pack purchase is refused PAYMENT_REQUIRED, nothing recorded or queued for Stripe (D-210)" || bad "buy paused $(buy "$BP" packs-key-0001) $(packs "$BP")"
# a refusal raises, so its own count rolls back with it
[ "$(cnt "$BP" stopped writes)" = "$W0" ] && ok "the refused purchase leaves nothing behind (its count rolls back with it)" || bad "buy count $(cnt "$BP" stopped writes)"
[ "$(reload "$BP")/$(packs "$BP")" = "none/0/0" ] && [ "$(cnt "$BP" stopped automations)" = "$((A0 + 1))" ] \
  && [[ "$(rec "$BP")" == stopped\|renewal_unpaid\|* ]] && ok "paused: auto reload buys nothing and is counted (automations, the record shows the stop)" || bad "reload paused $(reload "$BP") $(packs "$BP")"
[ "$(buy "$BQ" packs-key-0002)/$(packs "$BQ")" = "pending/1/1" ] && ok "another business, paid up, buys a pack as before while the stop is on (TEN-3)" || bad "BQ buy $(buy "$BQ" packs-key-0002)"
q "update public.allowance_buckets set used = granted where business_id = '$BQ' and resource = 'minutes'" > /dev/null
q "update public.pack_purchases set status = 'failed' where business_id = '$BQ'" > /dev/null   # the bought pack settled, so a reload may queue
[ "$(reload "$BQ")" != none ] && ok "its auto reload still buys as before" || bad "BQ reload"
# past_due (a failed charge, auto pay on) while enforced: refused for the stop, before NO_ACTIVE_PLAN
q "update public.subscriptions set status = 'past_due', past_due_since = now(), current_period_end = now() + interval '20 days', metadata = metadata - 'collection_method' where business_id = '$BP'" > /dev/null
[ "$(stop "$BP" reason)/$(buy "$BP" packs-key-0003)" = "past_due/PAYMENT_REQUIRED" ] && ok "past_due while enforced: PAYMENT_REQUIRED too" || bad "past_due buy $(buy "$BP" packs-key-0003)"
q "update public.subscriptions set status = 'active', past_due_since = null, current_period_end = now() - interval '10 minutes', metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BP'" > /dev/null
# the switch off: a dry run, counted, nothing refused (D-125)
switch false
D0=$(cnt "$BP" dry_run writes)
[ "$(buy "$BP" packs-key-0004)/$(packs "$BP")" = "pending/1/1" ] && [ "$(cnt "$BP" dry_run writes)" = "$((D0 + 1))" ] \
  && ok "switch off: the purchase goes ahead as before and is counted as a dry run (D-125)" || bad "dry run buy $(buy "$BP" packs-key-0004) $(cnt "$BP" dry_run writes)"
switch true
[ "$(buy "$BP" packs-key-0004)/$(packs "$BP")" = "pending/1/1" ] && ok "switch on again: a repeat of the purchase made before answers with that purchase, never a second one (BIL-3)" || bad "replay $(buy "$BP" packs-key-0004)"
q "update public.pack_purchases set status = 'failed' where business_id = '$BP'" > /dev/null   # that purchase settled
[ "$(buy "$BP" packs-key-0007)/$(packs "$BP")" = "PAYMENT_REQUIRED/1/1" ] && ok "switch on again: a new purchase is refused" || bad "on again $(buy "$BP" packs-key-0007)"
# paying ends it at once: the renewal grant moves the period
q "update public.subscriptions set current_period_start = current_period_end, current_period_end = current_period_end + interval '30 days' where business_id = '$BP'" > /dev/null
[ "$(stop "$BP" stopped)/$(buy "$BP" packs-key-0005)/$(packs "$BP")" = "false/pending/2/2" ] && ok "paid: packs can be bought again at once" || bad "paid buy $(buy "$BP" packs-key-0005)"
# who can call: unchanged
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_owner_pack_buy('$BP', 'minutes_100', 'packs-key-0006')" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_billing_maybe_reload('$BP', 'minutes')" 2>&1)" == *"permission denied"* ]] \
  && ok "the three argument purchase and auto reload stay server only (SEC-7)" || bad "packs grants"
# A request to turn the switch on that expires while a rollback waits for its locks no longer blocks it (the rule #679
# set, c970b775). The rollback's transaction starts, then waits for the schema change lock (held here, seen in pg_locks
# after pg_stat_clear_snapshot()); a request is made that expires a second later, after that start, and once it has
# expired (an SQL loop on clock_timestamp(), no sleep) the lock is released. Judged by now() (the transaction's start)
# it would still be waiting and refuse ROLLBACK_REQUEST_WAITING; by clock_timestamp() it has expired, so the rollback
# runs. $1 the rollback file, $2 a run-unique tag. Sets RQ to held/waited/exit (run in this shell, never in $(...), so
# the lock helpers' counters carry on); the output is in $LK_DIR/rq_$2.out.
expired_request_rollback() {
  local hold=zph_rqhold_$2_$ZCLAIM_DB run=zph_rqrun_$2_$ZCLAIM_DB h w rc=0 pid
  lk_begin "$hold" "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
  h=$(lk_seen "$hold" "l.granted and l.locktype = 'advisory'")
  PGAPPNAME=$run "${P[@]}" -f "$1" > "$LK_DIR/rq_$2.out" 2>&1 & pid=$!
  w=$(lk_seen "$run" "not l.granted and l.locktype = 'advisory'")
  q "insert into public.live_switch_requests (switch_key, reason, requested_by, expires_at)
     values ('payment_stop_live', 'expiring request $2', '${U}1', clock_timestamp() + interval '1 second')" > /dev/null || bad "request $2"
  q "do \$\$ begin loop exit when clock_timestamp() > (select expires_at from public.live_switch_requests where reason = 'expiring request $2'); end loop; end \$\$" > /dev/null
  lk_end commit; wait "$pid" || rc=$?
  q "update public.live_switch_requests set status = 'expired' where reason = 'expiring request $2'" > /dev/null
  RQ="$h/$w/$rc"; }
if zown_now; then finish; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"; fi   # production now: only what the file does is checked
# rollback
[[ "$("${P[@]}" -f "$PRB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(pfp)" = "$PFP1" ] && ok "packs rollback refuses while the stop is switched on, changing nothing" || bad "packs rollback on"
switch false
expired_request_rollback "$PRB" packs
[ "$RQ" = "t/t/0" ] && [ "$(pfp)" = "$PFP0" ] \
  && ok "packs rollback: a request that expires while it waits for its locks no longer blocks it (clock_timestamp, not the transaction's start)" \
  || bad "packs expired while waiting: held/waited/exit $RQ, $(grep -m1 ERROR "$LK_DIR/rq_packs.out") $(pfp)"
"${P[@]}" -f "$PF" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP1" ] || bad "(set up) packs apply again after the expired-request check"
# the race found in #682 (CodeAnt on #679): the switch's row is read FOR SHARE, so a direct update that would turn the
# stop on waits for the rollback, which gives up after 2 seconds (tests/lib/lock_proof.sh; held on zella_function_archive)
SR=$(ps_switch_row "$PRB" "zph_pk_$ZCLAIM_DB" pfp "$PFP1")
[ "$SR" = ok ] && ok "packs rollback: an update of the switch's row waits for it (the row is read FOR SHARE); it gives up after 2 seconds, changing nothing" \
  || bad "packs switch row during the rollback: $SR"
"${P[@]}" -f "$PRB" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP0" ] && ok "packs rollback restores both functions exactly (DB-4)" || bad "packs rollback exact"
"${P[@]}" -f "$PRB" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP0" ] && ok "packs rollback again changes nothing" || bad "packs rollback twice"
"${P[@]}" -f "$PF" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP1" ] && ok "packs applies again after the rollback" || bad "packs reapply"
# an archived text runs only when it is the paired original, whole (its stored md5 and the md5 of its definition both
# the version it was made from); a changed archived definition is refused, and a missing one is ROLLBACK_ARCHIVE_MISSING
PARC() { q "select string_agg(signature || md5(definition), ',' order by signature) from public.zella_function_archive where migration = 'zella_payment_stop_packs'"; }
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_payment_stop_packs' and signature = 'public.zella_billing_maybe_reload(uuid,text)'" > /dev/null
PA=$(PARC)
[[ "$("${P[@]}" -f "$PRB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(pfp)" = "$PFP1" ] && [ "$(PARC)" = "$PA" ] \
  && ok "packs rollback refuses an archived definition that is not the version it was made from, changing nothing" || bad "packs changed archive: $(pfp)"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_payment_stop_packs' and signature = 'public.zella_billing_maybe_reload(uuid,text)'" > /dev/null
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_packs' and signature = 'public.zella_owner_pack_buy(uuid,text,text)'" > /dev/null
[[ "$("${P[@]}" -f "$PRB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(q "select md5(pg_get_functiondef('public.zella_billing_maybe_reload(uuid,text)'::regprocedure))")" = "${PFP1:32:32}" ] \
  && ok "packs rollback refuses when an archived original is missing (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "packs archive missing"
q "update public.zella_function_archive set migration = 'zella_payment_stop_packs' where migration = 'zpl2_hidden'" > /dev/null
# CodeAnt on #691 (P3): the archive table itself missing while this file's functions are installed: refused
# (ROLLBACK_ARCHIVE_MISSING), never a quiet success that leaves the refusals in place
q "alter table public.zella_function_archive rename to zpl2_hidden_archive" > /dev/null
PAM=$("${P[@]}" -f "$PRB" 2>&1)
q "alter table public.zpl2_hidden_archive rename to zella_function_archive" > /dev/null
[[ "$PAM" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(pfp)" = "$PFP1" ] \
  && ok "packs rollback refuses when the archive table itself is missing while its functions are installed (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "packs archive table missing: $(grep -m1 ERROR <<< "$PAM") $(pfp)"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
PFD=$(pfp)
[[ "$("${P[@]}" -f "$PRB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(pfp)" = "$PFD" ] && ok "packs rollback refuses a changed function, changing nothing" || bad "packs drift rollback"
[[ "$("${P[@]}" -f "$PF" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(pfp)" = "$PFD" ] && ok "packs apply refuses a changed function, changing nothing (DB-3)" || bad "packs drift apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure), 'begin  ', 'begin'); end \$\$" > /dev/null
"${P[@]}" -f "$PRB" > /dev/null 2>&1 && [ "$(pfp)" = "$PFP0" ] && ok "packs rolled back for the rest of the suite" || bad "packs final rollback"
# with the functions at their earlier versions and no archive table it is already rolled back: it succeeds, changing nothing
q "alter table public.zella_function_archive rename to zpl2_hidden_archive" > /dev/null
PAM=$("${P[@]}" -f "$PRB" 2>&1); PAMRC=$?
q "alter table public.zpl2_hidden_archive rename to zella_function_archive" > /dev/null
[ "$PAMRC" = 0 ] && [ "$(pfp)" = "$PFP0" ] && ok "packs rollback with no archive table and nothing of its own installed: succeeds, changing nothing" || bad "packs no archive, rolled back: $PAMRC $(grep -m1 ERROR <<< "$PAM")"
# CodeAnt on #891: with no archive table, a function that is neither this file's result nor a version it was made from
# (changed by hand) is ROLLBACK_DRIFT, as with the archive there, never a quiet success
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
q "alter table public.zella_function_archive rename to zpl2_hidden_archive" > /dev/null
PAD=$("${P[@]}" -f "$PRB" 2>&1)
q "alter table public.zpl2_hidden_archive rename to zella_function_archive" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure), 'begin  ', 'begin'); end \$\$" > /dev/null
[[ "$PAD" == *ROLLBACK_DRIFT* ]] && [ "$(pfp)" = "$PFP0" ] && ok "packs rollback with no archive table and a function changed by hand: ROLLBACK_DRIFT, changing nothing" || bad "packs no archive, drift: $(grep -m1 ERROR <<< "$PAD")"
switch true

# ---- rollback
switch false
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fp); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fp)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
FPRQ=$(fp)
expired_request_rollback "$RB" renewal
[ "$RQ" = "t/t/0" ] && [ "$(fp)" != "$FPRQ" ] && [ "$(stop "$B2" stopped)" = false ] \
  && ok "rollback: a request that expires while it waits for its locks no longer blocks it (clock_timestamp, not the transaction's start)" \
  || bad "expired while waiting: held/waited/exit $RQ, $(grep -m1 ERROR "$LK_DIR/rq_renewal.out")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FPRQ" ] || bad "(set up) apply again after the expired-request check"
# the race found in #682 (CodeAnt on #679): the same switch row check (tests/lib/lock_proof.sh)
SR=$(ps_switch_row "$RB" "zph_rn_$ZCLAIM_DB" fp "$FPRQ")
[ "$SR" = ok ] && ok "rollback: an update of the switch's row waits for it (the row is read FOR SHARE); it gives up after 2 seconds, changing nothing" \
  || bad "switch row during the rollback: $SR"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(stop "$B2" stopped)" = false ] && [ "$(q "select count(*) from public.payment_stop_events where reason = 'renewal_unpaid'")" -ge 1 ] \
  && [[ "$(q "select pg_get_constraintdef(oid) from pg_constraint where conname = 'payment_stop_events_reason_check'")" == *renewal_unpaid* ]] \
  && ok "rollback with renewal_unpaid records: the functions go back, the records and the wider check are kept (DB-4)" || bad "rollback with rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again over that" || bad "reapply 1"
q "delete from public.payment_stop_events where reason = 'renewal_unpaid'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback restores the state before exactly (DB-4)" || bad "rollback exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback again changes nothing" || bad "rollback twice"
# with no archive table and nothing of this file's installed it is already rolled back: it succeeds, changing nothing
# (never a compile error on the archive's row type)
q "alter table public.zella_function_archive rename to zpl2_hidden_archive" > /dev/null
RAM=$("${P[@]}" -f "$RB" 2>&1); RAMRC=$?
q "alter table public.zpl2_hidden_archive rename to zella_function_archive" > /dev/null
[ "$RAMRC" = 0 ] && [ "$(fp)" = "$FP0" ] && ok "rollback with no archive table and nothing of its own installed: succeeds, changing nothing" || bad "rb no archive, rolled back: $RAMRC $(grep -m1 ERROR <<< "$RAM")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$FP1" ] && ok "applies again after the rollback" || bad "reapply 2"
# the archived functions missing while this file's are installed: the rollback refuses before changing anything (the
# pattern CodeAnt found on #682)
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_renewal'" > /dev/null
FPH=$(fp)
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(fp)" = "$FPH" ] && ok "rollback refuses when the archived functions are missing (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rb archive missing"
q "update public.zella_function_archive set migration = 'zella_payment_stop_renewal' where migration = 'zpl2_hidden'" > /dev/null
# the archive table itself missing while this file's functions are installed: refused (ROLLBACK_ARCHIVE_MISSING), never
# a compile error or a quiet success
q "alter table public.zella_function_archive rename to zpl2_hidden_archive" > /dev/null
RAM=$("${P[@]}" -f "$RB" 2>&1)
q "alter table public.zpl2_hidden_archive rename to zella_function_archive" > /dev/null
[[ "$RAM" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(fp)" = "$FP1" ] \
  && ok "rollback refuses when the archive table itself is missing while its functions are installed (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rb archive table missing: $(grep -m1 ERROR <<< "$RAM") $(fp)"
# an archived text runs only when it is the paired original, whole: a changed archived definition, or a changed stored
# md5, is refused before anything is restored or deleted
RARC() { q "select string_agg(signature || md5(definition) || definition_md5, ',' order by signature) from public.zella_function_archive where migration = 'zella_payment_stop_renewal'"; }
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop_notify_due(integer)'" > /dev/null
FPT=$(fp); RA=$(RARC)
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(fp)" = "$FPT" ] && [ "$(RARC)" = "$RA" ] \
  && ok "rollback refuses an archived definition that is not the earlier version, whole, changing nothing" || bad "rb changed archived definition"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop_notify_due(integer)'" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('another') where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop(uuid)'" > /dev/null
FPT=$(fp); RA=$(RARC)
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(fp)" = "$FPT" ] && [ "$(RARC)" = "$RA" ] \
  && ok "rollback refuses an archived copy whose stored md5 is not the earlier version, changing nothing" || bad "rb changed archived md5"
q "update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_payment_stop_renewal' and signature = 'public.zella_payment_stop(uuid)'" > /dev/null
# CodeAnt on #691 (P2): one of the three functions missing: the rollback refuses before restoring the others or
# deleting the archive that holds the copy needed to recover it
q "alter function public.zella_payment_stop_state(uuid) rename to zpl2_hidden_state" > /dev/null
ARC=$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_renewal'")
PSM=$(q "select md5(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure))")
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*zella_payment_stop_state* ]] && [ "$ARC" = 3 ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_renewal'")" = 3 ] \
  && [ "$(q "select md5(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure))")" = "$PSM" ] \
  && ok "rollback refuses when one of its functions is missing, keeping the archive and changing nothing" || bad "rb function missing"
q "alter function public.zpl2_hidden_state(uuid) rename to zella_payment_stop_state" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
FPD=$(fp)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$FPD" ] && ok "apply refuses a changed function, changing nothing (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$FPD" ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
# the database and template go in the name claim's cleanup, by OID
finish; ZCLAIM_STATUS=$?
zown_again || ZCLAIM_STATUS=1
exit "$ZCLAIM_STATUS"
