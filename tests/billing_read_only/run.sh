#!/usr/bin/env bash
# The read only stage for nonpayment (owner decision A3, 1 Dec 2026; BIL-6), sql/zella_billing_read_only.sql:
# warnings (past due), then read only, then suspension. Read only is worked out from billing data alone
# (zella_billing_read_only_at): a business's members can sign in and read, their writes to the main CRM tables are
# refused with READ_ONLY_NONPAYMENT, the AI receptionist and other server paths keep writing (REL-3, BIL-5), and
# opt-outs are always recorded (NN-8). Checks: timing per policy and from the setting, every guarded table, insert,
# update and delete, three roles, cross-business, opt-outs, server writes, paying ends it, rollback, drift.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_readonly}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_billing_read_only.sql"; RB="$REPO/sql/rollback/zella_billing_read_only_rollback.sql"
U=ce000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
TABLES="customers appointments crm_records crm_tasks callbacks quotes blocked_times knowledge_items"
state() { echo "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_billing_read_only_at','zella_billing_read_only','zella_read_only_guard')")/$(q "select count(*) from pg_trigger where tgname = 'zella_read_only_guard'")"; }
# a business app function (security definer) writing on behalf of a signed in member: the table owner with the member's session
sd() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true); $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }

# people: 1 A's owner, 2 A's staff, 3 A's viewer, 4 B's owner, 5 D's owner, 6 M's owner
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','a-owner@ro.test'), ('${U}2','a-staff@ro.test'),
   ('${U}3','a-viewer@ro.test'), ('${U}4','b-owner@ro.test'), ('${U}5','d-owner@ro.test'), ('${U}6','m-owner@ro.test')) v(id, email)" > /dev/null
biz() { q "insert into public.businesses (name) values ('$1') returning id" | head -1; }
BA=$(biz 'Alpha Unpaid'); BB=$(biz 'Beta Paid'); BD=$(biz 'Delta Just Late'); BM=$(biz 'Manual Late')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}1','owner','active'), ('$BA','${U}2','staff','active'),
   ('$BA','${U}3','viewer','active'), ('$BB','${U}4','owner','active'), ('$BD','${U}5','owner','active'), ('$BM','${U}6','owner','active')" > /dev/null
sub() { q "insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end, past_due_since)
           values ('$1', '$2', 'monthly', '$3', now() - interval '35 days', now() - interval '5 days', ${4:-null})" > /dev/null; }
sub $BA past_due stripe "now() - interval '4 days'"; sub $BB active stripe; sub $BD past_due stripe "now() - interval '1 day'"; sub $BM past_due manual "now() - interval '3 days'"
CA=$(q "insert into public.customers (business_id, first_name) values ('$BA', 'Pat') returning id" | head -1)
CB=$(q "insert into public.customers (business_id, first_name) values ('$BB', 'Sam') returning id" | head -1)
ins() { as "$1" "insert into public.customers (business_id, first_name) values ('$2', 'New') returning 'inserted'"; }

[ "$(state)" = 0/0 ] && ok "before: no read only stage exists" || bad "before: $(state)"
[ "$(ins 1 $BA)" = inserted ] && ok "before: a business 4 days past due keeps writing as if paid (the gap)" || bad "before write"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 3/8 ] && ok "applies (three functions, eight guarded tables)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 3/8 ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(q "select string_agg(c.relname, ' ' order by c.relname) from pg_trigger t join pg_class c on c.oid = t.tgrelid where t.tgname = 'zella_read_only_guard'")" = "$(echo $TABLES | tr ' ' '\n' | sort | paste -sd' ')" ] && ok "guarded: $TABLES" || bad "tables: $(q "select string_agg(tgrelid::regclass::text, ' ') from pg_trigger where tgname = 'zella_read_only_guard'")"

# timing
ro() { q "select public.zella_billing_read_only('$1')"; }
[ "$(ro $BA)/$(ro $BB)/$(ro $BD)/$(ro $BM)" = "t/f/f/f" ] && ok "A (Stripe, 4 days) is read only; B paid, D 1 day and M (manual, 3 days) are not yet" || bad "timing: $(ro $BA)/$(ro $BB)/$(ro $BD)/$(ro $BM)"
[ "$(q "select public.zella_billing_read_only_at('$BA') = (select past_due_since + interval '3 days' from public.subscriptions where business_id = '$BA')")" = t ] && ok "Stripe: read only from 3 days past due (default), before the 5 day pause" || bad "stripe day"
[ "$(q "select public.zella_billing_read_only_at('$BM') = (select past_due_since + interval '7 days' from public.subscriptions where business_id = '$BM')")" = t ] && ok "manual: read only from payment_grace_days (7), before suspension (14)" || bad "manual day"
[ "$(q "select public.zella_billing_read_only_at('$BB') is null")" = t ] && ok "a paid business has no read only date" || bad "paid date"

# A's members: reads work, writes refused, every guarded table, insert, update and delete
[ "$(as 1 "select count(*) from public.customers where business_id = '$BA'")" = 2 ] && ok "A's owner still reads A's customers" || bad "read"
[ "$(ins 1 $BA)" = READ_ONLY_NONPAYMENT ] && ok "A's owner can't add a customer" || bad "owner insert"
[ "$(ins 2 $BA)" = READ_ONLY_NONPAYMENT ] && ok "A's staff can't add a customer" || bad "staff insert"
[ "$(ins 3 $BA)" = READ_ONLY_NONPAYMENT ] && ok "A's viewer gets the same code" || bad "viewer insert"
[ "$(as 1 "update public.customers set first_name = 'Patricia' where id = '$CA' returning 'updated'")" = READ_ONLY_NONPAYMENT ] && ok "A's owner can't edit a customer" || bad "update"
AP=$(q "insert into public.appointments (business_id, title, start_time, end_time) values ('$BA', 'Kept', now() + interval '9 days', now() + interval '9 days 1 hour') returning id" | head -1)
[ "$(sd 1 "delete from public.appointments where id = '$AP' returning 'deleted'")" = READ_ONLY_NONPAYMENT ] && ok "a business app function can't delete A's appointment for its owner" || bad "delete appointment"
[ "$(sd 1 "delete from public.customers where id = '$CA' returning 'deleted'")" = READ_ONLY_NONPAYMENT ] && ok "a business app function can't delete a customer for A's owner" || bad "sd delete"
for w in "insert into public.appointments (business_id, title, start_time, end_time) values ('$BA', 'Visit', now() + interval '2 days', now() + interval '2 days 1 hour')" \
         "insert into public.crm_records (business_id, type_key, title, status) values ('$BA', 'job', 'Job', 'open')" \
         "insert into public.crm_tasks (business_id, title) values ('$BA', 'Call back')" \
         "insert into public.callbacks (business_id) values ('$BA')" \
         "insert into public.quotes (business_id, customer_id, title) values ('$BA', '$CA', 'Quote')" \
         "insert into public.blocked_times (business_id, start_time, end_time) values ('$BA', now() + interval '3 days', now() + interval '3 days 1 hour')" \
         "insert into public.knowledge_items (business_id, title, answer) values ('$BA', 'Parking', 'Free parking behind the shop')"; do
  t=$(echo "$w" | sed -E 's/insert into public\.([a-z_]+).*/\1/')
  # written through the business app's functions (members have no direct write on most of these tables)
  [ "$(sd 1 "$w returning 'written'")" = READ_ONLY_NONPAYMENT ] && ok "A's owner can't write $t" || bad "write $t: $(sd 1 "$w returning 'written'")"
done
# opt-outs are always recorded (NN-8)
[ "$(as 2 "update public.customers set do_not_sms = true, do_not_call = true where id = '$CA' returning 'opted out'")" = "opted out" ] && ok "staff still records an opt-out (STOP, don't call)" || bad "opt-out"
[ "$(as 1 "update public.customers set do_not_contact = true, email_suppressed_at = now(), email_suppressed_reason = 'asked' where id = '$CA' returning 'opted out'")" = "opted out" ] && ok "do-not-contact and email suppression are recorded too" || bad "dnc"
[ "$(as 1 "update public.customers set do_not_sms = false where id = '$CA' returning 'x'")" = READ_ONLY_NONPAYMENT ] && ok "undoing an opt-out is a write and is refused" || bad "undo opt-out"
[ "$(as 1 "update public.customers set do_not_email = true, first_name = 'X' where id = '$CA' returning 'x'")" = READ_ONLY_NONPAYMENT ] && ok "an opt-out mixed with another change is refused" || bad "mixed"
# the AI receptionist and other server paths keep working (no session: service role)
[ "$(srv "insert into public.customers (business_id, first_name) values ('$BA', 'Caller') returning 'inserted'")" = inserted ] && ok "the AI receptionist (server) still adds A's caller" || bad "server insert"
[ "$(srv "insert into public.callbacks (business_id) values ('$BA') returning 'inserted'")" = inserted ] && ok "the server still creates A's callback" || bad "server callback"
[ "$(sd 4 "insert into public.crm_tasks (business_id, title) values ('$BB', 'Call back') returning 'written'")" = written ] && ok "B's task is written through the same path (cross-business)" || bad "B task"
# cross-business
[ "$(ins 4 $BB)" = inserted ] && ok "B's owner keeps writing (A's state never reaches B)" || bad "B write"
[ "$(as 4 "update public.customers set first_name = 'Samuel' where id = '$CB' returning 'updated'")" = updated ] && ok "B's owner edits B's customer" || bad "B update"
[ "$(ins 5 $BD)" = inserted ] && ok "D (1 day past due: warnings only) keeps writing" || bad "D write"
[ "$(ins 6 $BM)" = inserted ] && ok "M (manual, 3 days) keeps writing" || bad "M write"
[ "$(ins 4 $BA)" != inserted ] && ok "B's owner can't write into A" || bad "B into A"
# a member of both A (unpaid) and B (paid) can't move A's customer out to B, nor B's into A (the old business is checked too)
q "insert into auth.users (id, email, invited_at) values ('${U}7', 'ab-owner@ro.test', now())" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}7','owner','active'), ('$BB','${U}7','owner','active')" > /dev/null
CM=$(q "insert into public.customers (business_id, first_name) values ('$BA', 'Mover') returning id" | head -1)
[ "$(as 7 "update public.customers set business_id = '$BB' where id = '$CM' returning 'moved'")" = READ_ONLY_NONPAYMENT ] && ok "moving A's customer to B is refused (A is read only)" || bad "move out of A: $(as 7 "update public.customers set business_id = '$BB' where id = '$CM' returning 'moved'")"
[ "$(as 7 "update public.customers set business_id = '$BA' where id = '$CB' returning 'moved'")" != moved ] && ok "moving B's customer into A is refused" || bad "move into A"
[ "$(q "select business_id from public.customers where id = '$CM'")" = "$BA" ] && ok "A's customer stays in A" || bad "customer moved"
# timing from the setting, capped at the pause
q "insert into public.platform_settings (key, value) values ('billing_rules', '{\"read_only_after_days\": 1}') on conflict (key) do update set value = excluded.value" > /dev/null
[ "$(ro $BD)" = t ] && [ "$(ins 5 $BD)" = READ_ONLY_NONPAYMENT ] && ok "billing_rules.read_only_after_days = 1 makes D read only" || bad "setting"
q "update public.platform_settings set value = '{\"read_only_after_days\": 30, \"pause_after_days\": 5}' where key = 'billing_rules'" > /dev/null
[ "$(q "select public.zella_billing_read_only_at('$BA') = (select past_due_since + interval '5 days' from public.subscriptions where business_id = '$BA')")" = t ] && ok "never later than the pause (read only comes before suspension)" || bad "cap"
q "delete from public.platform_settings where key = 'billing_rules'" > /dev/null
q "update public.subscriptions set past_due_since = now() - interval '8 days' where business_id = '$BM'" > /dev/null
[ "$(ins 6 $BM)" = READ_ONLY_NONPAYMENT ] && ok "M at 8 days is read only" || bad "M 8 days"
q "update public.subscriptions set status = 'paused_nonpayment' where business_id = '$BA'" > /dev/null
[ "$(ins 1 $BA)" = READ_ONLY_NONPAYMENT ] && ok "still read only once the receptionist is paused" || bad "paused"
# paying ends it, from billing data alone
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$BA'" > /dev/null
[ "$(ins 1 $BA)" = inserted ] && ok "once paid, A writes again with nothing switched by hand" || bad "paid write"
# a member of A asking about A itself, so only a missing execute right can refuse it (PR #169 review)
[[ "$(anon "select public.zella_billing_read_only('$BA')")" == *"permission denied"* ]] && [[ "$(as 1 "select public.zella_billing_read_only('$BA')")" == permission* ]] \
  && [ "$(q "select has_function_privilege('authenticated', 'public.zella_billing_read_only(uuid)', 'execute')")" = f ] \
  && ok "the rule isn't callable by signed in people (even A's own owner, about A) or signed out callers" || bad "grants: $(as 1 "select public.zella_billing_read_only('$BA')")"

# rollback
q "update public.subscriptions set status = 'past_due', past_due_since = now() - interval '4 days' where business_id = '$BA'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = 0/0 ] && [ "$(ins 1 $BA)" = inserted ] && ok "rollback removes the stage; writes work as before" || bad "rollback: $(state) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = 0/0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 3/8 ] && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_billing_read_only(p_business_id uuid) returns boolean language sql as \$\$ select false \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = 3/8 ] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
