#!/usr/bin/env bash
# sql/zella_mfa_policy_gap_2.sql on an ISOLATED copy of production's structure plus every pending file before it, never
# production (QA-1). Made up people, businesses and chats only (SEC-4). Exits 1 on any failure.
#   BEFORE=1   runs only the behaviour checks, without the file: the red run (it must fail)
# Checks: apply, apply again, exact rollback, twice, drift and version refusals; on the four tables signed in people have
# a grant on: a person who set up two step sign in and an admin are refused without the code and allowed with it, a person
# with none is unaffected (it stays optional), other people's and other businesses' rows stay hidden, nobody can write;
# every screen's own function gives the same answer before and after, and the server's; the guard
# (tests/mfa_policy_gap/guard.sh) passes on the result and goes red on planted tables.
# The reads set the role and claims in SQL, which is the same row security Realtime applies; no real Realtime server is run.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_mfa_policy_gap_2   # applied (sql/MANIFEST): the state just before it, then production now
DB=zmfagap2_$$_$RANDOM; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmfagap2_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL could not build $DB"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -XqtA -v ON_ERROR_STOP=1 -d "$DB")
MIG="$REPO/sql/zella_mfa_policy_gap_2.sql"; RB="$REPO/sql/rollback/zella_mfa_policy_gap_2_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${P[@]}" -c "$1"; }
err() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+):.*$/\1/'; }
finish() { echo "passed $passes, failed $fails"; [ "$fails" = 0 ] && ZCLAIM_STATUS=0 || ZCLAIM_STATUS=1; exit "$ZCLAIM_STATUS"; }
if ! grep -qE '^zella_mfa_policy_gap_2( |$)' "$REPO/sql/MANIFEST"; then
  for f in $(cd "$REPO" && node scripts/deploy_order.mjs | grep -v ' skip:' | sed '/^zella_mfa_policy_gap_2$/,$d'); do
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "prerequisite $f"; finish; }
  done
fi
# every policy, with its comment, and every table's row security and grants
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select format('%s %s %s %s %s %s %s [%s]', p.tablename, p.policyname, p.permissive, p.roles, p.cmd, p.qual, p.with_check, obj_description(o.oid, 'pg_policy')) x
   from pg_policies p join pg_policy o on o.polname = p.policyname and o.polrelid = format('%I.%I', p.schemaname, p.tablename)::regclass where p.schemaname = 'public'
 union all select format('%s %s %s %s', relname, relrowsecurity, relforcerowsecurity, relacl) from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r', 'p')) t"

# ---------- people: all made up ----------
u() { echo "e8000000-0000-0000-0000-0000000000$1"; }
E=$(u 01)   # owner of B1, two step sign in set up
N=$(u 02)   # owner of B2, none set up (only started)
X=$(u 03)   # owner of B3, another business, none
S=$(u 05)   # applicant: only a sign-up and a chat, no business yet, no authenticator, signed in with an emailed code
A=$(u 04)   # Zella Voice admin, none set up yet: an admin always needs the code
q "insert into auth.users (id, email, email_confirmed_at, invited_at) select x, 'gap2-' || right(x::text, 1) || '@example.com', now(), now() from unnest(array['$E','$N','$X','$A','$S']::uuid[]) x;
   insert into public.profiles (id) select x from unnest(array['$E','$N','$X','$A','$S']::uuid[]) x on conflict do nothing;
   insert into auth.mfa_factors (user_id, status) values ('$E', 'verified'), ('$N', 'unverified');
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'support.manage'), ('support_admin', 'businesses.view') on conflict do nothing;
   insert into public.platform_admins (user_id, role, is_active) values ('$A', 'support_admin', true);" > /dev/null || { bad "people"; finish; }
# sign-up and its help chat open, in this copy only
q "insert into public.platform_settings (key, value) values ('self_signup_live', 'true'), ('support_chat_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null || { bad "open sign-up"; finish; }
i=0; for p in "$E" "$N" "$X"; do i=$((i + 1)); B=$(u b$i)
  q "insert into public.businesses (id, name) values ('$B', 'Gap Two $i');
     insert into public.business_members (business_id, user_id, role, status) values ('$B', '$p', 'owner', 'active');
     insert into public.signup_applications (user_id, business_id) values ('$p', '$B');
     insert into public.support_chats (id, user_id) values ('$(u c$i)', '$p');
     insert into public.support_chat_messages (chat_id, sender_kind, body) values ('$(u c$i)', 'customer', 'hello $i');
     insert into public.support_chat_messages (chat_id, sender_kind, body, internal) values ('$(u c$i)', 'team', 'team only $i', true);
     insert into public.plans (id, name, slug) values ('$(u d$i)', 'Gap $i', 'gap-$i');
     insert into public.subscriptions (id, business_id, plan_id, status) values ('$(u e$i)', '$B', '$(u d$i)', 'active');
     insert into public.renewal_checkouts (id, business_id, subscription_id, kind, tier, billing_interval, amount_minor, plan_amount_minor, period_start, period_end, idempotency_key, consent_sha256)
       values ('$(u f$i)', '$B', '$(u e$i)', 'renew_early', 'nova', 'monthly', 100, 100, now(), now() + interval '1 month', 'gap2-key-$i', repeat('a', 64));" > /dev/null || { bad "fixture for business $i"; finish; }
done
q "insert into public.signup_applications (user_id) values ('$S');
   insert into public.support_chats (id, user_id) values ('$(u c5)', '$S');
   insert into public.support_chat_messages (chat_id, sender_kind, body) values ('$(u c5)', 'customer', 'applicant');
   insert into public.support_chat_messages (chat_id, sender_kind, body, internal) values ('$(u c5)', 'team', 'team only 5', true);" > /dev/null || { bad "applicant"; finish; }
# one scalar query as a signed in person: as <user> <aal> <sql>; prints the answer or ERR:<message>. Always rolled back
as() {
  printf '%s\n' "begin;" "select set_config('request.jwt.claims', json_build_object('sub', :'who', 'role', 'authenticated', 'aal', :'aal')::text, true) \\gset" "set local role authenticated;" "$3;" "rollback;" |
    "${P[@]}" -v who="$1" -v aal="$2" -f - 2>&1 | sed -E 's/^.*ERROR: +/ERR:/' | head -1
}
ALL="select concat_ws(' ', (select count(*) from public.support_chats), (select count(*) from public.support_chat_messages), (select count(*) from public.signup_applications), (select count(*) from public.renewal_checkouts))"
# what each screen asks for, through its own function
screens() {
  local w
  as "$S" aal1 "select 'applicant signup ' || public.zella_signup_status()::text"; as "$S" aal1 "select 'applicant chat ' || public.zella_support_chat_mine()::text"
  for w in "$N aal1" "$E aal2"; do set -- $w; local b=b2 f=f2; [ "$1" = "$E" ] && b=b1 f=f1
    as "$1" "$2" "select 'signup ' || public.zella_signup_status()::text"; as "$1" "$2" "select 'chat ' || public.zella_support_chat_mine()::text"
    as "$1" "$2" "select 'renewal ' || public.zella_owner_renewal_checkout_status('$(u $b)', '$(u $f)')::text"
    as "$1" "$2" "select 'send ' || (public.zella_support_chat_send('are you open?') is not null)"
  done
  as "$A" aal2 "select 'admin chats ' || public.zella_admin_support_chats('all', null, 100)::text"
  as "$A" aal2 "select 'admin chat ' || public.zella_admin_support_chat_get('$(u c2)')::text"
  as "$A" aal2 "select 'admin signups ' || public.zella_admin_signups()::text"
  "${P[@]}" -c "begin" -c "set local role service_role" -c "select 'claim ' || (public.zella_support_assistant_claim('$(u c3)') is not null)" -c "rollback" 2>&1 | grep -v '^$' | sed 's/^/server /'
}
SCREENS=$(screens)
is "the screens' functions answer $(zown_now || echo "before the file ")(nothing to compare otherwise)" "$(grep -cE 'ERR:|ERROR' <<< "$SCREENS")/$(wc -l <<< "$SCREENS")" "0/14"

if [ -z "${BEFORE:-}" ] && ! zown_now; then
  S0=$(q "$SNAP")
  "${P[@]}" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$MIG" 2>&1 | grep -m1 ERROR)"; finish; }
  S1=$(q "$SNAP")
  "${P[@]}" -f "$MIG" > /dev/null 2>&1; is "applies again, changing nothing" "$(q "$SNAP")" "$S1"
  is "adds exactly 31 policies, all the pattern the other tables have" "$(q "select count(*) || ' ' || count(*) filter (where p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}' and p.with_check = p.qual
     and p.qual = (select c.qual from pg_policies c where c.tablename = 'customers' and c.policyname = 'zella_mfa_required')) from pg_policies p join pg_policy o on o.polname = p.policyname and o.polrelid = format('%I.%I', p.schemaname, p.tablename)::regclass
     where p.schemaname = 'public' and obj_description(o.oid, 'pg_policy') like 'zella_mfa_policy_gap_2:%'")" "31 31"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback is exact (every policy, comment, grant and row security flag)" "$(q "$SNAP")" "$S0"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "rolls back twice" "$(q "$SNAP")" "$S0"
  is "the rollback puts the gap back, so the guard sees it again" "$("$REPO/tests/mfa_policy_gap/guard.sh" --db "$DB" | grep -c 'can reach it')" 4
  # another pending file rewrites the table's own read rule (sql/zella_renewal_checkouts_policy_initplan.sql): this file and
  # its rollback don't depend on that rule's text, whichever goes first
  RULE=$(q "select qual from pg_policies where tablename = 'renewal_checkouts' and policyname = 'renewal_checkouts_owner_read'")
  NEWRULE="exists (select 1 from public.business_members m where m.business_id = renewal_checkouts.business_id and m.user_id = (select auth.uid()) and m.role = 'owner' and m.status = 'active')"
  q "alter policy renewal_checkouts_owner_read on public.renewal_checkouts using ($NEWRULE)" > /dev/null; SR=$(q "$SNAP")
  "${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(q "$SNAP")" != "$SR" ] && "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the read rule rewritten before this file: applies, and rolls back to that state exactly" "$(q "$SNAP")" "$SR"
  q "alter policy renewal_checkouts_owner_read on public.renewal_checkouts using ($RULE)" > /dev/null
  "${P[@]}" -f "$MIG" > /dev/null 2>&1; q "alter policy renewal_checkouts_owner_read on public.renewal_checkouts using ($NEWRULE)" > /dev/null
  "${P[@]}" -f "$MIG" > /dev/null 2>&1 && "${P[@]}" -f "$RB" > /dev/null 2>&1; is "rewritten after this file: applies again, and rolls back keeping the new rule" "$(q "$SNAP")" "$SR"
  q "alter policy renewal_checkouts_owner_read on public.renewal_checkouts using ($RULE)" > /dev/null
  is "the rule is back as it was" "$(q "$SNAP")" "$S0"
  # a policy that was there before the file is kept by both
  q "create policy zella_mfa_required on public.call_costs as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))" > /dev/null; SP=$(q "$SNAP")
  "${P[@]}" -f "$MIG" > /dev/null 2>&1; "${P[@]}" -f "$RB" > /dev/null 2>&1; is "a policy that was already there is skipped, and kept by the rollback" "$(q "$SNAP")" "$SP"
  q "alter policy zella_mfa_required on public.call_costs using (true)" > /dev/null
  is "an existing policy of another form stops the file" "$("${P[@]}" -f "$MIG" 2>&1 | err)" VERSION_MISMATCH
  q "drop policy zella_mfa_required on public.call_costs" > /dev/null
  q "alter function public.zella_mfa_satisfied() cost 7" > /dev/null
  is "a changed zella_mfa_satisfied stops the file" "$("${P[@]}" -f "$MIG" 2>&1 | err)" VERSION_MISMATCH
  is "and the rollback" "$("${P[@]}" -f "$RB" 2>&1 | err)" VERSION_MISMATCH
  q "alter function public.zella_mfa_satisfied() cost 100" > /dev/null
  q "alter table public.irs_ein_prefixes disable row level security" > /dev/null
  is "a listed table without row security stops the file" "$("${P[@]}" -f "$MIG" 2>&1 | err)" VERSION_MISMATCH
  q "alter table public.irs_ein_prefixes enable row level security" > /dev/null
  is "refused outside read committed" "$( (echo 'set default_transaction_isolation = "repeatable read";'; cat "$MIG") | "${P[@]}" 2>&1 | err)" ISOLATION_REQUIRED
  is "the refusals changed nothing" "$(q "$SNAP")" "$S0"
  "${P[@]}" -f "$MIG" > /dev/null 2>&1
  q "alter policy zella_mfa_required on public.support_chats using (true)" > /dev/null
  is "drift: the rollback refuses a policy changed since" "$("${P[@]}" -f "$RB" 2>&1 | err)" DRIFT
  q "alter policy zella_mfa_required on public.support_chats using ((select public.zella_mfa_satisfied()))" > /dev/null
  is "the state for the checks below is the file's own" "$(q "$SNAP")" "$S1"
fi

# ---------- who can read ("chats messages signups renewals") ----------
is "an owner with two step sign in set up, WITHOUT the code: refused on all four (before, only renewals were shielded, through business_members)" "$(as "$E" aal1 "$ALL")" "0 0 0 0"
is "the same owner WITH the code: their own rows, not the team's notes" "$(as "$E" aal2 "$ALL")" "1 1 1 1"
is "an owner with no authenticator gets in as today: two step sign in stays optional" "$(as "$N" aal1 "$ALL")" "1 1 1 1"
is "a Zella Voice admin WITHOUT the code: refused on all four" "$(as "$A" aal1 "$ALL")" "0 0 0 0"
is "WITHOUT the code the admin can't read the team's notes" "$(as "$A" aal1 "select count(*) from public.support_chat_messages where internal")" 0
is "a Zella Voice admin WITH the code: every chat, the team's notes, every signup; renewals are the owner's only" "$(as "$A" aal2 "$ALL")" "4 8 4 0"
is "an applicant with no authenticator reads their own chat, message and application" "$(as "$S" aal1 "$ALL")" "1 1 1 0"
for who in "$E aal2" "$N aal1" "$X aal1" "$S aal1"; do set -- $who
  is "other people's and businesses' rows stay hidden (${1: -1}, $2)" "$(as "$1" "$2" "select (select count(*) from public.support_chats where user_id <> '$1') + (select count(*) from public.support_chat_messages where internal or chat_id not in (select id from public.support_chats where user_id = '$1'))
    + (select count(*) from public.signup_applications where user_id <> '$1') + (select count(*) from public.renewal_checkouts c where not exists (select 1 from public.business_members m where m.business_id = c.business_id and m.user_id = '$1'))")" 0
done

# ---------- the help chat's live updates (web/src/signup/HelpChat.jsx) ----------
# For each change Realtime asks, as the subscriber's role and claims, whether that one row, found by its key, is visible,
# and sends only columns the role may read. These run that same question. Only the real Realtime service can prove the
# rest: the socket, that it asks this way in its deployed version, and that the row arrives.
row() { as "$1" "$2" "select count(*) from public.$3 where id = '$4'"; }
MSG=$(q "select id from public.support_chat_messages where chat_id = '$(u c5)' and not internal"); NOTE=$(q "select id from public.support_chat_messages where chat_id = '$(u c5)' and internal")
is "live updates, row check: the applicant gets their own message and chat status, never the team's note" "$(row "$S" aal1 support_chat_messages "$MSG")$(row "$S" aal1 support_chats "$(u c5)")$(row "$S" aal1 support_chat_messages "$NOTE")" 110
is "live updates, row check: an admin WITHOUT the code gets none of them" "$(row "$A" aal1 support_chat_messages "$MSG")$(row "$A" aal1 support_chats "$(u c5)")$(row "$A" aal1 support_chat_messages "$NOTE")" 000
is "live updates, row check: an admin WITH the code gets all three" "$(row "$A" aal2 support_chat_messages "$MSG")$(row "$A" aal2 support_chats "$(u c5)")$(row "$A" aal2 support_chat_messages "$NOTE")" 111
is "live updates, row check: another owner gets none of them" "$(row "$X" aal1 support_chat_messages "$MSG")$(row "$X" aal1 support_chats "$(u c5)")$(row "$X" aal1 support_chat_messages "$NOTE")" 000
is "live updates: the columns the screen filters on and shows can be read" "$(q "select bool_and(has_column_privilege('authenticated', format('public.%I', t), c, 'select')) from (values ('support_chats', 'id'), ('support_chat_messages', 'id'), ('support_chat_messages', 'chat_id'), ('support_chat_messages', 'internal'), ('support_chat_messages', 'body'), ('support_chat_messages', 'seq')) v(t, c)")" t
for t in support_chats support_chat_messages signup_applications renewal_checkouts; do
  is "nobody signed in can write $t, code or not" "$(as "$E" aal2 "delete from public.$t")" "ERR:permission denied for table $t"
done
is "every screen's function answers exactly as before (sign-up, help chat, renewal, admin chats and signups, server)" "$(screens | md5sum)" "$(md5sum <<< "$SCREENS")"

# ---------- the guard ----------
G="$REPO/tests/mfa_policy_gap/guard.sh"
if [ -z "${BEFORE:-}" ]; then "$G" --db "$DB" > /dev/null && ok "guard: passes on the result" || bad "guard: $("$G" --db "$DB" | head -3)"; fi
plant() { # what, sql, undo, expected words
  q "$2" > /dev/null || { bad "plant $1"; return; }
  local out rc; out=$("$G" --db "$DB"); rc=$?
  [ $rc = 1 ] && grep -qE "^FAIL guard: $4" <<< "$out" && ok "guard goes red on $1" || bad "guard missed $1 (exit $rc)"
  q "$3" > /dev/null
}
RLS="create table public.zt_plant (id int); alter table public.zt_plant enable row level security;"
RD="signed in people or visitors can reach it without the two step policy"
OKP="as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))"
plant "a new table signed in people can read" "$RLS grant select on public.zt_plant to authenticated" "drop table public.zt_plant" "zt_plant: $RD"
plant "a new table visitors can read" "$RLS grant select on public.zt_plant to anon" "drop table public.zt_plant" "zt_plant: $RD"
plant "a grant to everyone (PUBLIC)" "$RLS grant select on public.zt_plant to public" "drop table public.zt_plant" "zt_plant: $RD"
for g in truncate references trigger "references (id)"; do
  plant "a $g grant only" "$RLS grant $g on public.zt_plant to authenticated" "drop table public.zt_plant" "zt_plant: $RD"
done
plant "a grant on one column only" "$RLS grant select (id) on public.zt_plant to authenticated" "drop table public.zt_plant" "zt_plant: $RD"
plant "a policy of that name that lets everyone through" "$RLS grant select on public.zt_plant to authenticated; create policy zella_mfa_required on public.zt_plant as restrictive for all to authenticated using (true) with check (true)" "drop table public.zt_plant" "zt_plant: $RD"
plant "a policy of that name that is permissive" "$RLS grant select on public.zt_plant to authenticated; create policy zella_mfa_required on public.zt_plant using ((select public.zella_mfa_satisfied()))" "drop table public.zt_plant" "zt_plant: $RD"
plant "a readable table with row security off" "$RLS grant select on public.zt_plant to authenticated; create policy zella_mfa_required on public.zt_plant $OKP; alter table public.zt_plant disable row level security" "drop table public.zt_plant" "zt_plant: signed in people or visitors can reach it and row security is off"
plant "a new server only table" "$RLS" "drop table public.zt_plant" "zt_plant: server only"
plant "a table with a policy of its own but not the two step one, nobody granted" "$RLS create policy zt_own on public.zt_plant for select to authenticated using (true)" "drop table public.zt_plant" "zt_plant: it has a policy, but not the two step one"
plant "the same with row security off" "$RLS create policy zt_own on public.zt_plant for select to authenticated using (true); alter table public.zt_plant disable row level security" "drop table public.zt_plant" "zt_plant: it has a policy, but not the two step one"
# the allow list: a reason excuses a server only table, never one people can reach; no reason or a stale line is refused
LIST=$(mktemp); q "$RLS" > /dev/null
glist() { ZMFA_ALLOW=$LIST "$G" --db "$DB"; echo "exit $?"; }
echo "zt_plant|made up here: written and read by the server only" > "$LIST"
out=$(glist); ! grep -q zt_plant <<< "$out" && ok "allow list: a server only table with a reason is excused" || bad "allow list: excuse not honoured"
q "grant select on public.zt_plant to authenticated" > /dev/null
out=$(glist); grep -q "^FAIL guard: zt_plant: $RD" <<< "$out" && grep -q "^exit 1" <<< "$out" && ok "allow list: a table people can reach is never excused" || bad "allow list: excused a reachable table"
echo "zt_plant|because" > "$LIST"; out=$(glist); grep -q "without a table and a real reason" <<< "$out" && grep -q "^exit 1" <<< "$out" && ok "allow list: a line without a real reason is refused" || bad "allow list: no reason accepted"
echo "customers|made up here: a table that has the policy already" > "$LIST"; out=$(glist); grep -q "^FAIL guard: customers: on the allow list" <<< "$out" && grep -q "^exit 1" <<< "$out" && ok "allow list: a stale line is refused" || bad "allow list: stale line accepted"
q "drop table public.zt_plant" > /dev/null; rm -f "$LIST"
is "the allow list in the repository is empty" "$(grep -cvE '^(#|$)' "$REPO/tests/mfa_policy_gap/allow.txt")" 0
PART=$(q "select c.relname from pg_class c where c.relispartition and c.relkind = 'r' and c.relnamespace = 'public'::regnamespace order by 1 limit 1")
plant "a partition given a grant of its own" "grant select on public.$PART to authenticated" "revoke select on public.$PART from authenticated" "$PART: a partition with a grant"
if [ -z "${BEFORE:-}" ]; then "$G" --db "$DB" > /dev/null && ok "guard: green again once the planted tables are gone" || bad "guard still red"; fi
finish
