#!/usr/bin/env bash
# Who may be called, texted or emailed (sql/zella_contact_choices.sql, NN-8) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never
# production (QA-1). Made up people and businesses only (SEC-4). BEFORE=1 runs the same checks without the file: they must fail. Checks: every
# switch and every consent record, by customer, number and address; the same answer as zella_can_contact for each of them; a caller who isn't on
# file; who may ask; nothing of another business; the size a page asks for; read committed only, twice, exact rollback, drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zcontact_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_contact_choices; pcy_cycle
Z=6ca00000-0000-4000-8000-0000000000; U=6ca00000-0000-4000-8000-0000000001; C=6ca00000-0000-4000-8000-0000000002; A=${Z}a1; B=${Z}b1
# A: 01 owner, 04 staff, 05 viewer, 10 a member who left. B: 09 owner. 08 nobody.
o=$(q "set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@contact.test', now() from generate_series(1, 10) n;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$A','Maple Test Salon','America/New_York',true,'active'), ('$B','Birch Test Salon','America/New_York',true,'active');
insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$A','${U}10','staff','suspended'), ('$B','${U}09','owner','active');
insert into public.customers (id, business_id, first_name, phone, email, do_not_contact, do_not_call, do_not_sms, do_not_email) values
  ('${C}01','$A','Free','+12125550101','free@example.com',false,false,false,false), ('${C}02','$A','Nothing','+12125550102','no@example.com',true,false,false,false),
  ('${C}03','$A','No calls','+12125550103',null,false,true,false,false), ('${C}04','$A','No texts','+12125550104',null,false,false,true,false), ('${C}05','$A','No email',null,'x@example.com',false,false,false,true),
  ('${C}06','$A','Own record','+12125550106','own@example.com',false,false,false,false), ('${C}07','$A','By number','(212) 555-0107',null,false,false,false,false), ('${C}08','$A','By address',null,'Addr@Example.com',false,false,false,false),
  ('${C}11','$A','Came back','+12125550111',null,false,false,false,false), ('${C}12','$A','Same moment','+12125550112',null,false,false,false,false), ('${C}13','$A','Marketing only','+12125550113',null,false,false,false,false),
  ('${C}14','$A','In the future','+12125550114',null,false,false,false,false), ('${C}09','$B','Theirs','+12125550106',null,false,false,false,false);
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  ('$A','${C}06',null,null,'call','transactional','opted_out','staff', now() - interval '3 days'), ('$A',null,'2125550107',null,'call','transactional','opted_out','staff', now() - interval '3 days'),
  ('$A',null,'2125550107',null,'sms','transactional','opted_out','inbound_sms_keyword', now() - interval '3 days'), ('$A',null,null,'addr@example.com','email','transactional','opted_out','email_link', now() - interval '3 days'),
  ('$A','${C}11',null,null,'sms','transactional','opted_out','inbound_sms_keyword', now() - interval '3 days'), ('$A','${C}11',null,null,'sms','transactional','opted_in','inbound_sms_keyword', now() - interval '1 day'),
  ('$A','${C}12',null,null,'call','transactional','opted_in','staff', '2026-12-01T10:00:00Z'), ('$A','${C}12',null,null,'call','transactional','opted_out','staff', '2026-12-01T10:00:00Z'),
  ('$A','${C}13',null,null,'sms','marketing','opted_out','staff', now() - interval '1 day'), ('$A','${C}14',null,null,'sms','transactional','opted_out','staff', now() - interval '2 days'),
  ('$A','${C}14',null,null,'sms','transactional','opted_in','import', now() + interval '30 days'), ('$A',null,'2125550199',null,'call','transactional','opted_out','staff', now() - interval '1 day'),
  ('$B',null,'2125550101',null,'call','transactional','opted_out','staff', now())"); grep -m1 ERROR <<< "$o" && bad "fixtures"
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2;" | said; }
who() { ask 01 "coalesce(x #>> '{call}', 'free') || ' ' || coalesce(x #>> '{sms}', 'free') || ' ' || coalesce(x #>> '{email}', 'free') from (select public.zella_contact_choices('$A', array['${C}$1']::uuid[]) #> '{people,${C}$1}' x) y"; }
num() { ask 01 "coalesce(x #>> '{call}', 'free') || ' ' || coalesce(x #>> '{sms}', 'free') from (select public.zella_contact_choices('$A', '{}', array['$1']) #> array['numbers', '$1'] x) y"; }
is "nothing recorded: free" "$(who 01)" "free free free"
is "do not contact closes all three" "$(who 02)" "opted_out opted_out opted_out"
is "each switch closes its own" "$(who 03) / $(who 04) / $(who 05)" "opted_out free free / free opted_out free / free free opted_out"
is "a record of the customer's own, with no switch on" "$(who 06)" "opted_out free free"
is "a record only on their number, however it is written" "$(who 07)" "opted_out opted_out free"
is "a record only on their address, in any case" "$(who 08)" "free free opted_out"
is "the newest record wins, the opt out at the same moment" "$(who 11) / $(who 12)" "free opted_in free / opted_out free free"
is "marketing is another question; an opt in dated in the future doesn't count" "$(who 13) / $(who 14)" "free free free / free opted_out free"
is "the same answer as sending has, for everyone and every channel" "$(q "begin; create temp table t as select id from public.customers where business_id = '$A'; grant select on t to authenticated; create temp table a as select c.id, ch, public.zella_can_contact('$A', c.id, ch, 'transactional') may from t c, unnest(array['call','sms','email']) ch; grant select on a to authenticated; $(as ${U}01) select count(*) || ' ' || count(*) filter (where a.may is distinct from (coalesce(r #>> array['people', a.id::text, a.ch], '') <> 'opted_out')) from a, (select public.zella_contact_choices('$A', array(select id from t)) r) x; rollback" | tail -1)" "36 0"
is "a caller not on file: free, or by the number's own record" "$(num '+13125550000') / $(num '(212) 555-0199')" "free free / opted_out free"
is "a number a customer with a switch on has" "$(num '+12125550103') / $(num '212.555.0104')" "opted_out free / free opted_out"
# a number that belongs to someone on file is theirs: their own records count, by whichever of them it is (review of #1006)
is "a number of a customer with only a record of their own; and with only one on their address" "$(num '+12125550106') / $(q "begin; set local session_replication_role = replica; update public.customers set phone = '+12125550108' where id = '${C}08'; insert into public.contact_consents (business_id, email_lower, channel, purpose, status, source) values ('$A','addr@example.com','call','transactional','opted_out','staff'); $(as ${U}01) select public.zella_contact_choices('$A', '{}', array['+12125550108']) #>> '{numbers,+12125550108,call}'; rollback" | tail -1)" "opted_out free / opted_out"
is "two customers share it: one opt out is enough, one opt in isn't" "$(q "begin; set local session_replication_role = replica; update public.customers set phone = '+12125550111' where id in ('${C}01','${C}14'); $(as ${U}01) select coalesce(public.zella_contact_choices('$A', '{}', array['+12125550111']) #>> '{numbers,+12125550111,sms}', 'free'); rollback" | tail -1)" "opted_out"
# a duplicate record: the opt out is on the other one, by a switch or a record of its own (review of #1006). d: what to change before 01 is asked about by id
dup() { q "begin; set local session_replication_role = replica; $1; $(as ${U}01) select coalesce(x #>> '{call}', 'free') || ' ' || coalesce(x #>> '{sms}', 'free') || ' ' || coalesce(x #>> '{email}', 'free') from (select public.zella_contact_choices('$A', array['${C}01']::uuid[]) #> '{people,${C}01}' x) y; rollback" | tail -1; }
is "a customer whose number is also on someone's who turned off calls, or texts, or everything" "$(for n in 03 04 02; do dup "update public.customers set phone = '(212) 555-0101' where id = '${C}$n'"; done | tr '\n' '/')" "opted_out free free/free opted_out free/opted_out opted_out free/"
is "or on someone's with only a record of their own" "$(dup "update public.customers set phone = '2125550101' where id = '${C}06'")" "opted_out free free"
is "or whose address is, in any case" "$(dup "update public.customers set email = 'FREE@example.com' where id = '${C}05'") / $(dup "update public.customers set email = 'FREE@example.com' where id = '${C}02'")" "free free opted_out / free free opted_out"
is "not by someone of another business with the same number and address, nor by someone who opted out of nothing" "$(dup "update public.customers set phone = '+12125550101', email = 'free@example.com', do_not_contact = true where id = '${C}09'; update public.customers set phone = '+12125550101' where id = '${C}13'")" "free free free"
is "only who was asked about is in the answer, not who shares their number" "$(q "begin; set local session_replication_role = replica; update public.customers set phone = '+12125550101' where id = '${C}03'; $(as ${U}01) select string_agg(k, ' ') from jsonb_object_keys(public.zella_contact_choices('$A', array['${C}01']::uuid[]) -> 'people') k; rollback" | tail -1)" "${C}01"
is "the same answer as sending has, for the number of everyone who has one" "$(q "begin; create temp table a as select c.phone, ch, bool_and(public.zella_can_contact('$A', c.id, ch, 'transactional')) may from public.customers c, unnest(array['call','sms']) ch where c.business_id = '$A' and c.phone is not null group by 1, 2; grant select on a to authenticated; $(as ${U}01) select count(*) || ' ' || count(*) filter (where a.may is distinct from (coalesce(r #>> array['numbers', a.phone, a.ch], '') <> 'opted_out')) from a, (select public.zella_contact_choices('$A', '{}', array(select distinct phone from a)) r) x; rollback" | tail -1)" "20 0"
is "words without digits get no answer" "$(ask 01 "public.zella_contact_choices('$A', '{}', array['anonymous', '']) -> 'numbers'")" "{}"
is "someone of another business gets no answer, and their records change nothing here" "$(ask 01 "public.zella_contact_choices('$A', array['${C}09']::uuid[]) -> 'people'") $(who 01)" "{} free free free"
is "nothing asked, nothing answered" "$(ask 01 "public.zella_contact_choices('$A', null, null)")" '{"people": {}, "numbers": {}}'
is "staff and viewers may ask" "$(for u in 04 05; do ask $u "public.zella_contact_choices('$A', array['${C}03']::uuid[]) #>> '{people,${C}03,call}'"; done | tr '\n' ' ')" "opted_out opted_out "
is "nobody else: a member who left, another business, a stranger" "$(for u in 10 09 08; do ask $u "public.zella_contact_choices('$A', array['${C}03']::uuid[])"; done | tr '\n' ' ')" "NOT_A_MEMBER NOT_A_MEMBER NOT_A_MEMBER "
is "nor without signing in" "$(q "set role anon; select public.zella_contact_choices('$A')" | said)" "permission denied"
is "more than a page asks for is refused" "$(ask 01 "public.zella_contact_choices('$A', array(select gen_random_uuid() from generate_series(1, 201)))") $(ask 01 "public.zella_contact_choices('$A', '{}', array(select 'x' || n from generate_series(1, 51) n))")" "TOO_MANY TOO_MANY"
is "no name or address in the answer" "$(ask 01 "public.zella_contact_choices('$A', array['${C}01','${C}08']::uuid[])::text ~* 'free@|addr@|212|\"Free\"'")" f
if [ "${SCALE:-1}" = 1 ]; then
  q "set session_replication_role = replica; insert into public.customers (id, business_id, first_name, phone) select gen_random_uuid(), '$A', 'Many', '+1646' || lpad(n::text, 7, '0') from generate_series(1, 100000) n;
    insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source) select '$A', id, public.zella_digits(phone), 'sms', 'transactional', 'opted_in', 'staff' from public.customers where business_id = '$A' and first_name = 'Many'; analyze public.customers; analyze public.contact_consents" > /dev/null
  ms() { q "begin; $(as ${U}01) do \$\$ declare t timestamptz := clock_timestamp(); begin perform $1; raise warning 'ms %', round(extract(epoch from clock_timestamp() - t) * 1000); end \$\$; rollback" | grep -oE 'ms [0-9]+' | grep -oE '[0-9]+'; }
  a=$(ms "public.zella_contact_choices('$A', array(select id from public.customers where first_name = 'Many' limit 200))"); b=$(ms "public.zella_contact_choices('$A', '{}', array(select '+1646' || lpad(n::text, 7, '0') from generate_series(1, 50) n))")
  [ "${a:-9999}" -lt 1000 ] && [ "${b:-9999}" -lt 1500 ] && ok "quick with 100,000 customers: 200 people in $a ms, 50 numbers in $b ms" || bad "slow: 200 people $a ms, 50 numbers $b ms"
fi
pcy_drift "create or replace function public.zella_contact_choices(p_business_id uuid, p_customer_ids uuid[] default '{}', p_numbers text[] default '{}') returns jsonb language sql as \$\$ select '{}'::jsonb \$\$"
pcy_end
