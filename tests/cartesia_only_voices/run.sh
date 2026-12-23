#!/usr/bin/env bash
# Cartesia voices only (owner, 21 Dec 2026, D-335), sql/zella_cartesia_only_voices.sql.
# BEFORE=1 runs the same checks with a file that changes nothing, to show they fail without it.
# The fixture first sets production's exact voice settings (read 21 Dec 2026). Checks: refuses repeatable read and any
# value that isn't production's; refuses while a business voice isn't Cartesia; then Katie is the default, the provider is
# Cartesia, the ElevenLabs model is cleared and only the six Cartesia voices stay approved; a business without its own
# voice gets Katie on calls (zella_assistant_config sends Vapi's CartesiaVoice with sonic-3); the server refuses anything
# but Cartesia (CARTESIA_ONLY: provider, list, default voice, business voice; an ElevenLabs voice can't be saved);
# applies twice; rollback exact, refuses drift, twice; applies again. Isolated server only (tests/lib/aiphone_fixtures.sh);
# never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_cartesia_only_voices   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zcov_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcov_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
. "$REPO/tests/lib/aiphone_fixtures.sh"
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_cartesia_only_voices.sql"; RB="$REPO/sql/rollback/zella_cartesia_only_voices_rollback.sql"
if ! zown_now; then
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
fi
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
err() { "${P[@]}" -c "$1" 2>&1 | code; }
as() { "${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" 2>&1 | code; }
KATIE=f786b574-daa5-4673-aa0c-cbe3e8534c02
if ! zown_now; then
PROD_CHOICES='[{"id": "burt", "name": "Burt"}, {"id": "marissa", "name": "Marissa"}, {"id": "andrea", "name": "Andrea"}, {"id": "sarah", "name": "Sarah"}, {"id": "phillip", "name": "Phillip"}, {"id": "steve", "name": "Steve"}, {"id": "joseph", "name": "Joseph"}, {"id": "myra", "name": "Myra"}, {"id": "paula", "name": "Paula"}, {"id": "ryan", "name": "Ryan"}, {"id": "drew", "name": "Drew"}, {"id": "paul", "name": "Paul"}, {"id": "mrb", "name": "Mr B"}, {"id": "matilda", "name": "Matilda"}, {"id": "mark", "name": "Mark"}, {"id": "f786b574-daa5-4673-aa0c-cbe3e8534c02", "name": "Katie", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "228fca29-3a0a-435c-8728-5cb483251068", "name": "Kiefer", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "9626c31c-bec5-4cca-baa8-f8ba9e84c8bc", "name": "Jacqueline", "gender": "female", "language": "en", "provider": "cartesia"}, {"id": "a167e0f3-df7e-4d52-a9c3-f949145efdab", "name": "Blake", "gender": "male", "language": "en", "provider": "cartesia"}, {"id": "5c5ad5e7-1020-476b-8b91-fdcbe9cc313c", "name": "Daniela", "gender": "female", "language": "es", "provider": "cartesia"}, {"id": "15d0c2e2-8d29-44c3-be23-d585d5f154a1", "name": "Pedro", "gender": "male", "language": "es", "provider": "cartesia"}]'
fi
setprod() { q "insert into public.platform_settings (key, value) values ('voice_tts_provider', '\"11labs\"'), ('voice_tts_model', '\"eleven_v4_turbo\"'), ('voice_tts_voice_id', '\"burt\"'),
               ('voice_cartesia_model', '\"sonic-3\"'), ('voice_tts_choices', '$PROD_CHOICES')
             on conflict (key) do update set value = excluded.value" > /dev/null; }
fp() { q "select coalesce(string_agg(key || '=' || value::text, ' ' order by key), '') from public.platform_settings where key in ('voice_tts_provider', 'voice_tts_model', 'voice_tts_voice_id', 'voice_tts_choices', 'voice_cartesia_model')"
       q "select count(*) from pg_trigger where tgname = 'zella_voice_cartesia_only'"; q "select count(*) from pg_proc where proname = 'zella_voice_cartesia_only_trg'"; q "select count(*) from public.zella_migration_values where migration = 'zella_cartesia_only_voices'"; }
setting() { q "select value::text from public.platform_settings where key = '$1'"; }

O=ce000000-0000-0000-0000-000000000001; B=ce000000-0000-0000-0000-0000000000b1
if ! zown_now; then
setprod
fi
q "insert into auth.users (id, email, invited_at) values ('$O', 'voice-owner@test.invalid', now());
   insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$B', 'Voice Test', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550501', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$B', '$O', 'owner', 'active')" > /dev/null || { bad "fixtures"; finish; exit 1; }
if ! zown_now; then
FP0=$(fp)

[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$REPO/sql/zella_cartesia_only_voices.sql" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read"
q "update public.platform_settings set value = '\"marissa\"' where key = 'voice_tts_voice_id'" > /dev/null
[ "$("${P[@]}" -f "$REPO/sql/zella_cartesia_only_voices.sql" 2>&1 | code)|$(setting voice_tts_provider)" = 'VERSION_MISMATCH|"11labs"' ] && ok "a value that isn't production's: refused, nothing changed" || bad "value guard"
setprod
q "insert into public.business_voice (business_id, voice_id, provider, updated_at) values ('$B', 'marissa', '11labs', now())" > /dev/null
[ "$("${P[@]}" -f "$REPO/sql/zella_cartesia_only_voices.sql" 2>&1 | code)" = VERSION_MISMATCH ] && ok "a business with an ElevenLabs voice: refused" || bad "business voice guard"
q "delete from public.business_voice where business_id = '$B'" > /dev/null

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
fi
[ "$(setting voice_tts_voice_id)|$(setting voice_tts_provider)|$(setting voice_tts_model)|$(setting voice_cartesia_model)" = "\"$KATIE\"|\"cartesia\"|null|\"sonic-3\"" ] \
  && ok "Katie is the default voice, the provider is Cartesia, the ElevenLabs model is cleared, sonic-3 stays" || bad "settings: $(setting voice_tts_voice_id) $(setting voice_tts_provider) $(setting voice_tts_model)"
[ "$(q "select string_agg(c ->> 'name', ',' order by n) from jsonb_array_elements(public.zella_voice_choices()) with ordinality x(c, n)")" = "Katie,Kiefer,Jacqueline,Blake,Daniela,Pedro" ] \
  && [ "$(q "select count(*) from jsonb_array_elements(public.zella_voice_choices()) c where c ->> 'provider' <> 'cartesia'")" = 0 ] \
  && ok "only the six Cartesia voices are approved" || bad "choices: $(q "select public.zella_voice_choices()")"
V=$(q "select (public.zella_assistant_config('$B') #> '{assistant,voice}')::text" 2>&1)
[ "$(q "select (j ->> 'provider') || '|' || (j ->> 'voiceId') || '|' || (j ->> 'model') from (select '$V'::jsonb j) x" 2>/dev/null)" = "cartesia|$KATIE|sonic-3" ] \
  && ok "a business without its own voice gets Katie on calls (Vapi's CartesiaVoice, sonic-3)" || bad "assistant voice: $V"
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply"
fi
[ "$(err "update public.platform_settings set value = '\"11labs\"' where key = 'voice_tts_provider'")" = CARTESIA_ONLY ] && ok "the provider can't go back to ElevenLabs" || bad "provider guard"
[ "$(err "update public.platform_settings set value = value || '[{\"id\": \"burt\", \"name\": \"Burt\"}]'::jsonb where key = 'voice_tts_choices'")" = CARTESIA_ONLY ] && ok "an ElevenLabs voice can't join the approved list" || bad "list guard"
[ "$(err "update public.platform_settings set value = '[]'::jsonb where key = 'voice_tts_choices'")" = CARTESIA_ONLY ] && ok "the approved list can't be emptied" || bad "empty list accepted"
[ "$(err "update public.platform_settings set value = (select jsonb_agg(c) from jsonb_array_elements(value) c where c ->> 'id' <> '$KATIE') where key = 'voice_tts_choices'")" = CARTESIA_ONLY ] && ok "the list can't drop the default voice (Katie)" || bad "list without the default accepted"
L0=$(setting voice_tts_choices)
[ "$(err "update public.platform_settings set value = (select jsonb_agg(c order by n) from jsonb_array_elements(value) with ordinality x(c, n) where c ->> 'name' <> 'Blake') where key = 'voice_tts_choices'")" = "" ] && ok "a voice nobody uses can still leave the list" || bad "valid narrowing refused"
q "update public.platform_settings set value = '$L0'::jsonb where key = 'voice_tts_choices'" > /dev/null
[ "$(err "insert into public.business_voice (business_id, voice_id, provider, updated_at) values ('$B', '00000000-0000-4000-8000-000000000000', 'cartesia', now())")" = CARTESIA_ONLY ] && ok "a business voice must be on the approved list" || bad "business voice off the list accepted"
[ "$(err "update public.platform_settings set value = '\"burt\"' where key = 'voice_tts_voice_id'")" = CARTESIA_ONLY ] && ok "the default can't be a voice that isn't an approved Cartesia voice" || bad "default guard"
[ "$(err "insert into public.business_voice (business_id, voice_id, provider, updated_at) values ('$B', 'burt', '11labs', now())")" = CARTESIA_ONLY ] && ok "a business voice from ElevenLabs is refused" || bad "business voice trigger"
[ "$(as "$O" "select public.zella_business_voice_save('$B', 'burt')")" = UNKNOWN_VOICE ] && ok "an owner can't save an ElevenLabs voice" || bad "owner save burt: $(as "$O" "select public.zella_business_voice_save('$B', 'burt')")"
[ "$(as "$O" "select public.zella_business_voice_save('$B', '228fca29-3a0a-435c-8728-5cb483251068')")" = "" ] && [ "$(q "select provider from public.business_voice where business_id = '$B'")" = cartesia ] \
  && ok "an owner can save a Cartesia voice (Kiefer)" || bad "owner save kiefer: $(as "$O" "select public.zella_business_voice_save('$B', '228fca29-3a0a-435c-8728-5cb483251068')")"
[ "$(err "update public.platform_settings set value = (select jsonb_agg(c) from jsonb_array_elements(value) c where c ->> 'name' <> 'Kiefer') where key = 'voice_tts_choices'")" = CARTESIA_ONLY ] && ok "the list can't drop a voice a business uses (Kiefer)" || bad "list dropped a used voice"
q "delete from public.business_voice where business_id = '$B'" > /dev/null
# rollback
q "update public.platform_settings set value = 'null' where key = 'voice_tts_voice_id'" > /dev/null
if ! zown_now; then
[ "$("${P[@]}" -f "$RB" 2>&1 | code)" = ROLLBACK_DRIFT ] && ok "rollback refuses drifted settings" || bad "rollback drift"
q "update public.platform_settings set value = '\"$KATIE\"' where key = 'voice_tts_voice_id'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback is exact (settings, guard, saved values)" || bad "rollback not exact: $(fp)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$FP0" ] && ok "rollback twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting voice_tts_provider)" = '"cartesia"' ] && ok "applies again after the rollback" || bad "reapply"
fi
finish
