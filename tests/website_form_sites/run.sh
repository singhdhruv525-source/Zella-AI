#!/usr/bin/env bash
# sql/zella_website_form_sites.sql (NN-6, audit of #1013): a website form that takes submissions always names its websites, whoever calls the functions. On an ISOLATED copy of production
# now and the pending files before it (tests/lib/pending_cycle.sh), never production (QA-1). Made up people and businesses only (SEC-4). BEFORE=1 runs it without the file: the open forms must then get through.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zformsites_$$}
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_website_form_sites; pcy_cycle
Z=6f600000-0000-4000-8000-0000000000; A=${Z}a1; B=${Z}b1
sql="insert into public.businesses (id, name, timezone) values ('$A','Maple Test Salon','America/New_York'), ('$B','Birch Test Salon','America/New_York');"; n=0
for r in owner admin manager staff viewer; do n=$((n+1)); sql="$sql insert into auth.users (id, email, email_confirmed_at) values ('${Z}e$n', '$r@example.test', now()); insert into public.business_members (business_id, user_id, role, status) values ('$A','${Z}e$n','$r','active');"; done
o=$(q "$sql insert into auth.users (id, email, email_confirmed_at) values ('${Z}e9', 'other@example.test', now()); insert into public.business_members (business_id, user_id, role, status) values ('$B','${Z}e9','owner','active')"); [[ "$o" == *ERROR* ]] && bad "fixture: $o"
make() { asq "${Z}$1" "select public.zella_create_website_form('$A', 'Contact', $2) is not null"; }
has "no website: refused" "$(make e1 "'{}'")" BAD_ORIGIN; has "left out: refused" "$(asq "${Z}e1" "select public.zella_create_website_form('$A')")" BAD_ORIGIN; has "null, and only blanks: refused" "$(make e1 null) $(make e1 "array[' ','']")" BAD_ORIGIN
has "a page, not a website: refused" "$(make e1 "array['https://www.example.test/contact']")" BAD_ORIGIN; has "one wrong among good ones: refused" "$(make e1 "array['https://www.example.test','javascript:alert(1)']")" BAD_ORIGIN; has "no star for every website" "$(make e1 "array['*']")" BAD_ORIGIN
has "more than ten: refused" "$(make e1 "(select array_agg('https://s' || g || '.example.test') from generate_series(1,11) g)")" TOO_MANY_ORIGINS; is "and none of them left a form" "$(q "select count(*) from public.website_forms")" 0
is "an owner and an admin make one with its website, written the one way" "$(make e1 "array['HTTPS://Www.Example.test/','https://www.example.test']") $(make e2 "array['https://admin.example.test']") $(q "select string_agg(allowed_origins::text || enabled, ' ' order by created_at) from public.website_forms")" "t t {https://www.example.test}true {https://admin.example.test}true"
for r in e3 e4 e5 e9; do has "a manager, staff, a viewer or another business's owner can't ($r)" "$(make $r "array['https://x.example.test']")" NOT_ALLOWED; done
has "who isn't allowed learns nothing about the list" "$(make e4 "'{}'")" NOT_ALLOWED; has "nor signed out" "$(q "begin; set local role anon; select public.zella_create_website_form('$A', 'x', array['https://x.example.test']); commit")" "permission denied"
FORM=$(q "select id from public.website_forms where allowed_origins = array['https://www.example.test']"); save() { asq "${Z}${3:-e1}" "select (public.zella_website_form_save('$FORM', 'Contact', $1, $2)) ->> 'allowed_origins'"; }; now() { q "select allowed_origins::text || enabled from public.website_forms where id = '$FORM'"; }
has "saving: a live form keeps a website" "$(save "'{}'" true)" BAD_ORIGIN; has "also when on or off isn't said" "$(save "'{}'" null)" BAD_ORIGIN; is "nothing changed" "$(now)" "{https://www.example.test}true"
is "turned off, it may have none" "$(save "'{}'" false) $(now)" "[] {}false"; has "but not turned on again without one" "$(save "'{}'" true)" BAD_ORIGIN; is "with one it is" "$(save "array['https://new.example.test']" true) $(now)" '["https://new.example.test"] {https://new.example.test}true'
has "another business's owner can't save it" "$(save "array['https://x.example.test']" true e9)" NOT_ALLOWED; is "each save is in the audit record" "$(q "select count(*) from public.audit_logs where action = 'website_form.updated' and entity_id = '$FORM'")" 2
is "no form that is on takes submissions from any website" "$(q "select count(*) from public.website_forms where enabled and cardinality(allowed_origins) = 0")" 0
is "who may call them is as before" "$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ' ') from unnest(array['public.zella_create_website_form(uuid,text,text[])','public.zella_website_form_save(uuid,text,text[],boolean)']) f, unnest(array['anon','authenticated','service_role']) r")" "false true true false true true"
pcy_drift "create or replace function public.zella_create_website_form(p_business_id uuid, p_name text default 'Website', p_allowed_origins text[] default '{}') returns text language sql security definer set search_path = 'public' as \$\$ select 'x' \$\$"
pcy_end
