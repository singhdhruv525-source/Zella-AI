#!/usr/bin/env bash
# The failed payment stop: no add-on pack purchase and no auto reload while a business is paused for non-payment
# (owner decision D-210, 5 Dec 2026; the owner's go-ahead to build this part on its own, 20 Dec 2026),
# sql/zella_payment_stop_packs.sql, rebuilt from #691 on production's state. The owner's purchase and auto reload ask the
# one check, zella_payment_stop, instead of only the subscription's status, so every reason of the stop is covered:
# past_due here, and renewal_unpaid (the subscription stays 'active') once sql/zella_payment_stop_renewal.sql is applied
# (tests/payment_stop_renewal covers that). Checks: before (the stop is not asked); refuses repeatable read; an archived
# copy that isn't the live original refused; applies, twice; paused: the purchase is refused PAYMENT_REQUIRED (nothing
# left behind) and auto reload buys nothing (counted); another business unaffected; the switch off refuses nothing for
# the stop; paying ends it; grants unchanged; re-runs with a changed or missing archive refused; exact rollback, twice,
# refused while the switch is on, an expired request no longer blocks it, the switch's row; drift refused both ways.
# BEFORE=1 runs the same checks with a file that changes nothing, to show they fail without the change.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zpb_stop_packs_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_stop_packs_tpl_$$_$RANDOM}
# The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740): a database that already exists is refused, a name another run holds is refused (tests/lib/build_live.sh
# refuses any other build of a claimed name), and only what this run made is dropped, by its OID, in the library's
# rename-then-drop step; a lost claim session, a failed drop or a failed fingerprint fails the run (CodeAnt on #679:
# no harness keeps its own drop)
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_packs   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
# production is enough: zella_payment_stop and zella_payment_stop_note (R12a) and the purchase and reload functions are applied
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { zclaim_fail "the template's OID was not recorded"; exit 1; }
PF="$REPO/sql/zella_payment_stop_packs.sql"; PRB="$REPO/sql/rollback/zella_payment_stop_packs_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then PF=$(mktemp); printf 'begin;\ncommit;\n' > "$PF"; fi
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
mk() { q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$1', '$2', (select id from public.industries where slug = 'beauty-salon'), 'active', '+1512555$3', 'America/Chicago')" > /dev/null; }
sub() { # business, status, provider, collection_method ('' = not reported), period end (from now), [cancel at period end]
  local m='{}'; [ -n "$4" ] && m="{\"collection_method\":\"$4\"}"; [ -n "${6:-}" ] && m="{\"collection_method\":\"$4\",\"cancel_at_period_end\":true}"
  q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', '$2', nullif('$3', ''), case when '$3' = 'stripe' then 'sub_' || left('$1', 8) || right('$1', 4) end,
             now() + interval '$5' - interval '30 days', now() + interval '$5', '$m'::jsonb)" > /dev/null || bad "sub $1"
}
# ---- D-210: no pack purchase or auto reload while paused (sql/zella_payment_stop_packs.sql). The old check refused a
# pack only when the subscription was not 'active'; this asks the one check instead, so every reason of the stop is covered
# (past_due here; renewal_unpaid once sql/zella_payment_stop_renewal.sql is applied, tested in tests/payment_stop_renewal)
BP=ca000000-0000-0000-0000-0000000000f1; BQ=ca000000-0000-0000-0000-0000000000f3; PO=ca000000-0000-0000-0000-0000000000f2
mk $BP 'Test Pack Salon' 0191; mk $BQ 'Test Paid Salon' 0193
q "insert into auth.users (id, email, invited_at) values ('$PO', 'packown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$BP', '$PO', 'owner', 'active'), ('$BQ', '$PO', 'owner', 'active')" > /dev/null
sub "$BP" active stripe charge_automatically '20 days'   # paused below: a failed charge (past_due)
sub "$BQ" active stripe charge_automatically '20 days'   # paid up: not stopped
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
# past_due: the failed charge still leaves the subscription 'past_due', but a reload or purchase path that only looked at
# status 'active' is the gap this file closes for every reason; set it here as the stop the purchase must ask about
q "update public.subscriptions set status = 'past_due', past_due_since = now() - interval '5 minutes' where business_id = '$BP'" > /dev/null
switch true
[ "$(stop "$BP" reason)/$(stop "$BP" enforced)" = "past_due/true" ] && ok "packs: the business is paused (past_due, enforced)" || bad "packs setup $(stop "$BP" reason)"
if ! zown_now; then
# before: the purchase is refused only as NO_ACTIVE_PLAN (status not 'active'), never asking the stop, so nothing is
# counted against it; with the renewal stop (renewal_unpaid keeps the subscription 'active') that was the gap (D-210)
W0=$(cnt "$BP" stopped writes); A0=$(cnt "$BP" stopped automations)
[ "$(buy "$BP" packs-before-0001)/$(packs "$BP")/$(cnt "$BP" stopped writes)" = "NO_ACTIVE_PLAN/0/0/$W0" ] \
  && ok "before: a paused owner's purchase is refused only as NO_ACTIVE_PLAN, the stop not asked" || bad "before buy $(buy "$BP" packs-before-0001)"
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
[ "$(buy "$BP" packs-key-0001)/$(packs "$BP")" = "PAYMENT_REQUIRED/0/0" ] && ok "paused (past_due): the pack purchase is refused PAYMENT_REQUIRED, asking the one check, nothing recorded or queued for Stripe (D-210)" || bad "buy paused $(buy "$BP" packs-key-0001) $(packs "$BP")"
# a refusal raises, so its own count rolls back with it
[ "$(cnt "$BP" stopped writes)" = "$W0" ] && ok "the refused purchase leaves nothing behind (its count rolls back with it)" || bad "buy count $(cnt "$BP" stopped writes)"
# auto reload: a past_due subscription already returns before the new check (status not 'active'), so nothing is bought
# and nothing counted; the renewal stop, where it stays 'active', is counted (tests/payment_stop_renewal)
[ "$(reload "$BP")/$(packs "$BP")" = "none/0/0" ] && ok "paused: auto reload buys nothing" || bad "reload paused $(reload "$BP") $(packs "$BP")"
[ "$(buy "$BQ" packs-key-0002)/$(packs "$BQ")" = "pending/1/1" ] && ok "another business, paid up, buys a pack as before while the stop is on (TEN-3)" || bad "BQ buy $(buy "$BQ" packs-key-0002)"
q "update public.allowance_buckets set used = granted where business_id = '$BQ' and resource = 'minutes'" > /dev/null
q "update public.pack_purchases set status = 'failed' where business_id = '$BQ'" > /dev/null   # the bought pack settled, so a reload may queue
[ "$(reload "$BQ")" != none ] && ok "its auto reload still buys as before" || bad "BQ reload"
# the switch off: nothing is refused for the stop (D-125); the past_due subscription is still refused as before
switch false
[ "$(buy "$BP" packs-key-0004)/$(packs "$BP")" = "NO_ACTIVE_PLAN/0/0" ] && ok "switch off: the stop refuses nothing; the purchase is refused as before (NO_ACTIVE_PLAN)" || bad "switch off buy $(buy "$BP" packs-key-0004)"
switch true
# paying ends it at once
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$BP'" > /dev/null
[ "$(stop "$BP" stopped)/$(buy "$BP" packs-key-0005)/$(packs "$BP")" = "false/pending/1/1" ] && ok "paid: packs can be bought again at once" || bad "paid buy $(buy "$BP" packs-key-0005)"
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
# the database and template go in the name claim's cleanup, by OID
finish; ZCLAIM_STATUS=$?
zown_again || ZCLAIM_STATUS=1
exit "$ZCLAIM_STATUS"
