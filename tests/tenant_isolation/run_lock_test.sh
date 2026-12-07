#!/usr/bin/env bash
# Two proof runs given the same ZTI_DB never share it: the second waits until the first has built, tested and dropped
# it, so each reports its full inventory and neither drops the other's database (CodeAnt on #709). Isolated Postgres
# only (tests/lib/isolated_guard.sh). Usage: tests/tenant_isolation/run_lock_test.sh   (ZTI_LOCK_DB names the database)
# No timing luck: a psql wrapper pauses each run for 5 seconds just before its proof file, after its build, which is
# where a second run used to rebuild the database under the first and the first's cleanup dropped the second's.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTI_LOCK_DB:-zti_proof_lock_$$}
# before any psql call or cleanup: the isolated test server only and a test database name (it also clears the libpq
# settings that could send a connection elsewhere), never the build template; otherwise nothing is dropped (CodeAnt on #709)
. "$HERE/../lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
[ "$DB" = "${ZPG_TEMPLATE:-zlive}" ] && { echo "FAIL ZTI_LOCK_DB must not be the build template ($DB)"; exit 1; }
[[ "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$DB'")" =~ ^[0-9a-f]{12}( |$) ]] \
  && { echo "FAIL ZTI_LOCK_DB $DB is a template of other tests; choose another name"; exit 1; }
T=$(mktemp -d) || exit 1
REAL_PSQL=$(command -v psql) || { echo "FAIL psql not found"; exit 1; }
# each run drops only the database it built (its OID); this test never drops by name, it reports one left behind
# (CodeAnt P2 on #288, conduct 19)
trap 'rm -rf "$T"' EXIT
mkdir "$T/bin" && cat > "$T/bin/psql" <<EOF
#!/usr/bin/env bash
for a in "\$@"; do case "\$a" in */proof_test.sql) sleep 5;; esac; done
exec "$REAL_PSQL" "\$@"
EOF
chmod +x "$T/bin/psql"
PATH="$T/bin:$PATH" ZTI_DB=$DB "$HERE/run.sh" > "$T/1" 2>&1 & p1=$!
sleep 1
PATH="$T/bin:$PATH" ZTI_DB=$DB "$HERE/run.sh" > "$T/2" 2>&1 & p2=$!
wait $p1 $p2
fails=0
for r in 1 2; do
  if grep -qE '^[0-9]+ passed, [0-9]+ known failures$' "$T/$r" && ! grep -qE '^FAIL' "$T/$r"; then
    echo "PASS run $r reported its full inventory: $(tail -1 "$T/$r")"
  else
    echo "FAIL run $r: $(grep -E '^FAIL|ERROR' "$T/$r" | head -2 | tr '\n' ' ')"; fails=$((fails + 1))
  fi
done
left=$("$REAL_PSQL" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_database where datname = '$DB'")
[ "$left" = 0 ] && echo "PASS the database is dropped after both runs" || { echo "FAIL $DB is left behind"; fails=$((fails + 1)); }
[ $fails = 0 ]
