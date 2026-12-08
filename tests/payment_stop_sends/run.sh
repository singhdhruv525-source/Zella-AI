#!/usr/bin/env bash
# The failed payment stop: nothing customer-facing goes out while a business is stopped (owner decision D-209 (d), 5 Dec
# 2026; D-123, D-125, D-132; rules NN-8, AUT-4, TEN-3), sql/zella_payment_stop_sends.sql. Texts and emails are already
# refused at prepare time (zella_prepare_sms / zella_prepare_email ask zella_message_only, sql/zella_payment_stop_automations.sql);
# this file closes the sends that never pass prepare: social replies (zella_meta_claim_outbox), public review replies
# (zella_review_claim_posts; the owner confirmed they are customer messages) and the manual Send again
# (zella_retry_failed, which requeued a failed social message with no check).
# Checks: before (a stopped business's social reply and review reply are both claimed for sending, and Send again
# requeues its failed social message: the gaps); refuses repeatable read; applies, twice; while on: the stopped
# business's social reply is cancelled with the reason payment_stopped and its approved review reply skipped with the
# reason payment_stopped (the reply text kept; it stays skipped after payment and the owner approves it again), never sent, at
# most 200 a claim in fair batches, reached even behind over 200 other businesses (SCL-2); Send again is
# refused PAYMENT_REQUIRED and changes nothing; another business's reply, review and Send again go as before (B
# unaffected, TEN-3); paying ends it; while off: nothing changes (D-125). Member paths, already covered by the members'
# write guard: an inbox reply from a stopped business is refused PAYMENT_REQUIRED and queues nothing, another business's
# goes; a support ticket and its reply stay allowed while stopped (D-132). Server only; rollback refuses while the
# switch is on, restores both functions exactly, twice; applies again; drift refused both ways. Archive rows (backend
# review of #682, P3): the apply refuses one that isn't the live version, and a re-run refuses this file's version
# without its whole archived original (VERSION_MISMATCH); the rollback says ROLLBACK_ARCHIVE_MISSING for a missing copy
# or archive table and ROLLBACK_DRIFT for a changed copy, each changing nothing.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr12_paysends_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_paysends_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh (not
# merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database and template
# names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; the OIDs recorded
# after every build, a failed one included; only what this run made is dropped, by its OID; a failed drop or fingerprint
# fails the run. ZELLA_NAME_CLAIMED and ZELLA_NAME_CLAIM_PID are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null   # made by zclaim_init
# the claims a session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid"; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  local got=""
  { echo "$1" >&"${ZCLAIM_LK[1]}"; } 2> /dev/null || return 1
  read -r -t 10 got <&"${ZCLAIM_LK[0]}" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID
  zclaim_fail "the session holding this run's name claims has ended; nothing more is built (another run may now own $ZCLAIM_DB)"
  exit 1; }
zclaim_init() {   # database, template
  ZCLAIM_DB=$1; ZCLAIM_TPL=$2
  local n o
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: database name '$n' (z, then lower case letters, digits and _)"; exit 1; }
  done
  [ "$ZCLAIM_DB" != "$ZCLAIM_TPL" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
  # the isolated test server only, before any connection of this run (CodeAnt on #740)
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
  ZCLAIM_LK_PID=$ZCLAIM_LK_PID
  ZCLAIM_BACKEND=$(zclaim_ask "select pg_backend_pid();") && [[ "$ZCLAIM_BACKEND" =~ ^[0-9]+$ ]] \
    || { ZCLAIM_BACKEND=""; echo "REFUSED: could not open the claim session to the test server ($ZPG_HOST port $ZPG_PORT): $(head -3 "$ZCLAIM_ERR")"; exit 1; }
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n: $(head -3 "$ZCLAIM_ERR")"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (choose another name)"; exit 1; }
  done
  o=$(zclaim_oid "$ZCLAIM_DB") || { echo "REFUSED: could not check whether database $ZCLAIM_DB exists; nothing was dropped or made"; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: database $ZCLAIM_DB already exists; this run uses only a database it makes (choose another name)"; exit 1; }
  o=$(zclaim_oid "$ZCLAIM_TPL") || { echo "REFUSED: could not check whether database $ZCLAIM_TPL exists; nothing was dropped or made"; exit 1; }
  ZCLAIM_TPL_NEW=0; [ -z "$o" ] && ZCLAIM_TPL_NEW=1
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && ZCLAIM_DB_OID=$o
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && ZCLAIM_TPL_OID=$o; fi
  return 0; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o; o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 could not be dropped; drop it by this exact name"; return; }
  # gone only when the lookup itself succeeded and found nothing: a failed lookup never reads as "dropped"
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked after the drop; check it by this exact name"; return; }
  [ -z "$o" ] || zclaim_fail "cleanup: $1 is still there after the drop; drop it by this exact name"; }
zclaim_cleanup() {
  local rc=${ZCLAIM_STATUS:-$?} alive=0
  [ "$ZCLAIM_READY" = 1 ] && zclaim_alive && alive=1
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  kill "${ZCLAIM_LK_PID:-}" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR"
  exit "$rc"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
# zella_invite_email_gate first: R12b changes the invitation email gate (CodeAnt on #676) and needs it
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate zella_payment_stop zella_payment_stop_writes zella_payment_stop_automations
F="$REPO/sql/zella_payment_stop_sends.sql"; RB="$REPO/sql/rollback/zella_payment_stop_sends_rollback.sql"
MO=bcf30b4611a6c8d6ce487d96f44c5105; RP=80818e861c1ade88bfd03d448946d2bd; RF=40a628f33e7d8ba50a66170625b6e7fb   # the live versions this file is written for
failed_social() { q "insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, status, attempts, last_error)
                   values ('$1', case when '$1' = '$A' then 'page_a' else 'page_b' end, 'messenger', 'private_reply', 'cmt_$2', 'Retry $2', 'failed', 3, 'graph_error') returning id"; }
md() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
claims() { printf "set request.jwt.claims to '{\"sub\": \"%s\", \"role\": \"authenticated\"}'" "$1"; }
# as a member (their JWT; row security not in play, as a function the app calls writes): the result, or the error's code
mem() { local o; o=$("${P[@]}" -c "set client_min_messages = warning" -c "$(claims "$1")" -c "$2" 2>&1)
  if grep -q '^ERROR:' <<< "$o"; then grep -m1 '^ERROR:' <<< "$o" | sed -E 's/^ERROR: +([A-Z_]+)\b.*/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
MA=${U}8; MB=${U}9
q "insert into auth.users (id, email, invited_at) values ('$MA', 'a@aiphone.test', now()), ('$MB', 'b@aiphone.test', now());
   insert into public.profiles (id, first_name) values ('$MA', 'Ann'), ('$MB', 'Bob') on conflict (id) do nothing;
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MA', 'owner', 'active'), ('$B', '$MB', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null);
   insert into public.platform_settings (key, value) values ('reviews_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb;
   insert into public.meta_connections (business_id, page_id, status) values ('$A', 'page_a', 'connected'), ('$B', 'page_b', 'connected');
   insert into public.review_sources (business_id, account_id, location_id, status) values ('$A', '101', '201', 'active'), ('$B', '102', '202', 'active');
   insert into public.customers (id, business_id, first_name, phone) values ('ca000000-0000-0000-0000-0000000000e1', '$A', 'Ana', '+15555550111'), ('ca000000-0000-0000-0000-0000000000e2', '$B', 'Ben', '+15555550112');
   insert into public.conversations (id, business_id, customer_id, channel, status) values ('ca000000-0000-0000-0000-0000000000f1', '$A', 'ca000000-0000-0000-0000-0000000000e1', 'sms', 'open'), ('ca000000-0000-0000-0000-0000000000f2', '$B', 'ca000000-0000-0000-0000-0000000000e2', 'sms', 'open')" > /dev/null \
  || { bad "fixtures: $(q "select 1" 2>&1)"; finish; exit 1; }
# a social reply and an approved review reply waiting, per business ($1 business, $2 tag)
waiting() { q "insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body)
              values ('$1', case when '$1' = '$A' then 'page_a' else 'page_b' end, 'messenger', 'private_reply', 'cmt_$2', 'Thanks for your comment $2');
              insert into public.reviews (business_id, provider, external_id, status, reply, decided_at) values ('$1', 'google', 'rev_$2', 'approved', 'Thank you $2', now())" > /dev/null; }
outbox() { q "select status || '|' || coalesce(last_error, '-') from public.meta_outbox where recipient = 'cmt_$1'"; }
review() { q "select status || '|' || coalesce(post_error, '-') from public.reviews where external_id = 'rev_$1'"; }
claim_meta() { srv "select coalesce(string_agg(x ->> 'recipient', ',' order by x ->> 'recipient'), '-') from jsonb_array_elements(public.zella_meta_claim_outbox(25)) x"; }
claim_rev() { srv "select coalesce(string_agg(x ->> 'external_id', ',' order by x ->> 'external_id'), '-') from jsonb_array_elements(public.zella_review_claim_posts(25)) x"; }

# ---- before: the gap (looked at inside a transaction that is rolled back, so nothing is used up)
switch true
waiting "$A" a0
G=$("${P[@]}" -c "begin" -c "set local role service_role" -c "select (select count(*) from jsonb_array_elements(public.zella_meta_claim_outbox(25)) x where x ->> 'recipient' = 'cmt_a0') || '|' ||
       (select count(*) from jsonb_array_elements(public.zella_review_claim_posts(25)) x where x ->> 'external_id' = 'rev_a0')" -c "rollback" 2>&1 | grep -E '^[0-9]+\|[0-9]+$')
[ "$G" = "1|1" ] && ok "before: a stopped business's social reply and review reply are both claimed for sending with the switch on (the gap)" || bad "before $G"
FA0=$(failed_social "$A" f0)
[ "$(mem "$MA" "select public.zella_retry_failed('$A', 'social', '$FA0')")/$(outbox f0)" = "queued/queued|-" ] && ok "before: Send again requeues a stopped business's failed social message (the gap)" || bad "before retry $(outbox f0)"
q "delete from public.meta_outbox; delete from public.reviews" > /dev/null
switch false

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md zella_meta_claim_outbox'(integer)')" = "$MO" ] \
  && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md zella_meta_claim_outbox'(integer)')" != "$MO" ] && [ "$(md zella_review_claim_posts'(integer)')" != "$RP" ] && ok "applies" \
  || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md zella_meta_claim_outbox'(integer)'); R1=$(md zella_review_claim_posts'(integer)')
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md zella_meta_claim_outbox'(integer)')/$(md zella_review_claim_posts'(integer)')" = "$M1/$R1" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_sends'")" = 3 ] && ok "applies again; the three live versions archived once" || bad "twice"
[ "$(q "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated']) r,
         unnest(array['public.zella_meta_claim_outbox(integer)', 'public.zella_review_claim_posts(integer)']) p")" = f ] \
  && [ "$(q "select has_function_privilege('authenticated', 'public.zella_retry_failed(uuid,text,uuid)', 'execute') and not has_function_privilege('anon', 'public.zella_retry_failed(uuid,text,uuid)', 'execute')")" = t ] \
  && ok "the two claims stay server only; Send again stays for signed in members only (SEC-7)" || bad "grants"

# ---- while off: nothing changes (D-125)
waiting "$A" a1
[ "$(claim_meta)/$(claim_rev)" = "cmt_a1/rev_a1" ] && ok "while off: the stopped business's reply and review reply go out as before (a dry run, D-125)" || bad "off $(claim_meta) $(claim_rev)"

# ---- while on: refused or held for the stopped business only
switch true
waiting "$A" a2; waiting "$B" b2
[ "$(claim_meta)" = "cmt_b2" ] && [ "$(outbox a2)/$(outbox b2)" = "cancelled|payment_stopped/sending|-" ] \
  && ok "while on: the stopped business's social reply is cancelled with the reason payment_stopped, never sent; another business's goes in the same claim" \
  || bad "meta $(outbox a2) $(outbox b2)"
[ "$(claim_rev)" = "rev_b2" ] && [ "$(review a2)/$(review b2)" = "skipped|payment_stopped/posting|-" ] \
  && [ "$(q "select reply from public.reviews where external_id = 'rev_a2'")" = "Thank you a2" ] \
  && ok "while on: the stopped business's approved review reply is skipped with the reason payment_stopped (its text kept), never posted; another business's is claimed" \
  || bad "review $(review a2) $(review b2)"
[ "$(claim_rev)/$(review a2)" = "-/skipped|payment_stopped" ] && ok "a later claim leaves it skipped (one result per item, AUT-4)" || bad "review again $(review a2)"
# SCL-2: the skip has a batch limit (200 a claim), so a large backlog is worked through over several claims
q "insert into public.reviews (business_id, provider, external_id, status, reply, decided_at)
   select '$A', 'google', 'bulk_' || g, 'approved', 'Thank you', now() - interval '1 minute' * g from generate_series(1, 201) g" > /dev/null
claim_rev > /dev/null
N1=$(q "select count(*) from public.reviews where external_id like 'bulk_%' and status = 'approved'")
claim_rev > /dev/null
[ "$N1/$(q "select count(*) from public.reviews where external_id like 'bulk_%' and status = 'approved'")" = "1/0" ] \
  && ok "the skip works in batches of 200 a claim (SCL-2): 201 waiting replies are all skipped over two claims" || bad "batch $N1"
# fair batches: 1000 other businesses (not stopped, no review source, so their approved replies are never claimed and stay;
# their ids sort before the stopped one, so an unordered or id-ordered pick of 200 businesses would never reach it)
# hold older approved replies than the stopped business's new one; it is still reached and skipped at the next claim
q "insert into public.businesses (id, name, industry_id, onboarding_status, timezone)
   select ('0b000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, 'Bulk Test Salon ' || g, (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'
     from generate_series(1, 1000) g;
   insert into public.reviews (business_id, provider, external_id, status, reply, decided_at)
   select ('0b000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, 'google', 'other_' || g, 'approved', 'Thanks', now() - interval '1 day' - interval '1 minute' * g
     from generate_series(1, 1000) g;
   insert into public.reviews (business_id, provider, external_id, status, reply, decided_at) values ('$A', 'google', 'rev_fair', 'approved', 'Thank you fair', now())" > /dev/null || bad "fair setup"
claim_rev > /dev/null
[ "$(review fair)/$(q "select count(*) from public.reviews where external_id like 'other_%' and status = 'approved'")" = "skipped|payment_stopped/1000" ] \
  && ok "fair batches: with over 200 other businesses holding older approved replies, the stopped business's reply is still reached and skipped (SCL-2)" \
  || bad "fair $(review fair)"
FA=$(failed_social "$A" f1); FB=$(failed_social "$B" f2)
[ "$(mem "$MA" "select public.zella_retry_failed('$A', 'social', '$FA')")/$(outbox f1)" = "PAYMENT_REQUIRED/failed|graph_error" ] \
  && ok "while on: Send again on a stopped business's failed social message is refused PAYMENT_REQUIRED and changes nothing (never told queued)" || bad "retry A $(outbox f1)"
[ "$(mem "$MB" "select public.zella_retry_failed('$B', 'social', '$FB')")/$(outbox f2)" = "queued/queued|-" ] && ok "another business's Send again requeues as before" || bad "retry B $(outbox f2)"
# member paths (the members' write guard): an inbox reply from the stopped business is refused and queues nothing
[ "$(mem "$MA" "select public.zella_inbox_reply('ca000000-0000-0000-0000-0000000000f1', 'Hi Ana', null)")" = PAYMENT_REQUIRED ] && [ "$(q "select count(*) from public.sms_messages where business_id = '$A'")" = 0 ] \
  && ok "an inbox reply from a stopped business is refused PAYMENT_REQUIRED and queues nothing" || bad "inbox A $(mem "$MA" "select public.zella_inbox_reply('ca000000-0000-0000-0000-0000000000f1', 'Hi Ana', null)")"
mem "$MB" "select public.zella_inbox_reply('ca000000-0000-0000-0000-0000000000f2', 'Hi Ben', null)" > /dev/null
[ "$(q "select count(*) from public.sms_messages where business_id = '$B' and status = 'queued'")" = 1 ] && ok "another business's inbox reply is queued as before" || bad "inbox B"
# D-132: support stays open while stopped
T=$(mem "$MA" "insert into public.support_tickets (business_id, created_by, subject, description) values ('$A', '$MA', 'Billing help', 'Our card changed') returning id")
[[ "$T" =~ ^[0-9a-f-]{36}$ ]] && [[ "$(mem "$MA" "select public.zella_business_ticket_reply('$T', 'Here is more detail', null) ->> 'message_id'")" =~ ^[0-9a-f-]{36}$ ]] \
  && ok "a stopped business can open a support ticket and reply to it (D-132)" || bad "support $T"

# ---- paying ends it: the held review reply is posted at the next claim
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
waiting "$A" a3
[ "$(claim_rev)" = "rev_a3" ] && [ "$(claim_meta)" = "cmt_a3,cmt_f2" ] && [ "$(mem "$MA" "select public.zella_retry_failed('$A', 'social', '$FA')")" = queued ] \
  && ok "paid: new replies go out, and Send again works again" || bad "paid $(review a3)"

# ---- rollback
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(md zella_meta_claim_outbox'(integer)')" = "$M1" ] && ok "the rollback refuses while payment_stop_live is on, changing nothing" || bad "rollback on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md zella_meta_claim_outbox'(integer)')/$(md zella_review_claim_posts'(integer)')/$(md zella_retry_failed'(uuid,text,uuid)')" = "$MO/$RP/$RF" ] \
  && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_sends'")" = 0 ] && ok "rollback: the three live versions back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md zella_meta_claim_outbox'(integer)')" = "$MO" ] && ok "rollback again changes nothing" || bad "rollback twice"
# backend review of #682 (P3): the apply checks an archive row already there, never "on conflict do nothing": a row
# that is not the live version it would archive is refused, changing nothing (as #267 and #291 do)
ARC() { q "select count(*) from public.zella_function_archive where migration = 'zella_payment_stop_sends'"; }
ALL() { echo "$(md zella_meta_claim_outbox'(integer)')/$(md zella_review_claim_posts'(integer)')/$(md zella_retry_failed'(uuid,text,uuid)')"; }
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5)
   select 'zella_payment_stop_sends', 'public.zella_review_claim_posts(integer)', replace(pg_get_functiondef('public.zella_review_claim_posts(integer)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '), '$RP'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(ALL)" = "$MO/$RP/$RF" ] && [ "$(ARC)" = 1 ] \
  && ok "apply refuses an archive row whose text is not the live version (stored md5 kept), changing nothing" || bad "apply stray archive: $(ALL) $(ARC)"
q "update public.zella_function_archive set definition = pg_get_functiondef('public.zella_review_claim_posts(integer)'::regprocedure), definition_md5 = 'f00f00f00f00f00f00f00f00f00f00f0'
   where migration = 'zella_payment_stop_sends'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(ALL)" = "$MO/$RP/$RF" ] && [ "$(ARC)" = 1 ] \
  && ok "apply refuses an archive row whose stored md5 is not the live version, changing nothing" || bad "apply stray md5: $(ALL) $(ARC)"
q "delete from public.zella_function_archive where migration = 'zella_payment_stop_sends'" > /dev/null
[ "$(q "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated']) r,
         unnest(array['public.zella_meta_claim_outbox(integer)', 'public.zella_review_claim_posts(integer)']) p")" = f ] && ok "still server only after the rollback" || bad "grants after rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md zella_meta_claim_outbox'(integer)')" = "$M1" ] && ok "applies again" || bad "reapply"
MINE=$(ALL)
# backend review of #682 (P3): an archived copy missing while this file's version is installed is ROLLBACK_ARCHIVE_MISSING
# (not drift), and a re-run of the file refuses too; a changed copy (its stored md5 kept) is ROLLBACK_DRIFT and the
# re-run refuses; the archive table itself gone is ROLLBACK_ARCHIVE_MISSING. Each changes nothing.
q "update public.zella_function_archive set migration = 'zph12_hidden' where migration = 'zella_payment_stop_sends' and signature = 'public.zella_review_claim_posts(integer)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING*archived* ]] && [ "$(ALL)" = "$MINE" ] && [ "$(ARC)" = 2 ] \
  && ok "rollback refuses ROLLBACK_ARCHIVE_MISSING when an archived copy is missing, changing nothing" || bad "rb archive missing: $(ALL) $(ARC)"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(ALL)" = "$MINE" ] && [ "$(ARC)" = 2 ] \
  && ok "apply again refuses while this file's version is installed and its archived original is missing, changing nothing" || bad "reapply archive missing: $(ARC)"
q "update public.zella_function_archive set migration = 'zella_payment_stop_sends' where migration = 'zph12_hidden'" > /dev/null
q "update public.zella_function_archive set definition = replace(definition, 'AS \$function\$', 'AS \$function\$ ') where migration = 'zella_payment_stop_sends' and signature = 'public.zella_retry_failed(uuid,text,uuid)'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(ALL)" = "$MINE" ] && [ "$(ARC)" = 3 ] \
  && ok "rollback refuses a changed archived copy (stored md5 kept) as ROLLBACK_DRIFT before running anything, changing nothing" || bad "rb archive changed: $(ALL) $(ARC)"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*archive* ]] && [ "$(ALL)" = "$MINE" ] && ok "apply again refuses a changed archived copy, changing nothing" || bad "reapply archive changed"
q "update public.zella_function_archive set definition = replace(definition, 'AS \$function\$ ', 'AS \$function\$') where migration = 'zella_payment_stop_sends' and signature = 'public.zella_retry_failed(uuid,text,uuid)'" > /dev/null
q "alter table public.zella_function_archive rename to zella_function_archive_zph12" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(ALL)" = "$MINE" ] \
  && ok "rollback refuses ROLLBACK_ARCHIVE_MISSING when zella_function_archive itself is missing, changing nothing" || bad "rb archive table missing: $(ALL)"
q "alter table public.zella_function_archive_zph12 rename to zella_function_archive" > /dev/null
[ "$(ARC)" = 3 ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(ALL)" = "$MINE" ] && ok "with its archive whole again, apply again changes nothing" || bad "reapply whole: $(ARC)"
# drift: a function changed by hand makes both the file and the rollback refuse
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_review_claim_posts(integer)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a function changed by hand: the file and its rollback both refuse (DB-3)" || bad "drift"
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
