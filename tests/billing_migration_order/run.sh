#!/usr/bin/env bash
# The billing chain in the owner's order (owner decisions, 4 Dec 2026, option 2):
#   prerequisites of zella_billing_email_fixes.sql (admin safety, live switches, approvers, the locations files,
#   zella_location_number_billing, zella_email_intents_one_queue), then
#   1. zella_billing_email_fixes      (email wording and dates)
#   2. zella_stripe_embedded_checkout (owner-pay needs it)
#   3. zella_stripe_owner_pay         (card payment at sign-up; on email_fixes' zella_billing_email_invoice_trg and on
#                                      zella_location_number_billing's zella_stripe_on_customer_subscription_updated)
#   3a. zella_extra_line_money_rules  (paid extras; on owner-pay's zella_stripe_on_customer_subscription_updated)
#   4. zella_rollover_minutes_cap
#   5. zella_pack_90_days             (on owner-pay's zella_stripe_on_payment_intent_succeeded)
# zella_money_dates.sql is not part of it (blocked on a separate decision; docs/admin/DEPLOY_ORDER.md).
# Checks: each file applied twice changes nothing (DB-2); the wrong order is refused with nothing changed (DB-3); a re-run
# or rollback of an earlier file over a later one is refused; rollback newest first, every file back to production's
# state exactly (DB-4, NN-10); drift refused; the shared billing chain lock serializes an apply and a rollback that
# overlap, in both orders; behavior: the sign-up payment grants exactly what the chain without pack_90_days grants, its
# invoice email carries owner-pay's invoice id with email_fixes' business-clock date and the payment's lines, and a pack
# bought with the saved card is carried across billing periods to its 90-day end and never used after it.
# Isolated server only (tests/lib/isolated_guard.sh); never production (QA-1). Fake businesses only (SEC-4). No Stripe
# call. Every database it uses has this run's own name: it refuses to start if one already exists or is the template,
# and drops only the ones it created.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
ZOWN_ONLY_BEFORE="it checks the order, the refusals and the rollbacks of five files that are all applied; what they do is checked on production now by the stripe_*, billing_email_fixes and location_number_billing suites"
. "$REPO/tests/lib/own_state.sh" zella_billing_email_fixes
. "$REPO/tests/stripe_pipeline/lib.sh"            # q, as_user, zf_* helpers, the isolated guard
. "$REPO/tests/billing_migration_order/flows.sh"
# the template holds a past state, so it is always this run's own, dropped at the end. ZPG_TEMPLATE names a template of
# production now that other suites share: this suite has no use for it and never builds, changes or drops it (under a
# shared name it once replaced the one other suites copy). It only keeps clear of that name
BASE=${ZT_DB:-zbmo_$$}; SHARED=${ZPG_TEMPLATE:-}; TPL=zbmo_tpl_$$
NAMES=("$BASE" "${BASE}_w" "${BASE}_r" "${BASE}_d" "${BASE}_d2" "${BASE}_op" "${BASE}_x" "${BASE}_u")
CREATED=(); declare -A OIDS=()
passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }
# ownership first, before anything is dropped or disconnected: the names must be test names, none the template, none
# reserved (the lock file per name that tests/lib/build_live.sh takes too, held until this run ends, so neither another
# run nor another suite's build can use a name of this run), none there yet
RLOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$RLOCKS" || exit 1
for d in "${NAMES[@]}"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1
  [ "$d" != "$TPL" ] && [ "$d" != "$SHARED" ] || { echo "REFUSED: $d is the template database (${SHARED:-$TPL}); choose another ZT_DB" >&2; exit 1; }
  exec {rfd}> "$RLOCKS/$d.lock" && flock -n "$rfd" || { echo "REFUSED: database name $d is reserved by another run" >&2; exit 1; }
  [ -z "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$d'")" ] || { echo "REFUSED: database $d already exists; this run only uses databases it creates" >&2; exit 1; }
done
owned() { local c; for c in "${CREATED[@]}"; do [ "$c" = "$1" ] && return 0; done; return 1; }
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
made() { OIDS[$1]=$(dboid "$1"); CREATED+=("$1"); }   # records the database this run created, by its identity
# drops a database only when it is the very one this run created (same oid), then forgets it
dropdb_() { owned "$1" || return 0; local o; o=$(dboid "$1")
  if [ -n "$o" ] && [ "$o" = "${OIDS[$1]:-}" ]; then
    "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$1' and pid <> pg_backend_pid()" > /dev/null
    "${P[@]}" -d postgres -c "drop database if exists \"$1\"" > /dev/null 2>&1
  fi
  local c k=(); for c in "${CREATED[@]}"; do [ "$c" = "$1" ] || k+=("$c"); done; CREATED=("${k[@]}"); unset 'OIDS[$1]'; }
finish() { local d; for d in "${CREATED[@]}"; do dropdb_ "$d"; done; "${P[@]}" -d postgres -c "drop database if exists \"$TPL\"" > /dev/null 2>&1; }
trap finish EXIT
clone() { [ -z "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$1'")" ] || owned "$1" || { echo "REFUSED: $1 exists and is not this run's" >&2; exit 1; }
  dropdb_ "$1"; "${P[@]}" -d postgres -c "create database \"$1\" template \"$2\"" > /dev/null || { echo "FAIL copy $2 to $1"; exit 1; }; made "$1"; }

S=$REPO/sql; R=$REPO/sql/rollback
PRE=(zella_admin_plans_page zella_pricing_v11 zella_admin_access_safety zella_live_switches zella_platform_approvers zella_locations zella_location_reservations
     zella_location_pilot zella_location_lifecycle zella_location_go_live zella_location_book_anyway zella_location_time_zone zella_location_screens
     zella_location_close_choices zella_location_numbers zella_location_emails zella_location_number_billing zella_email_intents_one_queue)
EF=$S/zella_billing_email_fixes.sql; EMB=$S/zella_stripe_embedded_checkout.sql; OP=$S/zella_stripe_owner_pay.sql; CAP=$S/zella_rollover_minutes_cap.sql; PK=$S/zella_pack_90_days.sql
XL=$S/zella_extra_line_money_rules.sql; XL_RB=$R/zella_extra_line_money_rules_rollback.sql
EF_RB=$R/zella_billing_email_fixes_rollback.sql; EMB_RB=$R/zella_stripe_embedded_checkout_rollback.sql; OP_RB=$R/zella_stripe_owner_pay_rollback.sql
CAP_RB=$R/zella_rollover_minutes_cap_rollback.sql; PK_RB=$R/zella_pack_90_days_rollback.sql
# production's files between the cap and pack_90_days (sql/MANIFEST order): pack_90_days, still pending, now changes
# zella_billing_overview_v1, the body zella_billing_overview wraps since zella_billing_tab_reads, so it is applied on
# them as production has them (deploy queue repair, 15 Dec 2026). Rolled back newest first before the cap's rollback.
BR=(zella_email_must zella_email_documents zella_billing_admin_reads zella_business_addons zella_billing_tab_reads)
br_rb() { local i; for ((i = ${#BR[@]} - 1; i >= 0; i--)); do run "$R/${BR[$i]}_rollback.sql" > /dev/null || return 1; done; }
PIS='public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'; INV='public.zella_billing_email_invoice_trg()'
CSU='public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'
PIS_PROD=e7a39b17547fe5eefda25aa12c7fc0d2; PIS_OP=aa9d3e91554cb0a8286017c849a982c1; PIS_BOTH=ae20513290c73158f4bf1f822edcc29f
INV_PROD=cc75a8987f19e2ae96c066395b79af45; INV_EF=99a227f5a5d3ccdb061917bc2e52e4d9; INV_OP=9ed45258cca4a2d0e85fb4b82d0d6d64
CSU_PROD=c9b70ddd6dfdf324e93d3f2aa79d7ab4; CSU_LNB=2fb9b5068310359f6e63b2188a26b961; CSU_OP=9042c946437586ef1d83865854cb3221
CSU_XL=e64306267ea6a37c57961973e2575d95                            # after zella_extra_line_money_rules.sql on owner-pay's version
LOCK="hashtextextended('zella_billing_chain', 0)"

run() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }                                     # psql's output and errors
errof() { run "$1" | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }     # the code a file refuses with
md5f() { q "select md5(pg_get_functiondef('$1'::regprocedure))"; }
# a function exactly as a file creates it (from its create to its end): fn_file <file> <name>
fn_file() { local s e; s=$(grep -n "^create or replace function public.$2(" "$REPO/sql/$1.sql" | head -1 | cut -d: -f1); e=$(awk -v s="$s" 'NR > s && /^end \$\$;/ { print NR; exit }' "$REPO/sql/$1.sql"); sed -n "${s},${e}p" "$REPO/sql/$1.sql"; }
# the database's structure, exactly: sql/live/fingerprint.sql (functions, columns, triggers, policies, indexes), every
# public function's exact text, owner and privileges (as a set: a rollback may grant them back in another order),
# trigger and constraint definitions, and the function archive
fp() {
  { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql"
    q "select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || p.proowner::regrole::text || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '')
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' order by 1"
    q "select pg_get_triggerdef(t.oid) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
        where not t.tgisinternal and n.nspname = 'public' order by 1"
    q "select conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace order by 1"
    q "select migration || signature || definition_md5 from public.zella_function_archive order by 1"; } | md5sum | cut -c1-32
}

# the same, item by item, leaving out the tables that some prerequisite rollbacks keep by design (they never delete
# data, DB-4: zella_admin_access_safety, zella_live_switches and zella_platform_approvers keep their request tables)
KEPT="'live_switch_requests', 'live_switch_approvals', 'live_switch_stop_asks', 'platform_access_requests', 'platform_partner'"
fp_kept() {
  q "select md5(string_agg(x, ',' order by x)) from (
       select 'f:' || p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce((select string_agg(a::text, ',' order by a::text) from unnest(p.proacl) a), '') x
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
       union all select 'c:' || table_name || '.' || column_name || ':' || data_type || ':' || coalesce(column_default, '') from information_schema.columns
        where table_schema = 'public' and table_name not in ($KEPT)
       union all select 't:' || pg_get_triggerdef(t.oid) from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
        where not t.tgisinternal and n.nspname = 'public' and c.relname not in ($KEPT)
       union all select 'p:' || schemaname || '.' || tablename || '.' || policyname || ':' || coalesce(qual, '') || coalesce(with_check, '') from pg_policies
        where schemaname in ('public', 'storage') and tablename not in ($KEPT)
       union all select 'i:' || indexdef from pg_indexes where schemaname = 'public' and tablename not in ($KEPT)
       union all select 'k:' || conrelid::regclass::text || conname || pg_get_constraintdef(oid) from pg_constraint
        where connamespace = 'public'::regnamespace and conrelid::regclass::text not in ($KEPT)
       union all select 'a:' || migration || signature || definition_md5 from public.zella_function_archive) s"
}
kept_tables() { q "select coalesce(string_agg(relname, ',' order by relname), '') from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and relname in ($KEPT)"; }

# ---------------------------------------------------------------- production, then email_fixes' prerequisites
DB=$BASE
# production's state: the template is built or refreshed by tests/lib/build_live.sh (under its own lock), then copied to
# this run's database under the template's lock, as build_live.sh copies it
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPL" template || exit 1
# #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
ZPG_TEMPLATE=zbmo_none_$$ "$REPO/tests/lib/build_live.sh" "$TPL" --until zella_message_caller_match || { bad "build production's state"; exit 1; }
exec {tfd}> "$RLOCKS/$TPL.lock" && flock "$tfd" || { bad "lock the template"; exit 1; }
"${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$TPL' and pid <> pg_backend_pid()" > /dev/null
"${P[@]}" -d postgres -c "create database \"$BASE\" template \"$TPL\"" > /dev/null || { bad "copy the template"; exit 1; }
made "$BASE"; exec {tfd}>&-
[ "$(md5f "$PIS")|$(md5f "$INV")|$(md5f "$CSU")" = "$PIS_PROD|$INV_PROD|$CSU_PROD" ] && ok "production's state: the three shared functions are production's versions" || bad "production's functions"
PROD=$(fp); PROD_K=$(fp_kept)
for f in "${PRE[@]}"; do run "$S/$f.sql" > /dev/null || { bad "prerequisite $f: $(run "$S/$f.sql" | grep -m1 ERROR)"; exit 1; }; done
[ "$(md5f "$CSU")" = $CSU_LNB ] && ok "email_fixes' prerequisites apply (${#PRE[@]} files; zella_location_number_billing makes customer.subscription.updated $CSU_LNB)" || bad "prerequisites"
S_PRE=$(fp)

# ---------------------------------------------------------------- the wrong order, on a copy
clone "${BASE}_w" "$BASE"; DB=${BASE}_w
run "$EMB" > /dev/null; W=$(fp)
[ "$(errof "$OP")" = VERSION_MISMATCH ] && [[ "$(run "$OP")" == *'apply sql/zella_billing_email_fixes.sql first'* ]] && [ "$(fp)" = "$W" ] \
  && ok "owner-pay before email_fixes is refused (VERSION_MISMATCH: apply sql/zella_billing_email_fixes.sql first); nothing changed" || bad "owner-pay before email_fixes: $(run "$OP" | grep -m1 ERROR)"
run "$CAP" > /dev/null; W=$(fp)
[ "$(errof "$PK")" = VERSION_MISMATCH ] && [[ "$(run "$PK")" == *'apply sql/zella_stripe_owner_pay.sql first'* ]] && [ "$(fp)" = "$W" ] \
  && ok "pack_90_days before owner-pay is refused (VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first); nothing changed" || bad "pack_90_days before owner-pay: $(run "$PK" | grep -m1 ERROR)"
run "$EF" > /dev/null; W=$(fp)
[ "$(errof "$XL")" = VERSION_MISMATCH ] && [[ "$(run "$XL")" == *'apply sql/zella_stripe_owner_pay.sql first'* ]] && [ "$(fp)" = "$W" ] \
  && ok "extra_line_money_rules before owner-pay is refused (VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first); nothing changed" || bad "extra_line before owner-pay: $(run "$XL" | grep -m1 ERROR)"
fn_file zella_stripe_plan_change zella_stripe_on_customer_subscription_updated | "${P[@]}" -d "$DB" > /dev/null; W=$(fp)
[ "$(md5f "$CSU")" = $CSU_PROD ] && [ "$(errof "$OP")" = VERSION_MISMATCH ] && [[ "$(run "$OP")" == *'apply sql/zella_location_number_billing.sql first'* ]] && [ "$(fp)" = "$W" ] \
  && ok "owner-pay on production's customer.subscription.updated is refused (apply sql/zella_location_number_billing.sql first); nothing changed" || bad "owner-pay before location_number_billing: $(run "$OP" | grep -m1 ERROR)"
dropdb_ "${BASE}_w"

# ---------------------------------------------------------------- the owner's order, each file twice
DB=$BASE
run "$EF" > /dev/null && [ "$(md5f "$INV")" = $INV_EF ] && ok "1. zella_billing_email_fixes.sql applies" || bad "email_fixes: $(run "$EF" | grep -m1 ERROR)"
S_EF=$(fp); run "$EF" > /dev/null && [ "$(fp)" = "$S_EF" ] && ok "email_fixes applied twice changes nothing" || bad "email_fixes twice"
run "$EMB" > /dev/null && ok "2. zella_stripe_embedded_checkout.sql applies" || bad "embedded checkout: $(run "$EMB" | grep -m1 ERROR)"
S_EMB=$(fp); run "$EMB" > /dev/null && [ "$(fp)" = "$S_EMB" ] && ok "the embedded checkout applied twice changes nothing" || bad "embedded twice"
run "$OP" > /dev/null && [ "$(md5f "$PIS")|$(md5f "$INV")|$(md5f "$CSU")" = "$PIS_OP|$INV_OP|$CSU_OP" ] && ok "3. zella_stripe_owner_pay.sql applies on email_fixes' invoice trigger and location_number_billing's event handler" || bad "owner-pay: $(run "$OP" | grep -m1 ERROR)"
S_OP=$(fp); run "$OP" > /dev/null && [ "$(fp)" = "$S_OP" ] && ok "owner-pay applied twice changes nothing" || bad "owner-pay twice"
D=$(q "select pg_get_functiondef('$INV'::regprocedure)")
[[ "$D" == *"jsonb_build_object('invoiceId', new.id, 'invoice', new.number,"* ]] && [[ "$D" == *"public.zella_business_time_text(new.business_id, coalesce(new.paid_at, now()), false)"* ]] && [[ "$D" == *"zella_decline_words"* ]] \
  && ok "the invoice trigger keeps every email_fixes change (business-clock date, decline words) and adds owner-pay's invoice id" || bad "combined invoice trigger"
D=$(q "select pg_get_functiondef('$CSU'::regprocedure)")
[[ "$D" == *"'collection_method', o ->> 'collection_method', 'days_until_due', (o ->> 'days_until_due')::int, 'stripe_item', v_plan ->> 'id',"* ]] && [[ "$D" == *"perform public.zella_stripe_autopay_check(e, o);"* ]] \
  && [[ "$D" == *"update public.billing_extra_lines set stripe_item"* ]] && [[ "$D" == *"'card_last4'"* ]] \
  && ok "customer.subscription.updated keeps location_number_billing's plan item, extra lines and card, and adds owner-pay's Auto pay facts" || bad "combined event handler"
run "$XL" > /dev/null && [ "$(md5f "$CSU")" = $CSU_XL ] && ok "3a. zella_extra_line_money_rules.sql applies on owner-pay's customer.subscription.updated" || bad "extra_line: $(run "$XL" | grep -m1 ERROR)"
S_XL=$(fp); run "$XL" > /dev/null && [ "$(fp)" = "$S_XL" ] && ok "extra_line_money_rules applied twice changes nothing" || bad "extra_line twice"
D=$(q "select pg_get_functiondef('$CSU'::regprocedure)")
[[ "$D" == *"'days_until_due', (o ->> 'days_until_due')::int, 'stripe_item', v_plan ->> 'id',"* ]] && [[ "$D" == *"perform public.zella_stripe_autopay_check(e, o);"* ]] \
  && [[ "$D" == *"'collection_method', case when o ->> 'collection_method' in ('charge_automatically', 'send_invoice') then o ->> 'collection_method' end"* ]] \
  && [ "$(grep -o "'collection_method'," <<< "$D" | wc -l)" = 1 ] && [[ "$D" == *"update public.billing_extra_lines set stripe_item"* ]] \
  && ok "customer.subscription.updated keeps owner-pay's Auto pay facts and check and location_number_billing's changes, with one collection_method, validated as extra_line_money_rules does (R4)" || bad "combined handler with extra lines"
run "$OP" > /dev/null && [ "$(fp)" = "$S_XL" ] && ok "re-running owner-pay over extra_line_money_rules changes nothing (safe to run twice)" || bad "owner-pay rerun over extra_line: $(run "$OP" | grep -m1 ERROR)"
[ "$(errof "$OP_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$S_XL" ] && ok "owner-pay's rollback over extra_line_money_rules (no paid-extra history) is refused; nothing changed" || bad "owner-pay rollback over extra_line"
clone "${BASE}_op" "$BASE"   # the chain without the cap and pack_90_days, for the behavior comparison below
run "$CAP" > /dev/null && ok "4. zella_rollover_minutes_cap.sql applies" || bad "cap: $(run "$CAP" | grep -m1 ERROR)"
S_CAP=$(fp); run "$CAP" > /dev/null && [ "$(fp)" = "$S_CAP" ] && ok "the cap applied twice changes nothing" || bad "cap twice"
brfail=""; for f in "${BR[@]}"; do run "$S/$f.sql" > /dev/null || { brfail="$f: $(run "$S/$f.sql" | grep -m1 ERROR)"; break; }; done
[ -z "$brfail" ] && [ "$(md5f "$PIS")|$(md5f "$INV")|$(md5f "$CSU")" = "$PIS_OP|$INV_OP|$CSU_XL" ] \
  && ok "production's files between the cap and pack_90_days apply (${BR[*]}), the three shared functions unchanged" || bad "files before pack_90_days: $brfail"
S_BR=$(fp)
run "$PK" > /dev/null && [ "$(md5f "$PIS")" = $PIS_BOTH ] && ok "5. zella_pack_90_days.sql applies on owner-pay's payment_intent_succeeded" || bad "pack_90_days: $(run "$PK" | grep -m1 ERROR)"
S_PK=$(fp); run "$PK" > /dev/null && [ "$(fp)" = "$S_PK" ] && ok "pack_90_days applied twice changes nothing" || bad "pack_90_days twice"
D=$(q "select pg_get_functiondef('$PIS'::regprocedure)")
[[ "$D" == *"BINDING: pack payment % has no link to its purchase"* ]] && [[ "$D" == *"p.quantity, (p.purchased_at + interval '90 days') /* P9 */);"* ]] && [ "$(grep -o "per.period_end" <<< "$D" | wc -l)" = 0 ] \
  && ok "payment_intent_succeeded keeps owner-pay's change and has the 90-day end" || bad "combined payment_intent_succeeded"
[ "$(errof "$OP")" = VERSION_MISMATCH ] && [ "$(errof "$EF")" = VERSION_MISMATCH ] && [ "$(fp)" = "$S_PK" ] && ok "re-running owner-pay or email_fixes over the later files is refused (VERSION_MISMATCH); nothing changed" || bad "early reruns"
[ "$(errof "$OP_RB")" = ROLLBACK_DRIFT ] && [ "$(errof "$EF_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$S_PK" ] && ok "owner-pay's and email_fixes' rollbacks out of order are refused (ROLLBACK_DRIFT); nothing changed" || bad "early rollbacks: $(run "$OP_RB" | grep -m1 ERROR) / $(run "$EF_RB" | grep -m1 ERROR)"

# ---------------------------------------------------------------- rollback, newest first (on a copy without business data)
clone "${BASE}_r" "$BASE"; DB=${BASE}_r
OPDEF=$("${P[@]}" -d "${BASE}_op" -c "select pg_get_functiondef('$PIS'::regprocedure)")
run "$PK_RB" > /dev/null && [ "$(q "select pg_get_functiondef('$PIS'::regprocedure)")" = "$OPDEF" ] && [ "$(fp)" = "$S_BR" ] \
  && ok "pack_90_days' rollback restores owner-pay's function byte for byte and the state before it exactly" || bad "pack_90_days rollback: $(run "$PK_RB" | grep -m1 ERROR)"
run "$PK_RB" > /dev/null && [ "$(fp)" = "$S_BR" ] && ok "pack_90_days' rollback runs twice" || bad "pack_90_days rollback twice"
br_rb && [ "$(fp)" = "$S_CAP" ] && ok "the files between the cap and pack_90_days roll back, newest first, to the state after the cap exactly" || bad "rollback of ${BR[*]}"
run "$CAP_RB" > /dev/null && [ "$(fp)" = "$S_XL" ] && ok "the cap's rollback brings back the state before it exactly" || bad "cap rollback: $(run "$CAP_RB" | grep -m1 ERROR)"
run "$XL_RB" > /dev/null && [ "$(md5f "$CSU")" = $CSU_OP ] && [ "$(fp)" = "$S_OP" ] && ok "extra_line_money_rules' rollback restores owner-pay's customer.subscription.updated exactly and the state before it" || bad "extra_line rollback: $(run "$XL_RB" | grep -m1 ERROR)"
run "$XL_RB" > /dev/null && [ "$(fp)" = "$S_OP" ] && ok "extra_line_money_rules' rollback runs twice" || bad "extra_line rollback twice"
run "$OP_RB" > /dev/null && [ "$(md5f "$INV")|$(md5f "$CSU")|$(md5f "$PIS")" = "$INV_EF|$CSU_LNB|$PIS_PROD" ] && [ "$(fp)" = "$S_EMB" ] \
  && ok "owner-pay's rollback restores email_fixes' invoice trigger and location_number_billing's event handler exactly, and the state before it" || bad "owner-pay rollback: $(run "$OP_RB" | grep -m1 ERROR)"
run "$OP_RB" > /dev/null && [ "$(fp)" = "$S_EMB" ] && ok "owner-pay's rollback runs twice" || bad "owner-pay rollback twice"
run "$EMB_RB" > /dev/null && [ "$(fp)" = "$S_EF" ] && ok "the embedded checkout's rollback brings back the state before it exactly" || bad "embedded rollback: $(run "$EMB_RB" | grep -m1 ERROR)"
# sql/zella_email_must.sql, when applied on top of email_fixes, is rolled back first (DEPLOY_ORDER.md), once no Must or
# usage email is queued
EM=$S/zella_email_must.sql; EM_RB=$R/zella_email_must_rollback.sql
run "$EM" > /dev/null; W=$(fp)
[ "$(errof "$EF_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$W" ] && ok "with zella_email_must applied, email_fixes' rollback refuses (ROLLBACK_DRIFT); nothing changed" || bad "email_fixes rollback over email_must: $(run "$EF_RB" | grep -m1 ERROR)"
UB=$(q "insert into public.businesses (name) values ('Test Usage Email') returning id")
q "insert into public.billing_email_intents (business_id, code, dedupe_key, data) values ('$UB', 'U1', 'email:U1:' || '$UB', '{}')" > /dev/null
[ "$(errof "$EM_RB")" = ROLLBACK_BLOCKED ] && [ "$(fp)" = "$W" ] && ok "while a usage email is queued, email_must's rollback refuses (ROLLBACK_BLOCKED); nothing changed" || bad "email_must rollback with U1: $(run "$EM_RB" | grep -m1 ERROR)"
q "delete from public.billing_email_intents where business_id = '$UB'; delete from public.businesses where id = '$UB'" > /dev/null   # the test's own fixture
run "$EM_RB" > /dev/null && [ "$(fp)" = "$S_EF" ] && ok "with none queued, email_must's rollback brings back the state before it exactly" || bad "email_must rollback: $(run "$EM_RB" | grep -m1 ERROR)"
run "$EF_RB" > /dev/null && [ "$(md5f "$INV")" = $INV_PROD ] && [ "$(fp)" = "$S_PRE" ] && ok "email_fixes' rollback restores production's invoice trigger and the state before it exactly" || bad "email_fixes rollback: $(run "$EF_RB" | grep -m1 ERROR)"
rbfail=""
# undoing zella_platform_approvers needs a Zella Voice owner's approval (owner decision D-119): without one it is refused
# and nothing changes; with one it runs. The approval's own file goes again at the end, so the comparison stays exact
approved_rollback() {
  local W; W=$(fp)
  [ "$(errof "$R/zella_platform_approvers_rollback.sql")" = ROLLBACK_NOT_APPROVED ] && [ "$(fp)" = "$W" ] && ok "zella_platform_approvers' rollback without an owner's approval is refused (ROLLBACK_NOT_APPROVED); nothing changed" || bad "approvers rollback without approval"
  run "$S/zella_rollback_approvals.sql" > /dev/null || return 1
  zf_person c1190000-0000-0000-0000-0000000000f1 bmo-owner@example.test
  q "insert into public.platform_admins (user_id, role) values ('c1190000-0000-0000-0000-0000000000f1', 'zella_owner')" > /dev/null || return 1
  q "select public.zella_rollback_approve('c1190000-0000-0000-0000-0000000000f1', 'zella_platform_approvers', 'Test rollback')" > /dev/null || return 1
  run "$R/zella_platform_approvers_rollback.sql" > /dev/null || return 1
  q "delete from public.rollback_approvals" > /dev/null   # the test's own approval: with rows the table is kept
  run "$R/zella_rollback_approvals_rollback.sql" > /dev/null; }
for ((i = ${#PRE[@]} - 1; i >= 0; i--)); do
  if [ "${PRE[$i]}" = zella_platform_approvers ]; then approved_rollback || { rbfail="zella_platform_approvers with an approval: $(run "$R/zella_platform_approvers_rollback.sql" | grep -m1 ERROR) $(run "$R/zella_rollback_approvals_rollback.sql" | grep -m1 ERROR)"; break; }; continue; fi
  run "$R/${PRE[$i]}_rollback.sql" > /dev/null || { rbfail="${PRE[$i]}: $(run "$R/${PRE[$i]}_rollback.sql" | grep -m1 ERROR)"; break; }; done
[ -z "$rbfail" ] && [ "$(fp_kept)" = "$PROD_K" ] && [ "$(kept_tables)" = "live_switch_approvals,live_switch_requests,live_switch_stop_asks,platform_access_requests,platform_partner" ] \
  && ok "the prerequisites' rollbacks, newest first, bring back production's state exactly (every function, column, trigger, policy, index, constraint and archive row), apart from the five request tables those rollbacks keep by design" || bad "prerequisite rollbacks: ${rbfail:-state differs from production}"
dropdb_ "${BASE}_r"

# ---------------------------------------------------------------- drift in a shared function (on a copy)
# the invoice trigger: from owner-pay as the newest file (no extra_line, cap or pack_90_days), where owner-pay's apply and
# rollback both work, so the changed trigger alone is what makes them refuse
clone "${BASE}_d" "$BASE"; DB=${BASE}_d
run "$PK_RB" > /dev/null; br_rb; run "$CAP_RB" > /dev/null; run "$XL_RB" > /dev/null
[ "$(fp)" = "$S_OP" ] && run "$OP" > /dev/null && [ "$(fp)" = "$S_OP" ] && ok "drift setup: owner-pay is the newest file and re-applies with no change" || bad "drift setup"
clone "${BASE}_d2" "${BASE}_d"; DB=${BASE}_d2
run "$OP_RB" > /dev/null && [ "$(fp)" = "$S_EMB" ] && ok "unchanged, owner-pay's rollback works there (on a copy)" || bad "drift setup rollback: $(run "$OP_RB" | grep -m1 ERROR)"
dropdb_ "${BASE}_d2"; DB=${BASE}_d
q "do \$\$ begin execute replace(pg_get_functiondef('$INV'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$\$" > /dev/null
DR=$(fp)
[ "$(errof "$OP")" = VERSION_MISMATCH ] && [ "$(errof "$OP_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$DR" ] && ok "a changed invoice trigger alone: owner-pay refuses (VERSION_MISMATCH), its rollback refuses (ROLLBACK_DRIFT), nothing changed" || bad "invoice drift"
dropdb_ "${BASE}_d"
# payment_intent_succeeded: on the whole chain, where pack_90_days re-applies and rolls back
clone "${BASE}_d" "$BASE"; DB=${BASE}_d
q "do \$\$ begin execute replace(pg_get_functiondef('$PIS'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$\$" > /dev/null
DR=$(fp)
[ "$(errof "$PK")" = VERSION_MISMATCH ] && [ "$(errof "$PK_RB")" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$DR" ] && ok "a changed payment_intent_succeeded: pack_90_days refuses, its rollback refuses, nothing changed" || bad "payment drift"
dropdb_ "${BASE}_d"

# ---------------------------------------------------------------- the billing chain lock: an apply and a rollback that overlap
# A session holds the lock; the two files are started in a set order and queue behind it; once it ends they run one at
# a time, so the second sees what the first committed and its version check decides. In both orders the result is one
# consistent state, never a mix.
for f in "$EF" "$EMB" "$OP" "$XL" "$CAP" "$PK" "$EF_RB" "$EMB_RB" "$OP_RB" "$XL_RB" "$CAP_RB" "$PK_RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || bad "$(basename "$f") does not take the billing chain lock"
done
# waits up to 10 s until the session named <application name> holds (granted true) or waits for (false) the billing chain
# lock itself in this database: only this race's own sessions and that one lock count, never another test's
waitlocks() { local k=0
  until [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
                 where l.locktype = 'advisory' and l.objsubid = 1 and l.database = (select oid from pg_database where datname = current_database())
                   and ((l.classid::bigint << 32) | l.objid::bigint) = $LOCK and a.application_name = '$1' and l.granted = $2")" = 1 ]; do
    k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
race() { # <first file> <second file>: sets RC ("<exit 1> <exit 2>"), E1, E2 (their error codes) and QUEUED (both waited)
  local o1 o2 p1 p2 h
  local a0="bmo_hold_$$" a1="bmo_first_$$" a2="bmo_second_$$"
  o1=$(mktemp); o2=$(mktemp); QUEUED=no
  PGAPPNAME=$a0 "${P[@]}" -d "$DB" -c "begin; select pg_advisory_xact_lock($LOCK); select pg_sleep(4); commit;" > /dev/null & h=$!
  waitlocks "$a0" true
  PGAPPNAME=$a1 "${P[@]}" -d "$DB" -f "$1" > "$o1" 2>&1 & p1=$!
  if waitlocks "$a1" false; then
    PGAPPNAME=$a2 "${P[@]}" -d "$DB" -f "$2" > "$o2" 2>&1 & p2=$!
    waitlocks "$a2" false && waitlocks "$a1" false && waitlocks "$a0" true && QUEUED=yes
  else
    wait $p1; PGAPPNAME=$a2 "${P[@]}" -d "$DB" -f "$2" > "$o2" 2>&1 & p2=$!
  fi
  wait $h; wait $p1; local r1=$?; wait $p2; local r2=$?
  E1=$(sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' "$o1" | head -1); E2=$(sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' "$o2" | head -1); M2=$(grep -m1 ERROR "$o2"); rm -f "$o1" "$o2"
  RC="$r1 $r2"
}
clone "${BASE}_x" "$BASE"; DB=${BASE}_x
# owner-pay and the cap applied, extra_line_money_rules and pack_90_days not: owner-pay's rollback has nothing else in its
# way, so only pack_90_days' commit can make it refuse
run "$PK_RB" > /dev/null; run "$XL_RB" > /dev/null; S_X=$(fp)
race "$PK" "$OP_RB"
[ "$RC" = "0 3" ] && [ "$QUEUED" = yes ] && [ "$E2" = ROLLBACK_DRIFT ] && [[ "$M2" == *"zella_stripe_on_payment_intent_succeeded"* ]] \
  && [ "$(md5f "$PIS")|$(md5f "$INV")|$(md5f "$CSU")" = "$PIS_BOTH|$INV_OP|$CSU_OP" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_stripe_owner_pay'")" -gt 0 ] \
  && ok "pack_90_days' apply, then owner-pay's rollback, overlapping: both waited for the lock; pack_90_days applied, the rollback saw its payment_intent_succeeded and refused (ROLLBACK_DRIFT); owner-pay stays whole" || bad "race 1: rc $RC, queued $QUEUED, $E1/$E2, $M2"
run "$PK_RB" > /dev/null; [ "$(fp)" = "$S_X" ] || bad "race 1 left another state"
race "$OP_RB" "$PK"
[ "$RC" = "0 3" ] && [ "$QUEUED" = yes ] && [ "$E2" = VERSION_MISMATCH ] && [ "$(md5f "$PIS")|$(md5f "$INV")" = "$PIS_PROD|$INV_EF" ] && [ "$(q "select count(*) from public.zella_function_archive where migration in ('zella_stripe_owner_pay', 'zella_pack_90_days')")" = 0 ] \
  && ok "owner-pay's rollback, then pack_90_days' apply, overlapping: the rollback ran, pack_90_days saw production's function and refused (VERSION_MISMATCH); nothing of either is left half done" || bad "race 2: rc $RC, queued $QUEUED, $E1/$E2"
dropdb_ "${BASE}_x"

# ---------------------------------------------------------------- owner-pay's rollback when paid extras have history
# extra_line_money_rules keeps its history (its own rollback refuses, ROLLBACK_HAS_DATA); owner-pay can still be rolled
# back: only owner-pay's own changes leave the shared handler, no row is touched (DB-4, NN-10)
clone "${BASE}_u" "$BASE"; DB=${BASE}_u
run "$PK_RB" > /dev/null; br_rb; run "$CAP_RB" > /dev/null; [ "$(fp)" = "$S_XL" ] || bad "recovery setup"
XB=$(q "insert into public.businesses (name) values ('Test Extra History') returning id")
q "insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, location_id, attempt_no)
   select '$XB', 'extra_phone_number', 'v11', 1000, 'payment_failed', 'Test paid extra', gen_random_uuid(), 'platform_admin', id, 1 from public.locations where business_id = '$XB' limit 1" > /dev/null
ROWS=$(q "select md5(string_agg(x::text, ',' order by x::text)) from public.billing_extra_lines x")
XFN=$(q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^zella_(extra_|owner_extra|stripe_(after|failed)_extra|stripe_grant_extra|extra_line)'")
[ "$(errof "$XL_RB")" = ROLLBACK_HAS_DATA ] && ok "extra_line_money_rules' rollback refuses while paid extras have history (ROLLBACK_HAS_DATA)" || bad "extra_line rollback with history: $(run "$XL_RB" | grep -m1 ERROR)"
run "$OP_RB" > /dev/null && [ "$(md5f "$CSU")" = 3e960066d55e1f48c43fab6edc3e5a98 ] && [ "$(md5f "$INV")|$(md5f "$PIS")" = "$INV_EF|$PIS_PROD" ] \
  && [ "$(q "select md5(string_agg(x::text, ',' order by x::text)) from public.billing_extra_lines x")" = "$ROWS" ] \
  && [ "$(q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ '^zella_(extra_|owner_extra|stripe_(after|failed)_extra|stripe_grant_extra|extra_line)'")" = "$XFN" ] \
  && [ -z "$(q "select to_regprocedure('public.zella_owner_autopay_set(uuid,boolean,text)')")" ] \
  && ok "owner-pay's rollback still works: customer.subscription.updated becomes extra_line_money_rules' own version (3e960066, R4 kept), the rest of owner-pay goes, every paid-extra row and function is unchanged" || bad "owner-pay rollback under extra lines: $(run "$OP_RB" | grep -m1 ERROR)"
run "$OP_RB" > /dev/null && [ "$(md5f "$CSU")" = 3e960066d55e1f48c43fab6edc3e5a98 ] && ok "and runs twice" || bad "owner-pay rollback twice under extra lines"
# the way back (owner ruling, 4 Dec 2026): owner-pay applies again on extra_line_money_rules' retained handler
run "$OP" > /dev/null && [ "$(md5f "$CSU")" = $CSU_XL ] && [ "$(fp)" = "$S_XL" ] \
  && [ "$(q "select md5(string_agg(x::text, ',' order by x::text)) from public.billing_extra_lines x")" = "$ROWS" ] \
  && ok "owner-pay applies again on extra_line_money_rules' retained handler: exactly the state before the selective rollback (handler $CSU_XL, archive included), every paid-extra row unchanged" || bad "owner-pay reapply after recovery: $(run "$OP" | grep -m1 ERROR)"
run "$OP" > /dev/null && [ "$(fp)" = "$S_XL" ] && ok "and applies twice with no change" || bad "owner-pay reapply twice"
run "$OP_RB" > /dev/null && [ "$(md5f "$CSU")" = 3e960066d55e1f48c43fab6edc3e5a98 ] && ok "and the selective rollback works again after it" || bad "second selective rollback: $(run "$OP_RB" | grep -m1 ERROR)"
q "delete from public.billing_extra_lines where business_id = '$XB'; delete from public.businesses where id = '$XB'" > /dev/null   # the test's own fixture
run "$XL_RB" > /dev/null && [ "$(md5f "$CSU")" = $CSU_LNB ] && [ "$(fp)" = "$S_EMB" ] \
  && ok "once a person clears the history, extra_line_money_rules' rollback restores location_number_billing's handler and the state before owner-pay exactly" || bad "extra_line rollback after owner-pay's: $(run "$XL_RB" | grep -m1 ERROR)"
run "$XL_RB" > /dev/null && [ "$(md5f "$CSU")" = $CSU_LNB ] && [ "$(fp)" = "$S_EMB" ] && ok "and a retry of that rollback changes nothing (safe to run twice)" || bad "extra_line rollback retry: $(run "$XL_RB" | grep -m1 ERROR)"
dropdb_ "${BASE}_u"

# ---------------------------------------------------------------- behavior: the sign-up payment
DB=${BASE}_op; bo=$(bmo_signup op minutes_100); WANT=$(bmo_signup_summary "$bo")
DB=$BASE; bb=$(bmo_signup both minutes_100); GOT=$(bmo_signup_summary "$bb")
PRICE=$(bmo_price minutes_100)
[ "$WANT" = "active | paid | emails:buffer:10:0:period_end,emails:plan:200:0:period_end,minutes:pack:100:0:period_end,minutes:plan:500:0:period_end,texts:buffer:10:0:period_end,texts:plan:200:0:period_end | checkout_addon:granted:minutes:100:$PRICE | 1:$((24900 + PRICE)) | 4:0" ] \
  && ok "through owner-pay: the sign-up payment activates the plan, grants its balances and the add on pack, one bound payment, a balanced ledger" || bad "owner-pay sign-up: $WANT"
[ "$GOT" = "$WANT" ] && ok "with the cap and pack_90_days after it, the same sign-up payment grants exactly the same" || bad "sign-up differs: $GOT"
INVID=$(q "select id from public.billing_invoices where business_id = '$bb' and kind = 'first'")
A1=$(q "select data from public.billing_email_intents where business_id = '$bb' and code = 'A1'")
WANTDATE=$(q "select public.zella_business_time_text('$bb', (select paid_at from public.billing_invoices where id = '$INVID'), false)")
[ -n "$INVID" ] && [ "$(jq -r .invoiceId <<< "$A1")" = "$INVID" ] && [ "$(jq -r .date <<< "$A1")" = "$WANTDATE" ] && [[ "$WANTDATE" =~ ^[A-Z][a-z]{2}\ [0-9]{1,2},\ [0-9]{4} ]] \
  && [ "$(jq -r 'has("hasCard")' <<< "$A1")" = true ] && [ "$(jq -c '[.lines[][1]]' <<< "$A1")" = "$(jq -nc --arg a "$(q "select public.zella_usd_text(24900)")" --arg b "$(q "select public.zella_usd_text($PRICE)")" '[$a, $b]')" ] \
  && ok "the sign-up invoice email (A1): owner-pay's invoice id, email_fixes' business-clock date ($WANTDATE) and card fact, and the payment's two lines (plan and add on)" || bad "A1 email: invoice $INVID, $A1"
pi() { echo "{\"id\": \"$1\", \"object\": \"payment_intent\", \"status\": \"succeeded\", \"amount\": 2900, \"currency\": \"usd\", \"customer\": \"cus_both\", \"livemode\": false$2}"; }
[ "$(zf_apply evt_nolink payment_intent.succeeded "$(pi pi_nolink ", \"metadata\": {\"purchase_id\": \"$(q "select gen_random_uuid()")\"}")")" = quarantined ] \
  && [ "$(q "select error from public.billing_events where external_event_id = 'evt_nolink'")" = "quarantined: pack payment pi_nolink has no link to its purchase" ] \
  && ok "a pack payment with no link to its purchase is still held (BINDING), as owner-pay made it" || bad "no link: $(q "select status || ' ' || coalesce(error, '') from public.billing_events where external_event_id = 'evt_nolink'")"
[ "$(zf_apply evt_plainpi payment_intent.succeeded "$(pi pi_plain "")")" = ignored ] && ok "a plan invoice's payment is still left to invoice.paid" || bad "plain payment"

# ---------------------------------------------------------------- behavior: a pack bought, across billing periods, 90 days
pid=$(bmo_pack_buy "$bb" pk minutes_100)
[ "$(q "select status from public.pack_purchases where id = '$pid'")" = granted ] && ok "a pack bought with the saved card is granted by payment_intent.succeeded" || bad "pack buy: $(q "select status || ' ' || coalesce(error, '') from public.billing_events where external_event_id = 'evt_pi_pk'")"
END90=$(q "select purchased_at + interval '90 days' from public.pack_purchases where id = '$pid'")
[ "$(q "select count(*) filter (where expires_at = '$END90') || '/' || count(*) from public.allowance_buckets where pack_purchase_id = '$pid'")" = 1/1 ] \
  && [ "$(q "select count(*) from public.staff_notifications where business_id = '$bb' and body = '100 minutes added, available until ' || to_char(timestamptz '$END90' at time zone 'UTC', 'FMMonth FMDD') || '.'")" -ge 1 ] \
  && ok "it ends 90 days after purchase, and the owner's notice says that date" || bad "pack end: $(q "select expires_at from public.allowance_buckets where pack_purchase_id = '$pid'")"
# opens the business's billing periods one month at a time until one starts after the pack's end
n=0
while [ "$(q "select max(period_start) <= '$END90' from public.billing_periods where business_id = '$bb'")" = t ]; do
  n=$((n + 1)); [ $n -gt 6 ] && break
  q "update public.subscriptions s set current_period_start = x.e, current_period_end = x.e + interval '1 month'
       from (select max(period_end) e from public.billing_periods where business_id = '$bb') x where s.business_id = '$bb';
     select public.zella_billing_open_period('$bb', (select current_period_start + interval '12 hours' from public.subscriptions where business_id = '$bb'))" > /dev/null
done
# every period of the business: start, and the pack's bucket there (granted:used:end is the 90-day end)
per() { q "select string_agg(case when k.id is null then 'none' else k.granted::int || ':' || k.used::int || ':' || (k.expires_at = '$END90') end, ',' order by p.period_start)
             from public.billing_periods p left join public.allowance_buckets k on k.period_id = p.id and k.pack_purchase_id = '$pid' where p.business_id = '$bb'"; }
CROSS=$(q "select count(*) from public.billing_periods where business_id = '$bb' and period_start > (select purchased_at from public.pack_purchases where id = '$pid') and period_start < '$END90'")
[ "$CROSS" -ge 2 ] && [ "$(per)" = "$(printf '100:0:true%.0s,' $(seq $((CROSS + 1))) )none" ] \
  && ok "the unused pack is carried whole, with its 90-day end, into each of the $CROSS billing periods that start before that end, and into none after" || bad "carried: $(per) (periods starting before the end: $CROSS)"
# uses <minutes> at <time>: what no balance covered
use() { q "select ((public.zella_usage_consume('$bb', 'minutes', $1, 'bmo-' || md5(random()::text), 'admin', null, null, '$2'::timestamptz)) ->> 'over')::numeric::int"; }
# everything but the pack left in the period holding <time>
rest() { q "select coalesce(sum(k.granted - k.used), 0)::int from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id
             where p.business_id = '$bb' and p.period_start <= '$1' and '$1' < p.period_end and k.resource = 'minutes' and k.kind <> 'pack'"; }
packused() { q "select k.used::int from public.allowance_buckets k join public.billing_periods p on p.id = k.period_id where k.pack_purchase_id = '$pid' and p.period_start <= '$1' and '$1' < p.period_end"; }
T1=$(q "select timestamptz '$END90' - interval '1 day'"); T2=$(q "select timestamptz '$END90' + interval '1 hour'")
use "$(rest "$T1")" "$T1" > /dev/null
[ "$(use 30 "$T1")" = 0 ] && [ "$(packused "$T1")" = 30 ] && ok "a day before its 90-day end (a later billing period than the purchase), the pack is used once the other minutes are" || bad "before the end: used $(packused "$T1")"
R2=$(rest "$T2"); [ "$R2" -gt 0 ] && use "$R2" "$T2" > /dev/null
O=$(use 30 "$T2")
[ "$O" = 30 ] && [ "$(packused "$T1")" = 30 ] && ok "an hour after its 90-day end the pack is never used: 30 more minutes are all over the allowance" || bad "after the end: over $O, pack used $(packused "$T1")"
echo "$passes passed, $fails failed"; [ "$fails" -eq 0 ]
