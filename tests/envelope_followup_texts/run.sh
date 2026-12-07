#!/usr/bin/env bash
# The work envelope for follow-up texts (sql/zella_envelope_followup_texts.sql; F-06 queue 2, TEN-13): apply, apply again,
# guards, rollback (exact: production's structure fingerprint comes back), rollback again, apply again, and that it
# works in either order with the unapplied sql/zella_contact_window.sql (which replaces the claim base and both old
# completions this file wraps). The behavior checks are tests/tenant_isolation/suite/work_envelope_followup_texts_test.sql
# (run here too).
# Isolated server only, never production (QA-1); fake data only (SEC-4); nothing is sent (NN-3).
#   tests/envelope_followup_texts/run.sh   ZTEST_DB (default zt4_envelope_ft) and ZTEST_DB_cw are dropped by exact name
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
# #729 (tenant review of 85e6b8d6): this suite runs twice, on today's production (the full sql/MANIFEST, base "today")
# and on production just before #678 (--until zella_message_caller_match, base "before"), the state it was written for.
# A part that needs a file refusing on today's production (stale base, D-258) runs on "before" only and says so (NOTE)
if [ -z "${ZBASE:-}" ]; then
  zrc=0; for zb in today before; do echo "== base: $zb"; ZBASE=$zb bash "$0" "$@" || zrc=1; done; exit $zrc
fi
UNTIL=(); [ "$ZBASE" = before ] && UNTIL=(--until zella_message_caller_match)
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt4_live}
DB=${ZTEST_DB:-zt4_envelope_ft}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_envelope_followup_texts.sql"; R="$REPO/sql/rollback/zella_envelope_followup_texts_rollback.sql"
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }   # first error code of a file run, empty if none
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
behavior() { { echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat "$REPO/tests/tenant_isolation/suite/fixture.sql" "$REPO/tests/tenant_isolation/suite/work_envelope_followup_texts_test.sql"; echo 'rollback;'; } | "${P[@]}" -d "$1" -f - 2>&1 | grep -E '^PASS|ERROR' | head -1; }
# the service role's execute on the three claims that hand out a text without an envelope: the old text claim, its inner
# base and the generic claim of every channel ("fff" after the file, "ttt" after its rollback)
grants="select string_agg(left(has_function_privilege('service_role', f, 'execute')::text, 1), '' order by f) from unnest(array[
  'public.zella_claim_followup_tasks(integer,text[])', 'public.zella_claim_followup_texts(integer,text[])', 'public.zella_claim_followup_texts_base(integer,text[])']) f"
"$REPO/tests/lib/build_live.sh" "$DB" "${UNTIL[@]}" > /dev/null || { echo "FAIL build"; exit 1; }
before=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply"
[ "$(err "$DB" "$M")" = "" ] && ok "applies twice (DB-2)" || bad "second apply"
[ "$(q "$DB" "$grants")" = "fff" ] && ok "old claim, its base and the generic claim closed to the service role" || bad "a claim without an envelope still granted: $(q "$DB" "$grants")"
case "$(behavior "$DB")" in PASS*) ok "behavior (suite file)";; *) bad "behavior: $(behavior "$DB")";; esac
# isolation level guard
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && ok "refuses outside read committed" || bad "isolation guard"
# a rollback never strands a live claim
Z=7e000000-0000-4000-8000-0000000009
"${P[@]}" -d "$DB" -c "insert into public.businesses (id, name) values ('${Z}0f', 'Rollback check business');
  insert into public.followup_tasks (business_id, kind, channel, due_at, status, claim_token_hash, claim_expires_at)
  values ('${Z}0f', 'reply_help', 'sms', now(), 'in_progress', repeat('a', 64), now() + interval '10 minutes')" > /dev/null \
  || bad "could not set up the ROWS_CLAIMED case"
[ "$(err "$DB" "$R")" = "ROWS_CLAIMED" ] && ok "rollback refuses while a task holds a claim" || bad "ROWS_CLAIMED"
"${P[@]}" -d "$DB" -c "delete from public.businesses where id = '${Z}0f'" > /dev/null
# drift guard: a changed new function stops the rollback
"${P[@]}" -d "$DB" -c "create or replace function public.zella_skip_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text) returns text language sql as \$\$ select 'x' \$\$" > /dev/null
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && ok "rollback refuses a drifted function" || bad "ROLLBACK_DRIFT"
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && ok "apply refuses a drifted function (DB-3)" || bad "VERSION_MISMATCH"
"${P[@]}" -d "$DB" -c "drop function public.zella_skip_followup_task(uuid,uuid,text,text)" > /dev/null && "${P[@]}" -d "$DB" -f "$M" > /dev/null 2>&1
[ "$(err "$DB" "$R")" = "" ] && ok "rolls back" || bad "rollback"
[ "$(fp "$DB")" = "$before" ] && ok "rollback is exact: production's fingerprint is back" || bad "rollback left a difference"
[ "$(q "$DB" "$grants")" = "ttt" ] && ok "the three claims granted again" || bad "claim grants not restored: $(q "$DB" "$grants")"
[ "$(err "$DB" "$R")" = "" ] && ok "rolls back twice" || bad "second rollback"
[ "$(err "$DB" "$M")" = "" ] && ok "applies again after rollback" || bad "reapply"
case "$(behavior "$DB")" in PASS*) ok "behavior after reapply";; *) bad "behavior after reapply";; esac
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null

# either order with sql/zella_contact_window.sql (not applied yet; it replaces the inner claim, which this file wraps)
if [ "$ZBASE" = today ]; then echo "NOTE not run on today's production: the either-order check with the contact window and the texting pause hold needs files that refuse there (stale base, D-258); it runs on the before base"; else
CW="${DB}_cw"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$CW" || exit 1
for order in "envelope first" "contact window first"; do
  "$REPO/tests/lib/build_live.sh" "$CW" "${UNTIL[@]}" > /dev/null || { bad "build $CW"; continue; }
  pre=""; for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches; do
    [ "$(err "$CW" "$REPO/sql/$f.sql")" = "" ] || pre="$pre $f"; done
  if [ "$order" = "envelope first" ]; then a=$(err "$CW" "$M"); b=$(err "$CW" "$REPO/sql/zella_contact_window.sql")
  else a=$(err "$CW" "$REPO/sql/zella_contact_window.sql"); b=$(err "$CW" "$M"); fi
  [ -z "$pre$a$b" ] && ok "$order: both apply" || bad "$order: prerequisites [$pre] first [$a] second [$b]"
  [ "$(q "$CW" "$grants")" = "fff" ] && ok "$order: old claim stays closed" || bad "$order: old claim open"
  case "$(behavior "$CW")" in PASS*) ok "$order: behavior";; *) bad "$order: behavior: $(behavior "$CW")";; esac
  "${P[@]}" -d postgres -c "drop database if exists \"$CW\"" > /dev/null
done
# the texting pause hold (sql/zella_texting_pause.sql, not applied yet) at the dispatch boundary: a paused business's
# enveloped text goes back to the queue for 15 minutes, its claim cleared, and the worker's late finish is CLAIM_LOST;
# without a pause the same move written directly is refused (CodeAnt, PR #716)
TP="${DB}_tp"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TP" || exit 1
"$REPO/tests/lib/build_live.sh" "$TP" "${UNTIL[@]}" > /dev/null || bad "build $TP"
pre=""; for f in zella_admin_access_safety zella_live_switches zella_platform_approvers zella_texting_registration zella_texting_pause; do
  [ "$(err "$TP" "$REPO/sql/$f.sql")" = "" ] || pre="$pre $f"; done
[ -z "$pre$(err "$TP" "$M")" ] || bad "pause chain: prerequisites [$pre]"
held=$({ echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat "$REPO/tests/tenant_isolation/suite/fixture.sql"; cat <<'SQL'
update public.followup_tasks set status = 'cancelled' where status in ('pending', 'in_progress');
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, max_attempts)
select ('7e000000-0000-4000-8000-0000000006e' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid,
       ('7e000000-0000-4000-8000-0000000000c' || b)::uuid, 'reply_help', 'sms', now() - interval '1 minute', 2 from unnest(array['a', 'b']) b;
do $$
declare j jsonb; x jsonb; tok jsonb := '{}'; ta uuid := '7e000000-0000-4000-8000-0000000006ea'; tb uuid := '7e000000-0000-4000-8000-0000000006eb';
  ba uuid := '7e000000-0000-4000-8000-00000000000a'; r jsonb; s text;
begin
  execute 'set local role service_role';
  j := public.zella_claim_followup_texts_enveloped(20, null);
  for x in select value from jsonb_array_elements(j) loop tok := tok || jsonb_build_object(x ->> 'task_id', x #>> '{envelope,claim_token}'); end loop;
  assert tok ? ta::text and tok ? tb::text, 'both texts claimed with an envelope';
  -- no pause for B: the hold's move, written directly, is refused
  begin
    update public.followup_tasks set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
           outcome = 'held: texting_paused', claimed_at = null, updated_at = now() where id = tb;
    raise exception 'a hold without a pause went through';
  exception when others then if sqlerrm not like 'CLAIM_TOKEN_REQUIRED%' then raise; end if; end;
  execute 'reset role';
  insert into public.business_texting_pauses (business_id, note) values (ba, 'Carrier flagged the texts as spam');
  execute 'set local role service_role';
  r := public.zella_log_outbound_sms(ba, null, '+15555550150', '+15555550199', 'Hello', 'env-pause-1', 'queued', jsonb_build_object('task_id', ta));
  assert r ->> 'duplicate' = 'true', 'a paused business''s text is not logged: ' || r::text;
  execute 'reset role';
  select status || ':' || coalesce(outcome, '') || ':' || (claim_token_hash is null) || ':' || attempts into s from public.followup_tasks where id = ta;
  assert s = 'pending:held: texting_paused:true:0', 'the enveloped text is held, its claim cleared: ' || s;
  execute 'set local role service_role';
  assert public.zella_complete_followup_task(ta, ba, tok ->> ta::text, 'sms_sent') = 'CLAIM_LOST', 'the worker''s late finish is CLAIM_LOST';
  execute 'reset role';
end $$;
select 'HELD';
rollback;
SQL
} | "${P[@]}" -d "$TP" -f - 2>&1 | grep -E '^HELD$|ERROR' | head -1)
[ "$held" = "HELD" ] && ok "a texting pause holds an enveloped text (claim cleared, late finish CLAIM_LOST); without a pause that move is refused" || bad "texting pause hold: $held"
"${P[@]}" -d postgres -c "drop database if exists \"$TP\"" > /dev/null
fi

echo "$passes passed, $fails failed"; [ $fails = 0 ]
