#!/usr/bin/env bash
# sql/zella_tenant_late_links.sql: an add-on names only its own business's sign-up checkout line, and the reason of an admin's
# invitation only its own business's invitation (F-10, TEN-5).
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the checks marked "before" must then hold and the rest fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zaddlink_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_tenant_late_links
A=6a900000-0000-4000-8000-0000000000a1; B=6a900000-0000-4000-8000-0000000000b1
V=$(q "select version from public.pricing_catalog_versions where is_current"); CODE=$(q "select addon_code from public.pricing_addons where catalog_version = '$V' order by 1 limit 1")
q "insert into public.businesses (id, name, timezone, onboarding_status) values ('$A', 'Link A', 'UTC', 'active'), ('$B', 'Link B', 'UTC', 'active')" > /dev/null
q "set session_replication_role = replica;   -- a whole sign-up checkout isn't what this is about
   insert into public.billing_checkout_plan_addons (id, checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval) values
   ('6a900000-0000-4000-8000-0000000000c1', gen_random_uuid(), '$A', '$CODE', '$V', 1, 1900, 'monthly'), ('6a900000-0000-4000-8000-0000000000c2', gen_random_uuid(), '$B', '$CODE', '$V', 1, 1900, 'monthly')" > /dev/null
q "set session_replication_role = replica; insert into public.business_invitations (id, business_id, owner_name, email, role, status, invited_by) values ('6a900000-0000-4000-8000-0000000000e2', '$B', 'Bea', 'b@late.test', 'staff', 'pending', gen_random_uuid()), ('6a900000-0000-4000-8000-0000000000e1', '$A', 'Ana', 'a@late.test', 'staff', 'pending', gen_random_uuid())" | grep -m1 ERROR
why() { q "insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason) values ('$1', '6a900000-0000-4000-8000-0000000000e$2', gen_random_uuid(), 'staff_invited', gen_random_uuid(), 'The owner asked us to') returning 'saved'"; }
put() { q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, checkout_addon_id, stripe_on, stripe_want) values ('$1', '$V', '$CODE', 1, 'active', now(), '6a900000-0000-4000-8000-0000000000c$2', true, true) returning 'saved'"; }
wipe() { q "delete from public.business_addons where business_id in ('$A', '$B')" > /dev/null; }
if [ "${BEFORE:-0}" = 1 ]; then is "before: A's add-on can name B's checkout line" "$(put "$A" 2)" saved; is "before: a reason of A can name B's invitation" "$(why "$A" 2)" saved; pcy_end; exit; fi
put "$A" 2 > /dev/null; o=$(run "$F"); has "a row that names another business's line stops the file" "$o" REVIEW_NEEDED
q "delete from public.business_addons" > /dev/null; why "$A" 2 > /dev/null; o=$(run "$F"); has "and so does a reason that names another's invitation" "$o" "REVIEW_NEEDED: 1 invitation reasons"; q "delete from public.staff_invitation_admin_reasons" > /dev/null; put "$A" 2 > /dev/null
is "and nothing changed" "$(q "select count(*) from pg_constraint where conname = 'business_addons_checkout_addon_id_fkey_same_biz'") $(q "select count(*) from public.business_addons where business_id = '$A'")" "0 1"; wipe
pcy_cycle
has "A's add-on can't name B's line" "$(put "$A" 2)" business_addons_checkout_addon_id_fkey_same_biz
is "its own it can" "$(put "$A" 1)" saved
has "A's reason can't name B's invitation" "$(why "$A" 2)" staff_invitation_admin_reasons_invitation_id_fkey_same_biz; is "its own it can" "$(why "$A" 1)" saved
has "nor be moved to B with it" "$(q "update public.business_addons set business_id = '$B' where business_id = '$A'")" _fkey_same_biz
has "a line an add-on names can't be deleted, as before" "$(q "delete from public.billing_checkout_plan_addons where id = '6a900000-0000-4000-8000-0000000000c1'")" "violates foreign key"
is "an add-on with no line needs none" "$(q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$B', '$V', '$CODE', 1, 'chosen') returning 'saved'")" saved
is "both keys are validated" "$(q "select count(*) from pg_constraint where conname in ('business_addons_checkout_addon_id_fkey_same_biz', 'staff_invitation_admin_reasons_invitation_id_fkey_same_biz') and convalidated")" 2
is "deleting the business removes all of them" "$(q "begin; delete from public.businesses where id = '$A'; select (select count(*) from public.business_addons where business_id = '$A') + (select count(*) from public.billing_checkout_plan_addons where business_id = '$A') + (select count(*) from public.staff_invitation_admin_reasons where business_id = '$A'); rollback" | tail -1)" 0
run "$RB" > /dev/null
("${PD[@]}" -c begin -c "lock table public.business_addons in row exclusive mode" -c "select pg_sleep(6)" -c rollback > /dev/null 2>&1) & h=$!; sleep 0.7
o=$(run "$F"); has "behind a long write it gives up instead of queueing" "$o" "lock timeout"; wait $h; run "$F" > /dev/null
pcy_drift "drop index public.business_addons_checkout_addon_id_same_biz_idx; create index business_addons_checkout_addon_id_same_biz_idx on public.business_addons (checkout_addon_id)"
pcy_end
