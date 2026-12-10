#!/usr/bin/env bash
# sql/zella_dispatch_destination.sql (tenant isolation audit F-05) on an ISOLATED copy of production's structure
# (tests/lib/build_live.sh), never production. Checks: the cases fail before the file and pass after it; it runs twice;
# existing rows are counted and never changed; another version stops the file and the rollback; the rollback (twice)
# removes exactly what the file made; it applies again; and it works in either order with the texting sender chain
# (sql/zella_texting_sender.sql, sql/zella_texting_range_guard.sql) and sql/zella_business_email_send.sql, whose own
# version guards it does not touch. Databases are dropped by exact name. Fake values only.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique by default: build_live.sh drops and rebuilds its target, so two runs sharing one name erased each other's
# fixtures (CodeAnt on #745); a name passed in ZT5_DB is the caller's to keep to one run
DB=${ZT5_DB:-zt5_dispatch_$$_$RANDOM}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_dispatch_destination.sql"; RB="$REPO/sql/rollback/zella_dispatch_destination_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
state() { "${P[@]}" -d "$DB" -c "select coalesce(string_agg(x, ' ' order by x), 'none') from (
  select md5(pg_get_functiondef(p.oid)) x from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('zella_sms_destination', 'zella_dispatch_destination_ok', 'zella_dispatch_destination_guard')
  union all select tgrelid::regclass || ':' || tgname from pg_trigger where tgname = 'zella_dispatch_destination') s"; }
drop() { "${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null; }

"$REPO/tests/lib/build_live.sh" "$DB" --until zella_dispatch_destination > /dev/null || { echo "FAIL build"; drop; exit 1; }   # a partial build is dropped too
before=$(state)
# an outgoing row that would not pass, written before the file: counted, never changed
"${P[@]}" -d "$DB" -c "insert into public.businesses (id, name) values ('7f000000-0000-4000-8000-00000000000a', 'Old A');
  insert into public.sms_messages (id, business_id, direction, status, to_number, message_body) values
  ('7f000000-0000-4000-8000-0000000000aa', '7f000000-0000-4000-8000-00000000000a', 'outbound', 'sent', '+15555550177', 'old');
  insert into public.customers (id, business_id, first_name, phone, email) values
  ('7f000000-0000-4000-8000-0000000000ca', '7f000000-0000-4000-8000-00000000000a', 'Old', '(555) 555-0178', 'old@example.com');
  insert into public.sms_messages (business_id, customer_id, direction, status, to_number, message_body) values
  ('7f000000-0000-4000-8000-00000000000a', '7f000000-0000-4000-8000-0000000000ca', 'outbound', 'sent', '+15555550178', 'old, right');
  insert into public.email_messages (business_id, customer_id, direction, status, to_email, subject, body_text) values
  ('7f000000-0000-4000-8000-00000000000a', '7f000000-0000-4000-8000-0000000000ca', 'outbound', 'sent', ' OLD@example.com', 's', 'old, right'),
  ('7f000000-0000-4000-8000-00000000000a', '7f000000-0000-4000-8000-0000000000ca', 'outbound', 'sent', 'other@example.com', 's', 'old, wrong');
  insert into public.customers (id, business_id, first_name, email) values
  ('7f000000-0000-4000-8000-0000000000cb', '7f000000-0000-4000-8000-00000000000a', 'Two', 'two@example.com,x@example.test');
  insert into public.email_messages (business_id, customer_id, direction, status, to_email, subject, body_text) values
  ('7f000000-0000-4000-8000-00000000000a', '7f000000-0000-4000-8000-0000000000cb', 'outbound', 'sent', 'two@example.com,x@example.test', 's', 'old, two')" > /dev/null
# the read only pre-apply check in docs/admin/DEPLOY_ORDER.md finds the same rows the file will count (texts|emails)
check=$(awk '/<!-- dispatch-destination-check -->/{f=1; next} f && /^ *```sql/{g=1; next} g && /^ *```/{exit} g' <(cat "$REPO/docs/admin/DEPLOY_ORDER.md" "$REPO"/docs/admin/deploy-steps/*.md))
[ -n "$check" ] && [ "$("${P[@]}" -d "$DB" -c "$check")" = "1|2" ] && ok "the DEPLOY_ORDER pre-apply check counts the existing rows (1 text, 2 emails)" \
  || bad "DEPLOY_ORDER pre-apply check: $("${P[@]}" -d "$DB" -c "$check" 2>&1 | tr '\n' ' ')"
# the history counts run before the triggers are created, so they never hold the trigger locks during the scan
cl=$(grep -n "existing outgoing rows that would not pass today" "$M" | head -1 | cut -d: -f1); tl=$(grep -n "^create trigger zella_dispatch_destination" "$M" | head -1 | cut -d: -f1)
[ -n "$cl" ] && [ -n "$tl" ] && [ "$cl" -lt "$tl" ] && ok "the history counts run before the triggers are created" || bad "the counts run after the trigger DDL (count line $cl, trigger line $tl)"
apply "$HERE/cases.sql" > /dev/null && bad "the cases pass before the file (they must fail first)" || ok "the cases fail before the file (F-05 is open)"
# an old row already queued (sendable) with a destination that would not pass: the file refuses (QUEUED_MISMATCH with
# the count) and changes nothing; the DEPLOY_ORDER listing shows it to the owner; it is never rewritten (DB-5)
"${P[@]}" -d "$DB" -c "insert into public.sms_messages (id, business_id, direction, status, to_number, message_body) values
  ('7f000000-0000-4000-8000-0000000000ab', '7f000000-0000-4000-8000-00000000000a', 'outbound', 'queued', '+15555550179', 'old, queued')" > /dev/null
out=$(apply "$M"); [[ "$out" == *"QUEUED_MISMATCH: 1"* ]] && [ "$(state)" = "$before" ] && ok "an old mismatched queued row stops the file (QUEUED_MISMATCH: 1) and nothing changes" || bad "queued mismatch: $out"
listing=$(awk '/<!-- dispatch-destination-queued -->/{f=1; next} f && /^ *```sql/{g=1; next} g && /^ *```/{exit} g' <(cat "$REPO/docs/admin/DEPLOY_ORDER.md" "$REPO"/docs/admin/deploy-steps/*.md))
[ -n "$listing" ] && [ "$("${P[@]}" -d "$DB" -c "$listing" | cut -d'|' -f1-2)" = "sms|7f000000-0000-4000-8000-0000000000ab" ] \
  && ok "the DEPLOY_ORDER listing shows that queued row" || bad "queued listing: $("${P[@]}" -d "$DB" -c "$listing" 2>&1 | tr '\n' ' ')"
"${P[@]}" -d "$DB" -c "delete from public.sms_messages where id = '7f000000-0000-4000-8000-0000000000ab'" > /dev/null
# an open write on a message table: the file waits at most 10 s for its write lock, then stops (LOCK_BUSY), nothing changed
( "${P[@]}" -d "$DB" -c "begin; lock table public.sms_messages in row exclusive mode; select pg_sleep(14); commit;" > /dev/null 2>&1 ) &
holder=$!; sleep 1; t0=$(date +%s); out=$(apply "$M"); t1=$(date +%s); wait "$holder"
[[ "$out" == *LOCK_BUSY* ]] && [ "$(state)" = "$before" ] && [ $((t1 - t0)) -le 13 ] && ok "an open write stops the file within 10 s (LOCK_BUSY) and nothing changes" || bad "write lock ($((t1 - t0)) s): $out"
# an open read: the trigger step needs a lock no reader may hold; at most 10 s more, then LOCK_BUSY, nothing changed
( "${P[@]}" -d "$DB" -c "begin; select count(*) from public.email_messages; select pg_sleep(14); commit;" > /dev/null 2>&1 ) &
holder=$!; sleep 1; t0=$(date +%s); out=$(apply "$M"); t1=$(date +%s); wait "$holder"
[[ "$out" == *LOCK_BUSY* ]] && [ "$(state)" = "$before" ] && [ $((t1 - t0)) -le 13 ] && ok "an open read stops the trigger step within 10 s (LOCK_BUSY) and nothing changes" || bad "read lock ($((t1 - t0)) s): $out"
out=$(apply "$M") && ok "applies" || bad "apply: $out"
echo "$out" | grep -q "would not pass today (not changed): 1 texts, 2 emails" && ok "existing rows counted (1 text, 2 emails), the same as the DEPLOY_ORDER check" || bad "count: $out"
[ "$("${P[@]}" -d "$DB" -c "select to_number || status from public.sms_messages where id = '7f000000-0000-4000-8000-0000000000aa'")" = "+15555550177sent" ] \
  && ok "the existing row is unchanged" || bad "existing row changed"
"${P[@]}" -d "$DB" -c "update public.sms_messages set status = 'delivered' where id = '7f000000-0000-4000-8000-0000000000aa'" > /dev/null \
  && ok "a receipt on an existing mismatched row still works" || bad "status update on an existing row"
# an old row is never made sendable again unless its destination passes: queued is the one sendable status
out=$("${P[@]}" -d "$DB" -c "update public.sms_messages set status = 'queued' where id = '7f000000-0000-4000-8000-0000000000aa'" 2>&1)
[[ "$out" == *DESTINATION_MISMATCH* ]] && [ "$("${P[@]}" -d "$DB" -c "select status from public.sms_messages where id = '7f000000-0000-4000-8000-0000000000aa'")" = delivered ] \
  && ok "an old mismatched row set to queued is refused and left unchanged" || bad "requeue of an old mismatched row: $out"
out=$("${P[@]}" -d "$DB" -c "update public.email_messages set status = 'queued' where body_text = 'old, wrong'" 2>&1)
[[ "$out" == *DESTINATION_MISMATCH* ]] && ok "an old mismatched email set to queued is refused" || bad "requeue of an old mismatched email: $out"
"${P[@]}" -d "$DB" -c "update public.sms_messages set status = 'queued' where message_body = 'old, right'" > /dev/null \
  && [ "$("${P[@]}" -d "$DB" -c "select status from public.sms_messages where message_body = 'old, right'")" = queued ] \
  && ok "an old valid row set to queued is allowed" || bad "requeue of an old valid row"
"${P[@]}" -d "$DB" -c "update public.sms_messages set status = 'sent' where message_body = 'old, right'" > /dev/null
after=$(state)
apply "$M" > /dev/null && [ "$(state)" = "$after" ] && ok "safe to run twice" || bad "second run"
out=$(apply "$HERE/cases.sql") && ok "cases: $(echo "$out" | grep -o '[0-9]* cases')" || bad "cases: $(echo "$out" | grep -m1 -E 'ERROR|Assert')"
# another version stops the file and the rollback, and changes nothing
"${P[@]}" -d "$DB" -c "create or replace function public.zella_sms_destination(p_phone text) returns text language sql immutable set search_path = public as \$\$ select p_phone \$\$" > /dev/null
drift=$(state)
out=$(apply "$M"); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(state)" = "$drift" ] && ok "another version stops the file" || bad "version guard: $out"
out=$(rb); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "$drift" ] && ok "another version stops the rollback" || bad "rollback guard: $out"
"${P[@]}" -d "$DB" -c "drop function public.zella_sms_destination(text) cascade" > /dev/null 2>&1
apply "$M" > /dev/null && [ "$(state)" = "$after" ] && ok "applies again over the removed function" || bad "repair: $(state)"
# an open read: the rollback's trigger drop waits at most 10 s, then stops (LOCK_BUSY) and nothing changes
( "${P[@]}" -d "$DB" -c "begin; select count(*) from public.sms_messages; select pg_sleep(14); commit;" > /dev/null 2>&1 ) &
holder=$!; sleep 1; t0=$(date +%s); out=$(rb); t1=$(date +%s); wait "$holder"
[[ "$out" == *LOCK_BUSY* ]] && [ "$(state)" = "$after" ] && [ $((t1 - t0)) -le 13 ] && ok "an open read stops the rollback within 10 s (LOCK_BUSY) and nothing changes" || bad "rollback read lock ($((t1 - t0)) s): $out"
rb > /dev/null && [ "$(state)" = "$before" ] && ok "rollback removes exactly what the file made" || bad "rollback: $(state)"
rb > /dev/null && [ "$(state)" = "$before" ] && ok "rollback is safe to run twice" || bad "second rollback"
apply "$HERE/cases.sql" > /dev/null && bad "cases pass after the rollback" || ok "after the rollback F-05 is open again"
apply "$M" > /dev/null && [ "$(state)" = "$after" ] && apply "$HERE/cases.sql" > /dev/null && ok "applies again after the rollback" || bad "reapply"
drop

# the texting sender chain, in both orders (docs/admin/DEPLOY_ORDER.md, messaging safety order). The chain's files
# refuse on today's production (stale base, D-258: #678, #725 and #727 are applied), so, like the email part below, this
# part runs on the state they were written for: production just before #678 (--until zella_message_caller_match)
CHAIN=(zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches zella_contact_window zella_texting_registration zella_texting_sender zella_texting_range_guard)
chain() { for m in "${CHAIN[@]}"; do apply "$REPO/sql/$m.sql" > /dev/null || { echo "chain: $m failed"; return 1; }; done; }
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null || { echo "FAIL build"; drop; exit 1; }   # a partial build is dropped too
chain && apply "$M" > /dev/null && out=$(apply "$HERE/chain_cases.sql") && ok "after the texting sender chain: $(echo "$out" | grep -o 'PASS .*')" || bad "on the texting chain: $out"
drop
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_message_caller_match > /dev/null || { echo "FAIL build"; drop; exit 1; }   # a partial build is dropped too
apply "$M" > /dev/null && chain && out=$(apply "$HERE/chain_cases.sql") && ok "before the texting sender chain: $(echo "$out" | grep -o 'PASS .*')" || bad "under the texting chain: $out"
drop
# the business's own email address (sql/zella_business_email.sql, then sql/zella_business_email_send.sql), both orders.
# That file's guard accepts only the 18 Nov 2026 zella_prepare_email, which the production copy no longer has, so this
# part runs on the schema baseline with that version (tests/business_email/prod_prepare_email.sql), as its own test does.
EMAIL=(zella_business_email zella_business_email_send)
email() { for m in "${EMAIL[@]}"; do apply "$REPO/sql/$m.sql" > /dev/null || { echo "email: $m failed"; return 1; }; done; }
base() { "$REPO/sql/baseline/restore.sh" "$DB" > /dev/null 2>&1 && apply "$REPO/tests/business_email/prod_prepare_email.sql" > /dev/null || { echo "FAIL baseline"; exit 1; }; }
base; email && apply "$M" > /dev/null && out=$(apply "$HERE/chain_cases.sql") && ok "after the business email send files: $(echo "$out" | grep -o 'PASS .*')" || bad "on the email files: $out"
drop
base; apply "$M" > /dev/null && email && out=$(apply "$HERE/chain_cases.sql") && ok "before the business email send files: $(echo "$out" | grep -o 'PASS .*')" || bad "under the email files: $out"
drop
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
