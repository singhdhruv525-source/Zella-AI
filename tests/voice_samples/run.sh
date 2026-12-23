#!/usr/bin/env bash
# sql/zella_voice_samples.sql on an isolated copy of production's schema (never production): production
# just before the file, then production now (tests/lib/own_state.sh). Checks: a different bucket or
# a policy naming it stops the file and changes nothing; it applies, and applies again; the bucket is private (signed
# in and anonymous people can neither see nor add files, only the server can); the rollback refuses while samples are
# stored or the bucket changed, is exact, and is safe twice; applying again after the rollback works.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zvc_samples_$$
. "$REPO/tests/lib/own_state.sh" zella_voice_samples
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
q() { "${P[@]}" -d "$DB" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -f "$1" 2>&1; }
MIG="$REPO/sql/zella_voice_samples.sql"; RB="$REPO/sql/rollback/zella_voice_samples_rollback.sql"
U=ac000000-0000-0000-0000-000000000001
as_role() {   # as_role <role> <sql>: runs <sql> as that role with a signed in person's claims, prints the result or ERR
  q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$U', 'role', '$1', 'aal', 'aal2')::text, true);
    execute 'set local role $1'; begin execute \$s\$ $2 \$s\$ into r; exception when others then r := 'ERR:' || sqlerrm; end; reset role; raise notice 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1
}
fp() {
  q "select md5(coalesce(string_agg(x, '|' order by x collate \"C\"), '')) from (
       select 'b:' || id || ':' || coalesce(name, '') || ':' || public || ':' || coalesce(file_size_limit::text, '') || ':' || coalesce(allowed_mime_types::text, '') x from storage.buckets
       union all select 'p:' || polname || ':' || coalesce(pg_get_expr(polqual, polrelid), '') || ':' || coalesce(pg_get_expr(polwithcheck, polrelid), '') from pg_policy where polrelid = 'storage.objects'::regclass
       union all select 'o:' || bucket_id || '/' || name from storage.objects
       union all select 's:' || key || '=' || value::text from public.platform_settings where key = 'voice_samples_live'
       union all select 'm:' || migration || ':' || key from public.zella_migration_settings where migration = 'zella_voice_samples') t"
}

[ -n "$(q "select to_regclass('storage.buckets')")" ] && ok "the isolated copy has storage.buckets" || { bad "no storage schema"; exit 1; }
BEFORE=$(fp)

if ! zown_now; then
q "insert into storage.buckets (id, name, public) values ('voice-samples', 'voice-samples', true)" > /dev/null
DRIFT=$(fp); out=$(apply "$MIG")
[[ "$out" == *VERSION_MISMATCH*different\ voice-samples* ]] && [ "$(fp)" = "$DRIFT" ] && ok "a public voice-samples bucket stops the file, nothing changes" || bad "bucket drift: $out"
q "delete from storage.buckets where id = 'voice-samples'" > /dev/null
q "create policy voice_peek on storage.objects for select to authenticated using (bucket_id = 'voice-samples')" > /dev/null
DRIFT=$(fp); out=$(apply "$MIG")
[[ "$out" == *VERSION_MISMATCH*policy* ]] && [ "$(fp)" = "$DRIFT" ] && ok "a policy naming the bucket stops the file, nothing changes" || bad "policy drift: $out"
q "drop policy voice_peek on storage.objects" > /dev/null
[ "$(fp)" = "$BEFORE" ] && ok "back to the starting state" || bad "restore"

out=$(apply "$MIG") && ok "applies" || bad "applies: $out"
AFTER=$(fp)
out=$(apply "$MIG") && [ "$(fp)" = "$AFTER" ] && ok "applies again, no change" || bad "twice: $out"
fi
[ "$(q "select name || '|' || public || '|' || file_size_limit || '|' || allowed_mime_types::text from storage.buckets where id = 'voice-samples'")" = "voice-samples|false|1048576|{audio/mpeg}" ] \
  && ok "private, 1 MB, MP3 only" || bad "bucket row"

[ "$(q "select value::text from public.platform_settings where key = 'voice_samples_live'")" = "false" ] && ok "voice_samples_live added, off" || bad "setting"
if ! zown_now; then
q "update public.platform_settings set value = 'true' where key = 'voice_samples_live'" > /dev/null
out=$(apply "$RB"); [[ "$out" == *SAMPLES_LIVE* ]] && ok "rollback refuses while samples are switched on" || bad "rollback live: $out"
q "update public.platform_settings set value = 'false' where key = 'voice_samples_live'" > /dev/null
fi

# a stored sample, as the server writes it
q "insert into storage.objects (bucket_id, name) values ('voice-samples', 'cartesia/f786b574-daa5-4673-aa0c-cbe3e8534c02-0a1b2c3d.mp3')" > /dev/null
[ "$(as_role authenticated "select count(*)::text from storage.objects where bucket_id = 'voice-samples'")" = "0" ] && ok "a signed in person can't see samples" || bad "authenticated sees"
r=$(as_role anon "select count(*)::text from storage.objects where bucket_id = 'voice-samples'")
[[ "$r" = 0 || "$r" == ERR:permission\ denied* ]] && ok "an anonymous visitor can't see samples ($r)" || bad "anon sees: $r"
r=$(as_role authenticated "insert into storage.objects (bucket_id, name) values ('voice-samples', 'cartesia/x.mp3') returning name")
[[ "$r" == ERR:* ]] && ok "a signed in person can't add a sample ($r)" || bad "authenticated insert: $r"
r=$(as_role anon "insert into storage.objects (bucket_id, name) values ('voice-samples', '11labs/x.mp3') returning name")
[[ "$r" == ERR:* ]] && ok "an anonymous visitor can't add a sample" || bad "anon insert: $r"
r=$(as_role authenticated "update storage.buckets set public = true where id = 'voice-samples' returning id")
[ "$(q "select public from storage.buckets where id = 'voice-samples'")" = "f" ] && ok "a signed in person can't make the bucket public ($r)" || bad "bucket made public"

if ! zown_now; then
out=$(apply "$RB"); [[ "$out" == *SAMPLES_EXIST* ]] && [ "$(q "select count(*) from storage.buckets where id = 'voice-samples'")" = 1 ] && ok "rollback refuses while samples are stored" || bad "rollback with samples: $out"
q "delete from storage.objects where bucket_id = 'voice-samples'" > /dev/null
q "update storage.buckets set public = true where id = 'voice-samples'" > /dev/null
out=$(apply "$RB"); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "rollback refuses a changed bucket" || bad "rollback drift: $out"
q "update storage.buckets set public = false where id = 'voice-samples'" > /dev/null
out=$(apply "$RB") && [ "$(fp)" = "$BEFORE" ] && ok "rollback is exact" || bad "rollback: $out"
out=$(apply "$RB") && [ "$(fp)" = "$BEFORE" ] && ok "rollback twice is safe" || bad "rollback twice: $out"
out=$(apply "$MIG") && [ "$(fp)" = "$AFTER" ] && ok "applies again after the rollback" || bad "reapply: $out"
# a voice_samples_live the owner already set is kept by the file and by its rollback
out=$(apply "$RB") && q "insert into public.platform_settings (key, value) values ('voice_samples_live', 'false')" > /dev/null
out=$(apply "$MIG") && [ -z "$(q "select key from public.zella_migration_settings where migration = 'zella_voice_samples'")" ] && ok "an existing setting is kept, not claimed" || bad "existing setting: $out"
out=$(apply "$RB") && [ "$(q "select count(*) from public.platform_settings where key = 'voice_samples_live'")" = 1 ] && ok "rollback keeps a setting it didn't add" || bad "rollback kept: $out"
fi
echo "md5 $(md5sum "$MIG" | cut -c1-32) sql/zella_voice_samples.sql"
echo "md5 $(md5sum "$RB" | cut -c1-32) sql/rollback/zella_voice_samples_rollback.sql"
echo; [ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
