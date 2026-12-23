#!/usr/bin/env bash
# sql/zella_knowledge_gap_counts.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up
# gaps only. Checks: applies, again, rolls back, again, applies again; counts per industry and per business; never a
# question, suggested answer or customer (TEN-8, AA9); resolved gaps and closed businesses don't count; admins only;
# grants.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_gaps}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_knowledge_gap_counts is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_knowledge_gap_counts}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_knowledge_gap_counts.sql"; RB="$REPO/sql/rollback/zella_knowledge_gap_counts_rollback.sql"
state() { q "select count(*) from pg_proc where proname = 'zella_aiphone_knowledge_gaps'"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0" ] && ok "rolls back" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies again after the rollback" || bad "re-apply"
q "insert into public.knowledge_gaps (business_id, question, question_key, times_asked, status, suggested_answer) values
   ('$A', 'Does Jordan Pike still have the 3pm slot?', 'q1', 4, 'open', 'Secret suggestion'),
   ('$A', 'Do you do beard trims?', 'q2', 2, 'open', null),
   ('$B', 'Is parking free?', 'q3', 1, 'open', null),
   ('$B', 'Old question', 'q4', 9, 'answered', null),
   ('$C', 'Do you take my insurance?', 'q5', 3, 'open', null)" > /dev/null || bad "fixtures"
v=$(srv "select public.zella_aiphone_knowledge_gaps('${U}5')::text")
[ "$(echo "$v" | grep -o '"open_gaps": [0-9]*' | head -1)" = '"open_gaps": 4' ] && ok "4 open gaps in all (an answered one doesn't count)" || bad "total: $v"
[ "$(echo "$v" | grep -cE 'Jordan|Pike|slot|beard|parking|insurance|Secret|question')" = "0" ] && ok "no question text, suggestion or customer anywhere (AA9, TEN-8)" || bad "text leaked"
v=$(srv "select string_agg((i ->> 'industry') || ':' || (i ->> 'open_gaps') || ':' || (i ->> 'businesses') || ':' || (i ->> 'times_asked'), ',') from jsonb_array_elements(public.zella_aiphone_knowledge_gaps('${U}5') -> 'by_industry') i")
[ "$v" = "$(q "select name from public.industries where slug = 'beauty-salon'"):3:2:7,$(q "select name from public.industries where slug = 'dental'"):1:1:3" ] && ok "counts per industry: gaps, businesses, times asked" || bad "industry: $v"
[ "$(srv "select (public.zella_aiphone_knowledge_gaps('${U}5') -> 'top_businesses' -> 0 ->> 'business_name') || '/' || (public.zella_aiphone_knowledge_gaps('${U}5') -> 'top_businesses' -> 0 ->> 'open_gaps')")" = "Maple Test Salon/2" ] \
  && ok "businesses with the most open gaps first" || bad "top"
q "update public.businesses set cancelled_at = now() where id = '$C'" > /dev/null
[ "$(srv "select jsonb_array_length(public.zella_aiphone_knowledge_gaps('${U}5') -> 'by_industry')")" = "1" ] && ok "a closed business's gaps don't count" || bad "closed"
[ "$(srv "select public.zella_aiphone_knowledge_gaps('ca000000-0000-0000-0000-0000000000ee')")" = "NOT_ALLOWED" ] && ok "someone who isn't an admin is refused" || bad "not admin"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_aiphone_knowledge_gaps(uuid)', 'execute')::text")" = "false" ] && ok "only the server calls it" || bad "grants"
finish
