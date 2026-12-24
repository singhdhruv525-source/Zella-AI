#!/usr/bin/env bash
# Sourced by the AI and phone backend tests (tests/aiphone_*/run.sh). Builds an ISOLATED copy of production's schema
# (tests/lib/build_live.sh, never production, QA-1), applies the not yet applied files they need, and seeds made up
# people and businesses only (SEC-4). Usage, after setting DB and REPO:
#   . "$REPO/tests/lib/aiphone_fixtures.sh" zella_setup_test_calls ...   (extra files to apply, in order)
# People: U1 the owner, U2 the partner (named through zella_platform_partner_set), U3 platform operations
# (businesses.manage, telephony.manage, ai.configure, platform.configure), U4 support (support.manage), U5 read only,
# U6 content reviewer (calls.content), U7 billing (billing.view, billing.manage). Every one has businesses.view.
# Businesses: A and B (beauty salon, live), C (dental, live: a regulated industry), S (beauty salon, still in setup,
# phone (512) 555-0100). Numbers: NA (A's), NB (B's), NS (S's).
# AIPHONE_UNTIL=<file> (optional) builds production just before that applied file (build_live.sh --until), for a
# suite whose own file is already in sql/MANIFEST; unset, the build is production now, as before.
set -uo pipefail
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# never the shared template or another server's database, checked before anything is dropped (tests/lib/template_guard_test.sh)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" ${AIPHONE_UNTIL:+--until "$AIPHONE_UNTIL"} || exit 1
# a suite that drops only what it made records its database here, right after it is made and before anything else can fail
declare -F zella_after_build > /dev/null && zella_after_build
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
# applies a file and then its rollback with the cron schema out of sight, as on a database without pg_cron (the
# schema is put back whatever happens)
nocron_cycle() { local rc=0; q "alter schema cron rename to zella_cron_hidden" > /dev/null || return 1
  "${P[@]}" -f "$1" > /dev/null 2>&1 && "${P[@]}" -f "$2" > /dev/null 2>&1 || rc=1
  q "alter schema zella_cron_hidden rename to cron" > /dev/null; return $rc; }
# the files the build already holds (sql/MANIFEST, up to AIPHONE_UNTIL) are never applied again: production has them
# since the 9 Dec 2026 deploy, and a second apply would meet later files' versions (VERSION_MISMATCH)
IN_BUILD=" $(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | awk -v u="${AIPHONE_UNTIL:-}" '$0 == u {exit} {print}' | tr '\n' ' ') "
for f in zella_admin_access_safety zella_live_switches zella_platform_approvers zella_ai_model_gate "$@"; do
  case "$IN_BUILD" in *" $f "*) continue;; esac
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL needs $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
U=ca000000-0000-0000-0000-00000000000
A=ca000000-0000-0000-0000-0000000000a1; B=ca000000-0000-0000-0000-0000000000b1; C=ca000000-0000-0000-0000-0000000000c1; S=ca000000-0000-0000-0000-0000000000d1
NA=ca000000-0000-0000-0000-0000000001a1; NB=ca000000-0000-0000-0000-0000000001b1; NS=ca000000-0000-0000-0000-0000000001d1
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@aiphone.test',now()), ('${U}2','partner@aiphone.test',now()), ('${U}3','ops@aiphone.test',now()),
     ('${U}4','support@aiphone.test',now()), ('${U}5','readonly@aiphone.test',now()), ('${U}6','content@aiphone.test',now()), ('${U}7','billing@aiphone.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','read_only_admin',true), ('${U}3','platform_operations',true),
     ('${U}4','support_admin',true), ('${U}5','read_only_admin',true), ('${U}6','security_admin',true), ('${U}7','billing_admin',true);
   delete from public.platform_role_permissions where role in ('platform_operations','support_admin','read_only_admin','security_admin','billing_admin');
   insert into public.platform_role_permissions (role, permission) values
     ('platform_operations','businesses.view'), ('platform_operations','businesses.manage'), ('platform_operations','telephony.manage'),
     ('platform_operations','ai.configure'), ('platform_operations','platform.configure'), ('support_admin','businesses.view'), ('support_admin','support.manage'),
     ('read_only_admin','businesses.view'), ('security_admin','businesses.view'), ('security_admin','calls.content'),
     ('billing_admin','businesses.view'), ('billing_admin','billing.view'), ('billing_admin','billing.manage');
   -- the launch gate (sql/zella_industry_launch_gate.sql, L6) keeps dental closed to new businesses; these stand for
   -- businesses made before the gate (DB-5), so its trigger is off for this one insert only, when it exists
   do \$\$ begin if exists (select 1 from pg_trigger where tgname = 'zella_business_industry_gate_trg' and tgrelid = 'public.businesses'::regclass) then alter table public.businesses disable trigger zella_business_industry_gate_trg; end if; end \$\$;
   insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$A', 'Maple Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550101', 'America/Chicago'),
     ('$B', 'Birch Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550102', 'America/Chicago'),
     ('$C', 'Cedar Test Dental', (select id from public.industries where slug = 'dental'), 'active', '+15125550103', 'America/Chicago'),
     ('$S', 'Setup Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'ai_setup', '(512) 555-0100', 'America/Chicago');
   do \$\$ begin if exists (select 1 from pg_trigger where tgname = 'zella_business_industry_gate_trg' and tgrelid = 'public.businesses'::regclass) then alter table public.businesses enable trigger zella_business_industry_gate_trg; end if; end \$\$;
   insert into public.business_phone_numbers (id, business_id, e164, label, status, vapi_phone_number_id) values
     ('$NA', '$A', '+15125550201', 'Main', 'active', 'vapi-test-a'), ('$NB', '$B', '+15125550202', 'Main', 'active', 'vapi-test-b'),
     ('$NS', '$S', '+15125550204', 'Main', 'active', null)" > /dev/null || { echo "FAIL fixtures"; exit 1; }
srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Test partner')" > /dev/null
