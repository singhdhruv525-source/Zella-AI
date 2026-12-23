#!/usr/bin/env bash
# Audit R2 (22 Dec 2026): an email webhook with no signing secret is refused, always, and the owners get one alert that
# names the missing secret (sql/zella_webhook_secret_missing.sql). On an ISOLATED copy of production's schema
# (tests/lib/build_live.sh plus every pending file before this one, in deploy order), never production (QA-1).
# Obviously fake secrets, in this copy only (SEC-4).
# OLD=1 runs only the behaviour checks on the schema before the file: the red run, which must fail.
# Checks: apply, apply again, the rollback exact (and twice), drift and a missing archive refused, a missing function
# brought back; no secret: refused in every path, one alert however many events, none for a wrong address key; the alert
# closes itself once the endpoint works; the unused old check no longer answers 'off'.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zwhsecret_run_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
err() { grep -m1 'ERROR:' | sed -E 's/^.*ERROR: +([A-Z_]+):.*$/\1/'; }
if ! grep -qx zella_webhook_secret_missing "$REPO/sql/MANIFEST"; then
  for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_webhook_secret_missing$/q;p'); do
    "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f"; exit 1; }
  done
fi
F="$REPO/sql/zella_webhook_secret_missing.sql"; RB="$REPO/sql/rollback/zella_webhook_secret_missing_rollback.sql"
AUTH="public.zella_n8n_resend_auth(text,text,text,text,text,text)"; OLDFN="public.zella_resend_signature_ok(text,text,text,text)"
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'r ' || p.oid::regprocedure || ' ' || coalesce((select string_agg(x::text, ',' order by x::text) from unnest(p.proacl) x), 'default') from pg_proc p where p.pronamespace = 'public'::regnamespace
 union all select 'a ' || migration || ' ' || signature || ' ' || definition_md5 from public.zella_function_archive) t"

if [ -z "${OLD:-}" ]; then
  B4=$(q "$SNAP")
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
  AFTER=$(q "$SNAP")
  "${P[@]}" -f "$F" > /dev/null 2>&1; is "applies again, changing nothing" "$(q "$SNAP")" "$AFTER"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "the rollback is exact (functions, grants, archive)" "$(q "$SNAP")" "$B4"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "rolls back twice" "$(q "$SNAP")" "$B4"
  q "alter function $AUTH cost 7" > /dev/null
  is "drift: apply refused" "$("${P[@]}" -f "$F" 2>&1 | err)" VERSION_MISMATCH
  q "alter function $AUTH cost 100" > /dev/null
  is "a refusal changed nothing" "$(q "$SNAP")" "$B4"
  "${P[@]}" -f "$F" > /dev/null 2>&1; is "applies again after the rollback" "$(q "$SNAP")" "$AFTER"
  q "alter function $OLDFN cost 7" > /dev/null
  is "drift: rollback refused" "$("${P[@]}" -f "$RB" 2>&1 | err)" ROLLBACK_DRIFT
  q "alter function $OLDFN cost 100" > /dev/null
  q "create table public.zz_keep as select * from public.zella_function_archive where migration = 'zella_webhook_secret_missing' and signature = '$AUTH'; delete from public.zella_function_archive where migration = 'zella_webhook_secret_missing' and signature = '$AUTH'" > /dev/null
  is "rollback refused when an archived original is missing" "$("${P[@]}" -f "$RB" 2>&1 | err)" ROLLBACK_ARCHIVE
  is "and apply refuses too" "$("${P[@]}" -f "$F" 2>&1 | err)" VERSION_MISMATCH
  q "insert into public.zella_function_archive select * from public.zz_keep; drop table public.zz_keep; drop function $AUTH" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null 2>&1; is "a replaced function that went missing comes back from the archive, grants too" "$(q "$SNAP")" "$B4"
  is "refused outside read committed" "$( (echo 'set default_transaction_isolation = "repeatable read";'; cat "$F") | "${P[@]}" 2>&1 | err)" ISOLATION_REQUIRED
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies for the behaviour checks" || bad "last apply"
fi

# --- behaviour: committed calls, because the alert must survive the refusal
q "delete from vault.secrets where name like 'zella_resend%'; delete from public.platform_alerts" > /dev/null
q "select vault.create_secret('test-url-key', 'zella_resend_webhook_key')" > /dev/null
TS=$(date +%s)
sig() { q "select 'v1,' || encode(extensions.hmac(convert_to('m1.$TS.{}', 'utf8'), convert_to('$1', 'utf8'), 'sha256'), 'base64')"; }
auth() { "${P[@]}" -c "set role service_role" -c "select $AUTHN('$1', '$2', 'm1', '$TS', '$3', '{}')" 2>&1 | tail -1; }
AUTHN=public.zella_n8n_resend_auth
alerts() { q "select coalesce(string_agg(dedupe_key || ':' || occurrences || ':' || status, ' ' order by dedupe_key), 'none') from public.platform_alerts where kind = 'webhook_secret_missing'"; }
ES=$(sig events-secret); IS=$(sig inbound-secret)
is "wrong address key, no secret: refused" "$(auth wrong events "$ES")" bad
is "and it raises no alert (an outsider can't)" "$(alerts)" none
is "events with no signing secret: refused" "$(auth test-url-key events "$ES")" bad
auth test-url-key events "$ES" > /dev/null
is "one alert however many events arrive" "$(alerts)" "zella_resend_signing_secret:2:open"
is "inbound with no signing secret: refused" "$(auth test-url-key inbound "$IS")" bad
is "its own alert names its own secret" "$(alerts)" "zella_resend_inbound_signing_secret:1:open zella_resend_signing_secret:2:open"
is "the alert says what to do, by name, and no value" "$(q "select count(*) from public.platform_alerts where kind = 'webhook_secret_missing' and detail like '%' || dedupe_key || '%' and detail not like '%test-url-key%' and business_id is null and severity = 'urgent'")" 2
SG="jsonb_build_object('id', 'm1', 'timestamp', '$TS', 'signature', '$ES', 'raw', '{}')"
is "the signed event function refuses without the secret" "$(q "select public.zella_record_email_event_signed('test-url-key', '{}'::jsonb, 'm1', $SG)")" unauthorized
is "the signed inbound function refuses without the secret" "$(q "select public.zella_receive_inbound_email_signed('test-url-key', '{}'::jsonb, $SG) ->> 'result'")" unauthorized
is "while email is live the answer is the same" "$(q "update public.platform_settings set value = 'true' where key = 'email_live'" ; auth test-url-key events "$ES")" bad
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
is "the unused old check never answers off" "$(q "select public.zella_resend_signature_ok('m1', '$TS', '$ES', '{}')")" bad
q "select vault.create_secret('whsec_' || encode(convert_to('events-secret', 'utf8'), 'base64'), 'zella_resend_signing_secret')" > /dev/null
is "secret stored, wrong signature: refused" "$(auth test-url-key events "$IS")" bad
is "and the alert stays until a real event is accepted" "$(q "select status from public.platform_alerts where dedupe_key = 'zella_resend_signing_secret'")" open
is "secret stored, right signature: accepted" "$(auth test-url-key events "$ES")" ok
is "the alert closes itself, only for that endpoint" "$(q "select string_agg(dedupe_key || ':' || status, ' ' order by dedupe_key) from public.platform_alerts where kind = 'webhook_secret_missing'")" "zella_resend_inbound_signing_secret:open zella_resend_signing_secret:resolved"
is "the events secret doesn't open inbound" "$(auth test-url-key inbound "$ES")" bad
is "the old check accepts a right signature as before" "$(q "select public.zella_resend_signature_ok('m1', '$TS', '$ES', '{}')")" ok
is "an unknown endpoint is refused" "$(auth test-url-key other "$ES")" bad
for r in anon authenticated; do is "$r can't call either check" "$(q "select has_function_privilege('$r', '$AUTH', 'execute') or has_function_privilege('$r', '$OLDFN', 'execute')")" f; done
echo "passed $passes, failed $fails"; [ "$fails" = 0 ]
