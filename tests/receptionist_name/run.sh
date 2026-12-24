#!/usr/bin/env bash
# The receptionist's starting name in the database's own words (sql/zella_receptionist_name.sql, owner 23 Dec 2026), on an
# ISOLATED copy of production (tests/lib/build_live.sh), never production (QA-1). Made up edits only (SEC-4). BEFORE=1 runs the
# same checks with a file that changes nothing.
# Checks: what applicants, the team and the Help chat read has the new name; the articles match the bundled library word for
# word; an edited, drafted, republished or archived article and changed questions stay as they are and are listed; a
# business's own receptionist name stays; only the name changes in the functions, grants kept; twice; rollback exact, also
# after someone edits an article meanwhile; drift, a half applied state and a missing archive refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zrname_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrname_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
T=$(mktemp -d); trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_receptionist_name > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '${2:0:400}', expected '${3:0:300}'"; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' <<< "$1" | head -1; }
F="$REPO/sql/zella_receptionist_name.sql"; RB="$REPO/sql/rollback/zella_receptionist_name_rollback.sql"
[ "${BEFORE:-0}" != 1 ] || { printf 'begin;\ncommit;\n' > "$T/noop.sql"; F=$T/noop.sql; }
apply() { "${P[@]}" -f "$F" 2>&1 | grep .; }; back() { "${P[@]}" -f "$RB" 2>&1 | grep .; }   # without the lock's empty answer
OLD='\mAva\M'
SEVEN="'zella_admin_signup_decide','zella_signup_auto_decide','zella_signup_checklist_items','zella_signup_gate','zella_signup_hold_notice','zella_signup_reasons','zella_support_reason_words'"
FNS="select md5(string_agg(oid::regprocedure::text || md5(pg_get_functiondef(oid)) || proowner || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text)) from pg_proc where pronamespace = 'public'::regnamespace and prokind in ('f', 'p')"
OTHERS="$FNS and proname not in ($SEVEN)"
# only the name differs: the old text with the new name in it, and the same owner and grants
WORDS="select md5(string_agg(regexp_replace(regexp_replace(pg_get_functiondef(oid), '$OLD', '@', 'g'), '\mSiva\M', '@', 'g') || proowner || coalesce(proacl::text, ''), ',' order by proname)) from pg_proc where pronamespace = 'public'::regnamespace and proname in ($SEVEN)"
HELP="select md5(coalesce(string_agg(a::text, ',' order by slug), '')) from public.help_articles a"
VERS="select md5(string_agg(v::text, ',' order by v.id)) from public.help_article_versions v"
ARCH="select md5(coalesce(string_agg(migration || signature || definition_md5, ',' order by migration, signature), '')) from public.zella_function_archive"
CHIPS="select value ->> 0 from public.platform_settings where key = 'support_chat_chips'"
art() { q "select md5(a::text) from public.help_articles a where slug = '$1'"; }

B=5d700000-0000-4000-8000-0000000000a1
q "set session_replication_role = replica;
 insert into public.businesses (id, name, timezone, is_active) values ('$B', 'Maple Test Salon', 'UTC', true);
 insert into public.ai_agents (business_id, name, agent_type) values ('$B', 'Ava', 'receptionist')" > "$T/fix" || { cat "$T/fix"; echo "FAIL fixtures"; exit 1; }
fn0=$(q "$FNS"); oth0=$(q "$OTHERS"); w0=$(q "$WORDS"); h0=$(q "$HELP"); v0=$(q "$VERS"); a0=$(q "$ARCH")
is "the gap: 7 articles, 7 functions and the first question have the old name" "$(q "select (select count(*) from public.help_articles where title || body ~ '$OLD'), (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and prosrc ~ '$OLD')") $(q "$CHIPS")" "7|7 What does Ava do?"
is "refuses repeatable read" "$(code "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1)")" ISOLATION_REQUIRED

is "applies, with nothing left to list" "$(apply)" ""
is "no function says the old name" "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and prosrc ~ '$OLD'")" 0
is "in the 7 functions only the name changed; owner and grants are the same" "$(q "$WORDS")" "$w0"
is "every other function is untouched" "$(q "$OTHERS")" "$oth0"
is "the team's reason reads right" "$(q "select public.zella_support_reason_words('critical_service')")" "Critical: Siva or calls"
is "the review's reason reads right" "$(q "select public.zella_signup_reasons()::text like '%\"Siva needs more about your services or prices\"%'")" t
is "the chat's first question has it, the others are the same" "$(q "$CHIPS"), $(q "select jsonb_array_length(value) from public.platform_settings where key = 'support_chat_chips'")" "What does Siva do?, 4"
node -e 'const s=require("fs").readFileSync(process.argv[1],"utf8");const a=JSON.parse(s.slice(s.indexOf("= [")+2,s.lastIndexOf(";")));process.stdout.write(a.map(x=>[x.slug,x.title,x.body].join("\u0001")).sort().join("\u0002"))' "$REPO/web/supabase/functions/support-assistant/library.ts" | md5sum | cut -c1-32 > "$T/lib"
is "every published article is the bundled library, word for word" "$(q "select md5(string_agg(slug || E'\\u0001' || title || E'\\u0001' || body, E'\\u0002' order by slug collate \"C\")) from public.help_articles where status = 'published'")" "$(cat "$T/lib")"
is "each changed article is version 2, published, in its history, with nobody's name on it" "$(q "select count(*), count(*) filter (where a.version = 2 and v.action = 'published' and v.body = a.body and v.changed_by is null) from public.help_articles a join public.help_article_versions v on v.article_id = a.id and v.version = 2")" "7|7"
is "and in Audit logs" "$(q "select count(*) from public.audit_logs where action = 'help_article.published' and entity_type = 'help_article' and user_id is null")" 7
is "a business's own receptionist name is untouched" "$(q "select name from public.ai_agents where business_id = '$B'")" Ava
f1=$(q "$FNS"); h1=$(q "$HELP"); v1=$(q "$VERS")
is "a second run changes nothing" "$(apply)$(q "$FNS")$(q "$HELP")$(q "$VERS")" "$f1$h1$v1"

is "the rollback puts functions, articles, their history and the archive back exactly" "$(back)$(q "$FNS")$(q "$HELP")$(q "$VERS")$(q "$ARCH") $(q "$CHIPS")" "$fn0$h0$v0$a0 What does Ava do?"
is "twice" "$(back)$(q "$FNS")$(q "$HELP")" "$fn0$h0"

# what people changed is theirs
q "update public.help_articles set body = body || E'\nOpen on Sundays too.' where slug = 'what-zella-voice-does';
 update public.help_articles set draft_body = 'Ava, in a draft' where slug = 'ava-on-calls';
 update public.help_articles set version = 2 where slug = 'the-crm';
 update public.help_articles set status = 'archived' where slug = 'plans-and-add-ons';
 update public.platform_settings set value = '[\"Can Ava speak Spanish?\"]' where key = 'support_chat_chips'" > /dev/null
e=$(for s in what-zella-voice-does ava-on-calls the-crm plans-and-add-ons; do art $s; done)
is "edited, drafted, republished and archived articles and changed questions are listed" "$(apply)" "$(printf 'article|ava-on-calls|published\narticle|plans-and-add-ons|archived\narticle|the-crm|published\narticle|what-zella-voice-does|published\nsetting|support_chat_chips|')"
is "and left exactly as they were" "$(for s in what-zella-voice-does ava-on-calls the-crm plans-and-add-ons; do art $s; done) $(q "$CHIPS")" "$e Can Ava speak Spanish?"
is "the other three got the name" "$(q "select string_agg(slug, ',' order by slug) from public.help_articles where title || body ~ '\mSiva\M'")" "ava-texts-and-email,privacy-and-recording,signing-up"
q "update public.help_articles set body = body || ' More.' where slug = 'signing-up'" > /dev/null; e=$(art signing-up)
is "a rollback keeps an article edited meanwhile and puts the others back" "$(back)$(q "$FNS") $(art signing-up) $(q "select string_agg(slug, ',' order by slug) from public.help_articles where body ~ '\mSiva\M'")" "$fn0 $e signing-up"

# drift
apply > /dev/null; f1=$(q "$FNS")
q "delete from public.zella_function_archive where migration = 'zella_receptionist_name' and signature like '%gate%'" > /dev/null
is "a missing archive is refused both ways, changing nothing" "$(code "$(apply)") $(code "$(back)") $(q "$FNS")" "VERSION_MISMATCH ROLLBACK_ARCHIVE $f1"
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) select 'zella_receptionist_name', 'public.zella_signup_gate(text,integer)', d, md5(d) from (select regexp_replace(pg_get_functiondef('public.zella_signup_gate(text,integer)'::regprocedure), '\mSiva\M', 'Ava', 'g') d) x" > /dev/null
is "back again" "$(back)$(q "$FNS")" "$fn0"
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_support_reason_words(text)'::regprocedure), 'Critical: Ava', 'Critical:  Ava'); end \$x\$" > /dev/null; f2=$(q "$FNS")
is "another version of one function is refused both ways, changing nothing" "$(code "$(apply)") $(code "$(back)") $(q "$FNS")" "VERSION_MISMATCH ROLLBACK_DRIFT $f2"
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_support_reason_words(text)'::regprocedure), 'Critical:  Ava', 'Critical: Siva'); end \$x\$" > /dev/null
is "a half applied state is refused" "$(code "$(apply)")" VERSION_MISMATCH
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
