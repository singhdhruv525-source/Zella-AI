#!/bin/bash
# An industry's launch status and safety lines, changed by a Zella Voice owner (sql/zella_industry_owner_controls.sql;
# owner, 20 Dec 2026). Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
#   BEFORE=1 tests/industry_owner_controls/run.sh   the behavior checks without the file (they fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_industry_owner_controls}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_industry_owner_controls   # applied (sql/MANIFEST): the state before it, then production now
trap 'for d in "$DB"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | grep -v '^$' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_industry_owner_controls.sql"; RB="$REPO/sql/rollback/zella_industry_owner_controls_rollback.sql"
# (never truncate: append only tables that belong to a business refuse it)
"${P[@]}" -c "delete from public.industries" > /dev/null || { echo "FAIL clearing the industries"; exit 1; }
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
nfn() { q "select count(*) from pg_proc where proname in ('zella_admin_industry_status_set','zella_admin_industry_safety_lines','zella_admin_industry_safety_lines_save')"; }

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  [ "$(nfn)" = 0 ] || bad "a clean database to start with"
  "${P[@]}" -f "$F" > /dev/null && [ "$(nfn)" = 3 ] && ok "applies (three functions)" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | tail -2)"
  "${P[@]}" -f "$F" > /dev/null && [ "$(nfn)" = 3 ] && ok "applies twice" || bad "second apply"
  [ "$(q "select has_function_privilege('authenticated', 'public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean)', 'execute')")" = f ] \
    && [ "$(q "select has_function_privilege('anon', 'public.zella_admin_industry_safety_lines_save(uuid,uuid,text,text,text,boolean)', 'execute')")" = f ] \
    && [ "$(q "select has_function_privilege('service_role', 'public.zella_admin_industry_safety_lines(uuid,uuid)', 'execute')")" = t ] \
    && ok "server only: signed in people and anonymous callers can't run them" || bad "grants"
fi
fi

# people: 1 the owner, 2 the partner, 3 an admin with businesses.view and platform.configure, 4 nobody
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@ioc.test',now()), ('${U}2','partner@ioc.test',now()), ('${U}3','config@ioc.test',now()), ('${U}4','none@ioc.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','super_admin'), ('${U}3','support_admin')" > /dev/null
q "insert into public.platform_partner (user_id, reason, set_by) values ('${U}2', 'The partner, equal to the owner (D-80)', '${U}1')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('support_admin','platform.configure')" > /dev/null
ind() { q "select id from public.industries where slug = '$1'"; }
HEA=$(ind healthcare); PLU=$(ind plumbing)
q "update public.industries set launch_state = 'not_launched', regulated = true where slug = 'healthcare'; update public.industries set launch_state = 'launched', regulated = false where slug = 'plumbing'" > /dev/null
q "update public.industry_configurations set safety_rules = '- Never diagnose.' where industry_id = '$HEA'" > /dev/null
st() { q "select public.zella_admin_industry_status_set('${U}$1', '$2', '$3', '$4', '$5', $6) ->> '${7:-launch_state}'"; }
audits() { q "select count(*) from public.audit_logs where action = '$1'"; }
WHY="Counsel reviewed calling and texting on Dec 18"

# ---- launch status
[ "$(st 3 "$HEA" pilot not_launched "$WHY" true)" = OWNER_REQUIRED ] && ok "status: an admin with configuration but not an owner is refused" || bad "status non owner: $(st 3 "$HEA" pilot not_launched "$WHY" true)"
[ "$(st 4 "$HEA" pilot not_launched "$WHY" true)" = OWNER_REQUIRED ] && ok "status: someone who isn't an admin is refused" || bad "status nobody"
[ "$(st 1 "$HEA" opened not_launched "$WHY" true)" = INVALID_LAUNCH_STATE ] && ok "status: an unknown state is refused" || bad "status invalid"
[ "$(st 1 "$HEA" pilot not_launched "short" true)" = REASON_REQUIRED ] && ok "status: a reason under 10 characters is refused" || bad "status reason"
[ "$(st 1 "$HEA" pilot launched "$WHY" true)" = STALE ] && ok "status: the state the page showed is checked (STALE)" || bad "status stale: $(st 1 "$HEA" pilot launched "$WHY" true)"
[ "$(st 1 "$HEA" pilot not_launched "$WHY" false)" = LEGAL_REVIEW_REQUIRED ] && ok "status: a regulated industry needs the legal review tick" || bad "status legal"
[ "$(q "select launch_state from public.industries where id = '$HEA'")" = not_launched ] && [ "$(audits industry.launch_state_set)" = 0 ] && ok "status: a refusal changes nothing and writes no audit row" || bad "status refusal wrote"
[ "$(st 1 "$HEA" pilot not_launched "$WHY" true)" = pilot ] && [ "$(q "select launch_state from public.industries where id = '$HEA'")" = pilot ] && ok "status: the owner moves healthcare to pilot" || bad "status owner"
[ "$(audits industry.launch_state_set)" = 1 ] && [ "$(q "select concat_ws('|', user_id, old_data ->> 'launch_state', new_data ->> 'launch_state', new_data ->> 'reason', new_data ->> 'legal_review') from public.audit_logs where action = 'industry.launch_state_set'")" = "${U}1|not_launched|pilot|$WHY|true" ] \
  && ok "status: one audit row with who, before, after, reason and the tick" || bad "status audit: $(q "select concat_ws('|', user_id, old_data, new_data) from public.audit_logs where action = 'industry.launch_state_set'")"
[ "$(st 2 "$PLU" not_launched launched "Paused while we review the dispatch rules" false)" = not_launched ] && ok "status: the partner may change it too; closing needs no legal tick" || bad "status partner: $(st 2 "$PLU" not_launched launched "Paused while we review the dispatch rules" false)"
[ "$(st 1 "$PLU" not_launched not_launched "$WHY" false changed)" = false ] && [ "$(audits industry.launch_state_set)" = 2 ] && ok "status: the same state changes nothing and writes no audit row" || bad "status same"
[ "$(st 1 "$PLU" launched not_launched "Reopened after the dispatch review" false)" = launched ] && ok "status: an industry that isn't regulated launches without the tick" || bad "status unregulated"
[ "$(st 1 c7000000-0000-0000-0000-000000000099 pilot not_launched "$WHY" true)" = NOT_FOUND ] && ok "status: an unknown industry is NOT_FOUND" || bad "status not found"

# ---- safety lines
get() { q "select public.zella_admin_industry_safety_lines('${U}$1', '$2') ->> '$3'"; }
M=$(q "select md5('- Never diagnose.')")
[ "$(get 4 "$HEA" lines)" = NOT_ALLOWED ] && ok "lines: someone without businesses.view can't read them" || bad "lines read nobody: $(get 4 "$HEA" lines)"
[ "$(get 3 "$HEA" lines)" = "- Never diagnose." ] && [ "$(get 3 "$HEA" md5)" = "$M" ] && [ "$(get 3 "$HEA" can_edit)" = false ] && [ "$(get 3 "$HEA" regulated)" = true ] \
  && ok "lines: an admin with businesses.view reads them, with their md5, can't edit" || bad "lines read admin"
[ "$(get 1 "$HEA" can_edit)" = true ] && ok "lines: an owner can edit" || bad "lines owner can_edit"
[ "$(get 3 "$PLU" md5)" = "$(q "select md5(coalesce(safety_rules, '')) from public.industry_configurations where industry_id = '$PLU'")" ] && ok "lines: the md5 is of the lines as stored" || bad "lines md5 plumbing"
sv() { q "select public.zella_admin_industry_safety_lines_save('${U}$1', '$2', \$l\$$3\$l\$, '$4', '$5', $6) ->> '${7:-lines}'"; }
NEW="- Never diagnose.
- Never give test results."
[ "$(sv 3 "$HEA" "$NEW" "$M" "$WHY" true)" = OWNER_REQUIRED ] && ok "save: an admin who isn't an owner is refused" || bad "save non owner"
[ "$(sv 1 "$HEA" "   " "$M" "$WHY" true)" = SAFETY_LINES_EMPTY ] && ok "save: blank lines are refused" || bad "save empty"
[ "$(sv 1 "$HEA" "$(printf 'x%.0s' $(seq 1 4001))" "$M" "$WHY" true)" = SAFETY_LINES_TOO_LONG ] && ok "save: over 4000 characters is refused" || bad "save long"
[ "$(sv 1 "$HEA" "$NEW" "$M" "short" true)" = REASON_REQUIRED ] && ok "save: a short reason is refused" || bad "save reason"
[ "$(sv 1 "$HEA" "$NEW" "0000" "$WHY" true)" = STALE ] && ok "save: lines changed since the page read them are refused (STALE)" || bad "save stale"
[ "$(sv 1 "$HEA" "$NEW" "$M" "$WHY" false)" = LEGAL_REVIEW_REQUIRED ] && ok "save: a regulated industry needs the legal review tick" || bad "save legal"
[ "$(audits industry.safety_lines_set)" = 0 ] && [ "$(q "select safety_rules from public.industry_configurations where industry_id = '$HEA'")" = "- Never diagnose." ] && ok "save: refusals change nothing" || bad "save refusal wrote"
NM=$(q "select md5(\$l\$$NEW\$l\$)")
R=$(sv 1 "$HEA" "$NEW" "$M" "$WHY" true md5); [ "$R" = "$NM" ] && [ "$(q "select md5(safety_rules) from public.industry_configurations where industry_id = '$HEA'")" = "$NM" ] && ok "save: the owner saves new lines" || bad "save owner: $R"
[ "$(audits industry.safety_lines_set)" = 1 ] && [ "$(q "select concat_ws('|', user_id, old_data ->> 'safety_rules', new_data ->> 'reason', new_data ->> 'legal_review') from public.audit_logs where action = 'industry.safety_lines_set'")" = "${U}1|- Never diagnose.|$WHY|true" ] \
  && ok "save: one audit row with who, the lines before, the reason and the tick" || bad "save audit"
M2=$(q "select md5(safety_rules) from public.industry_configurations where industry_id = '$HEA'")
[ "$(sv 2 "$HEA" "$NEW" "$M2" "$WHY" true changed)" = false ] && [ "$(audits industry.safety_lines_set)" = 1 ] && ok "save: the same lines change nothing and write no audit row" || bad "save same"
PM=$(q "select md5(coalesce(safety_rules, '')) from public.industry_configurations where industry_id = '$PLU'")
[ "$(sv 2 "$PLU" "- Give no quote." "$PM" "Quotes come only from the business" false)" = "- Give no quote." ] && ok "save: the partner saves lines for an industry that isn't regulated, without the tick" || bad "save partner"

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$RB" > /dev/null && [ "$(nfn)" = 0 ] && [ "$(q "select launch_state from public.industries where id = '$HEA'")" = pilot ] \
    && [ "$(q "select md5(safety_rules) from public.industry_configurations where industry_id = '$HEA'")" = "$NM" ] && ok "rollback drops the three functions and keeps the data" || bad "rollback"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(nfn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
fi
fi
echo "$fails failed"; [ "$fails" = 0 ]
