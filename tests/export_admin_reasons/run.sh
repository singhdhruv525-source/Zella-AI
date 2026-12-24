#!/usr/bin/env bash
# sql/zella_export_admin_reasons.sql: the export's lists name staff_invitation_admin_reasons, left out as ours (D-185, TEN-9).
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the checks marked "before" must then hold and the rest fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zexpadm_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_export_admin_reasons
A=6a900000-0000-4000-8000-0000000000a1; B=6a900000-0000-4000-8000-0000000000b1
why() { q "select coalesce(string_agg(why, ','), 'nowhere') from public.zella_export_left_out() where table_name = 'staff_invitation_admin_reasons'"; }
if [ "${BEFORE:-0}" = 1 ]; then is "before: in neither list" "$(why)" nowhere; pcy_end; exit; fi
E0=$(q "select md5(public.zella_export_tables()::text)"); L0=$(q "select md5(string_agg(table_name || why, ',' order by table_name)) from public.zella_export_left_out()")
pcy_cycle
is "left out, as Zella Voice's own record" "$(why)" internal
is "what is exported, and why the rest isn't, is as before" "$(q "select md5(public.zella_export_tables()::text)") $(q "select md5(string_agg(table_name || why, ',' order by table_name)) from public.zella_export_left_out() where table_name <> 'staff_invitation_admin_reasons'")" "$E0 $L0"
is "nobody signed in reads the list or the table" "$(q "select has_function_privilege('authenticated', 'public.zella_export_left_out()', 'execute') or has_table_privilege('authenticated', 'public.staff_invitation_admin_reasons', 'select')")" f
# another pending file adds a name of its own to the same list (already there when that file is applied first): either order, and each rollback keeps the other's
other() { q "do \$x\$ begin if pg_get_functiondef('public.zella_export_left_out()'::regprocedure) !~ 'text_suggestion_jobs' then execute replace(pg_get_functiondef('public.zella_export_left_out()'::regprocedure), \$t\$'store_lookup_guards',\$t\$, \$t\$'store_lookup_guards', 'text_suggestion_jobs',\$t\$); end if; end \$x\$" > /dev/null; }
other; o=$(run "$F"); is "after another file's name was added it still finds its own" "$(grep -c ERROR <<< "$o") $(why)" "0 internal"
run "$RB" > /dev/null; is "its rollback keeps the other name" "$(why) $(q "select why from public.zella_export_left_out() where table_name = 'text_suggestion_jobs'")" "nowhere machinery"
run "$F" > /dev/null; is "and it applies after the other file" "$(why)" internal
# sql/zella_google_profile_sign_in.sql checks the list's exact version, so while it is pending it goes before this file
order=$(cd "$REPO" && node scripts/deploy_order.mjs | tr '\n' ' ')
case "$order" in *zella_google_profile_sign_in*) is "the Google profile file goes before this one" "$([[ "$order" == *zella_google_profile_sign_in*zella_export_admin_reasons* ]] && grep -qx 'after: zella_google_profile_sign_in' "$REPO"/docs/admin/deploy-order.d/*-zella_export_admin_reasons.txt; echo $?)" 0;; esac
pcy_drift "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_export_left_out()'::regprocedure), \$t\$'signup_provision_jobs', 'staff_invitation_admin_reasons',\$t\$, \$t\$'staff_invitation_admin_reasons', 'signup_provision_jobs',\$t\$); end \$x\$"
pcy_end
