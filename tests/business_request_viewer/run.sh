#!/usr/bin/env bash
# A viewer can't send a request to Zella Voice (sql/zella_business_request_viewer.sql, 22 Dec 2026), on an ISOLATED copy
# of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy order), never
# production (QA-1). Made up people and businesses only (SEC-4). BEFORE=1 runs the same checks with a file that changes
# nothing.
# Checks: today a viewer who calls the function directly is accepted for the four help kinds; after, refused, and nobody
# else's answer changes (each role, invited and suspended members, another business's owner, a viewer elsewhere who is an
# owner here, a platform admin, anonymous, nobody signed in); what is stored is the same; one reference is one request (a
# repeat, two and six at once, another person, another business, no reference); a business stopped for a failed
# payment can still ask (D-132); apply, twice, rollback exact, twice, apply again; the earlier file's rollback is refused
# while this one is applied; drift refused both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zvreq_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zvreq_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
NOOP=""
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; [ -z "$NOOP" ] || rm -f "$NOOP"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_business_request_viewer > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
F="$REPO/sql/zella_business_request_viewer.sql"; RB="$REPO/sql/rollback/zella_business_request_viewer_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then NOOP=$(mktemp); printf 'begin;\ncommit;\n' > "$NOOP"; F=$NOOP; fi
A=5b300000-0000-4000-8000-0000000000a1; B=5b300000-0000-4000-8000-0000000000b1; U=5b300000-0000-4000-8000-0000000001
# applied (sql/MANIFEST): the state just before it already has every file it was applied after, and pending files come later
grep -qxF zella_business_request_viewer <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST")" \
|| for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_business_request_viewer$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
FN="public.zella_business_request(uuid,text,text,text,jsonb)"
# 01 owner of A, 02 admin, 03 manager, 04 staff, 05 viewer, 06 invited, 07 suspended owner, 09 owner of B, 11 a platform
# admin, 19 signed in without a business
q "set session_replication_role = replica;
 insert into auth.users (id, email) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@request.test' from generate_series(1, 20) n;
 insert into public.profiles (id) select id from auth.users where email like '%@request.test' on conflict do nothing;
 insert into public.businesses (id, name) values ('$A', 'Maple Test Salon'), ('$B', 'Birch Test Salon');
 insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'),
   ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$A','${U}06','admin','invited'),
   ('$A','${U}07','owner','suspended'), ('$B','${U}09','owner','active'), ('$B','${U}01','viewer','active');
 insert into public.platform_admins (user_id, role, is_active) values ('${U}11','super_admin',true)" > /dev/null || { echo "FAIL fixtures"; exit 1; }

# one call as one person, kept (commit) or undone (rollback): 'sent', or the refusal's code
call() { local role=$1 claims=$2 sql=$3 end=${4:-rollback} r
  r=$("${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$claims', true)" -c "set local role $role" -c "$sql" -c "$end" 2>&1)
  if grep -q 'ERROR:' <<< "$r"; then grep -m1 'ERROR:' <<< "$r" | sed -E 's/^.*ERROR: +//; s/^new row for relation "support_tickets" violates check constraint "([a-z_]+)".*/\1/; s/^(permission denied)[^"]*/\1/'
  else grep -qE '^[0-9a-f]{8}-' <<< "$(tail -1 <<< "$r")" && echo sent || echo "answered: $(tail -1 <<< "$r")"; fi; }
jwt() { echo "{\"sub\":\"$U$1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}"; }
req() { echo "select public.zella_business_request('$1', '$2', 'Test $2', 'Words', '${3:-{\}}'::jsonb)"; }
KINDS="support issue feature feedback plan_change cancellation"
# every person and kind (nothing is kept)
who() { local n k; for n in 01 02 03 04 05 06 07 09 11 19; do for k in $KINDS nonsense; do echo "$n $k: $(call authenticated "$(jwt $n)" "$(req $A $k)")"; done; done
  echo "anon: $(call anon '{"role":"anon"}' "$(req $A support)")"; echo "no id: $(call authenticated '{"role":"authenticated","aal":"aal2"}' "$(req $A support)")"
  echo "short subject: $(call authenticated "$(jwt 01)" "select public.zella_business_request('$A', 'support', 'x', '')")"; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || coalesce(obj_description(p.oid), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'c ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 't ' || (select count(*) from public.support_tickets)
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
LISTED="'calls', 'texts_email', 'calendar', 'billing', 'setup', 'account', 'other'"

W0=$(who); BEFORE_SNAP=$(q "$SNAP"); OTHERS="select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text)) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and proname <> 'zella_business_request'"; O0=$(q "$OTHERS")
n=0; for k in support issue feature feedback; do grep -qx "05 $k: sent" <<< "$W0" && n=$((n + 1)); done
[ $n = 4 ] && ok "the gap: today a viewer who calls the function is accepted for all four help kinds" || bad "the gap is not there: $(grep '^05' <<< "$W0")"
[ "$(call authenticated "$(jwt 05)" "insert into public.support_tickets (business_id, subject) values ('$A', 'Direct') returning id")" = 'permission denied' ] && ok "the function is the only way in: nobody signed in may insert a ticket themselves" || bad "direct insert"

[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read not refused"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
[ "$(q "$OTHERS")" = "$O0" ] && ok "no other function changed" || bad "another function changed"
[ "$(q "select proacl::text from pg_proc where oid = '$FN'::regprocedure")" = "{postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres}" ] && ok "same signature and grants" || bad "grants"

# who may send: exactly today's answers, with the check's refusal turned into a sent request
W1=$(who)
WANT=$(sed -E 's/^05 (support|issue|feature|feedback|nonsense): .*/05 \1: NOT_ALLOWED/' <<< "$W0")
[ "$W1" = "$WANT" ] && ok "only the viewer's answers change: refused ($(wc -l <<< "$W0") person and kind pairs)" || bad "who: $(diff <(echo "$WANT") <(echo "$W1") | head -4)"
miss=""
exp() { grep -qx "$1: $2" <<< "$W1" || miss+=" [$1: $(sed -n "s/^$1: //p" <<< "$W1"), expected $2]"; }
for k in support issue feature feedback; do for n in 01 02 03 04; do exp "$n $k" sent; done; exp "05 $k" NOT_ALLOWED; done
for k in plan_change cancellation; do exp "01 $k" sent; for n in 02 03 04 05; do exp "$n $k" OWNER_ONLY; done; done
for n in 01 02 03 04; do exp "$n nonsense" BAD_INPUT; done; exp "05 nonsense" NOT_ALLOWED
for n in 06 07 09 11 19; do for k in $KINDS nonsense; do exp "$n $k" NOT_ALLOWED; done; done
exp anon "permission denied"; exp "no id" NOT_ALLOWED; exp "short subject" SUBJECT_REQUIRED
[ -z "$miss" ] && ok "each role: help from any member but a viewer, plan change and cancellation from the owner only; invited, suspended, another business, a platform admin, anonymous refused" || bad "who:$miss"

# what is stored, for every kind and priority
want_row() { # kind, details, category, priority, alert kind or none
  local r; q "delete from public.platform_alerts where business_id = '$A'; delete from public.support_tickets where business_id = '$A'; delete from public.audit_logs where business_id = '$A'" > /dev/null
  r=$(call authenticated "$(jwt 01)" "$(req $A "$1" "$2")" commit)
  r+="|$(q "select category || '|' || priority || '|' || status || '|' || (metadata ->> 'kind') || '|' || (metadata ->> 'source') || '|' || coalesce(metadata -> 'details' ->> 'urgent', 'none') || '|' || subject || '|' || (created_by = '${U}01') from public.support_tickets where business_id = '$A'")"
  r+="|$(q "select action from public.audit_logs where business_id = '$A' and entity_type = 'support_ticket'")"
  r+="|$(q "select coalesce(string_agg(kind, ','), 'none') from public.platform_alerts where business_id = '$A' and kind like 'support_%'")"
  [ "$r" = "sent|$3|$4|open|$1|business_settings|none|Test $1|true|business.request_$1|$5" ] && ok "$1 ${2:-}: $3, $4 priority, alert $5, kind kept" || bad "$1 ${2:-}: $r"; }
want_row support '{"urgent": false}' other normal none
want_row issue '{"urgent": false}' other normal none
want_row issue '{"urgent": true}' other urgent support_urgent_ticket
want_row feature '{"urgent": true}' other normal none
want_row feedback '{}' other normal none
want_row plan_change '{}' billing normal support_plan_change_request
want_row cancellation '{}' billing high support_cancellation_request
[ "$(q "select count(*) from public.support_tickets where category is not null and category not in ($LISTED)")" = 0 ] && ok "every stored category is on the list" || bad "an unlisted category is stored"

# one reference, one request: the same person for the same business gets the request they already made
R1=5b300000-1111-4000-8000-00000000000a; R2=5b300000-1111-4000-8000-00000000000b
q "delete from public.platform_alerts where business_id in ('$A','$B'); delete from public.support_tickets where business_id in ('$A','$B'); delete from public.audit_logs where business_id in ('$A','$B'); update public.business_members set role = 'admin' where business_id = '$B' and user_id = '${U}01'" > /dev/null
rid() { "${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt $1)', true)" -c "set local role authenticated" -c "$2" -c commit 2>&1 | tail -1; }   # the id it answers
made() { q "select (select count(*) from public.support_tickets where business_id in ('$A','$B')) || ' ' || (select count(*) from public.audit_logs where business_id in ('$A','$B') and entity_type = 'support_ticket') || ' ' || (select count(*) from public.platform_alerts where business_id in ('$A','$B'))"; }
urgent() { echo "{\"urgent\": true, \"ref\": \"$1\"}"; }
I1=$(rid 01 "$(req $A issue "$(urgent $R1)")"); I2=$(rid 01 "$(req $A issue "$(urgent $R1)")")
[[ "$I1" =~ ^[0-9a-f-]{36}$ ]] && [ "$I1" = "$I2" ] && [ "$(made)" = "1 1 1" ] && ok "a repeat answers the first request: one ticket, one audit entry, one alert" || bad "repeat: $I1 $I2, made $(made)"
[ "$(q "select metadata -> 'details' ->> 'ref' from public.support_tickets where id = '$I1'")" = "$R1" ] && ok "the reference is stored with it" || bad "reference not stored"
I3=$(rid 03 "$(req $A issue "$(urgent $R1)")"); I4=$(rid 01 "$(req $B issue "$(urgent $R1)")"); I5=$(rid 01 "$(req $A issue "$(urgent $R2)")")
[ "$(printf '%s\n' "$I1" "$I3" "$I4" "$I5" | grep -E '^[0-9a-f-]{36}$' | sort -u | wc -l)" = 4 ] && [ "$(made)" = "4 4 4" ] && ok "the same reference from another person or for another business, or another reference, is a request of its own" || bad "others: $I3 $I4 $I5, made $(made)"
[ "$(q "select business_id || ' ' || created_by from public.support_tickets where id = '$I4'")" = "$B ${U}01" ] && [ "$(q "select created_by from public.support_tickets where id = '$I3'")" = "${U}03" ] && ok "each belongs to its own business and person" || bad "ownership"
[ "$(call authenticated "$(jwt 09)" "$(req $A issue "$(urgent $R1)")")|$(call authenticated "$(jwt 05)" "$(req $A issue "$(urgent $R1)")")" = "NOT_ALLOWED|NOT_ALLOWED" ] && ok "someone who may not send learns nothing from a reference" || bad "a refused person got an answer"
for d in '{}' '{"ref": "abc"}' '{"ref": null}' '{"ref": {"x": 1}}'; do a=$(rid 01 "$(req $A support "$d")"); b=$(rid 01 "$(req $A support "$d")"); [[ "$a" =~ ^[0-9a-f-]{36}$ && "$b" =~ ^[0-9a-f-]{36}$ && "$a" != "$b" ]] || bad "without a reference $d: $a $b"; done
[ "$(made)" = "12 12 4" ] && ok "requests without a uuid reference are each stored, as before" || bad "no reference: made $(made)"
# two at once: the first is held open after its insert, the second must wait for it and answer the same request
R3=5b300000-1111-4000-8000-00000000000c; T=$(mktemp -d)
"${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt 01)', true)" -c "set local role authenticated" -c "$(req $A support "$(urgent $R3)")" -c "select pg_sleep(3)" -c commit > "$T/1" 2>&1 &
W1P=$!; for _ in $(seq 100); do [ "$(q "select count(*) from pg_locks where locktype = 'advisory' and granted and database = (select oid from pg_database where datname = current_database())")" != 0 ] && break; sleep 0.05; done
rid 01 "$(req $A support "$(urgent $R3)")" > "$T/2" & W2P=$!
waited=no; for _ in $(seq 50); do [ "$(q "select count(*) from pg_locks where locktype = 'advisory' and not granted and database = (select oid from pg_database where datname = current_database())")" = 1 ] && { waited=yes; break; }; sleep 0.05; done
wait $W1P $W2P; X1=$(grep -oE '^[0-9a-f]{8}-[0-9a-f-]{27}$' "$T/1" | head -1); X2=$(cat "$T/2")
[ $waited = yes ] && [ -n "$X1" ] && [ "$X1" = "$X2" ] && [ "$(q "select count(*) from public.support_tickets where metadata -> 'details' ->> 'ref' = '$R3'")" = 1 ] && ok "two at once: the second waits and answers the first one's request" || bad "two at once: waited $waited, $X1 $X2"
R4=5b300000-1111-4000-8000-00000000000d; for i in 1 2 3 4 5 6; do rid 01 "$(req $A support "$(urgent $R4)")" > "$T/r$i" & done; wait
[ "$(cat "$T"/r? | sort -u | wc -l)" = 1 ] && [ "$(q "select count(*) from public.support_tickets where metadata -> 'details' ->> 'ref' = '$R4'")" = 1 ] && ok "six at once: one request, the same answer" || bad "six at once: $(cat "$T"/r? | sort -u | head -3)"
rm -rf "$T"
q "delete from public.platform_alerts where business_id in ('$A','$B'); delete from public.support_tickets where business_id in ('$A','$B'); delete from public.audit_logs where business_id in ('$A','$B'); update public.business_members set role = 'viewer' where business_id = '$B' and user_id = '${U}01'" > /dev/null

# D-132: a business stopped for a failed payment can still ask for help
q "update public.platform_settings set value = 'true'::jsonb where key = 'payment_stop_live'; insert into public.platform_settings (key, value) select 'payment_stop_live', 'true'::jsonb where not exists (select 1 from public.platform_settings where key = 'payment_stop_live')" > /dev/null
q "set session_replication_role = replica; insert into public.subscriptions (business_id, status, provider, past_due_since) values ('$A', 'past_due', 'stripe', now() - interval '2 days')" > /dev/null 2>&1 || bad "paused fixture: $(q "set session_replication_role = replica; insert into public.subscriptions (business_id, status, provider, past_due_since) values ('$A', 'past_due', 'stripe', now())" 2>&1 | grep -m1 ERROR)"
[ "$(q "select public.zella_payment_stop('$A') ->> 'stopped'")" = true ] && ok "the test business is stopped for a failed payment" || bad "not stopped: $(q "select public.zella_payment_stop('$A')" 2>&1 | tail -1)"
[ "$(call authenticated "$(jwt 01)" "insert into public.customers (business_id, first_name) values ('$A', 'Fake') returning id")" = PAYMENT_REQUIRED ] && ok "its other writes are refused (PAYMENT_REQUIRED)" || bad "paused write: $(call authenticated "$(jwt 01)" "insert into public.customers (business_id, first_name) values ('$A', 'Fake') returning id")"
n=0; for k in $KINDS; do [ "$(call authenticated "$(jwt 01)" "$(req $A $k)")" = sent ] && n=$((n + 1)); done; [ $n = 6 ] && ok "it can still send all six kinds (D-132)" || bad "paused: $n of 6"
q "set session_replication_role = replica; delete from public.subscriptions where business_id = '$A'; delete from public.platform_alerts where business_id = '$A'; delete from public.support_tickets where business_id = '$A'; delete from public.audit_logs where business_id = '$A'; update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null

r=$("${P[@]}" -f "$REPO/sql/rollback/zella_business_request_category_rollback.sql" 2>&1 | code); [ "$r" = ROLLBACK_DRIFT ] && ok "the earlier file's rollback is refused while this one is applied: ROLLBACK_DRIFT" || bad "earlier rollback: got '$r'"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, grants, checks, archive)" || bad "rollback not exact"
[ "$(who)" = "$W0" ] && ok "everyone's answers are as before the file" || bad "answers after the rollback"
I1=$(rid 01 "$(req $A support "$(urgent $R1)")"); I2=$(rid 01 "$(req $A support "$(urgent $R1)")"); [ -n "$I1" ] && [ "$I1" != "$I2" ] && ok "after the rollback a repeat is stored again, as before the file" || bad "repeat after the rollback: $I1 $I2"
q "delete from public.support_tickets where business_id = '$A'; delete from public.audit_logs where business_id = '$A'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"

DEF=$(q "select pg_get_functiondef('$FN'::regprocedure)")
drift() { local r; q "$2" > /dev/null || bad "drift set up: $1"; r=$("${P[@]}" -f "$4" 2>&1 | code); [ "$r" = "$5" ] && ok "$1: $5" || bad "$1: got '$r'"; q "$3" > /dev/null || bad "drift undo: $1"; }
OTHER="create or replace function public.zella_business_request(p_business_id uuid, p_kind text, p_subject text, p_description text, p_details jsonb default '{}'::jsonb) returns uuid language plpgsql security definer set search_path to 'public' as \$x\$ begin return null; end \$x\$"
CK="alter table public.support_tickets drop constraint support_tickets_category_check; alter table public.support_tickets add constraint support_tickets_category_check"
CM="comment on constraint support_tickets_category_check on public.support_tickets is 'zella_support_ticket_categories.sql: the fixed category list (owner, 20 Dec 2026)'"
drift "apply over another version" "$OTHER" "$DEF" "$F" VERSION_MISMATCH
drift "apply when anonymous may run it" "grant execute on function $FN to anon" "revoke execute on function $FN from anon" "$F" VERSION_MISMATCH
drift "apply without the fixed list" "$CK check (category in ('calls'))" "$CK check (category is null or category in ($LISTED)); $CM" "$F" VERSION_MISMATCH
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "a refused apply changes nothing" || bad "a refused apply changed something"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "re-apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
NEWDEF=$(q "select pg_get_functiondef('$FN'::regprocedure)")
drift "roll back another version" "$OTHER" "$NEWDEF" "$RB" ROLLBACK_DRIFT
drift "roll back without the archive" "create table zarch as select * from public.zella_function_archive where migration = 'zella_business_request_viewer'; delete from public.zella_function_archive where migration = 'zella_business_request_viewer'" \
  "insert into public.zella_function_archive select * from zarch; drop table zarch" "$RB" ROLLBACK_ARCHIVE
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "rolls back exactly after all that" || bad "last rollback"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
