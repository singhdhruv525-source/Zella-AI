#!/usr/bin/env bash
# sql/zella_retention_real_transcripts.sql on an ISOLATED copy of production's structure (tests/lib/build_live.sh), never
# production (QA-1). Made up businesses and calls only (SEC-4). BEFORE=1 runs the same checks without the file: the red run.
# Checks: a call that holds only a marker in place of its transcript (more than 1000 of them, older than everything else)
# is not listed, counted, audited or changed; the real old transcripts behind them go, also words that only start like a
# marker; a second run does nothing; the switch, the pending legal review, the legal hold and the period still win; a run
# takes no call twice even when a trigger writes the words back; the copies queued at the voice provider are the same as
# before the file; the approved purge runs skip markers, also a run asked for before the file; every marker the database
# writes is known; grants; apply twice, exact rollback, twice, apply again; drift, isolation and lock refusals.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; N=zella_retention_real_transcripts
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" $N   # just before the file, then production now with nothing applied
DB=zretreal_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zretreal_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; for d in "$DB" "${DB}_x"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
PG=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1); P=("${PG[@]}" -d "$DB")
trap '"${PG[@]}" -d postgres -c "drop database if exists ${DB}_x with (force)" -c "drop database if exists $DB with (force)" > /dev/null 2>&1
      [ "$ZPG_TEMPLATE" != "zretreal_tpl_$$" ] || "${PG[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
err() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+).*$/\1/'; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
apply() { [ "${BEFORE:-0}" = 1 ] || "${P[@]}" -f "$F" > /dev/null 2>&1; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
[ "${BEFORE:-0}" = 1 ] || [ -f "$F" ] || { echo "FAIL $F is missing"; exit 1; }

# ---------- calls ----------
A=7e700000-0000-0000-0000-0000000000a1; H=7e700000-0000-0000-0000-0000000000b1; ADM=7e700000-0000-0000-0000-000000000001
M1="Not kept. Call transcripts are off for this business."; M2="Not kept. The caller asked not to be recorded."
M3="Not kept. The call ended before the opening finished."; M4="Removed under the retention policy."
# written as they are stored today (triggers off); recording is off for both businesses, as in production
q "set session_replication_role = replica;
  insert into auth.users (id, email) values ('$ADM', 'owner@retention.test');
  insert into public.platform_admins (user_id, role, is_active) values ('$ADM', 'zella_owner', true);
  insert into public.businesses (id, name) values ('$A', 'Real Words Salon'), ('$H', 'Held Salon');
  insert into public.legal_holds (business_id, reason, placed_by) values ('$H', 'Counsel asked', '$ADM');
  create function pg_temp.c(biz uuid, ext text, words text, days numeric, rec text default null) returns void language sql as \$\$
    insert into public.calls (business_id, direction, status, from_number, external_call_id, transcript, recording_url, created_at, ended_at, ai_handled, duration_seconds)
    values (biz, 'inbound', 'answered', '+15125550123', ext, words, rec, date_trunc('day', now()) - days * interval '1 day', date_trunc('day', now()) - days * interval '1 day', true, 60) \$\$;
  select count(pg_temp.c('$A', 'mark-' || n, (array['$M1', '$M2', '$M3', '$M4', '', '   '])[1 + n % 6], 200)) from generate_series(1, 1500) n;
  select pg_temp.c('$A', 'real-1', 'Hi, I would like to book a cut.', 120), pg_temp.c('$A', 'real-2', '$M1 The caller then said goodbye.', 110),
         pg_temp.c('$A', 'real-3', 'Not kept. That is what the last person told me.', 110), pg_temp.c('$A', 'real-4', 'removed under the retention policy.', 110),
         pg_temp.c('$A', 'real-5', 'Caller: \"$M4\"', 100), pg_temp.c('$A', 'edge-89', 'Still within its period', 89), pg_temp.c('$A', 'new-1', 'A recent call', 10),
         pg_temp.c('$H', 'held-1', 'Words on hold', 150), pg_temp.c('$H', 'held-2', '$M1', 150);
  select count(pg_temp.c('$A', 'rec-' || n, null, 60, 'https://storage.vapi.ai/x.wav')) from generate_series(1, 2300) n;
  select pg_temp.c('$H', 'rec-held', null, 60, 'https://storage.vapi.ai/x.wav');
  insert into public.sms_messages (business_id, direction, to_number, message_body, created_at) values ('$A', 'outbound', '+15125550123', 'Old text', now() - interval '900 days')" > /dev/null
[ "$(q "select count(*) from public.calls")" = 3810 ] || { bad "fixtures: $(q "select count(*) from public.calls")"; exit 1; }
switch() { q "begin; set local zella.retention_switch = 'on'; update public.platform_settings set value = '$1' where key = 'retention_purge_enabled'; commit" > /dev/null; }
legal() { q "update public.data_retention_policies set legal_status = '$2' where data_class = '$1'" > /dev/null; }
run() { q "select public.zella_retention_auto_run()"; }
ALL="select md5(string_agg(external_call_id || '|' || coalesce(transcript, '-') || '|' || coalesce(recording_url, '-'), E'\n' order by external_call_id)) from public.calls"
MARKS="select md5(string_agg(external_call_id || '|' || transcript || '|' || updated_at, E'\n' order by external_call_id)) from public.calls where external_call_id ~ '^mark-|^held-'"
CAND="select coalesce(string_agg(c.external_call_id, ',' order by c.external_call_id), '') from public.zella_retention_candidates('call_transcripts', now() - interval '90 days') x join public.calls c on c.id = x.row_id"
OTHER="select md5(coalesce(string_agg(k || row_id || dated, ',' order by k, row_id), '')) from unnest(array['call_recordings', 'message_bodies', 'audit_logs', 'documents_replaced', 'documents_owner_id_verified', 'documents_cancelled_business', 'cancelled_business']) k,
  lateral public.zella_retention_candidates(k, now() - interval '30 days')"
a0=$(q "$ALL"); m0=$(q "$MARKS"); other0=$(q "$OTHER")
# what the version before the file queues at the voice provider, on a copy
queued() { "${PG[@]}" -d "$1" -c "select count(*) || ' ' || md5(coalesce(string_agg(business_id || external_id || reason || status, ',' order by external_id), '')) from public.provider_deletions"; }
"${PG[@]}" -d postgres -c "create database ${DB}_x template $DB" > /dev/null
"${PG[@]}" -d "${DB}_x" -c "begin; set local zella.retention_switch = 'on'; update public.platform_settings set value = 'true' where key = 'retention_purge_enabled'; commit" \
  -c "update public.data_retention_policies set legal_status = 'approved' where data_class like 'call%'" -c "select public.zella_retention_auto_run()" > /dev/null
Q0=$(queued "${DB}_x"); "${PG[@]}" -d postgres -c "drop database ${DB}_x" > /dev/null
# an approved purge run asked for before the file: it listed the 1000 oldest, all markers but the last (put in by hand)
RUN=$(q "insert into public.retention_purge_runs (data_class, requested_by, request_reason, cutoff, items, item_count, status, owner_approved_by, owner_approved_at)
  select 'call_transcripts', '$ADM', 'Asked before the file', now() - interval '90 days', jsonb_agg(jsonb_build_object('source', 'calls', 'id', id)), count(*), 'approved', '$ADM', now()
    from public.calls where external_call_id in ('mark-1', 'mark-2', 'mark-3', 'real-5') returning id" | head -1)

# ---------- apply ----------
if [ "${BEFORE:-0}" != 1 ] && ! zown_now; then
  S0=$(fp)
  is "refused at any isolation but read committed" "$( (echo "set default_transaction_isolation = 'repeatable read';"; cat "$F") | "${P[@]}" 2>&1 | err)" ISOLATION_REQUIRED
  q "create function public.zella_transcript_kept(p_transcript text) returns boolean language sql as 'select true'" > /dev/null; S=$(fp)
  is "another function of the new one's name stops the file" "$("${P[@]}" -f "$F" 2>&1 | err)" VERSION_MISMATCH; is "and nothing changes" "$(fp)" "$S"
  q "drop function public.zella_transcript_kept(text)" > /dev/null
  for fn in "zella_retention_candidates(text,timestamptz)" "zella_retention_auto_run()"; do
    q "alter function public.$fn cost 77" > /dev/null; S=$(fp)
    is "a changed ${fn%%(*} stops the file" "$("${P[@]}" -f "$F" 2>&1 | err)" VERSION_MISMATCH; is "and nothing changes" "$(fp)" "$S"
    q "alter function public.$fn cost 100" > /dev/null
  done
  is "the copy is as it was" "$(fp)" "$S0"
  apply && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
  S1=$(fp); apply; is "applies again, changing nothing" "$(fp)" "$S1"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback restores the structure exactly" "$(fp)" "$S0"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback runs twice" "$(fp)" "$S0"
  is "and leaves no archive rows" "$(q "select count(*) from public.zella_function_archive where migration = '$N'")" 0
  apply; is "applies again after the rollback" "$(fp)" "$S1"
fi
is "applying removes nothing" "$(q "$ALL")" "$a0"

# ---------- what is listed ----------
is "only real transcripts past their period are listed; 1500 markers and blanks, a hold and newer calls are not" "$(q "$CAND")" "real-1,real-2,real-3,real-4,real-5"
is "the dry run counts the same" "$(q "select public.zella_retention_preview('$ADM', 'call_transcripts', 25) ->> 'count'")" 5
is "every other kind of data is listed as before" "$(q "$OTHER")" "$other0"
is "a marker counts only as the whole text" "$(q "select string_agg(public.zella_transcript_kept(t)::text, ',' order by n) from unnest(array['$M1', '$M2', '$M3', '$M4', null, '', '  ', '$M1 ', 'not kept. The caller asked not to be recorded.', '$M4 $M4', 'Hello']) with ordinality u(t, n)")" \
  "false,false,false,false,false,false,false,true,true,true,true"
# the texts are read from the functions that write them, so a new marker that isn't known here turns this red
WRITTEN=$(q "select string_agg(distinct m[1], '|' order by m[1]) from pg_proc p, regexp_matches(p.prosrc, '''((?:Not kept\.|Removed under the)[^'']*)''', 'g') m where p.pronamespace = 'public'::regnamespace and p.proname <> 'zella_transcript_kept'")
is "the database writes these four markers" "$WRITTEN" "$M1|$M3|$M2|$M4"
is "and knows each of them" "$(q "select count(*) from regexp_split_to_table('$WRITTEN', '\|') m where public.zella_transcript_kept(m)")" 0

# ---------- the switch and the legal review ----------
is "switched off: nothing happens" "$(run)" '{"skipped": "switched_off"}'
switch true
is "pending legal review: nothing happens" "$(run)" '{"call_recordings": "legal_review_pending", "call_transcripts": "legal_review_pending"}'
is "no call changed" "$(q "$ALL")" "$a0"

# ---------- a trigger that writes the words back: no call is taken twice, nothing is counted or audited ----------
legal call_transcripts approved
q "create table public.zt_seen (id uuid); create function public.zt_back() returns trigger language plpgsql as \$\$ begin insert into public.zt_seen values (new.id); new.transcript := old.transcript; return new; end \$\$;
   create trigger zzz_zt_back before update of transcript on public.calls for each row execute function public.zt_back()" > /dev/null
r=$(run); is "a removal that is written back is not counted" "$r" '{"call_recordings": "legal_review_pending", "call_transcripts": 0}'
is "each of the 5 calls was taken once in the run" "$(q "select count(*) || '/' || count(distinct id) from public.zt_seen")" 5/5
is "and nothing is audited" "$(q "select count(*) from public.audit_logs where action = 'retention.auto_purge'")" 0
q "drop trigger zzz_zt_back on public.calls; drop function public.zt_back(); drop table public.zt_seen" > /dev/null

# ---------- the purge run asked for before the file ----------
r=$(q "select r ->> 'status' || '/' || (r ->> 'removed_count') || '/' || (r ->> 'item_count') from public.zella_retention_run_execute('$ADM', '$RUN', 'PURGE 4') r")
is "a purge run asked for before the file removes the one real transcript it listed and skips the 3 markers" "$r" done/1/4
is "the call it removed holds the marker" "$(q "select count(*) from public.calls where external_call_id = 'real-5' and transcript in ('$M1', '$M4')")" 1

# ---------- the daily run ----------
r=$(run); is "the 4 real transcripts behind 1500 markers go in one run" "$r" '{"call_recordings": "legal_review_pending", "call_transcripts": 4}'
is "none of their words is left" "$(q "select count(*) from public.calls where external_call_id like 'real-%' and transcript not in ('$M1', '$M4')")" 0
is "audited with the real number" "$(q "select string_agg(new_data ->> 'removed', ',') from public.audit_logs where action = 'retention.auto_purge'")" 4
is "no marker call and no call on hold was touched" "$(q "$MARKS")" "$m0"
is "a call within its period, a new one and one on hold keep their words" "$(q "select string_agg(transcript, '|' order by external_call_id) from public.calls where external_call_id in ('edge-89', 'new-1', 'held-1')")" "Still within its period|Words on hold|A recent call"
s=$(q "$ALL"); r=$(run); is "a second run removes nothing" "$r" '{"call_recordings": "legal_review_pending", "call_transcripts": 0}'
is "changes nothing" "$(q "$ALL")" "$s"; is "and audits nothing" "$(q "select count(*) from public.audit_logs where action = 'retention.auto_purge'")" 1
is "a purge run with only markers left is refused" "$(q "select public.zella_retention_run_request('$ADM', 'call_transcripts', 'Nothing real left')" | err)" NOTHING_TO_PURGE
q "update public.legal_holds set released_at = now() where business_id = '$H'" > /dev/null
is "once the hold is released its real transcript goes, its marker doesn't count" "$(run)" '{"call_recordings": "legal_review_pending", "call_transcripts": 1}'
q "update public.legal_holds set released_at = null where business_id = '$H'" > /dev/null

# ---------- recordings and the voice provider's copy ----------
legal call_recordings approved
r=$(run); is "2300 recordings of the same day go over 3 batches; the calls are queued at the voice provider" "$r" "{\"vapi_queued\": ${Q0%% *}, \"call_recordings\": 2300, \"call_transcripts\": 0}"
is "exactly the calls the version before the file queued" "$(queued "$DB")" "$Q0"
is "a recording on hold stays" "$(q "select recording_url is not null from public.calls where external_call_id = 'rec-held'")" t
is "a second run does nothing" "$(run)" '{"vapi_queued": 0, "call_recordings": 0, "call_transcripts": 0}'

# ---------- who may call it ----------
is "the new function is for the server only" "$(q "select string_agg(has_function_privilege(r, 'public.zella_transcript_kept(text)', 'execute')::text, ',' order by n) from unnest(array['anon', 'authenticated', 'service_role']) with ordinality u(r, n)")" "false,false,true"

# ---------- the rollback's refusals ----------
if [ "${BEFORE:-0}" != 1 ] && ! zown_now; then
  q "create function public.zt_user() returns boolean language sql as 'select public.zella_transcript_kept(null)'" > /dev/null; S=$(fp)
  is "the rollback refuses while another function uses the new one" "$("${P[@]}" -f "$RB" 2>&1 | err)" ROLLBACK_DRIFT; is "and changes nothing" "$(fp)" "$S"
  q "drop function public.zt_user()" > /dev/null
  q "alter function public.zella_retention_auto_run() cost 77" > /dev/null; S=$(fp)
  is "the rollback refuses a changed function" "$("${P[@]}" -f "$RB" 2>&1 | err)" ROLLBACK_DRIFT; is "and changes nothing" "$(fp)" "$S"
  q "alter function public.zella_retention_auto_run() cost 100" > /dev/null
  is "the rollback refuses at any isolation but read committed" "$( (echo "set default_transaction_isolation = 'repeatable read';"; cat "$RB") | "${P[@]}" 2>&1 | err)" ISOLATION_REQUIRED
  s=$(q "$ALL"); "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback after the runs restores the structure exactly" "$(fp)" "$S0"; is "and touches no call" "$(q "$ALL")" "$s"
  q "delete from public.zella_function_archive where migration = '$N'" > /dev/null; apply
  q "delete from public.zella_function_archive where migration = '$N'" > /dev/null
  is "without its archive the file refuses to run over itself" "$("${P[@]}" -f "$F" 2>&1 | err)" VERSION_MISMATCH
  is "and the rollback refuses" "$("${P[@]}" -f "$RB" 2>&1 | err)" ROLLBACK_DRIFT
fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
