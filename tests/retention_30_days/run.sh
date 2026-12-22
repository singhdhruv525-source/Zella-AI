#!/usr/bin/env bash
# sql/zella_retention_30_days.sql on an ISOLATED copy of production (tests/lib/build_live.sh). Never production (QA-1).
# Test data only (SEC-4). Checks:
#   before: a canceled business is kept 90 days and recordings 90 days (the checks fail: they show what changes)
#   the file applies, and applies again changing nothing
#   after: a canceled business gets retention_until = cancelled_at + 30 days, from the setting and from the trigger's
#   fallback; the owner's notice says that date; a business canceled before keeps its retention_until; recordings 30
#   days, transcripts and every other period unchanged, legal status and the purge switch unchanged, a legal hold
#   untouched; the privacy draft 0.2 is current and says 30 days (recordings, canceled business) and 90 (transcripts)
#   the rollback (twice) restores every function, setting, period and draft exactly, and a cancel is 90 days again;
#   an accepted 0.2 is retired, not deleted; an unexpected retention_days, a changed function and a period changed
#   since are refused; the version guard accepts sql/zella_money_dates.sql's lifecycle trigger.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zretention30_$$}
. "$REPO/tests/lib/own_state.sh" zella_retention_30_days   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'for d in "$DB" "${DB}_md"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
MIG="$REPO/sql/zella_retention_30_days.sql"; RB="$REPO/sql/rollback/zella_retention_30_days_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$MIG" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
# everything the file and its rollback touch, as one fingerprint
state() { q "select md5(string_agg(x, '|' order by x)) from (
  select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.oid in ('public.zella_business_before_trigger()'::regprocedure, 'public.zella_business_lifecycle_trigger()'::regprocedure)
  union all select 'set:' || coalesce((select to_jsonb(s)::text from public.platform_settings s where key = 'retention_days'), 'none')
  union all select 'pol:' || to_jsonb(d)::text from public.data_retention_policies d
  union all select 'doc:' || kind || version || status || md5(body) from public.legal_documents
  union all select 'mv:' || count(*) from public.zella_migration_values where migration = 'zella_retention_30_days') t"; }

OWNER=f3000000-0000-0000-0000-000000000001
q "insert into auth.users (id, email, email_confirmed_at) values ('$OWNER', 'owner@example.com', now())" > /dev/null || exit 1
mk() { # name -> business id, with an owner (for the notice)
  local b; b=$(q "insert into public.businesses (name, industry_id) select '$1', id from public.industries where launch_state = 'launched' order by slug limit 1 returning id" | head -1)
  q "insert into public.business_members (business_id, user_id, role, status) values ('$b', '$OWNER', 'owner', 'active')" > /dev/null || exit 1
  echo "$b"
}
cancel() { q "update public.businesses set cancelled_at = now(), is_active = false where id = '$1'" > /dev/null || bad "cancel $1"; }
days() { q "select extract(day from retention_until - cancelled_at)::int from public.businesses where id = '$1'"; }
notice_ok() { # business -> t when the notice names its retention date
  q "select bool_or(position(to_char(b.retention_until, 'Mon DD, YYYY') in n.body) > 0) from public.businesses b join public.staff_notifications n on n.business_id = b.id and n.kind = 'account_cancelled' where b.id = '$1'"; }
period() { q "select days from public.data_retention_policies where data_class = '$1'"; }

before=$(state)
# a legal hold on a business canceled before the change
HB=$(mk "On hold"); q "insert into public.legal_holds (business_id, reason, placed_by) values ('$HB', 'Counsel asked', '$OWNER')" > /dev/null || exit 1
hold_before=$(q "select md5(string_agg(to_jsonb(h)::text, '|')) from public.legal_holds h")

# ---- before: the checks that must fail now
B0=$(mk "Canceled before"); cancel "$B0"
if ! zown_now; then
d=$(days "$B0"); [ "$d" = 90 ] && ok "before: a canceled business is kept 90 days (what changes)" || bad "before: $d days"
[ "$(period call_recordings)" = 90 ] && ok "before: recordings are kept 90 days (what changes)" || bad "before: recordings $(period call_recordings)"
fi
q "update public.businesses set cancelled_at = null where id = '$HB'" > /dev/null; cancel "$HB"
hb_until=$(q "select retention_until from public.businesses where id = '$HB'")
b0_until=$(q "select retention_until from public.businesses where id = '$B0'")

# ---- apply twice
if ! zown_now; then
out=$(apply) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
fi
after1=$(state)
if ! zown_now; then
out=$(apply) && ok "the file applies again" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"
fi
[ "$(state)" = "$after1" ] && ok "the second run changes nothing" || bad "the second run changed something"

# ---- after
B1=$(mk "Canceled after"); cancel "$B1"
d=$(days "$B1"); [ "$d" = 30 ] && ok "a business canceled now gets retention_until = cancelled_at + 30 days" || bad "after: $d days"
[ "$(notice_ok "$B1")" = t ] && ok "the owner's notice says the 30 day date" || bad "notice: $(q "select body from public.staff_notifications where business_id = '$B1' and kind = 'account_cancelled'")"
[ "$(q "select value from public.platform_settings where key = 'retention_days'")" = 30 ] && ok "retention_days is 30" || bad "retention_days"
# the fallback, with no setting row (a separate transaction, rolled back)
fb=$("${P[@]}" -d "$DB" -c "begin; delete from public.platform_settings where key = 'retention_days';
  update public.businesses set cancelled_at = now() where id = '$(mk "Fallback")';
  select extract(day from retention_until - cancelled_at)::int from public.businesses where name = 'Fallback'; rollback;" | grep -E '^[0-9]+$')
[ "$fb" = 30 ] && ok "with no retention_days row the trigger falls back to 30 days" || bad "fallback: $fb"
fn=$(q "select position(\$\$interval '30 days'\$\$ in pg_get_functiondef('public.zella_business_lifecycle_trigger()'::regprocedure)) > 0 and position(\$\$interval '90 days'\$\$ in pg_get_functiondef('public.zella_business_lifecycle_trigger()'::regprocedure)) = 0")
[ "$fn" = t ] && ok "the notice's fallback date is 30 days" || bad "lifecycle fallback"
[ "$(q "select retention_until from public.businesses where id = '$B0'")" = "$b0_until" ] && ok "a business canceled before keeps its retention_until (not shortened)" || bad "B0 changed"
[ "$(q "select retention_until from public.businesses where id = '$HB'")" = "$hb_until" ] && ok "a business on a legal hold keeps its retention_until" || bad "HB changed"
[ "$(q "select md5(string_agg(to_jsonb(h)::text, '|')) from public.legal_holds h")" = "$hold_before" ] && ok "legal holds untouched" || bad "legal holds changed"
pol=$(q "select string_agg(data_class || '=' || days || ':' || legal_status, ',' order by data_class) from public.data_retention_policies")
[ "$pol" = "audit_logs=2555:pending_legal_review,call_recordings=30:pending_legal_review,call_transcripts=90:pending_legal_review,cancelled_business=30:pending_legal_review,documents_cancelled_business=30:pending_legal_review,documents_owner_id_verified=90:pending_legal_review,documents_replaced=30:pending_legal_review,message_bodies=730:pending_legal_review" ] \
  && ok "recordings 30 days, transcripts 90, every other period and every legal status unchanged" || bad "periods: $pol"
q "select note from public.data_retention_policies where data_class = 'cancelled_business'" | grep -q "retention_days, 30 today" && ok "the cancelled_business note says 30" || bad "cb note"
[ "$(q "select value from public.platform_settings where key = 'retention_purge_enabled'")" = false ] && ok "automatic deletion stays off" || bad "purge switch"
doc=$(q "select (d ->> 'version') || ',' || (d ->> 'draft') || ',' || (position('a. Call recordings: 30 days after the call' in d ->> 'body') > 0) || ',' || (position('Call transcripts: 90 days after the call' in d ->> 'body') > 0)
  || ',' || (position('kept for 30 days and then removed' in d ->> 'body') > 0) || ',' || (position('90 days and then removed' in d ->> 'body') = 0) from public.zella_legal_current('privacy') d")
[ "$doc" = "0.2,true,true,true,true,true" ] && ok "the current privacy draft is 0.2: recordings 30 days, transcripts 90, canceled business 30" || bad "privacy: $doc"
[ "$(q "select md5(body) from public.legal_documents where kind = 'privacy' and version = '0.1'")" = 92241f234e02ac6f01bd205cbcbe2062 ] && ok "the 0.1 draft is unchanged" || bad "0.1 changed"

if ! zown_now; then
# ---- rollback twice: exact
for i in 1 2; do out=$(rollback) || bad "rollback run $i: $out"; done
[ "$(state)" = "$before" ] && ok "the rollback runs twice and restores functions, setting (no row), periods and drafts exactly" || bad "rollback state differs"
B2=$(mk "Canceled after rollback"); cancel "$B2"
[ "$(days "$B2")" = 90 ] && ok "after the rollback a cancel is 90 days again" || bad "after rollback: $(days "$B2")"
[ "$(period call_recordings)" = 90 ] && ok "after the rollback recordings are 90 days again" || bad "rb recordings"
[ "$(q "select retention_until from public.businesses where id = '$B1'")" != "" ] && ok "the rollback writes no business row (B1 keeps its 30 days)" || bad "B1"
[ "$(q "select md5(string_agg(to_jsonb(h)::text, '|')) from public.legal_holds h")" = "$hold_before" ] && ok "legal holds untouched by the rollback" || bad "legal holds changed by rollback"

# ---- an accepted 0.2 is retired, not deleted, and comes back on a new apply
apply > /dev/null || bad "re-apply"
q "insert into public.legal_acceptances (document_id, business_id, user_id) select id, '$B1', '$OWNER' from public.legal_documents where kind = 'privacy' and version = '0.2'" > /dev/null
out=$(rollback) || bad "rollback with an acceptance: $out"
r=$(q "select status from public.legal_documents where kind = 'privacy' and version = '0.2'") ; v=$(q "select zella_legal_current('privacy') ->> 'version'")
[ "$r,$v" = "retired,0.1" ] && ok "an accepted 0.2 is kept as retired (its acceptance stays) and 0.1 is current again" || bad "accepted: $r,$v"
apply > /dev/null && [ "$(q "select zella_legal_current('privacy') ->> 'version'")" = 0.2 ] && ok "applying again makes 0.2 the current draft again" || bad "re-apply after retire"
rollback > /dev/null || bad "rollback"
q "delete from public.legal_acceptances; delete from public.legal_documents where version = '0.2'" > /dev/null
[ "$(state)" = "$before" ] && ok "back to the state before" || bad "not back"

# ---- a retention_days row of 90 (production may have one from an earlier seed) becomes 30 and comes back exactly
q "insert into public.platform_settings (key, value, updated_at) values ('retention_days', '90', '2026-01-02T03:04:05Z')" > /dev/null
s90=$(state); apply > /dev/null || bad "apply over 90"
[ "$(q "select value from public.platform_settings where key = 'retention_days'")" = 30 ] && ok "a retention_days row of 90 becomes 30" || bad "90 row"
rollback > /dev/null || bad "rollback over 90"
[ "$(state)" = "$s90" ] && ok "and the rollback puts back 90 with its date exactly" || bad "90 row rollback"
q "delete from public.platform_settings where key = 'retention_days'" > /dev/null

# ---- shortening recordings while their deletion could run is refused
q "select set_config('zella.retention_switch', 'on', false); update public.platform_settings set value = 'true' where key = 'retention_purge_enabled'; update public.data_retention_policies set legal_status = 'approved' where data_class = 'call_recordings'" > /dev/null || bad "switch on"
s1=$(state); out=$(apply) && bad "recordings were shortened while their deletion could run" || { [ "$(state)" = "$s1" ] && echo "$out" | grep -q DELETION_WOULD_START && ok "with recordings approved and the purge switch on, the file refuses (DELETION_WOULD_START)" || bad "would start: $out"; }
q "select set_config('zella.retention_switch', 'on', false); update public.platform_settings set value = 'false' where key = 'retention_purge_enabled'; update public.data_retention_policies set legal_status = 'pending_legal_review' where data_class = 'call_recordings'" > /dev/null || bad "switch off"
[ "$(state)" = "$before" ] && ok "back to the state before" || bad "not back after the switch test"

# ---- review on #813: a retention_days row already 30 before the file; two rollbacks never refuse
q "insert into public.platform_settings (key, value, updated_at) values ('retention_days', '30', '2026-01-02T03:04:05Z')" > /dev/null
s30=$(state); apply > /dev/null || bad "apply over 30"
out1=$(rollback) && out2=$(rollback) && [ "$(state)" = "$s30" ] && ok "with retention_days already 30, the rollback runs twice without ROLLBACK_DRIFT and leaves 30 exactly" || bad "30 before: $out1 $out2"
q "delete from public.platform_settings where key = 'retention_days'" > /dev/null

# ---- review on #813: an unaccepted draft 0.2 edited since is never deleted over its edits
apply > /dev/null; q "update public.legal_documents set body = body || ' Counsel edit.' where kind = 'privacy' and version = '0.2'" > /dev/null
s1=$(state); out=$(rollback) && bad "an edited draft 0.2 was rolled back over" || { [ "$(state)" = "$s1" ] && echo "$out" | grep -q ROLLBACK_DRIFT && ok "an edited, unaccepted draft 0.2 makes the rollback refuse (ROLLBACK_DRIFT), nothing changes" || bad "edited 0.2: $out"; }
q "update public.legal_documents set body = replace(body, ' Counsel edit.', '') where kind = 'privacy' and version = '0.2'" > /dev/null; rollback > /dev/null || bad "rollback after undoing the edit"
[ "$(state)" = "$before" ] && ok "back to the state before" || bad "not back after the edit test"

# ---- review on #813: the purge switch can't be turned on between the file's check and its writes
# a session switches purges on and approves recordings, and commits only after the file has started: the file waits for
# its row locks, then sees the switch on and refuses (without the locks it read the old state and shortened the period)
"${P[@]}" -d "$DB" -c "begin; select set_config('zella.retention_switch', 'on', true);
  update public.platform_settings set value = 'true' where key = 'retention_purge_enabled';
  update public.data_retention_policies set legal_status = 'approved' where data_class = 'call_recordings';
  select pg_sleep(3); commit;" > /dev/null 2>&1 &
racer=$!; sleep 1
out=$(apply); wait $racer
rp=$(q "select days from public.data_retention_policies where data_class = 'call_recordings'")
if echo "$out" | grep -q DELETION_WOULD_START && [ "$rp" = 90 ]; then ok "a purge switch turned on while the file runs makes it refuse (DELETION_WOULD_START), recordings stay 90 days"
else bad "race: recordings $rp days, $(echo "$out" | grep -m1 -E 'ERROR|DELETION' || echo applied)"; rollback > /dev/null; fi
q "select set_config('zella.retention_switch', 'on', false); update public.platform_settings set value = 'false' where key = 'retention_purge_enabled'; update public.data_retention_policies set legal_status = 'pending_legal_review' where data_class = 'call_recordings'" > /dev/null
[ "$(state)" = "$before" ] && ok "back to the state before" || bad "not back after the race test"

# ---- refusals
q "insert into public.platform_settings (key, value) values ('retention_days', '45')" > /dev/null
s1=$(state); out=$(apply) && bad "an owner-set retention_days (45) was overwritten" || { [ "$(state)" = "$s1" ] && echo "$out" | grep -q VERSION_MISMATCH && ok "an owner-set retention_days (45) is refused, nothing changes" || bad "45: $out"; }
q "delete from public.platform_settings where key = 'retention_days'" > /dev/null
apply > /dev/null; q "update public.data_retention_policies set days = 31 where data_class = 'call_recordings'" > /dev/null
s1=$(state); out=$(rollback) && bad "a period changed since was overwritten by the rollback" || { [ "$(state)" = "$s1" ] && echo "$out" | grep -q ROLLBACK_DRIFT && ok "the rollback refuses a period changed since (ROLLBACK_DRIFT), nothing changes" || bad "drift: $out"; }
q "update public.data_retention_policies set days = 30 where data_class = 'call_recordings'" > /dev/null; rollback > /dev/null || bad "rollback"
q "create or replace function public.zella_business_before_trigger() returns trigger language plpgsql set search_path = public as \$f\$ begin return new; end \$f\$" > /dev/null
out=$(apply) && bad "a changed trigger was overwritten" || { echo "$out" | grep -q VERSION_MISMATCH && ok "a changed trigger function is refused (VERSION_MISMATCH)" || bad "changed fn: $out"; }
fi

# ---- sql/zella_money_dates.sql's lifecycle trigger (built, not applied) is accepted and changed too
DB2=${DB}_md; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB2" || exit 1
if ! zown_now; then
"${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $DB2" -c "create database $DB2 template $ZPG_TEMPLATE" > /dev/null || exit 1
{ echo "set check_function_bodies = off;"; sed -n '/^CREATE OR REPLACE FUNCTION public.zella_business_lifecycle_trigger()/,/^end \$function\$;/p' "$REPO/sql/zella_money_dates.sql"; } | "${P[@]}" -d "$DB2" -f - > /dev/null || bad "money_dates trigger"
m0=$("${P[@]}" -d "$DB2" -c "select md5(pg_get_functiondef('public.zella_business_lifecycle_trigger()'::regprocedure))")
"${P[@]}" -d "$DB2" -c "set client_min_messages = warning" -f "$MIG" > /dev/null 2>&1 && ok "applies on top of zella_money_dates's lifecycle trigger" || bad "money_dates version refused"
m1=$("${P[@]}" -d "$DB2" -c "select md5(prosrc) from pg_proc where oid = 'public.zella_business_lifecycle_trigger()'::regprocedure")
[ "$m1" = 128d6cc30d2786b057fc54f3da860bbc ] && ok "and gives it the 30 day fallback" || bad "money_dates after: $m1"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB2" -q > /dev/null 2>&1 || bad "money_dates rollback"
[ "$("${P[@]}" -d "$DB2" -c "select md5(pg_get_functiondef('public.zella_business_lifecycle_trigger()'::regprocedure))")" = "$m0" ] && ok "and its rollback restores zella_money_dates's version exactly" || bad "money_dates rollback state"
fi
"${P[@]}" -d postgres -c "drop database if exists $DB2" > /dev/null

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
