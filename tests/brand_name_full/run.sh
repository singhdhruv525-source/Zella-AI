#!/usr/bin/env bash
# sql/zella_brand_name_full.sql (BRD-1, NN-12) on isolated copies of production's structure (tests/lib/build_live.sh),
# never production. Test data only, rolled back; nothing is sent.
# Checks: before, 16 functions still say "Zella" alone; a changed function stops the file and nothing changes; applies
# twice to the recorded md5s; no function says "Zella" alone afterwards except the two left to their open PRs; a
# business going live gets the welcome notice with "open Zella Voice"; grants and every other function are unchanged;
# the rollback (twice, through sql/rollback/run.sh) restores production's structure exactly and leaves no archive rows,
# and refuses a changed function; applies again. Then the same on the versions production really had just before the file
# (tests/lib/build_live.sh --until), where one of the 16 was already fixed. On production now: still no bare "Zella".
#   tests/brand_name_full/run.sh      (env ZPG_HOST ZPG_PORT DB ZPG_TEMPLATE)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_brand_name_full zella_message_caller_match   # applied (sql/MANIFEST): the state before it, then production now
ZBASE=$(zown_now && echo today || echo before); UNTIL=(${zown_until:+--until "$zown_until"})
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zlr_brand_name_full_$$}; DB2=${DB}_p
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB2" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" "${UNTIL[@]}" > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${A[@]}" -d postgres -c "drop database if exists $DB" -c "drop database if exists $DB2" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_brand_name_full.sql"; RB="$REPO/sql/rollback/zella_brand_name_full_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${A[@]}" -d "${2:-$DB}" -c "$1"; }
fp() { "${A[@]}" -d "${1:-$DB}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "${1:-$DB}" -q 2>&1; }
# functions whose code (comments left out) names the brand as "Zella" alone; identifiers and X-Zella headers aren't text
BARE="select coalesce(string_agg(proname, ',' order by proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace
  and regexp_replace(pg_get_functiondef(p.oid), '--[^\n]*', '', 'g') ~ '(^|[^A-Za-z_-])Zella(\$|[^A-Za-z_ -]| [^V])' and proname <> 'zella_brand_name_pairs'"
# what this file itself left, in the state it was built for only; nothing is excepted on production now
LEFT="zella_review_ingest,zella_review_post_result"
OTHER="select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text collate \"C\")) from pg_proc
  where pronamespace = 'public'::regnamespace and proname not in ('zella_admin_message_retry_check', 'zella_business_welcome', 'zella_calendar_mark_error', 'zella_capture_lead',
  'zella_check_milestones', 'zella_config_migration_apply', 'zella_detect_transfer_failures', 'zella_finish_calendar_sync', 'zella_meta_fail_event',
  'zella_meta_record_check', 'zella_performance_review', 'zella_record_callback_attempt', 'zella_remind_integrations', 'zella_report_call_failure',
  'zella_website_record_discovery', 'zella_website_record_page')"
GRANTS="select md5(string_agg(oid::regprocedure::text || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text collate \"C\")) from pg_proc where pronamespace = 'public'::regnamespace"
WELCOME="begin; insert into public.businesses (id, name, onboarding_status) values ('b1290000-0000-0000-0000-000000000001', 'Test Brand Words', 'ready');
  update public.businesses set onboarding_status = 'active' where id = 'b1290000-0000-0000-0000-000000000001';
  select right(body, 50) from public.staff_notifications where business_id = 'b1290000-0000-0000-0000-000000000001' and kind = 'business_welcome'; rollback;"
if zown_now; then   # later files have replaced several of these functions: none may bring the bare name back
  # the two this file left are fixed by sql/zella_review_brand_name.sql, taken along until it is applied (sql/MANIFEST)
  if ! grep -qxF zella_review_brand_name "$REPO/sql/MANIFEST"; then
    "${A[@]}" -d "$DB" -f "$REPO/sql/zella_review_brand_name.sql" > /dev/null || bad "sql/zella_review_brand_name.sql"
    echo "NOTE with sql/zella_review_brand_name.sql, built and not applied yet"; fi
  [ "$(q "$BARE")" = "" ] && ok "no function says \"Zella\" alone on production now" || bad "bare on production now: $(q "$BARE")"
  [ "$(q "$WELCOME" | tail -1)" = " or messages, open Zella Voice and go to Settings." ] && ok "a business going live is told \"open Zella Voice and go to Settings.\"" || bad "welcome now: $(q "$WELCOME")"
fi
if ! zown_now; then
before_bare=$(q "$BARE"); n=$(echo "$before_bare" | tr ',' '\n' | grep -vxE "${LEFT//,/|}" | grep -c .)
[ "$n" = 16 ] && ok "before: 16 functions (besides the 2 left to open PRs) say \"Zella\" alone" || bad "before: $n ($before_bare)"
[ "$(q "$WELCOME" | tail -1)" = ", team or messages, open Zella and go to Settings." ] && ok "before: the welcome notice says \"open Zella\"" || bad "welcome before: $(q "$WELCOME")"
before=$(fp); other=$(q "$OTHER"); grants=$(q "$GRANTS")

# a changed function stops the file and changes nothing
out=$("${A[@]}" -d "$DB" -c "begin" -c "create or replace function public.zella_check_milestones() returns integer language sql as \$\$ select 1 \$\$" -f "$F" 2>&1)
grep -q VERSION_MISMATCH <<< "$out" && [ "$(fp)" = "$before" ] && ok "a changed function stops the file (VERSION_MISMATCH), nothing changes" || bad "guard: $(echo "$out" | grep -m1 ERROR)"

"${A[@]}" -d "$DB" -f "$F" > /dev/null && "${A[@]}" -d "$DB" -f "$F" > /dev/null && ok "applies twice" || bad "apply: $("${A[@]}" -d "$DB" -f "$F" 2>&1 | grep -m1 ERROR)"
want=$(grep -oE "\('public\.[^']+', '[0-9a-f]{32}', '[0-9a-f]{32}'\)" "$F" | head -100 | python3 -c "
import sys,re
rows=[re.findall(r\"'([^']+)'\", l) for l in sys.stdin]
print(','.join(sorted({s.replace('public.','')+'='+d for s,b,d in rows if b in ('3d1d6c387b073960130a38f48c49aa31','82015dc80e603952e98b0c08292bdff0','7f647f65e5c25ba50a13bd1a09b0e737','28b4fdb96a486818eab38e79c04462ca','e278ee71620f6d58dbb0a01c2dbb2dd3','0e3657452f967fca3d57aae6a31043e5','5c50f549b49efde6aab096a25d893f47','f7012f3004e0d9b7c271563bbd96989f','6239e02c83734ae346acfcc36044ac75','167359f8ee55e4e9b9f4a79c62d2544d','dea7d62b744b35509edd3552d7d8b017','c80bef3bd34071a67f5d4009a211dbac','f716717553685b88b465d62202662405','163eff9807f5ed395248eff1475ca1b2','47264e0bec04ae470093837643d655ad','30307659db602beefeaf0f7acecfd521')})))")
got=$(q "select string_agg(replace(oid::regprocedure::text, 'public.', '') || '=' || md5(pg_get_functiondef(oid)), ',' order by replace(oid::regprocedure::text, 'public.', '') || '=' || md5(pg_get_functiondef(oid))) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_admin_message_retry_check', 'zella_business_welcome', 'zella_calendar_mark_error', 'zella_capture_lead', 'zella_check_milestones', 'zella_config_migration_apply', 'zella_detect_transfer_failures', 'zella_finish_calendar_sync', 'zella_meta_fail_event', 'zella_meta_record_check', 'zella_performance_review', 'zella_record_callback_attempt', 'zella_remind_integrations', 'zella_report_call_failure', 'zella_website_record_discovery', 'zella_website_record_page')")
[ "$got" = "$want" ] && ok "all 16 functions end at the md5s the file records" || bad "md5s: $got"
[ "$(q "$BARE")" = "$LEFT" ] && ok "no function says \"Zella\" alone now, except the 2 left to open PRs (#267, #270)" || bad "still bare: $(q "$BARE")"
[ "$(q "$WELCOME" | tail -1)" = " or messages, open Zella Voice and go to Settings." ] && ok "a business going live is told \"open Zella Voice and go to Settings.\"" || bad "welcome after: $(q "$WELCOME")"
[ "$(q "$OTHER")" = "$other" ] && [ "$(q "$GRANTS")" = "$grants" ] && ok "every other function and every grant is unchanged" || bad "other functions or grants changed"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_brand_name_full'")" = 16 ] && ok "the 16 original bodies are archived for the rollback" || bad "archive rows"

# the rollback refuses a changed function and changes nothing (same signature and grants, one word different)
edit() { q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_check_milestones()'::regprocedure), '$1', '$2'); end \$\$" > /dev/null; }
edit "Zella Voice is on the line for you." "Zella Voice is here for you."
changed=$(fp); out=$(rollback)
grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(fp)" = "$changed" ] && ok "the rollback refuses a changed function and changes nothing" || bad "rollback drift: $out"
edit "Zella Voice is here for you." "Zella Voice is on the line for you."

rollback > /dev/null && rollback > /dev/null
[ "$(fp)" = "$before" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_brand_name_full'")" = 0 ] \
  && ok "the rollback (twice) restores production's structure exactly and leaves no archive rows" || bad "rollback: $(rollback)"
[ "$(q "$BARE")" = "$before_bare" ] && [ "$(q "$OTHER")" = "$other" ] && ok "after the rollback the same functions say \"Zella\" alone as before" || bad "after rollback: $(q "$BARE")"
"${A[@]}" -d "$DB" -f "$F" > /dev/null && [ "$(q "$BARE")" = "$LEFT" ] && ok "applies again after the rollback" || bad "reapply"

# on the versions the files applied between that state and this one left (production just before this file)
if zown_now; then echo "NOTE part 1 covers the versions this file met"; else
"${A[@]}" -d postgres -c "drop database if exists $DB2" > /dev/null
"$REPO/tests/lib/build_live.sh" "$DB2" --until zella_brand_name_full > /dev/null || { bad "could not build the second copy"; exit 1; }
before2=$(fp "$DB2")
[ "$(q "select md5(pg_get_functiondef('public.zella_config_migration_apply(uuid)'::regprocedure))" "$DB2")" = edd0318b1634a2ac89bfeb3214d6977a ] \
  && ok "the second copy has the pending files' versions" || bad "second copy version"
"${A[@]}" -d "$DB2" -f "$F" > /dev/null && "${A[@]}" -d "$DB2" -f "$F" > /dev/null \
  && [ "$(q "select md5(pg_get_functiondef('public.zella_config_migration_apply(uuid)'::regprocedure))" "$DB2")" = b0bc6b23c7cae962b722e6cd76bd21c2 ] \
  && [ "$(q "$BARE" "$DB2")" = "$LEFT" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_brand_name_full'" "$DB2")" = 15 ] \
  && ok "on the pending versions: applies twice, patches zella_config_migration_apply, leaves the one already fixed (zella_record_callback_attempt, sql/zella_contact_window.sql) alone, no bare \"Zella\" left" \
  || bad "pending: $(q "$BARE" "$DB2") $(q "select count(*) from public.zella_function_archive where migration = 'zella_brand_name_full'" "$DB2")"
rollback "$DB2" > /dev/null && [ "$(fp "$DB2")" = "$before2" ] && ok "on the pending versions the rollback restores everything exactly" || bad "pending rollback"
fi
fi

echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
