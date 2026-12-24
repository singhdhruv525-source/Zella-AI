#!/usr/bin/env bash
# sql/zella_sms_stop_line.sql (owner decision D-245) on ISOLATED copies of production's database (tests/lib/build_live.sh),
# never production (QA-1). Made up data (SEC-4); nothing is sent (NN-3). Checks:
#   - the behavior file (behavior.sql) fails on production as it is and passes after the file;
#   - read committed only; applies twice; grants and owners of the eight edited functions unchanged; the new functions callable
#     by nobody but the database owner; the new table server only;
#   - two inbox replies at the same moment to one number both carry the line (the day counts only once one is sent);
#     a sent reply with the line lets the next skip it; an unconfirmed one doesn't;
#   - drift stops the file and the rollback; the rollback refuses a drifted, missing or mixed state, changing nothing;
#   - the rollback restores production's structure exactly, twice; the finding is back; the file applies again;
#   - the shared keyed hash (sql/zella_contact_key.sql, owner D-249): this file refuses without it or with another
#     version; it applies twice; it refuses an existing helper that isn't its own; its rollback refuses while a function
#     still calls it, keeps one it found, and drops one it made, exactly;
#   - zella_prepare_sms's contact window and texting sender versions: apply, behavior, exact rollback;
#   - the failed payment stop (#676) in either order: its list keeps its rows and this table's, and the rollback removes
#     only this file's row; a list that was there before survives, list and row (on the state before this file only:
#     a base that already has the list is reported, never tested as something else);
#   - today's production (the full manifest): the behavior passes, and the rollback refuses (ROLLBACK_DRIFT, later files'
#     versions), changing nothing, with this file's payment stop row as it made it.
#   ZTEST_DB (default zsst_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/sms_stop_line"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zsst_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_sms_stop_line.sql"; R="$REPO/sql/rollback/zella_sms_stop_line_rollback.sql"
H="$REPO/sql/zella_contact_key.sql"; HR="$REPO/sql/rollback/zella_contact_key_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
# the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists
# #678, #725, the key helper and this file as applied (7 Dec 2026): this suite applies the helper and this file itself,
# and its chains with the contact window and texting sender files, which refuse on top of #678 and #725 until their
# rebuilds land (D-258). The check on today's production (the full manifest) is at the end
fresh() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1; made+=("$1"); "$REPO/tests/lib/build_live.sh" "$1" --until zella_message_caller_match > /dev/null || { bad "build $1"; return 1; }; }
chain() { local d=$1; shift; for f in "$@"; do e=$(err "$d" "$f"); [ -z "$e" ] || { echo "$(basename "$f"):$e"; return; }; done; }
FNS="'public.zella_save_template(uuid,text,text,text,text,text)'::regprocedure, 'public.zella_admin_template_save(uuid,text,text,text)'::regprocedure,
     'public.zella_admin_template_create(text,text,uuid,text,text,text,text)'::regprocedure, 'public.zella_inbox_reply(uuid,text,text)'::regprocedure,
     'public.zella_resolve_template(uuid,text,text,text)'::regprocedure, 'public.zella_preview_template(uuid,text,text,jsonb)'::regprocedure,
     'public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure, 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'::regprocedure"
acl="select string_agg(p.proname || ':' || coalesce(p.proacl::text, '') || ':' || p.proowner::regrole::text, ',' order by p.proname) from pg_proc p where p.oid in ($FNS)"

fresh "$DB" || exit 1
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
case "$(behavior "$DB")" in *ERROR*|*FAILED*) ok "the behavior fails on production as it is (no exact stop line rule)";; *) bad "the behavior didn't fail without the file";; esac
# the day key needs the shared keyed hash (owner D-249): without it this file stops, changing nothing
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$before" ] && ok "without sql/zella_contact_key.sql this file stops (VERSION_MISMATCH), changing nothing" || bad "file without the helper: $(err "$DB" "$M")"
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$H" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "the helper file refuses outside read committed, changing nothing" || bad "helper isolation guard"
[ "$(err "$DB" "$H")" = "" ] && ok "the helper file applies on production's state" || bad "helper apply: $("${P[@]}" -d "$DB" -f "$H" 2>&1 | grep -m1 ERROR)"
before_h=$(fp "$DB")
[ "$(err "$DB" "$H")" = "" ] && [ "$(fp "$DB")" = "$before_h" ] && [ "$(q "$DB" "select count(*) from public.zella_function_archive where migration = 'zella_contact_key'")" = 1 ] \
  && ok "the helper file applies twice; the second run changes nothing" || bad "helper second apply"
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before_h" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && ok "grants and owners of the eight edited functions unchanged" || bad "grants changed"
[ "$(q "$DB" "select bool_or(has_function_privilege(r, f, 'execute')) or bool_or(has_table_privilege(r, 'public.zella_sms_stop_line_days', 'select'))
        from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['public.zella_sms_has_stop_line(text,text)', 'public.zella_sms_stop_line(text)', 'public.zella_sms_fit(text)', 'public.zella_sms_stop_last(text)', 'public.zella_sms_stop_line_at(text,text)', 'public.zella_sms_add_stop_line(text,text)', 'public.zella_sms_code_before_stop(text)', 'public.zella_sms_stop_line_key(uuid,text)', 'public.zella_sms_stop_line_release_trg()', 'public.zella_sms_finish(text,boolean)', 'public.zella_template_unfilled(text)', 'public.zella_sms_log_body(text)', 'public.zella_contact_key(uuid,text)']) f")" = f ] \
  && [ "$(q "$DB" "select relrowsecurity from pg_class where oid = 'public.zella_sms_stop_line_days'::regclass")" = t ] \
  && ok "the new functions and table are server only" || bad "new grants"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
# the fitted text CodeAnt asked to see (P1 on #727), printed on every run
"${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep '^fit output' | sed 's/^/NOTE /'

# inbox replies to one number, in two sessions (the day's row decides who reserves it, race-free). The day key's secret
# is an obviously fake value (SEC-4), removed after
Z=05710000-0000-0000-0000-0000000000
q "$DB" "insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key')" > /dev/null
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${Z}a1', 'Race', 'UTC', true, 'active');
  insert into auth.users (id, email, email_confirmed_at) values ('${Z}e1', 'owner@stoprace.test', now());
  insert into public.profiles (id) values ('${Z}e1') on conflict do nothing;
  insert into public.business_members (business_id, user_id, role, status) values ('${Z}a1', '${Z}e1', 'owner', 'active');
  insert into public.customers (id, business_id, first_name, phone) values ('${Z}c1', '${Z}a1', 'Ana', '+15555550799');
  insert into public.conversations (id, business_id, channel, customer_id) values ('${Z}d1', '${Z}a1', 'sms', '${Z}c1')" > /dev/null
rep() { echo "select set_config('request.jwt.claims', '{\"sub\":\"${Z}e1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); set local role authenticated; select public.zella_inbox_reply('${Z}d1', '$1');"; }
# a day counts as "line given" only once a reply with the line reached sent or delivered (the coordinator's ruling on
# #727, COM-7, NN-8). Two sessions: A reserves the day and holds its transaction; B, at the same moment, waits on the
# day's row; both are queued with the line, and the row names A
sent_count() { q "$DB" "select count(*) filter (where message_body like '%Reply STOP to opt out.') || ':' || count(*) from public.sms_messages where conversation_id = '${Z}d1'"; }
upd() { q "$DB" "select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '${Z}d1' and message_body like '$1%'), '$2', null, null)" > /dev/null; }
( "${P[@]}" -d "$DB" -c "begin" -c "$(rep 'First at once')" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) & h=$!
sleep 0.5
"${P[@]}" -d "$DB" -c "begin" -c "$(rep 'Second at once')" -c "commit" > /dev/null 2>&1
wait $h
[ "$(sent_count)" = "2:2" ] && [ "$(q "$DB" "select count(*) || ':' || bool_and(m.message_body like 'First at once%') || ':' || bool_and(d.confirmed_at is null) from public.zella_sms_stop_line_days d join public.sms_messages m on m.id = d.message_id where d.business_id = '${Z}a1'")" = "1:true:true" ] \
  && ok "two inbox replies at the same moment: both carry the line; the day's one row names the first, unconfirmed" || bad "reply race: $(q "$DB" "select string_agg(message_body, ' | ') from public.sms_messages where conversation_id = '${Z}d1'")"
# A (with the line) then fails: B, queued at the same time, already carries the line, and the day is free again
upd 'First at once' failed
[ "$(q "$DB" "select count(*) from public.sms_messages where conversation_id = '${Z}d1' and message_body like 'Second at once%Reply STOP to opt out.'")" = 1 ] \
  && [ "$(q "$DB" "select count(*) from public.zella_sms_stop_line_days where business_id = '${Z}a1'")" = 0 ] \
  && ok "A queued with the line, B at the same time, A fails: B carries the line and the day is free again" || bad "A failed: $(q "$DB" "select string_agg(message_body || '=' || status, ' | ') from public.sms_messages where conversation_id = '${Z}d1'")"
# A queued and unconfirmed: the next reply B carries the line too
"${P[@]}" -d "$DB" -c "begin" -c "$(rep 'Third')" -c "commit" > /dev/null 2>&1
"${P[@]}" -d "$DB" -c "begin" -c "$(rep 'Fourth')" -c "commit" > /dev/null 2>&1
[ "$(q "$DB" "select count(*) from public.sms_messages where conversation_id = '${Z}d1' and message_body in ('Third Reply STOP to opt out.', 'Fourth Reply STOP to opt out.', 'Third' || chr(10) || 'Reply STOP to opt out.', 'Fourth' || chr(10) || 'Reply STOP to opt out.')")" = 2 ] \
  && ok "A queued and not yet sent: the next reply B still carries the line" || bad "A unconfirmed: $(q "$DB" "select string_agg(message_body, ' | ') from public.sms_messages where conversation_id = '${Z}d1'")"
# A sent: the day is confirmed and the next reply B is sent as typed
q "$DB" "select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '${Z}d1' and message_body like 'Third%'), 'sent', 'zz-race-1', null)" > /dev/null
"${P[@]}" -d "$DB" -c "begin" -c "$(rep 'Fifth')" -c "commit" > /dev/null 2>&1
[ "$(q "$DB" "select count(*) from public.sms_messages where conversation_id = '${Z}d1' and message_body = 'Fifth'")" = 1 ] \
  && [ "$(q "$DB" "select count(*) from public.zella_sms_stop_line_days where business_id = '${Z}a1' and confirmed_at is not null")" = 1 ] \
  && ok "A sent with the line: the day is confirmed and the next reply B is sent as typed" || bad "A sent: $(q "$DB" "select string_agg(message_body, ' | ') from public.sms_messages where conversation_id = '${Z}d1'")"
q "$DB" "delete from public.conversation_messages where conversation_id = '${Z}d1'; delete from public.sms_messages where business_id = '${Z}a1';
  delete from public.zella_sms_stop_line_days where business_id = '${Z}a1'; delete from public.conversations where business_id = '${Z}a1';
  delete from public.customers where business_id = '${Z}a1'; delete from public.business_members where business_id = '${Z}a1';
  delete from public.audit_logs where business_id = '${Z}a1'; delete from public.businesses where id = '${Z}a1';
  delete from vault.secrets where name = 'zella_contact_hash_key'" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "the race's rows weren't cleaned up"

# drift: the file and the rollback refuse a changed function, changing nothing; the rollback refuses each drifted,
# missing or mixed state too
ST="'public.zella_save_template(uuid,text,text,text,text,text)'::regprocedure"
def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($ST)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($ST), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed zella_save_template stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "drift"
printf '%s;\n' "$def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift check"
rb_drift() {   # $1 change, $2 undo, $3 case
  q "$DB" "$1" > /dev/null; local d; d=$(fp "$DB")
  [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses $3 (ROLLBACK_DRIFT), changing nothing" || bad "rollback with $3: $(err "$DB" "$R")"
  q "$DB" "$2" > /dev/null; [ "$(fp "$DB")" = "$after" ] || bad "could not undo $3"
}
rb_drift "grant execute on function public.zella_sms_stop_line(text) to authenticated" "revoke execute on function public.zella_sms_stop_line(text) from authenticated" "the stop line function granted to members"
rb_drift "grant select on public.zella_sms_stop_line_days to authenticated" "revoke select on public.zella_sms_stop_line_days from authenticated" "the day table granted to members"
# the day table exactly as the file made it (CodeAnt P2 on #727): its owner, row security forced, a policy, its comment,
# a column default: any of them changed is drift, and the table is left as it is
rb_drift "create policy zz_any on public.zella_sms_stop_line_days for select to authenticated using (true)" "drop policy zz_any on public.zella_sms_stop_line_days" "a policy added to the day table"
rb_drift "alter table public.zella_sms_stop_line_days force row level security" "alter table public.zella_sms_stop_line_days no force row level security" "the day table's row security forced"
rb_drift "comment on table public.zella_sms_stop_line_days is 'changed'" "comment on table public.zella_sms_stop_line_days is 'Zella Voice: the days a typed inbox reply carried the stop line, per business and hashed number (D-245); decides \"once a day\"; days older than two are purged on the next write. Server only.'" "the day table's comment changed"
rb_drift "alter table public.zella_sms_stop_line_days owner to service_role" "alter table public.zella_sms_stop_line_days owner to postgres" "the day table's owner changed"
rb_drift "alter table public.zella_sms_stop_line_days alter column created_at drop default" "alter table public.zella_sms_stop_line_days alter column created_at set default now()" "a day table column default changed"
# and the file itself refuses an existing day table that isn't exactly its own
q "$DB" "comment on table public.zella_sms_stop_line_days is 'changed'" > /dev/null; d=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$d" ] && ok "the file refuses an existing day table that isn't its own (VERSION_MISMATCH), changing nothing" || bad "file over a changed day table: $(err "$DB" "$M")"
q "$DB" "comment on table public.zella_sms_stop_line_days is 'Zella Voice: the days a typed inbox reply carried the stop line, per business and hashed number (D-245); decides \"once a day\"; days older than two are purged on the next write. Server only.'" > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not undo the day table comment"
rb_drift "create table public.zz_sst_archive as select * from public.zella_function_archive where migration = 'zella_sms_stop_line';
          delete from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature like 'public.zella_inbox_reply%'" \
         "insert into public.zella_function_archive select * from public.zz_sst_archive where signature like 'public.zella_inbox_reply%'; drop table public.zz_sst_archive" "a missing archived original"

# the file itself checks the archived originals on every already applied function, the replaced zella_resolve_template
# included (CodeAnt P2 on #727): an archive row missing, or holding a definition this file didn't archive, stops it
# (VERSION_MISMATCH), changing nothing. Each case is undone after
file_drift() { # break-sql undo-sql what
  q "$DB" "$1" > /dev/null; local d; d=$(fp "$DB")
  [ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$d" ] && ok "the file refuses $3 (VERSION_MISMATCH), changing nothing" || bad "file with $3: $(err "$DB" "$M")"
  q "$DB" "$2" > /dev/null; [ "$(fp "$DB")" = "$after" ] && [ "$(err "$DB" "$M")" = "" ] || bad "could not undo $3"
}
file_drift "update public.payment_stop_tables set why = 'changed' where table_name = 'zella_sms_stop_line_days'" \
           "update public.payment_stop_tables set why = 'written by the server, or a record of another write' where table_name = 'zella_sms_stop_line_days'" \
           "a changed payment stop row for the day table"
# the release trigger on sms_messages exactly as the file made it (CodeAnt P2 on #727): a changed one stops the file
# and the rollback, changing nothing
TRG_OK="drop trigger zella_sms_stop_line_release on public.sms_messages; create trigger zella_sms_stop_line_release after insert or update of status on public.sms_messages
  for each row when (new.direction = 'outbound' and new.conversation_id is not null and new.status is distinct from 'queued') execute function public.zella_sms_stop_line_release_trg()"
TRG_BAD="drop trigger zella_sms_stop_line_release on public.sms_messages; create trigger zella_sms_stop_line_release after insert or update of status on public.sms_messages
  for each row when (new.status = 'failed') execute function public.zella_sms_stop_line_release_trg()"
file_drift "$TRG_BAD" "$TRG_OK" "a changed release trigger"
rb_drift "$TRG_BAD" "$TRG_OK" "a changed release trigger"
for sig in 'public.zella_resolve_template(uuid,text,text,text)' 'public.zella_log_outbound_sms(uuid,uuid,text,text,text,text,text,jsonb)'; do
  keep="create table public.zz_sst_keep as select * from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = '$sig'"
  back="delete from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = '$sig';
        insert into public.zella_function_archive select * from public.zz_sst_keep; drop table public.zz_sst_keep"
  file_drift "$keep; delete from public.zella_function_archive where migration = 'zella_sms_stop_line' and signature = '$sig'" "$back" "${sig%%(*} applied with its archived original missing"
  file_drift "$keep; update public.zella_function_archive set definition = definition || ' ', definition_md5 = md5(definition || ' ')
              where migration = 'zella_sms_stop_line' and signature = '$sig'" "$back" "${sig%%(*} applied with a changed archived original"
done

# the shared helper (owner D-249): the helper file refuses an existing zella_contact_key that isn't its own, and this
# file refuses a changed helper, each changing nothing
HD="'public.zella_contact_key(uuid,text)'::regprocedure"
hdef=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($HD)")
q "$DB" "do \$\$ begin execute replace(pg_get_functiondef($HD), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
d=$(fp "$DB")
[ "$(err "$DB" "$H")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$HR")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] \
  && ok "a changed zella_contact_key stops the helper file, this file (VERSION_MISMATCH) and the helper rollback (ROLLBACK_DRIFT), changing nothing" || bad "helper drift"
printf '%s;\n' "$hdef" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore the helper after the drift check"
# the helper's rollback refuses while this file's day key still calls it, changing nothing
[ "$(err "$DB" "$HR")" = "HELPER_IN_USE" ] && [ "$(fp "$DB")" = "$after" ] && ok "the helper's rollback refuses while a function still calls it (HELPER_IN_USE), changing nothing" || bad "helper in use: $(err "$DB" "$HR")"

# the rollback: exact, twice, and it leaves the shared helper (this file never made it); then the helper's rollback
# drops it; production's structure exactly; the finding is back; both files apply again
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before_h" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores the structure it found exactly (grants and owners too), the shared helper kept" || bad "rollback not exact"
[ "$(err "$DB" "$HR")" = "" ] && [ "$(err "$DB" "$HR")" = "" ] && [ "$(fp "$DB")" = "$before" ] \
  && [ "$(q "$DB" "select count(*) from public.zella_function_archive where migration = 'zella_contact_key'")" = 0 ] \
  && ok "the helper's rollback, run twice, drops the helper it made: production's structure exactly" || bad "helper rollback not exact"
case "$(behavior "$DB")" in *ERROR*|*FAILED*) ok "after the rollback the finding is back";; *) bad "after rollback: $(behavior "$DB")";; esac
[ "$(err "$DB" "$H")" = "" ] && [ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
# a helper the file found already there (another file made it, so no "created" record) is kept by its rollback
q "$DB" "delete from public.zella_function_archive where migration = 'zella_contact_key'" > /dev/null
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$HR")" = "" ] && [ "$(fp "$DB")" = "$before_h" ] \
  && ok "the helper's rollback keeps a helper it didn't make" || bad "helper found: $(err "$DB" "$HR")"

# the composite key on sms_messages (TEN-5, coordinator's ruling): built by the file and dropped by its rollback; an
# index the owner built CONCURRENTLY first is taken over (UNIQUE USING INDEX) and dropped by the rollback too; a key
# that was already there is kept by the rollback
SK="select coalesce(string_agg(conname || '=' || pg_get_constraintdef(oid), ','), '') from pg_constraint where conrelid = 'public.sms_messages'::regclass and contype = 'u'"
V="${DB}_ck"; fresh "$V" && {
  # a held lock on sms_messages: the file waits at most its lock_timeout (5s), then fails cleanly, changing nothing
  # (coordinator's ruling on #727), rather than queueing behind it and blocking every text behind itself
  [ -z "$(err "$V" "$H")" ] || bad "helper apply on $V"
  lk=$(fp "$V")
  ( "${P[@]}" -d "$V" -c "begin" -c "lock table public.sms_messages in access share mode" -c "select pg_sleep(12)" -c "commit" > /dev/null 2>&1 ) & hl=$!
  sleep 1
  t0=$(date +%s); lt=$("${P[@]}" -d "$V" -f "$M" 2>&1 | grep -m1 ERROR); t1=$(date +%s)
  wait $hl
  [[ "$lt" == *"lock timeout"* ]] && [ $((t1 - t0)) -lt 11 ] && [ "$(fp "$V")" = "$lk" ] && [ "$(q "$V" "$SK")" = "" ] \
    && ok "a held lock on sms_messages: the file fails on its lock timeout, changing nothing" || bad "held lock: [$lt] $((t1 - t0))s"
  [ -z "$(chain "$V" "$M")" ] && [ "$(q "$V" "$SK")" = "sms_messages_business_id_id_key=UNIQUE (business_id, id)" ] \
    && ok "the file adds sms_messages (business_id, id) as a unique key" || bad "composite key: $(q "$V" "$SK")"
  [ "$(err "$V" "$R")" = "" ] && [ "$(q "$V" "$SK")" = "" ] && ok "the rollback drops the key it made" || bad "rollback of the key"
  "${P[@]}" -d "$V" -c "create unique index concurrently sms_messages_business_id_id_key on public.sms_messages (business_id, id)" > /dev/null
  [ -z "$(chain "$V" "$H" "$M")" ] && [ "$(q "$V" "$SK")" = "sms_messages_business_id_id_key=UNIQUE (business_id, id)" ] \
    && [ "$(q "$V" "select count(*) from pg_indexes where tablename = 'sms_messages' and indexdef like '%(business_id, id)%'")" = 1 ] \
    && ok "an index built CONCURRENTLY first is taken over as the key, no second index" || bad "prebuilt index: $(chain "$V" "$H" "$M") $(q "$V" "$SK")"
  [ "$(err "$V" "$R")" = "" ] && [ "$(q "$V" "$SK")" = "" ] && [ "$(q "$V" "select count(*) from pg_indexes where indexname = 'sms_messages_business_id_id_key'")" = 0 ] \
    && ok "the rollback drops the key it made from the prebuilt index" || bad "rollback of the prebuilt key"
  q "$V" "alter table public.sms_messages add constraint sms_messages_business_id_id_key unique (business_id, id)" > /dev/null
  [ "$(err "$V" "$M")" = "" ] && [ "$(err "$V" "$R")" = "" ] && [ "$(q "$V" "$SK")" = "sms_messages_business_id_id_key=UNIQUE (business_id, id)" ] \
    && ok "a key that was already there is used and kept by the rollback" || bad "existing key: $(q "$V" "$SK")"
  q "$V" "alter table public.sms_messages drop constraint sms_messages_business_id_id_key; alter table public.sms_messages add constraint sms_messages_business_id_id_key unique (id, business_id)" > /dev/null
  d=$(fp "$V"); [ "$(err "$V" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$d" ] && ok "a different key under that name stops the file (VERSION_MISMATCH), changing nothing" || bad "wrong key: $(err "$V" "$M")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
}

# production's zella_prepare_sms is zella_message_gate_no_plan.sql's (8d7704f5); the state before that file (zella_caller_
# verification.sql's 038dad2c) is refused on purpose, changing nothing (CodeAnt P1 on #727, coordinator's ruling)
V="${DB}_cv"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$V" || exit 1; made+=("$V")
if "$REPO/tests/lib/build_live.sh" "$V" --until zella_message_gate_no_plan > /dev/null 2>&1; then
  [ -z "$(err "$V" "$H")" ] || bad "helper apply on $V"
  cv=$(q "$V" "select md5(pg_get_functiondef('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure))"); d=$(fp "$V")
  [ "$cv" = 038dad2c92525376fbeaf5e4964766a0 ] && [ "$(err "$V" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$d" ] \
    && ok "on zella_caller_verification.sql's zella_prepare_sms (038dad2c, before message_gate) the file refuses (VERSION_MISMATCH), changing nothing" \
    || bad "caller verification state: md5 $cv, $(err "$V" "$M")"
else bad "build of the state before zella_message_gate_no_plan"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null

# the failed payment stop (#676) in either order: its list keeps its rows and this table's; the rollback removes only its own.
# This file edits zella_prepare_sms, so it always comes after zella_live_switches.sql (whose guard knows only the versions
# before it); "this file first" puts it before the payment stop itself
PSPRE="zella_admin_access_safety zella_live_switches zella_platform_approvers zella_invite_email_gate"
for order in "payment stop first" "this file first"; do
  V="${DB}_ps$( [ "$order" = "payment stop first" ] && echo 1 || echo 2)"; fresh "$V" || continue
  pre=(); for f in $PSPRE; do pre+=("$REPO/sql/$f.sql"); done
  ps=("$REPO/sql/zella_payment_stop.sql" "$REPO/sql/zella_payment_stop_writes.sql")
  if [ "$order" = "payment stop first" ]; then r=$(chain "$V" "${pre[@]}" "${ps[@]}" "$H" "$M"); else r=$(chain "$V" "${pre[@]}" "$H" "$M" "${ps[@]}"); fi
  row=$(q "$V" "select guarded::text || ':' || why from public.payment_stop_tables where table_name = 'zella_sms_stop_line_days'")
  others=$(q "$V" "select count(*) from public.payment_stop_tables where table_name <> 'zella_sms_stop_line_days'")
  [ -z "$r" ] && [ "$row" = "false:written by the server, or a record of another write" ] && [ "${others:-0}" -gt 10 ] \
    && ok "$order: both apply, and the payment stop's list holds its rows and this table's" || bad "$order: chain [$r] row [$row] others [$others]"
  [ "$(err "$V" "$R")" = "" ] && [ "$(q "$V" "select count(*) from public.payment_stop_tables")" = "$others" ] \
    && ok "$order: the rollback removes only this file's row; #676's list stays" || bad "$order: rollback with the payment stop: $(err "$V" "$R")"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

# what was there before stays after the rollback (CodeAnt P2 on #727; DB-4, NN-10): a payment stop list that already
# existed (exactly #676's), holding this table's matching row, is accepted by the file and must survive its rollback,
# list and row, exactly. Before, the rollback deleted any matching row and dropped an empty list it had not made. The
# row and the list the file itself made are removed (the plain rollback above and the payment stop cases)
V="${DB}_pre"; fresh "$V" && {
  # this case needs the state before this file, with no list yet (the case makes #676's list itself). A base that already
  # has one (today's production: this file and zella_payment_stop_writes.sql applied, 235 rows) is reported as such:
  # before, the setup below failed silently there, the file's second run changed nothing, and its rollback refused
  # (ROLLBACK_DRIFT, for later files' versions of zella_prepare_sms and zella_log_outbound_sms), which read as a rollback
  # problem (20 Dec 2026). Today's production has its own case at the end
  pre_list=$(q "$V" "select to_regclass('public.payment_stop_tables') is not null")
  if [ "$pre_list" != f ]; then
    bad "pre-existing list and row: the base is not the state before this file (payment_stop_tables already there: $(q "$V" "select to_regclass('public.payment_stop_tables')")); nothing tested"
  else
  se=$(mktemp)
  [ -z "$(err "$V" "$H")" ] || bad "helper apply on $V"
  "${P[@]}" -d "$V" -c "begin; create table public.payment_stop_tables (table_name text primary key, guarded boolean not null, why text not null);
    comment on table public.payment_stop_tables is 'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)';
    alter table public.payment_stop_tables enable row level security;
    revoke all on table public.payment_stop_tables from public, anon, authenticated, service_role;
    grant select on table public.payment_stop_tables to service_role;
    insert into public.payment_stop_tables values ('zella_sms_stop_line_days', false, 'written by the server, or a record of another write'); commit" > /dev/null 2> "$se" \
    || bad "pre-existing list and row: the setup failed: $(grep -m1 ERROR "$se")"
  rm -f "$se"
  b=$(fp "$V"); brow=$(q "$V" "select count(*) || ':' || string_agg(table_name || ':' || guarded || ':' || why, ',') from public.payment_stop_tables")
  [ "$(err "$V" "$M")" = "" ] && [ "$(err "$V" "$R")" = "" ] && [ "$(err "$V" "$R")" = "" ] && [ "$(fp "$V")" = "$b" ] \
    && [ "$(q "$V" "select count(*) || ':' || string_agg(table_name || ':' || guarded || ':' || why, ',') from public.payment_stop_tables")" = "$brow" ] \
    && ok "a payment stop list and its matching row that were there before survive the file and its rollback (twice), exactly" \
    || bad "pre-existing list and row: rollback [$(err "$V" "$R")] rows [$(q "$V" "select count(*) from public.payment_stop_tables")] (was ${brow%%:*})"
  fi
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
}

# the file on zella_prepare_sms's two other accepted versions (the backend specialist on #727, QA-3), each built in the
# messaging safety order (docs/admin/DEPLOY_ORDER.md): up to contact window (b2189a11), and on to the texting sender
# (9e02db2e). On each the file applies to its own result (57a87a76, b99cfa39), the behavior passes (the stop line, the
# fit, the placeholder refusal and the rest), and the rollback restores that version and the structure exactly
MSO="zella_admin_access_safety zella_live_switches zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window"
PSQ="select md5(pg_get_functiondef('public.zella_prepare_sms(uuid,uuid,text,jsonb,text)'::regprocedure))"
for st in "contact window|cw|$MSO|b2189a1192db5b1148e99993408e9c6f|57a87a76d551898afe5d6c8c6ade47e0" \
          "texting sender|ts|$MSO zella_texting_registration zella_texting_sender|9e02db2e835824ad6748e66d8293de95|b99cfa39e0e6d52c9ce7103d8734fb15"; do
  IFS='|' read -r label sfx files from to <<< "$st"
  V="${DB}_m$sfx"; fresh "$V" || continue
  pre=(); for f in $files; do pre+=("$REPO/sql/$f.sql"); done
  r=$(chain "$V" "${pre[@]}" "$H"); ps=$(q "$V" "$PSQ"); b=$(fp "$V")
  if [ -n "$r" ] || [ "$ps" != "$from" ]; then bad "$label: the chain [$r] gave zella_prepare_sms $ps, not $from"
  else
    [ "$(err "$V" "$M")" = "" ] && [ "$(q "$V" "$PSQ")" = "$to" ] \
      && ok "$label: the file applies on its zella_prepare_sms ($from to $to)" || bad "$label: apply: $(err "$V" "$M") $(q "$V" "$PSQ")"
    case "$(behavior "$V")" in "ALL PASSED") ok "$label: behavior passes ($("${P[@]}" -d "$V" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks: the stop line, the fit, the placeholder refusal)";;
      *) bad "$label: behavior: $(behavior "$V")";; esac
    [ "$(err "$V" "$R")" = "" ] && [ "$(q "$V" "$PSQ")" = "$from" ] && [ "$(fp "$V")" = "$b" ] \
      && ok "$label: the rollback restores its zella_prepare_sms ($from) and the structure exactly" || bad "$label: rollback: $(err "$V" "$R") $(q "$V" "$PSQ")"
  fi
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

# today's production (the full sql/MANIFEST: the key helper and this file applied on 7 Dec 2026): the behavior passes
V="${DB}_now"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$V" || exit 1; made+=("$V")
if "$REPO/tests/lib/build_live.sh" "$V" > /dev/null; then
  [ "$(behavior "$V")" = "ALL PASSED" ] && ok "on today's production (the full manifest) the behavior passes" || bad "on today's production: $(behavior "$V")"
  # this file's rollback on today's production (zella_payment_stop_writes.sql applied after it, 20 Dec 2026): later files
  # changed zella_prepare_sms and zella_log_outbound_sms, and zella_mfa_policy_gap.sql added a policy to the day table,
  # so it refuses (ROLLBACK_DRIFT) and changes nothing. The payment stop's list is not part of that drift: this file's
  # row in it is still exactly as the file made it, and the list keeps every row
  b=$(fp "$V"); n=$(q "$V" "select count(*) from public.payment_stop_tables")
  out=$("${P[@]}" -d "$V" -f "$R" 2>&1)
  case "$out" in *ROLLBACK_DRIFT*"drift:public.zella_prepare_sms("*"drift:public.zella_log_outbound_sms("*"drift:table"*"applied:payment_stop_row"*) rf=1;; *) rf=0;; esac
  [ "$rf" = 1 ] && [ "$(fp "$V")" = "$b" ] && [ "$(q "$V" "select count(*) from public.payment_stop_tables")" = "$n" ] && [ "${n:-0}" -gt 10 ] \
    && ok "on today's production the rollback refuses (ROLLBACK_DRIFT: later versions of zella_prepare_sms and zella_log_outbound_sms, the day table's policy), changing nothing; its payment stop row is as it made it and the list keeps its $n rows" \
    || bad "rollback on today's production: $(echo "$out" | grep -m1 ERROR | cut -c1-300) rows [$(q "$V" "select count(*) from public.payment_stop_tables")] (was $n)"
else bad "build of today's production"; fi
"${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
