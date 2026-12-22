#!/usr/bin/env bash
# Automatic payment changes only with the owner's consent (owner, 20 Dec 2026, D-329), sql/zella_autopay_consent.sql.
# BEFORE=1 runs the same checks with a file that changes nothing, to show they fail without it.
# Checks: a new subscription's automatic payment is on (the default); turning it off or on needs the pop up's exact words
# (CONSENT_REQUIRED, CONSENT_MISMATCH, the other direction's words refused), the active owner only (staff refused), the
# consent recorded once with who, when, the direction, the words and their sha256 (the same key again adds nothing), the
# existing switch then runs (its version, its Stripe command); the old switch is no longer callable by signed in people;
# refuses repeatable read and a drifted switch; applies twice; rollback exact, twice; applies again. Isolated server only
# (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zapc_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zapc_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_autopay_consent   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
. "$REPO/tests/lib/aiphone_fixtures.sh"
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_autopay_consent.sql"; RB="$REPO/sql/rollback/zella_autopay_consent_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
as() { q "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" | tail -n +2; }
aserr() { "${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" 2>&1 | grep -q 'permission denied' && echo DENIED || "${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" 2>&1 | code; }
OFF_WORDS="I agree to turn automatic payment off. I will renew my plan myself before each renewal date, and if I don't, my service stops until I pay."
ON_WORDS="I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel."
sha() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
HOFF=$(sha "$OFF_WORDS"); HON=$(sha "$ON_WORDS")
set_c() { aserr "$O" "select public.zella_owner_autopay_set_consent('$B', $1, '$2', '$3')"; }
fp() { q "select string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || coalesce((select string_agg(x::text, ',' order by x::text) from unnest(p.proacl) x), ''), ' ' order by 1)
          from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_owner_autopay_set', 'zella_owner_autopay_set_consent', 'zella_billing_autopay_consent_text')"; }

O=cd000000-0000-0000-0000-000000000001; ST=cd000000-0000-0000-0000-000000000002; B=cd000000-0000-0000-0000-0000000000a1
q "insert into auth.users (id, email, invited_at) values ('$O', 'autopay-owner@test.invalid', now()), ('$ST', 'autopay-staff@test.invalid', now());
   insert into public.platform_settings (key, value) values ('payments_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb;
   insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$B', 'Autopay Test', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550401', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active'), ('$B', '$ST', 'staff', 'active');
   insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('cus_autopay1', 'customer', '$B', false);
   insert into public.subscriptions (business_id, status, provider, external_subscription_id, billing_interval, current_period_start, current_period_end, metadata)
     values ('$B', 'active', 'stripe', 'sub_autopay1', 'monthly', now() - interval '10 days', now() + interval '20 days', '{}'::jsonb)" > /dev/null || { bad "fixtures"; finish; exit 1; }
FP0=$(fp)
[ "$(as "$O" "select public.zella_owner_autopay_status('$B') ->> 'on'")" = true ] && ok "a new subscription: automatic payment is on (everyone's default)" || bad "default"
if ! zown_now; then
[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$REPO/sql/zella_autopay_consent.sql" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply"
fi
[ "$(q "select public.zella_billing_autopay_consent_text(false)")" = "$OFF_WORDS" ] && [ "$(q "select public.zella_billing_autopay_consent_text(true)")" = "$ON_WORDS" ] \
  && ok "the pop up's words, one for each direction (the same as paymentConsent.js)" || bad "words"
# off
[ "$(set_c false autopay-key-0001 '')" = CONSENT_REQUIRED ] && ok "no words agreed: refused" || bad "no hash: $(set_c false autopay-key-0001 '')"
[ "$(set_c false autopay-key-0001 "$HON")" = CONSENT_MISMATCH ] && ok "the other direction's words: refused" || bad "wrong words"
[ "$(aserr "$ST" "select public.zella_owner_autopay_set_consent('$B', false, 'autopay-key-0001', '$HOFF')")" = NOT_ALLOWED ] && ok "staff can't change it" || bad "staff"
[ "$(q "select count(*) from public.audit_logs where business_id = '$B' and action = 'billing.autopay_consent'")|$(q "select coalesce(desired_autopay::text, 'none') from public.subscriptions where business_id = '$B'")" = "0|none" ] \
  && ok "a refusal changes nothing and records no consent" || bad "refusals changed something"
OLD=$("${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$O', 'role', 'authenticated', 'aal', 'aal2')::text, false); select public.zella_owner_autopay_set('$B', false, 'autopay-key-0009')" 2>&1)
grep -q 'permission denied' <<< "$OLD" && ok "the old switch without words: no longer callable by signed in people" || bad "old switch open: $(grep -m1 ERROR <<< "$OLD")"
[ "$(set_c false autopay-key-0001 "$HOFF")" = "" ] && ok "the owner turns it off with the pop up's words" || bad "off: $(set_c false autopay-key-0001 "$HOFF")"
[ "$(q "select desired_autopay from public.subscriptions where business_id = '$B'")|$(q "select body ->> 'collection_method' from public.billing_outbox where kind = 'autopay' and business_id = '$B'")" = "f|send_invoice" ] \
  && ok "the switch ran: the choice is recorded and one Stripe command asks for it" || bad "switch"
[ "$(q "select (user_id = '$O') || '|' || (new_data ->> 'direction') || '|' || (new_data ->> 'consent_sha256' = '$HOFF') || '|' || ((new_data ->> 'agreed_at') is not null) from public.audit_logs where business_id = '$B' and action = 'billing.autopay_consent'")" = "true|off|true|true" ] \
  && [ "$(q "select new_data ->> 'words' from public.audit_logs where business_id = '$B' and action = 'billing.autopay_consent'")" = "$OFF_WORDS" ] \
  && ok "the consent is recorded: who, when, the direction, the words and their sha256" || bad "consent record"
[ "$(set_c false autopay-key-0001 "$HOFF")|$(q "select count(*) from public.audit_logs where business_id = '$B' and action = 'billing.autopay_consent'")" = "|1" ] \
  && ok "the same request again: nothing new recorded" || bad "repeat"
# on again (needs a saved card checked moments ago, the existing rule)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\",\"default_payment_method\":\"pm_autopay1\"}'::jsonb,
     card_checked_pm = 'pm_autopay1', card_checked_at = now() where business_id = '$B'" > /dev/null
[ "$(set_c true autopay-key-0002 "$HOFF")" = CONSENT_MISMATCH ] && ok "turning it on with the off words: refused" || bad "on with off words"
[ "$(set_c true autopay-key-0002 "$HON")" = "" ] && [ "$(q "select desired_autopay from public.subscriptions where business_id = '$B'")" = t ] \
  && [ "$(q "select string_agg(new_data ->> 'direction', ',' order by created_at) from public.audit_logs where business_id = '$B' and action = 'billing.autopay_consent'")" = "off,on" ] \
  && ok "the owner turns it back on with the pop up's words, recorded" || bad "on: $(set_c true autopay-key-0002 "$HON")"
# Stripe sandbox, 21 Dec 2026, check 11: the email billing-api gives Stripe's customer before invoices are sent
[ "$(q "select public.zella_billing_customer_email('$B')")" = "autopay-owner@test.invalid" ] && ok "the billing email is the active owner's sign in email, never a staff member's" || bad "billing email: $(q "select public.zella_billing_customer_email('$B')")"
[ "$("${P[@]}" -c "set role authenticated; select public.zella_billing_customer_email('$B')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "the billing email is the server's only" || bad "billing email readable by signed in people"
if zown_now; then finish; exit; fi   # production now: only what the file does is checked
# drift and rollback
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback is exact (functions and grants)" || bad "rollback not exact: $(fp)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "second rollback"
q "create or replace function public.zella_owner_autopay_set(p_business_id uuid, p_on boolean, p_idempotency_key text) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$REPO/sql/zella_autopay_consent.sql" 2>&1 | code)" = VERSION_MISMATCH ] && ok "a drifted switch: refused, nothing applied" || bad "drift"
rc=0; finish || rc=1
zown_again || rc=1
exit $rc
