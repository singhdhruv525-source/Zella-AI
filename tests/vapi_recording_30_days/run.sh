#!/usr/bin/env bash
# sql/zella_vapi_recording_30_days.sql on an ISOLATED copy of production (tests/lib/build_live.sh) with the pending
# files before it in the deploy order applied first (tests/lib/pending_until.sh). Never production (QA-1). Test data only (SEC-4).
# Owner, 13 Dec 2026 (D-291): no own copy of recordings; Vapi's copy is deleted at 30 days (the call_recordings period),
# no longer after both periods; our own transcript keeps its 90 days; past 30 days the server no longer offers a
# recording. Legal hold always wins; vapi_deletion_live stays off, so nothing is sent. The period is the business's own:
# 30 days by default (no plan, Core, Nova), Apex 90 days, Custom and the longer recording storage add-on 1 year
# (owner, 13 Dec 2026; the price list, sql/zella_pricing_v11.sql).
# The checks run before the file (they must fail: the old timing), after it (applied twice), and after its rollback
# (applied twice: the old timing again, and every changed definition exactly as before).
# The purge switch and the legal approval are turned on in this copy only, so the daily job runs at all.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zvapirec30_$$}
. "$REPO/tests/lib/own_state.sh" zella_vapi_recording_30_days   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
MIG="$REPO/sql/zella_vapi_recording_30_days.sql"; RB="$REPO/sql/rollback/zella_vapi_recording_30_days_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$1" 2>&1; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
# a signed in person (aal2) reading an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
defs() { q "select md5(string_agg(x, '|' order by x)) from (
  select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.oid in ('public.zella_retention_auto_run()'::regprocedure, 'public.zella_get_call_recording(uuid)'::regprocedure)
  union all select 'view:' || md5(pg_get_viewdef('public.calls_view'::regclass)) || coalesce(array_to_string((select relacl from pg_class where oid = 'public.calls_view'::regclass), ','), '')
  union all select 'cand:' || md5(pg_get_functiondef('public.zella_retention_candidates(text,timestamp with time zone)'::regprocedure))
  union all select 'opts:' || array_to_string((select reloptions from pg_class where oid = 'public.calls_view'::regclass), ',')
  union all select 'new:' || (to_regprocedure('public.zella_recording_period_days(uuid)') is not null) || (to_regprocedure('public.zella_recording_past_period(uuid,timestamp with time zone)') is not null)
  union all select 'mv:' || count(*) from public.zella_migration_values where migration = 'zella_vapi_recording_30_days') t"; }

# the pending files before it in the deploy order (zella_retention_30_days, zella_call_answered_readers, ...), as the
# deploy meets them (tests/lib/pending_until.sh)
# fixture: the launch gate (sql/zella_industry_launch_gate.sql) lets a business be made only in a launched industry
q "update public.industries set launch_state = 'launched' where launch_state is distinct from 'launched'" > /dev/null || exit 1
"${P[@]}" -d "$DB" -c "select set_config('zella.retention_switch', 'on', false);
  update public.platform_settings set value = 'true' where key = 'retention_purge_enabled';
  update public.data_retention_policies set legal_status = 'approved' where data_class in ('call_recordings', 'call_transcripts');" > /dev/null || exit 1
[ "$(q "select value from public.platform_settings where key = 'vapi_deletion_live'")" = false ] || { echo "FAIL vapi_deletion_live is not off"; exit 1; }
base_defs=$(defs)

OWN_A=f5000000-0000-0000-0000-00000000000a; OWN_C=f5000000-0000-0000-0000-00000000000c
SEC=f5000000-0000-0000-0000-0000000000ad
q "insert into auth.users (id, email, email_confirmed_at) values ('$OWN_A', 'owner-a@example.com', now()), ('$OWN_C', 'owner-c@example.com', now());
   -- an admin's email address must be verified (zella_platform_admin_email_check)
   insert into auth.identities (user_id, provider, email, identity_data) select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true) from auth.users u where not exists (select 1 from auth.identities i where i.user_id = u.id); insert into auth.users (id, email, invited_at) values ('$SEC', 'security@example.com', now());
   insert into public.platform_admins (user_id, role) values ('$SEC', 'zella_owner')" > /dev/null || exit 1
biz() { # an industry with a calls module, switched on for the business
  local b; b=$(q "insert into public.businesses (name, industry_id) select '$1', im.industry_id from public.industry_modules im where im.slug = 'calls' and im.is_active order by im.industry_id limit 1 returning id" | head -1)
  q "insert into public.business_modules (business_id, module_id) select '$b', im.id from public.industry_modules im join public.businesses x on x.id = '$b' where im.slug = 'calls' and im.industry_id = x.industry_id" > /dev/null || exit 1
  q "insert into public.business_members (business_id, user_id, role, status) values ('$b', '$2', 'owner', 'active')" > /dev/null || exit 1; echo "$b"; }
fixtures() { # fresh calls for every round: name, business, age in days
  q "delete from public.provider_deletions; delete from public.legal_holds where reason = 'Counsel asked';
     delete from public.calls where external_call_id like 'test-%'" > /dev/null
  q "insert into public.legal_holds (business_id, reason, placed_by) values ('$B', 'Counsel asked', '$OWN_A')" > /dev/null || bad "hold"
  for c in "a31:$A:31" "a29:$A:29" "b31:$B:31" "c31:$C:31" "c29:$C:29" "n31:$N:31" "x31:$X:31" "x91:$X:91" "d91:$D:91"; do IFS=: read -r n b d <<< "$c"
    # calls kept with words and recording, whatever the plan (that rule, zella_recording_per_plan.sql, has its own suite)
    q "set session_replication_role = replica; insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, summary, created_at, ended_at)
       values ('$b', 'inbound', 'completed', 'test-$n', 'https://recordings.example.com/$n.wav', 'Caller asked about a haircut.', 'Asked about a haircut.',
               now() - interval '$d days', now() - interval '$d days' + interval '5 minutes')" > /dev/null || bad "call $n"
  done
}
A=$(biz "Shop A" "$OWN_A"); B=$(biz "Shop B on hold" "$OWN_A"); C=$(biz "Shop C" "$OWN_C")
plan() { # business, tier (the owner's price list v11)
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
     values ('$1', 1, '$2', 'monthly', 10000, 600, 800, 2500, 5, 1, 1, array['en'], 'test-$1', 'test', 'v11')" > /dev/null || { echo "FAIL plan $2"; exit 1; }; }
N=$(biz "Shop Nova" "$OWN_A"); plan "$N" nova
X=$(biz "Shop Apex" "$OWN_A"); plan "$X" apex
D=$(biz "Shop Nova with longer storage" "$OWN_A"); plan "$D" nova
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$D', 'v11', 'recording_storage_1_year', 1, 'chosen')" > /dev/null || { echo "FAIL add-on"; exit 1; }
col() { q "select $2 from public.calls where external_call_id = 'test-$1'"; }
queued() { q "select count(*) from public.provider_deletions where provider = 'vapi' and external_id = 'test-$1' and status = 'queued'"; }
id_of() { q "select id from public.calls where external_call_id = 'test-$1'"; }

checks() { # round name; returns the number of failed checks of this round, through $round_fails
  round_fails=0; local r=$1
  chk() { if [ "$2" = "$3" ]; then echo "PASS $r: $1"; else echo "FAIL $r: $1 (got '$2', want '$3')"; round_fails=$((round_fails + 1)); fi; }
  fixtures
  # the CRM, before the daily job: a recording past 30 days is not offered; a newer one is
  chk "calls_view withholds the recording of a call 31 days old" "$(as "$OWN_A" "(select coalesce(recording_url, 'none') from public.calls_view where id = '$(id_of a31)')")" none
  chk "calls_view still offers the recording of a call 29 days old" "$(as "$OWN_A" "(select recording_url from public.calls_view where id = '$(id_of a29)')")" "https://recordings.example.com/a29.wav"
  chk "calls_view keeps the transcript of a call 31 days old" "$(as "$OWN_A" "(select transcript from public.calls_view where id = '$(id_of a31)')")" "Caller asked about a haircut."
  chk "the call list says there is no recording past 30 days" "$(as "$OWN_A" "(select (public.zella_call_row(v) ->> 'has_recording') from public.calls_view v where v.id = '$(id_of a31)')")" false
  chk "zella_get_call_recording withholds the recording past 30 days" "$(as "$OWN_A" "coalesce(public.zella_get_call_recording('$(id_of a31)') ->> 'recording_url', 'none')")" none
  chk "zella_get_call_recording still gives it at 29 days" "$(as "$OWN_A" "public.zella_get_call_recording('$(id_of a29)') ->> 'recording_url'")" "https://recordings.example.com/a29.wav"
  chk "another business still can't read the call" "$(as "$OWN_C" "(select count(*)::text from public.calls_view where id = '$(id_of a29)')")" 0
  # the daily job (dry run at Vapi: vapi_deletion_live off)
  q "select public.zella_retention_auto_run()" > /dev/null || { echo "FAIL $r: the daily job failed"; round_fails=$((round_fails + 1)); }
  chk "a call 31 days old is queued for deletion at Vapi" "$(queued a31)" 1
  chk "and its transcript stays in our database" "$(col a31 transcript)" "Caller asked about a haircut."
  chk "and its recording link is removed here" "$(col a31 "coalesce(recording_url, 'none')")" none
  chk "a call 29 days old is not queued" "$(queued a29)" 0
  chk "and keeps its recording link" "$(col a29 recording_url)" "https://recordings.example.com/a29.wav"
  chk "a call under legal hold is not queued" "$(queued b31)" 0
  chk "and keeps its recording link and transcript" "$(col b31 "recording_url || ' / ' || transcript")" "https://recordings.example.com/b31.wav / Caller asked about a haircut."
  chk "another business's call 29 days old is untouched" "$(col c29 "recording_url || ' / ' || transcript")" "https://recordings.example.com/c29.wav / Caller asked about a haircut."
  chk "another business's call 29 days old is not queued" "$(queued c29)" 0
  chk "each queued deletion belongs to its own call's business" "$(q "select count(*) from public.provider_deletions d join public.calls c on c.external_call_id = d.external_id where d.business_id is distinct from c.business_id")" 0
  # each business's own period
  chk "Nova at day 31: queued at Vapi" "$(queued n31)" 1
  chk "Nova at day 31: recording link removed" "$(col n31 "coalesce(recording_url, 'none')")" none
  chk "Apex at day 31: not queued" "$(queued x31)" 0
  chk "Apex at day 31: recording kept" "$(col x31 recording_url)" "https://recordings.example.com/x31.wav"
  chk "Apex at day 31: still offered in the CRM" "$(as "$OWN_A" "(select recording_url from public.calls_view where id = '$(id_of x31)')")" "https://recordings.example.com/x31.wav"
  chk "Apex at day 91: queued at Vapi" "$(queued x91)" 1
  chk "Apex at day 91: recording link removed" "$(col x91 "coalesce(recording_url, 'none')")" none
  chk "longer storage add-on at day 91: not queued" "$(queued d91)" 0
  chk "longer storage add-on at day 91: recording kept" "$(col d91 recording_url)" "https://recordings.example.com/d91.wav"
  chk "Nova at day 31: its transcript stays in our database (its own 90 days)" "$(col n31 transcript)" "Caller asked about a haircut."
  chk "Apex at day 91: its transcript follows its own 90 days, not the recording's" "$(col x91 transcript)" "Removed under the retention policy."
  chk "nothing is sent (vapi_deletion_live off: the worker claims nothing)" "$(q "select public.zella_provider_deletions_claim(20)")" "[]"
  q "select public.zella_legal_hold_place('$SEC', '$A', 'Counsel asked')" > /dev/null || { echo "FAIL $r: placing the hold"; round_fails=$((round_fails + 1)); }
  chk "a hold placed now cancels the queued deletion (legal hold wins)" "$(q "select count(*) from public.provider_deletions where status = 'queued' and business_id = '$A'")" 0
}

# ---- before the file: the old timing (these must fail)
if ! zown_now; then
checks before; before_fails=$round_fails
[ "$before_fails" -gt 0 ] && ok "before the file the checks fail ($before_fails failed): Vapi waits for both periods and the CRM still offers old recordings" || bad "the checks pass before the file"

# ---- apply twice
out=$(apply "$MIG") && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
d1=$(defs); out=$(apply "$MIG") && ok "the file applies again" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"
[ "$(defs)" = "$d1" ] && ok "the second run changes nothing" || bad "the second run changed a definition"
fi
checks after; [ "$round_fails" = 0 ] || fails=$((fails + round_fails))

# ---- rollback twice: the old timing exactly
if ! zown_now; then
for i in 1 2; do out=$(rollback) || bad "rollback run $i: $out"; done
[ "$(defs)" = "$base_defs" ] && ok "the rollback runs twice and restores the daily job, zella_get_call_recording and calls_view exactly (and its grants)" || bad "rollback definitions differ"
checks "after rollback"; [ "$round_fails" = "$before_fails" ] && ok "after the rollback the old timing is back (the same $round_fails checks fail as before the file)" || bad "after rollback $round_fails failed, before the file $before_fails"

# ---- a changed definition is refused, not overwritten
q "create or replace function public.zella_get_call_recording(p_call_id uuid) returns jsonb language sql security definer set search_path = public as \$f\$ select '{}'::jsonb \$f\$" > /dev/null
out=$(apply "$MIG") && bad "a changed zella_get_call_recording was overwritten" || { echo "$out" | grep -q VERSION_MISMATCH && ok "a changed function is refused (VERSION_MISMATCH)" || bad "changed: $out"; }
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
