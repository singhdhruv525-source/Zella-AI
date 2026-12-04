#!/usr/bin/env bash
# Adding a number safely (sql/zella_admin_numbers.sql; owner controls review P1 and W3, run a business audit risk #1).
#   zella_admin_business_limits   numbers and seats: used, the plan's limit (or none), enforced or not (businesses.view)
#   zella_admin_number_assign     the manual assign, in the database: a number of another business moves only with a
#                                 transfer reason, under the plan limit, audited in the same transaction (telephony.manage)
#   zella_number_move_guard       a trigger: no write moves a number to another business without that function
#   zella_number_capacity_lock    a trigger: capacity changes queue per receiving business, so two at once can't pass the limit
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No provider is called. Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_numbers}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_numbers.sql"; RB="$REPO/sql/rollback/zella_admin_numbers_rollback.sql"
U=c8000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
state() { echo "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_admin_business_limits','zella_admin_number_assign','zella_number_move_guard','zella_number_capacity_lock')")/$(q "select count(*) from pg_trigger where tgname in ('zella_number_move_guard','zella_number_capacity_lock')")"; }

# people: 1 a Zella Voice owner, 2 support with businesses.view only, 3 business A's owner (a member, not an admin),
# 4 operations with telephony.manage and businesses.view, 5 business B's owner (a member)
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@numbers.test'), ('${U}2','support@numbers.test'),
   ('${U}3','member@numbers.test'), ('${U}4','ops@numbers.test'), ('${U}5','b-member@numbers.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}4','platform_operations')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('platform_operations','businesses.view'), ('platform_operations','telephony.manage')" > /dev/null
BA=$(q "insert into public.businesses (name) values ('Alpha Numbers') returning id" | head -1)
BB=$(q "insert into public.businesses (name) values ('Beta Numbers') returning id" | head -1)
BN=$(q "insert into public.businesses (name) values ('No Plan Numbers') returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active'), ('$BB','${U}5','owner','active')" > /dev/null
# plans: A allows 2 numbers and 3 seats, B allows 1 number; both with an active subscription. The third business has neither.
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
            values ('$1', 1, 'base', 'monthly', 9900, 100, 100, 100, $2, $3, 1, array['en'], 'k-$1', 'h-$1')" > /dev/null
  q "insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end)
     values ('$1', 'active', 'monthly', 'manual', now() - interval '3 days', now() + interval '27 days')" > /dev/null; }
plan $BA 3 2; plan $BB 3 1
q "insert into public.business_phone_numbers (business_id, e164) values ('$BA', '+15550101001'), ('$BB', '+15550102001')" > /dev/null
NB=$(q "select id from public.business_phone_numbers where e164 = '+15550102001'")

[ "$(state)" = 0/0 ] && ok "before: no limits read and no database rule for the manual assign (the gap)" || bad "before: $(state)"
# the gap itself: the server key can move B's number to A with a plain update, nothing stops or records it
q "begin; update public.business_phone_numbers set business_id = '$BA' where id = '$NB'; rollback" > /dev/null 2>&1 && ok "before: a plain update moves a live number to another business" || bad "before: the move was already refused"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 4/2 ] && ok "applies (four functions, two triggers)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 4/2 ] && ok "applies again (idempotent)" || bad "second apply"

# ---- limits
lim() { as "${2:-1}" "select public.zella_admin_business_limits('$1') #>> '{$3}'" "${4:-aal2}"; }
[ "$(lim $BA 1 numbers,used)" = 1 ] && [ "$(lim $BA 1 numbers,limit)" = 2 ] && [ "$(lim $BA 1 numbers,enforced)" = true ] && ok "A: 1 of 2 numbers, from the plan, enforced" || bad "A numbers: $(as 1 "select public.zella_admin_business_limits('$BA')")"
[ "$(lim $BA 1 seats,used)" = 1 ] && [ "$(lim $BA 1 seats,limit)" = 3 ] && ok "A: 1 of 3 seats" || bad "A seats"
[ "$(lim $BA 1 numbers,status)" = within ] && [ "$(lim $BB 1 numbers,status)" = at_limit ] && ok "status: within, at_limit" || bad "status"
[ "$(lim $BN 1 numbers,limit)" = "" ] && [ "$(lim $BN 1 numbers,status)" = no_limit ] && [ "$(lim $BN 1 numbers,enforced)" = false ] && [ "$(lim $BN 1 seats,status)" = no_limit ] \
  && ok "no plan: the limit is null and says so (never invented)" || bad "no plan: $(as 1 "select public.zella_admin_business_limits('$BN')")"
q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason) values ('purchase', '+15550101999', '$BA', gen_random_uuid(), '${U}1', 'Second line')" > /dev/null
[ "$(lim $BA 1 numbers,requested)" = 1 ] && [ "$(lim $BB 1 numbers,requested)" = 0 ] && ok "an open order is counted as requested, for its own business only" || bad "requested"
[ "$(lim $BA 2 numbers,used)" = 1 ] && ok "businesses.view reads the limits" || bad "view read"
[ "$(lim $BA 3 numbers,used)" = NOT_ALLOWED ] && ok "a member can't use the admin read" || bad "member read"
[ "$(lim $BA 1 numbers,used aal1)" = MFA_REQUIRED ] && ok "the read needs two step sign in" || bad "read aal1"
[ "$(lim c8000000-0000-0000-0000-0000000000ff 1 numbers,used)" = NOT_FOUND ] && ok "an unknown business is not found" || bad "unknown business"
[[ "$(anon "select public.zella_admin_business_limits('$BA')")" == *"permission denied"* ]] && ok "signed out callers can't read it" || bad "anon read"

# ---- assign
# assign <user> <business> <e164> <number id or null> <transfer reason or null> [aal] [expected current business or null]
assign() { local id="null" tr="null" ex="null"; [ "$4" != null ] && id="'$4'"; [ "$5" != null ] && tr="'$5'"; [ "${7:-null}" != null ] && ex="'$7'"
  as "$1" "select public.zella_admin_number_assign('$2', '$3', null, 'Front desk', $id, 'Set up for the owner', $tr, $ex)::text" "${6:-aal2}"; }
audits() { q "select count(*) from public.audit_logs where action like 'telephony.number_%' and action in ('telephony.number_assigned','telephony.number_transferred')"; }
[ "$(assign 2 $BA +15550101002 null null)" = NOT_ALLOWED ] && ok "businesses.view can't assign" || bad "view assigned"
[ "$(assign 3 $BA +15550101002 null null)" = NOT_ALLOWED ] && ok "a member can't assign" || bad "member assigned"
[ "$(assign 1 $BA +15550101002 null null aal1)" = MFA_REQUIRED ] && ok "assigning needs two step sign in" || bad "assign aal1"
[ "$(assign 1 $BA 12345 null null)" = INVALID_NUMBER ] && ok "a number without its country code is refused" || bad "bad number"
[ "$(assign 1 c8000000-0000-0000-0000-0000000000ff +15550101002 null null)" = NOT_FOUND ] && ok "an unknown business is refused" || bad "unknown"
[ "$(audits)" = 0 ] && ok "nothing refused was recorded" || bad "audits after refusals"

R=$(assign 4 $BA "+1 (555) 010-1002" null null)
[ "$(echo "$R" | jq -r .e164)" = +15550101002 ] && [ "$(echo "$R" | jq -r .transferred)" = false ] && ok "telephony.manage adds a new number to A (normalized)" || bad "add: $R"
NA2=$(echo "$R" | jq -r .id)
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$NA2' and business_id = '$BA' and user_id = '${U}4' and old_data is null and new_data ->> 'reason' = 'Set up for the owner'")" = 1 ] \
  && ok "the add is audited in the same transaction, by the admin" || bad "add audit"
[ "$(assign 1 $BA +15550101003 null null)" = PHONE_NUMBER_LIMIT_REACHED ] && ok "A's third number is refused by its plan (2)" || bad "limit"
[ "$(assign 1 $BA +15550101002 null null)" = ALREADY_ASSIGNED ] && ok "a number A already has is refused as already assigned" || bad "already"

# the risk: B's live number, asked for A
[ "$(assign 1 $BB +15550101001 null null)" = TRANSFER_REASON_REQUIRED ] && ok "A's live number entered for B is refused without a transfer reason" || bad "silent move by number"
[ "$(assign 1 $BB +15550101001 null 'short')" = TRANSFER_REASON_REQUIRED ] && ok "a transfer reason needs 10 characters" || bad "short reason"
[ "$(assign 1 $BA +15550102001 "$NB" null)" = TRANSFER_REASON_REQUIRED ] && ok "editing B's number into A by its id is refused without a transfer reason" || bad "silent move by id"
[ "$(q "select business_id from public.business_phone_numbers where id = '$NB'")" = "$BB" ] && ok "B keeps its number" || bad "B lost it"
# PR #169 review (owner decision 4 Dec 2026): a transfer names the business the operator saw as the current owner;
# none is EXPECTED_OWNER_REQUIRED, another one is STALE, and nothing moves
[ "$(assign 1 $BA +15550102001 "$NB" 'B sold this line to A, both owners agreed')" = EXPECTED_OWNER_REQUIRED ] && ok "a transfer without the owner the page showed is refused" || bad "no expected owner"
[ "$(assign 1 $BA +15550102001 "$NB" 'B sold this line to A, both owners agreed' aal2 "$BN")" = STALE ] \
  && [ "$(q "select business_id from public.business_phone_numbers where id = '$NB'")" = "$BB" ] && ok "a transfer naming another owner than the real one is STALE, and B keeps it" || bad "stale owner"
[ "$(assign 1 $BA +15550102001 "$NB" 'B sold this line to A, both owners agreed' aal2 "$BB")" = PHONE_NUMBER_LIMIT_REACHED ] && ok "a transfer still respects the receiving plan's limit" || bad "transfer over limit"
q "update public.business_phone_numbers set status = 'paused' where id = '$NA2'" > /dev/null   # room on A's plan
T=$(assign 1 $BA +15550102001 "$NB" 'B sold this line to A, both owners agreed' aal2 "$BB")
[ "$(echo "$T" | jq -r .transferred)" = true ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NB'")" = "$BA" ] && ok "with a transfer reason, a Zella Voice owner moves it" || bad "transfer: $T"
# PR #169 review (NN-1, TEN-8): the full record (both businesses and the reasons) is one platform-only row; each
# business's own row holds only its own side, with no other business's id and no reason
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_transferred' and entity_id = '$NB' and user_id = '${U}1' and business_id is null
       and old_data ->> 'business_id' = '$BB' and new_data ->> 'business_id' = '$BA' and new_data ->> 'transfer_reason' = 'B sold this line to A, both owners agreed'
       and new_data ->> 'reason' = 'Set up for the owner'")" = 1 ] \
  && ok "the full transfer (both businesses and the reasons) is one platform-only audit row" || bad "platform transfer audit"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_transferred' and entity_id = '$NB' and business_id = '$BA' and new_data ->> 'moved' = 'in'")" = 1 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_transferred' and entity_id = '$NB' and business_id = '$BB' and new_data ->> 'moved' = 'out'")" = 1 ] \
  && ok "each business gets its own row: the number moved in, or moved out" || bad "tenant transfer rows"
leak() { q "select count(*) from public.audit_logs where action = 'telephony.number_transferred' and entity_id = '$NB' and business_id = '$1'
             and (coalesce(old_data::text, '') || new_data::text) ~ '($2|sold this line|Set up for the owner|reason)'"; }
[ "$(leak "$BA" "$BB")$(leak "$BB" "$BA")" = 00 ] && ok "no business's row holds the other business's id or any reason" || bad "tenant rows leak"
# cross-tenant (TEN-7): what each business's members can read through row security
seen() { as "$1" "select count(*) || '|' || count(*) filter (where (coalesce(old_data::text, '') || new_data::text) ~ '($2|sold this line|Set up for the owner)') from public.audit_logs where action = 'telephony.number_transferred'"; }
[ "$(seen 3 "$BB")" = "1|0" ] && ok "A's member sees one transfer row, without B's id or the reasons" || bad "A member sees: $(seen 3 "$BB")"
[ "$(seen 5 "$BA")" = "1|0" ] && ok "B's member sees one transfer row, without A's id or the reasons" || bad "B member sees: $(seen 5 "$BA")"

# the trigger: nothing else moves a number
[[ "$(q "update public.business_phone_numbers set business_id = '$BB' where id = '$NB'" 2>&1)" == *TRANSFER_REASON_REQUIRED* ]] && ok "a plain update by the server can't move a number any more" || bad "plain move"
[[ "$(q "begin; select set_config('zella.number_transfer', '$NA2', true); update public.business_phone_numbers set business_id = '$BB' where id = '$NB'; commit" 2>&1)" == *TRANSFER_REASON_REQUIRED* ]] \
  && ok "a transfer marker for another number doesn't open this one" || bad "marker reuse"
q "update public.business_phone_numbers set label = 'Renamed' where id = '$NB'" > /dev/null 2>&1 && ok "updates that don't move a number work as before" || bad "label update"
# edit in place
E=$(as 1 "select public.zella_admin_number_assign('$BA', '+15550102001', 'vapi-test-1', 'Back office', '$NB', null, null)::text")
[ "$(echo "$E" | jq -r .after.label)" = "Back office" ] && [ "$(echo "$E" | jq -r .before.label)" = Renamed ] && ok "an edit on the same business needs no transfer reason and keeps before and after" || bad "edit: $E"
[ "$(as 1 "select public.zella_admin_number_assign('$BB', '+15550109999', 'vapi-test-1', null, null, null, null)")" = NUMBER_IN_USE ] && ok "a provider number id used by another number is refused" || bad "vapi dup"
# a release order still blocks
q "insert into public.number_orders (kind, e164, idempotency_key, requested_by, request_reason) values ('release', '+15550104444', gen_random_uuid(), '${U}1', 'Not needed')" > /dev/null
[ "$(assign 1 $BB +15550104444 null null)" = NUMBER_RELEASE_OPEN ] && ok "a number with an open release order is refused" || bad "release open"

# two changes at once can't take a business past its plan: capacity changes queue per receiving business
BC=$(q "insert into public.businesses (name) values ('Gamma One Line') returning id" | head -1); plan $BC 3 1
BE=$(q "insert into public.businesses (name) values ('Echo Seller') returning id" | head -1)
BF=$(q "insert into public.businesses (name) values ('Foxtrot Seller') returning id" | head -1)
q "insert into public.business_phone_numbers (business_id, e164) values ('$BE', '+15550105001'), ('$BF', '+15550106001')" > /dev/null
NE=$(q "select id from public.business_phone_numbers where e164 = '+15550105001'"); NF=$(q "select id from public.business_phone_numbers where e164 = '+15550106001'")
# explicit sync (PR #169 review): the first change marks itself ready and holds its transaction until it sees the
# second one waiting on a lock, then commits and says whether it saw that (notice blocked=t)
TMPN=$(mktemp -d)
HOLD="reset role; set application_name = 's1ready'; do \$\$ declare t timestamptz := clock_timestamp(); begin
  perform pg_stat_clear_snapshot();
  while not exists (select 1 from pg_stat_activity where application_name = 's2' and wait_event_type = 'Lock') and clock_timestamp() < t + interval '20 seconds' loop
    perform pg_sleep(0.05); perform pg_stat_clear_snapshot(); end loop;
  raise notice 'blocked=%', exists (select 1 from pg_stat_activity where application_name = 's2' and wait_event_type = 'Lock'); end \$\$;"
ready() { for _ in $(seq 1 200); do [ "$(q "select count(*) from pg_stat_activity where application_name = 's1ready'")" = 1 ] && return 0; sleep 0.1; done; return 1; }
"${P[@]}" -c "begin; insert into public.business_phone_numbers (business_id, e164) values ('$BC', '+15550103001'); $HOLD commit" > "$TMPN/one" 2>&1 &
ready || bad "the first add never got ready"
R2=$("${P[@]}" -c "set application_name = 's2'; insert into public.business_phone_numbers (business_id, e164) values ('$BC', '+15550103002')" 2>&1); wait
[[ "$R2" == *PHONE_NUMBER_LIMIT_REACHED* ]] && grep -q "blocked=t" "$TMPN/one" && [ "$(q "select count(*) from public.business_phone_numbers where business_id = '$BC' and status = 'active'")" = 1 ] \
  && ok "two numbers added to a one-number plan at once: the second waits for the first (seen blocked), then is refused" || bad "concurrent adds: $R2, $(cat "$TMPN/one"), $(q "select count(*) from public.business_phone_numbers where business_id = '$BC'") numbers"
q "delete from public.business_phone_numbers where business_id = '$BC'" > /dev/null
"${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}1', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
  select public.zella_admin_number_assign('$BC', '+15550105001', null, null, '$NE', null, 'Echo sold this line to Gamma, both agreed', '$BE'); $HOLD commit" > "$TMPN/two" 2>&1 &
ready || bad "the first transfer never got ready"
R2=$(as 1 "set application_name = 's2'; select public.zella_admin_number_assign('$BC', '+15550106001', null, null, '$NF', null, 'Foxtrot sold this line to Gamma, both agreed', '$BF')"); wait
[ "$R2" = PHONE_NUMBER_LIMIT_REACHED ] && grep -q "blocked=t" "$TMPN/two" && [ "$(q "select count(*) from public.business_phone_numbers where business_id = '$BC' and status = 'active'")" = 1 ] \
  && [ "$(q "select business_id from public.business_phone_numbers where id = '$NF'")" = "$BF" ] \
  && ok "two transfers into a one-number plan at once: the second waits (seen blocked) and is refused; Foxtrot keeps its number" || bad "concurrent transfers: $R2, $(cat "$TMPN/two")"
rm -rf "$TMPN"

# rollback
AUDN=$(q "select count(*) from public.audit_logs where action like 'telephony.number_%'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = 0/0 ] && ok "rollback drops the functions and the triggers" || bad "rollback: $(state) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.business_phone_numbers")" = 5 ] && [ "$(q "select count(*) from public.audit_logs where action like 'telephony.number_%'")" = "$AUDN" ] && [ "$AUDN" -ge 5 ] && ok "rollback keeps every number and every audit row ($AUDN)" || bad "rollback lost rows"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = 0/0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 4/2 ] && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_admin_business_limits(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = 4/2 ] && ok "a changed function stops the rollback, nothing dropped" || bad "rollback drift"

echo "$fails failed"; [ "$fails" = 0 ]
