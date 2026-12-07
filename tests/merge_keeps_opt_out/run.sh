#!/usr/bin/env bash
# sql/zella_merge_keeps_opt_out.sql (owner decision D-247) on ISOLATED copies of production's database
# (tests/lib/build_live.sh) with sql/zella_consent_tie_opt_out.sql applied (it needs zella_consent_latest), never
# production (QA-1). Made up data (SEC-4). Checks: the behavior fails on production and
# passes after the file; read committed only; applies twice; grants and owner unchanged; drift stops the file and the
# rollback; the rollback refuses a missing archived original; the rollback is exact, twice; the finding is back; the
# file applies again.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/merge_keeps_opt_out"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zmko_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_merge_keeps_opt_out.sql"; R="$REPO/sql/rollback/zella_merge_keeps_opt_out_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
cleanup() { "${P[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1; }
trap cleanup EXIT
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
F="'public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure"
acl="select coalesce(proacl::text, '') || ':' || proowner::regrole::text from pg_proc where oid = $F"
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
# it uses zella_consent_latest, from sql/zella_consent_tie_opt_out.sql: before that, it refuses and changes nothing
p0=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)" ] \
  && [ "$(fp "$DB")" = "$p0" ] && ok "before sql/zella_consent_tie_opt_out.sql it refuses, naming that file, changing nothing" || bad "dependency guard"
[ "$(err "$DB" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] || { bad "apply sql/zella_consent_tie_opt_out.sql"; exit 1; }
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
case "$(behavior "$DB")" in *FAILED*) ok "the behavior fails on production as it is, with the tie rule (a merge undoes an opt-out)";; *) bad "the behavior didn't fail without the file";; esac
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && ok "grants and owner of zella_merge_customers unchanged" || bad "grants changed"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, p, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_consent_customer_guard()', 'public.zella_merged_flag_carry()', 'public.zella_customer_resolve_merged(uuid,uuid)', 'public.zella_customer_lock_final(uuid,uuid)']) p")" = f ] \
  && ok "the consent write guard, the flag carry and the merge helpers are callable by nobody (server only)" || bad "trigger function grants"
q "$DB" "alter table public.contact_consents disable trigger zella_consent_customer_guard" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a disabled consent write guard (ROLLBACK_DRIFT), changing nothing" || bad "rollback with the guard disabled"
q "$DB" "alter table public.contact_consents enable trigger zella_consent_customer_guard" > /dev/null
[ "$(err "$DB" "$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$after" ] \
  && ok "the tie rule's rollback refuses while this file is applied (roll this back first), changing nothing" || bad "rollback order"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
# a changed zella_consent_latest (the reading the merge relies on) stops the file, changing nothing (CodeAnt P2 on #728)
CL="'public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure"
cldef=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($CL)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($CL), 'select', 'select /* drift */', ''); end \$\$" > /dev/null
d=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: zella_consent_latest is not sql/zella_consent_tie_opt_out.sql's version" ] && [ "$(fp "$DB")" = "$d" ] \
  && ok "a changed zella_consent_latest stops the file (VERSION_MISMATCH), changing nothing" || bad "consent_latest drift: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
printf '%s;\n' "$cldef" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore zella_consent_latest"
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($F)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($F), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed zella_merge_customers stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"
q "$DB" "create table public.zz_mko as select * from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'; delete from public.zella_function_archive where migration = 'zella_merge_keeps_opt_out'" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses a missing archived original (ROLLBACK_DRIFT), changing nothing" || bad "missing archive"
q "$DB" "insert into public.zella_function_archive select * from public.zz_mko; drop table public.zz_mko" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not undo the archive case"
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores the structure it found exactly" || bad "rollback not exact"
case "$(behavior "$DB")" in *FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB")";; esac
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
# with main's sql/zella_inbound_email_sender.sql (built, it edits zella_receive_inbound_email's From parse): applied
# first, this file accepts its version and edits it; the rollback puts that version back exactly. The other way round,
# that file refuses (VERSION_MISMATCH), changing nothing, so it goes first (docs/admin/DEPLOY_ORDER.md)
IE="'public.zella_receive_inbound_email(text,jsonb)'::regprocedure"; SND="$REPO/sql/zella_inbound_email_sender.sql"
SD="${DB}_snd"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$SD" || exit 1
"${P[@]}" -d postgres -c "drop database if exists \"$SD\" with (force)" > /dev/null 2>&1
if "$REPO/tests/lib/build_live.sh" "$SD" > /dev/null && [ "$(err "$SD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ]; then
  [ "$(err "$SD" "$SND")" = "" ] || bad "apply sql/zella_inbound_email_sender.sql"
  s0=$(fp "$SD")
  [ "$(err "$SD" "$M")" = "" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = 3ecb45212ec9bb6f6f82882cd7a6c18a ] && [ "$(err "$SD" "$M")" = "" ] \
    && [ "$(err "$SD" "$R")" = "" ] && [ "$(fp "$SD")" = "$s0" ] && [ "$(q "$SD" "select md5(pg_get_functiondef($IE))")" = 6a50df0218c690b415494d843fbacdcc ] \
    && ok "after sql/zella_inbound_email_sender.sql: applies (twice) on its version, and the rollback puts that version back exactly" || bad "with the sender file first"
  "${P[@]}" -d postgres -c "drop database if exists \"$SD\" with (force)" > /dev/null 2>&1
  if "$REPO/tests/lib/build_live.sh" "$SD" > /dev/null && [ "$(err "$SD" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$SD" "$M")" = "" ]; then
    s1=$(fp "$SD")
    [ "$(err "$SD" "$SND")" = "VERSION_MISMATCH" ] && [ "$(fp "$SD")" = "$s1" ] \
      && ok "the other way round, sql/zella_inbound_email_sender.sql refuses (VERSION_MISMATCH), changing nothing" || bad "sender file after this file: $(err "$SD" "$SND")"
  else bad "sender copy (this file first)"; fi
else bad "sender copy"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$SD\" with (force)" > /dev/null 2>&1
# two sessions at once (CodeAnt P1 on #728): on a fresh copy with the tie file and this file applied
CC="${DB}_cc"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$CC" || exit 1
"${P[@]}" -d postgres -c "drop database if exists \"$CC\" with (force)" > /dev/null 2>&1
if "$REPO/tests/lib/build_live.sh" "$CC" > /dev/null && [ "$(err "$CC" "$REPO/sql/zella_consent_tie_opt_out.sql")" = "" ] && [ "$(err "$CC" "$M")" = "" ]; then
  while IFS= read -r line; do case "$line" in PASS*) ok "${line#PASS }";; *) bad "${line#FAIL }";; esac; done < <("$HERE/concurrency.sh" "$CC")
else bad "concurrency copy"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$CC\" with (force)" > /dev/null 2>&1

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
