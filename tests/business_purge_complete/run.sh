#!/usr/bin/env bash
# Deleting a business removes all of its data, or says why not (sql/zella_business_purge_complete.sql, 22 Dec 2026), on an
# ISOLATED copy of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy order),
# never production (QA-1). Made up data only (SEC-4). BEFORE=1 runs the same checks with a file that changes nothing.
# Two businesses get one row in EVERY table that can hold a business's data, written from the catalog (fill.sql), so a
# table added tomorrow is covered without anyone remembering it. Checks: after each of the three ways a business is
# deleted (the owner's request, the approved purge, a draft) nothing of it is left but what the rules keep, and the other
# business is untouched, row for row; saved sign ins, provider copies, files; every billing table, offers and numbers stop
# it with a word, never a database error; a legal hold stops all three, also one placed at the same moment; one business
# that can't be deleted doesn't stop the others. The guard: a new table that holds a business's data and is neither linked
# nor listed is found, and stops a purge; every other table is in platform_tables.txt; new buckets and new columns naming
# a saved secret are found. Apply, twice, rollback exact, twice, blocked while the switch is on; drift both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zbpurge_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbpurge_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
NOOP=""; ADMIN=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
trap '"${ADMIN[@]}" -c "drop database if exists \"$DB\" with (force)" -c "drop database if exists \"${DB}_f\" with (force)" > /dev/null 2>&1; [ -z "$NOOP" ] || rm -f "$NOOP"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_business_purge_complete > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB"); PF=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "${DB}_f")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }; f() { "${PF[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
F="$REPO/sql/zella_business_purge_complete.sql"; RB="$REPO/sql/rollback/zella_business_purge_complete_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then NOOP=$(mktemp); printf 'begin;\ncommit;\n' > "$NOOP"; F=$NOOP; fi
# applied (sql/MANIFEST): the state just before it has every file it was applied after, and needs production's three backup tables,
# which only a build of production now makes; while it is pending, the pending files before it are applied here
if grep -qxF zella_business_purge_complete <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST")"; then
  "${P[@]}" -f "$REPO/sql/live/production_backups.sql" > /dev/null 2>&1 || { echo "FAIL production's backup tables"; exit 1; }
else for x in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_business_purge_complete$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$x.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $x: $("${P[@]}" -f "$REPO/sql/$x.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
fi
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 't ' || c.relname || coalesce(c.relacl::text, '') from pg_class c where c.relnamespace = 'public'::regnamespace
 union all select 'g ' || pg_get_triggerdef(oid) || tgenabled::text from pg_trigger where not tgisinternal
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
S0=$(q "$SNAP")

A=5b500000-0000-4000-8000-0000000000a1; B=5b500000-0000-4000-8000-0000000000b1; X=5b500000-0000-4000-8000-0000000000c1; ADM=5b500000-0000-4000-8000-000000000001; ADM2=5b500000-0000-4000-8000-000000000002
# a copy with the fill, two businesses past their period, and the purge on (its own copy only)
filled() { "${ADMIN[@]}" -c "drop database if exists \"${DB}_f\" with (force)" -c "create database \"${DB}_f\" template \"$DB\"" > /dev/null 2>&1 || { echo "FAIL filled copy"; exit 1; }
"${PF[@]}" -f "$HERE/fill.sql" > /dev/null || { echo "FAIL fill.sql"; exit 1; }
f "set session_replication_role = replica;
 insert into auth.users (id, email, invited_at) values ('$ADM', 'owner@purge.test', now()), ('$ADM2', 'second@purge.test', now());
 insert into public.profiles (id) values ('$ADM'), ('$ADM2') on conflict do nothing;
 insert into public.platform_admins (user_id, role, is_active) values ('$ADM', 'zella_owner', true), ('$ADM2', 'super_admin', true);
 insert into public.businesses (id, name, is_active, cancelled_at, retention_until) values ('$A', 'Maple Test Salon', false, now() - interval '90 days', now() - interval '50 days'),
   ('$B', 'Birch Test Salon', false, now() - interval '90 days', now() - interval '50 days');
 update public.platform_settings set value = 'true'::jsonb where key = 'retention_purge_enabled';
 update public.data_retention_policies set legal_status = 'approved' where data_class = 'cancelled_business'" > /dev/null
}

# --- the fault, on the state before the file
filled
STOPS="'payments','customer_charge_payments','usage_charges','billing_periods','billing_events','billing_checkouts','billing_checkout_addons','billing_disputes','billing_email_intents','billing_extra_lines','billing_invoices','billing_outbox','billing_payment_consents','billing_plan_changes','billing_quarantine','billing_refunds','billing_stripe_links','ledger_operation_keys','money_ledger','plan_change_verifications','renewal_checkouts','renewal_change_invoices','offer_redemptions','business_phone_numbers'"
f "insert into zpf.over values ('business_deletion_requests', 'status', '$A', 'confirmed'), ('business_deletion_requests', 'purge_after', '$A', (now() - interval '1 day')::text), ('business_deletion_requests', 'confirmed_by', '$A', '$ADM'), ('business_deletion_requests', 'requested_by', '$A', '$ADM')" > /dev/null
f "select zpf.fill('$A', array[$STOPS,'signup_provision_jobs','signup_staff_notes','location_close_moves','location_extra_periods','location_go_live_checks','location_test_calls','location_number_choices','legal_holds'])" > /dev/null
r=$(f "begin; select public.zella_business_deletion_purge_due(); select 'LEFT ' || string_agg(tbl, ' ' order by tbl) from zpf.after('$A') where now_is <> 'gone'; rollback" | sed -n 's/^LEFT //p')
[[ " $r " == *" lead_submissions "* && " $r " == *" email_events "* && " $r " == *" business_export_rows "* ]] && ok "the fault: today a deleted business leaves its leads and more: $r" || bad "the fault is not there: $r"
f "select zpf.fill_one('location_go_live_checks', '$A')" > /dev/null
r=$(f "select public.zella_business_deletion_purge_due()" | grep -m1 ERROR); [[ "$r" == *"violates foreign key"* ]] && ok "the fault: today one row of a location's go-live steps fails the whole daily job with a database error" || bad "the location fault is not there: $r"

# --- the file
[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read not refused"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
r=$(q "select string_agg(p.proname, ',') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^zella_(business_purge|business_deletion_purge|delete_draft)' and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))")
[ -z "$r" ] && ok "nobody signed in can call any of it" || bad "callable by members: $r"
[ "$(q "select count(*) from pg_proc p where p.proname in ('zella_business_purge_rows', 'zella_business_purge_files') and not has_function_privilege('service_role', p.oid, 'execute')")" = 2 ] && ok "the removal itself is only for the three functions that delete a business" || bad "the removal can be called on its own"

# --- the filled copy
filled
BLOCKS=$STOPS
f "insert into zpf.over values ('calendar_connections', 'vault_secret_name', '$A', 'cal_a'), ('calendar_connections', 'vault_secret_name', '$B', 'cal_b'),
   ('meta_connections', 'token_secret', '$A', 'shared'), ('meta_connections', 'token_secret', '$B', 'shared'), ('business_email_senders', 'mailbox_secret_name', '$A', 'mail_a'),
   ('business_email_senders', 'mailbox_secret_name', '$B', 'mail_b'), ('calls', 'external_call_id', '$A', 'vapi_a'), ('outbound_call_attempts', 'provider_call_id', '$A', 'vapi_a2'), ('outbound_call_attempts', 'provider_call_id', '$B', 'vapi_b2'), ('calls', 'external_call_id', '$B', 'vapi_b'),
   ('business_deletion_requests', 'status', '$A', 'confirmed'), ('business_deletion_requests', 'status', '$B', 'requested'), ('business_deletion_requests', 'business_name', '$A', 'Maple Test Salon'),
   ('business_deletion_requests', 'purge_after', '$A', (now() - interval '1 day')::text), ('business_deletion_requests', 'requested_by', '$A', '$ADM'), ('business_deletion_requests', 'confirmed_by', '$A', '$ADM'),
   ('business_export_jobs', 'status', null, 'ready'), ('retention_purge_runs', 'status', null, 'done'), ('retention_purge_runs', 'data_class', null, 'cancelled_business'), ('business_members', 'role', null, 'staff'), ('business_members', 'status', null, 'active');
  insert into vault.secrets (name, secret) select n, 'test' from unnest(array['cal_a', 'mail_a', 'cal_b', 'mail_b', 'shared']) n;
  set session_replication_role = replica;
  insert into storage.objects (bucket_id, name) values ('business-documents', '$A/id.pdf'), ('record-files', '$A/r.pdf'), ('brand-assets', '$A/logo.png'), ('brand-assets', '$B/logo.png')" > /dev/null
NA=$(f "select zpf.fill('$A', array[$BLOCKS])" | tail -1); NB=$(f "select zpf.fill('$B', '{}')" | tail -1); NT=$(f "select count(*) from zpf.tables")
[[ "$NA" =~ ^[0-9]+$ && "$NB" = "$NT" ]] && ok "one row in every table that can hold a business's data: $NB for the other business, $NA for this one (without what stops a purge)" || bad "fill: A $NA, B $NB of $NT"

# one try, always undone: what it answered, then what is left. sql runs as the server
KEPT=$(f "select string_agg(tbl, ' ' order by tbl) from public.zella_business_purge_rules() where rule in ('keep', 'owner') and to_regclass('public.' || tbl) is not null" | tail -1)
try() { "${PF[@]}" -c "set client_min_messages = warning" -c begin -c "set local role service_role" -c "$1" -c "reset role" \
  -c "select 'LEFT ' || coalesce(string_agg(tbl, ' ' order by tbl), '') from zpf.after('$A') where now_is <> 'gone'" \
  -c "select 'OTHER ' || count(*) || ' ' || coalesce(string_agg(tbl, ' '), '') from zpf.after('$B') where now_is <> 'same'" \
  -c "select 'BIZ ' || count(*) filter (where id = '$A') || ' ' || count(*) filter (where id = '$B') from public.businesses" \
  -c "select 'VAULT ' || coalesce(string_agg(name, ' ' order by name), '') from vault.secrets where name in ('cal_a', 'mail_a', 'cal_b', 'mail_b', 'shared')" \
  -c "select 'PROVIDER ' || coalesce(string_agg(external_id || ':' || status, ' ' order by external_id), '') from public.provider_deletions where external_id like 'vapi_%'" \
  -c "select 'EXPORT ' || status || ' ' || (business_id is null) from public.business_export_jobs where id = zpf.val('public.business_export_jobs'::regclass, 'id', '$A')::uuid" \
  -c "select 'REQUEST ' || status || ' ' || coalesce(last_error, '') from public.business_deletion_requests where business_id = '$A'" \
  -c "select 'FILES ' || coalesce(array_to_string(file_paths, ' '), '') || ' ' || status from public.retention_purge_runs where business_id = '$A' and status <> 'done'" -c "${2:-select 1}" -c rollback 2>&1; }
ATT=""; [ "$(f "select to_regclass('public.outbound_call_attempts') is not null" | tail -1)" = t ] && ATT=" vapi_a2:queued"   # and a call only its attempt knows, once that file is applied
line() { sed -n "s/^$1 //p" <<< "$2" | head -1 | sed 's/ *$//'; }
gone_ok() { # name, output: nothing left but what the rules keep, the other business as it was
  local left; left=$(line LEFT "$2"); [ "$(line BIZ "$2")" = "0 1" ] || { bad "$1: not deleted: $(grep -m1 ERROR <<< "$2")"; return; }
  local extra; extra=$(comm -23 <(tr ' ' '\n' <<< "$left" | sort) <(tr ' ' '\n' <<< "$KEPT business_deletion_requests" | sort -u) | tr '\n' ' ' | sed 's/ *$//')
  [ -z "$extra" ] && ok "$1: nothing of the business is left but what the rules keep ($(wc -w <<< "$left") of $NA rows)" || bad "$1: left behind: $extra"
  [ "$(line OTHER "$2")" = 0 ] && ok "$1: the other business's $NB rows are untouched" || bad "$1: other business changed: $(line OTHER "$2")"
  [ "$(line VAULT "$2")" = "cal_b mail_b shared" ] && ok "$1: its saved sign ins are gone from the vault; the other's, and one both name, stay" || bad "$1: vault $(line VAULT "$2")"
  [ "$(line PROVIDER "$2")" = "vapi_a:queued$ATT" ] && ok "$1: its calls are queued for deletion at the voice provider" || bad "$1: provider $(line PROVIDER "$2")"
  [ "$(line EXPORT "$2")" = "expired true" ] && ok "$1: its open export has ended and is kept without the business, so its files can go (D-229)" || bad "$1: export $(line EXPORT "$2")"; }
stopped() { [ "$(line BIZ "$2")" = "1 1" ] && [ "$(line OTHER "$2")" = 0 ] && [ "$(line VAULT "$2")" = "cal_a cal_b mail_a mail_b shared" ] && [ "$(wc -w <<< "$(line LEFT "$2")")" = "$NA" ]; }

# 1. the owner's request, in the daily job
DUE="select public.zella_business_deletion_purge_due()"
r=$(try "$DUE"); gone_ok "the owner's request" "$r"
[ "$(line REQUEST "$r")" = purged ] && ok "the request is recorded as purged" || bad "request: $(line REQUEST "$r")"
[ "$(line FILES "$r" | tr ' ' '\n' | sort | paste -sd' ' -)" = "$(printf '%s\n' "brand-assets/$A/logo.png business-documents/$A/id.pdf $(f "select 'business-documents/' || zpf.val('public.business_verification_documents'::regclass, 'file_path', '$A')" | tail -1) $(f "select 'record-files/' || zpf.val('public.crm_record_files'::regclass, 'path', '$A')" | tail -1) record-files/$A/r.pdf files_pending" | tr ' ' '\n' | sort | paste -sd' ' -)" ] \
  && ok "its files, all three buckets, are listed for removal, none of the other's" || bad "files: $(line FILES "$r")"
r=$(try "$DUE" "select 'ALERT ' || count(*) from public.platform_alerts where dedupe_key like 'files:%'"); [ "$(line ALERT "$r")" = 1 ] && ok "an alert says files are waiting" || bad "files alert: $(line ALERT "$r")"
r=$(try "$DUE" "select 'AUDIT ' || (old_data ->> 'name') || ' ' || (new_data -> 'rows_removed_apart' ->> 'lead_submissions') from public.audit_logs where action = 'business.purged'"); [ "$(line AUDIT "$r")" = "Maple Test Salon 1" ] && ok "audited with the counts, no content" || bad "audit: $(line AUDIT "$r")"

# 2. the approved purge of a cancelled business
RUN=5b500000-0000-4000-8000-00000000ee01
MKRUN="insert into public.retention_purge_runs (id, data_class, business_id, status, requested_by, request_reason, cutoff, items, item_count, export_offered_at, export_offer_note, owner_approved_by, owner_approved_at) values ('$RUN', 'cancelled_business', '$A', 'approved', '$ADM2', 'test', now(), '[]', 1, now() - interval '20 days', 'by email', '$ADM', now())"
EXEC="$MKRUN; select public.zella_business_purge_execute('$ADM', '$RUN', 'Maple Test Salon')"
gone_ok "the approved purge" "$(try "$EXEC")"

# 3. a draft (never live, no calls or members)
DRAFT="update public.businesses set cancelled_at = null, onboarding_status = 'draft', is_active = false where id = '$A'; delete from public.calls where business_id = '$A'; delete from public.business_members where business_id = '$A'; delete from public.assistant_deliveries where business_id = '$A'; delete from public.subscriptions where business_id = '$A'; delete from public.offer_events where business_id = '$A'; delete from public.business_invitations where business_id = '$A'"
DELD="select 'ANSWER ' || (d -> 'other_files')::text from public.zella_delete_draft_business('$A', '$ADM', 'Maple Test Salon', 'made by mistake') d"
r=$(try "$(printf '%s; %s' "reset role; set local session_replication_role = replica; $DRAFT; set local session_replication_role = origin" "$DELD")")
left=$(comm -23 <(line LEFT "$r" | tr ' ' '\n' | sort) <(tr ' ' '\n' <<< "$KEPT business_deletion_requests" | sort -u) | tr '\n' ' ' | sed 's/ *$//')
[ "$(line BIZ "$r")" = "0 1" ] && [ -z "$left" ] && [ "$(line OTHER "$r")" = 0 ] && ok "a draft: nothing left but what the rules keep, the other business untouched" || bad "draft: left $left, other $(line OTHER "$r"), $(grep -m1 ERROR <<< "$r")"
grep -q "brand-assets/$A/logo.png" <<< "$(line ANSWER "$r")" && ! grep -q "$B" <<< "$(line ANSWER "$r")" && ok "a draft: its logo in the public bucket is handed over for removal too" || bad "draft files: $(line ANSWER "$r")"

# 4. a legal hold stops all three, and nothing changes
HOLD="insert into public.legal_holds (business_id, reason, placed_by) values ('$A', 'test hold', '$ADM')"
r=$(try "$HOLD; $DUE"); r1=$(line REQUEST "$r"); [ "$r1" = "blocked LEGAL_HOLD" ] && [ "$(line BIZ "$r")" = "1 1" ] && [ "$(line VAULT "$r")" = "cal_a cal_b mail_a mail_b shared" ] && ok "a legal hold stops the owner's request, nothing removed" || bad "hold, request: $r1"
f "$HOLD" > /dev/null
[ "$(f "begin; $EXEC; rollback" | code)" = NOT_PAST_RETENTION ] && ok "a legal hold stops the approved purge" || bad "hold, approved: $(f "begin; $EXEC; rollback" | code)"
r=$(f "begin; set local session_replication_role = replica; $DRAFT; set local session_replication_role = origin; $DELD; rollback" | grep -m1 ERROR); [[ "$r" == *"NOT_A_DRAFT: legal_hold"* ]] && ok "a legal hold stops deleting a draft, in words" || bad "hold, draft: $r"
# every reason a draft can't be deleted is given at once, not only the first (CodeAnt on #958)
DWHY() { f "begin; set local session_replication_role = replica; $DRAFT; $1; set local session_replication_role = origin; $DELD; rollback" | sed -n 's/^.*ERROR: *//p' | head -1; }
ASSIST="update public.business_assistants set lifecycle = 'active' where business_id = '$A'"; NEWT="create table public.zt_new (id uuid, business_id uuid)"
r=$(DWHY "update public.businesses set is_active = true where id = '$A'; $ASSIST; select zpf.fill_one('billing_events', '$A'); select zpf.fill_one('business_phone_numbers', '$A'); select zpf.fill_one('offer_redemptions', '$A'); $NEWT")
[ "$r" = "NOT_A_DRAFT: active,phone_numbers,offers,legal_hold,purge_list_incomplete,billing,assistant_active" ] && ok "a draft with seven reasons against deleting it is refused with all seven" || bad "every reason: $r"
f "delete from public.legal_holds where reason = 'test hold'" > /dev/null
[ "$(DWHY "$ASSIST")" = "NOT_A_DRAFT: assistant_active" ] && ok "a draft whose assistant still answers says so" || bad "draft, assistant: $(DWHY "$ASSIST")"
[ "$(DWHY "$NEWT")" = "PURGE_LIST_INCOMPLETE: zt_new" ] && ok "a new kind of data alone still names its table" || bad "draft, new table: $(DWHY "$NEWT")"
f "$HOLD" > /dev/null
[ "$(f "select public.zella_business_purge_rows('$A')" | code)" = LEGAL_HOLD ] && ok "the removal itself refuses a business on hold" || bad "hold, rows"
f "delete from public.legal_holds where reason = 'test hold'" > /dev/null
# a hold placed at the same moment: whichever comes second waits. The hold first: the purge then sees it
T=$(mktemp -d)
"${PF[@]}" -c begin -c "select public.zella_legal_hold_place('$ADM', '$A', 'race hold')" -c "select pg_sleep(2)" -c commit > "$T/1" 2>&1 & W=$!
for _ in $(seq 100); do [ "$(f "select count(*) from pg_locks where locktype = 'advisory' and granted and database = (select oid from pg_database where datname = current_database())" | tail -1)" != 0 ] && break; sleep 0.05; done
r=$(try "$DUE"); wait $W
[ "$(line REQUEST "$r")" = "blocked LEGAL_HOLD" ] && [ "$(line BIZ "$r")" = "1 1" ] && ok "a hold being placed when the purge starts: the purge waits, then stops" || bad "race, hold first: $(line REQUEST "$r") $(line BIZ "$r") $(cat "$T/1" | tail -1)"
f "delete from public.legal_holds where reason = 'race hold'" > /dev/null; rm -rf "$T"

# 5. what stops a purge, each table alone: its word, never a database error
n=0; miss=""; f "delete from zpf.over where tbl = 'legal_holds'" > /dev/null
for t in ${BLOCKS//[\',]/ }; do case $t in offer_redemptions) w=OFFER_HISTORY_KEPT;; business_phone_numbers) w=NUMBERS_STILL_ASSIGNED;; *) w=BILLING_RECORDS_KEPT;; esac
  r=$(try "reset role; select zpf.fill_one('$t', '$A'); $( [ $t = billing_email_intents ] && echo "update public.$t set code = 'C1' where business_id = '$A';") set local role service_role; $DUE"); [ "$(line REQUEST "$r")" = "blocked $w" ] && [ "$(line BIZ "$r")" = "1 1" ] && n=$((n + 1)) || miss+=" $t:$(line REQUEST "$r")"; done
[ -z "$miss" ] && ok "each of the $n tables that stop a purge does, with its word" || bad "stops:$miss"
[ "$(f "select string_agg(distinct quote_literal(tbl), ',' order by quote_literal(tbl)) from public.zella_business_purge_rules() where rule = 'blocks'" | tail -1)" = "$(tr ',' '\n' <<< "$BLOCKS" | sort | paste -sd, -)" ] && ok "this list is the rules' own" || bad "the test's list of blocking tables differs from the rules"
r=$(try "reset role; update public.business_assistants set lifecycle = 'active' where business_id = '$A'; set local role service_role; $DUE"); [ "$(line REQUEST "$r")" = "blocked ASSISTANT_ACTIVE" ] && ok "a business whose assistant still answers waits" || bad "assistant: $(line REQUEST "$r")"

# 5b. account emails waiting in billing_email_intents: those about money stop a purge, the others go with the business (D-364).
# INT <codes> <business>: one row per code and status; CODES <kind>: the list
INT() { echo "insert into public.billing_email_intents (business_id, code, dedupe_key, data, status) select '$2', c, 'email:' || c || ':zt:' || s || ':$2', '{\"person\": \"Test Person\"}', s from unnest(array[$1]::text[]) c, unnest(array['pending', 'claimed', 'queued', 'held']) s"; }
CODES() { f "select string_agg(quote_literal(code), ',') from public.zella_business_purge_email_codes() where kind = '$1'" | tail -1; }
ACC=$(CODES account); BIL=$(CODES billing); LEFTI="select 'INTENTS ' || count(*) filter (where business_id = '$A') || ' ' || count(*) filter (where business_id = '$B' and dedupe_key like '%:zt:%') from public.billing_email_intents"
NAC=$(($(tr ',' '\n' <<< "$ACC" | wc -l) * 4)); [ "$NAC" -gt 40 ] || bad "account codes: $ACC"
r=$(try "$(INT "$ACC" "$A"); $(INT "$ACC" "$B"); $DUE" "$LEFTI"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line INTENTS "$r")" = "0 $NAC" ] && ok "the owner's request: every kind of account email goes with the business, waiting, being prepared, queued or held; the other's $NAC stay" || bad "account emails: $(line REQUEST "$r") $(line INTENTS "$r") $(grep -m1 ERROR <<< "$r")"
r=$(try "$(INT "$ACC" "$A"); $(INT "$ACC" "$B"); $EXEC" "$LEFTI"); [ "$(line BIZ "$r")" = "0 1" ] && [ "$(line INTENTS "$r")" = "0 $NAC" ] && ok "the approved purge: the same" || bad "account emails, approved: $(line INTENTS "$r") $(grep -m1 ERROR <<< "$r")"
r=$(try "$(printf '%s; %s' "reset role; set local session_replication_role = replica; $DRAFT; $(INT "$ACC" "$A"); $(INT "$ACC" "$B"); set local session_replication_role = origin" "$DELD")" "$LEFTI"); [ "$(line BIZ "$r")" = "0 1" ] && [ "$(line INTENTS "$r")" = "0 $NAC" ] && ok "deleting a draft: the same" || bad "account emails, draft: $(line INTENTS "$r") $(grep -m1 ERROR <<< "$r")"
r=$(f "begin; create function pg_temp.each() returns text language plpgsql as \$x\$ declare c text; o text := ''; w text[]; begin foreach c in array array[$BIL] loop
    insert into public.billing_email_intents (business_id, code, dedupe_key) values ('$A', c, 'email:' || c || ':zt'); w := public.zella_business_purge_stops('$A');
    if w <> array['BILLING_RECORDS_KEPT'] then o := o || ' ' || c || ':' || array_to_string(w, '+'); end if; delete from public.billing_email_intents where business_id = '$A'; end loop; return 'EACH' || o; end \$x\$; select pg_temp.each(); rollback" | grep EACH)
[ "$r" = EACH ] && ok "each of the $(tr ',' '\n' <<< "$BIL" | wc -l) emails about money alone still stops it, as before" || bad "billing notices: $r"
r=$(try "$(INT "$ACC" "$A"); $(INT "'C1'" "$A"); $DUE" "$LEFTI"); [ "$(line REQUEST "$r")" = "blocked BILLING_RECORDS_KEPT" ] && [ "$(line INTENTS "$r")" = "$((NAC + 4)) 0" ] && ok "a billing notice among account emails: stopped, and none of them is removed" || bad "mixed: $(line REQUEST "$r") $(line INTENTS "$r")"
r=$(try "$(INT "$ACC,'M99'" "$A"); $DUE" "$LEFTI"); [ "$(line REQUEST "$r")" = "blocked EMAIL_CODE_UNCLASSIFIED" ] && [ "$(line INTENTS "$r")" = "$((NAC + 4)) 0" ] && ok "a kind of email nobody has placed stops the purge, nothing removed" || bad "unplaced: $(line REQUEST "$r") $(line INTENTS "$r")"
[ "$(DWHY "$(INT "'M99','C1'" "$A")")" = "NOT_A_DRAFT: billing,email_code_unclassified" ] && ok "and deleting a draft says both" || bad "draft emails: $(DWHY "$(INT "'M99','C1'" "$A")")"

# 5c. an email never goes out after its business is gone, and none is deleted while the provider has it
MID=5b500000-0000-4000-8000-0000000000e1
MAIL() { echo "delete from public.platform_emails where business_id = '$A'; insert into public.platform_emails (id, business_id, code, dedupe_key, to_email, subject, html, text_body, mandatory, status, next_attempt_at, claimed_at) values ('$MID', '$A', 'M15', 'email:M15:zt', 'x@purge.test', 'S', 'h', 't', true, '$1', $2, now())"; }
LEFTM="select 'MAILS ' || count(*) from public.platform_emails where business_id = '$A'"
r=$(try "reset role; $(MAIL queued "now()"); set local role service_role; $DUE" "$LEFTM"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line MAILS "$r")" = 0 ] && ok "an email still queued goes with the business, so it is never sent" || bad "queued mail: $(line REQUEST "$r") $(line MAILS "$r") $(grep -m1 ERROR <<< "$r")"
r=$(try "reset role; $(MAIL sending "now() + interval '9 minutes'"); set local role service_role; $DUE" "$LEFTM"); [ "$(line REQUEST "$r")" = "blocked EMAIL_BEING_SENT" ] && [ "$(line MAILS "$r")" = 1 ] && [ "$(line BIZ "$r")" = "1 1" ] && ok "one the provider has now: the purge waits, nothing removed" || bad "sending mail: $(line REQUEST "$r") $(line MAILS "$r")"
r=$(try "reset role; $(MAIL sending "now() - interval '1 minute'"); set local role service_role; $DUE" "$LEFTM"); [ "$(line REQUEST "$r")" = purged ] && ok "one whose send never answered doesn't hold it for good" || bad "old send: $(line REQUEST "$r")"
[ "$(DWHY "$(MAIL sending "now() + interval '9 minutes'")")" = "NOT_A_DRAFT: email_being_sent" ] && ok "deleting a draft says so too" || bad "draft, sending: $(DWHY "$(MAIL sending "now() + interval '9 minutes'")")"
r=$(try "$(INT "'M15'" "$A"); $DUE; do \$x\$ begin perform public.zella_queue_platform_email('$A', 'M15', 'email:M15:late', 'x@purge.test', 'S', 'h', 't', true); raise exception 'QUEUED'; exception when foreign_key_violation then null; end \$x\$" \
  "select 'MAILS ' || count(*) from public.platform_emails where dedupe_key = 'email:M15:late'")
[ "$(line MAILS "$r")" = 0 ] && [ "$(line BIZ "$r")" = "0 1" ] && ok "a worker still preparing an email when its business goes finds no business: nothing is queued or sent" || bad "late worker: $(line MAILS "$r") $(grep -m1 ERROR <<< "$r")"
# the two at the same moment, each seen on its locks: a claim not yet committed stops the purge at once; a purge under way hides the emails from a claim
LIVE="set local session_replication_role = replica; insert into public.platform_settings (key, value) values ('email_live', 'true') on conflict (key) do update set value = 'true'; delete from public.platform_settings where key = 'email_live_on_at'; set local session_replication_role = origin"
CLAIM="select 'CLAIMED ' || coalesce(string_agg(e.id::text, ',') filter (where e.business_id = '$A'), 'none') from public.zella_claim_platform_emails(100) e"
f "set session_replication_role = replica; $(MAIL queued "now() - interval '1 minute'")" > /dev/null
TM=$(mktemp)
holding() { local n; "${PF[@]}" -c "set application_name = 'zbp_hold_$$'" -c begin -c "$1" -c "select pg_sleep(4)" -c rollback > "$TM" 2>&1 & HP=$!
  for n in $(seq 100); do [ "$(f "select count(*) from pg_stat_activity where application_name = 'zbp_hold_$$' and wait_event = 'PgSleep'" | tail -1)" = 1 ] && return; sleep 0.05; done; bad "the holding session never held: $(tail -2 "$TM")"; }
holding "$LIVE; $CLAIM"
r=$(try "set local lock_timeout = '2s'; $DUE" "$LEFTM"); wait $HP
[ "$(line CLAIMED "$(cat "$TM")")" = $MID ] && [ "$(line REQUEST "$r")" = "blocked EMAIL_BEING_SENT" ] && [ "$(line BIZ "$r")" = "1 1" ] && ok "an email being claimed at the same moment: the purge stops at once and waits for the next run" || bad "race, claim first: $(line CLAIMED "$(cat "$TM")") / $(line REQUEST "$r") $(grep -m1 ERROR <<< "$r") $(grep -m1 ERROR "$TM")"
holding "$DUE"
r=$("${PF[@]}" -c begin -c "$LIVE" -c "set local statement_timeout = '2s'" -c "$CLAIM" -c rollback 2>&1); wait $HP
[ "$(line CLAIMED "$r")" = none ] && grep -q '"purged": 1' "$TM" && ok "a purge under way: its emails are not claimed, and the sender doesn't wait" || bad "race, purge first: $(line CLAIMED "$r") $(grep -m1 ERROR <<< "$r") $(cat "$TM" | tail -2)"
rm -f "$TM"; f "set session_replication_role = replica; delete from public.platform_emails where id = '$MID'" > /dev/null

# 5d. every kind of email is placed: the catalogue's, and any the database's own functions write to this queue
PLACED=$(f "select string_agg(code || ':' || kind, ' ' order by code) from public.zella_business_purge_email_codes()" | tail -1)
WRITES="select string_agg(distinct m[1], ' ') from pg_proc p, regexp_matches(p.prosrc, '''([A-Z][0-9]{1,2})''', 'g') m where p.pronamespace = 'public'::regnamespace and p.proname !~ '^zella_business_purge' and p.prosrc ~ '(billing_email_intents|zella_(billing|business|location)_email\()'"
unplaced() { (cd "$REPO" && node --input-type=module - "$PLACED" "$1" <<'JS'
import { pathToFileURL } from "node:url";
const { EMAILS } = await import(pathToFileURL("web/supabase/functions/_shared/businessEmails.js"));
const codes = process.argv[2].split(" ").map((x) => x.split(":")), kind = new Map(codes), out = [];
const all = [...EMAILS.map((e) => [e.code, e.group]), ...(process.argv[3] ?? "").split(" ").filter(Boolean).map((c) => [c, ""])];
if (kind.size !== codes.length) out.push("a code is placed twice");
for (const [c, group] of all) {
  if (!/^([A-I][0-9]{1,2}|P[0-9]{1,2}|S7|M[0-9]{1,2}|U[1-4])$/.test(c)) continue;   // the codes the queue takes (checked below)
  if (!kind.has(c)) out.push(`${c} is not placed`); else if (group.startsWith("billing") && kind.get(c) !== "billing") out.push(`${c} is a billing notice`);
}
for (const c of kind.keys()) if (!all.some(([x]) => x === c)) out.push(`${c} is not in the catalogue`);
console.log(out.join("; ") || "ok");
JS
) 2>&1; }
r=$(unplaced "$(f "$WRITES" | tail -1)"); [ "$r" = ok ] && ok "every email of the catalogue, and every code a database function writes to this queue, is placed as money or not" || bad "place it in zella_business_purge_email_codes(): $r"
r=$(unplaced "$(f "begin; create function public.zt_mail() returns void language sql as 'select public.zella_business_email(null, ''M98'', null, null)'; $WRITES; rollback" | tail -1)"); [ "$r" = "M98 is not placed" ] && ok "a function that writes a new code is caught" || bad "a new code is not caught: $r"
r=$(q "select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.billing_email_intents'::regclass and conname = 'billing_email_intents_code_check'" | tail -1)
[[ "$r" == *"'^([A-I][0-9]{1,2}|P[0-9]{1,2}|S7|M[0-9]{1,2}|U[1-4])\$'"* ]] && ok "the queue takes no other family of codes" || bad "the queue takes other codes now: place them, then change this check: $r"

# 5e. the same for every other queue a worker takes work from (zella_business_purge_sending): while a worker has something of
# the business at a provider the purge waits; once its claim is over, it doesn't. BUSY <table> <what> <values>; one row each
HAVE() { f "do \$x\$ begin if not exists (select 1 from public.$1 where business_id = '$A') then perform zpf.fill_one('$1', '$A'); end if; end \$x\$" > /dev/null; }
BUSY() { local t=$1 what=$2 code=$3 now=$4 over=$5 r1 r2 r3; HAVE "$t"
  r1=$(try "reset role; set local session_replication_role = replica; update public.$t set $now where business_id = '$A'; set local session_replication_role = origin; set local role service_role; $DUE" "select 'KEPT ' || count(*) from public.$t where business_id = '$A'")
  r2=$(try "reset role; set local session_replication_role = replica; update public.$t set $over where business_id = '$A'; set local session_replication_role = origin; set local role service_role; $DUE")
  r3=$(DWHY "do \$x\$ begin if not exists (select 1 from public.$t where business_id = '$A') then perform zpf.fill_one('$t', '$A'); end if; end \$x\$; update public.$t set $now where business_id = '$A'")
  [ "$(line REQUEST "$r1")" = "blocked $code" ] && [ "$(line BIZ "$r1")" = "1 1" ] && [ "$(line KEPT "$r1")" -ge 1 ] && [ "$(line REQUEST "$r2")" = purged ] && [[ ",${r3#NOT_A_DRAFT: }," == *",${code,,},"* ]] \
    && ok "$what: the purge waits and removes nothing, a draft too; not for good" || bad "$what: now $(line REQUEST "$r1") $(line BIZ "$r1") $(grep -m1 ERROR <<< "$r1"); later $(line REQUEST "$r2") $(grep -m1 ERROR <<< "$r2"); draft $r3"; }
W=WORK_IN_PROGRESS
BUSY sms_messages "a text being sent (a customer's, or a staff alert)" $W "direction = 'outbound', status = 'queued', metadata = '{}', created_at = now() - interval '1 hour', updated_at = now()" "direction = 'outbound', status = 'queued', metadata = '{}', created_at = now() - interval '31 minutes', updated_at = now() - interval '31 minutes'"
BUSY email_messages "an email to a customer being sent" $W "direction = 'outbound', status = 'queued', created_at = now(), updated_at = now()" "direction = 'outbound', status = 'queued', created_at = now() - interval '31 minutes', updated_at = now() - interval '31 minutes'"
BUSY callbacks "a call back being placed" $W "status = 'in_progress', auto_call = true, locked_at = now()" "status = 'in_progress', auto_call = true, locked_at = now() - interval '46 minutes'"
BUSY followup_tasks "a follow-up call being placed" $W "status = 'in_progress', channel = 'call', claimed_at = now()" "status = 'in_progress', channel = 'call', claimed_at = now() - interval '46 minutes'"
BUSY meta_outbox "a Messenger, Instagram or WhatsApp reply being sent" $W "status = 'sending', claimed_at = now()" "status = 'sending', claimed_at = now() - interval '11 minutes'"
BUSY reviews "a reply to a Google review being posted" $W "status = 'posting', post_claimed_at = now()" "status = 'posting', post_claimed_at = now() - interval '16 minutes'"
BUSY calendar_sync_queue "an appointment being written to its calendar" $W "status = 'in_progress', claimed_at = now()" "status = 'in_progress', claimed_at = now() - interval '31 minutes'"
BUSY business_assistants "a receptionist being saved at the voice provider" $W "sync = 'sending', claim_token = gen_random_uuid(), claimed_at = now(), sent_at = now()" "sync = 'sending', claim_token = gen_random_uuid(), claimed_at = now() - interval '11 minutes', sent_at = now() - interval '11 minutes'"
BUSY business_assistants "one just claimed, last saved long ago" $W "sync = 'claimed', claim_token = gen_random_uuid(), claimed_at = now(), sent_at = now() - interval '9 days'" "sync = 'in_sync', claim_token = null, claimed_at = null"
BUSY business_messaging_profiles "a texting profile being made" $W "status = 'creating', claim_token = gen_random_uuid(), claimed_at = now()" "status = 'creating', claim_token = gen_random_uuid(), claimed_at = now() - interval '6 minutes'"
BUSY business_email_domain_removals "an email domain being removed" EMAIL_DOMAIN_BEING_REMOVED "status = 'sending', next_attempt_at = now() + interval '9 minutes', created_at = now()" "status = 'done'"
[ "$(f "select to_regclass('public.outbound_call_attempts') is not null" | tail -1)" = f ] || for s in placing placed unknown; do
  BUSY outbound_call_attempts "a call $s, its answer still to come or being looked up" $W "status = '$s', provider_call_id = null, started_at = now() - interval '3 hours'" "status = '$s', provider_call_id = null, started_at = now() - interval '25 hours'"; done
BUSY number_orders "a phone number being bought" NUMBER_BEING_BOUGHT "kind = 'purchase', status = 'placing', updated_at = now() - interval '2 hours'" "kind = 'purchase', status = 'needs_check'"
r=$(try "reset role; set local session_replication_role = replica; update public.sms_messages set direction = 'outbound', status = 'queued', metadata = '{\"rate_limited\": \"true\"}', created_at = now(), updated_at = now() where business_id = '$A'; set local session_replication_role = origin; set local role service_role; $DUE")
[ "$(line REQUEST "$r")" = purged ] && ok "a text waiting for a later try is not with the provider: it goes with the business" || bad "rate limited text: $(line REQUEST "$r") $(grep -m1 ERROR <<< "$r")"

# 5f. claimed, but nothing is at a provider yet: the purge needn't wait, because the worker's next step needs the business
HAVE staff_notifications; HAVE appointment_reminders; HAVE followup_tasks; HAVE ai_text_replies; HAVE meta_outbox
CLAIMED="reset role; set local session_replication_role = replica; update public.staff_notifications set delivery_status = 'sending', claimed_at = now(), sms_status = 'pending' where business_id = '$A';
  update public.appointment_reminders set status = 'sending', claimed_at = now(), claim_expires_at = now() + interval '14 minutes' where business_id = '$A';
  update public.followup_tasks set status = 'in_progress', channel = 'sms', claimed_at = now(), claim_expires_at = now() + interval '14 minutes' where business_id = '$A';
  update public.ai_text_replies set status = 'claimed', claim_token = '$MID', claimed_at = now(), claim_expires_at = now() + interval '4 minutes' where business_id = '$A';
  create temp table was on commit drop as select 'staff' k, id from public.staff_notifications where business_id = '$A' union all select 'ai', id from public.ai_text_replies where business_id = '$A' union all select 'meta', id from public.meta_outbox where business_id = '$A';
  set local session_replication_role = origin; set local role service_role; $DUE; reset role"
LATE="$CLAIMED; create function pg_temp.late(p text) returns text language plpgsql as \$x\$ declare v text; begin execute p into v; return coalesce(v, 'nothing'); exception when others then return split_part(sqlerrm, ':', 1); end \$x\$;
  select 'ALERTMAIL ' || pg_temp.late(\$q\$select public.zella_queue_platform_email('$A', 'M15', 'email:M15:' || id, 'x@purge.test', 'S', 'h', 't', true)::text from was where k = 'staff' limit 1\$q\$);
  select 'ALERTDONE ' || pg_temp.late(\$q\$select public.zella_finish_owner_email(id, 'sent') from was where k = 'staff' limit 1\$q\$);
  select 'TEXT ' || pg_temp.late(\$q\$select public.zella_log_outbound_sms('$A', null, '+15555550100', '+15555550101', 'hello', 'task:late-one')::text\$q\$);
  select 'EMAIL ' || pg_temp.late(\$q\$select public.zella_log_outbound_email('$A', null, 'x@purge.test', 'y@purge.test', 'S', 't', 'h', 'task:late-two')::text\$q\$);
  select 'META ' || pg_temp.late(\$q\$select public.zella_meta_send_token(id) from was where k = 'meta' limit 1\$q\$);
  select 'AITOOL ' || pg_temp.late(\$q\$select public.zella_ai_text_tool(id, '$MID', 'booking', 'book', '{}')::text from was where k = 'ai' limit 1\$q\$);
  select 'AI ' || pg_temp.late(\$q\$select public.zella_ai_text_report(id, '$MID', '{\"kind\": \"reply\", \"text\": \"hi\"}')::text from was where k = 'ai' limit 1\$q\$)"
r=$(try "$LATE" "select 'NEW ' || (select count(*) from public.sms_messages where metadata ->> 'dedupe_key' like 'task:late%') || (select count(*) from public.email_messages where metadata ->> 'dedupe_key' like 'task:late%') || (select count(*) from public.platform_emails where dedupe_key in (select 'email:M15:' || id from was)) || (select count(*) from public.staff_notifications where id in (select id from was))")
[ "$(line REQUEST "$r")" = purged ] && [ "$(line BIZ "$r")" = "0 1" ] && ok "staff alerts, reminders, follow-up texts and AI replies only claimed: the purge doesn't wait" || bad "only claimed: $(line REQUEST "$r") $(grep -m1 ERROR <<< "$r")"
[[ "$(line ALERTMAIL "$r")" == *"violates foreign key"* ]] && [ "$(line ALERTDONE "$r")" = sent ] && [ "$(line TEXT "$r")" = INVALID_BUSINESS ] && [ "$(line EMAIL "$r")" = INVALID_BUSINESS ] && [ "$(line META "$r")" = nothing ] \
  && [ "$(line AITOOL "$r")" = CLAIM_INVALID ] && [ "$(line AI "$r")" = CLAIM_INVALID ] && [ "$(line NEW "$r")" = 0000 ] && ok "and each worker's next step finds no business: no alert email, reminder, text, social or AI reply goes out" || bad "late workers: $(grep -E '^(ALERT|TEXT|EMAIL|META|AI|NEW)' <<< "$r" | tr '\n' ';')"

# at the same moment, on the locks: any of these queues held by a claim stops the purge, with a warning, never a deadlock
TM=$(mktemp); r2=""
for t in $(f "select string_agg(tbl, ' ') from public.zella_business_purge_sending()" | grep -E '^[a-z_ ]+$'); do HAVE "$t"; [ "$(f "select count(*) from public.$t where business_id = '$A'" | tail -1)" = 0 ] && { r2="$r2 $t:norow"; continue; }
  holding "select 1 from public.$t where business_id = '$A' for update"
  w=2s; [ "$t" = business_assistants ] && w=10s   # noting on the request that it waits touches the receptionist's row (zella_assistant_on_deletion_request), after the purge let go of everything of the business
  r=$(try "set local lock_timeout = '$w'; $DUE" "select 'ALERT ' || severity from public.platform_alerts where kind = 'business_deletion_blocked' and business_id = '$A' and status = 'open'"); f "select pg_terminate_backend(pid) from pg_stat_activity where application_name = 'zbp_hold_$$'" > /dev/null; wait $HP 2>/dev/null
  case "$(line REQUEST "$r")" in "blocked EMAIL_BEING_SENT"|"blocked NUMBER_BEING_BOUGHT"|"blocked EMAIL_DOMAIN_BEING_REMOVED"|"blocked $W") [ "$(line ALERT "$r")" = warning ] || r2="$r2 $t:$(line ALERT "$r")";; *) r2="$r2 $t:$(line REQUEST "$r")";; esac; done; rm -f "$TM"
[ -z "$r2" ] && ok "each queue being claimed at the same moment: the purge stops, never a deadlock, and waits for the next run, with a warning" || bad "claims at the same moment:$r2"

# 5g. no queue is forgotten: every table with a claim, or a status that says a worker has it, is in the list or in claimed_tables.txt with its reason
QUEUES="select string_agg(c.relname, ' ' order by c.relname) from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relispartition and (
   exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.attname ~ '(^|_)(claim|claimed_at|claim_token|claim_expires_at|locked_at|lease_until|dispatched_at)\$')
   or exists (select 1 from pg_constraint k where k.conrelid = c.oid and k.contype = 'c' and pg_get_constraintdef(k.oid) ~ '''(sending|claimed|posting|placing|processing|in_progress|creating|running)'''))"
missing() { local t o=""; for t in $1; do grep -qE "^$t \| " "$HERE/claimed_tables.txt" || [[ " $LISTED " == *" $t "* ]] || o="$o $t"; done; echo "$o"; }
LISTED=$(q "select string_agg(tbl, ' ') from public.zella_business_purge_sending()"); FOUND=$(q "$QUEUES")
r=$(missing "$FOUND"); [ "$(wc -w <<< "$FOUND")" -gt 30 ] && [ -z "$r" ] && ok "every queue a worker takes work from ($(wc -w <<< "$FOUND") tables) is placed" || bad "place it in zella_business_purge_sending() or claimed_tables.txt:$r"
r=$(missing "$(q "begin; create table public.zt_queue (id uuid, business_id uuid references public.businesses (id) on delete cascade, claimed_at timestamptz); $QUEUES; rollback" | grep zt_queue)"); [ "$r" = " zt_queue" ] && ok "a new queue is caught" || bad "a new queue is not caught:$r"
r=$(q "select string_agg(t || c, ' ') from (select x.tbl t, '' c from public.zella_business_purge_sending() x where not exists (select 1 from pg_constraint k where k.conrelid = to_regclass('public.' || x.tbl) and k.contype = 'f' and k.confrelid = 'public.businesses'::regclass) union all select x.tbl, ':both' from public.zella_business_purge_sending() x where x.tbl = any (string_to_array('$(grep -vE '^#' "$HERE/claimed_tables.txt" | cut -d' ' -f1 | tr '\n' ' ')', ' '))) y"); [ -z "$r" ] && ok "each listed queue exists, names its business, and is placed once" || bad "listed queues: $r"

# 5h. a number order approved before the deletion: never placed while the business is being deleted or is closed, and ended with it
OID=5b500000-0000-4000-8000-0000000000f1
ORDER() { echo "delete from public.number_order_attempts where order_id in (select id from public.number_orders where business_id = '$A'); delete from public.number_orders where business_id = '$A'; insert into public.number_orders (id, kind, provider, e164, business_id, status, idempotency_key, requested_by, request_reason, decided_by, decided_at, purpose, replacement) values ('$OID', '${2:-purchase}', 'telnyx', '+15555550142', '$A', '$1', gen_random_uuid(), '$ADM2', 'main number', '$ADM', now(), $([ "${2:-purchase}" = purchase ] && echo "'main'" || echo null), false)"; }
quiet() { echo "set local session_replication_role = replica; $1; set local session_replication_role = origin"; }
SAY="create function pg_temp.say(p text) returns text language plpgsql as \$x\$ declare v text; begin execute p into v; return coalesce(v, 'done'); exception when others then return split_part(sqlerrm, ':', 1); end \$x\$"
PLACE="$SAY; select 'PLACE ' || pg_temp.say(\$q\$select public.zella_number_order_claim('$ADM', '$OID') ->> 'status'\$q\$)"
OSTATE="select 'ORDER ' || status || ' ' || coalesce(business_id::text, 'none') || ' ' || coalesce(error, '') from public.number_orders where id = '$OID'"
OPEN="update public.businesses set cancelled_at = null, suspended_at = null, is_active = true where id = '$A'"
order() { try "reset role; $(quiet "$(ORDER "$1" "${4:-purchase}"); $OPEN; update public.business_deletion_requests set status = '$2' where business_id = '$A'; ${5:-select 1}"); $3" "$OSTATE"; }
r2=""; for s in requested confirmed blocked; do r=$(order approved $s "$PLACE"); [ "$(line PLACE "$r")" = BUSINESS_BEING_DELETED ] && [[ "$(line ORDER "$r")" == "approved "* ]] || r2="$r2 $s:$(line PLACE "$r")/$(line ORDER "$r")"; done
[ -z "$r2" ] && ok "an approved order is refused while its business is being deleted (asked, confirmed or waiting), and stays as it was" || bad "placed while being deleted:$r2 $(grep -m1 ERROR <<< "$r")"
r=$(order approved cancelled "$PLACE"); [ "$(line PLACE "$r")" = placing ] && ok "and is placed as before once the owner keeps the account" || bad "kept account: $(line PLACE "$r") $(grep -m1 ERROR <<< "$r")"
r=$(order approved cancelled "$PLACE" purchase "update public.businesses set cancelled_at = now() where id = '$A'"); [ "$(line PLACE "$r")" = BUSINESS_CLOSED ] && ok "nor for a closed business" || bad "closed: $(line PLACE "$r")"
r=$(order approved confirmed "$PLACE" release); [ "$(line PLACE "$r")" = placing ] && ok "giving a number back still works while its business is being deleted" || bad "release: $(line PLACE "$r")"
r=$(order requested confirmed "$SAY; select 'PLACE ' || pg_temp.say(\$q\$select public.zella_number_order_decide('$ADM', '$OID', true, 'yes please') ->> 'status'\$q\$); select 'NEW ' || pg_temp.say(\$q\$insert into public.number_orders (kind, provider, e164, business_id, status, idempotency_key, requested_by, request_reason, purpose, replacement) values ('purchase', 'telnyx', '+15555550143', '$A', 'requested', gen_random_uuid(), '$ADM', 'another', 'extra', false) returning status\$q\$)")
[ "$(line PLACE "$r")" = BUSINESS_BEING_DELETED ] && [ "$(line NEW "$r")" = BUSINESS_BEING_DELETED ] && ok "nor is one approved or asked for" || bad "approve or ask: $(line PLACE "$r") $(line NEW "$r")"
r=$(order placing confirmed "insert into public.number_order_attempts (order_id, reference, e164, next_check_at) select '$OID', 'zella-voice-$OID', '+15555550142', now() where false; $SAY; $(quiet "insert into public.number_order_attempts (order_id, reference, e164, next_check_at) values ('$OID', 'zella-voice-$OID', '+15555550142', now())"); select 'AGAIN ' || pg_temp.say(\$q\$update public.number_order_attempts set sends = 2 where order_id = '$OID' returning sends::text\$q\$); select 'CHECK ' || pg_temp.say(\$q\$update public.number_order_attempts set checks = 3 where order_id = '$OID' returning checks::text\$q\$)")
[ "$(line AGAIN "$r")" = BUSINESS_BEING_DELETED ] && [ "$(line CHECK "$r")" = 3 ] && ok "one already sent is never sent a second time, and is still looked up" || bad "second send: $(line AGAIN "$r") $(line CHECK "$r") $(grep -m1 ERROR <<< "$r")"
r2=""; for s in requested approved; do for w in "$DUE" "$EXEC" DRAFT; do
  if [ "$w" = DRAFT ]; then r=$(try "reset role; $(quiet "$DRAFT; $(ORDER $s)"); $DELD" "$OSTATE"); else r=$(try "reset role; $(quiet "$(ORDER $s)"); set local role service_role; $w" "$OSTATE"); fi
  [ "$(line BIZ "$r")" = "0 1" ] && [ "$(line ORDER "$r")" = "cancelled none The business was deleted before this number was bought." ] || r2="$r2 $s/${w:0:12}:$(line BIZ "$r")/$(line ORDER "$r")/$(grep -m1 ERROR <<< "$r")"; done; done
[ -z "$r2" ] && ok "each way a business is deleted ends its waiting order: cancelled, kept as a record, with the reason" || bad "waiting orders:$r2"
r=$(try "reset role; $(quiet "$(ORDER approved)"); set local role service_role; $DUE; reset role; $PLACE" "select 'AUDIT ' || count(*) from public.audit_logs where action = 'telephony.number_order_cancelled' and entity_id::text = '$OID' and business_id is null")
[ "$(line PLACE "$r")" = NOT_APPROVED ] && [ "$(line AUDIT "$r")" = 1 ] && ok "after it nobody can place that order, and the audit says why" || bad "after: $(line PLACE "$r") $(line AUDIT "$r") $(grep -m1 ERROR <<< "$r")"

# 5i. an email domain still to be removed: the purge waits for it, but not for good, and a failed one is handed to a person
RID=5b500000-0000-4000-8000-0000000000f2
REMOVAL() { echo "delete from public.business_email_domain_removals where business_id = '$A'; insert into public.business_email_domain_removals (id, business_id, domain, resend_domain_id, reason, status, attempts, next_attempt_at, created_at) values ('$RID', '$A', 'maple-secret.test', 're_dom_1', 'admin', '$1', 1, now() + interval '2 hours', now() - interval '$2')"; }
HANDED="select 'HANDED ' || count(*) || ' ' || coalesce(string_agg(coalesce(business_id::text, 'none') || ' ' || severity || ' ' || (detail like '%re_dom_1%') || ' ' || ((title || detail || meta::text) ~* '(maple|$A)'), ','), '') from public.platform_alerts where kind = 'business_email_domain_removal_failed' and status = 'open'"
removal() { try "reset role; $(quiet "delete from public.platform_alerts where kind = 'business_email_domain_removal_failed'; $1"); set local role service_role; $DUE" "$HANDED"; }
r=$(removal "$(REMOVAL pending '1 hour')"); [ "$(line REQUEST "$r")" = "blocked EMAIL_DOMAIN_BEING_REMOVED" ] && [ "$(line BIZ "$r")" = "1 1" ] && ok "a domain removal waiting its turn: the purge waits" || bad "waiting removal: $(line REQUEST "$r") $(grep -m1 ERROR <<< "$r")"
r2=""; for c in "failed:1 hour" "pending:8 days" "sending:8 days"; do r=$(removal "$(REMOVAL "${c%%:*}" "${c#*:}")"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line HANDED "$r")" = "1 none warning true false" ] || r2="$r2 $c=$(line REQUEST "$r")/$(line HANDED "$r")"; done
[ -z "$r2" ] && ok "one that failed, or that nothing moved for a week, doesn't stop it: an alert that outlives the business names the id at the provider, never the business or its domain" || bad "handed over:$r2"
r=$(removal "$(REMOVAL done '1 hour')"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line HANDED "$r")" = "0" ] && ok "one that is done raises nothing" || bad "done removal: $(line HANDED "$r")"
r=$(removal "$(REMOVAL failed '1 hour'); insert into public.platform_alerts (kind, title, business_id, dedupe_key, status, meta) values ('business_email_domain_removal_failed', 'x', '$A', 'x', 'resolved', '{\"removal_id\": \"$RID\"}')"); [ "$(line HANDED "$r")" = "0" ] && ok "nor does one a person already settled" || bad "settled removal: $(line HANDED "$r")"

# 5j. a receptionist whose saving never got an answer: nothing is asked of the provider; a person is told what to look for
KEY=5b500000-0000-4000-8000-0000000000f3; HAVE business_assistants
LOST() { echo "delete from public.platform_alerts where kind = 'assistant_copy_unconfirmed'; delete from public.business_assistant_events where business_id = '$A'; update public.business_assistants set lifecycle = 'wanted', vapi_assistant_id = null, create_key = '$KEY', claim_token = null, claimed_at = null, sent_at = now() - interval '2 days', in_flight_operation = 'create', in_flight_payload = '{\"name\": \"Maple Test Salon\"}' where business_id = '$A'; update public.business_assistants set $1 where business_id = '$A'"; }
EV() { echo "insert into public.business_assistant_events (business_id, assistant_row, kind, detail) select '$A', id, '$1', '$2' from public.business_assistants where business_id = '$A'"; }
COPY="select 'COPY ' || count(*) || ' ' || coalesce(string_agg(coalesce(business_id::text, 'none') || ' ' || (detail like '%$KEY%') || ' ' || ((title || detail || meta::text) ~* '(maple|$A)'), ','), '') || ' q' || (select count(*) from public.provider_deletions where object_kind = 'assistant') from public.platform_alerts where kind = 'assistant_copy_unconfirmed'"
copy() { try "reset role; $(quiet "delete from public.provider_deletions where object_kind = 'assistant'; $1"); set local role service_role; $DUE" "$COPY"; }
r2=""; chk() { local r; r=$(copy "$2"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line COPY "$r")" = "$3" ] || r2="$r2 [$1: $(line REQUEST "$r") $(line COPY "$r") $(grep -m1 ERROR <<< "$r")]"; }
Y="1 none true false q0"; N="0  q0"
chk "no answer" "$(LOST "sync = 'unknown'")" "$Y"; chk "sent, then nothing" "$(LOST "sync = 'sending', claim_token = gen_random_uuid(), claimed_at = now() - interval '2 days'")" "$Y"
chk "given up on" "$(LOST "sync = 'dead_letter'"); $(EV lost '{"operation": "create"}')" "$Y"; chk "put back in the queue" "$(LOST "sync = 'pending'"); $(EV lost '{"operation": "create"}'); $(EV requeued '{}')" "$Y"
chk "looked for once only" "$(LOST "sync = 'pending'"); $(EV lost '{"operation": "create"}'); $(EV reconciled '{"found": false, "reads": 1}')" "$Y"
[ -z "$r2" ] && ok "a receptionist that may be at the voice provider without our knowing its id: an alert that outlives the business names our reference, never the business or its settings; nothing is queued or asked there" || bad "unanswered save:$r2"
r2=""; chk "never sent" "$(LOST "sync = 'pending', in_flight_operation = null, sent_at = null")" "$N"; chk "refused" "$(LOST "sync = 'failed'"); $(EV refused '{"code": "vapi_400"}')" "$N"
chk "looked for twice, not there" "$(LOST "sync = 'pending'"); $(EV lost '{"operation": "create"}'); $(EV reconciled '{"found": false, "reads": 1}'); $(EV reconciled '{"found": false, "reads": 2}')" "$N"
[ -z "$r2" ] && ok "one never sent, refused, or looked for and not there raises nothing" || bad "needless alert:$r2"

# 5k. the same for a call asked of the voice provider that was never found there (sql/zella_send_unknown.sql)
if [ "$(f "select to_regclass('public.outbound_call_attempts') is not null" | tail -1)" = t ]; then
  HAVE outbound_call_attempts; AID=$(f "select id from public.outbound_call_attempts where business_id = '$A' limit 1" | tail -1)
  called() { try "reset role; $(quiet "delete from public.platform_alerts where kind = 'call_copy_unconfirmed'; update public.outbound_call_attempts set started_at = now() - interval '2 days', $1 where business_id = '$A'"); set local role service_role; $DUE" "select 'COPY ' || count(*) || ' ' || coalesce(string_agg(coalesce(business_id::text, 'none') || ' ' || (detail like '%$AID%') || ' ' || ((title || detail || meta::text) ~* '(maple|$A)'), ','), '') from public.platform_alerts where kind = 'call_copy_unconfirmed'"; }
  r2=""; for s in placing unknown held; do r=$(called "status = '$s', provider_call_id = null"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line COPY "$r")" = "1 none true false" ] || r2="$r2 $s:$(line REQUEST "$r")/$(line COPY "$r")"; done
  [ -z "$r2" ] && ok "a call that may be at the voice provider without our knowing its id: an alert that outlives the business names our reference" || bad "unanswered call:$r2"
  r2=""; for c in "status = 'held', provider_call_id = 'vapi_a2'" "status = 'refused', provider_call_id = null" "status = 'finished', provider_call_id = null"; do r=$(called "$c"); [ "$(line REQUEST "$r")" = purged ] && [ "$(line COPY "$r")" = 0 ] || r2="$r2 $c:$(line REQUEST "$r")/$(line COPY "$r")"; done
  [ -z "$r2" ] && ok "one with its id (queued for deletion as before), refused or finished raises nothing" || bad "needless call alert:$r2"
fi

# 6. one that can't be deleted doesn't stop the others
OTHERREQ="insert into public.businesses (id, name) values ('$X', 'Cedar Test Salon'); insert into public.business_deletion_requests (business_id, business_name, status, reason, requested_by, confirmed_by, confirmed_at, purge_after) values ('$X', 'Cedar Test Salon', 'confirmed', 'test', '$ADM', '$ADM', now(), now() - interval '9 days');
  create function public.zt_refuse() returns trigger language plpgsql as \$x\$ begin if old.id = '$X' then raise exception 'SOMETHING_NEW'; end if; return old; end \$x\$; create trigger zt_refuse before delete on public.businesses for each row execute function public.zt_refuse()"
r=$(try "reset role; set local session_replication_role = replica; $OTHERREQ; set local session_replication_role = origin; set local role service_role; $DUE" "select 'STUCK ' || status || ' ' || last_error from public.business_deletion_requests where business_id = '$X'")
[ "$(line STUCK "$r")" = "blocked SOMETHING_NEW" ] && [ "$(line REQUEST "$r")" = purged ] && ok "a business that can't be deleted waits with its reason; the next one is still deleted" || bad "one fails: $(line STUCK "$r") / $(line REQUEST "$r") $(grep -m1 ERROR <<< "$r")"

# the same when the check that decides whether it may go is what fails, whichever of the two is due first (CodeAnt on #958)
BROKEN="alter function public.zella_business_purge_stop(uuid) rename to zt_stop; create function public.zella_business_purge_stop(p_business_id uuid) returns text language plpgsql security definer set search_path = public as \$x\$ begin if p_business_id = '$X' then raise exception 'CHECK_BROKE'; end if; return public.zt_stop(p_business_id); end \$x\$"
for when in "9 days" "1 minute"; do
  r=$(try "reset role; $BROKEN; set local session_replication_role = replica; ${OTHERREQ/9 days/$when}; set local session_replication_role = origin; set local role service_role; $DUE" "select 'STUCK ' || status || ' ' || last_error from public.business_deletion_requests where business_id = '$X'; select 'ALERT ' || count(*) from public.platform_alerts where kind = 'business_deletion_blocked' and detail like '%CHECK_BROKE%'")
  [ "$(line STUCK "$r")" = "blocked CHECK_BROKE" ] && [ "$(line REQUEST "$r")" = purged ] && [ "$(line ALERT "$r")" = 1 ] && ok "a check that fails for one business (due $when ago) holds only that one, with an alert; the other is still deleted" || bad "check fails, $when: $(line STUCK "$r") / $(line REQUEST "$r") / $(line ALERT "$r") $(grep -m1 ERROR <<< "$r")"
done

# 7. the guard: nothing can be forgotten
[ -z "$(f "select string_agg(u, ' ') from public.zella_business_purge_unlisted() u" | tail -1)" ] && ok "every table that holds a business's data goes with it or is in the rules" || bad "unlisted: $(f "select string_agg(u, ' ') from public.zella_business_purge_unlisted() u" | tail -1)"
found() { f "begin; $1; select 'U ' || coalesce(string_agg(u, ' '), '') from public.zella_business_purge_unlisted() u; select 'S ' || coalesce(public.zella_business_purge_stop('$A'), 'none'); rollback" | tr '\n' ' ' | sed 's/  */ /g; s/ *$//'; }
[ "$(found "create table public.zt_new (id uuid, business_id uuid, note text)")" = "U zt_new S PURGE_LIST_INCOMPLETE: zt_new" ] && ok "a new table with a business_id and no link is found, and a purge refuses" || bad "guard 1: $(found "create table public.zt_new (id uuid, business_id uuid, note text)")"
[ "$(found "create table public.zt_new (id uuid, customer_id uuid references public.customers(id) on delete set null, note text)")" = "U zt_new S PURGE_LIST_INCOMPLETE: zt_new" ] && ok "so is one that only hangs from a customer and would stay" || bad "guard 2"
[ "$(found "create table public.zt_new (id uuid, client uuid references public.businesses(id), note text)")" = "U zt_new S PURGE_LIST_INCOMPLETE: zt_new" ] && ok "and one that names the business in another way" || bad "guard 3"
[ "$(found "create table public.zt_new (id uuid, business_id uuid references public.businesses(id) on delete cascade, seen_by_business_id uuid)")" = "U zt_new S PURGE_LIST_INCOMPLETE: zt_new" ] && ok "and one that names a second business beside its own" || bad "guard 4"
[ "$(found "create table public.zt_new (id uuid, business_id uuid not null references public.businesses(id) on delete cascade)")" = "U S none" ] && ok "one linked to its business needs nothing" || bad "guard 5: $(found "create table public.zt_new (id uuid, business_id uuid not null references public.businesses(id) on delete cascade)")"
# what a column names is what its foreign key points to, not what it is called (CodeAnt on #958)
G() { local want=$1 what=$2 ddl=$3 got; got=$(found "$ddl"); [ "$got" = "$want" ] && ok "$what" || bad "$what: $got"; }
NONE="U S none"; MISSED="U zt_new S PURGE_LIST_INCOMPLETE: zt_new"
G "$NONE" "one linked under another name (owner_business_id, on delete cascade) needs nothing" "create table public.zt_new (id uuid, owner_business_id uuid not null references public.businesses(id) on delete cascade)"
G "$NONE" "nor one that names two businesses, each link taking the row along" "create table public.zt_new (id uuid, business_id uuid not null references public.businesses(id) on delete cascade, seen_by_business_id uuid references public.businesses(id) on delete cascade)"
for act in "set null" "no action" "restrict"; do
  G "$MISSED" "a second business under a plain name (other_business, on delete $act) is found" "create table public.zt_new (id uuid, business_id uuid not null references public.businesses(id) on delete cascade, other_business uuid references public.businesses(id) on delete $act)"; done
G "$MISSED" "a business_id with no link beside a link that may be empty is found" "create table public.zt_new (id uuid, business_id uuid, owner_id uuid references public.businesses(id) on delete cascade)"
G "$MISSED" "a list of businesses is found" "create table public.zt_new (id uuid, business_id uuid not null references public.businesses(id) on delete cascade, shared_business_ids uuid[])"
G "$NONE" "one that always goes with a customer, its business_id in the same link, needs nothing" "create table public.zt_new (id uuid, business_id uuid not null, customer_id uuid not null, foreign key (business_id, customer_id) references public.customers(business_id, id) on delete cascade)"
G "$MISSED" "but a second business beside that is found" "create table public.zt_new (id uuid, business_id uuid not null, customer_id uuid not null, partner uuid references public.businesses(id) on delete set null, foreign key (business_id, customer_id) references public.customers(business_id, id) on delete cascade)"
r=$(comm -3 <(f "select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relispartition and c.relname <> 'businesses' and c.relname::text not in (select tbl from zpf.tables)" | sort) <(sed -e 's/#.*//' -e 's/|.*//' -e 's/[[:space:]]//g' "$HERE/platform_tables.txt" | grep -v '^$' | sort) | tr -d '\t' | grep -vxF -f <(grep -E '\| not before sql/zella_[a-z0-9_]+\.sql *$' "$HERE/platform_tables.txt" | sed 's/ *|.*//') | tr '\n' ' ')
[ -z "$r" ] && ok "every other table is named, with a reason, in platform_tables.txt" || bad "say in platform_tables.txt why these hold no business's data, or remove them there: $r"
r=$(sed -e 's/#.*//' "$HERE/platform_tables.txt" | grep -v '^ *$' | awk -F'|' 'NF < 2 || length($2) < 12 {print $1}'); [ -z "$r" ] && ok "each with a reason" || bad "no reason: $r"
[ "$(f "select string_agg(id, ' ' order by id) from storage.buckets" | tail -1)" = "brand-assets business-documents business-exports record-files voice-samples" ] && ok "every storage bucket is known: three are cleared, export files go with their export (D-229), voice samples are the platform's" || bad "a new bucket: decide what a purge does with it: $(f "select string_agg(id, ' ' order by id) from storage.buckets" | tail -1)"
[ "$(f "select string_agg(c.relname || '.' || a.attname, ' ' order by c.relname::text collate \"C\") from pg_attribute a join pg_class c on c.oid = a.attrelid where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not a.attisdropped and a.attname ~ '(vault|secret_name|token_secret|secret_id)'" | tail -1)" = "business_email_senders.mailbox_secret_name calendar_connections.vault_secret_name meta_connections.token_secret" ] && ok "every column that names a saved secret is known" || bad "a new column names a vault secret: $(f "select string_agg(c.relname || '.' || a.attname, ' ' order by c.relname::text collate \"C\") from pg_attribute a join pg_class c on c.oid = a.attrelid where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not a.attisdropped and a.attname ~ '(vault|secret_name|token_secret|secret_id)'" | tail -1)"
r=$(f "select string_agg(tbl, ' ') from public.zella_business_purge_rules() where length(reason) < 15 or rule not in ('delete', 'keep', 'owner', 'blocks') or (rule in ('delete', 'blocks') and match is null) or (rule = 'blocks' and code is null)" | tail -1); [ -z "$r" ] && ok "every rule is complete" || bad "rules: $r"

# --- rollback and drift, on the copy without rows
q "update public.data_retention_policies set legal_status = legal_status; set session_replication_role = replica; update public.platform_settings set value = 'true'::jsonb where key = 'retention_purge_enabled'" > /dev/null
[ "$("${P[@]}" -f "$RB" 2>&1 | code)" = ROLLBACK_BLOCKED ] && ok "the rollback waits while the purge switch is on" || bad "rollback with the switch on"
q "set session_replication_role = replica; update public.platform_settings set value = 'false'::jsonb where key = 'retention_purge_enabled'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$S0" ] && ok "the rollback is exact (functions, grants, tables, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback"
D1=$(q "select pg_get_functiondef('public.zella_business_deletion_purge_due()'::regprocedure)")
STUB="create or replace function public.zella_business_deletion_purge_due() returns jsonb language plpgsql security definer set search_path to 'public' as \$x\$ begin return '{}'; end \$x\$"
q "$STUB" > /dev/null; [ "$("${P[@]}" -f "$F" 2>&1 | code)" = VERSION_MISMATCH ] && ok "another version is refused: VERSION_MISMATCH" || bad "drift apply"; q "$D1" > /dev/null
[ "$(q "$SNAP")" = "$S0" ] && ok "a refused apply changes nothing" || bad "refused apply changed something"
q "create table public.zt_new (id uuid, business_id uuid)" > /dev/null; [ "$("${P[@]}" -f "$F" 2>&1 | code)" = PURGE_LIST_INCOMPLETE ] && ok "the file itself refuses a database with an unlisted table" || bad "apply with an unlisted table"; q "drop table public.zt_new" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "re-apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
D2=$(q "select pg_get_functiondef('public.zella_business_deletion_purge_due()'::regprocedure)"); q "$STUB" > /dev/null
[ "$("${P[@]}" -f "$RB" 2>&1 | code)" = ROLLBACK_DRIFT ] && ok "the rollback refuses a changed function: ROLLBACK_DRIFT" || bad "drift rollback"; q "$D2" > /dev/null
q "create table zarch as select * from public.zella_function_archive where migration = 'zella_business_purge_complete'; delete from public.zella_function_archive where migration = 'zella_business_purge_complete'" > /dev/null
[ "$("${P[@]}" -f "$RB" 2>&1 | code)" = ROLLBACK_ARCHIVE ] && ok "and a missing archive: ROLLBACK_ARCHIVE" || bad "archive rollback"
q "insert into public.zella_function_archive select * from zarch; drop table zarch" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$SNAP")" = "$S0" ] && ok "rolls back exactly after all that" || bad "last rollback"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
