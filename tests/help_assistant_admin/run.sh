#!/usr/bin/env bash
# The admin dashboard's Help assistant page (D-346; sql/zella_help_assistant_admin.sql; ARCHITECTURE §10.22.12), on an
# ISOLATED copy of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy
# order), never production (QA-1). Made up people only (SEC-4); nothing reaches an AI provider.
# Checks: apply, apply again, the rollback exact (and twice), apply again; drift refused both ways; the archive; the
# model picker lists only the approved models of the text workers' settings (never a provider's name or a voice model)
# and a save takes only those; the rest of the settings unchanged (protected keys, owner only model); the Test step:
# support.manage only, signed out refused, card numbers hidden, the length and the source checked, the audit row
# without the question's words, published only or with the drafts (a draft's words in place of the published ones,
# archived never), no chat made.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zshaa_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zshaa_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_help_assistant_admin$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
"${P[@]}" -f "$REPO/sql/seed/zella_help_articles_seed.sql" > /dev/null 2>&1 || { echo "FAIL the help library seed"; exit 1; }
F="$REPO/sql/zella_help_assistant_admin.sql"; RB="$REPO/sql/rollback/zella_help_assistant_admin_rollback.sql"
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | pick; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'r ' || grantee || ' ' || regexp_replace(specific_name, '_[0-9]+$', '') || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 's ' || key || ' ' || value::text from public.platform_settings
 union all select 'a ' || migration || ' ' || signature from public.zella_function_archive) t"

# --- apply, again, rollback exact, twice, apply again
BEFORE_SNAP=$(q "$SNAP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_help_assistant_admin'")" = "3" ] && ok "the three replaced functions are archived" || bad "archive"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, grants, settings, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_assistant_model_keys() returns text[] language sql immutable set search_path = '' as \$\$ select array['voice_llm_model'] \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused" || bad "drift apply: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
q "drop function public.zella_assistant_model_keys()" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "delete from public.zella_function_archive where migration = 'zella_help_assistant_admin'" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "this file's version without its archived original: refused" || bad "archive missing: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_ARCHIVE" ] && ok "rollback refused without the archive" || bad "rollback archive: $r"
# put the archive back the way the file made it (the originals are the support chat file's versions)
"${P[@]}" -c "begin" -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings()/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings_save(p jsonb)/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_help_article_save(/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "drop function public.zella_admin_assistant_test_begin(text,text,text)" -c "drop function public.zella_assistant_model_keys()" -c "commit" > /dev/null 2>&1
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_help_assistant_admin'")" = "3" ] \
  && ok "applies again over the originals" || bad "re-apply over originals: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# the archive gone AND this file's own functions already dropped, while the replaced functions are still this file's
# versions: the rollback must refuse, not commit without bringing them back (CodeAnt 5005766031 on #931)
q "delete from public.zella_function_archive where migration = 'zella_help_assistant_admin';
   drop function public.zella_admin_assistant_test_begin(text,text,text); drop function public.zella_assistant_model_keys()" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_ARCHIVE" ] && ok "rollback refused: no archive, own functions gone, replaced ones still this file's" || bad "rollback archive gone and dropped: $r"
"${P[@]}" -c "begin" -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings()/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings_save(p jsonb)/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_help_article_save(/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" -c "commit" > /dev/null 2>&1
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "with the originals back, the rollback has nothing to undo" || bad "rollback no-op: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "and the database is as before the file" || bad "not as before after the no-op rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "re-apply after no-op rollback: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# a replaced function that is MISSING (dropped by hand) must come back from the archive, never be skipped, and the
# archive must stay until every function is back (CodeAnt 5005946873 on #931)
ORIG_SETTINGS=$(q "select definition_md5 from public.zella_function_archive where migration = 'zella_help_assistant_admin' and signature = 'public.zella_admin_assistant_settings()'")
q "drop function public.zella_admin_assistant_settings()" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback with a replaced function missing: runs" || bad "rollback missing function: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select md5(pg_get_functiondef('public.zella_admin_assistant_settings()'::regprocedure))" 2>/dev/null)" = "$ORIG_SETTINGS" ] \
  && ok "the missing replaced function came back from the archive as the original" || bad "missing function not restored"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "and the database is as before the file" || bad "not as before after restoring a missing function"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "re-apply after missing-function rollback: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
# missing AND no archive row for it: refuse, keep the rest of the archive, change nothing
q "delete from public.zella_function_archive where migration = 'zella_help_assistant_admin' and signature = 'public.zella_admin_assistant_settings()';
   drop function public.zella_admin_assistant_settings()" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_ARCHIVE" ] && ok "rollback refused: a replaced function missing with no archived original" || bad "missing function no archive: $r"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_help_assistant_admin'")" = "2" ] \
  && ok "the refused rollback kept the other archive rows" || bad "archive rows deleted on refusal"
[ "$(q "select to_regprocedure('public.zella_admin_assistant_test_begin(text,text,text)') is not null")" = "t" ] \
  && ok "and kept this file's functions" || bad "own functions dropped on refusal"
# put the database back to this file applied over the originals, for the rest of the suite
"${P[@]}" -c "begin" -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings()/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_assistant_settings_save(p jsonb)/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "$(sed -n '/^create or replace function public.zella_admin_help_article_save(/,/^end \$\$;/p' "$REPO/sql/zella_support_chat.sql")" \
  -c "revoke all on function public.zella_admin_assistant_settings() from public, anon" \
  -c "grant execute on function public.zella_admin_assistant_settings() to authenticated, service_role" \
  -c "delete from public.zella_function_archive where migration = 'zella_help_assistant_admin'" \
  -c "drop function public.zella_admin_assistant_test_begin(text,text,text)" -c "drop function public.zella_assistant_model_keys()" -c "commit" > /dev/null 2>&1
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "back to the originals" || bad "could not restore originals"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again over the originals" || bad "re-apply over originals (2): $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"

# --- fixtures
U=5c000000-0000-0000-0000-0000000000; OWNER=${U}0a; SUP=${U}0b; BILL=${U}0c; A1=${U}a1
q "insert into auth.users (id, email, invited_at) values ('$OWNER','owner@assist.test',now()), ('$SUP','priya@assist.test',now()), ('$BILL','bill@assist.test',now()), ('$A1','alex@examplepipe.test',now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$SUP', 'support_admin'), ('$BILL', 'billing_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view'), ('support_admin', 'support.manage'),
     ('billing_admin', 'businesses.view'), ('billing_admin', 'billing.view') on conflict do nothing;
   insert into public.ai_model_choices (setting_key, value, reason) values ('review_ai_model', 'model-text-a', 'test'), ('knowledge_ai_model', 'model-text-b', 'test'),
     ('call_intel_model', 'model-text-a', 'test'), ('voice_llm_provider', 'provider-x', 'test'), ('voice_llm_model', 'model-voice', 'test') on conflict do nothing;" > /dev/null \
  || { echo "FAIL fixtures"; exit 1; }

# --- the model picker
r=$(as "$SUP" "select public.zella_admin_assistant_settings() -> 'models'"); [ "$r" = '["model-text-a", "model-text-b"]' ] && ok "models: only the text workers' approved models, once each" || bad "models: $r"
r=$(as "$OWNER" "select public.zella_admin_assistant_settings_save('{\"model\": \"provider-x\"}')"); [ "$r" = "BAD_SETTING" ] && ok "a provider's name is not a model" || bad "provider: $r"
r=$(as "$OWNER" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-voice\"}')"); [ "$r" = "BAD_SETTING" ] && ok "a voice model is not the assistant's" || bad "voice: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-text-b\"}')"); [ "$r" = "OWNER_ONLY" ] && ok "only a Zella Voice owner picks the model" || bad "owner only: $r"
r=$(as "$OWNER" "select public.zella_admin_assistant_settings_save('{\"model\": \"model-text-b\"}') ->> 'model'"); [ "$r" = "model-text-b" ] && ok "the owner picks an approved model" || bad "owner model: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"ai_label\": false}')"); [ "$r" = "PROTECTED" ] && ok "protected rules still refused" || bad "protected: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_settings_save('{\"abuse_threshold\": 4}') ->> 'abuse_threshold'"); [ "$r" = "4" ] && ok "support saves a limit" || bad "limit: $r"
r=$(as "$BILL" "select public.zella_admin_assistant_settings()"); [ "$r" = "NOT_ALLOWED" ] && ok "no support.manage: no settings" || bad "bill settings: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'support_assistant.setting'")" = "2" ] && ok "each saved setting is audited" || bad "settings audit"

# --- a help article's title: the library is public, so no card number or key in the title either (CodeAnt 5005766042)
r=$(as "$SUP" "select public.zella_admin_help_article_save(null, 'card-in-title', 'plans', 'everyone', 'Pay with 4242 4242 4242 4242', 'Plain words')")
[ "$r" = "BAD_ARTICLE" ] && ok "a card number in the title is refused" || bad "card title: $r"
r=$(as "$SUP" "select public.zella_admin_help_article_save(null, 'key-in-title', 'plans', 'everyone', 'Use sk_live_abc123', 'Plain words')")
[ "$r" = "BAD_ARTICLE" ] && ok "a key in the title is refused" || bad "key title: $r"
r=$(as "$SUP" "select public.zella_admin_help_article_save(null, 'plain-title', 'plans', 'everyone', 'Plans for 2027', 'Plain words') -> 'article' ->> 'slug'")
[ "$r" = "plain-title" ] && ok "a plain title still saves" || bad "plain title: $r"
q "delete from public.help_article_versions where article_id in (select id from public.help_articles where slug = 'plain-title'); delete from public.help_articles where slug = 'plain-title'" > /dev/null 2>&1

# --- the Test step
SLUG=$(q "select slug from public.help_articles where status = 'published' order by slug limit 1")
q "update public.help_articles set draft_title = 'Draft title here', draft_body = 'Draft words here' where slug = '$SLUG';
   insert into public.help_articles (slug, topic, audience, status, draft_title, draft_body) values ('new-draft-only', 'support', 'everyone', 'draft', 'Only a draft', 'Draft only words');
   insert into public.help_articles (slug, topic, audience, status, title, body) values ('old-archived', 'plans', 'everyone', 'archived', 'Old note', 'Old words')" > /dev/null
N_PUB=$(q "select count(*) from public.help_articles where status = 'published'")
r=$(as "$SUP" "select jsonb_array_length(x -> 'articles') || '|' || (x ->> 'model') || '|' || (x ->> 'source') from public.zella_admin_assistant_test_begin('What does Ava do?', 'published', 'plan') x")
[ "$r" = "$N_PUB|model-text-b|published" ] && ok "published only: every published article, the model setting" || bad "published: $r"
r=$(as "$SUP" "select (select a ->> 'title' from jsonb_array_elements(x -> 'articles') a where a ->> 'slug' = '$SLUG') from public.zella_admin_assistant_test_begin('What does Ava do?', 'published') x")
[ "$r" != "Draft title here" ] && ok "published only: the published words, not the draft" || bad "published words: $r"
r=$(as "$SUP" "select (select (a ->> 'title') || '|' || (a ->> 'state') from jsonb_array_elements(x -> 'articles') a where a ->> 'slug' = '$SLUG') || ','
        || coalesce((select a ->> 'state' from jsonb_array_elements(x -> 'articles') a where a ->> 'slug' = 'new-draft-only'), 'none') || ','
        || coalesce((select a ->> 'state' from jsonb_array_elements(x -> 'articles') a where a ->> 'slug' = 'old-archived'), 'none')
      from public.zella_admin_assistant_test_begin('What does Ava do?', 'draft') x")
[ "$r" = "Draft title here|draft,draft,none" ] && ok "with drafts: a draft's words in place, a new draft included, archived never" || bad "drafts: $r"
r=$(as "$SUP" "select (x ->> 'question') || '|' || (x ->> 'card_masked') from public.zella_admin_assistant_test_begin('my card 4242 4242 4242 4242 is fine?', 'published') x")
[ "$r" = "my card [card number hidden] is fine?|true" ] && ok "a card number in the question is hidden" || bad "mask: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_test_begin('   ', 'published')"); [ "$r" = "BAD_TEST" ] && ok "an empty question is refused" || bad "empty: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_test_begin(repeat('a', 501), 'published')"); [ "$r" = "BAD_TEST" ] && ok "a question over 500 characters is refused" || bad "long: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_test_begin('hi', 'everything')"); [ "$r" = "BAD_TEST" ] && ok "an unknown source is refused" || bad "source: $r"
r=$(as "$SUP" "select public.zella_admin_assistant_test_begin('hi', 'published', 'nowhere')"); [ "$r" = "BAD_TEST" ] && ok "an unknown step is refused" || bad "step: $r"
r=$(as "$BILL" "select public.zella_admin_assistant_test_begin('hi', 'published')"); [ "$r" = "NOT_ALLOWED" ] && ok "no support.manage: no test" || bad "bill test: $r"
r=$(as "$A1" "select public.zella_admin_assistant_test_begin('hi', 'published')"); [ "$r" = "NOT_ALLOWED" ] && ok "a business person: no test" || bad "person test: $r"
r=$(anon "select public.zella_admin_assistant_test_begin('hi', 'published')"); [[ "$r" == *"permission denied"* ]] && ok "signed out: no test" || bad "anon test: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'support_assistant.test' and user_id = '$SUP'")" = "4" ] && ok "each test is audited" || bad "test audit count"
[ "$(q "select count(*) from public.audit_logs where action = 'support_assistant.test' and (new_data::text like '%4242%' or new_data::text like '%Ava%')")" = "0" ] \
  && ok "the audit keeps no words of the question" || bad "audit words"
[ "$(q "select count(*) from public.support_chats")" = "0" ] && ok "a test makes no chat" || bad "chat made"

echo "passed $passes, failed $fails"
[ "$fails" = 0 ]
