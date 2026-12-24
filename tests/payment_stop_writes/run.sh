#!/usr/bin/env bash
# The failed payment stop, part R12b (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-112,
# D-124, D-125, D-132 of 5 Dec 2026), sql/zella_payment_stop_writes.sql: members' writes to the business's data are
# refused with PAYMENT_REQUIRED while the business is stopped and payment_stop_live is on; a dry run only while off.
# Checks: before (a stopped business's member writes freely); refuses repeatable read; applies, twice; every table with
# business_id is listed exactly once, every guarded table has the trigger and no other table has it; while off: nothing
# refused, each write counted as a dry run; while on: every guarded table refuses a member of the stopped business
# (each table, one by one), no exempt table does, and the same writes by a member of another business are never refused;
# through row security as the app does: a customer change, a new appointment, a removed blocked time refused; opt-out
# fields allowed (NN-8), a mixed change refused; the server key (AI receptionist, webhooks, workers) and a Zella Voice
# admin never refused; a write a trigger makes for an allowed write is never refused; consent and data erasure
# functions allowed; taking a member off the team and one's own availability allowed, an invitation refused (D-132);
# paying ends it at once; rollback (twice), R12a's rollback refuses while the guard exists, applies again; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
# PSW_STATE=8dec (below) does the same on production's state since 8 Dec 2026.
# PSW_STATE=727 runs every check, the per-business sweeps included, on production's state since 7 Dec 2026: #678, #725 and
# #727 (sql/zella_contact_key.sql, sql/zella_sms_stop_line.sql, with a fake vault secret), whose list payment_stop_tables
# and its row already exist; the rollback must then keep #727's list and row (owner decision D-258; reviews of #735).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr12_paywrites_$$}
# the database: a run-unique name by default; one that already exists is refused, never rebuilt (QA-1; a fixed default
# once let a run rebuild another's database). Only the very database this run made (its OID) is dropped on exit, as in
# tests/security/run.sh (MADE, dropmade)
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_payment_stop_writes   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
PSQLD=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -d postgres)
dboid() { "${PSQLD[@]}" -c "select oid from pg_database where datname = '$1'"; }
o=$(dboid "$DB") || { echo "FAIL could not check whether $DB exists"; exit 1; }
[ -z "$o" ] || { echo "REFUSED: $DB already exists; this suite builds only a database it creates (default zr12_paywrites_<pid>)" >&2; exit 1; }
declare -A MADE=()
dropmade() { local o rec=${MADE[$1]:-}
  [[ "$rec" =~ ^[0-9]+$ ]] || { echo "FAIL cleanup: $1 has no recorded OID; drop it by this exact name if it is this run's"; return 1; }
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name"; return 1; }
  if [ -n "$o" ] && [ "$o" = "$rec" ]; then
    "${PSQLD[@]}" -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
    o=$(dboid "$1"); [ -z "$o" ] || { echo "FAIL cleanup: $1 could not be confirmed gone; drop it by this exact name"; return 1; }
  fi
  unset "MADE[$1]"; }
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
export ZLIVE_PENDING="${ZLIVE_PENDING-zella_payment_stop_call_attempts}"   # found by this suite, 23 Dec 2026; empty: production as it is
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate zella_payment_stop
o=$(dboid "$DB"); [[ "$o" =~ ^[0-9]+$ ]] && MADE[$DB]=$o || { echo "FAIL $DB was built but its OID could not be read; drop it by this exact name"; exit 1; }
F="$REPO/sql/zella_payment_stop_writes.sql"; RB="$REPO/sql/rollback/zella_payment_stop_writes_rollback.sql"
# the guarded tables: 89 when the file was written, and 14 of the 45 tables made since that hold business data (deploy
# queue repair, 15 Dec 2026: the file decides each of them; production now is this suite's base)
NG=103
ROW727="zella_sms_stop_line_days:false:written by the server, or a record of another write"
if ! zown_now && [ "${PSW_STATE:-}" = 727 ]; then   # applied after live switches (main's live switches doesn't take #727's version yet)
  for f in zella_message_caller_match zella_callback_customer; do [[ "$IN_BUILD" == *" $f "* ]] && continue; "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "state 727: $f"; finish; exit 1; }; done
  q "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
  for f in zella_contact_key zella_sms_stop_line; do [[ "$IN_BUILD" == *" $f "* ]] && continue; "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "state 727: $f"; finish; exit 1; }; done
  [ "$(q "select string_agg(table_name || ':' || guarded || ':' || why, ',') from public.payment_stop_tables")" = "$ROW727" ] \
    && ok "state 727: #727's list with its one row, before this file" || { bad "state 727 base"; finish; exit 1; }
fi
# PSW_STATE=8dec: production's state since 8 Dec 2026 as main's sql/MANIFEST may not list it yet: the 8 Dec files that
# made tables with business_id (inbound_sms_routes, auto_reload_cap_overrides, concurrent_call_limit_reasons,
# billing_checkout_holds, zella_customer_merges) applied first. Each is safe to run twice, so on a manifest that already
# lists them nothing changes. The file must decide each of those tables and apply
if ! zown_now && [ "${PSW_STATE:-}" = 8dec ]; then
  for f in zella_rollback_approvals zella_shared_number_stop zella_auto_reload_cap_max zella_calls_at_same_time zella_checkout_never_sent zella_merge_ledger; do
    [[ "$IN_BUILD" == *" $f "* ]] && continue   # applied since: the build holds it
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "state 8dec: $f"; finish; exit 1; }
  done
  [ "$(q "select count(*) from unnest(array['inbound_sms_routes','auto_reload_cap_overrides','concurrent_call_limit_reasons','billing_checkout_holds','zella_customer_merges']) t where to_regclass('public.' || t) is not null")" = 5 ] \
    && ok "state 8dec: the five tables of the 8 Dec deploy exist before this file" || { bad "state 8dec base"; finish; exit 1; }
fi
# PSW_STATE=20dec: production's state since 20 Dec 2026 (#746): the per-business AI model and the recording opt outs,
# whose files come later in the deploy order but are on production, applied first; the file must decide both tables
if ! zown_now && [ "${PSW_STATE:-}" = 20dec ]; then
  # each only while its table is missing: since 20 Dec 2026 both are in sql/MANIFEST (applied on production), so the base
  # already has them and running either again is rightly refused by its own version guard
  for ft in zella_recording_per_plan:call_recording_optouts zella_business_ai_model:business_ai_models; do
    f=${ft%%:*}; t=${ft#*:}
    [ "$(q "select to_regclass('public.$t') is null")" = t ] || continue
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "state 20dec: $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
  done
  [ "$(q "select count(*) from unnest(array['business_messaging_profiles','texting_registration_details','business_ai_models','call_recording_optouts']) t where to_regclass('public.' || t) is not null")" = 4 ] \
    && ok "state 20dec: the four tables of #746 exist before this file" || { bad "state 20dec base"; finish; exit 1; }
fi
trg() { q "select count(*) from pg_trigger where tgname = 'zella_payment_stop_guard' and not tgisinternal"; }
MA=${U}8; MB=${U}9
q "insert into auth.users (id, email, invited_at) values ('$MA', 'a@aiphone.test', now()), ('$MB', 'b@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MA', 'owner', 'active'), ('$B', '$MB', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null)" > /dev/null || { bad fixtures; finish; exit 1; }
claims() { printf "set request.jwt.claims to '{\"sub\": \"%s\", \"role\": \"%s\"}'" "$1" "${2:-authenticated}"; }
# as a member, the way a function the app calls writes (row security not in play)
mem() { "${P[@]}" -c "set client_min_messages = warning" -c "$(claims "$1")" -c "$2" 2>&1 | grep -v -E '^(DETAIL|HINT|CONTEXT|LINE|QUERY| )' | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^$' | tail -1; }
# as a member through the API role and row security, the way the app's direct table writes run
app() { "${P[@]}" -c "set client_min_messages = warning" -c "$(claims "$1")" -c "set role authenticated" -c "$2" 2>&1 | grep -v -E '^(DETAIL|HINT|CONTEXT|LINE|QUERY| )' | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^$' | tail -1; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
writes() { q "select coalesce((select (counts #>> '{$1,writes}') from public.payment_stop_events where business_id = '$A'), '0')"; }
# every table in a list (guarded true or false): one attempted write each as a member of business $2; prints the
# tables whose answer was (want=refused) not PAYMENT_REQUIRED, or (want=allowed) PAYMENT_REQUIRED. Nothing is kept.
sweep() { "${P[@]}" -c "set client_min_messages = warning" -c "$(claims "$3")" -c "do \$\$
declare t text; e text; bad text[] := '{}'; wrong boolean;
begin
  for t in select table_name from public.payment_stop_tables where guarded = $1 order by 1 loop
    begin
      if t = 'businesses' then update public.businesses set name = name where id = '$2';
      else execute format('insert into public.%I (business_id) values (%L)', t, '$2'); end if;
      raise exception 'WROTE';
    exception when others then e := sqlerrm; end;
    -- refused: PAYMENT_REQUIRED, or for the four tables whose own earlier check refuses this bare row first (the
    -- tenant mismatch triggers, an empty knowledge title) that refusal, never a write; allowed: never PAYMENT_REQUIRED
    wrong := case when '$4' = 'refused' then e = 'WROTE' or (e <> 'PAYMENT_REQUIRED'
              and not (t in ('ai_agent_configs', 'conversation_messages', 'integration_secrets') and e like 'TENANT_MISMATCH%')
              and not (t = 'knowledge_items' and e = 'KNOWLEDGE_TITLE_EMPTY'))
            else e = 'PAYMENT_REQUIRED' end;
    if wrong then bad := bad || (t || '=' || left(e, 40)); end if;
  end loop;
  -- a warning, so client_min_messages = warning above still shows it (a notice was hidden, so every sweep read as
  -- empty and passed whatever happened: found in the tenant pass on #676); OK: marks a sweep that ran to the end
  raise warning 'BAD:%', coalesce(nullif(array_to_string(bad, ','), ''), 'OK');
end \$\$" 2>&1 | grep -o 'BAD:.*' | sed 's/^BAD://' | sed 's/^OK$//' | { read -r l || l='SWEEP_DID_NOT_RUN'; echo "$l"; }; }
CU=ca000000-0000-0000-0000-0000000002a1; BT=ca000000-0000-0000-0000-0000000002a2
q "insert into public.customers (id, business_id, first_name, phone) values ('$CU', '$A', 'Pat', '+15125550301');
   insert into public.blocked_times (id, business_id, title, start_time, end_time) values ('$BT', '$A', 'Lunch', now() + interval '1 day', now() + interval '1 day 1 hour')" > /dev/null || bad "seed"

if ! zown_now; then
[ "$(app "$MA" "update public.customers set notes = 'before' where id = '$CU'")" = "" ] && ok "before: a stopped business's member changes a customer freely" || bad "before"
# the list as it is before this file: production has #727's (sql/zella_sms_stop_line.sql, applied 7 Dec 2026) with its
# own row, so the rollback must leave exactly those rows (as PSW_STATE=727 checks); without it, the list must go
LIST0=$(q "select case when to_regclass('public.payment_stop_tables') is null then '' else (select coalesce(string_agg(table_name || ':' || guarded || ':' || why, ',' order by table_name), '') from public.payment_stop_tables) end")
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(trg)" = 0 ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(trg)" = $NG ] && ok "applies: $NG guarded tables" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.zella_payment_stop_guard()'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(trg)" = $NG ] && [ "$(q "select md5(pg_get_functiondef('public.zella_payment_stop_guard()'::regprocedure))")" = "$M1" ] && ok "applies again (one trigger each)" || bad "twice"
else NG=$(trg); fi
if zown_now; then
  # production now: 18 tables were made since the list was. None can be written directly by a member (checked here), and
  # no function lets a member write one that a pause should refuse: paying a renewal and asking for help stay open
  # (D-132, D-218), the rest are the server's. The list itself is out of date all the same: this file's apply would
  # refuse them undecided. A table beyond these, or one a member can write, fails
  UNDECIDED="ai_text_replies,audit_logs_pre_partition,automation_runs_pre_partition,backup_20261104_records,backup_20261104_types,billing_checkout_plan_addons,business_ai_texting,notifications_pre_partition,payment_stop_notices,renewal_change_invoices,renewal_checkouts,renewal_link_notices,renewal_upgrade_quotes,signup_applications,signup_checkouts,signup_provision_jobs,support_chat_messages,support_chats"
  U_NOW=$(q "select coalesce(string_agg(coalesce(x.t, l.table_name), ',' order by coalesce(x.t, l.table_name) collate \"C\"), '') from (select c.relname::text t from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','p') and not c.relispartition and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'business_id' and not a.attisdropped) union select 'businesses') x full join public.payment_stop_tables l on l.table_name = x.t where x.t is null or l.table_name is null")
  U_WRITE=$(q "select coalesce(string_agg(t, ','), 'none') from unnest(string_to_array('$U_NOW', ',')) t where has_table_privilege('authenticated', 'public.' || t, 'insert, update, delete') or has_any_column_privilege('authenticated', 'public.' || t, 'insert, update')")
  [ "$U_NOW" = "$UNDECIDED" ] && [ "$U_WRITE" = none ] && ok "production now: only the 18 tables known to be missing from the list are, and no member can write one directly" || bad "list now: $U_NOW; writable: $U_WRITE"
else
[ "$(q "select count(*) from (select c.relname::text t from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','p') and not c.relispartition and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'business_id' and not a.attisdropped) union select 'businesses') x full join public.payment_stop_tables l on l.table_name = x.t where x.t is null or l.table_name is null")" = 0 ] \
  && ok "every table with a business's rows is listed exactly once (178)" || bad "list"
fi
[ "$(q "select count(*) from public.payment_stop_tables l where l.guarded <> exists (select 1 from pg_trigger t where t.tgrelid = ('public.' || l.table_name)::regclass and t.tgname = 'zella_payment_stop_guard' and t.tgenabled = 'O' and (t.tgtype & 31) = 31)")" = 0 ] \
  && ok "each guarded table has the trigger (before, each row, insert, update and delete); no other table has it" || bad "triggers"
if ! zown_now; then
"${P[@]}" -c "alter table public.calls add column zz int" > /dev/null; q "create table public.zz_new (id int, business_id uuid)" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*zz_new* ]] && ok "a new table with business_id that isn't decided stops the file" || bad "new table"
q "drop table public.zz_new; alter table public.calls drop column zz" > /dev/null
fi

# switch off: a dry run only (D-125)
switch false
[ "$(app "$MA" "update public.customers set notes = 'off' where id = '$CU'")" = "" ] && [ "$(writes dry_run)" = 1 ] && ok "while off: the member's change goes through, counted as a dry run" || bad "off $(writes dry_run)"
[ "$(sweep true "$A" "$MA" allowed)" = "" ] && ok "while off: no guarded table refuses" || bad "off sweep"

# switch on
switch true
R=$(sweep true "$A" "$MA" refused); [ "$R" = "" ] && ok "while on: each of the $NG guarded tables refuses a member of the stopped business with PAYMENT_REQUIRED" || bad "guarded not refused: $R"
R=$(sweep false "$A" "$MA" allowed); [ "$R" = "" ] && ok "no table outside the list refuses (opt-outs, billing, notices, duties, records)" || bad "exempt refused: $R"
R=$(sweep true "$B" "$MB" allowed); [ "$R" = "" ] && ok "another business's member is never refused (other businesses untouched)" || bad "B refused: $R"
[ "$(app "$MA" "update public.customers set notes = 'on' where id = '$CU'")" = PAYMENT_REQUIRED ] && ok "through row security: a customer change is refused" || bad "app customer"
# tenant isolation pass on #676 (TEN-3, NN-1, SEC-14): a member of another business who names the stopped business's id
# gets row security's refusal, never PAYMENT_REQUIRED, so the guard can't tell anyone whether a business is stopped; the
# stopped business's record is not touched. Every guarded table is tried, directly and through row security.
W0=$(q "select coalesce((select counts::text from public.payment_stop_events where business_id = '$A'), '')")
R=$(sweep true "$A" "$MB" allowed); [ "$R" = "" ] && ok "a non-member naming the stopped business is never answered PAYMENT_REQUIRED, on any guarded table" || bad "oracle (direct): $R"
R=$(app "$MB" "insert into public.customers (business_id, first_name, phone) values ('$A', 'Probe', '+15125550399')")
[[ "$R" != *PAYMENT_REQUIRED* && "$R" == *row-level\ security* ]] && [ "$(q "select coalesce((select counts::text from public.payment_stop_events where business_id = '$A'), '')")" = "$W0" ] \
  && ok "through row security: the non-member gets the row security refusal and the stopped business's record is unchanged" || bad "oracle (app): $R"
# CodeAnt on #676 (P1): an update that moves a row into the stopped business is checked against that business too: a
# member of both businesses can't move B's blocked time into stopped A; a member of B only gets row security's refusal
MAB=ca000000-0000-0000-0000-0000000002b1; BTB=ca000000-0000-0000-0000-0000000002b2
q "insert into auth.users (id, email, invited_at) values ('$MAB', 'ab@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MAB', 'admin', 'active'), ('$B', '$MAB', 'admin', 'active');   -- admins: a business has one active owner (sql/zella_one_active_owner.sql)
   insert into public.blocked_times (id, business_id, title, start_time, end_time) values ('$BTB', '$B', 'B lunch', now() + interval '1 day', now() + interval '1 day 1 hour')" > /dev/null || bad "move seed"
R=$(app "$MAB" "update public.blocked_times set business_id = '$A' where id = '$BTB'")
[ "$R" = PAYMENT_REQUIRED ] && [ "$(q "select business_id from public.blocked_times where id = '$BTB'")" = "$B" ] \
  && ok "a member of both businesses can't move a row into the stopped one (the destination is checked)" || bad "move into stopped: $R"
R=$(app "$MB" "update public.blocked_times set business_id = '$A' where id = '$BTB'")
[[ "$R" != *PAYMENT_REQUIRED* ]] && [ "$(q "select business_id from public.blocked_times where id = '$BTB'")" = "$B" ] \
  && ok "a member of B only moving it to A gets row security's answer, never PAYMENT_REQUIRED" || bad "move non-member: $R"
[ "$(app "$MA" "insert into public.appointments (business_id, customer_id, start_time, end_time) values ('$A', '$CU', now() + interval '2 days', now() + interval '2 days 1 hour')")" = PAYMENT_REQUIRED ] && ok "a new appointment is refused" || bad "app appointment"
[ "$(app "$MA" "delete from public.blocked_times where id = '$BT'")" = PAYMENT_REQUIRED ] && [ "$(q "select count(*) from public.blocked_times where id = '$BT'")" = 1 ] && ok "a delete is refused, the row kept" || bad "app delete"
[ "$(q "select notes from public.customers where id = '$CU'")" = off ] && ok "nothing refused was saved" || bad "saved"
[ "$(app "$MA" "update public.customers set do_not_sms = true, do_not_call = true, updated_at = now() where id = '$CU'")" = "" ] && [ "$(q "select do_not_sms and do_not_call from public.customers where id = '$CU'")" = t ] \
  && ok "an opt-out is always recorded (NN-8)" || bad "opt-out"
[ "$(app "$MA" "update public.customers set do_not_email = true, notes = 'sneak' where id = '$CU'")" = PAYMENT_REQUIRED ] && ok "an opt-out mixed with another change is refused" || bad "mixed"
# CodeAnt on #676 (P1): the opt-out exception only makes contact more restricted; clearing an opt-out while stopped
# is refused like any other change (NN-8, COM-1: an opt-in needs the consent flow)
[ "$(app "$MA" "update public.customers set do_not_sms = false, updated_at = now() where id = '$CU'")" = PAYMENT_REQUIRED ] && [ "$(q "select do_not_sms from public.customers where id = '$CU'")" = t ] \
  && ok "clearing an opt-out while stopped is refused, the opt-out kept" || bad "opt-out cleared: $(q "select do_not_sms from public.customers where id = '$CU'")"
q "update public.customers set email_suppressed_at = now() - interval '1 day', email_suppressed_reason = 'bounce' where id = '$CU'" > /dev/null || bad "suppress seed"
[ "$(app "$MA" "update public.customers set email_suppressed_at = null, email_suppressed_reason = null where id = '$CU'")" = PAYMENT_REQUIRED ] && [ "$(q "select email_suppressed_at is not null from public.customers where id = '$CU'")" = t ] \
  && ok "lifting an email suppression while stopped is refused, the suppression kept" || bad "suppression lifted"
[ "$(app "$MA" "update public.customers set email_suppressed_reason = 'changed' where id = '$CU'")" = PAYMENT_REQUIRED ] && ok "rewording a suppression's reason while stopped is refused" || bad "reason reworded"
[ "$(srv "update public.customers set notes = 'server' where id = '$CU'")" = "" ] && ok "the server key (AI receptionist, webhooks, workers) is never refused" || bad "server"
[ "$(mem "${U}3" "update public.customers set notes = 'admin' where id = '$CU'")" = "" ] && ok "a Zella Voice admin is never refused" || bad "admin"
[ "$(mem "$MA" "update public.customers set notes = 'x' where id = '$CU'" | head -1)" = PAYMENT_REQUIRED ] && [ "$(mem "" "update public.customers set notes = 'anon' where id = '$CU'")" = "" ] \
  && ok "a session with no person (the server) is never refused" || bad "no person"
q "create function public.zz_side() returns trigger language plpgsql security definer set search_path = public as \$\$ begin update public.customers set notes = 'side' where id = '$CU'; return new; end \$\$;
   create trigger zz_side after insert on public.contact_consents for each row execute function public.zz_side()" > /dev/null
R=$(mem "$MA" "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('$A', '$CU', 'sms', 'transactional', 'opted_out', 'staff')")
[ "$(q "select notes from public.customers where id = '$CU'")" = side ] && ok "a write a trigger makes for an allowed write is never refused" || bad "side: $R"
q "drop trigger zz_side on public.contact_consents; drop function public.zz_side()" > /dev/null
# zella_erase_customer itself fails on production's schema today (it sets customers.qualification to null, which is
# not null; reported separately), so this proves only that the guard lets its writes through: the error, if any, is
# never PAYMENT_REQUIRED
R=$("${P[@]}" -c "$(claims "$MA")" -c "select public.zella_erase_customer('$A', '$CU')" 2>&1); R=$(grep -m1 '^ERROR' <<< "$R" || echo none)
[[ "$R" != *PAYMENT_REQUIRED* ]] && ok "the erasure function for a data request is not refused by the guard (PRV-5); its own answer: $R" || bad "erase refused"
[ "$(mem "$MA" "update public.business_members set accepts_work = false where user_id = '$MA'")" = "" ] && ok "a person's own availability is allowed (own profile)" || bad "own"
q "insert into auth.users (id, email, invited_at) values ('${U}a', 'c@aiphone.test', now()); insert into public.business_members (business_id, user_id, role, status) values ('$A', '${U}a', 'staff', 'active')" > /dev/null
[ "$(mem "$MA" "update public.business_members set role = 'admin' where user_id = '${U}a'")" = PAYMENT_REQUIRED ] && ok "a role change is refused" || bad "role"
[ "$(mem "$MA" "update public.business_members set status = 'suspended' where user_id = '${U}a'")" = "" ] && ok "taking a member off the team is allowed (D-132, security)" || bad "deactivate: $(q "select status from public.business_members where user_id = '${U}a'")"
[ "$(mem "$MA" "update public.business_members set status = 'active' where user_id = '${U}a'")" = PAYMENT_REQUIRED ] && ok "putting them back is refused" || bad "reactivate"
# CodeAnt on #676 (P1): the app's own offboarding (zella_offboard_member: suspend, accepts_work off, open work released)
# completes while stopped (D-124, D-132), and nothing else rides on that exemption
q "insert into auth.users (id, email, invited_at) values ('${U}b', 'd@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status, accepts_work) values ('$A', '${U}b', 'staff', 'active', true);
   update public.customers set assigned_to = '${U}b' where id = '$CU'" > /dev/null || bad "offboard seed"
R=$(mem "$MA" "select public.zella_offboard_member('$A', '${U}b', null)")
[[ "$R" != *PAYMENT_REQUIRED* ]] && [ "$(q "select status || '|' || accepts_work::text from public.business_members where business_id = '$A' and user_id = '${U}b'")" = "suspended|false" ] \
  && [ "$(q "select coalesce(assigned_to::text, 'none') from public.customers where id = '$CU'")" = none ] \
  && ok "offboarding a member completes while stopped (D-124): suspended, no new work, open work released" || bad "offboard: $R"
[ "$(mem "$MA" "update public.customers set notes = 'after offboarding' where id = '$CU'")" = PAYMENT_REQUIRED ] && ok "other writes are still refused after offboarding" || bad "after offboard"
# D-132: a paused business can still open and answer a support request
q "insert into public.profiles (id) values ('$MA') on conflict do nothing" > /dev/null || bad "profile seed"   # tickets name their author's profile
R=$(mem "$MA" "select public.zella_business_request('$A', 'support', 'Help please', 'We are paused and need help')")
[[ "$R" =~ ^[0-9a-f-]{36}$ ]] && [ "$(mem "$MA" "select public.zella_business_ticket_reply('$R', 'More detail', null) ->> 'message_id' is not null")" = t ] \
  && ok "a paused business opens a support request and replies to it (D-132)" || bad "support: $R"
[ "$(mem "$MA" "insert into public.business_invitations (business_id, email, role) values ('$A', 'new@aiphone.test', 'staff')")" = PAYMENT_REQUIRED ] && ok "an invitation is refused (D-132)" || bad "invite"

# Owner decisions of 5 Dec 2026 for a paused business (D-124, D-132; scratchpad paused-screens G2, G3, Q3, Q4)
# taking access away stays allowed: cancelling a pending invitation, disconnecting a calendar
INV=ca000000-0000-0000-0000-0000000002c1
E=$(q "insert into public.business_invitations (id, business_id, email, owner_name, invited_by, role) values ('$INV', '$A', 'pending@aiphone.test', 'Pat', '$MA', 'staff')" 2>&1) || bad "inv seed: $E"
R=$(mem "$MA" "select public.zella_cancel_invitation('$INV')")
[[ "$R" != *PAYMENT_REQUIRED* ]] && [ "$(q "select status from public.business_invitations where id = '$INV'")" != pending ] && ok "cancelling a pending invitation is allowed while stopped" || bad "cancel invitation: $R"
E=$(q "insert into public.calendar_connections (business_id, provider, status) values ('$A', 'google', 'active')" 2>&1) || bad "calendar seed: $E"
R=$(mem "$MA" "select public.zella_calendar_disconnect('$A')")
[[ "$R" != *PAYMENT_REQUIRED* ]] && [ "$(q "select count(*) from public.calendar_connections where business_id = '$A' and status = 'active'")" = 0 ] && ok "disconnecting a calendar is allowed while stopped" || bad "calendar disconnect: $R"
[ "$(mem "$MA" "insert into public.calendar_connections (business_id, provider, status) values ('$A', 'google', 'active')")" = PAYMENT_REQUIRED ] && ok "connecting a calendar is still refused" || bad "calendar connect"
# the fallback number: one narrow function, the business's owners only (D-213), the number only
E=$(q "insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('ca000000-0000-0000-0000-0000000002d1', '$A', 'Main', 'receptionist', true) on conflict do nothing;
   insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('ca000000-0000-0000-0000-0000000002d1', '$A', '{\"transfer_enabled\": true}'::jsonb)" 2>&1) || bad "agent seed: $E"
R=$(mem "$MA" "select public.zella_owner_set_fallback_number('$A', '(512) 555-0123') ->> 'fallback_number'")
FB=$(q "select escalation_rules ->> 'fallback_number' from public.ai_agent_configs c join public.ai_agents a on a.id = c.agent_id where a.business_id = '$A' and a.is_default")
[ "$FB" = "+15125550123" ] && [ "$(q "select escalation_rules ->> 'transfer_enabled' from public.ai_agent_configs c join public.ai_agents a on a.id = c.agent_id where a.business_id = '$A' and a.is_default")" = true ] \
  && ok "an owner changes the fallback number while stopped (only that number)" || bad "fallback: $R / $FB"
[ "$(mem "${U}a" "select public.zella_owner_set_fallback_number('$A', '+15125550124')")" = NOT_ALLOWED ] && ok "a staff member can't change the fallback number" || bad "fallback staff"
# main on #676 (D-213): the business owner only; an active admin is refused too
q "insert into auth.users (id, email, invited_at) values ('ca000000-0000-0000-0000-0000000002f9', 'admin@aiphone.test', now()); insert into public.business_members (business_id, user_id, role, status) values ('$A', 'ca000000-0000-0000-0000-0000000002f9', 'admin', 'active')" > /dev/null || bad "admin seed"
[ "$(mem "ca000000-0000-0000-0000-0000000002f9" "select public.zella_owner_set_fallback_number('$A', '+15125550126')")" = NOT_ALLOWED ] && [ "$(q "select escalation_rules ->> 'fallback_number' from public.ai_agent_configs c join public.ai_agents a on a.id = c.agent_id where a.business_id = '$A' and a.is_default")" = "+15125550123" ] \
  && ok "an admin can't change the fallback number (D-213: the owner only)" || bad "fallback admin"
q "update public.business_members set status = 'active' where user_id = '${U}a'" > /dev/null
[ "$(mem "${U}a" "select public.zella_owner_set_fallback_number('$A', '+15125550127')")" = NOT_ALLOWED ] && ok "an active staff member can't change the fallback number" || bad "fallback active staff"
[ "$(mem "$MB" "select public.zella_owner_set_fallback_number('$A', '+15125550125')")" = NOT_ALLOWED ] && ok "another business's owner can't change it (TEN-3)" || bad "fallback cross"
[ "$(mem "$MA" "select public.zella_owner_set_fallback_number('$A', 'not a number')")" = INVALID_FALLBACK_NUMBER ] && ok "a fallback that isn't a phone number is refused" || bad "fallback invalid"
[ "$(mem "$MA" "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"transfer_enabled\": false}'::jsonb where agent_id = 'ca000000-0000-0000-0000-0000000002d1'")" = PAYMENT_REQUIRED ] && ok "other receptionist settings are still refused" || bad "agent other"
# an invitation sent before the stop can still be accepted (they join, and their writes are refused like everyone's),
# through the app's staff acceptance, called as the app's role (authenticated), so its execute grant is part of the check (production's zella_accept_my_invitations takes owner invitations only since)
IU=ca000000-0000-0000-0000-0000000002e1; INV2=ca000000-0000-0000-0000-0000000002e2
SID=ca000000-0000-0000-0000-0000000002e3
E=$(q "insert into auth.users (id, email, invited_at, email_confirmed_at) values ('$IU', 'joiner@aiphone.test', now(), now());
   insert into auth.sessions (id, user_id) values ('$SID', '$IU');
   insert into auth.identities (user_id, provider, email, identity_data) values ('$IU', 'email', 'joiner@aiphone.test', '{\"email\": \"joiner@aiphone.test\", \"email_verified\": true}'::jsonb);
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$IU', 'staff', 'invited');
   insert into public.business_invitations (id, business_id, email, owner_name, invited_by, role, status, auth_user_id) values ('$INV2', '$A', 'joiner@aiphone.test', 'Pat', '$MA', 'staff', 'sent', '$IU')" 2>&1) || bad "accept seed: $E"
R=$("${P[@]}" -c "set client_min_messages = warning" -c "$(printf "set request.jwt.claims to '{\"sub\": \"%s\", \"role\": \"authenticated\", \"email\": \"joiner@aiphone.test\", \"session_id\": \"%s\", \"amr\": [{\"method\": \"otp\"}]}'" "$IU" "$SID")" -c "set role authenticated" -c "select public.zella_accept_staff_invitations_v2() ->> 'accepted'" 2>&1 | tail -1)
[ "$(q "select status from public.business_members where business_id = '$A' and user_id = '$IU'")" = active ] && [ "$(mem "$IU" "update public.customers set notes = 'joiner' where id = '$CU'")" = PAYMENT_REQUIRED ] \
  && ok "an invitation sent before the stop is accepted; the new member's writes are refused like everyone's" || bad "accept: $R / $(q "select coalesce(status, 'none') from public.business_members where business_id = '$A' and user_id = '$IU'")"
# CodeAnt on #676 (P2): the same through the function the app calls today (BusinessAuth.jsx:
# zella_accept_staff_invitations_v2), for a person not yet a member: they join and the invitation is accepted
IU2=ca000000-0000-0000-0000-0000000002e4; INVV=ca000000-0000-0000-0000-0000000002e5; SID2=ca000000-0000-0000-0000-0000000002e6
E=$(q "insert into auth.users (id, email, invited_at, email_confirmed_at) values ('$IU2', 'joiner2@aiphone.test', now(), now());
   insert into auth.sessions (id, user_id) values ('$SID2', '$IU2');
   insert into auth.identities (user_id, provider, email, identity_data) values ('$IU2', 'email', 'joiner2@aiphone.test', '{\"email\": \"joiner2@aiphone.test\", \"email_verified\": true}'::jsonb);
   insert into public.business_invitations (id, business_id, email, owner_name, invited_by, role, status, auth_user_id) values ('$INVV', '$A', 'joiner2@aiphone.test', 'Sam', '$MA', 'staff', 'sent', '$IU2')" 2>&1) || bad "v2 seed: $E"
R=$("${P[@]}" -c "set client_min_messages = warning" -c "$(printf "set request.jwt.claims to '{\"sub\": \"%s\", \"role\": \"authenticated\", \"email\": \"joiner2@aiphone.test\", \"session_id\": \"%s\", \"amr\": [{\"method\": \"otp\"}]}'" "$IU2" "$SID2")" -c "set role authenticated" -c "select public.zella_accept_staff_invitations_v2()" 2>&1 | tail -1)
[ "$(q "select status from public.business_members where business_id = '$A' and user_id = '$IU2'")" = active ] && [ "$(q "select status from public.business_invitations where id = '$INVV'")" = accepted ] \
  && [ "$(mem "$IU2" "update public.customers set notes = 'joiner2' where id = '$CU'")" = PAYMENT_REQUIRED ] \
  && ok "through zella_accept_staff_invitations_v2 (the app's call) too: joined, invitation accepted, their writes refused" || bad "v2 accept: $R / $(q "select coalesce((select status from public.business_members where business_id = '$A' and user_id = '$IU2'), 'none') || '|' || (select status from public.business_invitations where id = '$INVV')")"
# sending an invitation again (staff-invite, the server key) is refused while stopped; another business is not affected
q "update public.platform_settings set value = 'true'::jsonb where key = 'auth_invite_emails_live'" > /dev/null
INV3=ca000000-0000-0000-0000-0000000002f1; INV4=ca000000-0000-0000-0000-0000000002f2
E=$(q "insert into public.business_invitations (id, business_id, email, owner_name, invited_by, role, status, invited_at) values ('$INV3', '$A', 'again@aiphone.test', 'Pat', '$MA', 'staff', 'failed', now() - interval '1 day'),
   ('$INV4', '$B', 'again-b@aiphone.test', 'Pat', '$MB', 'staff', 'failed', now() - interval '1 day')" 2>&1) || bad "resend seed: $E"
[ "$(srv "select public.zella_staff_invite_resend('$INV3', '$MA', '[]'::jsonb)")" = PAYMENT_REQUIRED ] && [ "$(q "select status from public.business_invitations where id = '$INV3'")" = failed ] \
  && ok "sending an invitation again is refused while stopped, the invitation unchanged (D-132)" || bad "resend: $(srv "select public.zella_staff_invite_resend('$INV3', '$MA', '[]'::jsonb)")"
[ "$(srv "select public.zella_staff_invite_resend('$INV4', '$MB', '[]'::jsonb)")" = ok ] && ok "another business's resend is not affected" || bad "resend B"
# CodeAnt on #676 (P2): staff-invite asks zella_invite_email_gate right before every invitation email, and only then
# finalizes. The gate itself now refuses while the business is stopped, so no email goes out (finalize, after the email,
# was too late); another business's gate answers as before; nothing is recorded as a dry run for the refused one
DR0=$(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'invitation.email_dry_run'")
[ "$(srv "select public.zella_invite_email_gate('$INV3', '$MA')")" = PAYMENT_REQUIRED ] \
  && [ "$(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'invitation.email_dry_run'")" = "$DR0" ] \
  && ok "the invitation email gate refuses while the business is stopped: no email is sent (D-132)" || bad "gate A: $(srv "select public.zella_invite_email_gate('$INV3', '$MA')")"
[ "$(srv "select public.zella_invite_email_gate('$INV4', '$MB') ->> 'live'")" = true ] && ok "another business's email gate answers as before" || bad "gate B"
switch false
[ "$(srv "select public.zella_invite_email_gate('$INV3', '$MA') ->> 'live'")" = true ] && ok "the stop switched off: the gate answers as before (a dry run is only counted)" || bad "gate off"
switch true
# paying ends it at once
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
[ "$(app "$MA" "update public.blocked_times set title = 'Paid' where id = '$BT'")" = "" ] && [ "$(q "select title from public.blocked_times where id = '$BT'")" = Paid ] && [ "$(sweep true "$A" "$MA" allowed)" = "" ] && ok "paid: every guarded table takes writes again at once" || bad "paid"

# CodeAnt on #676 (P2): a guarded write holds the stop switch's lock shared until it commits, so a switch change (the
# live switch functions take it exclusive, zella_live_switch_lock) waits for it, and a write after the change sees it
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
switch false
( "${P[@]}" -c "$(claims "$MA")" -c "set role authenticated" -c "begin" -c "update public.blocked_times set title = 'Held' where id = '$BT'" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 ) &
HOLD=$!
for i in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query like '%pg_sleep(4)%' and pid <> pg_backend_pid()")" = 1 ] && break
  sleep 0.2
done
R=$("${P[@]}" -c "set lock_timeout = '1s'" -c "select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0))" 2>&1)
wait $HOLD
[[ "$R" == *"lock timeout"* ]] && [ "$(q "select title from public.blocked_times where id = '$BT'")" = Held ] \
  && ok "a guarded write in flight holds the switch lock: a switch change waits for it to commit" || bad "no shared switch lock: $R"
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null

if zown_now; then finish; exit; fi   # production now: only what the file does is checked
# rollback
# CodeAnt on #676 (P1): never while the stop is switched on (the guard gone, the switch still on), nor while a request
# to turn it on waits; under the switch's own lock
switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(trg)" = $NG ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rb while on: $(trg)"
switch false
[[ "$("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_rollback.sql" 2>&1)" == *ROLLBACK_IN_USE*zella_payment_stop_guard* ]] && ok "R12a's rollback refuses while the guard exists" || bad "R12a rb"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(trg)" = $NG ] && ok "rollback refuses repeatable read" || bad "rb iso"
# the list: gone, or with #727 (PSW_STATE=727) #727's list with exactly its own row
LISTGONE="to_regclass('public.payment_stop_tables') is null"; WHAT="the list"
[ "${PSW_STATE:-}" = 727 ] && LISTGONE="(select string_agg(table_name || ':' || guarded || ':' || why, ',') from public.payment_stop_tables) = '$ROW727'" && WHAT="its rows (#727's list and row stay)"
[ -n "$LIST0" ] && LISTGONE="(select string_agg(table_name || ':' || guarded || ':' || why, ',' order by table_name) from public.payment_stop_tables) = \$l\$$LIST0\$l\$" && WHAT="its rows (the list that was there before stays, with exactly its rows)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(trg)" = 0 ] && [ "$(q "select $LISTGONE and to_regprocedure('public.zella_payment_stop_guard()') is null")" = t ] && [ "$(q "select md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure))")" = 7bb7a7f7e9a2262a75e0f43209b30f37 ] \
  && ok "rollback removes every trigger, the function and $WHAT, and puts the invitation email gate back exactly" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "rb twice"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
switch true
[ "$(app "$MA" "update public.customers set first_name = 'Sam' where business_id = '$A'")" = "" ] && ok "after the rollback nothing is refused" || bad "after rb"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(trg)" = $NG ] && ok "applies again after the rollback" || bad "reapply"
# the rollback refuses when the archived gate is missing while this file's gate is installed (never left half undone)
switch false
q "update public.zella_function_archive set migration = 'zpl2_hidden' where migration = 'zella_payment_stop_writes'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*archived* ]] && [ "$(trg)" = $NG ] && ok "rollback refuses when the archived gate is missing, changing nothing" || bad "rb archive missing"
q "update public.zella_function_archive set migration = 'zella_payment_stop_writes' where migration = 'zpl2_hidden'" > /dev/null
switch true
# CodeAnt on #676 (P2): a re-run checks each existing trigger (this guard, enabled, before insert, update and delete, each
# row) instead of skipping it: a disabled one, or one pointing elsewhere, stops the file
q "alter table public.blocked_times disable trigger zella_payment_stop_guard" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*blocked_times* ]] && ok "a re-run refuses a disabled guard trigger (it is never counted as installed)" || bad "disabled trigger accepted"
q "alter table public.blocked_times enable trigger zella_payment_stop_guard; drop trigger zella_payment_stop_guard on public.blocked_times;
   create trigger zella_payment_stop_guard before insert on public.blocked_times for each row execute function public.zella_payment_stop_guard()" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*blocked_times* ]] && ok "a re-run refuses a guard trigger on the wrong events" || bad "wrong events accepted"
q "drop trigger zella_payment_stop_guard on public.blocked_times" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(trg)" = $NG ] && ok "a missing trigger is put back by a re-run" || bad "missing not put back"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop_guard()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed guard" || bad "drift apply"
switch false   # the drift check comes after the switch check
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(trg)" = $NG ] && ok "rollback refuses a changed guard, changing nothing" || bad "drift rb"
finish
