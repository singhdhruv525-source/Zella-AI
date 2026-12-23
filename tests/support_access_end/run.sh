#!/bin/bash
# M14 "End it now" (owner decision D-93, 4 Dec 2026): an owner OR an admin of the business ends Zella Voice support
# access to that business's account (sql/zella_support_access_admin_end.sql, on sql/zella_support_access.sql, AA32).
# Checks: before the file an admin is refused (the gap); read committed only; apply, again, exact rollback, again,
# apply; owner and admin end their own business's grant; manager, staff, viewer and another business's owner and admin
# are refused (TEN-3, TEN-7, TEN-9); ending twice changes nothing; an expired grant is not rewritten; the audit row
# names the role (DB-13); a person with two step sign in set up must use it (SEC-17); the opener can still end it;
# every open grant is listed even with 50 newer ones (SUP-2); a different close or list function stops the file and its
# rollback (DB-3). Isolated server only (QA-1); fake people (SEC-4).
#   tests/support_access_end/run.sh       (DB and ZPG_TEMPLATE: run-unique names by default)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_support_access_admin_end   # applied: production just before this file, then production now
ZSFX="$$_$RANDOM"; DB=${DB:-${ZT_DB:-zsae_run_$ZSFX}}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsae_tpl_$ZSFX}
. "$(dirname "$0")/../locations/lib.sh"
M=zella_support_access_admin_end
# Test databases: the shared name claim (tests/lib/name_claim.sh, #740), which owns the EXIT trap: run-unique names,
# the isolation check before anything connects, a claim on both names held for the whole run by one session that
# tests/lib/build_live.sh checks (ZELLA_NAME_CLAIM_PID and ZELLA_NAME_CLAIM_APP), the database refused if it already
# exists, and on exit only what this run made is dropped, each by the OID recorded at the build (also after a failed
# build). This suite's own copy of the claim is gone: it set no claim session, so build_live.sh refused it on main.
. "$REPO/tests/lib/name_claim.sh"
zclaim_on_exit() { rm -rf "$ZLOG"; }   # tests/locations/lib.sh's own EXIT trap is replaced by the library's
zclaim_init "$DB" "$ZPG_TEMPLATE"
# loc_build, with the OIDs recorded at the build, whether or not it passed
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# (a state from before an applied file is built without any template, so then there is none to record)
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { zo=$(zclaim_oid "$ZPG_TEMPLATE") && [ -z "$zo" ]; } || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
# files production has already (sql/MANIFEST) are in the build; the rest are applied here
live() { grep -qE "^$1([[:space:]]|\$)" "$REPO/sql/MANIFEST"; }
for f in zella_admin_plans_page zella_pricing_v11 zella_admin_access_safety zella_live_switches zella_platform_approvers; do
  live $f || "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must zella_support_access; do
  live $f || apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
TA=$(q "insert into public.support_tickets (business_id, subject) values ('$BA', 'Booking question') returning id" | head -1)
TB=$(q "insert into public.support_tickets (business_id, subject) values ('$BB', 'Other question') returning id" | head -1)
grant() { as "${U}08" "select public.zella_support_access_open('$1', '$2', array['transcripts'], 'The owner asked us to check a booking call') ->> 'id'" aal2; }
close() { as "$1" "select public.zella_support_access_close('$2', ${3:-null}) ->> 'changed'" "${4:-aal1}"; }

if ! zown_now; then   # production now has the file: nothing is applied there
# ---- the gap, before the file: an admin of the business can't end support access
G0=$(grant "$BA" "$TA")
[ "$(close "${U}02" "$G0")" = NOT_ALLOWED ] && ok "before: an admin of the business can't end support access (the gap D-93 closes)" || bad "before admin"

# ---- read committed only, then the standard cycle
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$e" = ISOLATION_REQUIRED ] && ok "refuses to run at repeatable read" || bad "isolation: $e"
apply_cycle $M
fi

# ---- who may end it (D-93, §27)
G1=$(grant "$BA" "$TA"); G2=$(grant "$BA" "$TA"); G3=$(grant "$BA" "$TA"); GB=$(grant "$BB" "$TB")
r="$(close "${U}03" "$G1")/$(close "${U}04" "$G1")/$(close "${U}05" "$G1")/$(close "${U}06" "$G1")/$(close "${U}11" "$G1")"
[ "$r" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] && ok "manager, staff, viewer, and another business's owner and admin can't end it (TEN-7, TEN-9)" || bad "refusals $r"
[ "$(q "select count(*) from public.support_access_grants where closed_at is not null")" = 0 ] && ok "a refusal changes nothing" || bad "refusal wrote"
[ "$(close "${U}02" "$G1" "'Not needed now'")/$(close "${U}02" "$G1")" = "true/false" ] && ok "an admin of the business ends it; again changes nothing" || bad "admin close"
[ "$(close "${U}01" "$G2")" = true ] && ok "an owner of the business ends it" || bad "owner close"
[ "$(close "${U}11" "$GB")" = true ] && ok "business B's admin ends B's own grant" || bad "admin B"
[ "$(q "select new_data ->> 'by' from public.audit_logs where action = 'support.access_closed' and entity_id = '$G1'")/$(q "select new_data ->> 'by' from public.audit_logs where action = 'support.access_closed' and entity_id = '$G2'")/$(q "select count(*) from public.audit_logs where action = 'support.access_closed' and entity_id = '$G1'")" = "admin/owner/1" ] \
  && ok "each end is audited once, naming the role (DB-13)" || bad "audit"
[ "$(q "select close_reason from public.support_access_grants where id = '$G1'")/$(q "select closed_by from public.support_access_grants where id = '$G1'")" = "Not needed now/${U}02" ] && ok "the reason and who ended it are kept" || bad "kept"
[ "$(as "${U}08" "select public.zella_support_access_read('$G1', 'transcripts', 20, 0)" aal2)" = ACCESS_ENDED ] && ok "support can't read after it ends" || bad "read after"
[ "$(as "${U}02" "select e ->> 'state' from jsonb_array_elements(public.zella_support_access_list('$BA')) e where e ->> 'id' = '$G1'" aal1)" = closed ] && ok "the admin's list shows it closed" || bad "list"

# ---- expired: not rewritten; two step sign in; the opener
q "update public.support_access_grants set opened_at = opened_at - interval '3 hours', expires_at = expires_at - interval '3 hours' where id = '$G3'" > /dev/null
[ "$(close "${U}02" "$G3")/$(q "select closed_at is null from public.support_access_grants where id = '$G3'")" = "false/t" ] && ok "an expired grant isn't rewritten" || bad "expired"
G4=$(grant "$BA" "$TA")
q "insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), '${U}02', 'totp', 'verified')" > /dev/null
[ "$(close "${U}02" "$G4" null aal1)/$(close "${U}02" "$G4" null aal2)" = "MFA_REQUIRED/true" ] && ok "an admin with two step sign in set up must use it (SEC-17)" || bad "mfa"
G5=$(grant "$BA" "$TA")
[ "$(as "${U}08" "select public.zella_support_access_close('$G5', null) ->> 'changed'" aal2)/$(q "select new_data ->> 'by' from public.audit_logs where action = 'support.access_closed' and entity_id = '$G5'")" = "true/support" ] \
  && ok "the support admin who opened it can still end it" || bad "opener"
[ "$(as "${U}01" "select public.zella_support_access_close(gen_random_uuid(), null)" aal1)" = NOT_FOUND ] && ok "an unknown grant is NOT_FOUND" || bad "unknown"

# ---- every open grant is listed, so it can always be ended here (CodeAnt, PR #274; SUP-2): the list keeps the 50 newest
# and also every grant still open, however many newer ones there are
G6=$(grant "$BA" "$TA")
q "update public.support_access_grants set opened_at = now() - interval '1 hour', expires_at = now() + interval '1 hour' where id = '$G6'" > /dev/null
q "insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at, closed_at, closed_by)
   select '$BA', '$TA', array['transcripts'], 'Older test grant number ' || i, '${U}08', now() - interval '30 minutes' + i * interval '1 second',
          now() + interval '90 minutes' + i * interval '1 second', now(), '${U}08' from generate_series(1, 55) i" > /dev/null
L=$(as "${U}02" "select (select count(*) from jsonb_array_elements(public.zella_support_access_list('$BA')))::text || '/' || coalesce((select e ->> 'state' from jsonb_array_elements(public.zella_support_access_list('$BA')) e where e ->> 'id' = '$G6'), 'missing')" aal2)
[ "$L" = "51/open" ] && ok "an open grant older than the 50 newest is still listed, with the 50 newest (51 rows)" || bad "open grant listed: $L"
[ "$(as "${U}02" "select public.zella_support_access_list('$BA') -> 0 ->> 'state'" aal2)" = open ] && ok "open grants come first in the list" || bad "open first"
[ "$(as "${U}06" "select count(*) from jsonb_array_elements(public.zella_support_access_list('$BA'))" aal1)" = NOT_ALLOWED ] \
  && [ "$(as "${U}03" "select count(*) from jsonb_array_elements(public.zella_support_access_list('$BA'))" aal1)" = NOT_ALLOWED ] \
  && ok "another business's owner and a manager still can't list them (TEN-3)" || bad "list refusals"

# ---- the list is capped (CodeAnt nitpick on #274): at most 51 open grants (the page shows 50 and says there are more;
# each one ended brings the next in) and the 50 newest, so many openings never make one huge answer
q "insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at)
   select '$BA', '$TA', array['transcripts'], 'Open test grant number ' || i, '${U}08', now() - interval '20 minutes' + i * interval '1 second',
          now() - interval '20 minutes' + i * interval '1 second' + interval '2 hours' from generate_series(1, 70) i" > /dev/null
L=$(as "${U}02" "select count(*) filter (where e ->> 'state' = 'open') || '/' || count(*) from jsonb_array_elements(public.zella_support_access_list('$BA')) e" aal2)
[ "${L%/*}" = 51 ] && [ "${L#*/}" -le 101 ] && ok "with 72 open grants the list has 51 open ones and at most 101 rows (capped)" || bad "list cap: $L"
q "delete from public.support_access_grants where business_id = '$BA' and reason like 'Open test grant number %'" > /dev/null

if ! zown_now; then
# ---- a different close function stops the file and changes nothing (DB-3)
rollback $M
q "create or replace function public.zella_support_access_close(p_grant uuid, p_reason text default null) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
S0=$(snapshot); apply $M
grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S0" ] && ok "a close function it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "guard: $(apply_err $M)"
rollback $M; grep -q ROLLBACK_DRIFT "$ZLOG/rollback_$M" && [ "$(snapshot)" = "$S0" ] && ok "the rollback refuses a close function it didn't make, and changes nothing" || bad "rollback drift: $(rollback_err $M)"
# ---- a different list function stops the file and its rollback too, changing nothing (DB-3)
# sql/zella_support_access.sql's own close function back (the check above left a stand-in), then a stand-in list
"${P[@]}" -c "$(sed -n '/^create or replace function public.zella_support_access_close/,/^end \$\$;/p' "$REPO/sql/zella_support_access.sql")" > /dev/null
[ "$(q "select md5(pg_get_functiondef('public.zella_support_access_close(uuid,text)'::regprocedure))")" = 1f112ec512d282404da599ea39f82bba ] || bad "close not restored for the list check"
q "create or replace function public.zella_support_access_list(p_business uuid) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$" > /dev/null
S1=$(snapshot); apply $M
grep -q "VERSION_MISMATCH: public.zella_support_access_list" "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S1" ] && ok "a list function it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "list guard: $(apply_err $M)"
rollback $M; grep -q ROLLBACK_DRIFT "$ZLOG/rollback_$M" && [ "$(snapshot)" = "$S1" ] && ok "the rollback refuses a list function it didn't make, and changes nothing" || bad "list rollback drift: $(rollback_err $M)"
fi
loc_done; ZCLAIM_STATUS=$([ "$fails" = 0 ] && echo 0 || echo 1); exit "$ZCLAIM_STATUS"
