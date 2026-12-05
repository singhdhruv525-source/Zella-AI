#!/bin/bash
# M14 "End it now" (owner decision D-93, 4 Dec 2026): an owner OR an admin of the business ends Zella Voice support
# access to that business's account (sql/zella_support_access_admin_end.sql, on sql/zella_support_access.sql, AA32).
# Checks: before the file an admin is refused (the gap); read committed only; apply, again, exact rollback, again,
# apply; owner and admin end their own business's grant; manager, staff, viewer and another business's owner and admin
# are refused (TEN-3, TEN-7, TEN-9); ending twice changes nothing; an expired grant is not rewritten; the audit row
# names the role (DB-13); a person with two step sign in set up must use it (SEC-17); the opener can still end it;
# a different close function stops the file (DB-3). Isolated server only (QA-1); fake people (SEC-4).
#   tests/support_access_end/run.sh       (template ZPG_TEMPLATE, default zsae_live)
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsae_live}
. "$(dirname "$0")/../locations/lib.sh"
M=zella_support_access_admin_end

loc_build ${ZT_DB:-zsae_run}
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must zella_support_access; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
TA=$(q "insert into public.support_tickets (business_id, subject) values ('$BA', 'Booking question') returning id" | head -1)
TB=$(q "insert into public.support_tickets (business_id, subject) values ('$BB', 'Other question') returning id" | head -1)
grant() { as "${U}08" "select public.zella_support_access_open('$1', '$2', array['transcripts'], 'The owner asked us to check a booking call') ->> 'id'" aal2; }
close() { as "$1" "select public.zella_support_access_close('$2', ${3:-null}) ->> 'changed'" "${4:-aal1}"; }

# ---- the gap, before the file: an admin of the business can't end support access
G0=$(grant "$BA" "$TA")
[ "$(close "${U}02" "$G0")" = NOT_ALLOWED ] && ok "before: an admin of the business can't end support access (the gap D-93 closes)" || bad "before admin"

# ---- read committed only, then the standard cycle
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$e" = ISOLATION_REQUIRED ] && ok "refuses to run at repeatable read" || bad "isolation: $e"
apply_cycle $M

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

# ---- a different close function stops the file and changes nothing (DB-3)
rollback $M
q "create or replace function public.zella_support_access_close(p_grant uuid, p_reason text default null) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
S0=$(snapshot); apply $M
grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S0" ] && ok "a close function it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "guard: $(apply_err $M)"
rollback $M; grep -q ROLLBACK_DRIFT "$ZLOG/rollback_$M" && [ "$(snapshot)" = "$S0" ] && ok "the rollback refuses a close function it didn't make, and changes nothing" || bad "rollback drift: $(rollback_err $M)"
loc_done
