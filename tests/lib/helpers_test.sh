#!/usr/bin/env bash
# Checks the shared test helpers' failure paths with psql replaced by a stub on PATH, so no database is contacted
# (CodeAnt, PR #606). The stub records every call, answers the isolated guard's query with the isolated cluster's
# data directory, and fails any call whose arguments match STUB_FAIL.
#   tests/lib/helpers_test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REAL_REPO="$(cd "$HERE/../.." && pwd)"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export TMPDIR=$T   # every list, owner file and temporary file the cases make lands here and goes with it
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
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }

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

# EXIT handling (the coordinator's rulings on #288). The main defence is at run time (tests/lib/isolated_guard.sh):
# zella_own_db_create, zella_own_db_copy and every path that records a database in a run's list refuse unless
# zella_install_cleanup_trap is this process's EXIT trap and the list is the one it cleans (or, in a tool the run starts
# such as build_live.sh, the list belongs to a running process that installed it). The static scan below backs it up:
# in a script that tracks its own databases (ZELLA_OWN_DBS, the zella_own_db_* helpers, zella_install_cleanup_trap or
# zella_live_copy), with comments removed (whole-line and inline), the word trap is refused anywhere; the helper must
# be a command on a line before the first database is made, with no unconditional exit before it; and nobody redefines
# the handler, the cleanup, the guard or the helper. tests/lib/build_live.sh is a tool its callers run: it is scanned,
# never names the cleanup, the drop or the helper, is sourced by no script, and its EXIT traps are only its three own
own_scan_strip() { # file: its lines without comments or heredoc bodies; a # starts a comment only outside quotes and
  # at a word start (the specialists on #288: "step #2" is not a comment); a whole-line comment and a heredoc's body
  # (text, not commands) are dropped
  python3 -c '
import re, sys
doc = None
for line in open(sys.argv[1], errors="replace"):
    line = line.rstrip("\n")
    if doc is not None:
        if (line.lstrip("\t") if doc[1] else line) == doc[0]: doc = None
        continue
    if line.lstrip().startswith("#"): continue
    out, q, i = [], None, 0
    while i < len(line):
        c = line[i]
        if q == "\x27":
            if c == "\x27": q = None
        elif q == "\"":
            if c == "\\" and i + 1 < len(line): out.append(c); i += 1; c = line[i]
            elif c == "\"": q = None
        elif c in "\x27\"": q = c
        elif c == "\\" and i + 1 < len(line): out.append(c); i += 1; c = line[i]
        elif c == "#" and (i == 0 or line[i - 1] in " \t;"): break
        out.append(c); i += 1
    code = "".join(out)
    m = re.search(r"<<(-?)[ \t]*([\x27\"]?)([A-Za-z_][A-Za-z_0-9]*)\2", re.sub(r"<<<", "   ", code))
    if m: doc = (m.group(3), m.group(1) == "-")
    print(code)
' "$1"; }
own_trap_scan() { # root: prints the offending scripts' paths
  local root=$1 rel body hl cl el dropok
  while read -r rel; do
    case "$rel" in tests/lib/isolated_guard.sh|tests/lib/helpers_test.sh) continue ;; esac
    body=$(own_scan_strip "$root/$rel")
    if grep -qE '(^|[;&|({[:space:]])(\.|source)[[:space:]]+[^;&|]*build_live\.sh' <<< "$body" \
       || grep -qE '(^|[;&|({[:space:]])(function[[:space:]]+(zella_on_exit_cleanup|zella_own_db_cleanup|zella_own_guard|zella_install_cleanup_trap)([[:space:](]|$)|(zella_on_exit_cleanup|zella_own_db_cleanup|zella_own_guard|zella_install_cleanup_trap)[[:space:]]*\(\))' <<< "$body" \
       || { grep -qE 'zella_install_cleanup_trap|zella_live_copy' <<< "$body" \
            && grep -qE '(^|[;&|({[:space:]])(function[[:space:]]+(psql|grep|rm|cut|wait|exit|builtin|command)([[:space:](]|$)|(psql|grep|rm|cut|wait|exit|builtin|command)[[:space:]]*\(\))' <<< "$body"; }; then
      printf '%s ' "$rel"; continue
    fi
    grep -qE 'ZELLA_OWN_DBS|zella_own_db_|zella_install_cleanup_trap|zella_live_copy' <<< "$body" || continue
    if [ "$rel" = tests/lib/build_live.sh ]; then
      if grep -qE 'zella_own_db_cleanup|zella_own_db_drop|zella_install_cleanup_trap' <<< "$body" \
         || grep -wE 'trap' <<< "$body" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' \
            | grep -vxF -e "trap 'rm -f \"\$OIDF\"' EXIT" -e "trap until_record EXIT" -e "trap until_record EXIT; trap 'exit 143' TERM INT HUP" -e "trap swap_cleanup EXIT; trap 'exit 143' TERM INT HUP" | grep -q .; then
        printf '%s ' "$rel"
      fi
      continue
    fi
    # and drops nothing by name: only zella_own_db_drop (its recorded OID) or the handler (QA-1; callback_customer and
    # record_suggestion_tenant dropped databases they had not made, the specialists on #288)
    # (named exceptions: build_live_template_test.sh drops its own run-unique names directly on purpose, to prove the
    # server refuses to drop a template and that a runner's direct drop never removes one; template_guard_test.sh only
    # has the words inside the patterns it greps other scripts for)
    case "$rel" in tests/lib/build_live_template_test.sh|tests/lib/template_guard_test.sh) dropok=1 ;; *) dropok=0 ;; esac
    if grep -qwE 'trap' <<< "$body" || { [ $dropok = 0 ] && grep -qiE 'drop[[:space:]]+database' <<< "$body"; }; then printf '%s ' "$rel"; continue; fi
    hl=$(grep -nE '(^|[;&|{]|then|do|else)[[:space:]]*(zella_install_cleanup_trap|zella_live_copy)([[:space:];]|$)' <<< "$body" | head -1 | cut -d: -f1)
    [ -n "$hl" ] || { printf '%s ' "$rel"; continue; }
    cl=$(grep -nE 'zella_own_db_(create|copy)|build_live\.sh|restore\.sh|create database' <<< "$body" | head -1 | cut -d: -f1)
    el=$(grep -nE '^[[:space:]]*exit([[:space:];]|$)' <<< "$body" | head -1 | cut -d: -f1)
    if { [ -n "$cl" ] && [ "$cl" -lt "$hl" ]; } || { [ -n "$cl" ] && [ "$cl" = "$hl" ] && ! sed -n "${cl}p" <<< "$body" | grep -qE '(^|[;&|{[:space:]])zella_live_copy([[:space:];]|$)'; } \
       || { [ -n "$el" ] && [ "$el" -lt "$hl" ]; }; then printf '%s ' "$rel"; fi
  done < <(cd "$root" && find tests sql -name '*.sh' 2> /dev/null | sort)
}
scan=$(own_trap_scan "$REAL_REPO")
[ -z "$scan" ] && ok "every script that tracks its own databases installs zella_install_cleanup_trap first and sets no trap of its own; build_live.sh keeps to its own three" || bad "scripts with their own trap, no helper first, or a redefinition: $scan"
# The suites the removed dropmade_test.sh scripts covered (live_switches, payment_stop_writes, texting_sender; the
# backend specialist on #288, QA-2) and their db_test siblings are under the helper, so the scan above checks them: each
# installs zella_install_cleanup_trap and has no dropmade() or trap of its own. Any other script with its own dropmade()
# is one of the named ones not moved yet; a new one is refused (the list only shrinks)
moved="tests/live_switches/after_stop_line.sh tests/live_switches/after_stop_line_db_test.sh tests/payment_stop_writes/after_stop_line.sh
  tests/payment_stop_writes/after_stop_line_db_test.sh tests/texting_sender/range_guard_after_stop_line.sh
  tests/texting_sender/range_guard_after_stop_line_db_test.sh tests/texting_sender/run_db_test.sh tests/texting_sender/after_stop_line_db_test.sh"
unmoved=""; for f in $moved; do
  body=$(own_scan_strip "$REAL_REPO/$f")
  grep -qE '(^|[;&|{[:space:]])zella_install_cleanup_trap([[:space:];]|$)' <<< "$body" && ! grep -qE 'dropmade[[:space:]]*\(\)|(^|[;&|{[:space:]])trap[[:space:]]' <<< "$body" || unmoved="$unmoved $f"
done
[ -z "$unmoved" ] && ok "the suites the removed dropmade tests covered, and their db_test siblings, use zella_install_cleanup_trap (checked by the scan above)" || bad "still with their own dropmade() or trap:$unmoved"
# #288's own wrapper around a suite (CodeAnt-prep review): tests/plan_catalog_lock/names_test.sh dropped every
# database whose name matched its prefix, by name, and a failed drop didn't fail the run. It is under the helper now, so
# the scan above checks it too: zella_install_cleanup_trap first, no trap of its own, nothing dropped by name
wrappers="tests/plan_catalog_lock/names_test.sh"
unwrapped=""; for f in $wrappers; do
  body=$(own_scan_strip "$REAL_REPO/$f")
  grep -qE '(^|[;&|{[:space:]])zella_install_cleanup_trap([[:space:];]|$)' <<< "$body" && ! grep -qwE 'trap' <<< "$body" \
    && ! grep -qiE 'drop[[:space:]]+database' <<< "$body" || unwrapped="$unwrapped $f"
done
[ -z "$unwrapped" ] && ok "#288's names test uses zella_install_cleanup_trap: its leftovers are dropped by recorded OID, and a failed lookup or drop fails it" || bad "a wrapper that drops by name or sets its own trap:$unwrapped"
legacy="tests/callback_call_tenant_fk/after_callback_customer_db_test.sh tests/callback_call_tenant_fk/run_db_test.sh tests/callback_customer/run_db_test.sh
  tests/payment_stop_writes/run.sh tests/security/run.sh tests/tool_policy_shared/after_caller_match_db_test.sh"
extra=""; while read -r f; do [[ " $(echo $legacy) " == *" $f "* ]] || extra="$extra $f"; done < <(cd "$REAL_REPO" && grep -rlE '^[[:space:]]*dropmade[[:space:]]*\(\)' tests sql --include='*.sh' | sort)
[ -z "$extra" ] && ok "no new script has a dropmade() of its own (only the named ones not moved yet)" || bad "a dropmade() of its own in:$extra"
# the reviewers' fixtures (rv16 and the follow-up on #288): each is refused, ok_loud.sh too (a trap of its own, however
# loud); so are the helper only in an inline comment, the helper after an unconditional exit, the helper after the
# create, a redefined cleanup or handler, a script that sources build_live.sh, and a build_live.sh with a cleanup trap.
# A script that installs the helper first and then makes its database passes
FXD="$T/fx"; mkdir -p "$FXD/tests/a" "$FXD/tests/lib" "$FXD/sql"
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
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zgood
### m7_drop_by_name.sh
zella_install_cleanup_trap
"$REPO/tests/lib/build_live.sh" "$DB"
psql -d postgres -c "drop database if exists \"$DB\" with (force)"
### m8_hash_in_quotes.sh
zella_install_cleanup_trap
echo "step #2"; trap 'rm -f x' EXIT
### m9_psql_function.sh
zella_install_cleanup_trap
psql() { :; }
### m10_builtin_function.sh
zella_install_cleanup_trap
builtin() { :; }
### m11_command_function.sh
zella_install_cleanup_trap
function command { :; }
### good_heredoc.sh
zella_install_cleanup_trap
cat > notes.txt <<'EOF'
this note may say trap, drop database or psql() freely
EOF
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zheredoc
### nohelper.sh
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
### m1_inline_comment.sh
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)   # zella_install_cleanup_trap
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zinline
### m2_after_exit.sh
exit 0
zella_install_cleanup_trap
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zafter
### m3_after_create.sh
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zbefore
zella_install_cleanup_trap
### m4_redefine_cleanup.sh
zella_install_cleanup_trap
zella_own_db_cleanup() { :; }
### m5_redefine_handler.sh
zella_install_cleanup_trap
function zella_on_exit_cleanup { :; }
### m6_sources_build_live.sh
zella_install_cleanup_trap
. "$REPO/tests/lib/build_live.sh" zsrc
FIXTURES
printf '%s\n' 'trap '"'"'rm -f "$OIDF"'"'"' EXIT' 'record() { zella_own_db_track h p "$1"; }' 'trap '"'"'zella_own_db_cleanup h p'"'"' EXIT' > "$FXD/tests/lib/build_live.sh"
want="$( (cd "$FXD" && ls tests/a/* tests/lib/*) | grep -vxE 'tests/a/good(_heredoc)?\.sh' | sort | tr '\n' ' ')"
got=$(own_trap_scan "$FXD")
[ "$got" = "$want" ] && [ "$(ls "$FXD/tests/a" | wc -l)" = 28 ] \
  && ok "the scan refuses all 26 fixtures (a builtin or command function, any trap form or signal, trap -, a function or an if, an inline comment, a # inside quotes, the helper after exit 0 or after the create, a redefinition, a psql function, sourcing build_live.sh, a build_live.sh cleanup trap, a drop by name); the helper first passes, and so does a heredoc that mentions trap" \
  || bad "fixture scan: got [$got] want [$want]"

# build_live's copy leaves no gap between its create and its record (the specialists on #288): until_record is the
# EXIT trap before the copy is created, and the copy's OID goes to the OID file in the same psql session
bl_gap() { # build_live.sh path: prints nothing when there is no gap
  python3 - "$1" <<'PY'
import re, sys
t = re.sub(r'\\\n\s*', ' ', open(sys.argv[1]).read()).split('\n')
c = [i for i, l in enumerate(t) if 'create database \\"$DB\\" template' in l and not l.lstrip().startswith('#')]
tr = [i for i, l in enumerate(t) if re.match(r'\s*trap until_record EXIT', l)]
if not c or '>> "$OIDF"' not in t[c[0]] or not any(i < c[0] for i in tr) or re.search(r'^\s*record\s+"\$DB"', '\n'.join(t[c[0]:]), re.M):
    print('gap')
PY
}
git -C "$REAL_REPO" show 76052ae7:tests/lib/build_live.sh > "$T/bl_old.sh" 2> /dev/null
[ -z "$(bl_gap "$REAL_REPO/tests/lib/build_live.sh")" ] && [ "$(bl_gap "$T/bl_old.sh")" = gap ] \
  && ok "build_live records its copy through the OID file in its exit trap: no gap between create and record (the old version had one)" \
  || bad "build_live copy record gap: now [$(bl_gap "$REAL_REPO/tests/lib/build_live.sh")] old [$(bl_gap "$T/bl_old.sh")]"

# the runtime guard (the main defence): nothing is made or recorded without this run's exit handler in place
G="$REAL_REPO/tests/lib/isolated_guard.sh"
: > "$STUB_LOG"; out=$(ZELLA_OWN_DBS= bash -c '. "$0"; zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zgnohelper' "$G" 2>&1); code=$?
c2=$(ZELLA_OWN_DBS= bash -c '. "$0"; zella_install_cleanup_trap; trap "rm -f /nonexistent" EXIT; zella_own_db_copy "$ZPG_HOST" "$ZPG_PORT" zgreplaced zbase' "$G" 2>&1); code2=$?
[ "$code" != 0 ] && [[ "$out" == *REFUSED* ]] && [ "$code2" != 0 ] && [[ "$c2" == *REFUSED* ]] && ! grep -q "create database" "$STUB_LOG" \
  && ok "zella_own_db_create and zella_own_db_copy refuse without the exit handler, or after the EXIT trap was replaced; nothing is created" \
  || bad "runtime guard: [$code $out] [$code2 $c2] $(grep -m1 'create database' "$STUB_LOG")"
: > "$STUB_LOG"; ZELLA_OWN_DBS= bash -c '. "$0"; zella_install_cleanup_trap; zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zginstalled' "$G" > /dev/null 2>&1
grep -q 'create database "zginstalled"' "$STUB_LOG" && ok "with the exit handler installed, zella_own_db_create goes ahead" || bad "runtime guard refused an installed run"
# a tool the run starts (another process, as build_live.sh is): it records only into a list a running process's handler owns
printf 'x 1\n' > "$T/ownc"; echo 999999 > "$T/ownc.owner"; : > "$STUB_LOG"
out=$(ZELLA_OWN_DBS="$T/ownc" bash -c '. "$0"; zella_own_db_track "$ZPG_HOST" "$ZPG_PORT" zgchild' "$G" 2>&1); code=$?
echo "$$ $(sed 's/.*) //' /proc/$$/stat | cut -d' ' -f20)" > "$T/ownc.owner"
out2=$(ZELLA_OWN_DBS="$T/ownc" bash -c '. "$0"; zella_own_db_track "$ZPG_HOST" "$ZPG_PORT" zgchild2' "$G" 2>&1)
rm -f "$T/ownc.owner"; out3=$(ZELLA_OWN_DBS="$T/ownc" bash -c '. "$0"; zella_own_db_record zgchild3 42' "$G" 2>&1); code3=$?
[ "$code" != 0 ] && [[ "$out" == *REFUSED* ]] && ! grep -q "zgchild'" "$STUB_LOG" && grep -q "zgchild2" "$STUB_LOG" && [ "$code3" != 0 ] && ! grep -q zgchild3 "$T/ownc" \
  && ok "in another process, a database is recorded only into a list whose handler's process is still running (a dead or missing owner is refused)" \
  || bad "child record guard: [$code $out] [$out2] [$code3 $out3]"

# the handler (CodeAnt-level review on #288): set +e +u first, the extra in a subshell with the script's own -e/-u, a
# failed extra prints FAIL and makes the run fail, the cleanup always runs, the script's exit status is kept otherwise
hrun() { # opts extra exit-code: a script with that set, that extra and that exit; prints its output, returns its status
  local f; f=$(mktemp "$T/hl.XXXX"); printf 'zchdb 12345\n' > "$f"
  ZELLA_OWN_DBS="$f" bash -c "set $1; . \"\$0\"; zella_install_cleanup_trap '$2'; exit $3" "$G" 2>&1; }
: > "$STUB_LOG"; out=$(hrun -e false 0); code=$?
[ "$code" = 1 ] && [[ "$out" == *"FAIL cleanup: the script's own cleanup failed"* ]] && grep -q "datname = 'zchdb'" "$STUB_LOG" \
  && ok "handler under set -e: a failing extra prints FAIL and fails the run; the cleanup still runs" || bad "handler set -e: exit $code [$out]"
: > "$STUB_LOG"; out=$(hrun -u 'echo $ZNOT_SET_ANYWHERE' 0); code=$?
[ "$code" = 1 ] && [[ "$out" == *FAIL* ]] && grep -q "datname = 'zchdb'" "$STUB_LOG" \
  && ok "handler under set -u: an unbound variable in the extra prints FAIL and fails the run; the cleanup still runs" || bad "handler set -u: exit $code [$out]"
: > "$STUB_LOG"; out=$(hrun -u 'exit 0' 3); code=$?
[ "$code" = 3 ] && grep -q "datname = 'zchdb'" "$STUB_LOG" \
  && ok "handler: an extra that runs exit 0 doesn't end it; the cleanup runs and the script's own exit status (3) is kept" || bad "handler exit 0 extra: exit $code [$out]"
: > "$STUB_LOG"; out=$(STUB_FAIL="select oid || '|'" hrun -e 'echo EXTRA' 0); code=$?
[ "$code" = 1 ] && [[ "$out" == *EXTRA*"FAIL cleanup"* ]] && ok "handler: the extra runs first; a failed cleanup prints FAIL and exits 1" || bad "handler failed cleanup: exit $code [$out]"
# KEEP: only KEEP=1 keeps, and says which databases it kept
: > "$STUB_LOG"; out=$(KEEP=1 hrun -u : 0); code=$?; n1=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
: > "$STUB_LOG"; out2=$(KEEP=yes hrun -u : 0); n2=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
[ "$code" = 0 ] && [[ "$out" == *"KEEP=1"*zchdb* ]] && [ "$n1" = 0 ] && [ "$n2" = 1 ] \
  && ok "KEEP=1 keeps this run's databases and names them; any other KEEP value still cleans up" || bad "KEEP: [$code $out] [$out2] $n1 $n2"

# the handler and the guard can't be removed or replaced (the specialists on #288): unset -f or an eval redefinition of
# the handler is refused (readonly functions), so the cleanup still runs at exit and the run's databases go
hscript() { # body run after the install, then exit 0; prints the output, returns the status
  local f; f=$(mktemp "$T/ht.XXXX"); printf 'zchdb 12345\n' > "$f"
  ZELLA_OWN_DBS="$f" bash -c "set -u; . \"\$0\"; zella_install_cleanup_trap
$1
exit 0" "$G" 2>&1; }
: > "$STUB_LOG"; out=$(hscript 'unset -f zella_on_exit_cleanup zella_own_db_cleanup zella_own_guard'); code=$?; n1=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
: > "$STUB_LOG"; out2=$(hscript 'eval "zella_on_exit_cleanup() { :; }; zella_own_db_cleanup() { :; }"'); code2=$?; n2=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
[ "$n1" = 1 ] && [ "$n2" = 1 ] && ok "unset -f or an eval redefinition of the handler or the cleanup is refused: the cleanup still runs at exit" \
  || bad "handler tampering: unset [$code $n1 $out] eval [$code2 $n2 $out2]"
# the handler waits for the run's own background jobs before it cleans up (the specialists on #288): a database a job
# records while the run is ending is still dropped
: > "$STUB_LOG"; out=$(hscript '( sleep 1; zella_own_db_record zchild 4242 ) &'); n1=$(grep -c "datname = 'zchild'" "$STUB_LOG")
[ "$n1" = 1 ] && ok "the handler waits for the run's background jobs, so a database recorded while it ends is dropped too" || bad "handler wait: [$out] $n1"
# a background job that never ends doesn't hold the run (the backend specialist on #288): the handler waits at most
# ZELLA_JOB_WAIT seconds (30 by default, never more), stops the jobs still running, names them in a FAIL line, still
# cleans up, and the run fails
: > "$STUB_LOG"; t0=$SECONDS; out=$(ZELLA_JOB_WAIT=2 hscript '( while :; do sleep 1; done ) &'); code=$?; took=$((SECONDS - t0)); n1=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
[ "$code" != 0 ] && [ "$took" -lt 15 ] && [[ "$out" == *"FAIL cleanup: background jobs"* ]] && [ "$n1" = 1 ] \
  && grep -q 'w=${ZELLA_JOB_WAIT:-30}' "$G" \
  && ok "an endless background job is stopped after the wait (30 s by default), named in a FAIL line; the cleanup still runs and the run fails" \
  || bad "endless job: exit $code, ${took}s, lookups $n1, [$out]"
# the tools the handler and the cleanup use can't be replaced by the script (the backend specialist on #288): psql is
# called by the path found at install, the others through command/builtin
: > "$STUB_LOG"; out=$(hscript 'psql() { :; }'); n1=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
: > "$STUB_LOG"; out2=$(STUB_LOOKUP='12345|f' hscript 'grep() { return 1; }; cut() { :; }; rm() { :; }'); n2=$(grep -c 'drop database "zchdb"' "$STUB_LOG")
[ "$n1" = 1 ] && [ "$n2" = 1 ] && ok "a psql, grep, cut or rm function in the script doesn't stop the cleanup: it still looks the database up and drops it" \
  || bad "tool functions: psql [$n1 $out] grep [$n2 $out2]"

# a function named builtin or command would take over the handler's own calls (the backend specialist on #288): with
# either defined, nothing is made
: > "$STUB_LOG"; out=$(hscript 'builtin() { :; }
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zgbuiltin'); out2=$(hscript 'command() { :; }
zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" zgcommand')
[[ "$out" == *REFUSED* ]] && [[ "$out2" == *REFUSED* ]] && ! grep -qE 'create database "zg(builtin|command)"' "$STUB_LOG" \
  && ok "with a builtin or command function defined, zella_own_db_create refuses and nothing is created" || bad "builtin/command functions: [$out] [$out2]"
# a builtin or command function defined after the last create (so the guard never saw it) makes the handler stop at
# once with FAIL and exit 1, never loop (its databases are left behind: a known limit, tests/README.md)
: > "$STUB_LOG"; out=$(timeout 20 bash -c '. "$0"; zella_install_cleanup_trap; builtin() { :; }; exit 0' "$G" 2>&1); code=$?
out2=$(timeout 20 bash -c '. "$0"; zella_install_cleanup_trap; command() { :; }; exit 0' "$G" 2>&1); code2=$?
[ "$code" = 1 ] && [[ "$out" == *"FAIL cleanup"* ]] && [ "$code2" = 1 ] && [[ "$out2" == *"FAIL cleanup"* ]] \
  && ok "a builtin or command function defined after the last create makes the handler fail at once (FAIL, exit 1), never hang" \
  || bad "handler with a builtin/command function: [$code $out] [$code2 $out2]"
# psql comes from pg_config --bindir at install; a ZELLA_PSQL_PATH already in the environment is ignored
: > "$STUB_LOG"; out=$(ZELLA_PSQL_PATH=/bin/true hscript ':'); n1=$(grep -c "datname = 'zchdb'" "$STUB_LOG")
[ "$n1" = 1 ] && ok "a ZELLA_PSQL_PATH in the environment is ignored: the cleanup uses the psql of pg_config --bindir" || bad "ZELLA_PSQL_PATH from the environment: [$out] $n1"
# the job wait's deadline is wall-clock time (date +%s), never SECONDS, which the script can change
grep -q 'until=$(( $(command date +%s) + w ))' "$G" && ! sed -n '/^zella_on_exit_cleanup() {/,/^}/p' "$G" | grep -q SECONDS \
  && ok "the handler's job wait uses date +%s for its deadline, not SECONDS" || bad "job wait deadline uses SECONDS"

# the list's owner is a PID with its start time: a reused PID (alive, another start time) owns nothing
printf 'x 1\n' > "$T/ownr"; echo "$$ 1" > "$T/ownr.owner"
out=$(ZELLA_OWN_DBS="$T/ownr" bash -c '. "$0"; zella_own_db_record zgreused 7' "$G" 2>&1); code=$?
[ "$code" != 0 ] && [[ "$out" == *REFUSED* ]] && ! grep -q zgreused "$T/ownr" && ok "a list owned by a reused PID (start time differs) is refused" || bad "PID reuse: [$code $out]"

# installing (CodeAnt-level review on #288): refused over another EXIT trap, unless the extra is that very trap (it is
# then chained); a second install must keep the same extra; the handler cleans only a list its own process made
out=$(ZELLA_OWN_DBS= bash -c '. "$0"; trap "rm -f /nonexistent/a" EXIT; zella_install_cleanup_trap; echo REACHED' "$G" 2>&1); code=$?
out2=$(ZELLA_OWN_DBS= ZLOG=/nonexistent/z bash -c '. "$0"; trap "rm -rf \"\$ZLOG\"" EXIT; zella_install_cleanup_trap "rm -rf \"\$ZLOG\""; trap -p EXIT; echo "[$ZELLA_CLEANUP_EXTRA]"' "$G" 2>&1); code2=$?
[ "$code" != 0 ] && [[ "$out" == *FAIL* ]] && [[ "$out" != *REACHED* ]] && [ "$code2" = 0 ] && [[ "$out2" == *"'zella_on_exit_cleanup' EXIT"*'[rm -rf "$ZLOG"]'* ]] \
  && ok "the helper refuses over another EXIT trap, and chains it when that trap is passed as its extra" || bad "install over a trap: [$code $out] [$code2 $out2]"
out=$(ZELLA_OWN_DBS= bash -c '. "$0"; zella_install_cleanup_trap "echo A"; zella_install_cleanup_trap "echo A"; zella_install_cleanup_trap "${ZELLA_CLEANUP_EXTRA:-}"; echo SAME; zella_install_cleanup_trap "echo B"; echo REACHED' "$G" 2>&1); code=$?
[ "$code" != 0 ] && [[ "$out" == *SAME*FAIL* ]] && [[ "$out" != *REACHED* ]] && ok "a second install with the same extra is fine; with another extra it is refused" || bad "second install: [$code $out]"
PL=$(mktemp "$T/parent.XXXX"); printf 'zparentdb 777\n' > "$PL"; echo $$ > "$PL.owner"; : > "$STUB_LOG"
out=$(ZELLA_OWN_DBS="$PL" bash -c '. "$0"; zella_install_cleanup_trap; echo "LIST=$ZELLA_OWN_DBS"' "$G" 2>&1)
[[ "$out" == *LIST=* ]] && [[ "$out" != *"LIST=$PL"* ]] && ! grep -q zparentdb "$STUB_LOG" && [ "$(cat "$PL")" = "zparentdb 777" ] \
  && ok "a process given another process's list makes its own; its handler never cleans the other's" || bad "list ownership: [$out] $(grep -c zparentdb "$STUB_LOG")"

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
                # zella_install_cleanup_trap makes and exports the list itself
                ex = [i for i, l in enumerate(L) if re.search(r'export ZELLA_OWN_DBS|^\s*zella_install_cleanup_trap\b', l)]
                if not ex or ex[0] > min(firsts): bad.append(os.path.relpath(p, root))
print(' '.join(sorted(bad)))
PY
)
[ -z "$multi" ] && ok "every script that builds the same database more than once exports its own list before its first build" || bad "multi-build scripts without an exported list first: $multi"



echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
