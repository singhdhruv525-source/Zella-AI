#!/usr/bin/env bash
# sql/zella_plan_change_on_effect.sql on an ISOLATED copy of production's schema (never production). Test data only.
# Before the file: the "c1" defect reproduces (an upgrade never paid still changes the next period's plan). Then the file:
# apply, apply again, rollback twice, apply again, drift refused; the c1 case fixed; upgrade written only when paid, at
# the proration time, once; downgrade written from the period end, hidden from the plan in force until then; a
# cancelled downgrade restores the old plan; only the owner starts; Custom refused; payments off is a dry run; the old
# start by version id refused; the team is told; another business never sees or changes this one's change.
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_plan_change_on_effect   # applied (sql/MANIFEST): the state before it, then production now
. "$HERE/../owner_plan_change/lib.sh"
OPC_DB=${OPC_DB:-zopc_t_effect_$$}
opc_build "$OPC_DB"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
admin=f6000000-0000-0000-0000-000000000001; zf_person "$admin" admin@effect.test
q "insert into public.platform_admins (user_id, role) values ('$admin', 'zella_owner')" > /dev/null
end_of() { q "select current_period_end from public.subscriptions where business_id = '$1'"; }
plan_next() { q "select tier || ':' || minutes from public.zella_billing_plan_at('$1', (select current_period_end from public.subscriptions where business_id = '$1'))"; }
plan_now() { q "select tier from public.zella_billing_plan_current('$1')"; }

if ! zown_now; then
# ---- before: the defect (c1) -----------------------------------------------------------------------------------
read -r b0 v0 <<< "$(opc_biz "Effect Before" EB)"
apex0=$(q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
           values ('$b0', 2, 'apex', 'monthly', $(opc_price apex), 0, 1750, 1750, 5000, 10, 3, 3, array['en'], 'before-apex-1', 'x') returning id")
c0=$(as_user "$admin" aal2 "select public.zella_admin_plan_change_start('$b0', '$apex0', 'Before the fix') ->> 'change_id'")
q "update public.billing_plan_changes set status = 'failed' where id = '$c0'" > /dev/null
[ "$(plan_next "$b0")" = "apex:1750" ] && ok "before: an upgrade never paid still gives the next period the higher plan (the c1 defect reproduces)" || bad "before c1: $(plan_next "$b0")"
q "update public.billing_plan_changes set status = 'cancelled' where business_id = '$b0'" > /dev/null

# ---- apply cycle ---------------------------------------------------------------------------------------------
zf_cycle zella_plan_change_on_effect zella_plan_change_on_effect_rollback 'public.zella_plan_change_begin(uuid,text,text,text,uuid)'
out=$("${P[@]}" -d "$DB" -c "begin isolation level repeatable read" -f "$ZF_REPO/sql/zella_plan_change_on_effect.sql" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refuses to run outside read committed" || bad "isolation"

# CodeAnt on #811: the rollback runs an archived definition only when it is production's exact text (its md5 matches the
# archive row AND production's known version); otherwise it refuses and nothing changes
"${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists ${OPC_DB}_arc" -c "create database ${OPC_DB}_arc template $OPC_TEMPLATE" > /dev/null
ARC=${OPC_DB}_arc; qa() { "${P[@]}" -d "$ARC" -c "$1"; }
"${P[@]}" -d "$ARC" -f "$ZF_REPO/sql/zella_plan_change_on_effect.sql" > /dev/null 2>&1
fpa() { qa "select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text)) || ':' || (select count(*) from information_schema.columns where table_name = 'billing_plan_changes') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'"; }
pre=$(fpa); sig='public.zella_plan_change_next(uuid)'
qa "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_plan_change_on_effect' and signature = '$sig'" > /dev/null
out=$("${P[@]}" -d "$ARC" -f "$ZF_REPO/sql/rollback/zella_plan_change_on_effect_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_ARCHIVE_MISMATCH* ]] && [ "$(fpa)" = "$pre" ] && ok "rollback: an archived text that doesn't match its md5 is refused, nothing changed" || bad "archive md5: $(echo "$out" | grep -m1 ERROR)"
qa "update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_plan_change_on_effect' and signature = '$sig'" > /dev/null
out=$("${P[@]}" -d "$ARC" -f "$ZF_REPO/sql/rollback/zella_plan_change_on_effect_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_ARCHIVE_MISMATCH* ]] && [ "$(fpa)" = "$pre" ] && ok "rollback: a consistent archive row that isn't production's version is refused too" || bad "archive version: $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -d postgres -c "drop database $ARC" > /dev/null
fi

# ---- the c1 case, fixed ----------------------------------------------------------------------------------------
read -r b1 v1 <<< "$(opc_biz "Effect One" E1)"; u1=$(owner_of "$b1")
c1=$(q "select public.zella_plan_change_begin('$b1', 'apex', 'owner', 'Owner chose it in Settings', '$u1') ->> 'change_id'")
[ "$(q "select count(*) from public.business_plans where business_id = '$b1'")" = "1" ] && ok "starting an upgrade writes no plan version" || bad "version at start"
[ "$(q "select body ->> 'unit_amount' from public.billing_outbox where idempotency_key = 'price:change:$c1'")" = "$(opc_price apex)" ] \
  && ok "the change's Stripe Price is the price list's Apex price, made for the change" || bad "change price"
zf_sent "$b1" price_E1A "{\"unit_amount\":$(opc_price apex)}" > /dev/null
[ "$(q "select local_kind || ':' || (local_id = '$c1') from public.billing_stripe_links where stripe_id = 'price_E1A'")" = "plan_change_price:true" ] \
  && ok "linked to the change, not to a plan version" || bad "link kind"
zf_sent "$b1" upcoming_E1 '{"total":36774}' > /dev/null
[ "$(q "select status || ':' || preview_total_minor from public.billing_plan_changes where id = '$c1'")" = "previewed:36774" ] && ok "Stripe's preview is stored" || bad "preview"
[ "$(plan_now "$b1")" = "nova" ] && [ "$(plan_next "$b1")" = "nova:600" ] && ok "while it waits, neither the plan in force nor the next period sees Apex" || bad "waiting: $(plan_now "$b1") $(plan_next "$b1")"
as_user "$u1" aal2 "select public.zella_owner_plan_change_confirm('$b1', '$c1')" > /dev/null
[ "$(q "select (body #>> '{items,0,price}') || ',' || (body ->> 'payment_behavior') from public.billing_outbox where idempotency_key = 'upgrade:$c1'")" = "price_E1A,pending_if_incomplete" ] \
  && ok "the owner's confirm charges the saved card through the pending update, with the change's own Price" || bad "upgrade body"
q "update public.billing_outbox set status = 'sent', updated_at = now() - interval '1 minute' where idempotency_key = 'upgrade:$c1'" > /dev/null
[ "$(zf_apply evt_e1x customer.subscription.pending_update_expired '{"id":"sub_E1","object":"subscription","status":"active","livemode":false}')" = "applied" ] \
  && [ "$(q "select status from public.billing_plan_changes where id = '$c1'")" = "failed" ] && ok "Stripe drops the unpaid upgrade: the change fails" || bad "expired"
[ "$(plan_now "$b1")" = "nova" ] && [ "$(plan_next "$b1")" = "nova:600" ] && [ "$(q "select count(*) from public.business_plans where business_id = '$b1'")" = "1" ] \
  && ok "c1 fixed: an upgrade never paid changes neither the plan in force nor the next period" || bad "c1 after: $(plan_now "$b1") $(plan_next "$b1")"

# ---- upgrade paid: the version is written then, once ------------------------------------------------------------
read -r b2 v2 <<< "$(opc_biz "Effect Two" E2)"; u2=$(owner_of "$b2")
c2=$(q "select public.zella_plan_change_begin('$b2', 'apex', 'owner', 'Owner chose it in Settings', '$u2') ->> 'change_id'")
zf_sent "$b2" price_E2A "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$b2" upcoming_E2 '{"total":36774}' > /dev/null
as_user "$u2" aal2 "select public.zella_owner_plan_change_confirm('$b2', '$c2')" > /dev/null
[ "$(zf_apply evt_e2a invoice.paid "$(opc_inv in_E2A 30000 E2 price_E2A)")" = "quarantined" ] && [ "$(q "select count(*) from public.business_plans where business_id = '$b2'")" = "1" ] \
  && ok "paid at another amount than the preview: quarantined, no version written" || bad "amount"
[ "$(zf_apply evt_e2b invoice.paid "$(opc_inv in_E2B 36774 E2 price_OTHER)")" = "quarantined" ] && ok "a price that isn't ours: quarantined" || bad "price"
before=$(q "select granted from public.allowance_buckets where business_id = '$b2' and resource = 'minutes' and kind = 'plan'")
[ "$(zf_apply evt_e2c invoice.paid "$(opc_inv in_E2C 36774 E2 price_E2A)")" = "applied" ] && [ "$(q "select status from public.billing_plan_changes where id = '$c2'")" = "applied" ] \
  && ok "paid at the preview with the change's Price: applied" || bad "apply: $(q "select error from public.billing_events where external_event_id = 'evt_e2c'")"
[ "$(q "select tier || ':' || (effective_from = to_timestamp(c.proration_date)) || ':' || (b.id = c.to_plan_id) from public.business_plans b join public.billing_plan_changes c on c.id = '$c2' where b.idempotency_key = 'plan-change:$c2'")" = "apex:true:true" ] \
  && ok "the Apex version is written now, effective at the proration time the charge used" || bad "written"
[ "$(q "select price_cents from public.business_plans where idempotency_key = 'plan-change:$c2'")" = "$(opc_price apex)" ] && ok "its price is the price list's" || bad "written price"
[ "$(q "select local_kind || ':' || (local_id = (select to_plan_id from public.billing_plan_changes where id = '$c2')) from public.billing_stripe_links where stripe_id = 'price_E2A'")" = "plan_price:true" ] \
  && ok "the Price now belongs to the new version (renewals bind to it)" || bad "relink"
[ "$(plan_now "$b2")" = "apex" ] && [ "$(plan_next "$b2")" = "apex:1750" ] && ok "the plan in force and the next period are Apex" || bad "after paid"
after=$(q "select granted from public.allowance_buckets where business_id = '$b2' and resource = 'minutes' and kind = 'plan'")
[ "$(echo "$after > $before" | bc)" = 1 ] && ok "prorated extra minutes for the rest of the period ($before to $after)" || bad "extra $before $after"
q "update public.billing_events set status = 'received' where external_event_id = 'evt_e2c'" > /dev/null
zf_apply evt_e2c invoice.paid "$(opc_inv in_E2C 36774 E2 price_E2A)" > /dev/null
[ "$(q "select count(*) from public.business_plans where idempotency_key like 'plan-change:$c2'")" = "1" ] && [ "$(q "select granted from public.allowance_buckets where business_id = '$b2' and resource = 'minutes' and kind = 'plan'")" = "$after" ] \
  && ok "the same event again writes no second version and grants nothing twice" || bad "idempotent"
q "select public.zella_plan_change_write_version('$c2', now())" > /dev/null
[ "$(q "select count(*) from public.business_plans where business_id = '$b2'")" = "2" ] && ok "writing the version again returns the same one" || bad "write twice"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_paid' and entity_id = '$c2'")" = "1" ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'plan_changed' and business_id = '$b2' and title = 'The owner upgraded Nova to Apex'")" = "1" ] \
  && ok "Zella Voice is told: a billing timeline entry and one alert to the team" || bad "told: $(q "select title from public.platform_alerts where kind = 'plan_changed'")"
[ "$(as_user "$admin" aal2 "select (public.zella_admin_billing_timeline('$b2') -> 'items') @> '[{\"what\":\"billing.plan_change_paid\"}]'")" = "t" ] && ok "the entry is on the admin billing timeline" || bad "timeline"

# ---- downgrade: written from the period end, hidden until then; cancel restores ----------------------------------
read -r b3 v3 <<< "$(opc_biz "Effect Three" E3)"; u3=$(owner_of "$b3")
c3=$(q "select public.zella_plan_change_begin('$b3', 'core', 'owner', 'Owner chose it in Settings', '$u3') ->> 'change_id'")
zf_sent "$b3" price_E3C "{\"unit_amount\":$(opc_price core)}" > /dev/null
[ -n "$(q "select id from public.billing_outbox where idempotency_key = 'downgrade:$c3'")" ] && ok "a smaller plan asks Stripe for a schedule, nothing charged" || bad "schedule"
zf_sent "$b3" sub_sched_E3 > /dev/null
[ "$(q "select body #>> '{phases,1,items,0,price}' from public.billing_outbox where idempotency_key = 'downgrade:$c3:phases'")" = "price_E3C" ] && ok "its next phase is the change's own Price" || bad "phases"
[ "$(q "select count(*) from public.business_plans where business_id = '$b3'")" = "1" ] && ok "no version before Stripe has the schedule" || bad "early"
zf_sent "$b3" sub_sched_E3 > /dev/null
[ "$(q "select status from public.billing_plan_changes where id = '$c3'")" = "scheduled" ] \
  && [ "$(q "select tier || ':' || (effective_from = (select current_period_end from public.subscriptions where business_id = '$b3')) from public.business_plans where idempotency_key = 'plan-change:$c3'")" = "core:true" ] \
  && ok "scheduled: the Core version is written, effective from the period end" || bad "down written"
[ "$(plan_now "$b3")" = "nova" ] && [ "$(plan_next "$b3")" = "core:200" ] && ok "the plan in force stays Nova until then; the next period is Core" || bad "down now: $(plan_now "$b3") $(plan_next "$b3")"
[ "$(q "select count(*) from public.platform_alerts where kind = 'plan_changed' and business_id = '$b3'")" = "1" ] && ok "the team is told it is scheduled" || bad "told down"
q "select public.zella_plan_change_release('$c3', 'Owner kept the plan', '$u3')" > /dev/null
zf_sent "$b3" sub_sched_E3 '{"status":"released","object":"subscription_schedule"}' > /dev/null
[ "$(q "select status from public.billing_plan_changes where id = '$c3'")" = "cancelled" ] && [ "$(plan_next "$b3")" = "nova:600" ] && [ "$(plan_now "$b3")" = "nova" ] \
  && ok "cancelled before the period end: the old plan is restored for the next period" || bad "restore: $(plan_next "$b3")"
[ "$(q "select local_id = (select restore_plan_id from public.billing_plan_changes where id = '$c3') from public.billing_stripe_links where stripe_id = 'price_E3'")" = "t" ] \
  && ok "the Price Stripe keeps billing belongs to the restored version" || bad "restore link"
# a downgrade cancelled before its version was written writes nothing
read -r b4 v4 <<< "$(opc_biz "Effect Four" E4)"; u4=$(owner_of "$b4")
c4=$(q "select public.zella_plan_change_begin('$b4', 'core', 'owner', 'Owner chose it in Settings', '$u4') ->> 'change_id'")
q "update public.billing_plan_changes set status = 'cancelled' where id = '$c4'" > /dev/null
[ "$(q "select public.zella_plan_change_restore('$c4') is null")" = "t" ] || bad "restore of nothing"
[ "$(q "select count(*) from public.business_plans where business_id = '$b4'")" = "1" ] && ok "a downgrade cancelled before it was scheduled writes nothing" || bad "nothing"

# ---- who, what, and switches --------------------------------------------------------------------------------------
[ "$(as_user_e "$admin" aal2 "select public.zella_admin_plan_change_start('$b1', '$v1', 'Old way to start')")" = "OWNER_VERIFICATION_REQUIRED" ] && ok "the start by version id is refused (only the owner, by phone once verified)" || bad "old start"
[ "$(as_user_e "$u1" aal2 "select public.zella_admin_plan_change_start('$b1', '$v1', 'Old way to start')")" = "NOT_ALLOWED" ] && ok "and a business owner gets NOT_ALLOWED there" || bad "old start owner"
[ "$(qe "select public.zella_plan_change_begin('$b1', 'custom', 'owner', 'Owner chose it', '$u1')")" = "CUSTOM_IS_QUOTED" ] && ok "Custom is refused" || bad "custom"
[ "$(qe "select public.zella_plan_change_begin('$b1', 'nova', 'owner', 'Owner chose it', '$u1')")" = "SAME_PLAN" ] && ok "the same plan is refused" || bad "same"
[ "$(qe "select public.zella_plan_change_begin('$b1', 'gold', 'owner', 'Owner chose it', '$u1')")" = "INVALID_INPUT" ] && ok "an unknown plan is refused" || bad "unknown"
[ "$(as_user_e "$u1" aal2 "select public.zella_plan_change_begin('$b1', 'apex', 'owner', 'Owner chose it', '$u1')")" = "permission" ] && ok "the shared start is server only" || bad "begin grant"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
n0=$(q "select count(*) from public.billing_plan_changes")
[ "$(q "select public.zella_plan_change_begin('$b1', 'apex', 'owner', 'Owner chose it in Settings', '$u1') ->> 'status'")" = "dry_run" ] \
  && [ "$(q "select count(*) from public.billing_plan_changes")" = "$n0" ] && [ "$(q "select count(*) from public.billing_outbox where business_id = '$b1' and created_at > now() - interval '1 second'")" = "0" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_dry_run' and business_id = '$b1'")" = "1" ] \
  && ok "payments off: a dry run is recorded, nothing changes or is queued for Stripe" || bad "dry run"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
# automatic payment off: no pending update (it needs charge_automatically)
read -r b5 v5 <<< "$(opc_biz "Effect Five" E5)"; u5=$(owner_of "$b5")
c5=$(q "select public.zella_plan_change_begin('$b5', 'apex', 'owner', 'Owner chose it in Settings', '$u5') ->> 'change_id'")
zf_sent "$b5" price_E5A "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$b5" upcoming_E5 '{"total":36774}' > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$b5'" > /dev/null
[ "$(as_user_e "$u5" aal2 "select public.zella_owner_plan_change_confirm('$b5', '$c5')")" = "AUTO_DEBIT_OFF" ] && ok "automatic payment off: the confirm is refused (AUTO_DEBIT_OFF)" || bad "autopay"
# another business: never sees or confirms this one's change (TEN-7)
[ "$(as_user_e "$u1" aal2 "select public.zella_owner_plan_change_confirm('$b5', '$c5')")" = "NOT_ALLOWED" ] && ok "another business's owner can't confirm it" || bad "cross confirm"
[ "$(as_user_e "$u1" aal2 "select public.zella_owner_plan_change('$b5')")" = "NOT_ALLOWED" ] && ok "nor read it" || bad "cross read"
[ "$(as_user_e "$u1" aal2 "select public.zella_owner_plan_change_confirm('$b1', '$c5')")" = "NOT_FOUND" ] && ok "naming one's own business with another's change finds nothing" || bad "cross id"
zown_now || { out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/zella_plan_change_on_effect_rollback.sql" 2>&1); [[ "$out" == *ROLLBACK_HAS_DATA* ]] && ok "the rollback refuses while changes by tier exist" || bad "rollback data: $(echo "$out" | grep -m1 ERROR)"; }
"${P[@]}" -d postgres -c "drop database if exists $OPC_DB" > /dev/null 2>&1
echo "$fails failed"; rc=0; [ "$fails" = 0 ] || rc=1
zown_now || zown_again "$HERE/run.sh" || rc=1
exit $rc
