#!/usr/bin/env bash
# sql/zella_merge_opt_out_backfill.sql (owner decision D-261, 8 Dec 2026; NN-8) and its rollback, on ISOLATED copies of
# production (tests/lib/build_live.sh) with the messaging safety base and #728's files, never production (QA-1). Made up
# data (SEC-4); nothing is sent (NN-3). Merges are made before sql/zella_merge_keeps_opt_out.sql with production's own
# zella_merge_customers (fixture.sql: S1 to S7 and X). Checks:
#   - the read-only sizing check (sql/checks/merge_opt_out_backfill_count.sql) runs in a read-only transaction, has no
#     writing statement, and gives what the backfill then does (10 earlier merges, 2 opt-ins to mark, 6 opt-outs to carry,
#     2 businesses);
#   - before sql/zella_merge_keeps_opt_out.sql the file refuses (VERSION_MISMATCH), changing nothing; outside read
#     committed it refuses (ISOLATION_REQUIRED);
#   - after #728's merge file, the bug: S1, S2 and S6 read as opted in (a merge undid their opt-out);
#   - the file: S1, S2 and S6 read as opted out, each by one carried row on the kept customer in its own business, dated
#     at its merge; S3 (a START after the merge), S4 (no opt-out) and S7 (the known limit: an opt-out on the dropped
#     record's number only) stay opted in; S5's future-dated moved opt-in is marked with its merge (the ledger confirms
#     it); T and V (one customer absorbing two records, the backend review of bba58d3e): carried at each merge, the
#     kept state at the second merge including the first carry, and moved rows judged only at their own merge (V's
#     future-dated opt-in marked); the planted row X in business A naming business B's record is untouched; structure
#     unchanged;
#   - it runs twice (same rows); a merge made after #728 (S8, its own carry) gets nothing more;
#   - the rollback gives back every consent row exactly (content, all columns), twice; the file applies again to the same
#     rows; a carried row or a mark changed since, or a marked row a later merge moved, stops the rollback
#     (ROLLBACK_DRIFT), changing nothing; a marked row's merged_from in capitals is the same record (zella_evidence_uuid,
#     as the apply reads it), and the rollback takes its mark off exactly;
#   - a business's customer-structure lock held elsewhere: the file stops within its 2 second lock timeout, nothing
#     changed;
#   - the keys reserved to this file (the tenant specialist's probe on #728): a member's consent with backfill,
#     backfill_mark and backfill_merge in its evidence is stored without them; a row already holding one (as before
#     #728's guard) stops the file (PRECONDITION), nothing changed; with such rows present ({"backfill_mark": 1},
#     {"backfill_mark": {}}, a backfill tag naming no ledger merge) the rollback still runs, removes exactly this file's
#     rows and marks, and leaves those rows exactly as they were.
#   ZTEST_DB and ZPG_TEMPLATE (run-unique by default) choose the names; both are claimed for the whole run and only
#   databases this run made are dropped, by OID (tests/lib/name_claim.sh); a database name that already exists is
#   refused up front.
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
# Two runs, one after the other (23 Dec 2026): on the state #728 was written for (before sql/zella_message_caller_match.sql,
# with the messaging safety order applied here), and on production just before #728's files, where that order is already applied. A check
# about a file production already has belongs to the first run only (ZBASE=past). ZBASE=past or now runs one of them.
if [ -z "${ZBASE:-}" ]; then
  rc=0; for z in past now; do echo "---- base: $z"; ZBASE=$z "$0" "$@" || rc=1; done
  echo "NOT RUN on production now: it repairs merges made by the function #728 replaced, and production has no such merge to repair"; exit $rc
fi
# "now" is production just before #728's own files (applied 23 Dec 2026), the first of which is the tie file
UNTIL=(--until zella_consent_tie_opt_out); [ "$ZBASE" = past ] && UNTIL=(--until zella_message_caller_match)
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/merge_opt_out_backfill"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
RID=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-8)   # run-unique default names
DB=${ZTEST_DB:-zmob_$RID}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmob_tpl_$RID}
[[ "$DB" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: ZTEST_DB is not a test database name: '$DB' (z..., lower case, at most 41 characters)" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
F="$REPO/sql/zella_merge_opt_out_backfill.sql"; RB="$REPO/sql/rollback/zella_merge_opt_out_backfill_rollback.sql"
CNT="$REPO/sql/checks/merge_opt_out_backfill_count.sql"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# this run's own databases (tests/lib/name_claim.sh, #740, replacing this suite's create-then-drop-by-name harness): the
# database and the template are claimed for the whole run; only what this run made is dropped, by OID; the library owns
# the EXIT trap and this script sets ZCLAIM_STATUS
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
FPFAIL=$(mktemp); zclaim_on_exit() { rm -f "${FPFAIL:-}"; }
finish() { [ -s "$FPFAIL" ] && bad "the structure fingerprint could not be read ($(sort -u "$FPFAIL" | head -3 | tr '\n' ' ')); every check comparing fingerprints is void"
  [ -s "$ZCLAIM_FAILS" ] && bad "$(wc -l < "$ZCLAIM_FAILS") failure(s) outside the checks: $(head -3 "$ZCLAIM_FAILS" | tr '\n' ' ')"
  rm -f "$FPFAIL"; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"; }
zclaim_build "${UNTIL[@]}" > /dev/null || { bad "build (what it made is dropped by its recorded OID)"; finish; }
err() { "${P[@]}" -d "$DB" "${@:2}" -f "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: +canceling statement due to lock timeout.*/LOCK_TIMEOUT/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1 | tail -1; }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
# a fingerprint that can't be read fails the run (#292's run.sh; CodeAnt-prep review on #728): piped straight into
# md5sum, two failed reads hashed alike and an "unchanged" check passed vacuously. The failure is recorded, finish fails
# the run, and the value given back is unique, so it matches nothing
fp() { local out; if out=$("${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" 2> /dev/null) && [ -n "$out" ]; then
    printf '%s\n' "$out" | md5sum | cut -c1-32
  else echo "$DB" >> "$FPFAIL"; echo "FP_FAILED_${RANDOM}_${RANDOM}_$(date +%s%N)"; fi; }
# every consent row, every column but its generated id (a carried row made again gets a new one)
ROWS="select count(*) || ':' || md5(coalesce(string_agg((to_jsonb(c) - 'id')::text, ',' order by (to_jsonb(c) - 'id')::text), '')) from public.contact_consents c"
X="b7280000-0000-0000-0000-0000000000"
ST="select string_agg(right(x.id::text, 2) || '=' || coalesce(public.zella_consent_latest(x.business_id, x.id, public.zella_digits(x.phone), lower(x.email), 'sms', 'marketing'), '-'), ' ' order by x.id)
      from public.customers x where x.id::text like 'b7280000-0000-0000-0000-0000000000_1'"
. "$REPO/tests/lib/messaging_safety_base.sh"
zella_messaging_safety_base "$DB" || { bad "messaging safety base"; finish; }
for f in zella_merge_ledger zella_consent_tie_opt_out; do [ -z "$(err "$REPO/sql/$f.sql")" ] || { bad "$f: $(err "$REPO/sql/$f.sql")"; finish; }; done
out=$("${P[@]}" -d "$DB" -f "$HERE/fixture.sql" 2>&1); grep -qx 'FIXTURE OK' <<< "$out" || { bad "fixture (merges with production's zella_merge_customers)"; finish; }

# the read-only sizing check, on production's state (before any #728 merge file)
code=$(grep -v '^[[:space:]]*--' "$CNT"); [ -n "$code" ] || bad "the sizing check could not be read"
if grep -qiwE 'insert|update|delete|create|alter|drop|grant|revoke|truncate|perform|call|copy|lock|set' <<< "$code"; then bad "the sizing check holds a writing statement"; fi
c=$("${P[@]}" -d "$DB" -c "begin read only" -f "$CNT" -c "rollback" 2>&1)
[ "$c" = "10|2|6|2" ] && ok "the sizing check (read only, no writing statement): 10 earlier merges, 2 opt-ins to mark, 6 opt-outs to carry, 2 businesses" || bad "sizing check: [$c]"
# before #728's merge file: refused, nothing changed
C=$(q "$ROWS"); [ "$(err "$F")" = VERSION_MISMATCH ] && [ "$(q "$ROWS")" = "$C" ] && ok "before sql/zella_merge_keeps_opt_out.sql it refuses (VERSION_MISMATCH), nothing changed" || bad "dependency guard: $(err "$F")"
[ -z "$(err "$REPO/sql/zella_merge_keeps_opt_out.sql")" ] || { bad "#728's merge file"; finish; }
t "the bug, after #728's merge file alone: S1, S2 and S6 read as opted in (a merge made before it undid their opt-out)" "$ST" "11=opted_in 21=opted_in 31=opted_in 41=opted_in 51=opted_out 61=opted_in 71=opted_in c1=opted_in d1=opted_in"
# the keys reserved to this file: a member's evidence never keeps them (the consent write guard strips them)
member() { "${P[@]}" -d "$DB" -c "select set_config('request.jwt.claims', json_build_object('sub', '${X}$1', 'role', 'authenticated', 'aal', 'aal2')::text, false)" \
    -c "set role authenticated" -c "select public.zella_record_consent('${X}$2', 'email', 'opted_in', 'staff', '${X}$3', null, null, 'marketing', null, '$4'::jsonb)" > /dev/null 2>&1; }
member e2 a2 61 "{\"backfill_mark\": {}, \"backfill\": \"zella_merge_opt_out_backfill\", \"backfill_merge\": \"${X}62\", \"note\": \"member\"}" || bad "member consent"
t "a member's consent with backfill, backfill_mark and backfill_merge in its evidence is stored without them" \
  "select string_agg(evidence::text, ' ') from public.contact_consents where customer_id = '${X}61' and channel = 'email'" '{"note": "member"}'
# a row that already holds one of them (written before #728's guard; planted here by an update, which the guard
# doesn't see): the file refuses before anything, nothing changed
plant() { local id; id=$(q "insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('${X}$1', '${X}$2', 'email', 'transactional', 'opted_in', 'staff') returning id")
  q "update public.contact_consents set evidence = '$3'::jsonb where id = '$id'" > /dev/null; echo "$id"; }
pid=$(plant a2 61 '{"backfill_mark": 1}'); C=$(q "$ROWS")
[ "$(q "select evidence::text from public.contact_consents where id = '$pid'")" = '{"backfill_mark": 1}' ] && [ "$(err "$F")" = PRECONDITION ] && [ "$(q "$ROWS")" = "$C" ] && ok "a row already holding backfill_mark stops the file (PRECONDITION), nothing changed" || bad "precondition: $(err "$F")"
q "delete from public.contact_consents where id = '$pid'" > /dev/null
C0=$(q "$ROWS"); F0=$(fp)
[ "$(err "$F" -c 'set default_transaction_isolation = serializable')" = ISOLATION_REQUIRED ] && [ "$(q "$ROWS")" = "$C0" ] && ok "refuses outside read committed (ISOLATION_REQUIRED), nothing changed" || bad "isolation guard"

[ -z "$(err "$F")" ] || { bad "apply: $(err "$F")"; finish; }
t "after the file: S1, S2, S6, T and V opted out; S3 (a START after the merge), S4 (no opt-out) and S7 (the known limit) still opted in; S5 opted out" "$ST" "11=opted_out 21=opted_out 31=opted_in 41=opted_in 51=opted_out 61=opted_out 71=opted_in c1=opted_out d1=opted_out"
t "one carried row each for S1 (from the dropped record), S2 (from the kept record), S6 and V, two for T (from DC2 at the first merge, then from KC1 at the second), on the kept customer, in its own business, dated at its merge, 'system'" \
  "select string_agg(right(c.customer_id::text, 2) || ':' || right(c.business_id::text, 2) || ':' || right(c.evidence ->> 'from', 2) || ':' || (c.recorded_at = m.merged_at) || ':' || c.source || ':' || (c.evidence -> 'carried_by_merge')::text, ' ' order by c.customer_id, c.evidence ->> 'from')
     from public.contact_consents c join public.zella_customer_merges m on m.business_id = c.business_id and m.dropped_id::text = c.evidence ->> 'backfill_merge'
    where c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'" "11:a1:12:true:system:true 21:a1:21:true:system:true 61:a2:62:true:system:true c1:a1:c1:true:system:true c1:a1:c2:true:system:true d1:a1:d2:true:system:true"
t "V: DD3's opt-in dated tomorrow is marked with its merge (it never counts), and nothing more is carried at that merge" \
  "select count(*) filter (where c.evidence -> 'backfill_mark' ->> 'merge_of' = '${X}d3' and c.status = 'opted_in') || ':' || count(*) filter (where c.evidence ->> 'backfill_merge' = '${X}d3')
     from public.contact_consents c where c.customer_id = '${X}d1'" "1:0"
t "S5: the future-dated moved opt-in is marked with its merge, and the merge ledger confirms the mark (it never counts)" \
  "select count(*) || ':' || bool_and(public.zella_merge_marker_time(c.business_id, c.evidence) is not null) || ':' || bool_and(c.evidence -> 'backfill_mark' -> 'merged_at' = c.evidence -> 'merged_at')
     from public.contact_consents c where c.evidence ? 'backfill_mark' and c.customer_id = '${X}51'" "1:true:true"
t "cross-business: the row in business A naming business B's merged record is untouched; no row of one business names another's customer" \
  "select (select evidence::text from public.contact_consents where customer_id = '${X}41' and channel = 'email') || '|' ||
          (select count(*) from public.contact_consents c join public.customers x on x.id = c.customer_id where c.business_id <> x.business_id)" \
  '{"merged_from": "b7280000-0000-0000-0000-000000000062"}|0'
[ "$(fp)" = "$F0" ] && ok "no structure changes (no table, function, trigger, grant or policy)" || bad "structure changed"
C1=$(q "$ROWS")
[ -z "$(err "$F")" ] && [ "$(q "$ROWS")" = "$C1" ] && ok "runs twice: the second run marks and adds nothing" || bad "second run: $(err "$F")"

[ -z "$(err "$RB")" ] && [ "$(q "$ROWS")" = "$C0" ] && [ "$(fp)" = "$F0" ] && ok "the rollback gives back every consent row exactly (all columns), the structure unchanged" || bad "rollback: $(err "$RB")"
[ -z "$(err "$RB")" ] && [ "$(q "$ROWS")" = "$C0" ] && ok "the rollback runs twice" || bad "second rollback: $(err "$RB")"
[ -z "$(err "$F")" ] && [ "$(q "$ROWS")" = "$C1" ] && ok "applies again after the rollback, the same rows" || bad "re-apply: $(err "$F")"
# a carried row changed since (as a later merge moving it would): the rollback refuses, nothing changed
q "update public.contact_consents set evidence = evidence || '{\"merge_of\": \"${X}99\"}' where customer_id = '${X}11' and evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'" > /dev/null
D=$(q "$ROWS"); [ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(q "$ROWS")" = "$D" ] && ok "a carried row changed since stops the rollback (ROLLBACK_DRIFT), nothing changed" || bad "changed carried row: $(err "$RB")"
q "update public.contact_consents set evidence = evidence - 'merge_of' where customer_id = '${X}11' and evidence ->> 'backfill' = 'zella_merge_opt_out_backfill'" > /dev/null
# a mark with another merge time since: refused, nothing changed
q "update public.contact_consents set evidence = jsonb_set(evidence, '{merged_at}', '\"2026-01-01T00:00:00+00:00\"') where evidence ? 'backfill_mark'" > /dev/null
D=$(q "$ROWS"); [ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(q "$ROWS")" = "$D" ] && ok "a mark with another merge time since stops the rollback (ROLLBACK_DRIFT), nothing changed" || bad "changed mark: $(err "$RB")"
q "update public.contact_consents set evidence = jsonb_set(evidence, '{merged_at}', evidence -> 'backfill_mark' -> 'merged_at') where evidence ? 'backfill_mark'" > /dev/null
[ "$(q "$ROWS")" = "$C1" ] && [ -z "$(err "$RB")" ] && [ "$(q "$ROWS")" = "$C0" ] && ok "with both put back, the rollback runs, exactly" || bad "rollback after the drift cases: $(err "$RB")"
# merged_from is read with zella_evidence_uuid on both sides, as the apply matched it (tenant review of bba58d3e): S5's
# row with its merged_from in capitals is marked, and the rollback takes the mark off exactly (as text it read as drift)
MF="update public.contact_consents set evidence = jsonb_set(evidence, '{merged_from}', to_jsonb(%s(evidence ->> 'merged_from'))) where customer_id = '${X}51' and evidence ? 'merged_from'"
q "$(printf "$MF" upper)" > /dev/null; CU=$(q "$ROWS")
[ -z "$(err "$F")" ] && [ "$(q "select count(*) from public.contact_consents where customer_id = '${X}51' and evidence ? 'backfill_mark' and evidence ->> 'merged_from' ~ '[A-F]'")" = 1 ] \
  && [ -z "$(err "$RB")" ] && [ "$(q "$ROWS")" = "$CU" ] && ok "a marked row whose merged_from is in capitals: marked, and the rollback takes the mark off exactly" || bad "capitals: $(err "$RB")"
q "$(printf "$MF" lower)" > /dev/null; [ "$(q "$ROWS")" = "$C0" ] || bad "capitals put back"
# a later merge moved the marked row (merged_from names another record): still refused, nothing changed
[ -z "$(err "$F")" ] || bad "apply before the moved-row case: $(err "$F")"
q "update public.contact_consents set evidence = jsonb_set(evidence, '{merged_from}', '\"${X}98\"') where evidence ? 'backfill_mark'" > /dev/null
D=$(q "$ROWS"); [ "$(err "$RB")" = ROLLBACK_DRIFT ] && [ "$(q "$ROWS")" = "$D" ] && ok "a marked row a later merge moved (merged_from names another record) stops the rollback (ROLLBACK_DRIFT), nothing changed" || bad "moved mark: $(err "$RB")"
q "update public.contact_consents set evidence = jsonb_set(evidence, '{merged_from}', evidence -> 'backfill_mark' -> 'merge_of') where evidence ? 'backfill_mark'" > /dev/null
[ "$(q "$ROWS")" = "$C1" ] && [ -z "$(err "$RB")" ] && [ "$(q "$ROWS")" = "$C0" ] || bad "rollback after the moved-row case: $(err "$RB")"

# a business's customer-structure lock held elsewhere (a merge running): the file waits at most 2 seconds, then stops
"${P[@]}" -d "$DB" -c "begin" -c "select pg_advisory_xact_lock(hashtextextended('zella_merge|${X}a2', 0))" -c "select pg_sleep(6)" -c "commit" > /dev/null 2>&1 & hp=$!
for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and query = 'select pg_sleep(6)'")" -gt 0 ] && break; sleep 0.1; done
t0=$(date +%s%N); e=$(err "$F"); ms=$(( ($(date +%s%N) - t0) / 1000000 )); wait $hp
[ "$e" = LOCK_TIMEOUT ] && [ "$ms" -lt 5000 ] && [ "$(q "$ROWS")" = "$C0" ] && ok "a merge lock held in business B: the file stops in ${ms} ms (lock timeout), nothing changed" || bad "under a held lock: [$e] ${ms} ms"
[ -z "$(err "$F")" ] && [ "$(q "$ROWS")" = "$C1" ] || bad "apply when quiet"

# a merge made after #728's merge file (S8: it carries its own opt-out): the backfill adds nothing for it
q "insert into public.customers (id, business_id, first_name, status, phone) values ('${X}81', '${X}a1', 'Kept 8', 'active', '+15555558100'), ('${X}82', '${X}a1', 'Dropped 8', 'active', '+15555558200');
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at) values
     ('${X}a1', '${X}82', 'sms', 'marketing', 'opted_out', 'staff', now() - interval '3 days'), ('${X}a1', '${X}81', 'sms', 'marketing', 'opted_in', 'staff', now() - interval '2 days')" > /dev/null
"${P[@]}" -d "$DB" -c "select set_config('request.jwt.claims', json_build_object('sub', '${X}e1', 'role', 'authenticated', 'aal', 'aal2')::text, false)" \
  -c "set role authenticated" -c "select public.zella_merge_customers('${X}a1', '${X}81', '${X}82')" > /dev/null 2>&1 || bad "S8 merge"
C2=$(q "$ROWS")
[ "$(q "select count(*) from public.contact_consents where customer_id = '${X}81' and evidence ->> 'carried_by_merge' = 'true'")" = 1 ] && [ -z "$(err "$F")" ] && [ "$(q "$ROWS")" = "$C2" ] \
  && ok "a merge made after #728's merge file carries its own opt-out; the backfill then adds and marks nothing" || bad "S8: $(err "$F")"
# rows holding this file's keys that are not its own (as from before #728's guard): the rollback neither stops on them
# nor touches them, and removes exactly this file's rows and marks
p1=$(plant a2 61 '{"backfill_mark": 1, "note": "p1"}'); p2=$(plant a2 61 '{"backfill_mark": {}, "note": "p2"}')
p3=$(plant a1 41 '{"backfill": "zella_merge_opt_out_backfill", "backfill_merge": "x", "note": "p3"}')
PL="select string_agg(evidence::text, ' ' order by evidence ->> 'note') from public.contact_consents where id in ('$p1', '$p2', '$p3')"
PB=$(q "$PL"); OURS="select count(*) from public.contact_consents c where (c.evidence ->> 'backfill' = 'zella_merge_opt_out_backfill' and c.evidence ->> 'backfill_merge' <> 'x') or c.evidence -> 'backfill_mark' ? 'merge_of'"
e=$(err "$RB")
[ -z "$e" ] && [ "$(q "$PL")" = "$PB" ] && [ "$(q "$OURS")" = 0 ] && [ "$(q "select count(*) from public.contact_consents")" = "$(( $(echo "$C2" | cut -d: -f1) - 6 + 3 ))" ] \
  && ok "with other rows holding its keys ({\"backfill_mark\": 1}, {\"backfill_mark\": {}}, a tag naming no merge), the rollback runs, removes exactly its 6 rows and 2 marks, and leaves those rows exactly as they were" \
  || bad "rollback beside other rows with its keys: [$e] planted before [$PB] after [$(q "$PL")] ours left $(q "$OURS")"
[ "$(err "$F")" = PRECONDITION ] && ok "and with them there, the file refuses to run again (PRECONDITION)" || bad "re-apply beside them: $(err "$F")"
finish
