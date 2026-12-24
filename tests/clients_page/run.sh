#!/usr/bin/env bash
# The CRM's Clients page (sql/zella_clients.sql and sql/zella_client_files.sql, 24 Dec 2026) on an ISOLATED copy of production's schema
# (tests/lib/build_live.sh), never production (QA-1). Made up people and businesses only (SEC-4). BEFORE=1 runs the same checks with files that
# change nothing. Checks: who is a client and who a lead; each group; the list (search, filters, sorts, pages); one person's figures and money;
# their story, page by page; notes and files for every role and two businesses; two people at the same moment; the leads' path; merge, erasure,
# both exports, a deleted business, the payment stop; nothing for anyone else; the size the page must stay quick at (SCALE=0 leaves it out); read
# committed only, twice, rollback exact, twice, apply again; drift refused both ways.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zclientspage_$$; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
T=$(mktemp -d); P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_clients > "$T/build" 2>&1 || { echo "FAIL build: $(tail -1 "$T/build")"; exit 1; }
listed() { sed -e 's/#.*//' "$REPO/sql/MANIFEST" | awk '{print $1}' | grep -xF -- "$1" > /dev/null; }
# what it goes after, while those files wait too
for d in zella_support_identity_hidden zella_task_title_number zella_crm_messages zella_message_suggestions zella_calls_view_fast zella_task_board; do
  listed "$d" || "${P[@]}" -f "$REPO/sql/$d.sql" > "$T/dep" 2>&1 || { echo "FAIL $d: $(tail -1 "$T/dep")"; exit 1; }; done
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '${2:0:400}', expected '${3:0:300}'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+|permission denied|function [a-z_.]+|relation "[a-z_.]+"|column "[a-z_]+").*/\2/p' | head -1; }
F1="$REPO/sql/zella_clients.sql"; R1="$REPO/sql/rollback/zella_clients_rollback.sql"; F2="$REPO/sql/zella_client_files.sql"; R2="$REPO/sql/rollback/zella_client_files_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then printf 'begin;\ncommit;\n' > "$T/noop.sql"; F1=$T/noop.sql; F2=$F1; fi
A=5d900000-0000-4000-8000-0000000000a1; B=5d900000-0000-4000-8000-0000000000b1; U=5d900000-0000-4000-8000-0000000001; C=5d900000-0000-4000-8000-0000000002
V=5d900000-0000-4000-8000-0000000003; L=5d900000-0000-4000-8000-0000000004; K=5d900000-0000-4000-8000-0000000005; S=5d900000-0000-4000-8000-0000000006; M=5d900000-0000-4000-8000-0000000007; X=5d900000-0000-4000-8000-0000000008
# A: 01 owner, 02 Admin, 03 manager, 04 and 06 staff, 05 viewer, 07 a manager who is also Zella Voice staff, 10 a member who left; B: 09 owner; 08 nobody.
# mo(k): the 15th, k months ago; ago(d): d days ago, noon, in the business's own time
q "create function mo(k integer) returns timestamptz language sql stable as \$\$ select (date_trunc('month', now() at time zone 'America/New_York') - make_interval(months => k) + interval '14 days 12 hours') at time zone 'America/New_York' \$\$;
 create function ago(d integer) returns timestamptz language sql stable as \$\$ select ((now() at time zone 'America/New_York')::date - d + time '12:00') at time zone 'America/New_York' \$\$;
 create function today() returns date language sql stable as \$\$ select (now() at time zone 'America/New_York')::date \$\$;
 set session_replication_role = replica;
 insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'person' || n || '@clients.test', now() from generate_series(1, 10) n;
 insert into public.profiles (id, first_name, last_name) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'Person', 'N' || n from generate_series(1, 10) n on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
 insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select v.id::uuid, v.n, 'America/New_York', true, 'active', (select industry_id from public.industry_modules where slug = 'calls' and is_active limit 1) from (values ('$A', 'Maple Test Salon'), ('$B', 'Birch Test Salon')) v(id, n);
 insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'),
   ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'), ('$A','${U}06','staff','active'), ('$A','${U}07','manager','active'), ('$A','${U}10','staff','suspended'), ('$B','${U}09','owner','active');
 insert into public.platform_admins (user_id, role, is_active) values ('${U}07', 'support_admin', true);
 insert into public.business_modules (business_id, module_id, enabled) select b.id, m.id, true from public.businesses b join public.industry_modules m on m.industry_id = b.industry_id and m.slug = 'calls' where b.id in ('$A', '$B') on conflict do nothing;
 insert into public.staff_members (id, business_id, name) values ('${S}01','$A','Maya Example'), ('${S}02','$A','Theo Example'), ('${S}09','$B','Theirs');
 insert into public.customers (id, business_id, first_name, last_name, company_name, phone, email, source, tags, lead_stage, date_of_birth, assigned_to, created_at, updated_at, converted_at, lost_at, lost_reason, qualification) values
  ('${C}01','$A','Ana','Example',null,'+15555550101','ana@example.com','phone','{Color,Regular}',null,'2000-02-29','${U}04',ago(400),ago(400),null,null,null,'{}'),
  ('${C}02','$A','Cara','Example',null,'+15555550102',null,'website','{}',null,null,null,ago(500),ago(500),null,null,null,'{}'),
  ('${C}03','$A','Sam','Slow',null,null,null,null,'{}',null,null,null,ago(500),ago(500),null,null,null,'{}'),
  ('${C}04','$A','Tom','Twice',null,null,null,'','{Color}',null,null,null,ago(500),ago(500),null,null,null,'{}'),
  ('${C}05','$A','Una','Asked',null,null,null,'phone','{}',null,null,null,ago(500),ago(500),null,null,null,'{}'),
  ('${C}06','$A','Nia','New',null,null,null,'staff','{}',null,null,null,now(),now(),null,null,null,'{}'),
  ('${C}07','$A','Zoe','Lead',null,'+15555550107','zoe@example.com','phone','{}','new',null,null,now() - interval '2 hours',now(),null,null,null,'{\"need\": \"Highlights before New Year, call (555) 555-0107\"}'),
  ('${C}08','$A','Mia','Lead',null,null,null,'text_message','{}','contacted',null,null,ago(40),ago(3),null,null,null,'{}'),
  ('${C}09','$A','Ivy','Lead',null,null,null,'referral','{}','quote_sent',null,'${U}04',ago(40),ago(2),null,null,null,'{}'),
  ('${C}10','$A','Lou','Lost',null,null,null,'phone','{}','lost',null,null,ago(40),now(),null,now(),'Too far away','{}'),
  ('${C}11','$A','Una','Fit',null,null,null,'phone','{}','unqualified',null,null,ago(40),now(),null,null,null,'{}'),
  ('${C}12','$A','Amy','Won',null,null,null,'phone','{}','won',null,null,ago(40),ago(2),now() - interval '2 days',null,null,'{}'),
  ('${C}13','$A','Kim','Came',null,null,null,'phone','{}','new',null,null,ago(60),ago(60),null,null,null,'{}'),
  ('${C}14','$A','Gone','Archived',null,null,null,'phone','{}',null,null,null,ago(60),ago(60),null,null,null,'{}'),
  ('${C}15','$A','Leo','Birthday',null,null,null,'phone','{}',null,(today() + 6 - interval '34 years')::date,null,ago(60),ago(60),null,null,null,'{}'),
  ('${C}16','$A','Jon','Later',null,null,null,'phone','{}',null,(today() + 7 - interval '34 years')::date,null,ago(60),ago(60),null,null,null,'{}'),
  ('${C}17','$A',null,null,'Acme Test Company','+15555550117',null,'phone','{}',null,null,null,ago(60),ago(60),null,null,null,'{}'),
  ('${C}99','$B','Ana','Theirs',null,'+15555550101',null,'theirs','{Theirs}',null,null,null,ago(400),ago(400),null,null,null,'{}');
 update public.customers set status = 'archived' where id = '${C}14';
 insert into public.appointments (business_id, customer_id, title, status, booking_state, start_time, end_time, staff_id)
  select '$A', ('$C' || v.c)::uuid, v.t, v.s, v.b, v.a, v.a + interval '1 hour', case when v.p is not null then ('$S' || v.p)::uuid end from (values
   ('01','Cut','completed','confirmed',mo(1),'01'), ('01','Color','completed','confirmed',mo(1) + interval '2 hours','01'), ('01','Cut','completed','confirmed',mo(2),'02'), ('01','Cut','completed','confirmed',mo(3),'01'),
   ('01','Cut','completed','confirmed',mo(5),'02'), ('01','Cut','confirmed','confirmed',mo(6),'01'), ('01','Cut','cancelled','confirmed',mo(7),'02'), ('01','Cut','no_show','confirmed',mo(8),'02'), ('01','Cut','no_show','confirmed',mo(9),null),
   ('01','Cut','scheduled','requested',mo(10),'02'), ('01','Cut','scheduled','tentative',mo(11),'02'), ('01','Trim asked for','scheduled','requested',ago(-1),null), ('01','Next cut','confirmed','confirmed',ago(-3),'01'), ('01','After that','confirmed','confirmed',ago(-9),'01'),
   ('02','Cut','completed','confirmed',ago(200),null), ('02','Cut','completed','confirmed',ago(230),null), ('02','Cut','completed','confirmed',ago(260),null),
   ('03','Cut','completed','confirmed',ago(100),null), ('03','Cut','completed','confirmed',ago(200),null), ('03','Cut','completed','confirmed',ago(300),null),
   ('04','Cut','completed','confirmed',ago(95),null), ('04','Cut','completed','confirmed',ago(100),null),
   ('05','Cut','completed','confirmed',ago(95),null), ('05','Cut','completed','confirmed',ago(100),null), ('05','Cut','scheduled','requested',ago(-2),null),
   ('13','Cut','completed','confirmed',ago(20),null), ('14','Cut','completed','confirmed',ago(20),null)) v(c, t, s, b, a, p);
 insert into public.appointments (business_id, customer_id, title, status, booking_state, start_time, end_time) values ('$B','${C}99','Theirs','completed','confirmed',ago(1),ago(1))" > "$T/fx" 2>&1 || { echo "FAIL fixtures: $(grep -m1 ERROR "$T/fx")"; exit 1; }

jwt() { echo "{\"sub\":\"$U$1\",\"role\":\"authenticated\",\"aal\":\"${AAL:-aal2}\"}"; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c begin -c "select set_config('request.jwt.claims', '$(jwt "$1")', true)" -c "set local role ${ROLE:-authenticated}" -c "$2" ${3:+-c "$3"} -c "${END:-commit}" 2>&1 | grep -v '^{"sub"'; }
said() { local o; o=$(cat); [[ "$o" == *ERROR* ]] && code <<< "$o" || echo "$o"; }
groups() { as "${2:-01}" "select g ${1:-} from public.zella_clients_groups('${3:-$A}') g" | said; }
# list <who> <arguments> : the clients' numbers, in order
list() { as "$1" "select coalesce(string_agg(right(r ->> 'id', 2), ' ' order by n), '') from jsonb_array_elements(public.zella_clients_list('${3:-$A}'${2:+, $2}) -> 'rows') with ordinality x(r, n)" | said; }
inlist() { as "${3:-01}" "select r $2 from jsonb_array_elements(public.zella_clients_list('$A', p_limit => 100) -> 'rows') r where r ->> 'id' = '$C$1'" | said; }
card() { as "$1" "select c $3 from public.zella_client_card('${4:-$A}', '$C$2') c" | said; }
story() { as "$1" "select coalesce(string_agg($3, '${5:-|}' order by n), '') from jsonb_array_elements(public.zella_client_story('$A', '$C$2'${4:+, $4}) -> 'rows') with ordinality x(r, n)" | said; }
note() { as "$1" "select n ->> 'detail' from public.zella_client_note('$C$2', '$3') n" | said; }
settle() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and $1")" != 0 ] && { echo yes; return; }; sleep 0.05; done; echo no; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, '') || coalesce(obj_description(p.oid), '') x from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
 union all select 'c ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexrelid::regclass || pg_get_indexdef(indexrelid) from pg_index join pg_class k on k.oid = indexrelid where k.relnamespace = 'public'::regnamespace
 union all select 'r ' || relname || relrowsecurity || coalesce(relacl::text, '') from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'
 union all select 'p ' || tablename || policyname || cmd || coalesce(qual, '') || coalesce(with_check, '') from pg_policies where schemaname = 'public'
 union all select 'k ' || attrelid::regclass || attname || atttypid::regtype || attnotnull || coalesce(col_description(attrelid, attnum), '') from pg_attribute where attrelid in ('public.crm_record_files'::regclass, 'public.appointments'::regclass) and attnum > 0 and not attisdropped
 union all select 't ' || tgrelid::regclass || pg_get_triggerdef(oid) from pg_trigger where not tgisinternal
 union all select 's ' || table_name || guarded || why from public.payment_stop_tables
 union all select 'a ' || migration || signature || definition_md5 from public.zella_function_archive) t"
S0=$(q "$SNAP"); q "select string_agg(pg_get_functiondef(oid), ';' || E'\n') from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_approval_ok', 'zella_payment_stop_note', 'zella_sensitive_industry')" > "$T/orig"

is "both refuse repeatable read" "$(for f in "$F1" "$F2"; do PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$f" 2>&1 | code; done | tr '\n' ' ')" "ISOLATION_REQUIRED ISOLATION_REQUIRED "
is "files on a person wait for the page's file" "$("${P[@]}" -f "$F2" 2>&1 | code)" VERSION_MISMATCH
"${P[@]}" -f "$F1" > "$T/apply" 2>&1 && ok "applies" || bad "applies: $(tail -1 "$T/apply")"
SA=$(q "$SNAP"); "${P[@]}" -f "$F1" > "$T/apply" 2>&1; is "applies again, changing nothing" "$(q "$SNAP")" "$SA"
"${P[@]}" -f "$F2" > "$T/apply" 2>&1 && ok "files on a person apply after it" || bad "files apply: $(tail -1 "$T/apply")"
SB=$(q "$SNAP"); "${P[@]}" -f "$F2" > "$T/apply" 2>&1; is "and again, changing nothing" "$(q "$SNAP")" "$SB"

# 1. who is a client, who a lead, and the groups
is "a client: no stage, won, or has visited; never archived" "$(list 01 "p_sort => 'added', p_limit => 100" | tr ' ' '\n' | sort | tr '\n' ' ')" "01 02 03 04 05 06 12 13 15 16 17 "
is "the counts: clients, open leads, the ones nobody answered" "$(groups "->> 'total'") $(groups "#>> '{leads,open}'") $(groups "#>> '{leads,waiting}'")" "11 3 1"
is "new this month: added, or won, this month" "$(list 01 "'new'" | grep -c 06) $(as 01 "select (g #>> '{groups,new,n}')::integer = (select count(*) from public.customers c where c.business_id = '$A' and c.id in ('${C}06', '${C}12', '${C}13', '${C}15', '${C}16', '${C}17') and coalesce(c.converted_at, c.created_at) >= date_trunc('month', now() at time zone 'America/New_York') at time zone 'America/New_York') from public.zella_clients_groups('$A') g" | said)" "1 t"
is "regular: 3 visits in 12 months, not away; the most faithful first" "$(list 01 "'regular'") $(groups "#>> '{groups,regular,names}'")" '01 03 ["Ana", "Sam"]'
is "away: 90 days and twice their gap, nothing booked, not even asked for" "$(list 01 "'away'") $(groups "#>> '{groups,away,names}'") $(groups "#>> '{groups,away,n}'")" '02 04 ["Cara", "Tom"] 2'
is "birthdays: today and the 6 days after" "$(list 01 "'birthday'") $(groups "#>> '{groups,birthday,first,name}'") $(as 01 "select (g #>> '{groups,birthday,first,date}')::date = today() + 6 from public.zella_clients_groups('$A') g" | said)" "15 Leo t"
is "29 February is the 28th in other years" "$(q "select birthday = case when make_date(y, 1, 1) + 59 = make_date(y, 2, 28) + 1 and extract(day from make_date(y, 2, 28) + 1) = 29 then make_date(y, 2, 28) + 1 else make_date(y, 2, 28) end from public.zella_client_rows('$A', 'America/New_York', array['${C}01'::uuid]) r cross join lateral (select extract(year from r.birthday)::integer y) t")" t
is "no phone number in a group, whatever the first name is" "$(q "update public.customers set first_name = '+15555550106' where id = '${C}06'" > /dev/null; groups "#>> '{groups,new,names}'" | grep -c 555; q "update public.customers set first_name = 'Nia' where id = '${C}06'" > /dev/null)" 0

# 2. the list
is "by name, the company when there is no name" "$(list 01 "p_limit => 100")" "17 12 01 02 16 13 15 06 03 04 05"
is "a page at a time: nothing twice, nothing missed, both ways and for every sort" "$(for s in name added last_visit next_visit; do for d in asc desc; do as 01 "with recursive p(n, j) as (select 1, public.zella_clients_list('$A', p_sort => '$s', p_dir => '$d', p_limit => 3) union all select n + 1, public.zella_clients_list('$A', p_sort => '$s', p_dir => '$d', p_limit => 3, p_after => j -> 'next') from p where j -> 'next' <> 'null' and n < 9), r as (select x ->> 'id' id from p, jsonb_array_elements(j -> 'rows') x) select max(n) || ':' || (select count(*) from r) || ':' || (select count(distinct id) from r) from p" | said; done; done | sort -u)" "4:11:11"
is "the last visit first, and the next visit first; nobody without one before" "$(list 01 "p_sort => 'last_visit', p_dir => 'desc', p_limit => 2" | cut -c1-2) $(list 01 "p_sort => 'next_visit', p_limit => 1")" "13 01"
is "found by name, company, email and any way of writing a number" "$(list 01 "p_query => 'ana ex'") $(list 01 "p_query => 'acme'") $(list 01 "p_query => 'ana@ex'") $(list 01 "p_query => '(555) 555-0101'") $(list 01 "p_query => '1 555 555 0117'")" "01 17 01 01 17"
is "a search never reaches a lead, or another business" "$(list 01 "p_query => 'zoe'")/$(list 01 "p_query => 'theirs'")" "/"
is "by source and by tag, as they are written; who looks after them" "$(list 01 "p_source => 'website'") $(list 01 "p_tag => 'Color'") $(list 01 "p_assigned => '${U}04'") $(list 01 "p_source => 's:phone'")" "02 01 04 01 "
is "what there is to filter by, only this business's, no empty ones" "$(as 01 "select (l -> 'sources')::text || (l -> 'tags')::text || (l ->> 'total') from public.zella_clients_list('$A', 'away') l" | said)" '["phone", "staff", "website"]["Color", "Regular"]2'
is "the months they came, this one last" "$(inlist 01 "->> 'months'")" "000001101110"
is "their usual gap, who they see most, the next confirmed visit" "$(inlist 01 "#>> '{usual_staff,name}'") $(inlist 01 "#>> '{next_visit,title}'") $(inlist 02 "->> 'gap_days'") $(inlist 04 "->> 'gap_days' is null")" "Maya Example Next cut 30 t"
is "two bookings on one day are one visit" "$(inlist 01 "->> 'visits'")" 5
is "a filter, a sort or a cursor it doesn't know" "$(list 01 "'vip'") $(list 01 "p_sort => 'phone'") $(list 01 "p_after => '{\"x\": 1}'")" "BAD_FILTER BAD_FILTER BAD_CURSOR"

# 3. one person
q "set session_replication_role = replica; insert into public.customer_charges (id, business_id, customer_id, kind, description, amount_minor, currency, status, created_at) values
  ('${K}01','$A','${C}01','invoice','Color',20000,'USD','partially_paid',ago(30)), ('${K}02','$A','${C}01','invoice','Cut',5000,'USD','paid',ago(29)), ('${K}03','$A','${C}01','estimate','Wedding',90000,'USD','proposed',ago(28)),
  ('${K}04','$A','${C}01','invoice','By mistake',7000,'USD','void',ago(27)), ('${K}05','$A','${C}01','gift_card','Gift',10000,'USD','paid',ago(26)), ('${K}06','$A','${C}01','deposit','Euro one',3000,'EUR','open',ago(25)), ('${K}07','$A','${C}01','invoice','Given back',4000,'USD','refunded',ago(24)),
  ('${K}09','$B','${C}99','invoice','Theirs',4000,'USD','open',ago(24));
 insert into public.customer_charge_payments (charge_id, business_id, kind, amount_minor, method, source, recorded_by, created_at) values ('${K}01','$A','payment',8000,'cash','manual','${U}03',ago(23)), ('${K}02','$A','payment',5000,'card_terminal','manual','${U}03',ago(22)),
  ('${K}05','$A','payment',10000,'cash','manual','${U}03',ago(21)), ('${K}05','$A','redemption',2500,'gift_card','manual','${U}03',ago(20)), ('${K}07','$A','payment',4000,'cash','manual','${U}03',ago(19)), ('${K}07','$A','refund',4000,'cash','manual','${U}01',ago(18))" > /dev/null || bad "money fixture"
is "money: what came in less what went back, what is left to pay; no estimate, void or gift card use" "$(card 04 01 "->> 'money'")" '[{"currency": "EUR", "owed_minor": 3000, "paid_minor": 0}, {"currency": "USD", "owed_minor": 12000, "paid_minor": 23000}]'
is "nothing yet is an empty list; a viewer sees no money at all" "$(card 01 02 "->> 'money'") $(card 05 01 "-> 'money'") $(card 05 01 "->> 'visits'")" "[] null 5"
is "their figures" "$(card 01 01 "->> 'no_shows'") $(card 01 01 "#>> '{usual_staff,name}'") $(card 01 01 "->> 'client'") $(card 01 01 "-> 'lead'") $(as 01 "select (c ->> 'first_visit')::timestamptz = mo(6) and (c ->> 'last_visit')::timestamptz = mo(1) + interval '2 hours' from public.zella_client_card('$A', '${C}01') c" | said)" "2 Maya Example true null t"
is "a lead's step, by the same rule; one who came is a client" "$(for c in 07 08 09 10 11 13 12; do card 01 $c "#>> '{lead,step}'"; done | tr '\n' ' ')" "new talking fit lost lost   "
is "an archived person still opens, and isn't a client" "$(card 01 14 "->> 'client'")" false

# 4. the story
q "set session_replication_role = replica; insert into public.calls (id, business_id, customer_id, status, direction, started_at, ended_at, duration_seconds, ai_handled, caller_spoke, summary, created_at) values ('${L}01','$A','${C}01','completed','inbound',ago(10),ago(10),95,true,true,'Asked for a warmer color.',ago(10)), ('${L}02','$A','${C}01','missed','inbound',ago(9),null,0,false,false,null,ago(9)), ('${L}09','$B','${C}99','completed','inbound',ago(9),ago(9),30,true,true,'Theirs.',ago(9));
 insert into public.conversations (id, business_id, customer_id, channel, status, last_message_at, spam) values ('${V}01','$A','${C}01','sms','open',ago(5),null), ('${V}02','$A','${C}01','sms','open',ago(5),'spam');
 insert into public.conversation_messages (id, conversation_id, business_id, sender_type, message_type, content, created_at) values ('${M}01','${V}01','$A','customer','text','Hi',ago(6)), ('${M}02','${V}01','$A','ai','text','Your confirmation code is ABCDEF.',ago(6) + interval '1 minute'), ('${M}03','${V}01','$A','customer','text','10 please',ago(5)),
  ('${M}04','${V}01','$A','system','text','Handed over',ago(5) + interval '1 minute'), ('${M}05','${V}02','$A','customer','text','You won',ago(5));
 insert into public.sms_messages (id, business_id, customer_id, conversation_id, direction, status, message_body, metadata, created_at) values ('${M}11','$A','${C}01',null,'outbound','delivered','See you tomorrow.','{}',ago(8)), ('${M}12','$A','${C}01','${V}01','outbound','delivered','Typed','{}',ago(5)), ('${M}13','$A','${C}01',null,'outbound','blocked','Never went','{}',ago(4)), ('${M}14','$A','${C}01',null,'outbound','delivered','The follow up','{\"task_id\": \"${X}01\"}',ago(3));
 insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, outcome, due_at, completed_at, created_at, updated_at) values ('${X}01','$A','${C}01','no_show','sms','done','sms_sent',ago(3),ago(3),ago(3),ago(3)), ('${X}02','$A','${C}01','no_show','call','skipped','message_only',ago(3),ago(3),ago(3),ago(3)), ('${X}03','$A','${C}01','no_show','call','pending',null,ago(-3),null,ago(3),ago(3));
 insert into public.callbacks (id, business_id, customer_id, call_id, reason, status, summary, due_at, completed_at, created_at, updated_at) values ('${X}11','$A','${C}01','${L}02','missed_call','completed','About Saturday',ago(9),ago(7),ago(9),ago(7)), ('${X}12','$A','${C}01',null,'requested','due',null,ago(2),null,ago(2),ago(2));
 insert into public.crm_tasks (id, business_id, customer_id, title, status, completed_at, completed_by, created_at) values ('${X}21','$A','${C}01','Order the color','done',ago(2),'${U}03',ago(11)), ('${X}22','$A','${C}01','Still open','open',null,null,ago(1));
 insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, created_at) values ('$A','${U}01','customer.updated','customer','${C}01','{\"fields\": [\"phone\", \"email\"]}',ago(12)), ('$A','${U}01','customer.added','customer','${C}01',null,ago(400))" > "$T/fx" 2>&1 || bad "story fixture: $(grep -m1 ERROR "$T/fx")"
is "a note, trimmed, by name" "$(note 04 01 '  Use 7.3 instead of 7.1 \n') $(as 04 "select n ->> 'by_name' from public.zella_client_note('${C}02', 'x') n" | said)" "Use 7.3 instead of 7.1 \n Person N4"
is "calls, with the call back that was done, not the open one" "$(story 04 01 "r ->> 'kind' || ':' || (r ->> 'title') || ':' || (r ->> 'status') || ':' || right(r ->> 'link_id', 2)" "'calls'")" "callback:Missed call:completed:02|call:Missed call:missed:02|call:Call with the AI receptionist:completed:01"
is "messages: a conversation's day is one row, its last words, how many; no spam, system line, blocked text or code; the follow up once" "$(story 04 01 "r ->> 'kind' || ':' || (r ->> 'title') || ':' || coalesce(r ->> 'detail', '-') || ':' || (r ->> 'who') || ':' || coalesce(r ->> 'many', '-') || ':' || coalesce(right(r ->> 'link_id', 2), '-')" "'messages'")" "followup:Follow up text sent:-:us:-:-|message:Text messages:10 please:them:1:01|message:Text messages:Your confirmation code is ••••••.:us:2:01|message:Text messages:See you tomorrow.:us:1:-"
is "money in words" "$(as 04 "select string_agg(distinct r ->> 'title', ', ' order by r ->> 'title') from jsonb_array_elements(public.zella_client_story('$A', '${C}01', 'money') -> 'rows') r" | said)" "Deposit, Estimate, Gift card, Gift card redeemed, Invoice, Payment received, Refund"
is "money, for those who may see it" "$(story 04 01 "r ->> 'kind' || (r ->> 'amount_minor')" "'money'" ' ') / $(story 05 01 "r ->> 'kind'" "'money'")" "refund4000 payment4000 redemption2500 payment10000 payment5000 payment8000 charge4000 charge3000 charge10000 charge7000 charge90000 charge5000 charge20000 / "
is "visits, the next ones first, with who and what became of them" "$(story 04 01 "coalesce(r ->> 'by_name', '-') || ':' || (r ->> 'status')" "'visits', null, 4")" "Maya Example:confirmed|Maya Example:confirmed|-:requested|Maya Example:completed"
is "notes" "$(story 05 01 "(r ->> 'detail') || (r ->> 'by_name') || (r ->> 'mine')" "'notes'") $(story 04 01 "r ->> 'mine'" "'notes'")" "Use 7.3 instead of 7.1 \nPerson N4false true"
is "all of it: finished tasks only, what changed, when they were added" "$(story 04 01 "r ->> 'kind' || ':' || coalesce(r ->> 'detail', r ->> 'title')" "null, null, 100" | tr '|' '\n' | grep -E '^(task|change|added)')" $'task:Task completed: Order the color\nchange:Email, Phone\nadded:phone'
is "in pages of 4: every row once, in order" "$(as 04 "with recursive p(n, j) as (select 1, public.zella_client_story('$A', '${C}01', null, null, 4) union all select n + 1, public.zella_client_story('$A', '${C}01', null, j -> 'next', 4) from p where j -> 'next' <> 'null' and n < 50), r as (select n, o, x ->> 'kind' || (x ->> 'id') k, (x ->> 'at')::timestamptz at from p, jsonb_array_elements(j -> 'rows') with ordinality y(x, o)) select (select count(*) = count(distinct k) and array_agg(at order by n, o) = array_agg(at order by at desc) from r) and (select array_agg(k order by n, o) from r) = (select array_agg(x ->> 'kind' || (x ->> 'id') order by o) from jsonb_array_elements(public.zella_client_story('$A', '${C}01', null, null, 100) -> 'rows') with ordinality y(x, o))" | said)" t
is "professional words: who created them, the receptionist by its own name" "$(story 04 01 "r ->> 'title'" "null, null, 100" | tr '|' '\n' | grep -E 'Created|Details') $(q "set session_replication_role = replica; insert into public.ai_agents (business_id, name, agent_type, status, is_default) values ('$A', 'Nora', 'receptionist', 'active', true)" > /dev/null; story 04 01 "r ->> 'title'" "'calls'")" $'Details updated\nCreated by Person N1 Missed call|Missed call|Call with Nora'
# who added a client (D-363): someone of ours outside the team is never named; a team member who also works for us is, as only a member can add one
added() { q "set session_replication_role = replica; delete from public.audit_logs where entity_id = '${C}03' and action = 'customer.added'; insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, created_at) values ('$A', '${U}$1', 'customer.added', 'customer', '${C}03', now())" > /dev/null; story 04 03 "r ->> 'title' || '/' || (r ->> 'by_name')" "null, null, 100" | tr '|' '\n' | grep '^Created'; }
is "a client added by our support, by a member who also works for us" "$(added 08), $(added 07)" "Created by Zella Voice/Zella Voice, Created by Person N7/Person N7"
is "ours shows as Zella Voice" "$(as 07 "select public.zella_client_note('${C}03', 'From us') ->> 'by_name'" | said)" "Zella Voice"
is "a kind or a cursor it doesn't know" "$(story 01 01 "'x'" "'files'") $(story 01 01 "'x'" "null, '{\"at\": \"soon\"}'")" "BAD_FILTER BAD_CURSOR"

# 5. notes: who, and two at once
is "a viewer, someone who left, another business and a stranger can't; the empty and the long" "$(note 05 01 x) $(note 10 01 x) $(note 09 01 x) $(note 08 01 x) $(note 01 99 x) $(note 01 01 '   ') $(as 01 "select public.zella_client_note('${C}01', repeat('a', 2001))" | said)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED BAD_INPUT BAD_INPUT"
nid() { q "select id from public.customer_notes where customer_id = '$C$1' order by created_at desc limit 1"; }
rm_note() { as "$1" "select public.zella_client_note_remove('$2')" | said; }
is "their own goes; not someone else's, unless a manager" "$(note 04 05 mine > /dev/null; n=$(nid 05); echo "$(rm_note 06 "$n") $(rm_note 05 "$n") $(rm_note 09 "$n") $(rm_note 04 "$n") $(rm_note 04 "$n")"; note 04 05 again > /dev/null; rm_note 03 "$(nid 05)")" $'NOT_YOURS NOT_ALLOWED NOT_ALLOWED t f\nt'
is "never straight into the table" "$(as 01 "insert into public.customer_notes (business_id, customer_id, body) values ('$A', '${C}01', 'x')" | said) $(as 01 "delete from public.customer_notes" | said) $(as 09 "select count(*) from public.customer_notes" | said)" "permission denied permission denied 0"
is "a note on another business's person is refused by the table itself" "$(q "insert into public.customer_notes (business_id, customer_id, body) values ('$A', '${C}99', 'x')" 2>&1 | grep -c customer_notes_customer_same_biz)" 1
(as 04 "select public.zella_client_note('${C}16', 'one') is not null" "select pg_sleep(1)" > /dev/null) & h=$!; settle "wait_event = 'PgSleep'" > /dev/null; w=$(note 06 16 two); wait $h
is "two notes at once: both stay, neither waits" "$w $(q "select count(*) from public.customer_notes where customer_id = '${C}16'")" "two 2"
is "the audit trail has no words of anybody" "$(q "select count(*) || ' ' || count(*) filter (where (coalesce(new_data::text, '') || coalesce(old_data::text, '')) ~* 'instead|mine|again') from public.audit_logs where entity_type = 'customer_note'" | sed 's/^[1-9][0-9]* /some /')" "some 0"

# 6. files
q "$(q "select 'create or replace function ' || oid::regproc || '(' || pg_get_function_arguments(oid) || ') returns ' || pg_get_function_result(oid) || ' language sql as ''select false''' from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_sensitive_industry'")" > /dev/null
begin() { as "$1" "select f ->> 'id' from public.zella_begin_client_file('$C$2', 'photo.jpg', '${3:-image/jpeg}', ${4:-1000}, 'After', ${5:-null}) f" | said; }
stored() { q "insert into storage.objects (bucket_id, name, metadata) select 'record-files', path, jsonb_build_object('mimetype', mime_type, 'size', size_bytes) from public.crm_record_files where id = '$1'" > /dev/null; }
check() { as "$1" "select public.zella_finish_record_file('$2') ->> 'status'" | said; q "select public.zella_record_file_checked('$2', ${3:-true}, 'not a picture', 'x', 1000) ->> 'status'"; }
files() { as "$1" "select coalesce(string_agg(coalesce(f ->> 'caption', f ->> 'file_name'), ' ' order by n), '') from jsonb_array_elements(public.zella_client_files('$A', '$C$2')) with ordinality x(f, n)" | said; }
P1=$(begin 04 01); is "a photo: reserved, not shown until it is stored and checked" "$(files 04 01)/$(as 04 "select public.zella_finish_record_file('$P1')" | said)/$(stored "$P1"; check 04 "$P1" | tr '\n' ' ')/$(files 05 01)" "/UPLOAD_MISSING/checking ready /After"
is "its place in storage, and who may put it there" "$(q "select path = '$A/${C}01/$P1.jpg' from public.crm_record_files where id = '$P1'") $(P2=$(begin 04 02); p=$(q "select path from public.crm_record_files where id = '$P2'"); for u in 04 06 09; do as $u "select public.zella_record_file_storage_ok('$p', 'insert')" | said; done | tr '\n' ' ')" "t t f f "
is "opened by the team, never by another business" "$(p=$(q "select path from public.crm_record_files where id = '$P1'"); for u in 05 09 08; do as $u "select public.zella_record_file_storage_ok('$p', 'select')" | said; done | tr '\n' ' ')" "t f f "
P3=$(begin 01 01 application/pdf 1000 true); stored "$P3"; check 01 "$P3" > /dev/null
is "a private one: managers up and the staff member who looks after them" "$(for u in 01 03 04 06 05; do files $u 01 | wc -w; done | tr '\n' ' ')" "2 2 2 1 1 "
P4=$(begin 04 01); stored "$P4"; is "a refused one is never shown" "$(check 04 "$P4" false | tail -1) $(files 04 01 | wc -w)" "rejected 2"
is "the wrong kind, too big; a viewer, another business, an archived person" "$(begin 04 01 text/html) $(begin 04 01 image/png 10485761) $(begin 05 01) $(begin 09 01) $(begin 01 99) $(begin 01 14)" "BAD_FILE_TYPE FILE_TOO_BIG NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_VALID"
q "insert into public.crm_record_files (business_id, customer_id, path, file_name, mime_type, size_bytes, kind, status) select '$A', '${C}03', 'x/' || n, 'f', 'image/png', 1, 'photo', 'ready' from generate_series(1, 49) n" > /dev/null
(as 04 "select public.zella_begin_client_file('${C}03', 'a.png', 'image/png', 10) is not null" "select pg_sleep(1)" > /dev/null) & h=$!; settle "wait_event = 'PgSleep'" > /dev/null; (begin 06 03 > "$T/b") & g=$!; w=$(settle "wait_event_type = 'Lock'"); wait $h $g
is "two people at the 50th: one gets it" "$w $(cat "$T/b")" "yes TOO_MANY_FILES"
is "a file has one owner, in its own business" "$(q "update public.crm_record_files set customer_id = null where id = '$P1'" 2>&1 | grep -c crm_record_files_one_owner) $(q "update public.crm_record_files set customer_id = '${C}99' where id = '$P1'" 2>&1 | grep -c crm_record_files_customer_same_biz)" "1 1"
q "set session_replication_role = replica; insert into public.crm_record_types (business_id, key, singular, plural, statuses) values ('$A', 'cards', 'Card', 'Cards', '[]') on conflict do nothing; insert into public.crm_records (id, business_id, type_key, title, customer_id, status) values ('${X}31','$A','cards','Color card','${C}01','open');
 insert into public.crm_record_files (id, business_id, record_id, path, file_name, mime_type, size_bytes, kind, status, uploaded_by, created_at) values ('${X}32','$A','${X}31','$A/r/1.jpg','before.jpg','image/jpeg',1,'photo','checking','${U}04',ago(1))" > "$T/fx" 2>&1 || bad "record file: $(grep -m1 ERROR "$T/fx")"
is "a record's file goes the way it did, into the record's history, and shows here too" "$(q "select public.zella_record_file_checked('${X}32', true, null, 'x', 1) ->> 'status'") $(q "select kind || ':' || detail from public.crm_record_events where record_id = '${X}31'") $(as 01 "select f #>> '{record,title}' from jsonb_array_elements(public.zella_client_files('$A', '${C}01')) f where f ->> 'id' = '${X}32'" | said)" "ready file_added:before.jpg Color card"
is "removed: a record's as before, a person's told to the audit trail without its name" "$(as 03 "select public.zella_remove_record_file('${X}32') ->> 'status'" | said) $(q "select count(*) from public.crm_record_events where record_id = '${X}31' and kind = 'file_removed'") $(as 06 "select public.zella_remove_record_file('$P1') ->> 'status'" | said) $(as 04 "select public.zella_remove_record_file('$P1') ->> 'status'" | said) $(q "select string_agg(action, ',' order by action) from public.audit_logs where entity_id = '$P1' and new_data::text !~ 'jpg|After'")" "removed 1 NOT_ALLOWED removed customer.file_added,customer.file_removed"
is "in the story, once ready" "$(story 01 01 "r ->> 'title'" "null, null, 100" | tr '|' '\n' | grep -c 'File added')" 1

# 7. the leads
q "set session_replication_role = replica; insert into public.calls (business_id, customer_id, status, direction, started_at, ended_at, duration_seconds, summary, created_at) values ('$A','${C}09','completed','outbound',ago(2),ago(2),60,'Said the price; call +1 555 555 0109 after five',ago(2));
 insert into public.conversations (id, business_id, customer_id, channel, status, last_message_at) values ('${V}08','$A','${C}08','sms','open',ago(3)); insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, created_at) values ('${V}08','$A','customer','text','Do you do   bridal hair?',ago(4)), ('${V}08','$A','agent','text','Yes!',ago(3))" > /dev/null || bad "leads fixture"
board() { as "${2:-01}" "select b $1 from public.zella_leads_board('$A') b" | said; }
is "each in its step; one who came has left the path; won stays a week" "$(as 05 "select string_agg(k || ':' || (b #>> array['columns', k, 'n']) || ':' || (select string_agg(right(r ->> 'id', 2), ' ') from jsonb_array_elements(b #> array['columns', k, 'rows']) r), ' ' order by o) from public.zella_leads_board('$A') b, unnest(array['new', 'talking', 'fit', 'booked']) with ordinality u(k, o)" | said)" "new:1:07 talking:1:08 fit:1:09 booked:1:12"
is "what they want, without a number: their answer, what was said, what they wrote" "$(board "#>> '{columns,new,rows,0,wants}'")|$(board "#>> '{columns,fit,rows,0,wants}'")|$(board "#>> '{columns,talking,rows,0,wants}'")" "Highlights before New Year, call|Said the price; call after five|Do you do bridal hair?"
is "who spoke last, how; the conversation; since when a new one waits" "$(board "#>> '{columns,talking,rows,0,last_touch,who}'") $(board "#>> '{columns,talking,rows,0,last_touch,how}'") $(board "#>> '{columns,fit,rows,0,last_touch,who}'") $(board "#>> '{columns,talking,rows,0,conversation_id}'" | tail -c 3) $(as 01 "select (b #>> '{columns,new,rows,0,since}')::timestamptz = (select created_at from public.customers where id = '${C}07') from public.zella_leads_board('$A') b" | said)" "us sms us 08 t"
is "why it didn't work out this month" "$(board "-> 'lost'")" '{"n": 2, "reasons": [{"n": 1, "reason": "too far away"}, {"n": 1, "reason": "unqualified"}]}'
is "won of all that ended in 30 days; too few answers for an average" "$(board "#>> '{facts,won}'") $(board "#>> '{facts,closed}'") $(board "#>> '{facts,first_answer_minutes}' is null")" "1 3 t"
q "set session_replication_role = replica; insert into public.customers (id, business_id, first_name, source, lead_stage, created_at) select ('$C' || n)::uuid, '$A', 'Quick', 'website', 'new', now() from generate_series(41, 46) n; insert into public.calls (business_id, customer_id, status, direction, started_at, created_at) select '$A', ('$C' || n)::uuid, 'completed', 'outbound', now() + (n - 40) * interval '10 minutes', now() from generate_series(41, 45) n" > /dev/null
is "how long the first answer took, the middle one; where most come from" "$(board "#>> '{facts,first_answer_minutes}'") $(board "#>> '{facts,top_source,source}'") $(board "#>> '{columns,new,n}'")" "30 website 7"
is "at most as many as asked for" "$(as 01 "select jsonb_array_length(public.zella_leads_board('$A', 2) #> '{columns,new,rows}')" | said)" 2

# 8. nobody else, and not without the second step
all() { as "$1" "select public.zella_clients_groups('$A')" | said; as "$1" "select public.zella_clients_list('$A')" | said; as "$1" "select public.zella_client_card('$A', '${C}01')" | said; as "$1" "select public.zella_client_story('$A', '${C}01')" | said; as "$1" "select public.zella_client_files('$A', '${C}01')" | said; as "$1" "select public.zella_leads_board('$A')" | said; }
is "another business's owner, someone who left, a stranger" "$( (all 09; all 10; all 08) | sort | uniq -c | tr -s ' ')" " 18 NOT_A_MEMBER"
is "signed out" "$(ROLE=anon all 01 | sort | uniq -c | tr -s ' ')" " 6 permission denied"
q "insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values (gen_random_uuid(), '${U}01', 'totp', 'verified', now(), now())" > /dev/null 2>&1 || bad "mfa fixture"
is "a member with a second step who hasn't done it" "$( (AAL=aal1 all 01; AAL=aal1 note 01 01 x; AAL=aal1 begin 01 01) | sort | uniq -c | tr -s ' ')" " 8 MFA_REQUIRED"
is "another business's person, asked for in one's own" "$(card 01 99 "->> 'visits'") $(as 01 "select public.zella_client_story('$A', '${C}99')" | said) $(as 01 "select public.zella_client_files('$A', '${C}99')" | said) $(card 09 99 "->> 'visits'" "$B")" "NOT_FOUND NOT_FOUND NOT_FOUND 1"
is "what the page shares with itself is nobody's to call" "$(as 01 "select * from public.zella_client_rows('$A', 'UTC')" | said) $(as 01 "select * from public.zella_client_extras('$A', 'UTC', '{}')" | said) $(as 01 "select public.zella_client_one('$A', '${C}01')" | said) $(as 01 "select public.zella_clients_gate('$A')" | said)" "permission denied permission denied permission denied permission denied"

# 9. what else touches people
note 04 16 'Goes with them' > /dev/null
is "a merge takes the notes and files along" "$(P5=$(begin 04 16); stored "$P5"; check 04 "$P5" > /dev/null; as 01 "select public.zella_merge_customers('$A', '${C}15', '${C}16') ->> 'tables_skipped'" | said) $(q "select count(*) from public.customer_notes where customer_id = '${C}15'") $(files 04 15)" "[] 3 After"
is "both exports have the notes" "$(as 01 "select public.zella_export_customer_data('$A', '${C}15') #>> '{notes,2,body}'" | said) $(q "insert into public.business_export_jobs (id, business_id, business_name, requested_by, request_reason, status, claim_token) values ('${X}40', '$A', 'Maple Test Salon', '${U}07', 'Owner asked for a copy', 'running', '${X}41')" > /dev/null; q "select count(*) from jsonb_array_elements(public.zella_export_rows('${X}40', '${X}41', 'customer_notes', null, 100) -> 'rows') r where r ->> 'body' = 'Goes with them'")" "Goes with them 1"
stand_in() { q "$(q "select 'create or replace function ' || oid::regproc || '(' || pg_get_function_arguments(oid) || ') returns ' || pg_get_function_result(oid) || ' language sql as ''select $2''' from pg_proc where pronamespace = 'public'::regnamespace and proname = '$1'")" > /dev/null || bad "stand in $1"; }
stand_in zella_approval_ok true
(END=commit as 01 "select public.zella_erase_customer('$A', '${C}15')" "select pg_sleep(1)" > "$T/erase") & h=$!; settle "wait_event = 'PgSleep'" > /dev/null; (note 04 15 'Too late' > "$T/b") & g=$!; w=$(settle "wait_event_type = 'Lock'"); wait $h $g
is "an erasure takes the notes and the files' names; a note written meanwhile is refused" "$(said < "$T/erase" | head -1) $w $(cat "$T/b") $(q "select count(*) from public.customer_notes where customer_id = '${C}15'") $(q "select string_agg(distinct file_name || status || coalesce(caption, '-'), ',') from public.crm_record_files where customer_id = '${C}15'") $(begin 04 15)" "erased yes CUSTOMER_ERASED 0 [removed]removed- NOT_VALID"
is "and the clean up deletes what is stored" "$(q "select count(*) from public.crm_record_files f where f.customer_id = '${C}15' and public.zella_record_file_cleanup(1000) ? f.path")" 1
is "nothing of another person went" "$(q "select count(*) > 0 from public.customer_notes where customer_id = '${C}01'") $(files 01 01 | wc -w)" "t 1"
stand_in zella_payment_stop_note "jsonb_build_object(''''enforced'''', true)"
is "a business whose payment stopped adds and removes nothing; it still reads" "$(note 01 01 x) $(rm_note 01 "$(nid 01)") $(begin 01 01) $(card 01 01 "->> 'visits'")" "PAYMENT_REQUIRED PAYMENT_REQUIRED PAYMENT_REQUIRED 5"
is "a person, or a business, deleted takes them along" "$(q "begin; set local session_replication_role = origin; delete from public.customers where id = '${C}02'; select count(*) from public.customer_notes where customer_id = '${C}02'; insert into public.customer_notes (business_id, customer_id, body) values ('$B', '${C}99', 'x'); insert into public.crm_record_files (business_id, customer_id, path, file_name, mime_type, size_bytes, kind) values ('$B', '${C}99', 'b/1', 'f', 'image/png', 1, 'photo'); delete from public.customers where id = '${C}99'; select (select count(*) from public.customer_notes where business_id = '$B') + (select count(*) from public.crm_record_files where business_id = '$B'); rollback" | tr '\n' ' ')" "0 0 "

# 10. quick at 20,000 clients and 200,000 bookings (made up; seconds on this machine, generous so a busy one passes)
[ "${SCALE:-1}" = 0 ] || [ "${BEFORE:-0}" = 1 ] || {
  "${P[@]}" -f "$HERE/scale.sql" > "$T/scale" 2>&1 || bad "scale: $(grep -m1 ERROR "$T/scale")"; G=5d900000-0000-4000-8000-0000000000c1; W=5d900000-0000-4000-9000-000000000021
  took() { local t; t=$("${P[@]}" -c "select set_config('request.jwt.claims', '{\"sub\":\"5d900000-0000-4000-8000-0000000001c1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false)" -c "set role authenticated" -c '\o /dev/null' -c "select $1" -c '\timing on' -c "select $1" 2>&1 | sed -nE 's/^Time: ([0-9]+).*/\1/p'); [ -n "$t" ] && [ "$t" -lt "$2" ] && echo ok || echo "$1 took ${t:-an error}"; }
  is "every read" "$(for x in "public.zella_clients_groups('$G')" "public.zella_clients_list('$G')" "public.zella_clients_list('$G', 'away', p_sort => 'last_visit')" "public.zella_clients_list('$G', p_query => 'last99', p_sort => 'next_visit')" "public.zella_leads_board('$G', 50)"; do took "$x" 2500; done | sort -u) $(for x in "public.zella_client_card('$G', '$W')" "public.zella_client_story('$G', '$W')"; do took "$x" 400; done | sort -u)" "ok ok"
  is "and the figures are the plain count's" "$("${P[@]}" -c "select (select count(*) from public.zella_client_rows('$G', 'America/New_York') where visits <> 0) = (select count(distinct customer_id) from public.appointments where business_id = '$G' and status = 'completed')")" t; }

# 11. rollback
[ "${BEFORE:-0}" = 1 ] || {
  D=$(q "select pg_get_functiondef('public.zella_client_note(uuid,text)'::regprocedure)"); q "${D/2000/3000}" > /dev/null
  is "a changed function stops the file and the rollback" "$("${P[@]}" -f "$F1" 2>&1 | code) $("${P[@]}" -f "$R2" 2>&1 | code)/$("${P[@]}" -f "$R1" 2>&1 | code)" "VERSION_MISMATCH /ROLLBACK_DRIFT"
  q "$D" > /dev/null; "${P[@]}" -f "$R2" > "$T/rb" 2>&1 || bad "files rollback again: $(tail -1 "$T/rb")"
  is "files on records stay when those on people go" "$(q "select count(*) from public.crm_record_files where id = '${X}32'")" 1
  "${P[@]}" -f "$R1" > "$T/rb" 2>&1 || bad "rollback: $(tail -1 "$T/rb")"; X1=$(q "$SNAP"); "${P[@]}" -f "$R1" > /dev/null 2>&1; is "the rollback twice is the rollback once" "$(q "$SNAP")" "$X1"
  q "$(cat "$T/orig")" > /dev/null; is "and it is exact" "$(q "$SNAP")" "$S0"
  "${P[@]}" -f "$F1" > /dev/null 2>&1; "${P[@]}" -f "$F2" > "$T/apply" 2>&1; is "both apply again" "$(q "$SNAP")" "$SB"; }
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
