# zdrop: drops a test database only when it is still the one with the recorded OID, in one step. Used by
# tests/fallback_number_required/run.sh for its own databases and by tests/fallback_number_required/cleanup_test.sh for
# what its runs leave behind (CodeAnt on #681). Needs PQ (psql on the isolated server's postgres database), dboid
# (prints a name's OID, empty when none, fails when the lookup failed) and ZSFX (this run's suffix). Isolated server only.
#
# $1 a database name, $2 its OID as recorded ('' = not recorded: nothing is dropped). PostgreSQL drops a database only by
# name, so the OID check and the drop are one step: in one transaction the database is renamed to a name only this run
# uses (with its OID in it) and its OID checked; the rename holds the database's lock until commit, and another OID rolls
# the rename back, so that database is kept. Only the renamed one is then dropped; its sessions are ended by OID first,
# and a template is unmarked. Returns 1, and the caller fails the run, when a database is left behind: no answer, a
# failed drop, or a database under the name that isn't the recorded one (replaced meanwhile: it is kept, and the run
# fails, as #283 does).
zdrop() {
  local o tmp="zdrop_${2}_$ZSFX" out try
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if this run made it"; return 1; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  for try in 1 2 3 4 5; do
    "${PQ[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where datid = $2 and pid <> pg_backend_pid()" > /dev/null 2>&1
    out=$("${PQ[@]}" -c "do \$z\$ begin
        execute format('alter database %I rename to %I', '$1', '$tmp');
        if (select oid from pg_database where datname = '$tmp') is distinct from $2 then raise exception 'ZDROP_NOT_OURS'; end if;
        execute format('alter database %I is_template false', '$tmp');
      end \$z\$" 2>&1) && break
    [[ "$out" == *ZDROP_NOT_OURS* ]] && { echo "FAIL cleanup: $1 is not the database this run made (OID now $(dboid "$1" 2> /dev/null), made $2); it is kept"; return 1; }
    [[ "$out" == *"does not exist"* ]] && [ -z "$(dboid "$1")" ] && return 0   # gone meanwhile
    out="rename: $out"
  done
  [[ "$out" == rename:* ]] && { echo "FAIL cleanup: could not drop $1 (made by this run, OID $2): ${out#rename: }"; return 1; }
  "${PQ[@]}" -c "drop database \"$tmp\" with (force)" > /dev/null 2>&1
  [ "$("${PQ[@]}" -c "select count(*) from pg_database where oid = $2")" = 0 ] \
    || { echo "FAIL cleanup: could not drop $1 (made by this run, OID $2, now named $tmp); drop it by that name"; return 1; }
}
