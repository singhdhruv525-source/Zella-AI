#!/usr/bin/env bash
# sql/zella_unsubscribe_link_expiry.sql (owner decision D-362, audit R6-1) on an ISOLATED copy of production's structure
# (tests/lib/build_live.sh), never production (QA-1). Made up people only (SEC-4); no email is sent.
#   Checks: every email's link works for a full year; one link for 30 days, then a new one; no link is readable anywhere in the
#   table or the limits' rows; an old 32 character link works a year from the change; an expired link records nothing, names nobody and
#   says why; the opt-out always wins; merge, erasure and export; the daily deletion; without the vault key no marketing email goes; an
#   email tried again across the change of link is the same email; grants; drift, isolation; apply twice; exact rollback.
#   BEFORE=1            the same checks without the file: they must fail
#   FIRST="a.sql ..."   files applied before it (for example #728's, or sql/zella_text_unknown.sql and sql/zella_email_same_key.sql). Those of
#                       this tree that the deploy order puts first are applied by themselves
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; N=zella_unsubscribe_link_expiry
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zunsub_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zunsub_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
PG=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1); P=("${PG[@]}" -d "$DB")
trap '"${PG[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1
      [ "$ZPG_TEMPLATE" != "zunsub_tpl_$$" ] || "${PG[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" $(grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" && echo "--until $N") > /dev/null || { echo "FAIL build"; exit 1; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+).*$/\1/'; }
F="$REPO/sql/$N.sql"; RB="$REPO/sql/rollback/${N}_rollback.sql"
has_fn() { [ "$(q "select to_regprocedure('$1') is not null")" = t ]; }
if [ "${BEFORE:-0}" != 1 ]; then
  ORDER=$(cd "$REPO" && node scripts/deploy_order.mjs | grep -v ' skip:' | awk '{print $1}') || { echo "FAIL deploy order"; exit 1; }
  for f in $(sed "/^$N\$/,\$d" <<< "$ORDER" | grep -E '^zella_(consent_tie_|merge_keeps_opt_out|text_unknown|email_same_key)'); do FIRST="${FIRST:-} $REPO/sql/$f.sql"; done
fi
for f in ${FIRST:-}; do o=$("${P[@]}" -f "$f" 2>&1) || { echo "FAIL first: ${f##*/}: $(grep -m1 ERROR <<< "$o")"; exit 1; }; echo "first: ${f##*/}"; done
fp() { q "select md5(concat((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(p.proacl::text, ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'),
  (select string_agg(table_name || column_name || data_type || is_nullable || coalesce(column_default, ''), '|' order by table_name, column_name) from information_schema.columns where table_schema = 'public'),
  (select string_agg(indexdef, '|' order by indexdef) from pg_indexes where schemaname = 'public'), (select string_agg(conrelid::regclass::text || conname || pg_get_constraintdef(oid), '|' order by conrelid::regclass::text, conname) from pg_constraint where connamespace = 'public'::regnamespace),
  (select string_agg(tablename || policyname || cmd || coalesce(qual, ''), '|' order by tablename, policyname) from pg_policies where schemaname = 'public'), (select string_agg(tgrelid::regclass::text || tgname, '|' order by tgrelid::regclass::text, tgname) from pg_trigger where not tgisinternal),
  (select string_agg(relname || relrowsecurity || coalesce(relacl::text, '') || coalesce(obj_description(oid, 'pg_class'), ''), '|' order by relname) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'), (select string_agg(jobname || schedule || command, '|' order by jobname) from cron.job)))"; }

B=71a00000-0000-4000-8000-0000000000a1; X=71a00000-0000-4000-8000-0000000000b1
c() { echo "71a00000-0000-4000-8000-0000000001$(printf %02d "$1")"; }
OWN=71a00000-0000-4000-8000-0000000000e1
o=$(q "select vault.create_secret('test-contact-hash-key', 'zella_contact_hash_key') where not exists (select 1 from vault.secrets where name = 'zella_contact_hash_key');
  insert into auth.users (id, email, email_confirmed_at) values ('$OWN', 'owner@links.test', now());
  insert into public.businesses (id, name) values ('$B', 'Maple Test Salon'), ('$X', 'Other Test Salon');
  insert into public.business_members (business_id, user_id, role, status) values ('$B', '$OWN', 'owner', 'active');
  insert into public.customers (id, business_id, first_name, email) select ('71a00000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, '$B', 'Test ' || n, 'p' || n || '@links.test' from generate_series(1, 12) n;
  insert into public.customers (id, business_id, first_name, email) values ('$(c 20)', '$X', 'Other', 'p1@links.test');
  insert into public.contact_consents (business_id, customer_id, email_lower, channel, purpose, status, source, evidence, recorded_at) select business_id, id, email, 'email', 'marketing', 'opted_in', 'web_form', '{}', now() - interval '400 days' from public.customers where id::text like '71a0%';
  insert into public.message_templates (business_id, key, channel, purpose, subject, body, status) values ('$B', 'win_back', 'email', 'marketing', 'We miss you', 'Hi {{first_name}}, come back to {{business}}.', 'active');
  alter table public.platform_settings disable trigger user;
  insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.example.test\"') on conflict (key) do update set value = excluded.value;
  alter table public.platform_settings enable trigger user" | grep -vE '^[0-9a-f-]{36}$')
[ -z "$o" ] || { echo "FAIL test data: $o"; exit 1; }
OLD=0123456789abcdef0123456789abcdef; q "insert into public.email_unsubscribe_tokens (token, business_id, customer_id) values ('$OLD', '$B', '$(c 9)')" > /dev/null
q "select public.zella_unsubscribe_lookup('$OLD')" > /dev/null
if [ "${BEFORE:-0}" != 1 ]; then
  # the exact rollback is proven on an empty table, as production's is
  q "create table public.zz_old as select * from public.email_unsubscribe_tokens; delete from public.email_unsubscribe_tokens; alter table public.zz_old set schema extensions" > /dev/null
  before=$(fp)
  is "it refuses another isolation level" "$( { echo 'begin isolation level repeatable read;'; sed 's/^begin;$//' "$F"; } | "${P[@]}" 2>&1 | code)" ISOLATION_REQUIRED
  d=$(q "select pg_get_functiondef('public.zella_unsubscribe_token(uuid,uuid)'::regprocedure)")
  q "create or replace function public.zella_unsubscribe_token(p_business_id uuid, p_customer_id uuid) returns text language sql as \$\$ select 'x' \$\$" > /dev/null
  was=$(fp); is "it refuses a function changed since, and changes nothing" "$("${P[@]}" -f "$F" 2>&1 | code) $([ "$(fp)" = "$was" ] && echo same)" "VERSION_MISMATCH same"
  q "$d" > /dev/null; is "put back" "$(fp)" "$before"
  o=$("${P[@]}" -f "$F" 2>&1) && ok "it applies" || { bad "apply: $o"; exit 1; }
  after=$(fp); "${P[@]}" -f "$F" > /dev/null 2>&1; is "a second run changes nothing" "$(fp)" "$after"
  rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
  rb > /dev/null; is "the rollback puts everything back exactly" "$(fp)" "$before"; rb > /dev/null; is "and again changes nothing" "$(fp)" "$before"
  # with an old link there: hashed in place
  q "insert into public.email_unsubscribe_tokens (token, business_id, customer_id, created_at) select token, business_id, customer_id, created_at from extensions.zz_old; drop table extensions.zz_old" > /dev/null
  o=$("${P[@]}" -f "$F" 2>&1) && ok "it applies with a link already out" || { bad "apply with a link: $o"; exit 1; }
  is "with the same structure" "$(fp)" "$after"
fi

tok() { q "select public.zella_unsubscribe_token('${2:-$B}', '$(c "$1")')"; }
look() { q "set role anon; select public.zella_unsubscribe_lookup('$1')"; }
save() { q "set role anon; select public.zella_unsubscribe_email('$1')"; }
latest() { q "select coalesce((select status from public.contact_consents where customer_id = '$(c "$1")' and channel = 'email' and purpose = 'marketing' order by recorded_at desc limit 1), 'none')"; }
age() { q "update public.email_unsubscribe_tokens set created_at = created_at - interval '$2', expires_at = expires_at - interval '$2' where customer_id = '$(c "$1")'" > /dev/null; }
YES='{"ok": true, "business": "Maple Test Salon"}'; EXP='{"ok": false, "reason": "expired"}'
prep() { q "select public.zella_prepare_email('$B', '$(c "$1")', 'win_back', '{}', 'marketing') $2"; }

# ---- the link ----
L1=$(tok 1); [[ "$L1" =~ ^[0-9a-f]{64}$ ]] && ok "a link is 256 bits" || bad "link: $L1"
is "it opens with the business's name" "$(look "$L1")" "$YES"
is "the next email carries the same link" "$(tok 1)" "$L1"
is "another customer has another" "$([ "$(tok 2)" != "$L1" ] && echo other)" other
is "the same person at another business too" "$([ "$(tok 20 "$X")" != "$L1" ] && echo other)" other
is "no link is in the database: not in its table, not in the limits" "$(q "select count(*) from (select to_jsonb(t)::text x from public.email_unsubscribe_tokens t union all select key from public.rate_limits) s where x like '%$L1%' or x like '%$OLD%'")" 0
is "nobody signed in or not can read the table or make a link" "$(q "select bool_or(has_table_privilege(r, 'public.email_unsubscribe_tokens', 'select')) or bool_or(has_function_privilege(r, 'public.zella_unsubscribe_token(uuid,uuid)', 'execute')) from unnest(array['anon', 'authenticated']) r")" f
is "the page's two functions stay open to a visitor" "$(q "select bool_and(has_function_privilege('anon', f, 'execute')) from unnest(array['public.zella_unsubscribe_lookup(text)', 'public.zella_unsubscribe_email(text)']) f")" t
is "a marketing email carries it, in the text, the page and the header's address" "$(prep 1 "->> 'unsubscribe_url'") $(prep 1 "->> 'body_text'" | grep -c "/u/$L1\$") $(prep 1 "->> 'body_html'" | grep -c "/u/$L1\"")" "https://app.example.test/u/$L1 1 1"

# ---- a year from EVERY email ----
age 1 "29 days 23 hours"; is "for 30 days emails carry the same link" "$(tok 1)" "$L1"
age 1 "1 hour"; L2=$(tok 1); is "then a new one" "$([ "$L2" != "$L1" ] && [[ "$L2" =~ ^[0-9a-f]{64}$ ]] && echo new)" new
is "the next email carries the new one" "$(tok 1)" "$L2"
is "both work" "$(look "$L1") $(look "$L2")" "$YES $YES"
# the last email with L1 went out at 30 days; a send that waited, up to 7 days more
age 1 "1 year"; is "a full year after the last email with it, the first link still works" "$(look "$L1") $(save "$L1") $(latest 1)" "$YES $YES opted_out"
L3=$(tok 3); age 3 "1 year 37 days"; is "and with 7 days of waiting before the send" "$(look "$L3")" "$YES"
age 3 "2 days"; is "then it is too old, and says so without naming the business" "$(look "$L3")" "$EXP"
is "pressing Unsubscribe on it records nothing and doesn't say it did" "$(save "$L3") $(latest 3)" "$EXP opted_in"
is "a leap day never makes it shorter" "$(q "select bool_and((d::timestamptz + interval '1 year 38 days') >= (d::timestamptz + interval '37 days') + interval '1 year') from generate_series('2027-01-01'::date, '2032-12-31'::date, '1 day') d")" t
L3b=$(tok 3); is "the next email's link works" "$(look "$L3b") $(save "$L3b") $(latest 3)" "$YES $YES opted_out"
age 3 "3 years"; is "an opt-out never ends, however old its link" "$(latest 3) $(q "select public.zella_can_contact('$B', '$(c 3)', 'email', 'marketing')")" "opted_out f"

# ---- the old form ----
is "an old 32 character link still opens and works" "$(look "$OLD") $(save "$OLD") $(latest 9)" "$YES $YES opted_out"
is "for a year from the change" "$(q "select expires_at between now() + interval '1 year' - interval '10 minutes' and now() + interval '1 year' from public.email_unsubscribe_tokens where token_hash = encode(sha256('$OLD'), 'hex')")" t
[[ "$(tok 9)" =~ ^[0-9a-f]{64}$ ]] && [ "$(tok 9)" = "$(tok 9)" ] && ok "the next email gets one of the new form, then the same" || bad "after an old link: $(tok 9)"
is "a wrong, short or long code says only that it isn't valid" "$(look "${L1:0:63}") $(look "$(printf 'c%.0s' {1..64})") $(save "$(printf 'c%.0s' {1..32})") $(look 'x or 1=1')" '{"ok": false} {"ok": false} {"ok": false} '"$(look "$(printf 'z%.0s' {1..64})")"
is "and leaves no trace in the limits" "$(q "select count(*) from public.rate_limits where key like 'unsub:%' and key !~ '^unsub:(view|save):[0-9a-f]{64}\$'")" 0

# ---- the opt-out always wins (NN-8) ----
L4=$(tok 4); H4=$(q "select encode(sha256('$L4'), 'hex')")
q "insert into public.rate_limits (key, window_start, hits) select 'unsub:save:$H4', to_timestamp(floor(extract(epoch from now()) / 600) * 600), 1000 union all select 'unsub:view:$H4', to_timestamp(floor(extract(epoch from now()) / 600) * 600), 1000" > /dev/null
is "over the limits the page asks to wait and the opt-out is still taken" "$(look "$L4") $(save "$L4") $(latest 4)" '{"ok": false, "reason": "busy"} '"$YES opted_out"
is "and nothing more is written for one already out" "$(q "update public.contact_consents set recorded_at = now() - interval '5 minutes' where customer_id = '$(c 4)' and status = 'opted_out'")$(save "$L4") $(q "select count(*) from public.contact_consents where customer_id = '$(c 4)' and status = 'opted_out'")" "$YES 1"

# ---- merge, erasure, export, deletion of a customer ----
L5=$(tok 5); m() { q "select set_config('request.jwt.claims', '{\"sub\":\"$OWN\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false); select public.zella_merge_customers('$B', '$(c "$1")', '$(c "$2")')" | tail -1; }
r=$(m 6 5); [[ "$r" == *'"kept"'* ]] || bad "merge: $r"
is "a merged customer's older link still opens" "$(look "$L5")" "$YES"
is "and stops the emails to the customer who was kept" "$(save "$L5") $(q "select public.zella_can_contact('$B', '$(c 6)', 'email', 'marketing')")" "$YES f"
L7=$(tok 7); r=$(m 8 7); r=$(m 10 8); [[ "$r" == *'"kept"'* ]] || bad "second merge: $r"
is "also after a second merge" "$(save "$L7") $(q "select public.zella_can_contact('$B', '$(c 10)', 'email', 'marketing')")" "$YES f"
q "update public.customers set metadata = jsonb_build_object('merged_into', '$(c 20)') where id = '$(c 11)'" > /dev/null; L11=$(tok 11)
is "a link never counts for another business's customer" "$(save "$L11") $(latest 11) $(latest 20)" "$YES opted_out opted_in"
L12=$(tok 12); q "begin; select public.zella_erase_customer_records('$B', '$(c 12)'); update public.customers set first_name = null, last_name = null, email = null, phone = null, status = 'archived' where id = '$(c 12)'; commit" > /dev/null
is "an erased customer's link still takes the opt-out" "$(save "$L12") $(latest 12)" "$YES opted_out"
is "and its row holds nothing about the person" "$(q "select string_agg(attname, ',' order by attname::text collate \"C\") from pg_attribute where attrelid = 'public.email_unsubscribe_tokens'::regclass and attnum > 0 and not attisdropped")" business_id,created_at,customer_id,expires_at,id,token_hash
is "exports leave the table out" "$(q "select count(*) from public.zella_export_tables() x where x::text like '%email_unsubscribe_tokens%'")" 0
q "delete from public.businesses where id = '$X'" > /dev/null; is "a deleted business takes its links along" "$(q "select count(*) from public.email_unsubscribe_tokens where business_id = '$X'")" 0

# ---- the daily deletion ----
L2x=$(tok 2); n0=$(q "select count(*) from public.email_unsubscribe_tokens"); age 2 "1 year 127 days"
is "a link too old for 89 days is kept, so its page can say why" "$(q "select public.zella_unsubscribe_link_sweep() >= 0") $(look "$L2x")" "t $EXP"
age 2 "2 days"; k0=$(q "select count(*) from public.contact_consents"); is "after 90 it is deleted, opt-outs are not" "$(q "select public.zella_unsubscribe_link_sweep()") $(look "$L2x") $([ "$(q "select count(*) from public.contact_consents")" = "$k0" ] && echo kept)" '1 {"ok": false} kept'
is "once a day" "$(q "select schedule || ' ' || command from cron.job where jobname = 'zella_unsubscribe_link_sweep'")" "37 4 * * * select public.zella_unsubscribe_link_sweep()"
is "by the database only" "$(q "select bool_or(has_function_privilege(r, f, 'execute')) from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_unsubscribe_link_sweep()', 'public.zella_unsubscribe_person(uuid,uuid)']) f")" f

# ---- an email tried again is the same email ----
q "insert into public.contact_consents (business_id, customer_id, email_lower, channel, purpose, status, source, evidence) select business_id, id, email, 'email', 'marketing', 'opted_in', 'web_form', '{}' from public.customers where id = '$(c 2)'" > /dev/null
if has_fn 'public.zella_email_send_begin(uuid,jsonb)'; then
  u1=$(prep 2 "->> 'unsubscribe_url'"); T=71a00000-0000-4000-8000-0000000000f1
  req() { q "select jsonb_build_object('from', 'Maple <hello@zella.example>', 'to', jsonb_build_array('p2@links.test'), 'subject', p ->> 'subject', 'text', p ->> 'body_text', 'html', p ->> 'body_html', 'headers', jsonb_build_object('List-Unsubscribe', '<' || (p ->> 'unsubscribe_url') || '>')) from public.zella_prepare_email('$B', '$(c 2)', 'win_back', '{}', 'marketing') p"; }
  q "insert into public.email_messages (id, business_id, customer_id, direction, status, from_email, to_email, subject, metadata) values ('$T', '$B', '$(c 2)', 'outbound', 'queued', 'hello@zella.example', 'p2@links.test', 's', '{}')" > /dev/null
  age 2 "29 days 23 hours 59 minutes"
  first=$(q "select public.zella_email_send_begin('$T', \$z\$$(req)\$z\$::jsonb) - 'again'"); age 2 "1 hour"; r2=$(req)
  is "meanwhile a new email would carry a new link" "$(grep -c "${u1##*/}" <<< "$r2")" 0
  again=$(q "select public.zella_email_send_begin('$T', \$z\$$r2\$z\$::jsonb) - 'again'")
  is "the email tried again is word for word the first, its link and header included" "$([ "$first" = "$again" ] && [ "$(grep -o "${u1##*/}" <<< "$again" | wc -l)" -ge 3 ] && echo same)" same
  is "and that link works" "$(look "${u1##*/}")" "$YES"
else echo "NOT RUN the email tried again (sql/zella_email_same_key.sql isn't here; give it with FIRST)"; fi

# ---- the vault key ----
L2=$(tok 2); q "update vault.secrets set secret = 'another-test-key' where name = 'zella_contact_hash_key'" > /dev/null
is "with another key, links already sent work and the next email gets a new one" "$(look "$L2") $([ "$(tok 2)" != "$L2" ] && echo new) $(look "$(tok 2)")" "$YES new $YES"
q "delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null
is "with none, no marketing email goes without its link" "$(prep 2 "->> 'reason'") $(q "select public.zella_unsubscribe_token('$B', '$(c 2)') is null")" "marketing_email_not_ready t"
is "and links already sent still work" "$(look "$L2")" "$YES"

if [ "${BEFORE:-0}" != 1 ]; then
  was=$(fp); is "the rollback refuses while links are out, and changes nothing" "$(rb | code) $([ "$(fp)" = "$was" ] && echo same)" "UNSUBSCRIBE_LINKS_EXIST same"
  q "delete from public.email_unsubscribe_tokens; create or replace function public.zella_unsubscribe_lookup(p_token text) returns jsonb language sql security definer set search_path = public as \$\$ select '{}'::jsonb \$\$" > /dev/null
  was=$(fp); is "it refuses a function changed since" "$(rb | code) $([ "$(fp)" = "$was" ] && echo same)" "ROLLBACK_DRIFT same"
fi
echo; echo "$passes passed, $fails failed"; [ $fails = 0 ]
