#!/usr/bin/env bash
# sql/zella_dedicated_receptionist.sql (D-276 spec §4.1, §4.2, §7.2) on an ISOLATED copy of production's structure (never
# production; QA-1): the server-only tables business_assistants and business_assistant_events, the switch
# dedicated_receptionist_live (off) and its pilot scope, and the admin reads. Test data only; nothing is sent.
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh); ZPG_TEMPLATE=<existing template> skips the
# template build. Never a shared template such as zlive.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zdrec_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_dedicated_receptionist   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdrec_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
for f in tests/tenant_isolation/suite/fixture.sql tests/dedicated_receptionist/fixtures.sql; do
  "${P[@]}" -d "$DB" -f "$REPO/$f" > /dev/null 2>&1 || { echo "FAIL setup $f"; ZCLAIM_STATUS=1; exit 1; }
done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    aal1:*) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"${1#aal1:}\",\"aal\":\"aal1\"}'; set local role authenticated;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d "$DB" -c "begin; $c $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b; C=7e000000-0000-4000-8000-00000000000c
u() { echo "7e000000-0000-4000-8000-0000000000$1"; }     # u a1 = A's owner .. a5 = viewer; f1 Zella Voice owner
FILE="$REPO/sql/zella_dedicated_receptionist.sql"; RB="$REPO/sql/rollback/zella_dedicated_receptionist_rollback.sql"
FNS="'zella_business_assistant_events_no_truncate', 'zella_dedicated_receptionist_live', 'zella_assistant_in_scope', 'zella_admin_dedicated_receptionist_scope', 'zella_admin_business_assistant', 'zella_admin_business_assistant_events', 'zella_business_assistant_events_append_only'"
fp() { q "select concat_ws('|', (select string_agg(p.oid::regprocedure::text, ',' order by p.oid::regprocedure::text collate \"C\") from pg_proc p where p.proname in ($FNS)),
  to_regclass('public.business_assistants'), to_regclass('public.business_assistant_events'),
  (select string_agg(key || '=' || value::text, ',' order by key) from public.platform_settings where key in ('dedicated_receptionist_live', 'dedicated_receptionist_scope', 'assistant_sync_per_minute')),
  (select string_agg(table_name || ':' || guarded, ',' order by table_name) from public.payment_stop_tables where table_name like 'business_assistant%'))"; }
FP0=""
FP="zella_admin_business_assistant(uuid),zella_admin_business_assistant_events(uuid,bigint),zella_admin_dedicated_receptionist_scope(jsonb,text),zella_assistant_in_scope(uuid),zella_business_assistant_events_append_only(),zella_business_assistant_events_no_truncate(),zella_dedicated_receptionist_live()|business_assistants|business_assistant_events|assistant_sync_per_minute=30,dedicated_receptionist_live=false,dedicated_receptionist_scope={\"mode\": \"pilot\", \"business_ids\": []}|business_assistant_events:false,business_assistants:false"
row() { echo "insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id) values ('$1', '$2', '$3', $4)"; }

if ! zown_now; then
[ "$(fp)" = "$FP0" ] && ok "before: no tables, no switch, no functions" || bad "before $(fp)"
for f in "$FILE" "$RB"; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$f" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$FILE" && grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$RB" \
  && grep -q "lock_timeout" "$FILE" && grep -q "lock_timeout" "$RB" && ok "both take the schema change lock with a lock wait limit" || bad "locks"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m2 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[\"$C\"]}' where key = 'dedicated_receptionist_scope'" > /dev/null
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
fi
zown_now || { [ "$(q "select value ->> 'business_ids' from public.platform_settings where key = 'dedicated_receptionist_scope'")" = "[\"$C\"]" ] && ok "a second apply keeps a scope already set" || bad "scope reset"; }
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[]}' where key = 'dedicated_receptionist_scope'" > /dev/null
[ "$(fp)" = "$FP" ] && ok "two tables, seven functions, the switch off, the empty pilot, 30 a minute, both tables listed as not guarded" || bad "fp $(fp)"
[ "$(q "select string_agg(key, ',' order by key) from public.zella_migration_settings where migration = 'zella_dedicated_receptionist'")" = "assistant_sync_per_minute,dedicated_receptionist_live,dedicated_receptionist_scope" ] \
  && ok "the three settings are recorded, so the rollback removes only them" || bad "recorded"
# production has live_switch_catalog (sql/zella_live_switches.sql, 9 Dec); an older base doesn't: both are covered
CAT0=$(q "select to_regclass('public.live_switch_catalog') is not null")
if [ "$CAT0" = t ]; then
  [ "$(q "select sort from public.live_switch_catalog where key = 'dedicated_receptionist_live'")" = 180 ] && ok "the first apply lists the switch in production's live switch catalog" || bad "catalog first apply"
else ok "no live switch catalog on this base: nothing listed, no error"; fi
if ! zown_now; then
v=$(cat "$FILE" "$RB" | grep -c "__MD5_"); [ "$v" = 0 ] && ok "every md5 pin is filled" || bad "unfilled md5 pins $v"
fi

# row security and grants: server only (TEN-2, SEC-14)
v=$(q "select string_agg(c.relname || ':' || c.relrowsecurity, ',' order by c.relname) from pg_class c where c.relname in ('business_assistants', 'business_assistant_events')")
[ "$v" = "business_assistant_events:true,business_assistants:true" ] && ok "row security on for both" || bad "rls $v"
v=$(q "select string_agg(tablename || ':' || policyname || ':' || permissive, ',' order by tablename, policyname) from pg_policies where tablename in ('business_assistants', 'business_assistant_events')")
[ "$v" = "business_assistant_events:zella_mfa_required:RESTRICTIVE,business_assistants:zella_mfa_required:RESTRICTIVE" ] && ok "no member policy; only the two step sign in restrictive policy" || bad "policies $v"
v=$(q "select string_agg(r || ':' || t || ':' || has_table_privilege(r, 'public.' || t, 'select') || has_table_privilege(r, 'public.' || t, 'insert') || has_table_privilege(r, 'public.' || t, 'update') || has_table_privilege(r, 'public.' || t, 'delete'), ',' order by r, t)
  from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['business_assistants', 'business_assistant_events']) t")
[ "$v" = "anon:business_assistant_events:falsefalsefalsefalse,anon:business_assistants:falsefalsefalsefalse,authenticated:business_assistant_events:falsefalsefalsefalse,authenticated:business_assistants:falsefalsefalsefalse,service_role:business_assistant_events:truefalsefalsefalse,service_role:business_assistants:truefalsefalsefalse" ] \
  && ok "anon and members have no grant; the server key only reads (writes go through functions)" || bad "grants $v"

# the row's checks
q "$(row $A wanted pending null); $(row $B active in_sync "'vapi-asst-b-123456'"); $(row $C active in_sync "'vapi-asst-c-654321'")" > /dev/null
v=$(q "update public.business_assistants set vapi_assistant_id = 'vapi-asst-b-123456' where business_id = '$C'"); [[ "$v" == *business_assistants_vapi_assistant_id_key* ]] && ok "C's row can't take B's Vapi id (unique)" || bad "forged $v"
v=$(q "$(row $A wanted pending null)"); [[ "$v" == *business_assistants_business_id_key* ]] && ok "one row per business" || bad "one row $v"
v=$(q "update public.business_assistants set vapi_assistant_id = 'bad id/../x' where business_id = '$A'"); [[ "$v" == *business_assistants_vapi_assistant_id_check* ]] && ok "the Vapi id format is checked" || bad "format $v"
for c in "lifecycle = 'paused'" "sync = 'sent'" "provider = 'other'" "last_error_code = 'Vapi said: {\"message\": \"x\"}'"; do
  v=$(q "update public.business_assistants set $c where business_id = '$A'"); [[ "$v" == *violates* ]] || bad "check $c: $v"
done; ok "lifecycle, sync, provider and the error code (a code, never a provider body) are checked"
v=$(q "update public.business_assistants set create_key = gen_random_uuid() where business_id = '$A' returning (select count(*) from public.business_assistants where create_key is null)"); [ "$v" = 0 ] && ok "every row has a create key" || bad "create key $v"

# events: append only
q "insert into public.business_assistant_events (business_id, assistant_row, kind, generation) select business_id, id, 'dry_run', 1 from public.business_assistants" > /dev/null
v=$(q "update public.business_assistant_events set kind = 'created'"); [[ "$v" == *APPEND_ONLY* ]] && ok "events can't be changed (append only), even by the owner role" || bad "event update $v"
v=$(q "insert into public.business_assistant_events (business_id, kind) values ('$A', 'sent_by_hand')"); [[ "$v" == *business_assistant_events_kind_check* ]] && ok "event kinds are checked" || bad "event kind $v"
v=$(q "insert into public.business_assistant_events (business_id, kind, detail) values ('$A', 'refused', '[1]')"); [[ "$v" == *violates* ]] && ok "an event's detail is an object" || bad "detail $v"
v=$(as service "delete from public.business_assistant_events"); [[ "$v" == *"permission denied"* ]] && ok "the server key can't delete events" || bad "service delete $v"
n=$(q "select count(*) from public.business_assistant_events")
v=$(q "delete from public.business_assistant_events where business_id = '$A'"); [[ "$v" == *APPEND_ONLY* ]] && ok "events can't be deleted, even by the owner role" || bad "owner delete $v"
v=$(q "truncate public.business_assistant_events"); [[ "$v" == *APPEND_ONLY* ]] && [ "$(q "select count(*) from public.business_assistant_events")" = "$n" ] && ok "events can't be truncated, even by the owner role" || bad "truncate $v"
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('7e000000-0000-4000-8000-0000000000dd', 'Purged business', 'UTC', true, 'active');
   insert into public.business_assistant_events (business_id, kind) values ('7e000000-0000-4000-8000-0000000000dd', 'wanted')" > /dev/null
v=$(q "delete from public.businesses where id = '7e000000-0000-4000-8000-0000000000dd'"); [ -z "$v" ] && [ "$(q "select count(*) from public.business_assistant_events where business_id = '7e000000-0000-4000-8000-0000000000dd'")" = 0 ] \
  && ok "only a business purge removes its events (the cascade, once the business row is gone)" || bad "purge cascade $v"

# members: nothing (each role of A, and B's owner)
for who in a1 a2 a3 a4 a5 b1; do
  for t in business_assistants business_assistant_events; do
    v=$(as "$(u $who)" "select count(*) from public.$t"); [[ "$v" == *"permission denied"* ]] || bad "$who reads $t: $v"
  done
  for f in "zella_admin_business_assistant('$A')" "zella_admin_business_assistant_events('$A', null)" "zella_admin_dedicated_receptionist_scope('{\"mode\":\"all\"}', 'test reason')"; do
    v=$(as "$(u $who)" "select public.$f"); [[ "$v" == *NOT_ALLOWED* ]] || bad "$who calls $f: $v"
  done
  for f in "zella_assistant_in_scope('$A')" "zella_dedicated_receptionist_live()"; do
    v=$(as "$(u $who)" "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "$who calls $f: $v"
  done
done; ok "every role of A, and B's owner: no rows in either table, every admin function NOT_ALLOWED, the server checks refused"
for f in "zella_admin_business_assistant('$A')" "zella_assistant_in_scope('$A')"; do v=$(as anon "select public.$f"); [[ "$v" == *"permission denied"* ]] || bad "anon $f: $v"; done; ok "anonymous refused"

# the switch and the scope (§7.2)
sv() { as service "select concat_ws(',', public.zella_dedicated_receptionist_live(), public.zella_assistant_in_scope('$A'), public.zella_assistant_in_scope('$B'), public.zella_assistant_in_scope('$C'))"; }
[ "$(sv)" = "f,f,f,f" ] && ok "the switch is off; the empty pilot holds nobody" || bad "start $(sv)"
for who in f2 f3 f4; do v=$(as "$(u $who)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"all\"}', 'test reason')"); [[ "$v" == *NOT_ALLOWED* ]] || bad "scope by $who: $v"; done
ok "only a Zella Voice owner sets the scope (support, ai.configure and read only admins refused)"
v=$(as "aal1:$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"all\"}', 'test reason')"); [[ "$v" == *MFA_REQUIRED* ]] && ok "the owner needs two step sign in" || bad "mfa $v"
for s in '{"mode":"some"}' '{"mode":"pilot"}' '{"mode":"pilot","business_ids":["x"]}' '{"mode":"all","business_ids":[]}' '[]'; do
  v=$(as "$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('$s', 'test reason')"); [[ "$v" == *BAD_INPUT* ]] || bad "scope $s: $v"
done; ok "a malformed scope is refused (BAD_INPUT)"
v=$(as "$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"pilot\",\"business_ids\":[\"7e000000-0000-4000-8000-0000000000ee\"]}', 'test reason')"); [[ "$v" == *NOT_FOUND* ]] && ok "an unknown business is refused" || bad "unknown $v"
v=$(as "$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"all\"}', 'x')"); [[ "$v" == *REASON_REQUIRED* ]] && ok "a reason is required" || bad "reason $v"
n=$(q "select count(*) from public.audit_logs where action = 'receptionist.scope_set'")
v=$(as "$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"pilot\",\"business_ids\":[\"$A\",\"$A\"]}', 'First pilot business')")
[[ "$v" == *"\"business_ids\": [\"$A\"]"* ]] && [ "$(sv)" = "f,t,f,f" ] && ok "pilot of A (repeated id kept once): A in scope, B and C not; the switch still off" || bad "pilot $v $(sv)"
v=$(q "select concat_ws('|', business_id, old_data -> 'scope' ->> 'mode', new_data -> 'scope' -> 'business_ids' ->> 0, new_data ->> 'reason') from public.audit_logs where action = 'receptionist.scope_set' order by created_at desc limit 1")
[ "$(q "select count(*) from public.audit_logs where action = 'receptionist.scope_set'")" = $((n + 1)) ] && [ "$v" = "pilot|$A|First pilot business" ] && [ "$(q "select count(*) from public.audit_logs where action = 'receptionist.scope_set' and business_id is null")" = $((n + 1)) ] \
  && ok "one platform audit row (no business, so no member reads it) with before, after and the reason" || bad "audit $v"
as "$(u f1)" "select public.zella_admin_dedicated_receptionist_scope('{\"mode\":\"all\"}', 'Everyone now')" > /dev/null
[ "$(sv)" = "f,t,t,t" ] && ok "scope all: every business in scope" || bad "all $(sv)"
v=$(q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live'; select public.zella_dedicated_receptionist_live()"); [ "$v" = t ] && ok "the switch reads the setting" || bad "switch $v"
q "update public.platform_settings set value = 'false' where key = 'dedicated_receptionist_live'" > /dev/null

# admin reads (§4.4): businesses.view, codes and the last 6 characters of the id only
q "update public.business_assistants set synced_payload = '{\"model\":{\"messages\":[{\"content\":\"PAYLOAD-SECRET-WORDS\"}]}}', synced_hash = 'h1', desired_hash = 'h1', attempts = 2, last_error_code = 'vapi_500' where business_id = '$B'" > /dev/null
for who in f1 f2 f3; do
  v=$(as "$(u $who)" "select public.zella_admin_business_assistant('$B')")
  [[ "$v" == *'"vapi_id_tail": "123456"'* && "$v" == *'"last_error_code": "vapi_500"'* && "$v" == *'"lifecycle": "active"'* && "$v" != *vapi-asst-b* && "$v" != *PAYLOAD-SECRET* && "$v" != *'"h1"'* ]] || bad "admin read $who: $v"
done; ok "admins with businesses.view read the state, codes and the id's last 6 characters, never the id, payload or hash"
v=$(as "$(u f4)" "select public.zella_admin_business_assistant('$B')"); [[ "$v" == *NOT_ALLOWED* ]] && ok "an admin without businesses.view is refused" || bad "f4 $v"
v=$(as "aal1:$(u f2)" "select public.zella_admin_business_assistant('$B')"); [[ "$v" == *MFA_REQUIRED* ]] && ok "an admin read needs two step sign in" || bad "admin mfa $v"
v=$(as "$(u f2)" "select public.zella_admin_business_assistant('$A') ->> 'vapi_id_tail'"); [ -z "$v" ] && ok "no id yet: no tail" || bad "tail $v"
v=$(as "$(u f2)" "select public.zella_admin_business_assistant('7e000000-0000-4000-8000-0000000000ee')"); [[ "$v" == *NOT_FOUND* ]] && ok "an unknown business is NOT_FOUND" || bad "nf $v"
v=$(as "$(u f2)" "select concat_ws('|', j ->> 'exists', j ->> 'in_scope', j ->> 'switch_on') from (select public.zella_admin_business_assistant('$C') j) s"); [ "$v" = "true|true|false" ] && ok "the read says in scope and switch off" || bad "flags $v"
q "insert into public.business_assistant_events (business_id, assistant_row, kind, generation, http_status, detail)
   select business_id, id, 'refused', g, 500, '{\"code\":\"vapi_500\"}' from public.business_assistants, generate_series(2, 60) g where business_id = '$B'" > /dev/null
v=$(as "$(u f2)" "select concat_ws('|', jsonb_array_length(j -> 'events'), j -> 'events' -> 0 ->> 'generation', j ->> 'next_before_id' is not null) from (select public.zella_admin_business_assistant_events('$B', null) j) s"); [ "$v" = "50|60|t" ] && ok "events: newest first, 50 a page, with the next page's key" || bad "events $v"
nb=$(as "$(u f2)" "select public.zella_admin_business_assistant_events('$B', null) ->> 'next_before_id'")
v=$(as "$(u f2)" "select concat_ws('|', jsonb_array_length(j -> 'events'), j -> 'events' -> 0 ->> 'generation', j ->> 'next_before_id' is null) from (select public.zella_admin_business_assistant_events('$B', $nb) j) s"); [ "$v" = "10|10|t" ] && ok "the second page holds the rest, then no key" || bad "page 2 $v"
v=$(as "$(u f2)" "select public.zella_admin_business_assistant_events('$A', null) -> 'events'"); [[ "$v" != *vapi_500* ]] && ok "A's events never show B's" || bad "cross $v"
v=$(q "select count(*) from public.audit_logs where action = 'receptionist.admin_viewed' and business_id is null and entity_id = '$B'"); [ "$v" -ge 5 ] && ok "admin reads are audited (platform audit, $v rows for B)" || bad "read audit $v"

# rollback (exact, never deletes rows, refuses while the switch is on)
q "update public.platform_settings set value = '{\"mode\":\"pilot\",\"business_ids\":[]}' where key = 'dedicated_receptionist_scope'" > /dev/null
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROWS_EXIST* ]] && [ "$(fp)" = "$FP" ] && ok "rollback refuses while assistant rows or events exist (nothing changed)" || bad "rb rows $v"
q "delete from public.business_assistants" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *ROWS_EXIST* ]] && ok "rollback refuses while events exist (they cascade with nothing but a business)" || bad "rb events $v"
q "alter table public.business_assistant_events disable trigger user; delete from public.business_assistant_events; alter table public.business_assistant_events enable trigger user" > /dev/null
q "update public.platform_settings set value = 'true' where key = 'dedicated_receptionist_live'" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *SWITCH_ON* ]] && ok "rollback refuses while the switch is on" || bad "rb switch $v"
q "update public.platform_settings set value = 'false' where key = 'dedicated_receptionist_live'" > /dev/null
q "create or replace function public.zella_assistant_in_scope(p_business_id uuid) returns boolean language sql as \$\$ select true \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "rollback refuses a function changed since (drift)" || bad "rb drift $v"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1; v=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "the file refuses it too" || bad "file drift $v"
q "drop function public.zella_assistant_in_scope(uuid)" > /dev/null; "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 || bad "reapply after drift fix"
q "insert into public.platform_settings (key, value) values ('zdr_unrelated_live', 'false') on conflict do nothing" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback, then rollback again" || bad "rollback $("${P[@]}" -d "$DB" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(fp)" = "$FP0" ] && [ "$(q "select count(*) from public.zella_migration_settings where migration = 'zella_dedicated_receptionist'")" = 0 ] \
  && [ "$(q "select count(*) from public.platform_settings where key = 'zdr_unrelated_live'")" = 1 ] && ok "rollback is exact: tables, functions, its settings and listings gone; other settings kept" || bad "after rb $(fp)"

# the live switch catalog: production's, or one made here on an older base
[ "$CAT0" = t ] || q "create table public.live_switch_catalog (key text primary key, sort smallint not null default 100); insert into public.live_switch_catalog values ('calls_live', 30)" > /dev/null
OTHERS=$(q "select string_agg(key, ',' order by key) from public.live_switch_catalog where key <> 'dedicated_receptionist_live'")
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies again, twice, with a live switch catalog" || bad "reapply catalog"
[ "$(q "select count(*) from public.live_switch_catalog where key = 'dedicated_receptionist_live'")" = 1 ] && [ "$(q "select string_agg(key, ',' order by key) from public.live_switch_catalog where key <> 'dedicated_receptionist_live'")" = "$OTHERS" ] && ok "the switch is listed in the catalog, once, the others untouched" || bad "catalog row"
[ "$(fp)" = "$FP" ] && ok "the same objects as the first apply" || bad "fp again $(fp)"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && [ "$(q "select string_agg(key, ',' order by key) from public.live_switch_catalog")" = "$OTHERS" ] && ok "rollback removes only its catalog row" || bad "rb catalog"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(fp)" = "$FP" ] && ok "applies again after the rollback" || bad "final apply"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
