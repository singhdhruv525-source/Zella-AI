#!/bin/bash
# A Stripe Checkout that never reached Stripe no longer holds the business's plan (owner decision D-121, 5 Dec 2026;
# sql/zella_checkout_never_sent.sql). billing-api releases a checkout it refused before Stripe (a consent mismatch, an
# interrupted request); the billing worker's sweep releases "preparing" checkouts older than an hour that sent nothing
# to Stripe. Anything that may have reached Stripe (a session command tried, a session id) keeps the hold.
# Builds production's state (tests/lib/build_live.sh) on the isolated server only (tests/lib/isolated_guard.sh); never
# production (QA-1). Fake businesses only (SEC-4). No Stripe call. Each run builds and drops its own database.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_checkout_never_sent   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zchecksent_$ZSFX}
# the names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's
# (#740; CodeAnt on #745): a database that already exists is refused, a name another run holds is refused, and only what
# this run made is dropped (recorded whether or not the build finished), so a failed build never drops a database
# another run made under the same name. The template is run-unique by default (never the shared zlive); one given in
# ZPG_TEMPLATE that already existed is used, never dropped
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zchecksent_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; ZCLAIM_STATUS=1; exit 1; }
# sql/MANIFEST lists zella_checkout_never_sent (applied 8 Dec): --until builds the past state fresh and makes no template
if [ "$ZCLAIM_TPL_NEW" = 1 ] && [ -z "$ZCLAIM_TPL_OID" ]; then
  o=$(zclaim_oid "$ZPG_TEMPLATE") || { echo "FAIL could not check whether the template $ZPG_TEMPLATE exists"; ZCLAIM_STATUS=1; exit 1; }
  [ -z "$o" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; ZCLAIM_STATUS=1; exit 1; }
fi
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
code() { "${P[@]}" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
finish() { echo "$passes passed, $fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"; }   # the library drops what this run made
F="$REPO/sql/zella_checkout_never_sent.sql"; RB="$REPO/sql/rollback/zella_checkout_never_sent_rollback.sql"
fnsum() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'"; }
if ! zown_now; then
B0=$(fnsum)

# ---- apply: read committed only, twice is the same, rollback twice gives production back
o=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)
[[ "$o" == *ISOLATION_REQUIRED* ]] && [ "$(fnsum)" = "$B0" ] && ok "refuses at repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation: $(grep -m1 ERROR <<< "$o")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies on production's state" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; }
A=$(fnsum)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] && ok "applies twice with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$B0" ] && ok "rollback gives production's functions back exactly (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$B0" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
# an index by the name this file uses for the holds' composite key that is not exactly unique (business_id, id): the
# apply refuses (VERSION_MISMATCH) and nothing changes, so the rollback only ever drops this file's index (DB-4)
"${P[@]}" -f "$RB" > /dev/null 2>&1
q "create index billing_checkouts_business_id_id_key on public.billing_checkouts (business_id)" > /dev/null
S3=$(fnsum)
[ "$(code "$F")" = VERSION_MISMATCH ] && [ "$(fnsum)" = "$S3" ] && [ -z "$(q "select to_regclass('public.billing_checkout_holds')")" ] \
  && ok "an index of that name that is another index: apply refuses (VERSION_MISMATCH), nothing changed" || bad "index guard"
q "drop index public.billing_checkouts_business_id_id_key" > /dev/null
# CodeAnt P3 on #604: the same unique index made before this file (by someone else) is used as it is and never dropped
# by the rollback; the index this file made itself is (it carries the file's marker, set in the same transaction)
idx() { q "select coalesce(obj_description(to_regclass('public.billing_checkouts_business_id_id_key'), 'pg_class'), case when to_regclass('public.billing_checkouts_business_id_id_key') is null then 'absent' else 'unmarked' end)"; }
q "create unique index billing_checkouts_business_id_id_key on public.billing_checkouts (business_id, id)" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] && [ "$(idx)" = unmarked ] \
  && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(idx)" = unmarked ] \
  && ok "the same unique index made before this file: applied over it (twice) and left unmarked" || bad "apply over an existing identical index: $(idx)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$B0" ] && [ -z "$(q "select to_regclass('public.billing_checkout_holds')")" ] && [ "$(idx)" = unmarked ] \
  && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = unmarked ] \
  && ok "the rollback (twice) keeps an index this file didn't make (DB-4)" || bad "rollback dropped an index made before the file: $(idx)"
q "drop index public.billing_checkouts_business_id_id_key" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] && [ "$(idx)" = "made by sql/zella_checkout_never_sent.sql" ] \
  && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = absent ] \
  && ok "the index this file made carries its marker, and its rollback drops it" || bad "own index: $(idx)"
# senior review on #604: a later file's key that uses this index (a stand-in here) keeps it; the rollback completes, and
# drops it once nothing uses it
"${P[@]}" -f "$F" > /dev/null 2>&1
q "create table public.zcs_later_link (business_id uuid, checkout_id uuid, foreign key (business_id, checkout_id) references public.billing_checkouts (business_id, id))" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$B0" ] && [ -z "$(q "select to_regclass('public.billing_checkout_holds')")" ] && [ "$(idx)" = "made by sql/zella_checkout_never_sent.sql" ] \
  && ok "the rollback completes and keeps its index while another key still uses it" || bad "rollback with the index in use: $(idx) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
q "drop table public.zcs_later_link" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = absent ] && ok "once nothing uses it, the rollback drops it" || bad "index left after its user went: $(idx)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] || bad "re-apply after the index guard test"
# a different function by the same name: apply refuses, rollback refuses, nothing changed
q "create or replace function public.zella_billing_checkout_sweep_preparing(p_limit integer default 50) returns integer language sql as \$\$ select 0 \$\$" > /dev/null
S1=$(fnsum)
[ "$(code "$F")" = VERSION_MISMATCH ] && [ "$(fnsum)" = "$S1" ] && ok "a different sweep already there: apply refuses (VERSION_MISMATCH), nothing changed" || bad "apply over a different function"
[ "$(code "$RB")" = ROLLBACK_DRIFT ] && [ "$(fnsum)" = "$S1" ] && ok "rollback refuses a function changed after it (ROLLBACK_DRIFT)" || bad "rollback over a changed function"
q "drop function public.zella_billing_checkout_sweep_preparing(integer)" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] || bad "re-apply after the drift test"
# an earlier draft's two argument release (before the holds) is refused, never left beside the new one; the rollback
# removes it
q "create function public.zella_billing_checkout_release(p_checkout_id uuid, p_reason text) returns text language sql as \$\$ select 'kept' \$\$" > /dev/null
S2=$(fnsum)
[ "$(code "$F")" = OLD_RELEASE_SIGNATURE ] && [ "$(fnsum)" = "$S2" ] && ok "an earlier draft's two argument release: apply refuses (OLD_RELEASE_SIGNATURE), nothing changed" || bad "old release signature"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ -z "$(q "select to_regprocedure('public.zella_billing_checkout_release(uuid,text)')")" ] && [ "$(fnsum)" = "$B0" ] \
  && ok "the rollback removes it too" || bad "rollback left the old release"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fnsum)" = "$A" ] || bad "re-apply after the old signature test"
# both take the billing chain lock first: an apply waits while another session holds it
"${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_billing_chain', 0)); select pg_sleep(3); select pg_advisory_unlock(hashtextextended('zella_billing_chain', 0))" > /dev/null & CHAIN=$!
# each wait names its own job: a bare wait would also wait for the name claim session (tests/lib/name_claim.sh)
sleep 1; t0=$(date +%s); "${P[@]}" -f "$F" > /dev/null 2>&1; t1=$(date +%s); wait $CHAIN
[ $((t1 - t0)) -ge 1 ] && ok "the apply waits for the billing chain lock (zella_billing_chain)" || bad "no chain lock wait ($((t1 - t0))s)"
fi
# ---- who may call them: the server only
G=$(q "select string_agg(r || ':' || has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon', 'authenticated', 'service_role']) r,
  unnest(array['public.zella_billing_checkout_release(uuid,text,text)', 'public.zella_billing_checkout_sweep_preparing(integer)', 'public.zella_billing_checkout_hold(uuid)', 'public.zella_billing_checkout_unhold(text)', 'public.zella_billing_checkout_hold_bind(text,uuid)']) f")
[ "$G" = "anon:false,anon:false,anon:false,anon:false,anon:false,authenticated:false,authenticated:false,authenticated:false,authenticated:false,authenticated:false,service_role:true,service_role:true,service_role:true,service_role:true,service_role:true" ] && ok "server only: never anon or a signed-in user (SEC-7)" || bad "grants: $G"

# ---- fixtures: fake businesses, each with a plan and one checkout
mk() {   # <name> <checkout status> <age interval> -> checkout id
  q "with b as (insert into public.businesses (name, onboarding_status) values ('Test Checkout $1', 'active') returning id),
     p as (insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers,
           locations, languages, idempotency_key, values_hash) select id, 1, 'base', 'monthly', 29900, 200, 400, 1000, 2, 1, 1, array['en'], 'nsent-$1', 'h' from b returning id, business_id)
     insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key, created_at, updated_at)
     select business_id, id, 'pay', '$2', 29900, 0, 'nsent-key-$1', now() - interval '$3', now() - interval '$3' from p returning id" | head -1; }
cmd() {   # <checkout> <kind> <status> <attempts>
  q "insert into public.billing_outbox (business_id, kind, idempotency_key, method, path, local_kind, local_id, status, attempts, first_sent_at)
     select business_id, '$2', 'nsent:' || id || ':$2', 'POST', '/v1/customers', 'checkout', id, '$3', $4, case when $4 > 0 then now() end
       from public.billing_checkouts where id = '$1'" > /dev/null; }
st() { q "select status from public.billing_checkouts where id = '$1'"; }
rel() { q "select public.zella_billing_checkout_release('$1', '$2')"; }
relh() { q "select public.zella_billing_checkout_release('$1', '$2', '$3')"; }   # with the request's hold
hold() { q "select public.zella_billing_checkout_hold('$1')"; }

# a consent mismatch before anything was sent: released, its own queued session command cancelled, audited, plan free.
# A setup command it queued that was never sent (the business's customer, key customer:<business>) is cancelled too,
# and its key retired, so the next checkout queues its own and is continued by it; left pending under the old
# checkout, the next checkout got that row back, could not find it as its own next command, and its send continued the
# failed checkout (CodeAnt P1 on #604)
C1=$(mk one preparing '1 minute')
q "update public.platform_settings set value = '\"https://app.example.com\"' where key = 'app_base_url'" > /dev/null
q "insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.example.com\"') on conflict (key) do nothing" > /dev/null
q "select public.zella_billing_checkout_continue('$C1', false)" > /dev/null; cmd "$C1" checkout_session pending 0
BIZ1=$(q "select business_id from public.billing_checkouts where id = '$C1'")
[ "$(rel "$C1" consent_mismatch)/$(st "$C1")" = "released/failed" ] \
  && [ "$(q "select string_agg(kind || ':' || status, ',' order by kind) from public.billing_outbox where local_id = '$C1'")" = "checkout_session:cancelled,customer:cancelled" ] \
  && [ "$(q "select count(*) from public.billing_outbox where idempotency_key = 'customer:$BIZ1'")" = 0 ] \
  && ok "a checkout refused before Stripe is released: failed, its never-sent commands cancelled and the setup command's key retired" \
  || bad "release: $(st "$C1") $(q "select string_agg(kind || ':' || status || ':' || idempotency_key, ',' order by kind) from public.billing_outbox where local_id = '$C1'")"
# the next checkout of the business: its own customer command, found as its next command, and its send continues it
C1B=$(q "insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
  select business_id, business_plan_id, 'pay', 'preparing', 29900, 0, 'nsent-key-one-b' from public.billing_checkouts where id = '$C1' returning id" | head -1)
O1B=$(q "select public.zella_billing_checkout_continue('$C1B', false)")
[ -n "$O1B" ] && [ "$(q "select public.zella_billing_checkout_next_command('$C1B')")" = "$O1B" ] \
  && [ "$(q "select local_id || ':' || status || ':' || idempotency_key from public.billing_outbox where id = '$O1B'")" = "$C1B:pending:customer:$BIZ1" ] \
  && ok "the next checkout queues its own customer command and finds it as its next command" || bad "next checkout: '$O1B' next $(q "select public.zella_billing_checkout_next_command('$C1B')")"
q "update public.billing_outbox set status = 'sent', attempts = 1, first_sent_at = now(), stripe_id = 'cus_test_fake', response = '{\"livemode\": false}' where id = '$O1B'" > /dev/null
q "select public.zella_stripe_after_customer(o) from public.billing_outbox o where o.id = '$O1B'" > /dev/null
[ "$(q "select kind || ':' || local_id from public.billing_outbox where id = public.zella_billing_checkout_next_command('$C1B')")" = "product:$C1B" ] \
  && ok "its customer command's send continues the new checkout (the product command is next)" || bad "after send: next is $(q "select kind || ':' || local_id from public.billing_outbox where id = public.zella_billing_checkout_next_command('$C1B')")"
q "update public.billing_checkouts set status = 'failed' where id = '$C1B'" > /dev/null
# a setup command that was tried and is not finished (sending, or waiting to retry) may still be answered: the
# checkout keeps the hold, so the answer continues it; the sweep releases it once nothing is left in flight
for s in "sending 1" "retry_wait 1" "pending 1"; do
  C=$(mk "setup-${s%% *}" preparing '1 minute'); cmd "$C" customer $s
  [ "$(rel "$C" consent_mismatch)/$(st "$C")" = "kept/preparing" ] || bad "a setup command in flight ($s) was released"
done
ok "a setup command tried and not finished keeps the hold, so its answer still continues the checkout"
[ "$(q "select new_data ->> 'reason' || ',' || (old_data ->> 'status') || ',' || (new_data ->> 'status') from public.audit_logs where action = 'billing.checkout_released' and entity_id = '$C1'")" = "consent_mismatch,preparing,failed" ] \
  && ok "the release is audited with its reason (DB-13)" || bad "audit row"
[ "$(q "select count(*) from public.billing_checkouts where business_id = (select business_id from public.billing_checkouts where id = '$C1') and status in ('preparing', 'open', 'expiring', 'completed')")" = 0 ] \
  && ok "nothing in flight is left for that business: the plan is no longer held" || bad "still in flight"
[ "$(rel "$C1" consent_mismatch)" = kept ] && ok "a second release changes nothing (kept)" || bad "second release"
# a setup command already tried (a customer at Stripe) never bills anyone: the checkout is still released
C2=$(mk two preparing '1 minute'); cmd "$C2" customer sent 1; cmd "$C2" product pending 0
[ "$(rel "$C2" interrupted)/$(st "$C2")" = "released/failed" ] && [ "$(q "select string_agg(kind || ':' || status, ',' order by kind) from public.billing_outbox where local_id = '$C2'")" = "customer:sent,product:cancelled" ] \
  && ok "only setup commands reached Stripe (no session): released, the sent one kept as it was, the never-sent one cancelled" || bad "setup sent: $(st "$C2")"
# anything that may have reached Stripe as a session keeps the hold
for s in "sending 1" "sent 1" "held 1" "retry_wait 1" "pending 1"; do
  C=$(mk "s-${s%% *}" preparing '2 hours'); cmd "$C" checkout_session $s
  [ "$(rel "$C" stale)/$(st "$C")" = "kept/preparing" ] || bad "a session command ($s) was released"
done
ok "a session command that was tried (sending, sent, held, or waiting to retry) keeps the hold"
# a worker claiming the session command at the same moment (it locks the row, SKIP LOCKED, then marks it sending): the
# release waits for that claim and then keeps the hold, never cancels a command already being sent (CodeAnt on #604)
CR=$(mk race preparing '1 minute'); cmd "$CR" checkout_session pending 0
"${P[@]}" -c "begin; select 1 from public.billing_outbox where local_id = '$CR' for update; select pg_sleep(2);
  update public.billing_outbox set status = 'sending', attempts = 1, first_sent_at = now() where local_id = '$CR'; commit;" > /dev/null & SENDP=$!
sleep 0.7; RR=$(rel "$CR" consent_mismatch); wait $SENDP
[ "$RR/$(st "$CR")/$(q "select status from public.billing_outbox where local_id = '$CR'")" = "kept/preparing/sending" ] \
  && ok "a release racing a worker's claim waits for it and keeps the hold (the command being sent is untouched)" || bad "race: $RR/$(st "$CR")"
C3=$(mk session-id preparing '2 hours'); q "update public.billing_checkouts set stripe_session_id = 'cs_test_fake' where id = '$C3'" > /dev/null
[ "$(rel "$C3" stale)/$(st "$C3")" = "kept/preparing" ] && ok "a checkout with a Stripe session id keeps the hold" || bad "session id released"
for s in open expiring completed paid expired failed; do C=$(mk "st-$s" $s '2 hours'); [ "$(rel "$C" stale)/$(st "$C")" = "kept/$s" ] || bad "status $s changed"; done
ok "only a preparing checkout is released; open, expiring, completed, paid, expired and failed stay as they are"
[ "$(q "select public.zella_billing_checkout_release(gen_random_uuid(), 'stale')")" = not_found ] && ok "an unknown checkout: not_found" || bad "unknown checkout"
o1=$("${P[@]}" -c "select public.zella_billing_checkout_release('$C1', 'because')" 2>&1); o2=$("${P[@]}" -c "select public.zella_billing_checkout_release(null, 'stale')" 2>&1)
[[ "$o1" == *INVALID_INPUT* && "$o2" == *INVALID_INPUT* ]] && ok "a reason outside consent_mismatch, interrupted, stale, or no checkout: INVALID_INPUT" || bad "input checks: $o1 | $o2"

# ---- the sweep: preparing for over an hour with nothing sent; newer ones and ones that reached Stripe are left
OLD=$(mk sweep-old preparing '2 hours'); NEWC=$(mk sweep-new preparing '10 minutes'); SENT=$(mk sweep-sent preparing '3 hours'); cmd "$SENT" checkout_session sent 1
N=$(q "select public.zella_billing_checkout_sweep_preparing(50)")
[ "$(st "$OLD")/$(st "$NEWC")/$(st "$SENT")" = "failed/preparing/preparing" ] && ok "the sweep releases the hour-old checkout that sent nothing, and leaves a newer one and one that reached Stripe" \
  || bad "sweep: $(st "$OLD")/$(st "$NEWC")/$(st "$SENT")"
[ "$N" -ge 1 ] && [ "$(q "select new_data ->> 'reason' from public.audit_logs where action = 'billing.checkout_released' and entity_id = '$OLD'")" = stale ] && ok "the sweep counts what it released and audits it as stale" || bad "sweep count $N"
[ "$(q "select public.zella_billing_checkout_sweep_preparing(50)")" = 0 ] && ok "the sweep run again releases nothing more" || bad "second sweep"
for i in 1 2 3; do mk "batch-$i" preparing '5 hours' > /dev/null; done
[ "$(q "select public.zella_billing_checkout_sweep_preparing(2)")" = 2 ] && [ "$(q "select public.zella_billing_checkout_sweep_preparing(0)")" = 1 ] \
  && ok "the sweep takes at most its batch (at least one), oldest first (SCL-2)" || bad "batch limit"

# a stale checkout the owner resumed meanwhile (its request just queued a command): the sweep's release checks the age
# again under its locks and keeps it, so the active request is never failed (CodeAnt on #604)
RES=$(mk resumed preparing '3 hours'); cmd "$RES" customer pending 0
[ "$(rel "$RES" stale)/$(st "$RES")/$(q "select status from public.billing_outbox where local_id = '$RES'")" = "kept/preparing/pending" ] \
  && ok "a stale release of a checkout that just queued a command (resumed) keeps it" || bad "resumed: $(st "$RES")"
q "update public.billing_checkouts set updated_at = now() where id = '$RES'" > /dev/null
# protected old checkouts never fill the batch: with only one released per run, the releasable one is still reached,
# however many older ones keep their hold (CodeAnt on #604)
for i in 1 2 3; do C=$(mk "prot-$i" preparing '9 hours'); cmd "$C" checkout_session sent 1; done
FREE=$(mk free preparing '8 hours')
[ "$(q "select public.zella_billing_checkout_sweep_preparing(1)")/$(st "$FREE")" = "1/failed" ] \
  && ok "older checkouts that keep their hold never block the sweep from a releasable one" || bad "sweep fairness: $(st "$FREE")"
# a command queued while the release waited for the checkout (a continuation), then claimed by a worker before the
# release looked at it: the release keeps the hold, never fails a checkout whose command is being sent (CodeAnt P1 on #604)
CQ=$(mk queued-late preparing '1 minute')
HL=$(mktemp); WL=$(mktemp)
"${P[@]}" -c "begin; select 1 from public.billing_checkouts where id = '$CQ' for update; select pg_sleep(6); commit;" > "$HL" 2>&1 &
HOLD=$!
waitq() { for _ in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and $1")" -ge 1 ] && return 0; sleep 0.1; done; return 1; }
waitq "query like '%pg_sleep(6)%' and state = 'active'" || bad "late command: the holder never started"
REL=$(mktemp); ( rel "$CQ" consent_mismatch > "$REL" 2>&1 ) &
RELP=$!
waitq "wait_event_type = 'Lock' and query like '%zella_billing_checkout_release%'" || bad "late command: the release never waited"
cmd "$CQ" checkout_session pending 0
"${P[@]}" -c "begin; select 1 from public.billing_outbox where local_id = '$CQ' and status = 'pending' for update skip locked; select pg_sleep(8);
  update public.billing_outbox set status = 'sending', attempts = 1, first_sent_at = now() where local_id = '$CQ' and status = 'pending'; commit;" > "$WL" 2>&1 &
waitq "query like '%pg_sleep(8)%' and state = 'active'" || bad "late command: the worker never claimed"
WORK=$!; wait $HOLD; wait $RELP; wait $WORK
[ "$(cat "$REL")/$(st "$CQ")/$(q "select status from public.billing_outbox where local_id = '$CQ'")" = "kept/preparing/sending" ] \
  && ok "a command queued while the release waited, then claimed by a worker: the hold stays, the checkout is not failed" || bad "late command: $(cat "$REL")/$(st "$CQ")"
rm -f "$HL" "$WL" "$REL"
# lock order: an outbox result locks its command, then its after-send step locks the checkout; a release at the same
# moment takes the commands before the checkout, so the two never deadlock (CodeAnt on #604)
CD=$(mk deadlock preparing '1 minute'); cmd "$CD" checkout_session pending 0
DLF=$(mktemp)
"${P[@]}" -c "begin; select 1 from public.billing_outbox where local_id = '$CD' for update; select pg_sleep(2);
  select 1 from public.billing_checkouts where id = '$CD' for update; commit;" > "$DLF" 2>&1 & DLP=$!
sleep 0.7; RD=$(rel "$CD" interrupted 2>&1); wait $DLP; DL=$(cat "$DLF"); rm -f "$DLF"
[[ "$RD$DL" != *deadlock* ]] && [[ "$RD" == released || "$RD" == kept ]] && ok "a release at the same moment as a result's after-send step never deadlocks" || bad "lock order: $RD | $DL"

# ---- a checkout another request may be using is never released (CodeAnt P2 on #604): every billing-api start holds
# its business first (zella_billing_checkout_hold, before the start, which returns the same preparing checkout to
# concurrent requests); a release by one request drops its own hold and keeps the checkout while another request of
# that business still holds it. A hold ends by itself after 15 minutes (a request that stopped without releasing).
CS=$(mk shared preparing '1 minute'); BS=$(q "select business_id from public.billing_checkouts where id = '$CS'")
H1=$(hold "$BS"); H2=$(hold "$BS")
[ ${#H1} -ge 32 ] && [ "$H1" != "$H2" ] && [ "$(q "select count(*) from public.billing_checkout_holds where business_id = '$BS'")" = 2 ] \
  && [ "$(q "select count(*) from public.billing_checkout_holds where token_hash in ('$H1', '$H2')")" = 0 ] \
  && ok "each request gets its own hold; only its sha256 is stored, never the token" || bad "holds: '$H1' '$H2'"
[ "$(relh "$CS" interrupted "$H1")/$(st "$CS")" = "kept/preparing" ] \
  && [ "$(q "select count(*) from public.billing_checkout_holds where business_id = '$BS'")" = 1 ] \
  && ok "a request stopped while another request of the business holds it: kept, and only its own hold is dropped" || bad "shared: $(st "$CS")"
[ "$(relh "$CS" consent_mismatch "$H2")/$(st "$CS")" = "released/failed" ] \
  && [ "$(q "select count(*) from public.billing_checkout_holds where business_id = '$BS'")" = 0 ] \
  && ok "the last request holding it releases it" || bad "last holder: $(st "$CS")"
CE=$(mk expired-hold preparing '1 minute'); BE=$(q "select business_id from public.billing_checkouts where id = '$CE'")
HE1=$(hold "$BE"); HE2=$(hold "$BE")
q "update public.billing_checkout_holds set expires_at = now() - interval '1 second' where business_id = '$BE' and token_hash = encode(sha256(convert_to('$HE2', 'UTF8')), 'hex')" > /dev/null
[ "$(relh "$CE" interrupted "$HE1")/$(st "$CE")" = "released/failed" ] && ok "a hold that ended by itself (15 minutes) no longer keeps the checkout" || bad "expired hold: $(st "$CE")"
CO=$(mk other-biz preparing '1 minute'); CX=$(mk other-biz-x preparing '1 minute')
HO=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CO'")"); HX=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CX'")")
[ "$(relh "$CO" interrupted "$HX")/$(st "$CO")" = "kept/preparing" ] && [ "$(q "select count(*) from public.billing_checkout_holds where token_hash = encode(sha256(convert_to('$HX', 'UTF8')), 'hex')")" = 1 ] \
  && ok "another business's hold token drops nothing and frees nothing here (TEN-3)" || bad "cross business hold: $(st "$CO")"
[ "$(relh "$CO" interrupted "$HO")/$(st "$CO")" = "released/failed" ] && ok "with its own business's hold, the same release goes through" || bad "own hold: $(st "$CO")"
CW=$(mk sweep-held preparing '2 hours'); HW=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CW'")")
[ "$(rel "$CW" stale)/$(st "$CW")" = "kept/preparing" ] && ok "the sweep keeps a stale checkout while a request of its business holds it" || bad "sweep held: $(st "$CW")"
o3=$("${P[@]}" -c "select public.zella_billing_checkout_hold(gen_random_uuid())" 2>&1)
[[ "$o3" == *NOT_FOUND* ]] && ok "a hold for an unknown business: NOT_FOUND" || bad "unknown business hold: $o3"
o4=$("${P[@]}" -c "set role authenticated; select count(*) from public.billing_checkout_holds" 2>&1)
[[ "$o4" == *"permission denied"* ]] && [ "$(q "select relrowsecurity from pg_class where oid = 'public.billing_checkout_holds'::regclass")" = t ] \
  && ok "nobody signed in reads the holds table (no grant, row security on)" || bad "holds table access: $o4"
# held checkouts never fill the sweep's batch (CodeAnt P3 on #604): older stale checkouts of a business a live request
# holds are not candidates, so a releasable one later in the order is still reached in the same run
CH1=$(mk held-old-1 preparing '9 hours'); CH2=$(mk held-old-2 preparing '9 hours')
q "update public.billing_checkouts set business_id = (select business_id from public.billing_checkouts where id = '$CH1') where id = '$CH2'" > /dev/null 2>&1 || true
HH=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CH1'")"); HH2=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CH2'")")
CF=$(mk free-after-held preparing '8 hours')
[ "$(q "select public.zella_billing_checkout_sweep_preparing(1)")/$(st "$CF")/$(st "$CH1")/$(st "$CH2")" = "1/failed/preparing/preparing" ] \
  && ok "checkouts a live request holds never fill the sweep's batch: the releasable one is reached" || bad "sweep with holds: $(st "$CF") $(st "$CH1") $(st "$CH2")"
q "delete from public.billing_checkout_holds" > /dev/null
# one checkout whose release fails never stops the sweep (senior review on #604, AUT-4, AUT-5): it is skipped with one
# platform alert naming it, and the rest of the batch is released and kept
CB=$(mk sweep-bad preparing '30 hours'); CG=$(mk sweep-good preparing '29 hours')   # the two oldest: the batch of 2 is theirs
q "create function public.zrr_test_fail_release() returns trigger language plpgsql as \$\$ begin
     if new.id = '$CB' and new.status = 'failed' then raise exception 'zrr test: this release fails'; end if; return new; end \$\$;
   create trigger zrr_test_fail_release before update on public.billing_checkouts for each row execute function public.zrr_test_fail_release()" > /dev/null
NB=$(q "select public.zella_billing_checkout_sweep_preparing(2)" 2>&1)
[ "$NB/$(st "$CG")/$(st "$CB")" = "1/failed/preparing" ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'billing_checkout_release_failed' and meta ->> 'checkout_id' = '$CB' and severity = 'urgent'")" = 1 ] \
  && ok "a release that fails is skipped with one urgent alert naming the checkout; the rest of the batch is released" || bad "fail-safe sweep: $NB $(st "$CG") $(st "$CB")"
q "drop trigger zrr_test_fail_release on public.billing_checkouts; drop function public.zrr_test_fail_release()" > /dev/null
q "update public.billing_checkouts set status = 'failed' where id = '$CB'" > /dev/null
# holds that ended are purged by the sweep too, also for a business that never comes back (SCL-3)
BX=$(q "select business_id from public.billing_checkouts where id = '$CB'"); q "select public.zella_billing_checkout_hold('$BX')" > /dev/null
q "update public.billing_checkout_holds set expires_at = now() - interval '1 minute' where business_id = '$BX'" > /dev/null
q "select public.zella_billing_checkout_sweep_preparing(1)" > /dev/null
[ "$(q "select count(*) from public.billing_checkout_holds where expires_at < now()")" = 0 ] && ok "the sweep purges holds that ended" || bad "expired holds left"
# a hold keeps only the checkout its request is using (senior review on #604): once the start answers, the hold is
# bound to that checkout; a hold bound to another checkout of the business keeps nothing here, and a hold never bound
# (a request between its hold and its start, seconds) counts only for its first minute, so an owner who keeps retrying
# never keeps an old abandoned checkout alive
CA=$(mk bind-abandoned preparing '3 hours'); BA=$(q "select business_id from public.billing_checkouts where id = '$CA'")
q "update public.billing_checkouts set status = 'expired' where id = '$CA'" > /dev/null
CN=$(q "insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
  select business_id, business_plan_id, 'pay', 'preparing', 29900, 0, 'bind-new-key' from public.billing_checkouts where id = '$CA' returning id" | head -1)
q "update public.billing_checkouts set status = 'preparing', updated_at = now() - interval '3 hours' where id = '$CA'" > /dev/null 2>&1 || true
HB=$(hold "$BA"); [ "$(q "select public.zella_billing_checkout_hold_bind('$HB', '$CN')")" = t ] && ok "a bind says it bound (true)" || bad "bind answer"
[ "$(q "select checkout_id from public.billing_checkout_holds where token_hash = encode(sha256(convert_to('$HB', 'UTF8')), 'hex')")" = "$CN" ] \
  && ok "a request's hold is bound to the checkout its start answered" || bad "bind: $(q "select checkout_id from public.billing_checkout_holds where business_id = '$BA'")"
[ "$(relh "$CN" interrupted "$(hold "$BA")")/$(st "$CN")" = "kept/preparing" ] && ok "a hold bound to this checkout keeps it" || bad "bound keeps: $(st "$CN")"
q "update public.billing_checkouts set status = 'expired' where id = '$CN'" > /dev/null
q "update public.billing_checkouts set status = 'preparing' where id = '$CA'" > /dev/null 2>&1
q "update public.billing_checkout_holds set checkout_id = gen_random_uuid() where false" > /dev/null
HU=$(hold "$BA"); q "update public.billing_checkout_holds set created_at = now() - interval '2 minutes' where token_hash = encode(sha256(convert_to('$HU', 'UTF8')), 'hex')" > /dev/null
[ "$(rel "$CA" stale)/$(st "$CA")" = "released/failed" ] \
  && ok "a hold bound to another checkout, or never bound after its first minute, never keeps an old abandoned one" || bad "abandoned kept: $(st "$CA")"
CO2=$(mk bind-other-biz preparing '1 minute'); HO2=$(hold "$(q "select business_id from public.billing_checkouts where id = '$CO2'")")
[ "$(q "select public.zella_billing_checkout_hold_bind('$HO2', '$CA')")" = f ] && ok "a bind to another business's checkout says it bound nothing (false)" || bad "cross business bind answer"
[ "$(q "select checkout_id is null from public.billing_checkout_holds where token_hash = encode(sha256(convert_to('$HO2', 'UTF8')), 'hex')")" = t ] \
  && ok "a hold is never bound to another business's checkout (TEN-3)" || bad "cross business bind"
# and the database itself refuses that link, whoever writes it (TEN-5: a composite key with business_id)
o5=$("${P[@]}" -c "update public.billing_checkout_holds set checkout_id = '$CA' where token_hash = encode(sha256(convert_to('$HO2', 'UTF8')), 'hex')" 2>&1)
[[ "$o5" == *"violates foreign key constraint"* ]] && ok "a direct update linking a hold to another business's checkout is refused by the database (composite key)" || bad "composite key: $o5"
q "delete from public.billing_checkout_holds" > /dev/null
# a request that ends any other way (an open session, a refusal) drops its hold at its end, so a later request's
# release is not kept for 15 minutes by a request that is already over
CU=$(mk unhold preparing '1 minute'); BU=$(q "select business_id from public.billing_checkouts where id = '$CU'")
HU1=$(hold "$BU"); HU2=$(hold "$BU")
q "select public.zella_billing_checkout_unhold('$HU1')" > /dev/null; q "select public.zella_billing_checkout_unhold('$HU1')" > /dev/null
[ "$(relh "$CU" interrupted "$HU2")/$(st "$CU")" = "released/failed" ] && ok "a request's end drops its hold (twice is the same), so the next release goes through" || bad "unhold: $(st "$CU")"
q "delete from public.billing_checkout_holds" > /dev/null

if ! zown_now; then
# ---- the rollback keeps every checkout as it is (released ones stay failed: a record, DB-4)
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fnsum)" = "$B0" ] && [ "$(st "$C1")/$(st "$NEWC")" = "failed/preparing" ] \
  && [ -z "$(q "select to_regclass('public.billing_checkout_holds')")" ] && [ -z "$(q "select to_regclass('public.billing_checkouts_business_id_id_key')")" ] \
  && ok "rollback: production's functions exactly, the holds table gone, every checkout row kept as it is" || bad "final rollback"
fi
finish
