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
# a scripted answer per query kind, one line each time (the template checks, CodeAnt P2s on #288)
if [ -n "${STUB_ROWS:-}" ] && [[ "$*" == *shobj_description* ]]; then head -1 "$STUB_ROWS"; sed -i 1d "$STUB_ROWS"; fi
[ -n "${STUB_CONNS:-}" ] && [[ "$*" == *pg_stat_activity* ]] && echo "$STUB_CONNS"
[ -n "${STUB_LOOKUP:-}" ] && [[ "$*" == *datistemplate* ]] && echo "$STUB_LOOKUP"
exit 0
EOF
chmod +x "$T/bin/psql"
# zella_trusted_psql finds psql through pg_config: point it at the stub too, so nothing reaches a server
printf '#!/usr/bin/env bash
[ "$1" = --bindir ] && echo "%s"
' "$T/bin" > "$T/bin/pg_config"; chmod +x "$T/bin/pg_config"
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

# restore.sh records the new database's OID only when the lookup succeeds and gives a number (CodeAnt P2 on #288): a
# failed or empty lookup stops it with a FAIL line, nothing recorded
for c in fail empty; do
  : > "$STUB_LOG"; : > "$T/oid"
  if [ $c = fail ]; then f="select oid from pg_database"; else f=__never__; fi
  out=$(STUB_FAIL="$f" ZRESTORE_OID_FILE="$T/oid" "$REAL_REPO/sql/baseline/restore.sh" zc5stub 2>&1); code=$?
  [ "$code" != 0 ] && [ ! -s "$T/oid" ] && [[ "$out" == *"FAIL"* ]] && ! grep -q "00_supabase_stubs\|-d zc5stub" "$STUB_LOG" \
    && ok "restore.sh stops when the new database's OID lookup is $c (nothing recorded, nothing restored)" || bad "restore.sh with an OID lookup that is $c: exit $code; oid file [$(cat "$T/oid")]; $out"
done

# zella_own_db_cleanup tells a failed lookup from no row (CodeAnt P2 on #288): it fails and keeps its list, so nothing
# this run made is forgotten
printf 'zc5own 12345\n' > "$T/own"; : > "$STUB_LOG"
out=$(ZELLA_OWN_DBS="$T/own" STUB_FAIL="select oid || '|'" bash -c '. "$0"; zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
[ "$code" != 0 ] && [ -s "$T/own" ] && [[ "$out" == *FAIL* ]] && ! grep -q "drop database" "$STUB_LOG" \
  && ok "a failed lookup in the cleanup fails it and keeps the list (nothing dropped, nothing forgotten)" || bad "cleanup lookup failure: exit $code; list [$(cat "$T/own" 2>/dev/null)]; $out"

# zella_drop_own_template checks the template again once it holds its lock (CodeAnt P2 on #288): if its OID or comment
# changed meanwhile (another database under that name), it is refused and never unmarked or dropped
printf '123|abcdef012345 owner=run1 oid=123\n999|abcdef012345 owner=run1 oid=999\n' > "$T/rows"; : > "$STUB_LOG"
out=$(STUB_ROWS="$T/rows" STUB_CONNS=0 ZPG_LOCK_DIR="$T/locks" ZPG_TEMPLATE=zc5tpl ZPG_RUN_ID=run1 bash -c '. "$0"; zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zc5tpl' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
[ "$code" != 0 ] && [[ "$out" == *REFUSED* ]] && ! grep -q "is_template false\|drop database" "$STUB_LOG" \
  && ok "a template whose OID changed while its lock was taken is refused, never unmarked or dropped" || bad "template recheck: exit $code; $out; $(grep -m1 'is_template false\|drop database' "$STUB_LOG")"
# and the same template, unchanged, is still dropped (the check passes on the same OID and comment)
printf '123|abcdef012345 owner=run1 oid=123\n123|abcdef012345 owner=run1 oid=123\n' > "$T/rows"; : > "$STUB_LOG"
out=$(STUB_ROWS="$T/rows" STUB_CONNS=0 ZPG_LOCK_DIR="$T/locks" ZPG_TEMPLATE=zc5tpl ZPG_RUN_ID=run1 bash -c '. "$0"; zella_drop_own_template "$ZPG_HOST" "$ZPG_PORT" zc5tpl' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
[ "$code" = 0 ] && grep -q "is_template false" "$STUB_LOG" && grep -q "drop database" "$STUB_LOG" \
  && ok "an unchanged template is still unmarked and dropped after the recheck" || bad "template recheck, unchanged: exit $code; $out"

# every script that keeps its own database list and calls build_live.sh exports the list first (CodeAnt P2 on #288),
# so build_live records what it builds there and never drops an existing database that isn't on it
unexp=""
for f in $(grep -rl 'build_live.sh' "$REAL_REPO/tests" "$REAL_REPO/sql" --include=*.sh); do
  grep -qE '^[[:space:]]*(export )?ZELLA_OWN_DBS=|; ZELLA_OWN_DBS=' "$f" || continue
  b=$(grep -nE '"\$REPO/tests/lib/build_live.sh"|tests/lib/build_live.sh"? ' "$f" | grep -vE '^[0-9]+:[[:space:]]*(#|echo )' | head -1 | cut -d: -f1)   # a call, not a comment or a message
  e=$(grep -nE 'export ZELLA_OWN_DBS' "$f" | head -1 | cut -d: -f1)
  [ -n "$b" ] || continue
  [ -n "$e" ] && [ "$e" -le "$b" ] || unexp="$unexp ${f#$REAL_REPO/}"
done
[ -z "$unexp" ] && ok "every script with its own database list exports it before it calls build_live.sh" || bad "ZELLA_OWN_DBS not exported before build_live.sh in:$unexp"

# EXIT handling (the coordinator's ruling on #288): a script that tracks its own databases (ZELLA_OWN_DBS or the
# zella_own_db_* helpers) installs it only through zella_install_cleanup_trap (tests/lib/isolated_guard.sh), which
# chains the script's own extra cleanup, drops the run's databases by recorded OID, prints FAIL and exits non-zero when
# that fails. So the check needs no shell parsing: in such a script, the word trap anywhere outside a comment line
# (any form, any signal spec, trap -, inside a function or an if) is refused, and so is a script that never installs the
# helper. tests/lib/build_live.sh is the one exception: it records into its caller's list and must never drop the
# caller's databases; its traps clean only its own temporary file and swap names
own_trap_scan() { # root: prints the offending scripts' paths
  local root=$1 rel body
  while read -r rel; do
    case "$rel" in tests/lib/isolated_guard.sh|tests/lib/helpers_test.sh|tests/lib/build_live.sh) continue ;; esac
    body=$(grep -vE '^[[:space:]]*#' "$root/$rel")
    grep -qE 'ZELLA_OWN_DBS|zella_own_db_' <<< "$body" || continue
    if grep -qwE 'trap' <<< "$body" || ! grep -qE 'zella_install_cleanup_trap|zella_live_copy' <<< "$body"; then printf '%s ' "$rel"; fi
  done < <(cd "$root" && find tests sql -name '*.sh' 2> /dev/null | sort)
}
scan=$(own_trap_scan "$REAL_REPO")
[ -z "$scan" ] && ok "every script that tracks its own databases handles its exit only through zella_install_cleanup_trap" || bad "scripts with their own trap or no cleanup helper: $scan"
# the reviewer's fixtures (rv16 on #288): every one is refused, ok_loud.sh too (a trap of its own, however loud); a
# script that installs only the helper passes, and one with a list but no helper is refused
FXD="$T/fx"; mkdir -p "$FXD/tests/a" "$FXD/sql"
awk -v d="$FXD/tests/a" '/^### /{f=d "/" $2; next} {print > f}' <<'FIXTURES'
### l0_plain.sh
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1' EXIT
### l0b_noexit.sh
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"' EXIT
### l1_then.sh
if true; then trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1' EXIT; fi
### l2_dashdash.sh
trap -- 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1' EXIT
### l3_zero.sh
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1' 0
### l4_function_kw.sh
function cl { zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1; }
trap cl EXIT
### l5_space_paren.sh
cl () { zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1; }
trap cl EXIT
### l6_nested.sh
inner() { zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" > /dev/null 2>&1; }
outer() { inner; }
trap outer EXIT
### l7_subshell.sh
trap '( zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo FAIL; exit 1; } )' EXIT
### ok_loud.sh
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo FAIL; exit 1; }' EXIT
### v1_replaced.sh
export ZELLA_OWN_DBS
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo F; exit 1; }' EXIT
trap 'rm -f x' EXIT
### v2_reset.sh
export ZELLA_OWN_DBS
trap 'zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo F; exit 1; }' EXIT
trap - EXIT
### v3_brace.sh
export ZELLA_OWN_DBS
cl() {
  if true; then
    echo x
  fi
}
other() {
  zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"
}
trap cl EXIT
### v4_then_nocleanup.sh
export ZELLA_OWN_DBS
if true; then trap 'rm -f x' EXIT; fi
### good.sh
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
zella_install_cleanup_trap 'rm -f x'
### nohelper.sh
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
FIXTURES
want="$(cd "$FXD/tests/a" && ls | grep -vx good.sh | sed 's|^|tests/a/|' | sort | tr '\n' ' ')"
got=$(own_trap_scan "$FXD")
[ "$got" = "$want" ] && [ "$(ls "$FXD/tests/a" | wc -l)" = 16 ] \
  && ok "the scan refuses all 14 reviewer fixtures (any trap form, any signal, trap -, in a function or an if) and a list without the helper; the helper alone passes" \
  || bad "fixture scan: got [$got] want [$want]"
# the helper itself: the extra cleanup runs first; a failed cleanup prints FAIL and exits non-zero; otherwise the
# script's own exit status is kept
printf 'zc5ti 12345\n' > "$T/own2"; : > "$STUB_LOG"
out=$(ZELLA_OWN_DBS="$T/own2" STUB_FAIL="select oid || '|'" bash -c '. "$0"; zella_install_cleanup_trap "echo EXTRA"; exit 0' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
[ "$code" = 1 ] && [[ "$out" == *EXTRA*"FAIL cleanup"* ]] && ok "zella_install_cleanup_trap: the extra cleanup runs first; a failed cleanup prints FAIL and exits 1" \
  || bad "cleanup helper on a failed cleanup: exit $code; [$out]"
: > "$T/own3e"
out=$(ZELLA_OWN_DBS="$T/own3e" bash -c '. "$0"; zella_install_cleanup_trap "echo EXTRA"; exit 3' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
[ "$code" = 3 ] && [ "$out" = EXTRA ] && ok "zella_install_cleanup_trap keeps the script's exit status when its cleanup succeeds" || bad "cleanup helper on success: exit $code; [$out]"

# a cleanup that can't drop a database it made keeps its list (CodeAnt P2 on #288): the plain database's drop fails,
# and a template's own drop fails; each fails the cleanup and the list stays, so nothing is forgotten
for c in plain template; do
  printf 'zc5own 123\n' > "$T/own3"; : > "$STUB_LOG"
  if [ $c = plain ]; then lk='123|f'; sf='drop database'; else lk='123|t'; sf='shobj_description'; fi
  out=$(ZELLA_OWN_DBS="$T/own3" STUB_LOOKUP="$lk" STUB_FAIL="$sf" bash -c '. "$0"; zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT"' "$REAL_REPO/tests/lib/isolated_guard.sh" 2>&1); code=$?
  [ "$code" != 0 ] && [ -s "$T/own3" ] && [[ "$out" == *FAIL* ]] \
    && ok "a cleanup whose $c drop fails fails and keeps its list" || bad "cleanup with a failed $c drop: exit $code; list [$(cat "$T/own3" 2>/dev/null)]; $out"
done

# every script that builds the same database more than once (tests/lib/build_live.sh, directly or through its own
# builder function) exports its own list before its first build (CodeAnt P1 on #288): else build_live refuses the
# second build of a database it doesn't know is the caller's
multi=$(python3 - "$REAL_REPO" <<'PY'
import os, re, sys, collections
root = sys.argv[1]; bad = []
call = re.compile(r'build_live\.sh"?\s+("?[^\s;|&)]+"?)')
for d in ('tests', 'sql'):
    for dp, _, fs in os.walk(os.path.join(root, d)):
        for f in fs:
            if not f.endswith('.sh') or f in ('build_live.sh', 'build_live_template_test.sh', 'helpers_test.sh'): continue
            p = os.path.join(dp, f); L = open(p, errors='replace').read().split('\n')
            live = [(i, l) for i, l in enumerate(L) if not l.lstrip().startswith(('#', 'echo ')) and 'build_live.sh' in l]
            targets = collections.Counter(); firsts = []
            for i, l in live:
                m = call.search(l)
                if not m: continue
                t = m.group(1).strip('"'); firsts.append(i)
                fn = re.match(r'\s*([a-z_0-9]+)\(\)\s*\{', l) or next((re.match(r'([a-z_0-9]+)\(\)\s*\{', L[j]) for j in range(i, max(i - 4, -1), -1) if re.match(r'[a-z_0-9]+\(\)\s*\{', L[j])), None)
                if t in ('$1', '${1}') and fn:
                    for j, k in enumerate(L):
                        mm = re.search(r'(?:^|[\s;(&|])' + fn.group(1) + r'\s+("?[^\s;|&)]+"?)', k)
                        if mm and not k.lstrip().startswith('#') and j != i: targets[mm.group(1).strip('"')] += 1; firsts.append(j)
                else: targets[t] += 1
            if any(n > 1 for n in targets.values()):
                ex = [i for i, l in enumerate(L) if re.search(r'export ZELLA_OWN_DBS', l)]
                if not ex or ex[0] > min(firsts): bad.append(os.path.relpath(p, root))
print(' '.join(sorted(bad)))
PY
)
[ -z "$multi" ] && ok "every script that builds the same database more than once exports its own list before its first build" || bad "multi-build scripts without an exported list first: $multi"



echo "$((17 - fails)) passed, $fails failed"; [ "$fails" = 0 ]
