#!/usr/bin/env bash
# zella_lock_dir asks nothing of a server that isn't the isolated one, and names no folder for it (CodeAnt on #985). A stand in
# psql writes down every call. Isolated server only (QA-1).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; H=${ZPG_HOST:-/var/lib/postgresql/zella-sec} P=${ZPG_PORT:-55433}; f=0
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; printf '#!/bin/bash\necho called >> "%s/calls"; echo 17\n' "$T" > "$T/psql"; chmod +x "$T/psql"
say() { if [ "$1" = 0 ]; then echo "PASS $2"; else echo "FAIL $2"; f=1; fi; }
for t in "db.example.com 5432" "localhost 5432" "/tmp/other 55433"; do
  for own in "" "$T/locks"; do
    out=$(PATH="$T:$PATH" ZPG_LOCK_DIR=$own bash -c '. "$1/tests/lib/isolated_guard.sh"; zella_lock_dir "$2" "$3" 2> /dev/null' _ "$REPO" ${t% *} ${t#* }); rc=$?
    # another local socket is told apart only by asking it which data folder it has, which is the isolation check itself
    [ $rc != 0 ] && [ -z "$out" ] && { [[ "$t" == /* ]] || [ ! -e "$T/calls" ]; }; say $? "$t${own:+ with its own lock folder}: refused$([[ "$t" == /* ]] || echo ", nothing asked")"; rm -f "$T/calls"
  done
done
out=$(bash -c '. "$1/tests/lib/isolated_guard.sh"; unset ZPG_LOCK_DIR; zella_lock_dir "$2" "$3"' _ "$REPO" "$H" "$P"); [[ "$out" == /tmp/zella-build-live-locks* ]]; say $? "the isolated server still gets its folder"
exit $f
