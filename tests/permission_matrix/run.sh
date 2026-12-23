#!/usr/bin/env bash
# sql/zella_permission_matrix.sql on an ISOLATED copy of production (tests/lib/build_live.sh), never production (QA-1). Made up people
# and data only (SEC-4). Every line of cases.txt is tried as an owner, an Admin, a manager, staff, a viewer and another business's owner,
# and each answer must be the row of ARCHITECTURE section 27; then server code and a Zella Voice admin; writes.txt places every function
# and policy a member can write with; grants, guards, applying twice, exact rollback. BEFORE=1: the same checks without the file (red).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_permission_matrix
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" $N   # just before the file, then production now: later files' functions are placed too
DB=zpermmx_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpermmx_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
PG=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1); P=("${PG[@]}" -d "$DB")
trap '"${PG[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; [ "$ZPG_TEMPLATE" != "zpermmx_tpl_$$" ] || "${PG[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+).*$/\1/'; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
fp() { local a b; a=$("${P[@]}" -f "$REPO/sql/live/fingerprint.sql") && b=$(q "select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text collate \"C\")) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f';
  select md5(string_agg(tablename || policyname || coalesce(qual, '') || coalesce(with_check, ''), ',' order by tablename, policyname)) from pg_policies; select count(*) from public.zella_function_archive") && md5sum <<< "$a$b" | cut -c1-32 || echo "no fingerprint $RANDOM"; }
CHANGE() { q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_message_summary(uuid,integer)'::regprocedure), '$1', '$2'); end \$\$" > /dev/null; }
before=$(fp)
if [ "${BEFORE:-0}" != 1 ] && ! zown_now; then
  is "refuses another isolation level" "$( { echo 'begin isolation level repeatable read;'; sed 's/^begin;$//' "$F"; } | "${P[@]}" 2>&1 | code)" ISOLATION_REQUIRED
  CHANGE 365 366; mid=$(fp)
  is "a function that is not production's version stops it" "$("${P[@]}" -f "$F" 2>&1 | code)" VERSION_MISMATCH; is "and nothing changed" "$(fp)" "$mid"
  CHANGE 366 365
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "it applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
  after=$(fp); "${P[@]}" -f "$F" > /dev/null 2>&1; is "a second run changes nothing" "$(fp)" "$after"
fi
"${P[@]}" -f "$HERE/fixture.sql" > /dev/null || { echo "FAIL fixture"; exit 1; }

# ---- each action as each role ----
A=5c270000-0000-4000-8000-00000000a001; U=5c270000-0000-4000-8000-0000000000; n=0
while IFS=$'\t' read -r row who what sql; do
  [[ "$row" = \#* || -z "$row" ]] && continue
  read=false; [[ "$what" = read:* ]] && read=true
  got=$("${P[@]}" -v sql="$sql" -v read=$read 2>&1 <<SQL
select string_agg(k || '=' || zpmt.try(('$U' || u)::uuid, :'sql', :'read'), ' ' order by i) from (values (1, 'o', '01'), (2, 'a', '02'), (3, 'm', '03'), (4, 's', '04'), (5, 'v', '05'), (6, 'x', '09')) t(i, k, u);
SQL
)
  want=""; for k in o a m s v x; do [[ "$who" = *$k* ]] && want+="$k=yes " || want+="$k=no "; done
  is "$row: ${what#read: }" "$got" "${want% }"; n=$((n + 1))
done < "$HERE/cases.txt"
[ "$n" -ge 50 ] && ok "all $n actions were tried" || bad "only $n actions were tried"

# ---- who is not a member: server code and a Zella Voice admin work as before ----
srv() { q "begin; set local role service_role; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); select count(*) from (select public.$1) x; rollback" | grep -c ERROR; }
is "server code still reads the lead source report" "$(srv "zella_lead_source_report('$A', now() - interval '1 day', now())")" 0
is "and the business's numbers" "$(srv "zella_business_metrics('$A', now() - interval '1 day', now(), null)")" 0
is "and still adds the industry's automations" "$(srv "zella_apply_industry_defaults('$A')")" 0
is "a Zella Voice admin still saves the voice and services" "$(q "select zpmt.try('${U}0a', \$z\$select public.zella_business_voice_save('$A', 'f786b574-daa5-4673-aa0c-cbe3e8534c02')\$z\$, false) || zpmt.try('${U}0a', \$z\$select public.zella_business_services_save('$A', '[]')\$z\$, false)")" yesyes

# ---- writes.txt: every function and policy a signed-in member can write with has its place ----
live=$(q "select p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype and p.provolatile = 'v' and has_function_privilege('authenticated', p.oid, 'execute') and p.proname !~ '^zella_(admin|signup|owner)_'
  union select 'table ' || t from (select distinct tablename t from pg_policies where schemaname = 'public' and cmd <> 'SELECT' and permissive = 'PERMISSIVE') x where has_table_privilege('authenticated', to_regclass('public.' || quote_ident(t)), 'insert,update,delete') or has_any_column_privilege('authenticated', to_regclass('public.' || quote_ident(t)), 'insert,update')
  union select 'storage ' || policyname from pg_policies where schemaname = 'storage' and cmd <> 'SELECT'" | LC_ALL=C sort -u)
# a 4th part, "after <file>", is for a function made by a file that isn't applied yet: it counts once that file is in sql/MANIFEST
# (in the first part, once it was there before this suite's own file: a later file's functions aren't in that state)
applied() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | { zown_now && cat || sed "/^$N\$/q"; } | grep -xF -- "$1" > /dev/null; }
r=$(sed -e 's/#.*//' "$HERE/writes.txt" | awk -F'|' 'NF > 3 {gsub(/^ +| +$/, "", $4); print $4}' | sort -u | while read -r a f x; do [ "$a" = after ] && [ -z "$x" ] && [ -f "$REPO/sql/$f.sql" ] || echo "[$a $f $x]"; done)
[ -z "$r" ] && ok "each \"after\" names a file of sql/" || bad "writes.txt: write it as \"after <file without .sql>\": $r"
list() { sed -e 's/#.*//' "$HERE/writes.txt" | awk -F'|' 'NF > 1 {for (i = 1; i <= 4; i++) gsub(/^ +| +$/, "", $i); print $1 "|" $2 "|" $3 "|" $4}' \
  | while IFS='|' read -r n w r a; do [ -z "$a" ] || applied "${a#after }" || continue; echo "$n|$w|$r"; done; }
placed=$(list | cut -d'|' -f1 | LC_ALL=C sort -u)
r=$(LC_ALL=C comm -23 <(echo "$live") <(echo "$placed") | tr '\n' ' '); [ -z "$r" ] && ok "every way a member can write is placed in writes.txt ($(wc -l <<< "$live"))" || bad "say in writes.txt which row of section 27 these belong to: $r"
r=$(LC_ALL=C comm -13 <(echo "$live") <(echo "$placed") | tr '\n' ' '); [ -z "$r" ] && ok "and nothing in it is gone" || bad "remove from writes.txt: $r"
r=$(list | awk -F'|' '$2 !~ /^(managers|settings|question|person)$/ || length($3) < 4 {print $1}'); [ -z "$r" ] && ok "each with who and its row" || bad "incomplete: $r"
r=""; for f in $(list | awk -F'|' '$2 == "settings" && $1 !~ / / {print $1}'); do
  [ "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '$f' and replace(prosrc, 'zella_schedule_can_manage(p_business_id) and public.zella_can_change_settings', '') ~ '(zella_can_manage\(|zella_can_edit\(|zella_schedule_can_manage\(|zella_has_role\([^)]*''manager''|m\.role in \([^)]*''manager'')'")" = 0 ] || r+="$f "; done
[ -z "$r" ] && ok "nothing placed under settings lets a manager through" || bad "still open to managers: $r"

if [ "${BEFORE:-0}" != 1 ]; then
  q "drop schema zpmt cascade" > /dev/null
  is "only signed-in people and the server can ask who changes settings" "$(q "select has_function_privilege('anon', 'public.zella_can_change_settings(uuid)', 'execute')::text || has_function_privilege('authenticated', 'public.zella_can_change_settings(uuid)', 'execute')")" falsetrue
fi
if [ "${BEFORE:-0}" != 1 ] && ! zown_now; then
  CHANGE 365 366; is "the rollback refuses a function changed since" "$("${P[@]}" -f "$RB" 2>&1 | code)" ROLLBACK_DRIFT; CHANGE 366 365
  q "create function public.zt_user(b uuid) returns boolean language sql as 'select public.zella_can_change_settings(b)'" > /dev/null
  is "and while something else uses the new check" "$("${P[@]}" -f "$RB" 2>&1 | code)" ROLLBACK_DRIFT; q "drop function public.zt_user(uuid)" > /dev/null
  is "the refusals changed nothing" "$(fp)" "$after"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback brings production back exactly" "$(fp)" "$before"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "a second rollback changes nothing" "$(fp)" "$before"
  "${P[@]}" -f "$F" > /dev/null 2>&1; is "it applies again" "$(fp)" "$after"
fi
echo; echo "$passes passed, $fails failed"; [ $fails = 0 ]
