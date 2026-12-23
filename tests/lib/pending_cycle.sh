#!/usr/bin/env bash
# Sourced by the suite of a file that is built but not applied. Gives the usual parts on an isolated copy of production now
# (tests/lib/build_live.sh), never production (QA-1); test data only (SEC-4).
#   pcy_start <file without .sql>   builds $DB (production now and the pending files before it); BEFORE=1 leaves the file out (the failing run). Once the file is in sql/MANIFEST the
#                                   copy is the state just before it
#   pcy_cycle                       isolation refused, applied twice, exact rollback twice, applied again
#   pcy_drift <statement>           after <statement> (it changes something the file guards) the file and the rollback both refuse
#   q, one, is, has, ok, bad, as <user> <aal>; pcy_end
pcy_start() {
  N=$1; F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"; fails=0; passes=0
  export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
  . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
  PG=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1); PD=("${PG[@]}" -d "$DB")
  trap '"${PG[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
  "$REPO/tests/lib/build_live.sh" "$DB" $(grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" && echo "--until $N") > /dev/null || { echo "FAIL build"; exit 1; }
  # still pending: the state it meets, after the pending files before it
  grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" || "$REPO/tests/lib/pending_until.sh" "$DB" "$N" || { echo "FAIL the pending files before it"; exit 1; }; }
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
has() { [[ "$2" == *"$3"* ]] && ok "$1" || bad "$1: got '$(head -c 300 <<< "$2")', expected it to say '$3'"; }
q() { "${PD[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
as() { echo "select set_config('request.jwt.claims', '{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"${2:-aal2}\"}', true); set local role authenticated;"; }
asq() { q "begin; $(as "$1") $2; commit" | sed '1d'; }   # one answer, as a signed-in person
# exact text, grants, triggers, indexes and archive, beside the app's own fingerprint
pcy_fp() { { "${PD[@]}" -f "$REPO/sql/live/fingerprint.sql" && "${PD[@]}" -c "select x from (select 'f' || oid::regprocedure || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, '') x from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f'
  union all select 't' || pg_get_triggerdef(oid) || tgenabled::text from pg_trigger where not tgisinternal union all select 'a' || migration || signature || definition_md5 from public.zella_function_archive) z order by x collate \"C\""; } || echo "none $RANDOM"; }
fp() { pcy_fp | md5sum | cut -c1-32; }
run() { "${PD[@]}" -f "$1" 2>&1; }
pcy_cycle() {
  local b a o; b=$(fp)
  [ "${BEFORE:-0}" = 1 ] && return
  o=$( { echo 'begin isolation level repeatable read;'; sed 's/^begin;$//' "$F"; } | "${PD[@]}" 2>&1); has "refused at any isolation but read committed" "$o" ISOLATION_REQUIRED; is "nothing changed by that" "$(fp)" "$b"
  o=$(run "$F") && ok "applies" || { bad "apply: $(grep -m2 ERROR <<< "$o")"; exit 1; }; a=$(fp); [ "$a" != "$b" ] || bad "it changed nothing"
  o=$(run "$F") && [ "$(fp)" = "$a" ] && ok "applies twice, the second changes nothing" || bad "second apply: $(grep -m1 ERROR <<< "$o")"
  o=$(run "$RB") && [ "$(fp)" = "$b" ] && ok "the rollback is exact" || bad "rollback: $(grep -m1 ERROR <<< "$o")"
  o=$(run "$RB") && [ "$(fp)" = "$b" ] && ok "and runs twice" || bad "second rollback: $(grep -m1 ERROR <<< "$o")"
  run "$F" > /dev/null && [ "$(fp)" = "$a" ] && ok "applies again after it" || bad "re-apply"; }
pcy_drift() { [ "${BEFORE:-0}" = 1 ] && return
  local o c; q "$1" > /dev/null; c=$(fp); o=$(run "$F"); has "a changed version stops the file" "$o" VERSION_MISMATCH; o=$(run "$RB"); has "and the rollback" "$o" ROLLBACK_DRIFT; is "neither changed anything" "$(fp)" "$c"; }
pcy_end() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
