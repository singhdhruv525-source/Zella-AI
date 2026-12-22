#!/usr/bin/env bash
# The renewal checkout, server side, part 2 (D-217, D-218; owner, 20 Dec 2026), sql/zella_renewal_checkout_part2.sql on top
# of part 1. BEFORE=1 runs the same checks with a file that changes nothing, to show they fail without it.
# Checks: needs part 1 (refused without it); the checkout's waiting PaymentIntent command for billing-api, server only;
# the checkout as billing-api checks it (business, status, amount, PaymentIntent, customer), server only, never another
# business's; the owner's status (pending, then paid once Stripe's payment is applied), owner only; the renewal link's
# pg_cron job always left switched off, a same-named job running something else refused; rollback exact (functions, grants, the
# job), twice; applies again. Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is
# called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zrc2_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrc2_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_renewal_checkout_part2 zella_renewal_checkout   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations zella_payment_stop_notice
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_renewal_checkout_part2.sql"; RB="$REPO/sql/rollback/zella_renewal_checkout_part2_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
ferr() { "${P[@]}" -f "$1" 2>&1 | code; }
as() { q "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" | tail -n +2; }
aserr() { "${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" 2>&1 | code; }
fp() { q "select md5(coalesce(string_agg(x, '|' order by x), '')) from (
    select p.proname || coalesce(array_to_string(p.proacl, ','), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'zella_%renewal%'
    union all select 'job:' || jobname || active::text || command from cron.job where jobname = 'zella_renewal_link') s"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_renewal_link'), 'none')"; }

if ! zown_now; then
if [ "${BEFORE:-0}" != 1 ]; then
  [ "$(ferr "$REPO/sql/zella_renewal_checkout_part2.sql")" = VERSION_MISMATCH ] && ok "refused without part 1" || bad "applied without part 1"
else bad "refused without part 1 (the no-op file applies)"; fi
"${P[@]}" -f "$REPO/sql/zella_renewal_checkout.sql" > /dev/null 2>&1 || { bad "part 1: $("${P[@]}" -f "$REPO/sql/zella_renewal_checkout.sql" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
FP0=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply"
[ "$(job)" = "false|17 * * * *|select public.zella_renewal_link_due(50)" ] && ok "the renewal link's job is created switched off" || bad "job: $(job)"
else [ "$(job | cut -d"|" -f2-)" = "17 * * * *|select public.zella_renewal_link_due(50)" ] && ok "the renewal link's job is there" || bad "job: $(job)"; fi

O=cb200000-0000-0000-0000-000000000001; ST=cb200000-0000-0000-0000-000000000002; R=cb200000-0000-0000-0000-0000000000a1; X=cb200000-0000-0000-0000-0000000000a2
q "insert into auth.users (id, email, invited_at) values ('$O', 'part2-owner@test.invalid', now()), ('$ST', 'part2-staff@test.invalid', now());
   insert into public.platform_settings (key, value) values ('payments_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb;" > /dev/null
i=0; for b in $R $X; do i=$((i + 1))
  q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values ('$b', 'Part Two $i', (select id from public.industries where slug = 'beauty-salon'), 'active', '+1512555050$i', 'America/Chicago');
     insert into public.business_members (business_id, user_id, role, status) values ('$b', '$O', 'owner', 'active'), ('$b', '$ST', 'staff', 'active');
     insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('cus_part2_$i', 'customer', '$b', false);
     insert into public.subscriptions (business_id, status, provider, external_subscription_id, billing_interval, current_period_start, current_period_end, metadata)
       values ('$b', 'active', 'stripe', 'sub_part2_$i', 'monthly', now() - interval '25 days', now() + interval '5 days', '{\"collection_method\":\"send_invoice\"}'::jsonb);
     insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version, effective_from)
       values ('$b', 1, 'nova', 'monthly', 49900, 0, 'USD', 600, 800, 2500, 5, 1, 1, array['en'], 'plan-part2-$i', md5('$b'), 'v11', now() - interval '1 month')" > /dev/null || bad "fixture $i"
done
H=$(q "select encode(sha256(convert_to(public.zella_billing_consent_text('plan', 49900, false, null, 0), 'UTF8')), 'hex')")
CK=$(as "$O" "select public.zella_owner_renewal_checkout_start('$R', 'nova', 'monthly', '[]'::jsonb, 'key-part2-0001', '$H') ->> 'checkout_id'")
[ -n "$CK" ] || bad "start"
OB=$(q "select id from public.billing_outbox where local_id = '$CK'")
[ "$(q "select public.zella_billing_renewal_next_command('$CK')")" = "$OB" ] && ok "the waiting PaymentIntent command, for billing-api to send now" || bad "next command"
[ "$(aserr "$O" "select public.zella_billing_renewal_next_command('$CK')")" != "" ] || [ "$("${P[@]}" -c "set role authenticated; select public.zella_billing_renewal_next_command('$CK')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "the command: server only" || bad "next command open to people"
row=$(q "select public.zella_billing_renewal_checkout_row('$R', '$CK')")
[ "$(jq -r '[.status, .amount_minor, .customer, (.payment_intent // "none")] | join("|")' <<< "$row")" = "pending|49900|cus_part2_1|none" ] && ok "the checkout as billing-api checks it" || bad "row: $row"
[ "$(q "select coalesce(public.zella_billing_renewal_checkout_row('$X', '$CK')::text, 'null')")" = null ] && ok "never another business's checkout" || bad "cross business row"
[ "$("${P[@]}" -c "set role authenticated; select public.zella_billing_renewal_checkout_row('$R', '$CK')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "the row: server only" || bad "row open"
[ "$(as "$O" "select public.zella_owner_renewal_checkout_status('$R', '$CK') ->> 'status'")" = pending ] && ok "the owner's status: pending" || bad "status pending"
[ "$(aserr "$ST" "select public.zella_owner_renewal_checkout_status('$R', '$CK')")" = NOT_ALLOWED ] && ok "staff can't read it" || bad "staff status"
[ "$(aserr "$O" "select public.zella_owner_renewal_checkout_status('$X', '$CK')")" = NOT_FOUND ] && ok "another business's checkout: not found" || bad "cross business status"
q "update public.billing_outbox set stripe_id = 'pi_part2', response = '{\"id\":\"pi_part2\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OB';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OB'" > /dev/null
EV=$(q "insert into public.billing_events (provider, external_event_id, type, data, status, event_created_at) values ('stripe', 'evt_part2', 'payment_intent.succeeded', '{}'::jsonb, 'received', now()) returning id" | head -1)
q "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', 'pi_part2', 'status', 'succeeded', 'amount', 49900, 'currency', 'usd', 'customer', 'cus_part2_1',
     'metadata', jsonb_build_object('renewal_checkout_id', '$CK'))) from public.billing_events e where e.id = '$EV'" > /dev/null
[ "$(as "$O" "select public.zella_owner_renewal_checkout_status('$R', '$CK') ->> 'status'")|$(q "select coalesce(public.zella_billing_renewal_next_command('$CK')::text, 'none')")" = "paid|none" ] && ok "paid once Stripe's payment is applied; no command waits" || bad "status paid"
if zown_now; then finish; exit; fi   # production now: only what the file does is checked
# CodeAnt on #896: the file always leaves its job switched off; a same-named job running something else is refused
"${P[@]}" -f "$RB" > /dev/null 2>&1 || bad "rollback before the job check"
q "select cron.schedule('zella_renewal_link', '0 9 * * *', 'select public.zella_renewal_link_due(10)')" > /dev/null
OUT=$("${P[@]}" -f "$F" 2>&1); [ "$(grep -c JOB_NAME_TAKEN <<< "$OUT")" -ge 1 ] && [ "$(job)" = "true|0 9 * * *|select public.zella_renewal_link_due(10)" ] && [ "$(q "select to_regprocedure('public.zella_billing_renewal_next_command(uuid)') is null")" = t ] \
  && ok "a same-named job running something else: refused, nothing applied, that job unchanged" || bad "other job: $(job) $(grep -m1 ERROR <<< "$OUT")"
q "select cron.unschedule('zella_renewal_link')" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "apply"
q "update cron.job set active = true where jobname = 'zella_renewal_link'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(job)" = "false|17 * * * *|select public.zella_renewal_link_due(50)" ] && ok "run again over its own job switched on: switched off again" || bad "own job left on: $(job)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 || bad "rollback after the job check"
q "select coalesce(cron.unschedule('zella_renewal_link'), true) where exists (select 1 from cron.job where jobname = 'zella_renewal_link')" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "apply again"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback is exact (functions, grants, the job)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(job)" = "false|17 * * * *|select public.zella_renewal_link_due(50)" ] && ok "applies again" || bad "apply again: $(job)"
rc=0; finish || rc=1
zown_again || rc=1
exit $rc
