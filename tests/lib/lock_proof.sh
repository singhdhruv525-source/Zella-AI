# Zella Voice tests: lock proofs (AI-12), as tests/payment_stop_calls/run.sh keeps them. Sourced after
# tests/lib/aiphone_fixtures.sh (it uses P, q, bad and finish). A session with a run-unique application name holds its
# locks in an open transaction, fed through a FIFO so it stays open without any sleep; every wait reads pg_locks after
# pg_stat_clear_snapshot(), only for this run's own application names, for 20 seconds at most. Sets zclaim_on_exit
# (tests/lib/name_claim.sh), so a held transaction is ended and the FIFOs removed before the run's drops.
LK_DIR=$(mktemp -d); LK_FD=""; LK_PID=""; LK_N=0; LK_FIFO=""
lk_begin() {   # application name, statements: run in a transaction that stays open until lk_end (its output in $LK_FIFO.out)
  LK_N=$((LK_N + 1)); LK_FIFO="$LK_DIR/$1.$LK_N"   # named by the application name: unique also when called in a subshell
  mkfifo "$LK_FIFO" || { bad "lock proof: no FIFO for $1"; finish; exit 1; }
  PGAPPNAME=$1 "${P[@]}" -f "$LK_FIFO" > "$LK_FIFO.out" 2>&1 & LK_PID=$!
  exec {LK_FD}> "$LK_FIFO"
  ( printf 'begin;\n%s\n' "$2" >&"$LK_FD" ) 2> /dev/null; }
lk_end() {   # commit or rollback the open transaction; its session's exit status (a write to a session that already
  # ended goes to a subshell, never ending the run)
  local rc=0
  [ -n "$LK_FD" ] || return 0
  ( printf '%s;\n' "${1:-commit}" >&"$LK_FD" ) 2> /dev/null; exec {LK_FD}>&-; LK_FD=""
  wait "$LK_PID" 2> /dev/null || rc=$?; LK_PID=""; return $rc; }
lk_seen() {   # application name, a condition on pg_locks l: t once a session of that name has such a lock, else f
  local w="select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '$1' and ($2)"
  "${P[@]}" -c "do \$\$ declare t0 timestamptz := clock_timestamp(); begin
      loop perform pg_stat_clear_snapshot(); exit when exists ($w) or clock_timestamp() > t0 + interval '20 seconds'; end loop; end \$\$" \
    -c "select pg_stat_clear_snapshot()" -c "select exists ($w)" | tail -1; }
zclaim_on_exit() { lk_end rollback; rm -rf "$LK_DIR"; return 0; }

# The two payment stop rollback checks every part's rollback must pass (CodeAnt on #679, the same race found in #682).
# $1 the rollback file, $2 the run's tag (application names are $2_<role>), $3 a command printing the fingerprint of
# the installed functions, $4 that fingerprint once rolled back. The installed version must be this file's (applied),
# with payment_stop_live off and no request waiting.
#  1. A request to turn the switch on that expires while the rollback waits for its locks no longer blocks it: the
#     rollback's transaction starts, then waits for the schema change lock (held here, seen in pg_locks); a request
#     made after that start expires a second later; the lock is released. Judged by now() (the transaction's start) it
#     would still be waiting; by clock_timestamp() it has expired, so the rollback runs. Prints "ok" or the failure.
#  2. The rollback reads the switch's row FOR SHARE, so a direct UPDATE that would turn the stop on after its check
#     waits for the rollback to end. The rollback is held inside its 2 second lock wait (another session holds a table
#     it takes after its switch check: $5, by default zella_function_archive, with the statement $6, by default an
#     ACCESS EXCLUSIVE lock of it); an UPDATE of the switch's row (to the same value)
#     is then seen waiting on that row, until the rollback stops on its lock timeout, changing nothing. Synced on
#     pg_locks, never on sleeps; the rollback is capped at 30 seconds so a rollback without the timeout can't hang the run.
ps_expired_request() {
  local rb=$1 tag=$2 fpc=$3 want=$4 h w rc=0 pid
  lk_begin "${tag}_rqhold" "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
  h=$(lk_seen "${tag}_rqhold" "l.granted and l.locktype = 'advisory'")
  PGAPPNAME=${tag}_rqrun timeout 30 "${P[@]}" -f "$rb" > "$LK_DIR/${tag}_rq.out" 2>&1 & pid=$!
  w=$(lk_seen "${tag}_rqrun" "not l.granted and l.locktype = 'advisory'")
  q "insert into public.live_switch_requests (switch_key, reason, requested_by, expires_at)
     values ('payment_stop_live', '${tag} expiring request', '${U}1', clock_timestamp() + interval '1 second')" > /dev/null || echo "request not made"
  q "do \$\$ begin loop exit when clock_timestamp() > (select expires_at from public.live_switch_requests where reason = '${tag} expiring request'); end loop; end \$\$" > /dev/null
  lk_end commit; wait "$pid" || rc=$?
  q "update public.live_switch_requests set status = 'expired' where reason = '${tag} expiring request'" > /dev/null
  if [ "$h/$w/$rc" = "t/t/0" ] && [ "$($fpc)" = "$want" ]; then echo ok
  else echo "held $h, waited $w, exit $rc, $(grep -m1 ERROR "$LK_DIR/${tag}_rq.out") $($fpc)"; fi; }
ps_switch_row() {
  local rb=$1 tag=$2 fpc=$3 want=$4 tbl=${5:-public.zella_function_archive} h w u rc=0 pid upid
  local hold=${6:-lock table $tbl in access exclusive mode;}
  lk_begin "${tag}_srhold" "$hold"
  h=$(lk_seen "${tag}_srhold" "l.granted and l.relation = '$tbl'::regclass")
  PGAPPNAME=${tag}_srrun timeout 30 "${P[@]}" -f "$rb" > "$LK_DIR/${tag}_sr.out" 2>&1 & pid=$!
  w=$(lk_seen "${tag}_srrun" "not l.granted and l.relation = '$tbl'::regclass")
  PGAPPNAME=${tag}_srupd timeout 40 "${P[@]}" -c "update public.platform_settings set value = value where key = 'payment_stop_live'" > "$LK_DIR/${tag}_su.out" 2>&1 & upid=$!
  u=$(lk_seen "${tag}_srupd" "not l.granted and l.locktype = 'transactionid'")
  # the holder stays until the rollback stops on its 2 second lock timeout (nothing changed); only then is it released
  wait "$pid" 2> /dev/null || rc=$?; lk_end rollback; wait "$upid" 2> /dev/null
  if [ "$h/$w/$u" = "t/t/t" ] && [ "$rc" != 0 ] && grep -q 'lock timeout' "$LK_DIR/${tag}_sr.out" && [ "$($fpc)" = "$want" ]; then echo ok
  else echo "held $h, rollback waited $w, update waited $u, exit $rc, $(grep -m1 ERROR "$LK_DIR/${tag}_sr.out") $($fpc)"; fi; }
