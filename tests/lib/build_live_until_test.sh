#!/usr/bin/env bash
# tests/lib/build_live.sh --until <applied file> never builds production now instead (23 Dec 2026). It looked the name up with
# "printf | grep -q" under pipefail: grep left at its match, the writer died of SIGPIPE, the pipe counted as "not found", and the
# build went on to today's state, exit 0, without a word. About 3 builds in 100 on a busy server, so suites failed, or passed, at
# random. Here it happens every time: the list is far longer than a pipe holds and the name asked for is its first line, so a
# writer that is a pipe is always still writing when grep leaves. The file after it stops the build, so a build that went past the
# name says so. Isolated server only (QA-1); a tree of its own in a temporary directory; no real file of sql/ is applied.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zbl_until_$$; export ZPG_TEMPLATE=zbl_untilt_$$; unset ZPG_STATE_CACHE ZLIVE_PLANT ZELLA_NAME_CLAIMED ZELLA_NAME_KEEP_TEMPLATE ZELLA_NAME_CLAIM_OIDS
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
T=$(mktemp -d)
trap 'rm -rf "$T"; for d in "$DB" "$ZPG_TEMPLATE"; do "${PQ[@]}" -d postgres -c "drop database if exists \"$d\"" > /dev/null 2>&1; done' EXIT
fails=0; ok() { echo "PASS build_live --until: $*"; }; bad() { echo "FAIL build_live --until: $*"; fails=$((fails + 1)); }
mkdir -p "$T/tests" "$T/sql"; cp -r "$REPO/tests/lib" "$T/tests/lib"; cp -r "$REPO/sql/baseline" "$REPO/sql/live" "$T/sql/"
long=$(printf 'n%.0s' {1..100})
echo "select 1;" > "$T/sql/zt_first.sql"; echo "do \$\$ begin raise exception 'ZT_WENT_PAST'; end \$\$;" > "$T/sql/zt_next.sql"; echo "select 1;" > "$T/sql/zt_pending.sql"
{ echo zt_first; echo zt_next; for i in $(seq 3000); do echo "zt_${long}_$i"; done; } > "$T/sql/MANIFEST"
(cd "$T/sql" && sed -n '3,$p' MANIFEST | sed 's/$/.sql/' | xargs touch)
for i in 1 2 3; do
  out=$("$T/tests/lib/build_live.sh" "$DB" --until zt_first 2>&1); rc=$?
  [ $rc = 0 ] && [ "$("${PQ[@]}" -d "$DB" -c "select to_regclass('public.businesses') is not null")" = t ] && ok "an applied file gets the state just before it (build $i of 3)" \
    || bad "build $i of 3 went past the file asked for (exit $rc): $(tail -1 <<< "$out")"
done
# the same build for a file that isn't applied yet is production now, so it does reach the next file: the check above can fail
out=$("$T/tests/lib/build_live.sh" "$DB" --until zt_pending 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *ZT_WENT_PAST* ]] && ok "a file that isn't applied yet gets production now" || bad "pending file (exit $rc): $(tail -1 <<< "$out")"
[ "$fails" = 0 ]
