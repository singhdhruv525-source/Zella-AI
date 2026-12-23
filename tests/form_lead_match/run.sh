#!/usr/bin/env bash
# sql/zella_form_lead_match.sql on ISOLATED copies of production's database (tests/lib/build_live.sh), never production
# (QA-1). Made up people and numbers (SEC-4); nothing is sent (NN-3). Checks:
#   - the behavior file (behavior.sql) fails on production as it is (the finding is real) and passes after the file;
#   - read committed only; applies twice; grants and owners of the two capture functions unchanged; the new functions
#     callable by nobody but the database owner;
#   - the key release uses an index for each keyed hash on 50,000 customers (no sequential scan);
#   - the header's prebuild (CONCURRENTLY) and drop statements; the file reuses a prebuilt index, refuses another
#     definition or an invalid one, and the rollback drops only this change's (marked) indexes; the 5-second lock
#     timeout stops the file and the rollback while customers is busy, changing nothing;
#   - two sessions submitting the same details at once make one lead (the second is a duplicate), on the website and
#     Meta forms, also when they share only the phone or only the email, new or on file (one lead, one review); the
#     same details in another business are not held up;
#   - a changed function stops the file and the rollback, changing nothing;
#   - the rollback restores production's structure exactly, twice; the finding is back; the file applies again;
#   - with #678 (sql/zella_message_caller_match.sql, which changes zella_resolve_duplicate) before or after it, both
#     apply and the behavior passes.
#   ZTEST_DB (default zflm_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/form_lead_match"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zflm_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_form_lead_match.sql"; R="$REPO/sql/rollback/zella_form_lead_match_rollback.sql"; MCM="$REPO/sql/zella_message_caller_match.sql"
CK="$REPO/sql/zella_contact_key.sql"; CKR="$REPO/sql/rollback/zella_contact_key_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }   # first error code (ERROR without one), empty if none
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
# the base is production just before #678 (--until; sql/MANIFEST lists #678, #725 and #727 as applied on 7 Dec 2026), the
# state this suite was written for: it applies #678 itself in either order and the key helper itself. The check on
# today's production (the full manifest) is at the end
fresh() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1; made+=("$1"); "$REPO/tests/lib/build_live.sh" "$1" --until zella_message_caller_match > /dev/null || { bad "build $1"; return 1; }
  [ "$(err "$1" "$REPO/sql/zella_merge_ledger.sql")" = "" ] || { bad "apply sql/zella_merge_ledger.sql on $1"; return 1; }; }
withkey() { [ "$(err "$1" "$CK")" = "" ] || { bad "apply sql/zella_contact_key.sql on $1"; return 1; }; }
WEB="'public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'::regprocedure"
META="'public.zella_meta_capture_lead(uuid,jsonb,text)'::regprocedure"
acl="select string_agg(p.proname || ':' || coalesce(p.proacl::text, '') || ':' || p.proowner::regrole::text, ',' order by p.proname) from pg_proc p where p.oid in ($WEB, $META)"

fresh "$DB" || exit 1
# it needs the key helper (owner, D-249; sql/zella_contact_key.sql, identical in #727): before it, it refuses, naming
# that file, and changes nothing; the helper's rollback refuses while this file calls it
p0=$(fp "$DB")
[ "$("${P[@]}" -d "$DB" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_contact_key.sql first (zella_contact_key is missing or not its version)" ] \
  && [ "$(fp "$DB")" = "$p0" ] && ok "before sql/zella_contact_key.sql it refuses, naming that file, changing nothing" || bad "key helper dependency guard"
[ "$(err "$DB" "$CK")" = "" ] || { bad "apply sql/zella_contact_key.sql"; exit 1; }
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
case "$(behavior "$DB")" in *FAILED*) ok "the behavior fails on production as it is (a typed phone writes onto the customer on file)";; *) bad "the behavior didn't fail without the file";; esac
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
d=$(fp "$DB")
[ "$(err "$DB" "$CKR")" = "HELPER_IN_USE" ] && [ "$(fp "$DB")" = "$d" ] && ok "the key helper's rollback refuses while this file calls it (HELPER_IN_USE), changing nothing" || bad "helper rollback while in use: $(err "$DB" "$CKR")"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && ok "grants and owners of the two capture functions unchanged" || bad "grants changed: $(q "$DB" "$acl")"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, f, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r,
        unnest(array['public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)', 'public.zella_form_consent_confirm_trg()', 'public.zella_form_detail_blocked(uuid,text,text,text,text)', 'public.zella_form_recent_submission(uuid,text,text,text)', 'public.zella_form_submission_lock(uuid,text,text)', 'public.zella_form_lead_release_keys(uuid,uuid,text[])', 'public.zella_form_not_called_note(text)']) f")" = f ] \
  && ok "the new functions are callable by nobody but the database owner" || bad "new function grants"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
# CodeAnt P1 on #726: with the file applied, neither capture function asks any customer matcher, and they call
# zella_create_callback and zella_record_consent with the customer they hold (the new lead or new customer), so neither
# can fall back to a match that may be an archived record
cap="select string_agg(pg_get_functiondef(oid), ' ') from pg_proc where oid in ('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'::regprocedure, 'public.zella_meta_capture_lead(uuid,jsonb,text)'::regprocedure)"
capf=$(mktemp); "${P[@]}" -d "$DB" -c "$cap" > "$capf"
! grep -Eqi 'zella_match_customer|zella_find_customer|zella_[a-z_]*match[a-z_]*\(' "$capf" \
  && ! grep -Eq 'from public\.customers [a-z]* *where[^;]*(phone|email)' "$capf" \
  && [ "$(grep -Ec 'zella_(create_callback|record_consent)\(' "$capf")" = "$(grep -Ec 'zella_(create_callback|record_consent)\([^;]*v_cust' "$capf")" ] \
  && ok "the capture functions ask no customer matcher and pass their own customer to every callback and consent (no archived fallback)" \
  || bad "a capture function asks a matcher: $(grep -Eoi 'zella_[a-z_]*match[a-z_]*' "$capf" | sort -u | tr '\n' ' ')"
rm -f "$capf"
# NN-11: the form a lead came from is named by its source, so only the two capture functions may make form leads (a
# new source must fail here, not be named wrongly); the website one writes only 'website' or 'website_chat'
callers=$(q "$DB" "select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.proname <> 'zella_form_lead_review' and pg_get_functiondef(p.oid) like '%zella_form_lead_review(%'")
[ "$callers" = "zella_capture_web_lead,zella_meta_capture_lead" ] \
  && [ "$(q "$DB" "select position('v_channel := case when p_channel in (''website'',''website_chat'') then p_channel else ''website'' end' in pg_get_functiondef('public.zella_capture_web_lead(text,text,text,text,text,text,jsonb,boolean,text,text,text,text)'::regprocedure)) > 0")" = t ] \
  && ok "only the website and Meta capture functions make form leads, the website one only as 'website' or 'website_chat'" || bad "form lead makers: $callers"

# the key release on a business with 50,000 customers (backend review on #726; SCL-1, DB-15): each typed detail's keyed
# hash is found through its own index (the key, phone key and email key indexes), never a sequential scan of
# customers. The real function runs under auto_explain (its plan is printed as a notice); only leads past their
# 10-minute window that hold one of the keys give them up
X=0f200000-0000-0000-0000-0000000000f9
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$X', 'Scale', 'UTC', true, 'active');
  insert into public.customers (business_id, first_name, status, created_at, metadata)
  select '$X', 'Lead ' || g, 'active', now() - interval '1 hour',
         case when g % 50 = 0 then jsonb_build_object('form_lead', jsonb_build_object('key', md5('k' || g), 'phone_key', md5('p' || g), 'email_key', md5('e' || g))) else '{}'::jsonb end
    from generate_series(1, 50000) g;
  update public.customers set created_at = now() where business_id = '$X' and metadata -> 'form_lead' ->> 'key' = md5('k150');
  analyze public.customers" > /dev/null
plan=$("${P[@]}" -d "$DB" 2>&1 <<SQL
load 'auto_explain';
set auto_explain.log_min_duration = 0;
set auto_explain.log_nested_statements = on;
set auto_explain.log_level = notice;
select public.zella_form_lead_release_keys('$X', null, array[md5('k100'), md5('p200'), md5('e300'), md5('k150')]);
SQL
)
released=$(q "$DB" "select string_agg(first_name, ',' order by first_name) from public.customers where business_id = '$X' and first_name in ('Lead 100', 'Lead 150', 'Lead 200', 'Lead 300', 'Lead 400') and not ((metadata -> 'form_lead') ? 'key')")
if grep -q "customers_form_lead_key_idx" <<< "$plan" && grep -q "customers_form_lead_phone_key_idx" <<< "$plan" && grep -q "customers_form_lead_email_key_idx" <<< "$plan" \
   && ! grep -q "Seq Scan on customers" <<< "$plan" && [ "$released" = "Lead 100,Lead 200,Lead 300" ]; then
  ok "the key release on 50,000 customers uses the key, phone key and email key indexes (no sequential scan), releasing only the old leads holding a key"
else bad "key release at scale: released=$released seq=$(grep -c 'Seq Scan on customers' <<< "$plan") indexes=$(grep -o 'customers_form_lead_[a-z_]*idx' <<< "$plan" | sort -u | tr '\n' ' ')"; fi
q "$DB" "delete from public.customers where business_id = '$X'; delete from public.businesses where id = '$X'" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "the scale check's rows weren't cleaned up"
# another business's keys (TEN-7): business A asks to release B's key values and B's lead id; B's lead keeps all three.
# B releasing its own keys does release them (the check can see a release)
TA=0f200000-0000-0000-0000-0000000000fa; TB=0f200000-0000-0000-0000-0000000000fb; LB=0f200000-0000-0000-0000-0000000000fc
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$TA', 'Tenant A', 'UTC', true, 'active'), ('$TB', 'Tenant B', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, status, created_at, metadata) values ('$LB', '$TB', 'B lead', 'active', now() - interval '1 hour',
    jsonb_build_object('form_lead', jsonb_build_object('key', 'tb-key', 'phone_key', 'tb-phone', 'email_key', 'tb-email')))" > /dev/null
q "$DB" "select public.zella_form_lead_release_keys('$TA', null, array['tb-key', 'tb-phone', 'tb-email']); select public.zella_form_lead_release_keys('$TA', '$LB', null)" > /dev/null
kb=$(q "$DB" "select (metadata -> 'form_lead') ?& array['key', 'phone_key', 'email_key'] from public.customers where id = '$LB'")
q "$DB" "select public.zella_form_lead_release_keys('$TB', '$LB', null)" > /dev/null
kb2=$(q "$DB" "select (metadata -> 'form_lead') ?| array['key', 'phone_key', 'email_key'] from public.customers where id = '$LB'")
[ "$kb" = t ] && [ "$kb2" = f ] && ok "business A releasing B's key values or B's lead id leaves B's lead untouched (TEN-7); B's own release does release them" \
  || bad "cross-business release: after A=$kb after B=$kb2"
q "$DB" "delete from public.customers where business_id in ('$TA', '$TB'); delete from public.businesses where id in ('$TA', '$TB')" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "the tenant check's rows weren't cleaned up"

# two sessions submitting the same matched details at once: one lead, the second a duplicate
Z=0f200000-0000-0000-0000-0000000000
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${Z}a1', 'Race', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone) values ('${Z}c1', '${Z}a1', 'Kai', '+15555550751');
  insert into public.website_forms (business_id, public_key) values ('${Z}a1', 'formleadracekey');
  select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key')" > /dev/null   # the leads' key secret (D-249), made up
sub="select public.zella_capture_web_lead('formleadracekey', 'contact_form', 'Someone', '+15555550751', null, 'Hi', '{}'::jsonb, false, null, 'ip-race-' || pg_backend_pid(), null, 'website')"
( "${P[@]}" -d "$DB" -c "begin" -c "$sub" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
sleep 0.5
"${P[@]}" -d "$DB" -c "$sub" > /dev/null 2>&1
wait
[ "$(q "$DB" "select count(*) || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}a1' and status = 'duplicate')
        from public.customers where business_id = '${Z}a1' and id <> '${Z}c1'")" = "1:1" ] \
  && ok "two sessions submitting the same details at once make one lead; the second is recorded as a duplicate" || bad "race: $(q "$DB" "select count(*) from public.customers where business_id = '${Z}a1'")"
q "$DB" "delete from public.crm_tasks where business_id = '${Z}a1'; delete from public.duplicate_reviews where business_id = '${Z}a1';
  delete from public.staff_notifications where business_id = '${Z}a1'; delete from public.lead_submissions where business_id = '${Z}a1';
  delete from public.followup_tasks where business_id = '${Z}a1'; delete from public.customers where business_id = '${Z}a1';
  delete from public.website_forms where business_id = '${Z}a1'; delete from public.businesses where id = '${Z}a1';
  delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "the race's rows weren't cleaned up"

# two Meta attempts with the same new details at once (CodeAnt P2 on #726): the recent-submission check and the lead
# are serialized per business and typed details, so one lead and one recorded duplicate. The same details in another
# business are not held up by it
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${Z}b1', 'Meta Race', 'UTC', true, 'active'), ('${Z}b2', 'Meta Other', 'UTC', true, 'active'),
    ('${Z}b3', 'Meta Phone', 'UTC', true, 'active'), ('${Z}b4', 'Meta Mail', 'UTC', true, 'active'),
    ('${Z}b5', 'Meta Phone On File', 'UTC', true, 'active'), ('${Z}b6', 'Meta Mail On File', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone, email) values ('${Z}d5', '${Z}b5', 'Phone On File', '+15555550897', null),
    ('${Z}d6', '${Z}b6', 'Mail On File', null, 'onfile@race.example');
  select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key');
  insert into public.meta_connections (business_id, page_id, call_consent_confirmed) values ('${Z}b1', 'pg-flm-race1', false), ('${Z}b2', 'pg-flm-race2', false),
    ('${Z}b3', 'pg-flm-race3', false), ('${Z}b4', 'pg-flm-race4', false), ('${Z}b5', 'pg-flm-race5', false), ('${Z}b6', 'pg-flm-race6', false)" > /dev/null
msub() {  # $1 business suffix, $2 page, $3 event key
  echo "with e as (insert into public.meta_events (event_key, kind, page_id, business_id, payload) values ('lead:$3', 'lead', '$2', '${Z}$1', jsonb_build_object('leadgen_id', '$3', 'form_id', '993')) returning id)
        select public.zella_meta_capture_lead((select id from e), '[{\"name\": \"full_name\", \"values\": [\"Rae Race\"]}, {\"name\": \"phone_number\", \"values\": [\"+15555550885\"]}, {\"name\": \"email\", \"values\": [\"rae@race.example\"]}]'::jsonb, 'Spring') ->> 'result'"
}
mo=$(mktemp)
( "${P[@]}" -d "$DB" -c "begin" -c "$(msub b1 pg-flm-race1 race-m1)" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
sleep 0.5
"${P[@]}" -d "$DB" -c "$(msub b1 pg-flm-race1 race-m2)" > "$mo" 2>&1
wait
[ "$(q "$DB" "select count(*) || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}b1' and status = 'duplicate')
        || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}b1' and status = 'accepted') from public.customers where business_id = '${Z}b1'")" = "1:1:1" ] \
  && ok "two Meta attempts with the same details at once make one lead; the second is recorded as a duplicate" \
  || bad "Meta race: $(q "$DB" "select count(*) from public.customers where business_id = '${Z}b1'") leads, second: $(tail -1 "$mo")"
( "${P[@]}" -d "$DB" -c "begin" -c "$(msub b1 pg-flm-race1 race-m3)" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
sleep 0.5
t0=$(date +%s%N); "${P[@]}" -d "$DB" -c "$(msub b2 pg-flm-race2 race-m4)" > "$mo" 2>&1; t1=$(date +%s%N)
wait
[ $(( (t1 - t0) / 1000000 )) -lt 1500 ] && [ "$(q "$DB" "select count(*) from public.customers where business_id = '${Z}b2'")" = 1 ] \
  && ok "the same details in another business are not held up: its lead is made at once ($(( (t1 - t0) / 1000000 )) ms)" \
  || bad "another business waited $(( (t1 - t0) / 1000000 )) ms: $(tail -1 "$mo")"
# the recent-submission check matches on either detail, so the lock is per detail (phone first, then email): the same
# phone with a different or no email, or the same email with another phone, at once, is one lead and one duplicate
msub2() {  # $1 business suffix, $2 page, $3 event key, $4 phone, $5 email (may be empty)
  local f="[{\"name\": \"full_name\", \"values\": [\"Rae Race\"]}, {\"name\": \"phone_number\", \"values\": [\"$4\"]}"
  [ -n "$5" ] && f="$f, {\"name\": \"email\", \"values\": [\"$5\"]}"
  echo "with e as (insert into public.meta_events (event_key, kind, page_id, business_id, payload) values ('lead:$3', 'lead', '$2', '${Z}$1', jsonb_build_object('leadgen_id', '$3', 'form_id', '993')) returning id)
        select public.zella_meta_capture_lead((select id from e), '$f]'::jsonb, 'Spring') ->> 'result'"
}
pair() {  # $1 business suffix, $2 page, $3 first phone, $4 first email, $5 second phone, $6 second email, $7 case
  ( "${P[@]}" -d "$DB" -c "begin" -c "$(msub2 "$1" "$2" "race-$1-a" "$3" "$4")" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
  sleep 0.5
  "${P[@]}" -d "$DB" -c "$(msub2 "$1" "$2" "race-$1-b" "$5" "$6")" > "$mo" 2>&1
  wait
  [ "$(q "$DB" "select count(*) || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}$1' and status = 'duplicate')
          || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}$1' and status = 'accepted') from public.customers where business_id = '${Z}$1'")" = "1:1:1" ] \
    && ok "$7 at once make one lead; the second is recorded as a duplicate" \
    || bad "$7: $(q "$DB" "select count(*) from public.customers where business_id = '${Z}$1'") leads, second: $(tail -1 "$mo")"
}
pair b3 pg-flm-race3 +15555550891 ray@race.example +15555550891 "" "two Meta attempts with the same phone (one with an email, one without)"
pair b4 pg-flm-race4 +15555550892 roy@race.example +15555550893 roy@race.example "two Meta attempts with the same email and different phones"
# details on file: the leads are review leads (no phone or email of their own), found again by the keyed hash of either
# detail; at once, one lead, one review and one duplicate
pairf() {  # as pair, $8 the customer on file
  ( "${P[@]}" -d "$DB" -c "begin" -c "$(msub2 "$1" "$2" "race-$1-a" "$3" "$4")" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
  sleep 0.5
  "${P[@]}" -d "$DB" -c "$(msub2 "$1" "$2" "race-$1-b" "$5" "$6")" > "$mo" 2>&1
  wait
  [ "$(q "$DB" "select count(*) || ':' || (select count(*) from public.duplicate_reviews where business_id = '${Z}$1')
          || ':' || (select count(*) from public.lead_submissions where business_id = '${Z}$1' and status = 'duplicate') from public.customers where business_id = '${Z}$1' and id <> '$8'")" = "1:1:1" ] \
    && ok "$7 at once make one lead and one review; the second is recorded as a duplicate" \
    || bad "$7: $(q "$DB" "select count(*) from public.customers where business_id = '${Z}$1' and id <> '$8'") leads, second: $(tail -1 "$mo")"
}
pairf b5 pg-flm-race5 +15555550897 a@race.example +15555550897 b@race.example "two Meta attempts with a phone on file and different emails" "${Z}d5"
pairf b6 pg-flm-race6 +15555550898 onfile@race.example +15555550899 onfile@race.example "two Meta attempts with an email on file and different phones" "${Z}d6"
rm -f "$mo"
q "$DB" "delete from public.duplicate_reviews where business_id in ('${Z}b5', '${Z}b6'); delete from public.audit_logs where business_id in ('${Z}b5', '${Z}b6');
  delete from public.crm_tasks where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6'); delete from public.staff_notifications where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6');
  delete from public.callbacks where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6'); delete from public.contact_consents where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6');
  delete from public.lead_submissions where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6'); delete from public.followup_tasks where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6');
  delete from public.customers where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6'); delete from public.meta_events where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6');
  delete from public.meta_connections where business_id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6');
  delete from vault.secrets where name = 'zella_contact_hash_key'; delete from public.businesses where id in ('${Z}b1', '${Z}b2', '${Z}b3', '${Z}b4', '${Z}b5', '${Z}b6')" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "the Meta race's rows weren't cleaned up: $(q "$DB" "select 1")"

# drift: a changed capture function stops the file and the rollback, changing nothing
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($WEB)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($WEB), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed zella_capture_web_lead stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"

# the rollback checks every object it restores or drops: a drifted, missing or mixed state refuses (ROLLBACK_DRIFT) and
# changes nothing; each case is undone after
rb_drift() {   # $1 change, $2 undo, $3 case
  q "$DB" "$1" > /dev/null; local d; d=$(fp "$DB")
  [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses $3 (ROLLBACK_DRIFT), changing nothing" || bad "rollback with $3: $(err "$DB" "$R")"
  q "$DB" "$2" > /dev/null; [ "$(fp "$DB")" = "$after" ] || bad "could not undo $3"
}
rb_drift "drop trigger zella_form_consent_confirm on public.duplicate_reviews" \
         "create trigger zella_form_consent_confirm after update of status on public.duplicate_reviews for each row execute function public.zella_form_consent_confirm_trg()" "a missing trigger"
rb_drift "alter table public.duplicate_reviews disable trigger zella_form_consent_confirm" "alter table public.duplicate_reviews enable trigger zella_form_consent_confirm" "a disabled trigger"
rb_drift "grant execute on function public.zella_form_lead_review(uuid, text, text, text, text, text, text, text, jsonb, jsonb, boolean) to authenticated" \
         "revoke execute on function public.zella_form_lead_review(uuid, text, text, text, text, text, text, text, jsonb, jsonb, boolean) from authenticated" "a review helper granted to members"
rb_drift "create table public.zz_flm_archive as select * from public.zella_function_archive where migration = 'zella_form_lead_match';
          delete from public.zella_function_archive where migration = 'zella_form_lead_match' and signature like 'public.zella_meta%'" \
         "insert into public.zella_function_archive select * from public.zz_flm_archive where signature like 'public.zella_meta%'; drop table public.zz_flm_archive" "a missing archived original"

# the three indexes on production's customers (backend review on #726; NN-4, SCL-1, DB-15, REL-1). The prebuild and
# drop statements are read from the headers (the file's prebuild and drop, the rollback's drop), exactly as the owner
# runs them: one at a time, outside a transaction, in one session
hdr() { sed -nE "s/^--   ((select set_config\('zella\.prebuild|create (unique )?index concurrently|do \\\$m\\\$|drop index concurrently).*)$/\1/p" "$1" | grep -E "$2"; }
runeach() { local line f; f=$(mktemp); while IFS= read -r line; do printf '%s\n' "$line" >> "$f"; done; "${P[@]}" -d "$1" -f "$f" > /dev/null 2>&1; local rc=$?; rm -f "$f"; return $rc; }
IDX="('customers_form_lead_key_idx', 'customers_form_lead_phone_key_idx', 'customers_form_lead_email_key_idx')"
ours="select count(*) from pg_index i where i.indexrelid::regclass::text in $IDX and i.indisvalid and i.indisready and obj_description(i.indexrelid, 'pg_class') = 'zella_form_lead_match'"
oids="select string_agg(indexrelid::text, ',' order by indexrelid::regclass::text) from pg_index where indexrelid::regclass::text in $IDX"
# the rollback runs first (it takes no lock on customers and leaves this change's indexes: the live review function's
# ON CONFLICT needs the key index until the rollback removes that function; backend review on #726, AUT-4), then the
# owner's concurrent drop step (REL-1, AI-12). The rollback names the marked indexes for that step; run twice it is
# exact, and after the drop step the structure is production's exactly
o1=$("${P[@]}" -d "$DB" -f "$R" 2>&1); o2=$("${P[@]}" -d "$DB" -f "$R" 2>&1)
! grep -q ERROR <<< "$o1$o2" && grep -q "NEXT_STEP: .*customers_form_lead_email_key_idx, customers_form_lead_key_idx, customers_form_lead_phone_key_idx" <<< "$o1" \
  && grep -q "NEXT_STEP" <<< "$o2" && [ "$(q "$DB" "$ours")" = 3 ] && [ -z "$(q "$DB" "select to_regprocedure('public.zella_form_lead_review(uuid,text,text,text,text,text,text,text,jsonb,jsonb,boolean)')")" ] \
  && ok "the rollback, run twice, restores the functions, leaves this change's three indexes and names them for the concurrent drop step" || bad "rollback first: $(grep -m1 ERROR <<< "$o1$o2")"
hdr "$R" '^drop' | runeach "$DB" && [ "$(q "$DB" "select count(*) from pg_class where relname in $IDX")" = 0 ] || bad "the rollback header's concurrent drop step"
[ "$(fp "$DB")" = "$before" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] \
  && ok "after the concurrent drop step the structure is production's exactly (grants and owners too), and the rollback again changes nothing" || bad "rollback not exact"
[ "$(err "$DB" "$CKR")" = "" ] && [ "$(fp "$DB")" = "$p0" ] && [ "$(err "$DB" "$CK")" = "" ] && [ "$(fp "$DB")" = "$before" ] \
  && ok "after it, the key helper's rollback drops the helper (production's structure exactly), and it applies again" || bad "helper rollback after this file's"
case "$(behavior "$DB")" in *FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB")";; esac
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

# with #678 (it changes zella_resolve_duplicate, through which staff resolve the review) before or after this file
for order in before after; do
  V="${DB}_m$order"; fresh "$V" && withkey "$V" || continue
  if [ $order = before ]; then e1=$(err "$V" "$MCM"); e2=$(err "$V" "$M"); else e1=$(err "$V" "$M"); e2=$(err "$V" "$MCM"); fi
  [ -z "$e1$e2" ] && [ "$(behavior "$V")" = "ALL PASSED" ] && ok "with #678 applied $order this file, both apply and the behavior passes" || bad "#678 $order: [$e1] [$e2] $(behavior "$V")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

# the deploy chain with #725 (main's zella_callback_customer.sql, after scheduling_edit and #678): its key puts the
# customer in a callback's identity, so a merged lead's callback on a shared number is the customer's own and the
# collision guard never needs to act (the behavior asserts that outcome when #725's index is there), before or after
for order in before after; do
  V="${DB}_c725$order"; fresh "$V" && withkey "$V" || continue
  e0=$(err "$V" "$REPO/sql/zella_callback_scheduling_edit.sql")$(err "$V" "$MCM")
  if [ $order = before ]; then e1=$(err "$V" "$REPO/sql/zella_callback_customer.sql"); e2=$(err "$V" "$M"); else e1=$(err "$V" "$M"); e2=$(err "$V" "$REPO/sql/zella_callback_customer.sql"); fi
  [ -z "$e0$e1$e2" ] && [ -n "$(q "$V" "select to_regclass('public.callbacks_one_live_customer_idx')")" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
    && ok "with #725 (and the files it comes after) applied $order this file, both apply and the behavior passes" || bad "#725 $order: [$e0] [$e1] [$e2] $(behavior "$V")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

[ "$(hdr "$M" '^(select|create|do)' | wc -l)" = 9 ] && [ "$(hdr "$M" '^drop' | wc -l)" = 3 ] && [ "$(hdr "$R" '^drop' | wc -l)" = 3 ] \
  || bad "the headers lack the prebuild or drop statements"
missing=$( { hdr "$M" '.'; hdr "$R" '.'; } | while IFS= read -r l; do grep -qF -- "$l" <(cat "$REPO/docs/admin/DEPLOY_ORDER.md" "$REPO"/docs/admin/deploy-steps/*.md) || echo x; done | wc -l)
[ "$missing" = 0 ] && ok "every prebuild and drop statement in the headers is in docs/admin/DEPLOY_ORDER.md word for word" || bad "$missing header statements differ from DEPLOY_ORDER"
# a matched form lead (its phone already on file, so it goes through the review path and its ON CONFLICT) submitted on
# a copy: ok when it is accepted with no error. Each call uses a new customer on file and number
capn=0
capture() {  # $1 database
  capn=$((capn + 1)); local ph="+1555555$((7100 + capn))" o
  q "$1" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${Z}e1', 'Steps', 'UTC', true, 'active') on conflict do nothing;
    insert into public.website_forms (business_id, public_key) select '${Z}e1', 'formleadstepskey' where not exists (select 1 from public.website_forms where public_key = 'formleadstepskey');
    insert into public.customers (business_id, first_name, phone) values ('${Z}e1', 'On file $capn', '$ph')" > /dev/null
  o=$("${P[@]}" -d "$1" -c "select public.zella_capture_web_lead('formleadstepskey', 'contact_form', 'Someone', '$ph', null, 'Hi', '{}'::jsonb, false, null, 'ip-steps-$capn', null, 'website') ->> 'ok'" 2>&1)
  [ "$o" = true ]
}
# the deploy and rollback steps in order (backend review on #726; AUT-4): prebuild, apply, rollback, concurrent drop. A
# matched form lead submitted after each step is accepted; at the end the structure is the one before the prebuild
V="${DB}_ord"; fresh "$V" && withkey "$V" && {
  v0=$(fp "$V"); steps=""
  capture "$V" && steps="${steps}start "
  hdr "$M" '^(select|create|do)' | runeach "$V" && capture "$V" && steps="${steps}prebuild "
  [ "$(err "$V" "$M")" = "" ] && capture "$V" && steps="${steps}apply "
  [ "$(err "$V" "$R")" = "" ] && capture "$V" && steps="${steps}rollback "
  hdr "$R" '^drop' | runeach "$V" && capture "$V" && steps="${steps}drop"
  [ "$steps" = "start prebuild apply rollback drop" ] && [ "$(fp "$V")" = "$v0" ] \
    && ok "prebuild, apply, rollback, concurrent drop: a matched form lead submitted after every step is accepted, and the end is the structure before the prebuild" \
    || bad "steps in order: passed [$steps]"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }
# prebuilt CONCURRENTLY, then the file: it reuses them (same indexes); the rollback leaves them, then the concurrent drop
# step restores the structure before the prebuild exactly
V="${DB}_pre"; fresh "$V" && withkey "$V" && {
  v0=$(fp "$V")
  hdr "$M" '^(select|create|do)' | runeach "$V" && [ "$(q "$V" "$ours")" = 3 ] && ok "the header's prebuild statements build the three indexes concurrently, valid and marked" || bad "prebuild: $(q "$V" "$ours")"
  d=$(fp "$V")
  out=$("${P[@]}" -d "$V" -f "$R" 2>&1)
  ! grep -q ERROR <<< "$out" && grep -q NEXT_STEP <<< "$out" && [ "$(fp "$V")" = "$d" ] \
    && ok "with only the prebuilt indexes, the rollback changes nothing and names them for the concurrent drop step" || bad "rollback after prebuild only: $(grep -m1 ERROR <<< "$out")"
  o=$(q "$V" "$oids")
  [ "$(err "$V" "$M")" = "" ] && [ "$(q "$V" "$oids")" = "$o" ] && [ "$(fp "$V")" = "$after" ] && ok "after the prebuild the file applies and reuses the three indexes as they are" || bad "apply after prebuild: $(err "$V" "$M")"
  [ "$(err "$V" "$R")" = "" ] && hdr "$R" '^drop' | runeach "$V" && [ "$(fp "$V")" = "$v0" ] && [ "$(q "$V" "select count(*) from pg_class where relname in $IDX")" = 0 ] \
    && ok "the full path: the rollback, then the concurrent drop step, back to the structure before the prebuild exactly" || bad "rollback then drop step: $(err "$V" "$R")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }
# the prebuild marks only an index it created: one already there (unmarked) stays unmarked; and the mark needs the
# check run first in the same session, or it refuses (PREBUILD_UNCHECKED) and marks nothing
V="${DB}_mk"; fresh "$V" && withkey "$V" && {
  q "$V" "create unique index customers_form_lead_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'key')) where ((metadata -> 'form_lead') ? 'key')" > /dev/null
  hdr "$M" '^(select|create|do)' | runeach "$V"
  [ -z "$(q "$V" "select obj_description('public.customers_form_lead_key_idx'::regclass, 'pg_class')")" ] && [ "$(q "$V" "$ours")" = 2 ] \
    && ok "the prebuild marks only the indexes it created: one already there stays unmarked" || bad "prebuild marks an index it did not create: $(q "$V" "$ours")"
  q "$V" "drop index public.customers_form_lead_phone_key_idx; create index customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key')" > /dev/null
  out=$("${P[@]}" -d "$V" -c "$(hdr "$M" '^do' | grep phone_key)" 2>&1)
  grep -q "PREBUILD_UNCHECKED" <<< "$out" && [ -z "$(q "$V" "select obj_description('public.customers_form_lead_phone_key_idx'::regclass, 'pg_class')")" ] \
    && ok "the mark without the check in the same session refuses (PREBUILD_UNCHECKED) and marks nothing" || bad "unchecked mark: $out"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }
# prebuilt but the file is not going to be applied: the header's drop statements remove them, concurrently
V="${DB}_drop"; fresh "$V" && withkey "$V" && {
  v0=$(fp "$V")
  hdr "$M" '^(select|create|do)' | runeach "$V" && hdr "$M" '^drop' | runeach "$V" && [ "$(fp "$V")" = "$v0" ] && [ "$(q "$V" "select count(*) from pg_class where relname in $IDX")" = 0 ] \
    && ok "the header's drop statements remove the prebuilt indexes concurrently when the file is not applied" || bad "drop after prebuild"
  # an index under this file's name with another definition stops the file; an invalid one too (a failed concurrent
  # build); nothing changes
  q "$V" "create index customers_form_lead_phone_key_idx on public.customers (business_id)" > /dev/null; d=$(fp "$V")
  [ "$(err "$V" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$d" ] && ok "an index under this file's name with another definition stops the file (VERSION_MISMATCH), changing nothing" || bad "other index definition: $(err "$V" "$M")"
  q "$V" "drop index public.customers_form_lead_phone_key_idx; create index customers_form_lead_phone_key_idx on public.customers (business_id, ((metadata -> 'form_lead') ->> 'phone_key')) where ((metadata -> 'form_lead') ? 'phone_key');
          update pg_index set indisvalid = false where indexrelid = 'public.customers_form_lead_phone_key_idx'::regclass" > /dev/null; d=$(fp "$V")
  [ "$(err "$V" "$M")" = "INDEX_INVALID" ] && [ "$(fp "$V")" = "$d" ] && ok "an invalid index under this file's name (a failed concurrent build) stops the file (INDEX_INVALID), changing nothing" || bad "invalid index: $(err "$V" "$M")"
  # the same definition with no mark is not this change's: the file reuses it, the rollback doesn't wait for it, and
  # it stays (the drop step removes only the two indexes the file built and marked)
  q "$V" "update pg_index set indisvalid = true where indexrelid = 'public.customers_form_lead_phone_key_idx'::regclass" > /dev/null
  [ "$(err "$V" "$M")" = "" ] && [ -z "$(q "$V" "select obj_description('public.customers_form_lead_phone_key_idx'::regclass, 'pg_class')")" ] \
    && [ "$(err "$V" "$R")" = "" ] && hdr "$R" '^drop' | grep -v phone_key | runeach "$V" && [ "$(q "$V" "select count(*) from pg_class where relname in $IDX")" = 1 ] && [ -n "$(q "$V" "select to_regclass('public.customers_form_lead_phone_key_idx')")" ] \
    && ok "an unmarked index with this file's definition is reused, and the rollback leaves it in place (it drops only this change's)" || bad "unmarked index: $(err "$V" "$M") $(err "$V" "$R")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }
# lock timeouts: while a session holds a lock on customers, the file stops after about 2 seconds; the rollback takes no
# lock on customers (it completes while a session writes there) and waits at most 1 second for duplicate_reviews'
# (its trigger); each stops changing nothing
V="${DB}_lt"; fresh "$V" && withkey "$V" && {
  d=$(fp "$V")
  ( "${P[@]}" -d "$V" -c "begin" -c "lock table public.customers in row exclusive mode" -c "select pg_sleep(9)" -c "commit" > /dev/null 2>&1 ) &
  sleep 0.5; t0=$(date +%s%N); out=$("${P[@]}" -d "$V" -f "$M" 2>&1); t1=$(date +%s%N); wait
  grep -q "lock timeout" <<< "$out" && [ $(( (t1 - t0) / 1000000 )) -le 3500 ] && [ "$(fp "$V")" = "$d" ] \
    && ok "while a session holds customers, the file stops on its 2-second lock timeout ($(( (t1 - t0) / 1000000 )) ms), changing nothing" || bad "file lock timeout: $(( (t1 - t0) / 1000000 )) ms $(grep -m1 ERROR <<< "$out")"
  [ "$(err "$V" "$M")" = "" ] || bad "apply after the lock timeout"
  d=$(fp "$V")
  ( "${P[@]}" -d "$V" -c "begin" -c "select count(*) from public.duplicate_reviews" -c "select pg_sleep(6)" -c "commit" > /dev/null 2>&1 ) &
  sleep 0.5; t0=$(date +%s%N); out=$("${P[@]}" -d "$V" -f "$R" 2>&1); t1=$(date +%s%N); wait
  ms=$(( (t1 - t0) / 1000000 ))
  grep -q "lock timeout" <<< "$out" && [ $ms -ge 900 ] && [ $ms -le 3000 ] && [ "$(fp "$V")" = "$d" ] \
    && ok "while a session reads duplicate_reviews, the rollback stops on its 1-second lock timeout ($ms ms), changing nothing" || bad "rollback lock timeout: $ms ms $(grep -m1 ERROR <<< "$out")"
  ( "${P[@]}" -d "$V" -c "begin" -c "lock table public.customers in row exclusive mode" -c "select pg_sleep(6)" -c "commit" > /dev/null 2>&1 ) &
  sleep 0.5; t0=$(date +%s%N); e=$(err "$V" "$R"); t1=$(date +%s%N); wait
  ms=$(( (t1 - t0) / 1000000 ))
  hdr "$R" '^drop' | runeach "$V"
  [ -z "$e" ] && [ $ms -lt 900 ] && [ "$(fp "$V")" = "$before" ] \
    && ok "while a session writes to customers, the rollback completes at once ($ms ms; it takes no lock on customers), exact" || bad "rollback beside a customers write: [$e] $ms ms"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }

# it needs sql/zella_merge_ledger.sql (shared with #728): without it, with the key helper there, it refuses, naming
# that file, and changes nothing
V="${DB}_nl"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$V" || exit 1; made+=("$V")
# the state just before the ledger (applied 8 Dec 2026, sql/MANIFEST), which is what this check is about
if "$REPO/tests/lib/build_live.sh" "$V" --until zella_merge_ledger > /dev/null && [ "$(err "$V" "$CK")" = "" ]; then
  d=$(fp "$V")
  [ "$("${P[@]}" -d "$V" -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +//p' | head -1)" = "VERSION_MISMATCH: apply sql/zella_merge_ledger.sql first" ] && [ "$(fp "$V")" = "$d" ] \
    && ok "before sql/zella_merge_ledger.sql it refuses, naming that file, changing nothing" || bad "ledger dependency guard: $("${P[@]}" -d "$V" -f "$M" 2>&1 | grep -m1 ERROR)"
else bad "build of the copy without the ledger file"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null

# with #728 applied too, as production will end up (its consent write guard, merge ledger writes and tie rule), in both
# orders, the behavior passes: this file's readings and #728's agree. Only when #728's files are in this tree; otherwise
# a NOTE says it was not run
T7="$REPO/sql/zella_consent_tie_opt_out.sql"; G7="$REPO/sql/zella_merge_keeps_opt_out.sql"
[ -f "$REPO/tests/lib/messaging_safety_base.sh" ] && . "$REPO/tests/lib/messaging_safety_base.sh"
if [ -f "$T7" ] && [ -f "$G7" ]; then
  for order in "this file first" "#728 first"; do
    V="${DB}_w$( [ "$order" = "this file first" ] && echo 1 || echo 2)"; fresh "$V" || continue
    # #728's tie files go on the messaging safety base (live switches #730 and contact window #731 first; ruling on #728)
    zella_messaging_safety_base "$V" || { bad "the messaging safety base on $V"; continue; }
    if [ "$order" = "this file first" ]; then fs=("$CK" "$M" "$T7" "$G7"); else fs=("$T7" "$G7" "$CK" "$M"); fi
    r=""; for f in "${fs[@]}"; do e=$(err "$V" "$f"); [ -n "$e" ] && r="$r $(basename "$f"):$e"; done
    [ -z "$r" ] && [ "$(behavior "$V")" = "ALL PASSED" ] && ok "with #728's files applied ($order), everything applies and the behavior passes" \
      || bad "with #728 ($order): [$r] $(behavior "$V")"
    "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
  done
else echo "NOTE not run: the behavior with #728's files applied (sql/zella_consent_tie_opt_out.sql and sql/zella_merge_keeps_opt_out.sql are not in this tree)"; fi

# sql/zella_merge_ledger.sql's unique key on customers (the backend specialist on #728; REL-1, SCL-4): an index the owner
# prebuilt CONCURRENTLY is taken over with no second build; an index under that name that isn't exactly the key stops
# the file (VERSION_MISMATCH); a lock it can't get within 2 seconds stops it (lock_timeout); each changes nothing.
# Without a prebuilt index it builds the key itself (every other copy here)
KL="$REPO/sql/zella_merge_ledger.sql"; KLR="$REPO/sql/rollback/zella_merge_ledger_rollback.sql"
KV="${DB}_lk"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$KV" || exit 1
"${P[@]}" -d postgres -c "drop database if exists \"$KV\" with (force)" > /dev/null 2>&1
if "${REPO}/tests/lib/build_live.sh" "$KV" --until zella_message_caller_match > /dev/null; then
  "${P[@]}" -d "$KV" -c "create unique index concurrently customers_business_id_id_key on public.customers (business_id, id)" > /dev/null
  io=$(q "$KV" "select to_regclass('public.customers_business_id_id_key')::oid")
  [ "$(err "$KV" "$KL")" = "" ] && [ "$(q "$KV" "select conindid from pg_constraint where conrelid = 'public.customers'::regclass and conname = 'customers_business_id_id_key'")" = "$io" ] \
    && ok "a unique index the owner prebuilt CONCURRENTLY is taken over as the key, with no second build" || bad "prebuilt key index: $(err "$KV" "$KL")"
  [ "$(err "$KV" "$KLR")" = "" ] && [ -z "$(q "$KV" "select to_regclass('public.customers_business_id_id_key')")" ] && [ -z "$(q "$KV" "select to_regclass('public.zella_customer_merges')")" ] \
    && ok "the ledger file's rollback drops the key it took over and the ledger it made" || bad "ledger rollback after a prebuilt key: $(err "$KV" "$KLR")"
  "${P[@]}" -d "$KV" -c "create index customers_business_id_id_key on public.customers (business_id, id)" > /dev/null; kd=$(fp "$KV")
  [ "$(err "$KV" "$KL")" = "VERSION_MISMATCH" ] && [ "$(fp "$KV")" = "$kd" ] \
    && ok "an index under the key's name that isn't a valid unique (business_id, id) index stops the ledger file (VERSION_MISMATCH), changing nothing" || bad "wrong key index: $(err "$KV" "$KL")"
  "${P[@]}" -d "$KV" -c "drop index public.customers_business_id_id_key" > /dev/null; kd=$(fp "$KV")
  ( "${P[@]}" -d "$KV" -c "begin" -c "select count(*) from public.customers" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 ) &
  sleep 1; ks=$(date +%s%N); ke=$("${P[@]}" -d "$KV" -f "$KL" 2>&1 | grep -m1 -o 'lock timeout'); kt=$(( ($(date +%s%N) - ks) / 1000000 )); wait
  [ "$ke" = "lock timeout" ] && [ "$kt" -le 3500 ] && [ "$(fp "$KV")" = "$kd" ] \
    && ok "while a session holds customers, the ledger file stops after its 2 second lock timeout ($kt ms), changing nothing" || bad "key lock timeout: [$ke] ${kt} ms"
else bad "build of the key copy"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$KV\" with (force)" > /dev/null

# today's production (the full sql/MANIFEST: #678, #725, the key helper and #727's stop line applied 7 Dec 2026, and the
# 8 Dec cards, the ledger file among them, card 13): the ledger file applies again (a re-run) and this file applies on
# it as it comes, the key helper already there, and the behavior passes (CodeAnt nitpick on #745)
V="${DB}_now"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$V" || exit 1; made+=("$V")
if "$REPO/tests/lib/build_live.sh" "$V" > /dev/null; then
  r=""; for f in "$REPO/sql/zella_merge_ledger.sql" "$M"; do e=$(err "$V" "$f"); [ -n "$e" ] && r="$r $(basename "$f"):$e"; done
  [ -z "$r" ] && [ "$(behavior "$V")" = "ALL PASSED" ] && ok "on today's production (the full manifest), the ledger file and this file apply and the behavior passes" \
    || bad "on today's production: [$r] $(behavior "$V")"
else bad "build of today's production"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
