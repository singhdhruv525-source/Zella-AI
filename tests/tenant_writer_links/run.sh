#!/usr/bin/env bash
# sql/zella_tenant_writer_links.sql (tenant isolation group G3, part 1: F-02, F-04, F-09, F-15, F-16; TEN-5) on an
# isolated copy of production's schema (never production, QA-1; fake data only, SEC-4): the cross-business test fails
# without the file and passes with it (applied twice); the pre-apply check stops on a row linked to another business's
# record and on one linked to a record that does not exist, changes nothing and agrees with the read only query in
# docs/admin/DEPLOY_ORDER.md; the rollback (twice) restores production's structure and constraints exactly; a parent key
# another file's foreign key uses is kept; drift is refused (VERSION_MISMATCH, ROLLBACK_DRIFT); both files need read
# committed and take the schema change lock.
#   tests/tenant_writer_links/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt3_live_tpl}
DB=zt3_wl_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_tenant_writer_links.sql"; RB="$REPO/sql/rollback/zella_tenant_writer_links_rollback.sql"
T="$REPO/tests/tenant_isolation/suite/writer_links_test.sql"; FX="$REPO/tests/tenant_isolation/suite/fixture.sql"
passes=0; fails=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
# structure (functions, columns, triggers, policies, indexes) plus every constraint, which the fingerprint leaves out
fp() { { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql"
         "${P[@]}" -c "select conrelid::regclass, conname, pg_get_constraintdef(oid), convalidated from pg_constraint where connamespace = 'public'::regnamespace order by 1, 2"; } | md5sum | cut -c1-32; }
err() { sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
build() { "$REPO/tests/lib/build_live.sh" "$DB" --until zella_tenant_writer_links > /dev/null || { echo "FAIL build"; exit 1; }; }
suite() { { echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat "$FX" "$T"; echo 'rollback;'; } | "${P[@]}" -f - 2>&1; }
GUARD="'public.zella_tenant_link_guard()'::regprocedure"
guard_md5() { "${P[@]}" -c "set search_path = public, pg_catalog; select md5(pg_get_functiondef($GUARD))" | tail -1; }
# the read only pre-apply check of docs/admin/DEPLOY_ORDER.md, "Server writer links, part 1", taken from the doc itself
CHECK=$(awk '/^ *<!-- writer-links-1-check -->$/ {f = 1; next} f && /^ *```sql$/ {g = 1; next} g && /^ *```$/ {exit} g' "$REPO/docs/admin/DEPLOY_ORDER.md")
[ -n "$CHECK" ] || { echo "FAIL the pre-apply check is missing from docs/admin/DEPLOY_ORDER.md"; exit 1; }
counts() { "${P[@]}" -F' ' -c "$CHECK" | tr '\n' ';'; }

build
out=$(suite)
[[ "$out" == *"Expected TENANT_MISMATCH: F-04 B's gap with A's call and customer"* ]] \
  && ok "the cross-business test fails without the migration, at its first case (F-04: B's gap takes A's call)" || bad "without the migration: $(echo "$out" | grep -m1 ERROR)"
[ "$(guard_md5)" = e192ecafa46d8ce2f96e9a77571e92ba ] && ok "production's guard is the version the file expects" || bad "production's guard md5 $(guard_md5)"
before=$(fp)

# ---- the pre-apply check: stops on mismatched rows, changes nothing, never rewrites them (DB-5)
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('7f100000-0000-4000-8000-00000000000a', 'Pre A', 'UTC', true, 'active'), ('7f100000-0000-4000-8000-00000000000b', 'Pre B', 'UTC', true, 'active');
  insert into public.calls (id, business_id, direction, status) values ('7f100000-0000-4000-8000-0000000000a1', '7f100000-0000-4000-8000-00000000000a', 'inbound', 'completed');
  insert into public.knowledge_gaps (id, business_id, question, question_key, call_id) values
  ('7f100000-0000-4000-8000-0000000000c1', '7f100000-0000-4000-8000-00000000000b', 'Pre question', 'pre question', '7f100000-0000-4000-8000-0000000000a1')" > /dev/null
[ "$(counts)" = "knowledge_gaps.call_id 1 0;" ] && ok "the read only check lists 1 knowledge question linked to another business's call" || bad "check [$(counts)]"
fp_seeded=$(fp)
out=$("${P[@]}" -f "$F" 2>&1); code=$?
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = REVIEW_NEEDED ] && [[ "$out" == *"knowledge_gaps.call_id: 1 of another business, 0 missing;"* ]] \
  && [ "$(fp)" = "$fp_seeded" ] && [ "$("${P[@]}" -c "select call_id from public.knowledge_gaps where id = '7f100000-0000-4000-8000-0000000000c1'")" = 7f100000-0000-4000-8000-0000000000a1 ] \
  && ok "the migration stops on it (REVIEW_NEEDED), changes nothing and leaves the row as it was" || bad "cross-business row: code $code, $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -c "update public.knowledge_gaps set call_id = null where id = '7f100000-0000-4000-8000-0000000000c1';
  insert into public.callbacks (id, business_id, appointment_id, reason, priority, status, contact_number) values
  ('7f100000-0000-4000-8000-0000000000d1', '7f100000-0000-4000-8000-00000000000b', '7f100000-0000-4000-8000-0000000000ff', 'other', 'normal', 'scheduled', '+15555550141')" > /dev/null
[ "$(counts)" = "callbacks.appointment_id 0 1;" ] && ok "the read only check lists 1 callback linked to an appointment that does not exist" || bad "check [$(counts)]"
fp_seeded=$(fp)
out=$("${P[@]}" -f "$F" 2>&1); code=$?
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = REVIEW_NEEDED ] && [[ "$out" == *"callbacks.appointment_id: 0 of another business, 1 missing;"* ]] && [ "$(fp)" = "$fp_seeded" ] \
  && ok "the migration stops on it too (REVIEW_NEEDED) and changes nothing" || bad "missing appointment row: code $code, $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -c "delete from public.callbacks where id = '7f100000-0000-4000-8000-0000000000d1'; delete from public.knowledge_gaps where id = '7f100000-0000-4000-8000-0000000000c1';
  delete from public.calls where id = '7f100000-0000-4000-8000-0000000000a1';
  delete from public.businesses where id in ('7f100000-0000-4000-8000-00000000000a', '7f100000-0000-4000-8000-00000000000b')" > /dev/null
[ "$(counts)" = "" ] && [ "$(fp)" = "$before" ] && ok "the read only check lists nothing on clean data" || bad "clean check [$(counts)]"

# ---- apply twice, the test passes; rollback twice restores production's structure; applies again
"${P[@]}" -f "$F" > /dev/null 2>&1 && after=$(fp) && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && [ "$after" != "$before" ] \
  && [ "$("${P[@]}" -c "select count(*) from pg_constraint where convalidated and conname in ('knowledge_gaps_business_call_fkey', 'knowledge_gaps_business_customer_fkey', 'knowledge_gaps_business_item_fkey', 'knowledge_items_business_gap_fkey', 'spam_list_entries_business_incident_fkey', 'spam_incident_events_business_incident_fkey', 'blocked_times_business_connection_fkey', 'callbacks_business_appointment_fkey')")" = 8 ] \
  && ok "applies (8 composite keys, validated), and a second run changes nothing" || bad "apply twice"
[ "$(guard_md5)" = cfa36997455dacb14dd7381b0a36bee5 ] && ok "the guard is the version the file and DEPLOY_ORDER name" || bad "guard md5 after apply $(guard_md5)"
out=$(suite); echo "$out" | grep -o '^PASS .*' && passes=$((passes + 1)) || bad "the cross-business test with the migration: $(echo "$out" | grep -m1 -E 'ERROR|Assert')"
rollback > /dev/null 2>&1 && rollback > /dev/null 2>&1 && [ "$(fp)" = "$before" ] && [ "$(guard_md5)" = e192ecafa46d8ce2f96e9a77571e92ba ] \
  && ok "rollback twice restores production's structure, constraints and guard exactly" || bad "rollback did not restore production's structure"
out=$(suite); [[ "$out" == *"Expected TENANT_MISMATCH"* ]] && ok "after the rollback the test fails again (the gaps are back, as the rollback says)" || bad "after rollback: $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply after rollback"

# ---- the rollback keeps a later file's link kinds working: it refuses while another table's trigger needs one
"${P[@]}" -c "create trigger zz_tenant_links_probe before insert on public.followup_tasks for each row execute function public.zella_tenant_link_guard('call_id:call')" > /dev/null
out=$(rollback 2>&1); [ $? -ne 0 ] && [ "$(echo "$out" | err)" = ROLLBACK_DRIFT ] \
  && ok "the rollback refuses while another table's trigger uses a new link kind (ROLLBACK_DRIFT)" || bad "rollback with a later kind user: $out"
"${P[@]}" -c "drop trigger zz_tenant_links_probe on public.followup_tasks" > /dev/null

# ---- drift: the guard or a re-created trigger changed since
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($GUARD), 'return new;', 'perform 1; return new;'); end \$\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1); [ $? -ne 0 ] && [ "$(echo "$out" | err)" = VERSION_MISMATCH ] && ok "the migration refuses a changed guard (VERSION_MISMATCH)" || bad "migration over drifted guard: $out"
out=$(rollback 2>&1); [ $? -ne 0 ] && [ "$(echo "$out" | err)" = ROLLBACK_DRIFT ] && [ -n "$("${P[@]}" -c "select 1 from pg_constraint where conname = 'callbacks_business_appointment_fkey'")" ] \
  && ok "the rollback refuses a changed guard (ROLLBACK_DRIFT) and keeps the keys" || bad "rollback over drifted guard: $out"
build
"${P[@]}" -c "drop trigger zz_tenant_links on public.callbacks; create trigger zz_tenant_links before insert or update on public.callbacks
  for each row execute function public.zella_tenant_link_guard('customer_id:customer')" > /dev/null
d=$(fp); out=$("${P[@]}" -f "$F" 2>&1)
[ $? -ne 0 ] && [ "$(echo "$out" | err)" = VERSION_MISMATCH ] && [ "$(fp)" = "$d" ] && ok "the migration refuses a callbacks trigger it was not written for (VERSION_MISMATCH), changing nothing" || bad "callbacks trigger drift: $out"

# ---- a parent key another file's foreign key uses (sql/zella_callback_call_tenant_fk.sql adds calls_business_id_id_key) stays
build
"${P[@]}" -c "create unique index calls_business_id_id_key on public.calls (business_id, id);
  alter table public.callbacks add constraint zt3_probe_call_fkey foreign key (business_id, call_id) references public.calls (business_id, id) on delete set null (call_id)" > /dev/null
shared=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && out=$(suite) && echo "$out" | grep -q '^PASS G3' && rollback > /dev/null 2>&1 && [ "$(fp)" = "$shared" ] \
  && ok "with another file's calls key and foreign key in place: applies, passes, and the rollback keeps that key" || bad "shared calls key: $(echo "$out" | grep -m1 ERROR)"

# ---- a busy table: the file waits at most 10 seconds for its locks, never holding one while it waits (LOCK_BUSY)
build
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qc "begin; lock table public.calls in share row exclusive mode; select pg_sleep(30); commit" > /dev/null 2>&1 &
holder=$!
for i in $(seq 1 50); do [ -n "$("${P[@]}" -c "select 1 from pg_locks l join pg_class c on c.oid = l.relation where c.relname = 'calls' and l.mode = 'ShareRowExclusiveLock' and l.granted")" ] && break; sleep 0.1; done
out=$("${P[@]}" -f "$F" 2>&1); code=$?
kill "$holder" 2> /dev/null; wait "$holder" 2> /dev/null
"${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid()" > /dev/null
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = LOCK_BUSY ] && [ "$(fp)" = "$before" ] \
  && ok "while calls is busy the migration stops with LOCK_BUSY after 10 seconds and changes nothing" || bad "busy table: code $code, $(echo "$out" | grep -m1 ERROR)"

# ---- read committed and the schema change lock
build
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" || bad "$(basename "$f") does not take the schema change lock"
  out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1)
  [ $? -ne 0 ] && [ "$(echo "$out" | err)" = ISOLATION_REQUIRED ] || bad "$(basename "$f") at repeatable read: $out"
done
[ "$(fp)" = "$before" ] && ok "both files take the schema change lock and refuse to run unless read committed (ISOLATION_REQUIRED), changing nothing" || bad "a refused run changed something"

echo; echo "$passes passed, $fails failed"; [ $fails = 0 ]
