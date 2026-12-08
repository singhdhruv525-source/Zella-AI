#!/usr/bin/env bash
# Sourced by tests that race two schema changes on the project's schema change lock (zella_schema_change) and check
# the second waits for the first. Needs P (the psql command array for the test database), DB, GATE (the gate
# session's application name) and LOCK (the lock's key expression). Isolated test server only (QA-1).
#   KEY                      the lock's key as a number
#   waitlocks <n> <cond>     waits up to 10 s for <n> sessions <granted / not granted> the lock in DB; fails otherwise
#   GATE_SQL                 what the gate session runs: take the gate lock, then wait until it is ended
#   gate_held                1 once the gate lock is granted to the gate session itself
KEY=$("${P[@]}" -c "select $LOCK")
waitlocks() { local k=0; until [ "$("${P[@]}" -c "select count(*) from pg_locks l join pg_database d on d.oid = l.database
  where l.locktype = 'advisory' and d.datname = '$DB' and ((l.classid::bigint << 32) | l.objid::bigint) = $KEY and $2")" -ge "$1" ]; do
  k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
GATE_SQL="select pg_advisory_lock(hashtextextended('$GATE', 0)); do \$\$ begin loop perform pg_sleep(1); end loop; end \$\$;"
gate_held() {
  "${P[@]}" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.application_name = '$GATE' and a.datname = '$DB' and l.locktype = 'advisory' and l.granted
      and ((l.classid::bigint << 32) | l.objid::bigint) = hashtextextended('$GATE', 0)"
}
