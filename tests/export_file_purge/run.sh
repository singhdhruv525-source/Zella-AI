#!/usr/bin/env bash
# Zella Voice: sql/zella_export_file_purge.sql on the isolated build of production's schema (QA-1; never production). The
# flow (flow.sql) fails before the file (QA-3) and passes after it. The rollback removes everything the file added and
# runs twice; the guards refuse another definition and any isolation level but read committed. Run-unique database and
# template names, claimed for the whole run; only what the run made is dropped, by its OID. The worker side is tested by web/supabase/functions/business-export/purge_test.ts.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZER_DB:-zer_export_purge_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zer_export_purge_tpl_$$_$RANDOM}
# a ZER_DB naming a database that already exists (another test's template such as zlive) is refused by the claim below
# Test database names claimed for the whole run: tests/lib/name_claim.sh (#740, on main; this suite's inline copy is
# gone). The isolation check first; a name another run holds is refused; only what this run made is dropped, by its OID.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_export_file_purge.sql"; RB="$REPO/sql/rollback/zella_export_file_purge_rollback.sql"; FLOW="$REPO/tests/export_file_purge/flow.sql"
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $*"; }
bad() { fail=$((fail + 1)); echo "FAIL $*"; }
q() { "${P[@]}" -d "$DB" "$@"; }
added() { q -c "select (to_regclass('public.export_file_purges') is not null)::int + (to_regprocedure('public.zella_export_files_purge_claim(integer)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_result(uuid,uuid,boolean,text)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_dispatch(uuid,uuid)') is not null)::int
                + (to_regprocedure('public.zella_export_files_purge_hold_alert()') is not null)::int
                + (select count(*) from pg_trigger where tgname = 'zella_export_files_purge_hold_alert')
                + (select count(*) from public.platform_settings where key = 'export_file_purge_live')"; }
md5s() { q -c "select string_agg(md5(pg_get_functiondef(p.oid)), ' ' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'zella_export_files_purge%'"; }
WANT="d982c04ffb9871bcf33f56aa5596ef98 df174344c35a0ec7209cec56cfe29de7 143f23365396b5f13a74d8e702e280be 8cdd814285fa1a4884375a68292c4a79"
CASES="$REPO/tests/export_file_purge/review_cases.sql"; NOW="$REPO/tests/export_file_purge/erasure_now.sql"; REVIEW="$REPO/tests/export_file_purge/erasure_review.sql"
# the erasure files this file stacks on (it changes zella_erase_customer_records, D-264); production already has the rest
# ZER_BEFORE: an applied file; every build is then production just before it (tests/lib/build_live.sh --until). The run
# repeats itself at the end from the state before #728 (sql/zella_merge_keeps_opt_out.sql), where zella_erase_customer
# is the earlier version this file's stack accepts. Until 25 Dec 2026 that state was made by running #728's rollback on
# production now; the files applied on 25 Dec 2026 replaced zella_merge_customers, which that rollback checks, so it
# refuses now (ROLLBACK_DRIFT) and production can't get there that way
STACK="sql/zella_erase_customer_call_metadata.sql sql/zella_erase_customer_export_copies.sql sql/zella_erase_customer_unkeyed_copies.sql sql/zella_erase_customer_other_refs.sql"
build() { zclaim_build ${ZER_BEFORE:+--until "$ZER_BEFORE"} > /dev/null && for f in $STACK; do q -f "$REPO/$f" > /dev/null || return 1; done; }

build || { bad "build"; exit 1; }
out=$(q -f "$FLOW" 2>&1); [ $? -ne 0 ] && [ "$(added)" = 0 ] && ok "without the file the flow fails" || bad "flow before the file: $out"
q -f "$MIG" > /dev/null && q -f "$MIG" > /dev/null && ok "applies, and again" || bad "apply"
[ "$(md5s)" = "$WANT" ] && ok "functions at this file's versions" || bad "md5 $(md5s)"
[ "$(q -c "select value from public.platform_settings where key = 'export_file_purge_live'")" = false ] && ok "the switch is added off" || bad "switch"
[ "$(q -c "select relrowsecurity and exists (select 1 from pg_policies where tablename = 'export_file_purges' and policyname = 'zella_mfa_required' and permissive = 'RESTRICTIVE') from pg_class where oid = 'public.export_file_purges'::regclass")" = t ] && ok "the queue has row security and the two step rule" || bad "queue policies"
[ "$(q -c "select (select count(*) from public.zella_export_left_out() where table_name = 'export_file_purges')::text || ('export_file_purges' = any (public.zella_export_tables()))")" = 1false ] && ok "the queue is named among the tables an export leaves out (D-185)" || bad "export list"
out=$(q -f "$CASES" 2>&1) && ok "a deleted business's exports still purged; a hold placed after the claim wins (held), after 'go' alerts; abandoned claims count as failures, partial batches don't" || bad "review cases: $out"
out=$(q -f "$REVIEW" 2>&1) && ok "an export expired by time or failed that held the erased customer is recorded and handed out first; a failed item waiting for its retry is moved to the front (D-264, review)" || bad "erasure review: $out"
out=$(q -f "$REPO/tests/export_file_purge/erasure_sending.sql" 2>&1) && ok "an item being purged (sending) or already queued when its customer was erased is marked erased by the claim's sweep and retried first (CodeAnt on #700)" || bad "erasure while sending: $out"
out=$(q -f "$NOW" 2>&1) && ok "an export holding an erased customer is queued by the erasure and handed out first; nothing is queued while the switch is off (D-264)" || bad "erasure now: $out"
out=$(q -f "$FLOW" 2>&1) && ok "expired, failed and erased exports' files go through the queue; batch limit, legal holds, retries, alert, audit; another export's or business's files never handed out; server only" || bad "flow: $out"
q -c "update public.platform_settings set value = 'true' where key = 'export_file_purge_live'" > /dev/null
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: export_file_purge_live is on"* && "$(added)" = 7 ]] && ok "the rollback refuses while the switch is on (ROLLBACK_BLOCKED)" || bad "rollback while on: $out"
# an export that held an erased customer still owed its file deletion: the rollback refuses (it would drop that record)
j=$(q <<'SQL'
create temp table rbj (j uuid) on commit preserve rows;
do $$ declare o uuid := gen_random_uuid(); biz uuid; t uuid; j uuid; begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'rb700-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Rollback owed', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, created_at) values (biz, 'RBSECRET', now() - interval '3 days') returning id into t;
  insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at, expires_at)
    values (o, 'Ready', biz, 'Rollback owed', 'ready', now() - interval '1 day', now() + interval '6 days') returning id into j;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);
  insert into rbj values (j);
end $$;
select j from rbj;
SQL
)
q -c "update public.platform_settings set value = 'false' where key = 'export_file_purge_live'" > /dev/null
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED: 1 export(s) that held an erased customer still have files to delete"* && "$(added)" = 7 ]] \
  && ok "with the switch off, the rollback refuses while an erased customer's export still has files to delete (ROLLBACK_BLOCKED), nothing changes" || bad "rollback while owed: $(grep -m1 ERROR <<< "$out")"
q -c "update public.export_file_purges set status = 'done', done_at = now() where job_id = '$j'" > /dev/null
# an export recorded for an erased customer while the switch was off (audit only, never queued) whose files are still
# stored: the rollback refuses too, or it would drop the only path that deletes them (CodeAnt on #700)
k=$(q -c "insert into public.business_export_jobs (requested_by, request_reason, business_id, business_name, status, finished_at)
          select requested_by, 'Recorded only', business_id, business_name, 'failed', now() - interval '1 day' from public.business_export_jobs where id = '$j' returning id" | head -1)
q -c "insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data) select business_id, 'export.erasure_files_due', 'business_export', id, '{}'::jsonb from public.business_export_jobs where id = '$k';
      insert into storage.objects (bucket_id, name) values ('business-exports', '$k/customers.csv')" > /dev/null
out=$(q -f "$RB" 2>&1); [[ "$out" == *"ROLLBACK_BLOCKED"*"erased customer"* && "$(added)" = 7 ]] \
  && ok "the rollback refuses while an erased customer's export recorded with the switch off still has stored files (ROLLBACK_BLOCKED)" || bad "rollback with recorded files: $(grep -m1 ERROR <<< "$out")"
q -c "delete from storage.objects where bucket_id = 'business-exports' and name like '$k/%'" > /dev/null
q -f "$RB" > /dev/null && q -f "$RB" > /dev/null && [ "$(added)" = 0 ] && ok "rolls back everything it added, and again" || bad "rollback"
[ "$(q -c "select md5(pg_get_functiondef('public.zella_erase_customer_records(uuid,uuid)'::regprocedure))")" = 71910c4dab40284f1dbbcc2f47b99831 ] \
  && [ "$(q -c "select md5(pg_get_functiondef('public.zella_export_left_out()'::regprocedure))")" = 5ccd91c7ae5c29c98d1f3147a3a3729c ] \
  && ok "the rollback restores zella_export_left_out and zella_erase_customer_records exactly (D-139 follow up 4's 71910c4d)" || bad "records after the rollback"
q -f "$MIG" > /dev/null && [ "$(md5s)" = "$WANT" ] && ok "applies again after the rollback" || bad "reapply"
q -f "$RB" > /dev/null
q -c "create function public.zella_export_files_purge_claim(p_limit integer default 20) returns jsonb language sql as \$f\$ select '{}'::jsonb \$f\$" > /dev/null
out=$(q -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q -c "select to_regclass('public.export_file_purges') is null")" = t ] && ok "another definition is refused (VERSION_MISMATCH), nothing changes" || bad "guard: $out"
q -c "drop function public.zella_export_files_purge_claim(integer)" > /dev/null
# a table of the same name this file did not make (no key on job_id) is refused, never reused (CodeAnt on #700)
q -c "create table public.export_file_purges (job_id uuid, business_id uuid, status text)" > /dev/null
out=$(q -f "$MIG" 2>&1); [[ "$out" == *"VERSION_MISMATCH: public.export_file_purges exists"* && "$(q -c "select to_regprocedure('public.zella_export_files_purge_claim(integer)') is null")" = t ]] \
  && ok "a table of the same name with another shape is refused (VERSION_MISMATCH), nothing changes" || bad "table guard: $(grep -m1 ERROR <<< "$out")"
q -c "drop table public.export_file_purges" > /dev/null
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' q -f "$MIG" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refused outside read committed" || bad "isolation: $out"
# the list of tables an export leaves out is also edited by sql/zella_google_profile_sign_in.sql (#267) and
# sql/zella_export_owner_delivery.sql (#269), each its own entries: this file takes the list as it meets it, with either or
# both, keeps their entries, and its rollback gives back exactly that (their real files are in the release rehearsal)
if [ -z "${ZER_BEFORE:-}" ]; then
  build || bad "build for the list of tables left out"
  LO="public.zella_export_left_out()"; lomd() { q -c "select md5(pg_get_functiondef('$LO'::regprocedure))"; }
  edit() { q -c "do \$x\$ declare d text := pg_get_functiondef('$LO'::regprocedure); begin if position(\$a\$$1\$a\$ in d) = 0 then raise exception 'TEST_FAIL no anchor'; end if; execute replace(d, \$a\$$1\$a\$, \$a\$$2\$a\$); end \$x\$" > /dev/null; }
  G1="'google_lead_keys', "; G2="'google_lead_keys', 'google_profile_candidates', 'google_profile_connections', "; O1="'business_email_mailbox_links',"; O2="'business_email_mailbox_links', 'business_export_links',"
  names() { q -c "select string_agg(table_name, ' ' order by table_name) from public.zella_export_left_out() where table_name in ('export_file_purges', 'google_profile_candidates', 'google_profile_connections', 'business_export_links')"; }
  for c in "as it is||||export_file_purges" "after #267|$G1|$G2|||export_file_purges google_profile_candidates google_profile_connections" "after #269|||$O1|$O2|business_export_links export_file_purges" "after both|$G1|$G2|$O1|$O2|business_export_links export_file_purges google_profile_candidates google_profile_connections"; do
    IFS='|' read -r label a1 a2 b1 b2 want <<< "$c"; [ "$label" != "as it is" ] || want=export_file_purges
    base=$(lomd); [ -z "$a1" ] || edit "$a1" "$a2"; [ -z "$b1" ] || edit "$b1" "$b2"; met=$(lomd)
    out=$(q -f "$MIG" 2>&1 && q -f "$MIG" 2>&1) && [ "$(names)" = "$want" ] && ok "the list $label: applies twice and keeps every entry ($want)" || bad "the list $label: $(names) $(grep -m1 ERROR <<< "$out")"
    out=$(q -f "$RB" 2>&1 && q -f "$RB" 2>&1) && [ "$(lomd)" = "$met" ] && ok "the list $label: rolled back twice, exactly what it met" || bad "the list $label, rollback: $(grep -m1 ERROR <<< "$out")"
    [ -z "$b1" ] || edit "$b2" "$b1"; [ -z "$a1" ] || edit "$a2" "$a1"; [ "$(lomd)" = "$base" ] || bad "the list $label: the test did not undo its own edit"
  done
fi
if [ -z "${ZER_BEFORE:-}" ]; then
  echo "---- the same from the state before #728"
  env -u ZER_DB -u ZPG_TEMPLATE ZER_BEFORE=zella_merge_keeps_opt_out bash "$0" && ok "every check passes on production just before #728 too" || bad "before #728 (above)"
fi
echo "export_file_purge: $pass passed, $fail failed"
[ "$fail" -eq 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
