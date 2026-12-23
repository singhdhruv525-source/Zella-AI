#!/usr/bin/env bash
# The failed payment stop, part R12a (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; owner decisions D-63,
# D-112, D-123, D-125 of 5 Dec 2026), sql/zella_payment_stop.sql: the live switch payment_stop_live (off), the one
# check zella_payment_stop(business) and the record payment_stop_events (a dry run while the switch is off).
# Checks: before (nothing); refuses repeatable read; applies, twice; the switch is listed and off, and a re-run never
# turns it off again or on; the server key can't turn it on directly; on needs both owners (one person is not enough);
# the check: past_due and paused_nonpayment are stopped at once (D-123), grace_period too (still unpaid), active, trial, cancelled, no subscription,
# an unknown business and null are not; enforced only while the switch is on (D-125); paying ends it at once; the record:
# one row per business, a dry run while off, stopped while on, counts per area, a new stop starts a new record, nothing
# for a business that isn't stopped, an unknown area refused; server only (signed in, a business's owner, signed out);
# other businesses untouched; rollback (refuses while the switch is on; keeps a record that has rows), twice, applies
# again; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr12_paystop_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_payment_stop   # applied (sql/MANIFEST): the state before it, then production now
# zella_payment_stop is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_payment_stop.sql"; RB="$REPO/sql/rollback/zella_payment_stop_rollback.sql"
fns() { q "select count(*) from pg_proc where oid in (to_regprocedure('public.zella_payment_stop(uuid)'), to_regprocedure('public.zella_payment_stop_note(uuid,text)'))"; }
mds() { q "select md5(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure)) || md5(pg_get_functiondef('public.zella_payment_stop_note(uuid,text)'::regprocedure))"; }
setting() { q "select coalesce((select value::text from public.platform_settings where key = 'payment_stop_live'), 'none')"; }
stop() { q "select public.zella_payment_stop($1) ->> '$2'"; }
note() { srv "select public.zella_payment_stop_note('$1', '$2') ->> 'enforced'"; }
rec() { q "select coalesce((select mode || '|' || reason || '|' || coalesce(counts::text, '') from public.payment_stop_events where business_id = '$1'), 'none')"; }
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }
D=ca000000-0000-0000-0000-0000000000e1; E=ca000000-0000-0000-0000-0000000000f1
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$D', 'Dogwood Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550104', 'America/Chicago'),
     ('$E', 'Elm Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550105', 'America/Chicago');
   insert into public.subscriptions (business_id, status, past_due_since) values
     ('$A', 'past_due', now() - interval '1 hour'), ('$B', 'active', null), ('$C', 'paused_nonpayment', now() - interval '6 days'),
     ('$D', 'trial', null), ('$E', 'cancelled', null)" > /dev/null || { bad "subscriptions"; finish; exit 1; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active')" > /dev/null

if ! zown_now; then
[ "$(fns)" = 0 ] && [ "$(setting)" = none ] && ok "before: no switch, no check, nothing records a stop" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
# CodeAnt on #671 (P1, 6 Dec, 1f9de13b): the check reads the business's one subscription; production holds one row per
# business (subscriptions_business_id_key). A second subscription for the business is refused by the schema, and the
# file refuses to install where that unique key is gone, so it never picks one of several at random
[[ "$(q "insert into public.subscriptions (business_id, status) values ('$A', 'cancelled')" 2>&1)" == *subscriptions_business_id_key* ]] \
  && ok "a business can't hold an old cancelled subscription beside its current one (one row per business)" || bad "second subscription accepted"
q "alter table public.subscriptions drop constraint subscriptions_business_id_key" > /dev/null || bad "drop unique seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*subscriptions* ]] && [ "$(fns)" = 0 ] && [ "$(setting)" = none ] \
  && ok "the file refuses to install where subscriptions no longer has one row per business, changing nothing" || bad "installed without the unique key: $(fns)"
q "alter table public.subscriptions add constraint subscriptions_business_id_key unique (business_id)" > /dev/null || bad "unique put back"
# tenant pass on #671: an invalid unique index (as a failed concurrent build leaves) enforces nothing and is refused too
q "update pg_index set indisvalid = false where indexrelid = 'public.subscriptions_business_id_key'::regclass" > /dev/null || bad "invalid seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*subscriptions* ]] && [ "$(fns)" = 0 ] \
  && ok "an invalid unique index on subscriptions is refused too" || bad "installed over an invalid unique index: $(fns)"
q "update pg_index set indisvalid = true where indexrelid = 'public.subscriptions_business_id_key'::regclass" > /dev/null || bad "valid put back"
# CodeAnt on #671 (P1): a payment_stop_live already set true before the switch exists (never approved by two owners)
# stops the first install, changing nothing, instead of becoming an enforced stop
q "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb)" > /dev/null || bad "preset seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *SWITCH_PRESET* ]] && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from public.live_switch_catalog where key = 'payment_stop_live'")" = 0 ] \
  && ok "a payment_stop_live already true before the first install stops it, changing nothing" || bad "preset accepted: $(fns)"
# CodeAnt on #671 (P2): a payment_stop_live already there as false before the first install also stops it, changing
# nothing, so the rollback only ever removes a setting this file created
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null || bad "preset false seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *SWITCH_PRESET* ]] && [ "$(fns)" = 0 ] && [ "$(setting)" = false ] \
  && [ "$(q "select count(*) from public.live_switch_catalog where key = 'payment_stop_live'")" = 0 ] \
  && ok "a payment_stop_live already false before the first install stops it too, changing nothing" || bad "preset false accepted: $(fns)"
# CodeAnt on #671 (P1, 6 Dec): a catalog row already there before the first install (this file's functions absent) is
# not this file's: refused, changing nothing, whether its setting is on or missing, so nothing adopts an unapproved
# switch and the rollback never deletes a catalog row this file didn't make
q "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value;
   insert into public.live_switch_catalog (key, sort) values ('payment_stop_live', 5)" > /dev/null || bad "catalog preset seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *SWITCH_PRESET* ]] && [ "$(fns)" = 0 ] && [ "$(setting)" = true ] \
  && [ "$(q "select sort from public.live_switch_catalog where key = 'payment_stop_live'")" = 5 ] \
  && ok "a catalog row and an on setting already there before the first install stop it, changing nothing" || bad "catalog preset (on) accepted: $(fns)"
q "delete from public.platform_settings where key = 'payment_stop_live'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *SWITCH_PRESET* ]] && [ "$(fns)" = 0 ] && [ "$(setting)" = none ] \
  && ok "a catalog row alone already there before the first install stops it too, changing nothing" || bad "catalog preset (no setting) accepted: $(fns)"
q "delete from public.live_switch_catalog where key = 'payment_stop_live'" > /dev/null
q "delete from public.platform_settings where key = 'payment_stop_live'" > /dev/null
# CodeAnt on #671 (P2, 6 Dec): a payment_stop_events table that isn't this file's whole definition is refused, never
# adopted (its comment, row security and grants would be changed, and the rollback might drop it)
q "create table public.payment_stop_events (business_id uuid primary key, note text)" > /dev/null || bad "foreign table seed"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*payment_stop_events* ]] && [ "$(fns)" = 0 ] && [ "$(setting)" = none ] \
  && [ "$(q "select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'payment_stop_events' and column_name = 'note'")" = 1 ] \
  && ok "a different payment_stop_events already there is refused, changing nothing" || bad "foreign table adopted: $(fns)"
q "drop table public.payment_stop_events" > /dev/null
# CodeAnt on #671 (P2, 6 Dec, ad0b39b6): the same columns but different security metadata (a grant, a comment, forced
# row security, a policy) is not this file's table either: refused, its grants and comment left as they were
EV="create table public.payment_stop_events (business_id uuid primary key references public.businesses (id) on delete cascade,
  reason text not null check (reason in ('past_due', 'paused_nonpayment')), stop_since timestamptz not null,
  mode text not null check (mode in ('dry_run', 'stopped')), counts jsonb not null default '{}'::jsonb,
  first_at timestamptz not null default now(), last_at timestamptz not null default now(), ended_at timestamptz);
  alter table public.payment_stop_events enable row level security;
  revoke all on table public.payment_stop_events from public, anon, authenticated, service_role;
  grant select on table public.payment_stop_events to service_role"
for extra in "grant select on table public.payment_stop_events to authenticated" \
             "comment on table public.payment_stop_events is 'someone else''s table'" \
             "alter table public.payment_stop_events force row level security" \
             "create policy zpl2_read on public.payment_stop_events for select to service_role using (true)"; do
  q "$EV; $extra" > /dev/null || bad "same shape seed: $extra"
  [[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*payment_stop_events* ]] && [ "$(fns)" = 0 ] || bad "same shape, other security adopted: $extra"
  q "drop table public.payment_stop_events" > /dev/null
done
[ "$(fns)" = 0 ] && ok "a table with this file's columns but another grant, comment, forced row security or policy is refused" || bad "security metadata"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(mds)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mds)" = "$M1" ] && [ "$(q "select count(*) from public.live_switch_catalog where key = 'payment_stop_live'")" = 1 ] \
  && ok "applies again (idempotent, one switch)" || bad "second apply"
fi
[ "$(setting)" = false ] && ok "payment_stop_live is listed and off (D-125)" || bad "setting $(setting)"
[ "$(srv "update public.platform_settings set value = 'true'::jsonb where key = 'payment_stop_live'")" != "" ] && [ "$(setting)" = false ] \
  && ok "the server key can't turn it on directly (live switch guard)" || bad "direct on: $(setting)"

# the check (D-123): at once, no 5 day wait
[ "$(stop "'$A'" stopped)/$(stop "'$A'" reason)/$(stop "'$A'" enforced)" = "true/past_due/false" ] && ok "past_due counts as stopped at once; not enforced while off" || bad "A $(stop "'$A'" stopped)"
[ "$(stop "'$C'" stopped)/$(stop "'$C'" reason)" = "true/paused_nonpayment" ] && ok "paused for non-payment counts as stopped" || bad "C"
# CodeAnt on #671 (P1): the daily zella_apply_payment_policy job (production) moves a past_due subscription to
# grace_period after 7 days, still unpaid; it stays stopped, reason past_due, since it went past due
G=ca000000-0000-0000-0000-0000000000f2
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$G', 'Ginkgo Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550106', 'America/Chicago');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$G', 'grace_period', now() - interval '8 days')" > /dev/null || bad "grace seed"
[ "$(stop "'$G'" stopped)/$(stop "'$G'" reason)" = "true/past_due" ] \
  && [ "$(q "select (public.zella_payment_stop('$G') ->> 'since')::timestamptz = past_due_since from public.subscriptions where business_id = '$G'")" = t ] \
  && ok "grace_period (the old daily job's step after 7 days past due, still unpaid) stays stopped: reason past_due, since it went past due" || bad "grace_period $(stop "'$G'" stopped)/$(stop "'$G'" reason)"
[ "$(stop "'$B'" stopped)/$(stop "'$D'" stopped)/$(stop "'$E'" stopped)/$(stop "'$S'" stopped)" = "false/false/false/false" ] \
  && ok "active, trial, cancelled and no subscription are not stopped" || bad "others"
[ "$(stop "'ca000000-0000-0000-0000-000000000999'" stopped)/$(stop null stopped)" = "false/false" ] && ok "an unknown business and null are not stopped" || bad "unknown"
[ "$(stop "'$B'" reason)" = "" ] && ok "no reason when not stopped" || bad "reason"

# the record while off: a dry run, nothing changes for anyone (D-125)
[ "$(note "$A" calls)" = false ] && [ "$(note "$A" calls)" = false ] && [ "$(note "$A" writes)" = false ] \
  && [ "$(rec "$A")" = 'dry_run|past_due|{"dry_run": {"calls": 2, "writes": 1}}' ] && ok "while off: a dry run record, counted per area" || bad "dry run $(rec "$A")"
[ "$(note "$B" automations)" = false ] && [ "$(rec "$B")" = none ] && ok "a business that isn't stopped gets no record" || bad "B $(rec "$B")"
[ "$(note "$C" automations)" = false ] && [ "$(rec "$A")" = 'dry_run|past_due|{"dry_run": {"calls": 2, "writes": 1}}' ] && [[ "$(rec "$C")" == dry_run\|paused_nonpayment* ]] \
  && ok "each business's record is its own (another business untouched)" || bad "cross"
[ "$(note "$A" lunch)" = BAD_AREA ] && [ "$(note "$A" '')" = BAD_AREA ] && ok "an unknown area is refused" || bad "area"
[ "$(q "select count(*) from public.payment_stop_events")" = 2 ] && ok "one row per business" || bad "rows"

# server only (SEC-7)
[[ "$(session authenticated "select public.zella_payment_stop('$A')")" == *"permission denied"* ]] && ok "a signed in session can't run the check" || bad "auth check"
[[ "$(session authenticated "select public.zella_payment_stop_note('$A', 'calls')")" == *"permission denied"* ]] && ok "a signed in session can't write the record" || bad "auth note"
[[ "$(session anon "select public.zella_payment_stop('$A')")" == *"permission denied"* ]] && ok "a signed out caller can't run the check" || bad "anon"
[[ "$("${P[@]}" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\": \"$MEM\", \"role\": \"authenticated\"}', false)" -c "select count(*) from public.payment_stop_events" 2>&1 | tail -1)" == *"permission denied"* ]] \
  && ok "the business's own owner can't read the record table directly" || bad "member read"

# on: two owners (D-125); then enforced
ID=$(srv "select public.zella_live_switch_request_on('${U}1', 'payment_stop_live', null, 'Turn on the failed payment stop')")
[ "$(stop "'$A'" enforced)" = false ] && ok "asked by one owner only: still a dry run" || bad "one person"
[ "$(srv "select public.zella_live_switch_decide('${U}1', '$ID', true, 'ON', 'me again')")" = OWN_REQUEST ] && ok "the asker can't approve" || bad "own"
srv "select public.zella_live_switch_decide('${U}2', '$ID', true, 'ON', 'Partner agrees')" > /dev/null
[ "$(setting)" = true ] && [ "$(stop "'$A'" enforced)/$(stop "'$B'" enforced)" = "true/false" ] && ok "with the other owner's yes: enforced for the stopped business only" || bad "on $(setting)"
[ "$(note "$A" calls)" = true ] && [ "$(q "select mode || '|' || (counts -> 'stopped' ->> 'calls') || '|' || (counts -> 'dry_run' ->> 'calls') from public.payment_stop_events where business_id = '$A'")" = "stopped|1|2" ] \
  && ok "while on: recorded as stopped, the dry run counts kept" || bad "stopped $(rec "$A")"
zown_now || { "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = true ] && ok "a re-run keeps the owners' switch on" || bad "rerun on"; }

# paying ends it at once; a new failure is a new stop
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
[ "$(stop "'$A'" stopped)" = false ] && [ "$(note "$A" calls)" = false ] && ok "paid: not stopped at once, nothing more recorded" || bad "paid"
# CodeAnt on #671: the record says the stop is over (ended_at, set by the first check after it), its counts kept
[ "$(q "select (ended_at is not null)::text || '|' || mode || '|' || (counts -> 'stopped' ->> 'calls') from public.payment_stop_events where business_id = '$A'")" = "true|stopped|1" ] \
  && ok "paid: the record is marked ended, its counts kept as history" || bad "ended: $(q "select coalesce(ended_at::text, 'null') from public.payment_stop_events where business_id = '$A'")"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
[ "$(note "$A" writes)" = true ] && [ "$(rec "$A")" = 'stopped|past_due|{"stopped": {"writes": 1}}' ] && [ "$(q "select ended_at is null from public.payment_stop_events where business_id = '$A'")" = t ] \
  && ok "a new failed payment starts a new record, open again" || bad "new stop $(rec "$A")"

# off again: one owner is enough
if zown_now; then srv "select public.zella_live_switch_off('${U}1', 'payment_stop_live', null, 'OFF', 'Test over')" > /dev/null
  [ "$(setting)/$(stop "'$A'" enforced)" = "false/false" ] && ok "one owner turns it off: nothing is enforced any more" || bad "off $(setting)"
  finish; exit; fi
# rollback
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses while the switch is on" || bad "rollback while on"
srv "select public.zella_live_switch_off('${U}1', 'payment_stop_live', null, 'OFF', 'Test over')" > /dev/null
[ "$(setting)" = false ] && ok "one owner turns it off" || bad "off $(setting)"
q "create function public.zella_test_uses_stop(b uuid) returns jsonb language sql as \$\$ select public.zella_payment_stop(b) \$\$" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_IN_USE*zella_test_uses_stop* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses while another function still asks the check (later R12 parts first)" || bad "in use"
q "drop function public.zella_test_uses_stop(uuid)" > /dev/null
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses repeatable read" || bad "rb isolation"
# CodeAnt on #671: a request to turn the switch on, still open in another session while the rollback runs, can't outlive
# the switch: the rollback takes the switch's own lock, waits for that request, then refuses
"${P[@]}" -c "begin" -c "set role service_role" -c "select public.zella_live_switch_request_on('${U}1', 'payment_stop_live', null, 'Race with the rollback') is not null" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
RACE=$!; sleep 1
RBOUT=$("${P[@]}" -f "$RB" 2>&1); wait $RACE
OPEN=$(q "select count(*) from public.live_switch_requests where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > now()")
CAT=$(q "select count(*) from public.live_switch_catalog where key = 'payment_stop_live'")
[[ "$RBOUT" == *ROLLBACK_REQUEST_WAITING* ]] && [ "$CAT/$(fns)" = "1/2" ] \
  && ok "a request made while the rollback runs: the rollback waits for it and refuses, the switch kept (no request outlives its switch)" || bad "race: catalog $CAT open $OPEN fns $(fns): $(echo "$RBOUT" | grep -m1 ERROR)"
srv "select public.zella_live_switch_off('${U}1', 'payment_stop_live', null, 'OFF', 'Race over')" > /dev/null
[ "$(q "select count(*) from public.live_switch_requests where switch_key = 'payment_stop_live' and status = 'requested'")" = 0 ] || bad "race request still open"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(setting)" = none ] && [ "$(q "select count(*) from public.live_switch_catalog where key = 'payment_stop_live'")" = 0 ] \
  && [ "$(q "select count(*) from public.payment_stop_events")" = 2 ] && ok "rollback removes the switch and functions, keeps the records it has" || bad "rollback $(fns) $(setting)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback twice" || bad "rollback twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mds)" = "$M1" ] && [ "$(setting)" = false ] && [ "$(q "select count(*) from public.payment_stop_events")" = 2 ] \
  && ok "applies again after the rollback, the records kept" || bad "reapply"
q "delete from public.payment_stop_events" > /dev/null
# CodeAnt on #671 (P2, 6 Dec, f25e8503): a record written while the rollback runs (not yet committed when it looks) is
# never dropped with the table: the rollback locks the table before deciding it is empty, waits, and then keeps it
( "${P[@]}" -c "begin" -c "insert into public.payment_stop_events (business_id, reason, stop_since, mode) values ('$A', 'past_due', now(), 'dry_run')" \
    -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
HOLD=$!
for i in 1 2 3 4 5 6 7 8 9 10; do
  [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query like '%pg_sleep(3)%' and pid <> pg_backend_pid()")" = 1 ] && break
  sleep 0.2
done
"${P[@]}" -f "$RB" > /dev/null 2>&1
wait $HOLD
[ "$(fns)" = 0 ] && [ "$(q "select count(*) from public.payment_stop_events" 2>&1)" = 1 ] \
  && ok "a record written while the rollback runs is kept: the rollback locks the table before deciding it is empty" || bad "record dropped with the table: $(q "select to_regclass('public.payment_stop_events')")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] || bad "reapply after the race"
q "delete from public.payment_stop_events" > /dev/null
# CodeAnt on #671 (P2, 6 Dec, ad0b39b6): an empty table whose grants changed is kept too
q "grant select on table public.payment_stop_events to authenticated" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_events') is not null")" = t ] \
  && ok "rollback keeps an empty table whose grants are no longer this file's" || bad "rb dropped a regranted table"
q "revoke select on table public.payment_stop_events from authenticated" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] || bad "reapply after regrant"
# CodeAnt on #671 (P2, 6 Dec): an empty table that is no longer this file's definition is kept, never dropped
q "alter table public.payment_stop_events add column zpl2_extra text" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_events') is not null")" = t ] \
  && ok "rollback keeps an empty table that isn't this file's definition (it never drops what it didn't make)" || bad "rb dropped a changed table"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH*payment_stop_events* ]] && [ "$(fns)" = 0 ] && ok "and applying over it is refused" || bad "changed table adopted"
q "alter table public.payment_stop_events drop column zpl2_extra" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] || bad "reapply over own table"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "select to_regclass('public.payment_stop_events') is null")" = t ] && ok "rollback with no records drops the table too" || bad "rb empty"
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "reapply 2"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "select count(*) from pg_proc where proname = 'zella_payment_stop_note'")" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rollback"
finish
