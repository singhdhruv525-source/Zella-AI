#!/bin/bash
# Our own documents behind signed links (sql/zella_email_documents.sql, owner decision MA4, SEC-16): the E11 and P7
# emails link a document made in the event's transaction; the link opens exactly one document of one business for 7
# days; an expired, tampered, other business's or other document's link is refused; only the code's hash is stored;
# amounts are the stored cents; signed in people reach only their own business's documents. Apply, again, exact
# rollback, again, apply. Isolated server only (QA-1); fake data (SEC-4). Template: ZPG_TEMPLATE (zemail_live).
#   tests/email_system/documents.sh
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zemail_live}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zemail_docs}
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Salon' 'America/Denver')
for b in "$BA" "$BB"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}04" staff > /dev/null; member "$BB" "${U}06" owner > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
M=zella_email_documents
apply_cycle $M
# a document committed while the rollback runs: the rollback waits for it, then refuses (the document is never dropped)
"${P[@]}" -c "begin; select public.zella_document_create('$BB', 'receipt', 'race:1', '{\"item\":\"Minutes pack\"}'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
sleep 0.7
RB=$(rollback_try $M); wait
[ "$RB" = ROLLBACK_BLOCKED ] && [ "$(q "select count(*) from public.business_documents where source = 'race:1'")" = 1 ] \
  && ok "the rollback locks out document writers before it checks: a document written meanwhile blocks it, never lost" || bad "rollback race: $RB"
q "insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.example.com\"') on conflict (key) do update set value = excluded.value" > /dev/null
open_doc() { srv "select public.zella_document_open('$1', '$2') ->> '${3:-kind}'"; }
render() { q "select data from public.billing_email_intents where dedupe_key = '$1'" | node "$REPO/tests/email_system/render.mjs" "$2"; }

# ---- E11: an extra location added links its plan change confirmation, the charge from the paid invoice's stored cents
q "insert into public.billing_invoices (business_id, stripe_invoice_id, status, number, currency, total_minor, amount_due_minor, amount_paid_minor, period_start, period_end, paid_at, livemode)
   values ('$BA', 'in_testA', 'paid', 'ZV 2026 0158', 'usd', 2768, 2768, 2768, now() - interval '1 day', now() + interval '20 days', now(), false)" > /dev/null
LB=$(q "insert into public.locations (business_id, name, status, is_extra, went_live_at) values ('$BA', 'Bayview', 'active', true, now()) returning id" | head -1)
XL=$(q "insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_invoice_id, activated_at, confirmed_by, confirmed_at, stripe_price, location_id)
        values ('$BA', 'extra_phone_number', 'v11', 1500, 'active', 'A second number', '${U}01', 'business_owner', 'in_testA', now(), '${U}01', now(), 'price_testA', '$LB') returning id" 2>&1 | head -1)
[[ "$XL" =~ ^[0-9a-f-]{36}$ ]] || { bad "extra line: $XL"; loc_done; exit 1; }
q "select public.zella_billing_email('$BA', 'E11', '$XL', '1', jsonb_build_object('what', 'Extra location: Bayview', 'monthly', '\$39.00', 'newTotal', '\$1,133.00', 'date', 'Dec 10, 2026'))" > /dev/null
URL=$(q "select data ->> 'documentUrl' from public.billing_email_intents where dedupe_key = 'email:E11:$XL:1'")
[[ "$URL" =~ ^https://app\.example\.com/documents\?d=([0-9a-f-]{36})\&t=([0-9a-f]{64})$ ]] && ok "E11: the email carries a signed link to its document" || { bad "E11 url: $URL"; loc_done; exit 1; }
D1=${BASH_REMATCH[1]}; T1=${BASH_REMATCH[2]}
[ "$(q "select count(*) from public.business_document_links where token_hash = '$T1'")/$(q "select count(*) from public.business_document_links where token_hash = encode(sha256(convert_to('$T1', 'UTF8')), 'hex')")" = "0/1" ] \
  && ok "only the code's SHA-256 is stored, never the code" || bad "hash"
[ "$(q "select (facts ->> 'chargedCents') || '/' || (facts ->> 'monthlyCents') || '/' || (facts ->> 'invoice') from public.business_documents where id = '$D1'")" = "2768/1500/ZV 2026 0158" ] \
  && ok "the document's amounts are the paid invoice's and the price's stored cents (DB-11), never worked out again" || bad "cents"
[ "$(q "select extract(epoch from expires_at - created_at)::int from public.business_document_links where document_id = '$D1'")" = 604800 ] && ok "the link works for 7 days" || bad "expiry"
grep -q "Download the confirmation (PDF): https://app.example.com/documents?d=$D1&t=$T1" <<< "$(render "email:E11:$XL:1" E11)" && ok "E11 renders with the link as its button, never an attachment" || bad "E11 render"
q "select public.zella_billing_email('$BA', 'E11', '$XL', '1', '{}')" > /dev/null
[ "$(q "select count(*) from public.business_documents where business_id = '$BA'")/$(q "select count(*) from public.business_document_links")" = "1/1" ] && ok "the same event again makes no second document or link" || bad "replay"

# ---- P7: a closed location links its location change confirmation
LC=$(q "insert into public.locations (business_id, name, status, closed_at, close_reason) values ('$BA', 'Westside', 'closed', now(), 'Lease ended') returning id" 2>&1 | head -1)
# two numbers held with different dates (closed, reopened, closed again): the lower number is held longer
q "with n as (insert into public.business_phone_numbers (business_id, e164) values ('$BA', '+15555550100'), ('$BA', '+15555550101') returning id, e164)
   insert into public.location_number_holds (business_id, location_id, number_id, held_until)
   select '$BA', '$LC', n.id, case when n.e164 = '+15555550100' then now() + interval '30 days' else now() + interval '10 days' end from n" > /dev/null
# its fee: the extra location's line, never a higher extra number line of the same location (review of #188)
q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_item, activated_at)
   values ('$BA', 'extra_phone_number', '$LC', 'v-test', 5000, 'active', 'Test fixture line', '${U}01', 'business_owner', 'price_XN', 'si_XN', now())" > /dev/null
q "select public.zella_location_email('$BA', 'P7', '$LC', '{\"location\":\"Westside\",\"moved\":0,\"cancelled\":0}', public.zella_email_people('$BA', array['owner']))" > /dev/null
U7=$(q "select data ->> 'documentUrl' from public.billing_email_intents where dedupe_key = 'email:P7:$LC'")
[[ "$U7" =~ \?d=([0-9a-f-]{36})\&t=([0-9a-f]{64})$ ]] && D2=${BASH_REMATCH[1]} T2=${BASH_REMATCH[2]} && [ "$(open_doc "$D2" "$T2")" = location_change ] \
  && ok "P7: a closed location's email links its location change confirmation" || bad "P7 $U7"
grep -q "View the confirmation (PDF)" <<< "$(render "email:P7:$LC" P7)" && ok "P7 renders the link as a quiet link" || bad "P7 render"
HD=$(q "select (facts ->> 'phone' = public.zella_location_phone_text('+15555550101') and facts ->> 'holdUntil' = public.zella_business_time_text('$BA', now() + interval '10 days', false)
          and facts -> 'holds' = jsonb_build_array(
            jsonb_build_object('phone', public.zella_location_phone_text('+15555550101'), 'holdUntil', public.zella_business_time_text('$BA', now() + interval '10 days', false)),
            jsonb_build_object('phone', public.zella_location_phone_text('+15555550100'), 'holdUntil', public.zella_business_time_text('$BA', now() + interval '30 days', false))))::text
        from public.business_documents where source = 'location_closed:$LC'")
[ "$HD" = true ] && ok "P7: each held number shows its own date, one line per number" || bad "holds $(q "select facts from public.business_documents where source = 'location_closed:$LC'")"
[ "$(q "select coalesce(facts ->> 'monthlyEndingCents', 'none') from public.business_documents where source = 'location_closed:$LC'")" = none ] && ok "P7: an extra number line at the location is never shown as the location's fee that ends" || bad "P7 fee $(q "select facts ->> 'monthlyEndingCents' from public.business_documents where source = 'location_closed:$LC'")"

# ---- opening: exactly this document, not expired; one answer for everything else
R=$(srv "select public.zella_document_open('$D1', '$T1')")
[ "$(echo "$R" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['kind'], d['business']['name'], d['facts']['chargedCents'], bool(d['ref']))")" = "plan_change Test Acme Salons 2768 True" ] \
  && ok "a good link opens its document: the kind, the business and the stored amounts" || bad "open $R"
[ "$(q "select opened_count from public.business_document_links where document_id = '$D1'")" = 1 ] && ok "each opening is counted on the link" || bad "count"
BAD=${T1:0:63}$( [ "${T1:63:1}" = 0 ] && echo 1 || echo 0 )
[ "$(open_doc "$D1" "$BAD")" = LINK_INVALID ] && ok "a tampered code is refused" || bad "tampered"
[ "$(open_doc "$D2" "$T1")" = LINK_INVALID ] && ok "a link for one document can't open another document" || bad "wrong doc"
DB=$(q "select public.zella_document_create('$BB', 'receipt', 'pack:test-b', '{\"item\":\"Minutes pack\",\"amountCents\":8900,\"currency\":\"USD\"}')")
TB=$(q "select public.zella_document_link_url('$DB')" | sed -E 's/.*&t=//')
[ "$(open_doc "$DB" "$T1")/$(open_doc "$D1" "$TB")" = "LINK_INVALID/LINK_INVALID" ] && ok "another business's link opens nothing of this business, and the other way round (TEN-7)" || bad "cross business"
[ "$(open_doc "$DB" "$TB")" = receipt ] && ok "receipts: the call point makes one, and its own link opens it" || bad "receipt"
[ "$(q "select public.zella_document_create('$BB', 'receipt', 'pack:test-b', '{}') = '$DB'")" = t ] && ok "the same receipt source again returns the same document" || bad "receipt twice"
q "update public.business_document_links set expires_at = now() - interval '1 second' where document_id = '$D1'" > /dev/null
[ "$(open_doc "$D1" "$T1")" = LINK_EXPIRED ] && ok "an expired link is refused (it says so, so the page can offer a fresh one)" || bad "expired"
[ "$(open_doc "$D1" "short")" = LINK_INVALID ] && ok "a code of the wrong shape is refused before any lookup" || bad "shape"

# ---- who can reach documents
[ -n "$(as "${U}01" "select public.zella_document_open('$D1', '$T1')" | grep -i 'permission denied')" ] && ok "signed in people can't open links directly (only the edge function, with the server key)" || bad "open grant"
NEW=$(as "${U}01" "select public.zella_document_link_new('$D1')")
[[ "$NEW" =~ \&t=([0-9a-f]{64})$ ]] && [ "$(open_doc "$D1" "${BASH_REMATCH[1]}")" = plan_change ] && ok "an owner gets a fresh link from the app, and it opens" || bad "fresh link $NEW"
[ "$(as "${U}04" "select public.zella_document_link_new('$D1')")/$(as "${U}06" "select public.zella_document_link_new('$D1')")" = "NOT_ALLOWED/NOT_ALLOWED" ] \
  && ok "staff, and another business's owner, can't make a link" || bad "link_new roles"
[ "$(as "${U}01" "select count(*) from public.business_documents")/$(as "${U}04" "select count(*) from public.business_documents")/$(as "${U}06" "select count(*) from public.business_documents where business_id = '$BA'")" = "2/0/0" ] \
  && ok "row security: owners read their own business's documents; staff and other businesses read none" || bad "rls"
[ -n "$(as "${U}01" "select count(*) from public.business_document_links" | grep -i 'permission denied')" ] && ok "nobody signed in reads the links table" || bad "links grant"
q "select setval('public.business_document_ref_seq', 9999)" > /dev/null
R1=$(q "select public.zella_document_create('$BB', 'receipt', 'pack:ref-1', '{}')"); R1=$(q "select ref from public.business_documents where id = '$R1'")
R2=$(q "select public.zella_document_create('$BB', 'receipt', 'pack:ref-2', '{}')"); R2=$(q "select ref from public.business_documents where id = '$R2'")
[[ "$R1" == *" 10000" ]] && [[ "$R2" == *" 10001" ]] && ok "references past 9999 keep every digit (never cut to 4, never repeated)" || bad "refs $R1 / $R2"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once documents exist (roll forward)" || bad "rollback not blocked: $(rollback_err $M)"
loc_done
