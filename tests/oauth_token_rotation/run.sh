#!/usr/bin/env bash
# A new refresh token replaces the kept one only while that is still the one sent (sql/zella_oauth_token_rotation.sql;
# AUT-10, SEC-14), on an ISOLATED copy of production's database (tests/lib/build_live.sh). Never production; made up
# tokens only. It builds its own database (DB, default zoauth_<pid>) and drops it at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zoauth_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_oauth_token_rotation.sql"; R="$REPO/sql/rollback/zella_oauth_token_rotation_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_oauth_token_rotation || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
one() { q "$1" | tr '\n' ' ' | sed 's/ $//'; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(table_name || column_name || data_type, '|' order by table_name, ordinal_position) from information_schema.columns where table_schema = 'public')
  || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where schemaname = 'public'))"; }
before=$(fp)
is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
A=f8600000-0000-4000-8000-00000000000a; B=f8600000-0000-4000-8000-00000000000b; OWN=f8600000-0000-4000-8000-0000000000e2
C=f8600000-0000-4000-8000-0000000000c1; AP=f8600000-0000-4000-8000-0000000000a1; M=f8600000-0000-4000-8000-0000000000d1
is "test data: Outlook calendar and mailbox connected" "$(q "insert into auth.users (id, email, email_confirmed_at) values ('$OWN', 'owner@example.test', now());
  insert into public.businesses (id, name) values ('$A', 'A Test Salon'), ('$B', 'B Test Salon');
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active');
  insert into public.customers (id, business_id, first_name, email) values ('$C', '$A', 'Test', 'ana@example.test');
  insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time, timezone) values ('$AP', '$A', '$C', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '49 hours', 'America/New_York')"; q "select public.zella_calendar_connect_provider('$A', 'outlook', '$OWN', 'salon@outlook.test', 'token-cal-1')" > /dev/null
  q "select vault.create_secret('token-mail-1', 'zella_mail_outlook_$A'); insert into public.business_email_senders (business_id, route, mailbox_provider, mailbox_status, mailbox_account, mailbox_secret_name, mailbox_connected_at) values ('$A', 'mailbox', 'outlook', 'connected', 'salon@outlook.test', 'zella_mail_outlook_$A', now()) on conflict (business_id) do update set route = 'mailbox', mailbox_status = 'connected', mailbox_secret_name = excluded.mailbox_secret_name, mailbox_provider = 'outlook', mailbox_account = excluded.mailbox_account" > /dev/null
  q "insert into public.email_messages (id, business_id, customer_id, direction, status, from_email, to_email, subject, metadata) values ('$M', '$A', '$C', 'outbound', 'queued', 'salon@outlook.test', 'ana@example.test', 's', '{\"transport\": \"outlook\"}')")" ""
CN=$(q "select id from public.calendar_connections where business_id = '$A'"); QI=$(q "select id from public.calendar_sync_queue where business_id = '$A' limit 1")
cal() { q "select decrypted_secret from vault.decrypted_secrets where name = 'zella_cal_outlook_$A'"; }
mail() { q "select decrypted_secret from vault.decrypted_secrets where name = 'zella_mail_outlook_$A'"; }
rot() { q "select public.zella_oauth_token_rotated('$1', '$2', '$3', '$4')"; }
is "a calendar read brings a new token: kept" "$(rot calendar "$CN" token-cal-1 token-cal-2) $(cal)" "saved token-cal-2"
is "a second run that sent the old one can't undo it" "$(rot calendar_queue "$QI" token-cal-1 token-cal-2b) $(cal)" "superseded token-cal-2"
is "a booking copied with the kept one: kept" "$(rot calendar_queue "$QI" token-cal-2 token-cal-3) $(cal)" "saved token-cal-3"
is "the same answer reported twice changes nothing" "$(rot calendar_queue "$QI" token-cal-2 token-cal-3) $(cal)" "already_saved token-cal-3"
is "the mailbox has its own" "$(rot mail "$M" token-mail-1 token-mail-2) $(mail) $(cal)" "saved token-mail-2 token-cal-3"
is "two runs at once: exactly one wins" "$( (rot mail "$M" token-mail-2 token-mail-3a & rot mail "$M" token-mail-2 token-mail-3b & wait) | sort | tr '\n' ' ')" "saved superseded "
is "an empty, short or broken token is never kept" "$(rot calendar "$CN" token-cal-3 '') $(rot calendar "$CN" token-cal-3 'short') $(rot calendar "$CN" token-cal-3 'has a space in it') $(cal)" "bad_token bad_token bad_token token-cal-3"
q "select public.zella_calendar_connect_provider('$A', 'outlook', '$OWN', 'salon@outlook.test', 'token-cal-new')" > /dev/null
is "connected again meanwhile: the new sign in stays" "$(rot calendar "$CN" token-cal-3 token-cal-4) $(cal)" "superseded token-cal-new"
ref() { q "select public.zella_oauth_sign_in_refused('calendar_queue', '$QI', '$1')"; }
nn() { q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'calendar_disconnected'"; }
is "a refusal of the old sign in changes nothing" "$(ref token-cal-3) $(q "select status from public.calendar_connections where id = '$CN'") $(nn)" "superseded active 0"
is "a refusal of the kept one: needs reconnecting, one notice" "$(ref token-cal-new) $(q "select status from public.calendar_connections where id = '$CN'") $(nn)" "needs_reconnecting error 1"
is "said again: no second notice" "$(ref token-cal-new) $(nn)" "no_connection 1"
is "nothing is kept for a connection that needs reconnecting" "$(rot calendar "$CN" token-cal-new token-cal-9) $(cal)" "no_connection token-cal-new"
is "an unknown item" "$(rot mail 00000000-0000-4000-8000-000000000000 a token-xxxxx)" no_connection
is "no token in any alert, notice or audit row" "$(q "select (select count(*) from public.platform_alerts t where t::text ~ 'token-(cal|mail)-') + (select count(*) from public.staff_notifications t where t::text ~ 'token-(cal|mail)-') + (select count(*) from public.audit_logs t where t::text ~ 'token-(cal|mail)-') + (select count(*) from public.calendar_connections t where t::text ~ 'token-(cal|mail)-')")" 0
is "nor in an error" "$(q "select public.zella_oauth_token_rotated('x', null, 'token-cal-secret', 'token-cal-secret2')" | grep -c 'ERROR.*token-cal')" 0
is "server only" "$(q "select bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.proname like 'zella\\_oauth\\_%'")" f
def=$(q "select pg_get_functiondef('public.zella_oauth_sign_in_refused(text,uuid,text)'::regprocedure)")
q "create or replace function public.zella_oauth_sign_in_refused(p_kind text, p_id uuid, p_sent text) returns text language sql security definer set search_path = '' as 'select null::text'" > /dev/null
has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH; has "so does the rollback" "$(rb)" ROLLBACK_DRIFT
q "$def" > /dev/null; is "and nothing changed" "$(fp)" "$after"
rb > /dev/null; is "rollback is exact" "$(fp)" "$before"; rb > /dev/null; is "twice too" "$(fp)" "$before"
is "it applies again" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
echo "oauth_token_rotation: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
