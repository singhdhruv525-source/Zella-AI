#!/usr/bin/env bash
# sql/zella_erased_notes_cleanup.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never
# production (QA-1). Made up people and fake values only (SEC-4). One database per run, dropped at the end.
# Checks: the file refuses while PR #215 (sql/zella_erase_customer_resolution_note.sql) is not applied; applies twice;
# the dry run counts, per business, the resolution notes left on requests of customers erased before #215 (no note
# words, no customer identifiers), lists a business on legal hold apart and never clears it; only a Zella Voice owner
# can run either function (a platform super admin, a business owner, the server key and anonymous callers are
# refused); a wrong or stale confirmation changes nothing, including a count preserving swap or changed words; the
# documented backup query returns exactly the rows to clear and the dry run's confirmation; the clean up clears exactly the erased customers' notes
# (not other customers, not another business through a mismatched marker, not a request made after the erasure), touches
# no other column, writes one audit record per business with the field name and the count only; a second run is a no op;
# the rollback runs twice and leaves every public function exactly as before; the file applies again after it.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_erased_notes_cleanup zella_erase_customer_resolution_note   # before PR #215
DB=zerased_notes_$$   # one database per run, so overlapping runs never share one
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
[ -n "${KEEP:-}" ] || trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT   # KEEP=1 keeps it to inspect a failure
bash "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL could not build the isolated database"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
F="$REPO/sql/zella_erased_notes_cleanup.sql"; RB="$REPO/sql/rollback/zella_erased_notes_cleanup_rollback.sql"
F215="$REPO/sql/zella_erase_customer_resolution_note.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
finish() { echo; echo "$passes passed, $fails failed"; [ $fails -eq 0 ] || exit 1; exit 0; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -f "$1" 2>&1; }
# as_user <uuid> <sql>: runs <sql> (plpgsql statements) signed in as that person; prints the NOTICE R=<value>, or ERR:<code>
as_user() {
  "${P[@]}" -c "do \$\$ begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated; begin $2 exception when others then raise notice 'R=ERR:%', sqlerrm; end; reset role; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1
}
# as_role <role> <sql>: runs <sql> as an API role with no signed in person; prints the result or the error's first word
as_role() { "${P[@]}" -c "set client_min_messages = warning" -c "set role $1" -c "$2" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | head -1; }
js() { python3 -I -c "import json,sys; d=json.loads(sys.argv[2]); print(eval(sys.argv[1], {}, {'d': d}))" "$1" "$2"; }
fp() { q "select md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text))
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f'"; }
ours() { q "select count(*) from pg_proc where proname in ('zella_erased_notes_candidates', 'zella_erased_notes_confirmation',
  'zella_admin_erased_notes_dry_run', 'zella_admin_erased_notes_clear') and pronamespace = 'public'::regnamespace"; }

# people: Zella Voice owner, platform super admin, owners of businesses A, B and C
U=c7e00000-0000-0000-0000-00000000000
ZO=${U}1; SA=${U}2; OA=${U}3; OB=${U}4; OC=${U}5
q "insert into auth.users (id, email, email_confirmed_at, invited_at) values ('$ZO', 'zvowner@example.com', now(), now()), ('$SA', 'superadmin@example.com', now(), now()),
   ('$OA', 'owner-a@example.com', now(), null), ('$OB', 'owner-b@example.com', now(), null), ('$OC', 'owner-c@example.com', now(), null);
   insert into auth.identities (user_id, provider, email, identity_data) select id, 'email', email, jsonb_build_object('sub', id, 'email', email, 'email_verified', true) from auth.users where id in ('$ZO', '$SA');
   insert into public.platform_admins (user_id, role) values ('$ZO', 'zella_owner'), ('$SA', 'super_admin')" > /dev/null || { bad "people"; finish; }
biz() { q "insert into public.businesses (name, industry_id, is_active) select '$1', id, true from public.industries order by id limit 1 returning id" | head -1; }
BA=$(biz "Notes test A"); BB=$(biz "Notes test B"); BC=$(biz "Notes test C")
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA', '$OA', 'owner', 'active'), ('$BB', '$OB', 'owner', 'active'), ('$BC', '$OC', 'owner', 'active');
   alter table public.customers alter column qualification drop not null" > /dev/null   # production's nullability (as in PR #215's test)
cust() { q "insert into public.customers (business_id, first_name) values ('$1', '$2') returning id" | head -1; }
req() { q "insert into public.customer_requests (business_id, customer_id, kind, summary, due_at, status, resolution_note)
  values ('$1', '$2', 'complaint', 'Synthetic complaint', now(), 'resolved', $3) returning id" | head -1; }
A_E1=$(cust $BA Erased1); A_E2=$(cust $BA Erased2); A_K=$(cust $BA Keep); B_E=$(cust $BB ErasedB); B_K=$(cust $BB KeepB); C_E=$(cust $BC ErasedC)
R_A_E1=$(req $BA $A_E1 "'Note one for A'"); R_A_E1_NULL=$(req $BA $A_E1 null); R_A_E1_DONE=$(req $BA $A_E1 "'[removed]'")
R_A_E2=$(req $BA $A_E2 "'Note two for A'"); R_A_K=$(req $BA $A_K "'Keep this A note'")
R_B_E=$(req $BB $B_E "'Note for B'"); R_B_K=$(req $BB $B_K "'Keep this B note'"); R_C_E=$(req $BC $C_E "'Held note for C'")
# the erasures made before PR #215, by production's zella_erase_customer: the resolution notes stay behind
for e in "$OA $BA $A_E1" "$OA $BA $A_E2" "$OB $BB $B_E" "$OC $BC $C_E"; do
  set -- $e; r=$(as_user $1 "raise notice 'R=%', public.zella_erase_customer('$2', '$3');"); [ "$r" = erased ] || bad "seed erasure $3: $r"
done
if zown_now; then   # an erasure clears the notes today; put back what one made before PR #215 left, which this clean up is for
  [ "$(q "select count(*) from public.customer_requests where id in ('$R_A_E1', '$R_A_E2', '$R_B_E', '$R_C_E') and resolution_note = '[removed]'")" = 4 ] \
    && ok "an erasure today clears the resolution notes itself" || bad "today's erasure left a resolution note"
  for v in "$R_A_E1:Note one for A" "$R_A_E2:Note two for A" "$R_B_E:Note for B" "$R_C_E:Held note for C"; do
    q "set session_replication_role = replica; update public.customer_requests set resolution_note = '${v#*:}' where id = '${v%%:*}'" > /dev/null; done
  q "set session_replication_role = replica; update public.customer_requests set resolution_note = null where id = '$R_A_E1_NULL'" > /dev/null
fi
[ "$(q "select count(*) from public.customer_requests where id in ('$R_A_E1', '$R_A_E2', '$R_B_E', '$R_C_E') and summary = '[removed]'
     and (resolution_note like 'Note%' or resolution_note = 'Held note for C')")" = 4 ] \
  && ok "$(zown_now && echo "the notes an older erasure left are there" || echo "before: production's erasure leaves the resolution notes behind (the gap)")" || bad "seed: notes"
# a request made for an erased customer after the erasure is new information, not left over: kept
# (today a request that links an erased customer is refused, CUSTOMER_ERASED: this one is written past that rule)
if zown_now; then
  r=$(q "insert into public.customer_requests (business_id, customer_id, kind, summary, due_at) values ('$BA', '$A_E1', 'complaint', 'Later complaint', now())" 2>&1)
  [[ "$r" == *CUSTOMER_ERASED* ]] && ok "today a new request can't link an erased customer (CUSTOMER_ERASED)" || bad "link to an erased customer: $r"
fi
R_A_E1_LATER=$(q "set session_replication_role = replica; insert into public.customer_requests (business_id, customer_id, kind, summary, due_at, resolution_note, created_at)
  values ('$BA', '$A_E1', 'complaint', 'Later complaint', now(), 'Written after the erasure', now() + interval '1 minute') returning id" | head -1)
# a marker that names business B but a customer of business A must not clear A's note (TEN-1, TEN-5)
q "insert into public.audit_logs (business_id, action, entity_type, entity_id) values ('$BB', 'customer_erased', 'customer', '$A_K')" > /dev/null
q "insert into public.legal_holds (business_id, reason, placed_by) values ('$BC', 'Synthetic hold', '$ZO')" > /dev/null || bad "seed: hold"
ROWS="('$R_A_E1','$R_A_E1_NULL','$R_A_E1_DONE','$R_A_E2','$R_A_K','$R_B_E','$R_B_K','$R_C_E','$R_A_E1_LATER')"
others() { q "select md5(string_agg(to_jsonb(r)::text, ',' order by id)) from (select id, business_id, customer_id, call_id, kind, summary, source, status,
  priority, assigned_to, due_at, resolved_at, overdue_notified_at, created_at, updated_at from public.customer_requests where id in $ROWS) r"; }
notes() { q "select string_agg(coalesce(resolution_note, '<null>'), '|' order by array_position(array$(echo "$ROWS" | tr '()' '[]')::uuid[], id))
  from public.customer_requests where id in $ROWS"; }
NOTES_BEFORE=$(notes); OTHERS_BEFORE=$(others)

if ! zown_now; then
# DB-3: refused while PR #215 is not applied; nothing is created
before=$(fp)
out=$(apply "$F"); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(ours)" = 0 ] && [ "$(fp)" = "$before" ] \
  && ok "refuses while PR #215 is not applied, and creates nothing" || bad "guard without #215: $out"
apply "$F215" > /dev/null || { bad "PR #215 migration"; finish; }
before=$(fp)
out=$(apply "$F") && [ "$(ours)" = 4 ] && ok "applies after PR #215" || { bad "apply: $out"; finish; }
out=$(apply "$F") && [ "$(ours)" = 4 ] && ok "applies again (DB-2)" || bad "second apply: $out"
[ "$(notes)" = "$NOTES_BEFORE" ] && [ "$(others)" = "$OTHERS_BEFORE" ] && ok "applying it changes no data" || bad "apply changed data"
fi

# grants (SEC-6, SEC-7): helpers callable by nobody; the two admin functions by signed in people only
[ "$(q "select string_agg(p.proname || '=' || has_function_privilege('anon', p.oid, 'execute') || has_function_privilege('authenticated', p.oid, 'execute')
     || has_function_privilege('service_role', p.oid, 'execute') || has_function_privilege('public', p.oid, 'execute') || p.prosecdef, ',' order by p.proname)
   from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname ~ 'erased_notes'")" \
   = "zella_admin_erased_notes_clear=falsetruefalsefalsetrue,zella_admin_erased_notes_dry_run=falsetruefalsefalsetrue,zella_erased_notes_candidates=falsefalsefalsefalsefalse,zella_erased_notes_confirmation=falsefalsefalsefalsefalse" ] \
  && ok "grants: helpers server internal only; the admin functions for signed in people, security definer" || bad "grants"
[ "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname ~ 'erased_notes' and prosecdef and not ('search_path=public' = any (proconfig))")" = 0 ] \
  && ok "every security definer function pins its search_path (SEC-5)" || bad "search_path"

# who may run it (TEN-6, SEC-9)
AUD() { q "select count(*) from public.audit_logs where action like 'privacy.erased_notes%'"; }
for p in "$SA:a platform super admin:OWNER_ONLY" "$OA:a business owner:NOT_ALLOWED"; do
  IFS=: read -r who label code <<< "$p"
  r=$(as_user $who "raise notice 'R=%', public.zella_admin_erased_notes_dry_run();"); r2=$(as_user $who "raise notice 'R=%', public.zella_admin_erased_notes_clear('CLEAR 3');")
  [ "$r" = "ERR:$code" ] && [ "$r2" = "ERR:$code" ] && ok "$label is refused ($code)" || bad "$label: $r / $r2"
done
[ "$(as_role service_role "select public.zella_admin_erased_notes_dry_run()")" = "permission" ] && [ "$(as_role anon "select public.zella_admin_erased_notes_clear('x')")" = "permission" ] \
  && ok "the server key and anonymous callers can't call them" || bad "service_role/anon"
[ "$(as_role authenticated "select public.zella_admin_erased_notes_dry_run()")" = "NOT_ALLOWED" ] && ok "a signed in role without a person is refused (fails closed)" || bad "no uid"
[ "$(AUD)" = 0 ] && [ "$(notes)" = "$NOTES_BEFORE" ] && ok "refused calls change and audit nothing" || bad "refused calls left traces"

# the dry run (PRV-5): counts only
DRY=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_dry_run();")
[ "$(js "d['total']" "$DRY")" = 3 ] && [ "$(js "sorted((b['business_id'], b['notes']) for b in d['businesses'])" "$DRY")" = "$(python3 -I -c "print(sorted([('$BA', 2), ('$BB', 1)]))")" ] \
  && ok "dry run: 2 notes in business A, 1 in business B, total 3" || bad "dry run counts: $DRY"
[ "$(js "[(b['business_id'], b['notes']) for b in d['on_hold']]" "$DRY")" = "[('$BC', 1)]" ] && [ "$(js "d['on_hold_total']" "$DRY")" = 1 ] \
  && ok "dry run: business C is on legal hold, listed apart and not in the total (PRV-4)" || bad "dry run hold: $DRY"
leak=0; for s in "$A_E1" "$A_E2" "$B_E" "$C_E" "$R_A_E1" "$R_B_E" "$R_C_E" "Note one" "Note two" "Note for B" "Held note" "Erased"; do [[ "$DRY" == *"$s"* ]] && leak=1; done
[ $leak = 0 ] && [ "$(js "sorted(d.keys())" "$DRY")" = "['businesses', 'confirmation', 'on_hold', 'on_hold_total', 'total']" ] \
  && ok "dry run returns no note words, no customer or request identifiers" || bad "dry run leaks: $DRY"
CONF=$(js "d['confirmation']" "$DRY"); [[ "$CONF" =~ ^CLEAR\ 3\ [0-9a-f]{16}$ ]] && ok "dry run gives the confirmation to type: $CONF" || bad "confirmation: $CONF"
[ "$(q "select count(*) || ':' || bool_and(user_id = '$ZO' and business_id is null and new_data = '{\"notes\": 3, \"businesses\": 2, \"on_hold_notes\": 1}'::jsonb)
  from public.audit_logs where action = 'privacy.erased_notes_dry_run'")" = "1:true" ] && ok "the dry run is audited once, counts only (TEN-6)" || bad "dry run audit"
[ "$(notes)" = "$NOTES_BEFORE" ] && ok "the dry run changes nothing" || bad "dry run changed notes"

# wrong and stale confirmations are refused and change nothing
for c in "CLEAR 3" "CLEAR 2 ${CONF##* }" "clear 3 ${CONF##* }" "" "CLEAR 3 000000000000"; do
  r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$c');"); [ "$r" = "ERR:CONFIRM_MISMATCH" ] || bad "confirmation '$c': $r"
done
r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear(null);"); [ "$r" = "ERR:CONFIRM_MISMATCH" ] || bad "null confirmation: $r"
[ "$(notes)" = "$NOTES_BEFORE" ] && [ "$(q "select count(*) from public.audit_logs where action = 'privacy.erased_notes_cleared'")" = 0 ] \
  && ok "wrong confirmations (6) are refused, nothing changes" || bad "wrong confirmation changed something"
# the set changes after the dry run (one more erased note): the old confirmation no longer matches
q "update public.customer_requests set resolution_note = 'Note added after the dry run' where id = '$R_A_E1_NULL'" > /dev/null
r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$CONF');")
[ "$r" = "ERR:CONFIRM_MISMATCH" ] && [ "$(q "select count(*) from public.customer_requests where resolution_note = '[removed]'")" = 1 ] \
  && ok "a stale confirmation (the set changed since the dry run) is refused" || bad "stale: $r"
q "update public.customer_requests set resolution_note = null where id = '$R_A_E1_NULL'" > /dev/null
# CodeRabbit #231: the confirmation binds the rows and their words, not only the counts
clear_conf() { as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$CONF');"; }
q "update public.customer_requests set resolution_note = null where id = '$R_A_E2';
   update public.customer_requests set resolution_note = 'Swapped in after the dry run' where id = '$R_A_E1_NULL'" > /dev/null
r=$(clear_conf); [ "$r" = "ERR:CONFIRM_MISMATCH" ] && [ "$(q "select count(*) from public.customer_requests where resolution_note = '[removed]'")" = 1 ] \
  && ok "a count preserving swap (one note gone, another newly eligible in the same business) is refused" || bad "swap: $r"
q "update public.customer_requests set resolution_note = 'Note two for A' where id = '$R_A_E2';
   update public.customer_requests set resolution_note = null where id = '$R_A_E1_NULL'" > /dev/null
q "update public.customer_requests set resolution_note = 'Note two for A, edited' where id = '$R_A_E2'" > /dev/null
r=$(clear_conf); [ "$r" = "ERR:CONFIRM_MISMATCH" ] && [ "$(q "select resolution_note from public.customer_requests where id = '$R_A_E2'")" = "Note two for A, edited" ] \
  && ok "a note whose words changed after the dry run (same row, same count) is refused" || bad "text change: $r"
q "update public.customer_requests set resolution_note = 'Note two for A' where id = '$R_A_E2'" > /dev/null
[ "$(notes)" = "$NOTES_BEFORE" ] && [ "$(others)" = "$OTHERS_BEFORE" ] || bad "restore after the refused swaps"

# the backup query written in the file's header, run exactly as written (to a temporary file, synthetic data only):
# its rows are exactly what the clean up will overwrite, and it carries the dry run's confirmation
BK=$(mktemp -d); BQ=$(grep -m1 '^--   \\copy ' "$F" | sed -e 's/^--   //' -e "s|'erased_notes_backup.csv'|'$BK/backup.csv'|")
if [ -n "$BQ" ] && "${P[@]}" -c "$BQ" > /dev/null 2>&1; then
  v=$(python3 -I - "$BK/backup.csv" "$CONF" <<'PY'
import csv, hashlib, sys
rows = list(csv.DictReader(open(sys.argv[1])))
md5 = lambda t: hashlib.md5(t.encode()).hexdigest()
ok = all(md5(r['resolution_note']) == r['note_md5'] for r in rows)
fp = md5(','.join(r['id'] + ':' + r['business_id'] + ':' + r['note_md5'] for r in sorted(rows, key=lambda r: r['id'])))[:16]
conf = 'CLEAR %d %s' % (len(rows), fp)
print('%d:%s:%s:%s' % (len(rows), ok, conf == sys.argv[2], all(r['confirmation'] == sys.argv[2] for r in rows)))
PY
)
  [ "$v" = "3:True:True:True" ] && ok "the documented backup holds exactly the 3 rows to clear, and recomputes to the dry run's confirmation" || bad "backup check: $v"
else bad "the backup query in the header did not run: $BQ"; fi
rm -rf "$BK"

# the clean up
r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$CONF');")
[ "$(js "d['cleared']" "$r")" = 3 ] && ok "clears 3 notes with the dry run's confirmation" || bad "clear: $r"
[ "$(notes)" = "[removed]|<null>|[removed]|[removed]|Keep this A note|[removed]|Keep this B note|Held note for C|Written after the erasure" ] \
  && ok "only erased customers' notes are cleared; other customers, the mismatched marker, the held business and the later request are untouched" \
  || bad "notes after: $(notes)"
[ "$(others)" = "$OTHERS_BEFORE" ] && ok "no other column changes (status, links, times)" || bad "other columns changed"
[ "$(q "select string_agg(business_id || '=' || (user_id = '$ZO') || ':' || entity_type || ':' || (entity_id = business_id) || ':' || coalesce(old_data::text, '<null>') || ':' || new_data::text, ',' order by business_id)
  from public.audit_logs where action = 'privacy.erased_notes_cleared'")" = "$(python3 -I -c "
r = sorted([('$BA', 2), ('$BB', 1)]); print(','.join(b + '=true:business:true:<null>:{\"field\": \"customer_requests.resolution_note\", \"cleared\": ' + str(n) + '}' for b, n in r))")" ] \
  && ok "one audit record per business: field name and count only (DB-13)" || bad "audit: $(q "select business_id, new_data from public.audit_logs where action = 'privacy.erased_notes_cleared'")"
[ "$(q "select count(*) from public.audit_logs where action like 'privacy.erased_notes%' and (coalesce(new_data::text, '') ~* 'note (one|two|for)' or coalesce(old_data::text, '') <> '')")" = 0 ] \
  && ok "no note words in the audit" || bad "audit holds note words"

# a second run is a no op
AUD1=$(AUD)
r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$CONF');")
[ "$(js "d['cleared']" "$r")" = 0 ] && [ "$(AUD)" = "$AUD1" ] && [ "$(others)" = "$OTHERS_BEFORE" ] && ok "a second run clears nothing and writes nothing" || bad "second run: $r"
DRY2=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_dry_run();")
[ "$(js "(d['total'], d['businesses'], d['on_hold_total'])" "$DRY2")" = "(0, [], 1)" ] && ok "a new dry run finds nothing left to clear (business C still held)" || bad "dry run 2: $DRY2"
# after the hold is released, business C's note is cleared by a new dry run and confirmation
q "update public.legal_holds set released_at = now(), released_by = '$ZO', release_reason = 'Synthetic release' where business_id = '$BC'" > /dev/null
CONF3=$(js "d['confirmation']" "$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_dry_run();")")
r=$(as_user $ZO "raise notice 'R=%', public.zella_admin_erased_notes_clear('$CONF3');")
[ "$(js "d['cleared']" "$r")" = 1 ] && [ "$(q "select resolution_note from public.customer_requests where id = '$R_C_E'")" = "[removed]" ] \
  && ok "after the hold is released, business C's note is cleared with a fresh confirmation" || bad "after release: $r"

if ! zown_now; then
# rollback (DB-4): drops only the new functions; data stays as it is (the clear can't be undone)
NOTES_AFTER=$(notes)
out=$(apply "$RB") && [ "$(ours)" = 0 ] && [ "$(fp)" = "$before" ] && ok "rollback leaves every public function exactly as before the file" || bad "rollback: $out"
out=$(apply "$RB") && [ "$(fp)" = "$before" ] && ok "rollback runs twice" || bad "second rollback: $out"
[ "$(notes)" = "$NOTES_AFTER" ] && ok "rollback changes no data" || bad "rollback changed data"
out=$(apply "$F") && [ "$(ours)" = 4 ] && ok "applies again after the rollback" || bad "re-apply: $out"
fi
finish
