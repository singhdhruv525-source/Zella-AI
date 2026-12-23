#!/bin/bash
# The sender number and address change only by a Zella Voice owner, with a reason, recorded
# (sql/zella_sender_setting_rules.sql; owner, 20 Dec 2026). Isolated server only (tests/lib/build_live.sh); never
# production (QA-1). Fake data only (SEC-4).
#   BEFORE=1 tests/sender_setting_rules/run.sh   the behavior checks without the file (they fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_sender_rules_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_sender_rules_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_sender_setting_rules   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | grep -v '^$' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_sender_setting_rules.sql"; RB="$REPO/sql/rollback/zella_sender_setting_rules_rollback.sql"
nfn() { q "select count(*) from pg_proc where proname in ('zella_sender_setting_guard','zella_admin_sender_setting_save')"; }
# past the rule under test, which refuses this direct write (checked below)
q "set session_replication_role = replica; insert into public.platform_settings (key, value) values ('sms_from_number', '\"\"'::jsonb), ('email_from_address', '\"hello@old.test\"'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  [ "$(nfn)" = 0 ] || bad "a clean database to start with"
  "${P[@]}" -f "$F" > /dev/null && [ "$(nfn)" = 2 ] && ok "applies (two functions and the trigger)" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
  "${P[@]}" -f "$F" > /dev/null && [ "$(nfn)" = 2 ] && ok "applies twice" || bad "second apply"
  [ "$(q "select has_function_privilege('authenticated', 'public.zella_admin_sender_setting_save(uuid,text,text,text)', 'execute')")" = f ] \
    && [ "$(q "select has_function_privilege('service_role', 'public.zella_admin_sender_setting_save(uuid,text,text,text)', 'execute')")" = t ] \
    && ok "server only: signed in people can't run the save" || bad "grants"
fi
fi

# people: 1 the owner, 2 the partner, 3 an admin with platform.configure, 4 nobody
U=c7100000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@snd.test',now()), ('${U}2','partner@snd.test',now()), ('${U}3','config@snd.test',now()), ('${U}4','none@snd.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','super_admin'), ('${U}3','support_admin')" > /dev/null
q "insert into public.platform_partner (user_id, reason, set_by) values ('${U}2', 'The partner, equal to the owner (D-80)', '${U}1')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','platform.configure')" > /dev/null
sv() { q "select public.zella_admin_sender_setting_save('${U}$1', '$2', '$3', '$4') ->> '${5:-value}'"; }
val() { q "select value #>> '{}' from public.platform_settings where key = '$1'"; }
audits() { q "select count(*) from public.audit_logs where action = 'platform.sender_setting_set'"; }
WHY="Moving to the support mailbox for replies"

[ "$(sv 3 email_from_address support@new.test "$WHY")" = OWNER_REQUIRED ] && ok "an admin with platform.configure who isn't an owner is refused" || bad "non owner: $(sv 3 email_from_address support@new.test "$WHY")"
[ "$(sv 4 email_from_address support@new.test "$WHY")" = OWNER_REQUIRED ] && ok "someone who isn't an admin is refused" || bad "nobody"
[ "$(sv 1 email_from_address support@new.test "short")" = REASON_REQUIRED ] && ok "a reason under 10 characters is refused" || bad "reason"
[ "$(sv 1 email_from_address not-an-address "$WHY")" = INVALID_SENDER_ADDRESS ] && ok "an address that isn't an email is refused" || bad "bad address"
[ "$(sv 1 sms_from_number 5551234567 "$WHY")" = INVALID_SENDER_NUMBER ] && ok "a number without its country code is refused" || bad "bad number"
[ "$(sv 1 response_time_minutes 5 "$WHY")" = INVALID_SETTING ] && ok "only the two sender settings" || bad "other key"
[ "$(val email_from_address)" = hello@old.test ] && [ "$(audits)" = 0 ] && ok "a refusal changes nothing and writes no audit row" || bad "refusal wrote"
[ "$(sv 1 email_from_address Support@New.test "$WHY")" = support@new.test ] && [ "$(val email_from_address)" = support@new.test ] && ok "the owner changes the address (lowercased)" || bad "owner save: $(sv 1 email_from_address Support@New.test "$WHY")"
[ "$(audits)" = 1 ] && [ "$(q "select concat_ws('|', user_id, old_data ->> 'value', new_data ->> 'value', new_data ->> 'reason') from public.audit_logs where action = 'platform.sender_setting_set'")" = "${U}1|hello@old.test|support@new.test|$WHY" ] \
  && ok "one audit row with who, before, after and the reason" || bad "audit: $(q "select concat_ws('|', user_id, old_data, new_data) from public.audit_logs where action = 'platform.sender_setting_set'")"
[ "$(sv 1 email_from_address support@new.test "$WHY" changed)" = false ] && [ "$(audits)" = 1 ] && ok "the same value changes nothing and writes no audit row" || bad "same value"
[ "$(sv 2 sms_from_number "+1 (555) 123-4567" "$WHY")" = +15551234567 ] && ok "the partner may change it too; the number is cleaned" || bad "partner: $(sv 2 sms_from_number "+1 (555) 123-4567" "$WHY")"
[ "$(q "update public.platform_settings set value = '\"+15550000000\"'::jsonb where key = 'sms_from_number'")" = SENDER_CHANGE_NEEDS_REASON ] && [ "$(val sms_from_number)" = +15551234567 ] \
  && ok "a direct write to a sender setting is refused (SENDER_CHANGE_NEEDS_REASON)" || bad "direct write: $(q "update public.platform_settings set value = '\"+15550000000\"'::jsonb where key = 'sms_from_number'")"
[ "$(q "delete from public.platform_settings where key = 'email_from_address'")" = SENDER_CHANGE_NEEDS_REASON ] && ok "and a direct delete" || bad "direct delete"
[ "$(q "update public.platform_settings set key = 'sms_from_number_old' where key = 'sms_from_number'")" = SENDER_CHANGE_NEEDS_REASON ] && [ "$(val sms_from_number)" = +15551234567 ] \
  && ok "renaming a sender setting away is refused" || bad "rename away: $(q "update public.platform_settings set key = 'sms_from_number_old' where key = 'sms_from_number'")"
q "insert into public.platform_settings (key, value) values ('zt_spare_setting', '\"spare@new.test\"'::jsonb) on conflict (key) do nothing" > /dev/null
[ "$(q "update public.platform_settings set key = 'email_from_address' where key = 'zt_spare_setting'")" = SENDER_CHANGE_NEEDS_REASON ] && [ "$(val email_from_address)" = support@new.test ] \
  && ok "renaming another setting into a sender key is refused" || bad "rename into: $(q "update public.platform_settings set key = 'email_from_address' where key = 'zt_spare_setting'")"
q "delete from public.platform_settings where key = 'zt_spare_setting'" > /dev/null
[ -z "$(q "update public.platform_settings set value = '7'::jsonb where key = 'response_time_minutes'")" ] && ok "every other setting still saves directly" || bad "other setting: $(q "update public.platform_settings set value = '7'::jsonb where key = 'response_time_minutes'")"

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$RB" > /dev/null && [ "$(nfn)" = 0 ] && ok "rollback drops the trigger and both functions" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  [ "$(val email_from_address)" = support@new.test ] && [ "$(audits)" = 2 ] && ok "rollback keeps the values and audit rows (DB-4)" || bad "rollback data"
  "${P[@]}" -f "$RB" > /dev/null && ok "rollback runs twice" || bad "second rollback"
  "${P[@]}" -f "$F" > /dev/null && [ "$(nfn)" = 2 ] && ok "applies again after the rollback" || bad "re-apply"
  q "create or replace function public.zella_sender_setting_guard() returns trigger language plpgsql as \$\$ begin return coalesce(new, old); end \$\$" > /dev/null
  [ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "the file refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
  [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
fi
fi
echo "$fails failed"; [ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
