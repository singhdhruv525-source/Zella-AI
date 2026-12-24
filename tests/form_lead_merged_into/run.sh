#!/usr/bin/env bash
# sql/zella_form_lead_merged_into.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh), never
# production (QA-1). Made up people (SEC-4); nothing is sent (NN-3).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_form_lead_merged_into zella_consent_tie_opt_out   # before #728's files, whose first one it needs; then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zflmi_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
if [ "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$DB'")" = 1 ]; then echo "FAIL $DB exists already"; exit 1; fi
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
M="$REPO/sql/zella_form_lead_merged_into.sql"; R="$REPO/sql/rollback/zella_form_lead_merged_into_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
run() { "${P[@]}" -d "$DB" "$@" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1; }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$DB" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }

if ! zown_now; then
d=$(fp)
[ "$(run -f "$M")" = "VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first" ] && [ "$(fp)" = "$d" ] \
  && ok "before the tie file it refuses, naming it, changing nothing" || bad "dependency guard"
[ -z "$(run -f "$REPO/sql/zella_consent_tie_opt_out.sql")" ] || { bad "apply the tie file"; exit 1; }
fi

B=0f2a0000-0000-0000-0000-0000000000a1; T=0f2a0000-0000-0000-0000-0000000000c9
q "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$B', 'Merge link', 'UTC', true, 'active');
   insert into public.customers (id, business_id, first_name, phone, metadata) values ('$T', '$B', 'Kept', '+15555550763', '{}');
   insert into public.website_forms (business_id, public_key) values ('$B', 'formleadlinkkey0');
   select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key')" > /dev/null   # made up
# (a link as an older record has it: since zella_merge_keeps_opt_out only a merge writes one, so it is written past that trigger)
# the same form details twice: the second finds the first one's lead, whose merge link is $2, and gives the customer it
# became. An error prints instead
again() { "${P[@]}" -d "$DB" -c "begin; select public.zella_form_lead_review(p_business_id => '$B', p_name => 'Someone', p_phone => '$1', p_kind => 'contact_form', p_email => null, p_default_name => 'Website lead', p_source => 'website', p_label => 'Website form', p_consent => '[]', p_evidence => '{}', p_callback => false);
    set local session_replication_role = replica; update public.customers set metadata = metadata || jsonb_build_object('merged_into', '$2') where metadata ? 'form_lead' and business_id = '$B'; set local session_replication_role = origin;
    select 'customer:' || (public.zella_form_lead_review(p_business_id => '$B', p_name => 'Someone', p_phone => '$1', p_kind => 'contact_form', p_email => null, p_default_name => 'Website lead', p_source => 'website', p_label => 'Website form', p_consent => '[]', p_evidence => '{}', p_callback => false) ->> 'customer_id')
        || ':' || (select c.id from public.customers c where c.business_id = '$B' and c.metadata ? 'form_lead'); rollback" 2>&1 | grep -E 'ERROR|^customer:' | tail -1; }
bad0=$(again +15555550763 "not an id"); good0=$(again +15555550763 "$T" | cut -d: -f2)
review() { run -c "begin;
  select public.zella_capture_web_lead('formleadlinkkey0', 'contact_form', 'Someone', '+15555550763', null, 'Hi', '{}'::jsonb, true, null, 'ip-link', null, 'website');
  insert into auth.users (id, email) values ('0f2a0000-0000-0000-0000-0000000000e1', 'owner@example.com') on conflict do nothing;
  insert into public.business_members (business_id, user_id, role, status) values ('$B', '0f2a0000-0000-0000-0000-0000000000e1', 'owner', 'active');
  set local session_replication_role = replica; update public.customers set metadata = metadata || '{\"merged_into\": \"not an id\"}' where metadata ? 'form_lead' and business_id = '$B'; set local session_replication_role = origin;
  update public.duplicate_reviews set status = 'merged', resolved_by = '0f2a0000-0000-0000-0000-0000000000e1', resolved_at = now() where business_id = '$B';
  do \$x\$ begin if not exists (select 1 from public.duplicate_reviews where business_id = '$B' and status = 'merged') then raise exception 'NO_REVIEW'; end if; end \$x\$;
  rollback"; }
if ! zown_now; then
[[ "$bad0" == *"invalid input syntax for type uuid"* ]] && ok "today a repeated form whose lead has a bad merge link fails" || bad "the fault isn't there without the file: [$bad0]"
[[ "$(review)" == *"invalid input syntax for type uuid"* ]] && ok "today merging a form lead with a bad merge link fails" || bad "the review fault isn't there without the file: [$(review)]"

d=$(fp)
[ "$(run -c 'set default_transaction_isolation = serializable' -f "$M" | cut -d: -f1)" = ISOLATION_REQUIRED ] && [ "$(fp)" = "$d" ] && ok "refuses outside read committed" || bad "isolation guard"
acl="select string_agg(p.proname || coalesce(p.proacl::text, '') || p.proowner, ',' order by p.proname) from pg_proc p where p.proname in ('zella_form_consent_confirm_trg', 'zella_form_lead_review')"
g=$(q "$acl")
[ -z "$(run -f "$M")" ] && after=$(fp) && [ -z "$(run -f "$M")" ] && [ "$(fp)" = "$after" ] && [ "$(q "$acl")" = "$g" ] \
  && ok "applies, and again changing nothing; grants and owners unchanged" || bad "apply: $(run -f "$M")"
fi
r=$(again +15555550763 "not an id"); [[ "$r" == customer:* ]] && [ "$(cut -d: -f2 <<< "$r")" = "$(cut -d: -f3 <<< "$r")" ] \
  && ok "the repeated form is taken; a lead with a bad link counts as not merged" || bad "repeated form: [$r]"
[ "$good0" = "$T" ] && [ "$(again +15555550763 "$T" | cut -d: -f2)" = "$T" ] && ok "a good link still leads to the customer it was merged into, before and after" || bad "good link: before [$good0] after [$(again +15555550763 "$T")]"
r=$(review); [ -z "$r" ] && ok "merging a form lead with a bad link works" || bad "review: $r"
if ! zown_now; then

q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null; d=$(fp)
[ "$(run -f "$M" | cut -d: -f1)" = VERSION_MISMATCH ] && [ "$(run -f "$R" | cut -d: -f1)" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$d" ] \
  && ok "a changed function stops the file and its rollback, changing nothing" || bad "drift"
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure), 'AS \$function\$ ', 'AS \$function\$'); end \$x\$" > /dev/null
d=$(fp); [ "$(run -f "$REPO/sql/rollback/zella_consent_tie_opt_out_rollback.sql" | cut -d: -f1)" = ROLLBACK_DRIFT ] && [ "$(fp)" = "$d" ] \
  && ok "the tie file's rollback refuses while this file is applied, changing nothing" || bad "tie rollback order"
[ -z "$(run -f "$R")" ] && [ -z "$(run -f "$R")" ] && [ "$(q "select md5(pg_get_functiondef('public.zella_form_consent_confirm_trg()'::regprocedure)) || md5(pg_get_functiondef('public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)'::regprocedure))")" = f548c944a80e63333b5d63f5079f0b8dc3b1e1507b49b7a25c7a68caab77aee7 ] \
  && ok "the rollback, run twice, restores both functions exactly" || bad "rollback: $(run -f "$R")"
[ -z "$(run -f "$M")" ] && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
for f in zella_merge_keeps_opt_out; do e=$(run -f "$REPO/sql/$f.sql"); [ -z "$e" ] && [ -z "$(run -f "$M")" ] && ok "with sql/$f.sql after it, both stand" || bad "$f: $e"; done
fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
