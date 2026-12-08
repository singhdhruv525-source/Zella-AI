#!/usr/bin/env bash
# Checks the shared test helpers' failure paths with psql replaced by a stub on PATH, so no database is contacted
# (CodeAnt, PR #606). The stub records every call, answers the isolated guard's query with the isolated cluster's
# data directory, and fails any call whose arguments match STUB_FAIL.
#   tests/lib/helpers_test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REAL_REPO="$(cd "$HERE/../.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
cat > "$T/bin/psql" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
[ -n "${STUB_FAIL:-}" ] && [[ "$*" == *"$STUB_FAIL"* ]] && { echo "ERROR: stub refused" >&2; exit 1; }
[[ "$*" == *inet_server_addr* ]] && echo /var/lib/postgresql/zella-sec/data
exit 0
EOF
chmod +x "$T/bin/psql"
export PATH="$T/bin:$PATH" STUB_LOG="$T/log" ZPG_HOST=/var/lib/postgresql/zella-sec ZPG_PORT=55433
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }

# build_full.sh never takes its own template "zfull" as the target: it would drop the template and copy it from itself
: > "$STUB_LOG"; STUB_FAIL= "$REAL_REPO/tests/lib/build_full.sh" zfull > "$T/out" 2>&1; code=$?
[ "$code" != 0 ] && ! grep -q "drop database if exists zfull" "$STUB_LOG" \
  && ok "build_full.sh refuses its own template zfull as the target, before dropping anything" || bad "build_full.sh zfull: exit $code; $(grep -m1 drop "$STUB_LOG")"

# nor any other shared template or reference database, which other suites copy from (CodeAnt on #606)
for t in zbase zprod3 zstg zdocs zvoice zlive zcar_main zloc_live zemail_live zbill_live zpb_live_tpl; do
  : > "$STUB_LOG"; STUB_FAIL= "$REAL_REPO/tests/lib/build_full.sh" "$t" > "$T/out" 2>&1; code=$?
  [ "$code" != 0 ] && ! grep -q "drop database" "$STUB_LOG" || bad "build_full.sh $t: exit $code; $(grep -m1 drop "$STUB_LOG")"
done
ok "build_full.sh refuses every shared template name (zbase, zprod3, ..., any *_live or *_tpl) before dropping anything"

# zella_restore_with_fixes stops the calling script with a FAIL line when the industry seed fails
mkdir -p "$T/repo/sql/baseline" "$T/repo/tests/calls"; printf '#!/usr/bin/env bash\nexit 0\n' > "$T/repo/sql/baseline/restore.sh"; chmod +x "$T/repo/sql/baseline/restore.sh"
: > "$STUB_LOG"; out=$(REPO="$T/repo" STUB_FAIL=industries_seed bash -c '. "$0"; zella_restore_with_fixes zc5stub; echo "went on"' "$REAL_REPO/tests/lib/seventeen.sh" 2>&1); code=$?
[ "$code" != 0 ] && [[ "$out" == *FAIL* ]] && [[ "$out" != *"went on"* ]] \
  && ok "a failed industry seed stops the calling script with a FAIL line" || bad "seed failure: exit $code; $out"

# zella_admin_copy prints its FAIL line when the copy can't be recreated from the template
: > "$STUB_LOG"; out=$(REPO="$REAL_REPO" DB=zc5stub TEMPLATE=zc5stubtpl STUB_FAIL="create database" bash -c 'P=(psql -qtAX); . "$0"; zella_admin_copy /dev/null; echo "went on"' "$REAL_REPO/tests/lib/admin_copy.sh" 2>&1); code=$?
[ "$code" != 0 ] && [[ "$out" == *FAIL* ]] && [[ "$out" != *"went on"* ]] \
  && ok "a copy that can't be recreated stops the script with a FAIL line" || bad "admin copy: exit $code; $out"

# the tenant business id suite names its scratch databases after DB, so two runs with different DB never share one
! grep -q "ztenantbizorphan\|ztenantbizrb" "$REAL_REPO/tests/tenant_business_id/run.sh" \
  && ok "tests/tenant_business_id names its scratch databases after DB" || bad "tenant_business_id has fixed scratch database names"

echo "$((4 - fails)) passed, $fails failed"; [ "$fails" = 0 ]
