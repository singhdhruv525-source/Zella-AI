#!/bin/bash
# The business page's number and seat limits for Zella Voice admins (#169 rebuild R5, docs/admin/PR169_REBUILD_PLAN.md;
# ARC-7 one rule, TEN-7, SEC-7, SEC-9, UX-1), sql/zella_admin_business_limits.sql.
# Checks: refuses repeatable read; applies, twice, rollback exact and twice, re-apply; who may read (businesses.view
# admins through the server only; a business's own owner, no actor, signed in and signed out callers refused; an
# unknown business is NOT_FOUND); the numbers are the enforced ones and the same as zella_plan_limit_state (a saved plan's
# numbers and seats, paid extra numbers counted, a shared plan without a value and no plan give no limit, never 0), open
# number requests and open invitations of that business only; zella_plan_limit_state still refuses another business's
# member; drift stops the migration and the rollback.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Made up data only (SEC-4).
# Template: ZPG_TEMPLATE (default zlimits_live); database ZT_DB (default zlimits). ZT_BEFORE=1 runs the reads without
# the new file (the failing run before the change, TDD).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlimits_live}
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../locations/lib.sh"
loc_build ${ZT_DB:-zlimits}
M=zella_admin_business_limits
loc_people
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_plan_limits_closed zella_extra_number_capacity; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
BA=$(mkbiz 'Test Maple Salon' 'America/Chicago'); BB=$(mkbiz 'Test Birch Salon' 'America/Denver'); BN=$(mkbiz 'Test No Plan Salon')
industry "$BA" beauty-salon; industry "$BB" beauty-salon; industry "$BN" beauty-salon
plan "$BA" apex 2 > /dev/null; plan "$BB" apex 1 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BB" "${U}06" owner > /dev/null
MA=$(q "select id from public.locations where business_id = '$BA' and is_main")
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550181', 'active'), ('$BA', '+15555550182', 'paused'), ('$BB', '+15555550183', 'active')" > /dev/null
# open and closed number requests and invitations, for A and for B
order() { q "insert into public.number_orders (kind, e164, business_id, status, idempotency_key, requested_by, request_reason) values ('$1', '$2', '$3', '$4', gen_random_uuid(), '${U}09', 'Test request')" > /dev/null; }
order purchase +15555550191 "$BA" requested; order purchase +15555550192 "$BA" approved; order purchase +15555550193 "$BA" completed
order release +15555550181 "$BA" requested; order purchase +15555550194 "$BB" requested
inv() { q "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, invited_by) values ('$1', '$2', 'Test Person', '$3', '$4', now() + interval '7 days', '${U}07')" > /dev/null; }
inv "$BA" staff1@example.com staff sent; inv "$BA" staff2@example.com manager pending; inv "$BA" old@example.com staff revoked; inv "$BB" staff3@example.com staff sent

SIG='zella_admin_business_limits(uuid,uuid)'
lim() { srv "select public.zella_admin_business_limits('$1', '$2')${3:-}"; }
mine() { q "select (to_regprocedure('public.$SIG') is not null)::text || '/' || (to_regprocedure('public.zella_plan_limit_state_read(uuid)') is not null)::text"; }

if [ "${ZT_BEFORE:-0}" = 1 ]; then
  echo "BEFORE: $M is not applied"
  [ "$(lim "${U}08" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "an admin with businesses.view reads the limits" || bad "admin read: $(lim "${U}08" "$BA")"
  loc_done; exit
fi

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mine)" = "false/false" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
apply_cycle $M

# who may read
[ "$(lim "${U}08" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "an admin with businesses.view (support) reads the limits" || bad "support read: $(lim "${U}08" "$BA")"
[ "$(lim "${U}07" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "a Zella Voice owner reads the limits" || bad "owner read"
[ "$(lim "${U}01" "$BA")" = NOT_ALLOWED ] && ok "the business's own owner (no platform role) can't use the admin read" || bad "member: $(lim "${U}01" "$BA")"
[ "$(srv "select public.zella_admin_business_limits(null, '$BA')")" = NOT_ALLOWED ] && ok "no actor is refused (SEC-9)" || bad "null actor"
q "update public.platform_admins set is_active = false where user_id = '${U}08'" > /dev/null
[ "$(lim "${U}08" "$BA")" = NOT_ALLOWED ] && ok "a deactivated admin is refused" || bad "inactive admin: $(lim "${U}08" "$BA")"
q "update public.platform_admins set is_active = true where user_id = '${U}08'" > /dev/null
[ "$(lim "${U}08" ca000000-0000-0000-0000-0000000000ff)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[[ "$(as "${U}07" "select public.zella_admin_business_limits('${U}07', '$BA')" aal2)" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_admin_business_limits('${U}07', '$BA')" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[[ "$(as "${U}01" "select public.zella_plan_limit_state_read('$BA')")" == *"permission denied"* ]] && ok "the internal read isn't callable by a signed in member" || bad "internal read open"

# the numbers: the enforced ones, the same as zella_plan_limit_state
[ "$(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BA" " #>> '{phone_numbers,used}'")" = 2/1 ] && ok "numbers: 1 of 2 on the plan (a paused number isn't counted)" || bad "numbers: $(lim "${U}08" "$BA" " -> 'phone_numbers'")"
[ "$(lim "${U}08" "$BA" " #>> '{team_seats,limit}'")/$(lim "${U}08" "$BA" " #>> '{team_seats,used}'")/$(lim "${U}08" "$BA" " #>> '{team_seats,invitations}'")" = 5/4/2 ] \
  && ok "seats: 4 of 5, of which 2 are open staff invitations (a revoked one isn't counted)" || bad "seats: $(lim "${U}08" "$BA" " -> 'team_seats'")"
[ "$(lim "${U}08" "$BA" " ->> 'open_number_requests'")" = 2 ] && ok "open number requests: the two open purchases for this business (not a release, a done one or another business's)" || bad "requests: $(lim "${U}08" "$BA" " ->> 'open_number_requests'")"
[ "$(lim "${U}08" "$BA" " ->> 'open_invitations'")" = 2 ] && ok "open invitations: this business's two" || bad "invitations: $(lim "${U}08" "$BA" " ->> 'open_invitations'")"
[ "$(lim "${U}08" "$BA" " ->> 'status'")" = plan ] && ok "status says the business's own saved plan" || bad "status"
S_MEMBER=$(as "${U}01" "select public.zella_plan_limit_state('$BA') - 'languages'")
S_ADMIN=$(lim "${U}08" "$BA" " - 'business_id' - 'open_number_requests' - 'open_invitations' - 'languages' #- '{team_seats,invitations}'")
[ -n "$S_MEMBER" ] && [ "$S_MEMBER" = "$S_ADMIN" ] && ok "the admin read gives exactly what the business's members see (one rule, ARC-7)" || bad "differs: member $S_MEMBER admin $S_ADMIN"
X=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_item, activated_at)
       values ('$BA', 'extra_phone_number', '$MA', 'v-test', 1500, 'active', 'Test fixture line', '${U}01', 'business_owner', 'price_XNA', 'si_XNA', now()) returning id" | head -1)
[ "$(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")" = 3 ] && [ "$(as "${U}01" "select public.zella_plan_limit_state('$BA') #>> '{phone_numbers,limit}'")" = 3 ] \
  && ok "a paid extra number counts on both reads (2 + 1)" || bad "extra: $(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")"
[ "$(lim "${U}08" "$BN" " ->> 'status'")/$(lim "${U}08" "$BN" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BN" " #>> '{team_seats,limit}'")" = "no_plan//" ] \
  && ok "no saved plan: no limit is enforced, so none is given (null, never 0)" || bad "no plan: $(lim "${U}08" "$BN")"
[ "$(lim "${U}08" "$BB" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BB" " ->> 'open_number_requests'")/$(lim "${U}08" "$BB" " ->> 'open_invitations'")" = 1/1/1 ] \
  && ok "another business has its own numbers (nothing from A)" || bad "B: $(lim "${U}08" "$BB")"
[ "$(as "${U}06" "select public.zella_plan_limit_state('$BA')")" = NOT_ALLOWED ] && ok "zella_plan_limit_state still refuses another business's owner (TEN-7)" || bad "cross read"
[ "$(as "${U}01" "select public.zella_plan_limit_state('$BA') ->> 'status'")" = plan ] && ok "zella_plan_limit_state still answers the business's own owner" || bad "own read"
q "delete from public.billing_extra_lines where id = '$X'" > /dev/null

# drift
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$REPO/sql/$M.sql" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(mine)" = "true/true" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
loc_done
