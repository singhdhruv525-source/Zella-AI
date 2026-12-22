#!/bin/bash
# The default greetings say "Zella Voice" in full (sql/zella_greeting_brand.sql; NN-12, BRD-1).
# Industry defaults and draft businesses' greetings that still equal their industry's old default are rewritten; a
# greeting anyone customized, a live business's greeting and anything else are left as they are (DB-5). Running it
# twice changes nothing; the rollback puts the old text back exactly.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_greeting_brand}
ZOWN_ONLY_BEFORE="the file rewrote stored greetings once and left nothing behind to check; later files have changed the same texts since"
. "$REPO/tests/lib/own_state.sh" zella_greeting_brand
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1   # this shell too: no PGHOSTADDR reaches psql below
trap 'for d in "$DB"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_greeting_brand.sql"; RB="$REPO/sql/rollback/zella_greeting_brand_rollback.sql"
[ -f "$F" ] && [ -f "$RB" ] || { echo "FAIL the migration and its rollback exist"; echo "1 failed"; exit 1; }
# (never truncate: append only tables that belong to a business refuse it)
q "delete from public.industries" > /dev/null || { echo "FAIL clearing the industries"; exit 1; }
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }   # production's 28 configurations
NEW_DENTAL="Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help you today?"
OLD_DENTAL="Thank you for calling. I'm Zella, your virtual dental receptionist. How can I help you today?"
OLD_SALON="Thank you for calling. I'm Zella, your virtual salon receptionist. How can I help you today?"
lit() { printf "'%s'" "${1//\'/\'\'}"; }
ig() { q "select c.terminology #>> '{voice,greeting}' from public.industry_configurations c join public.industries i on i.id = c.industry_id where i.slug = '$1'"; }
bg() { q "select voice_config ->> 'greeting' from public.ai_agent_configs where business_id = '$1'"; }
lg() { q "select greeting from public.business_languages where business_id = '$1'"; }
snap() { q "select md5(string_agg(x, '|' order by x)) from (
  select i.slug || '=' || coalesce(c.terminology::text, '') as x from public.industry_configurations c join public.industries i on i.id = c.industry_id
  union all select business_id || '=' || coalesce(voice_config::text, '') from public.ai_agent_configs
  union all select business_id || '=' || coalesce(greeting, '') from public.business_languages) s"; }
OLDCOUNT=$(q "select count(*) from public.industry_configurations where terminology #>> '{voice,greeting}' like '%I''m Zella%'")
[ "$OLDCOUNT" = 28 ] && ok "production's 28 industry defaults say \"I'm Zella\" before" || bad "before: $OLDCOUNT"

# an admin customized the plumbing default (still with the old name): it stays theirs
q "update public.industry_configurations c set terminology = jsonb_set(terminology, '{voice,greeting}', '\"Plumbing line. I''m Zella, ask me anything.\"') from public.industries i where i.id = c.industry_id and i.slug = 'plumbing'" > /dev/null
DEN=$(q "select id from public.industries where slug = 'dental'")
mk() { local b a; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, is_active) values ('$1', '$DEN', '$2', $3) returning id" | head -1)
  a=$(q "insert into public.ai_agents (business_id, name, agent_type) values ('$b', 'Receptionist', 'receptionist') returning id" | head -1)
  q "insert into public.ai_agent_configs (agent_id, business_id, voice_config) values ('$a', '$b', jsonb_build_object('greeting', $(lit "$4"), 'language', 'en-US'))" > /dev/null
  q "insert into public.business_languages (business_id, primary_language, extra_languages, greeting) values ('$b', 'en-US', '{}', $(lit "$4"))" > /dev/null
  echo "$b"; }
BA=$(mk 'Draft Default Dental' ai_setup false "$OLD_DENTAL")            # draft with the untouched default: fixed
BB=$(mk 'Draft Custom Dental' ai_setup false "Hi, I'm Zella at Smile Dental. How can I help?")   # customized: untouched
BC=$(mk 'Live Default Dental' active true "$OLD_DENTAL")                 # live: never changed here (NN-3)
BD=$(mk 'Draft Other Default' owner_setup false "$OLD_SALON")            # another industry's default text: not this one's
BE=$(mk 'Draft Half Default' ai_setup false "$OLD_DENTAL")               # receptionist already new, language still old
q "update public.ai_agent_configs set voice_config = jsonb_set(voice_config, '{greeting}', to_jsonb($(lit "$NEW_DENTAL")::text)) where business_id = '$BE'" > /dev/null
BEFORE=$(snap)

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
[ "$(ig dental)" = "$NEW_DENTAL" ] && ok "dental default: the brand phrase replaced, the rest kept" || bad "dental: $(ig dental)"
[ "$(ig automotive)" = "Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help you with your vehicle today?" ] && ok "automotive keeps its own closing question" || bad "automotive: $(ig automotive)"
[ "$(ig legal)" = "Thank you for contacting our office. You're speaking with the Zella Voice AI receptionist. How can I assist you today?" ] && ok "legal keeps its own opening" || bad "legal: $(ig legal)"
[ "$(ig landscaping-lawn-care)" = "Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help?" ] && ok "landscaping's different wording is matched too" || bad "landscaping: $(ig landscaping-lawn-care)"
LEFT=$(q "select string_agg(i.slug, ',') from public.industry_configurations c join public.industries i on i.id = c.industry_id where c.terminology #>> '{voice,greeting}' ~ 'I''m Zella|Zella AI|Zella,'")
[ "$LEFT" = plumbing ] && ok "27 industry defaults fixed; only the admin's customized plumbing greeting still has its own words" || bad "left: $LEFT"
[ "$(ig plumbing)" = "Plumbing line. I'm Zella, ask me anything." ] && ok "a customized industry greeting is untouched" || bad "plumbing: $(ig plumbing)"
FIXED=$(q "select count(*) from public.industry_configurations where terminology #>> '{voice,greeting}' like '%the Zella Voice AI receptionist%'")
[ "$FIXED" = 27 ] && ok "27 industries now say \"the Zella Voice AI receptionist\"" || bad "fixed: $FIXED"
[ "$(bg "$BA")|$(lg "$BA")" = "$NEW_DENTAL|$NEW_DENTAL" ] && ok "a draft still on its industry's default: receptionist and language greeting fixed" || bad "draft A: $(bg "$BA") / $(lg "$BA")"
[ "$(bg "$BB")|$(lg "$BB")" = "Hi, I'm Zella at Smile Dental. How can I help?|Hi, I'm Zella at Smile Dental. How can I help?" ] && ok "a customized draft greeting is untouched (DB-5)" || bad "draft B: $(bg "$BB")"
[ "$(bg "$BC")|$(lg "$BC")" = "$OLD_DENTAL|$OLD_DENTAL" ] && ok "a live business is untouched (its assistant changes only with the owner's approval)" || bad "live C: $(bg "$BC")"
[ "$(bg "$BD")" = "$OLD_SALON" ] && ok "a draft holding another industry's default is untouched" || bad "draft D: $(bg "$BD")"
[ "$(bg "$BE")|$(lg "$BE")" = "$NEW_DENTAL|$NEW_DENTAL" ] && [ "$(q "select concat_ws('/', new_data ->> 'receptionist', new_data ->> 'language', jsonb_array_length(new_data -> 'config_ids')) from public.audit_logs where action = 'receptionist.greeting_rebranded' and business_id = '$BE'")" = "false/true/0" ] \
  && ok "a draft with only its language greeting on the old default: that one row changed, and the audit names it" || bad "draft E: $(bg "$BE") / $(lg "$BE")"
[ "$(q "select voice_config ->> 'language' from public.ai_agent_configs where business_id = '$BA'")" = en-US ] && ok "the rest of the voice settings stay" || bad "voice_config other keys"
AUD=$(q "select count(*) filter (where action = 'industry.greeting_rebranded') || '/' || count(*) filter (where action = 'receptionist.greeting_rebranded' and business_id = '$BA') from public.audit_logs")
[ "$AUD" = "27/1" ] && ok "audited: one row per industry and per draft changed, before and after" || bad "audit: $AUD"

[ "$(q "select count(distinct created_at) from public.audit_logs where action = 'industry.greeting_rebranded'")" = 27 ] \
  && ok "each audit row carries its own write time (clock_timestamp), not the transaction start, so audit order follows the locks" || bad "audit times: $(q "select count(distinct created_at) from public.audit_logs where action = 'industry.greeting_rebranded'")"
[ "$(q "select bool_and((a.new_data ->> 'updated_at')::timestamptz = c.updated_at) from public.audit_logs a join public.industry_configurations c on c.industry_id = a.entity_id where a.action = 'industry.greeting_rebranded'")" = t ] \
  && [ "$(q "select (new_data ->> 'language_updated_at')::timestamptz = l.updated_at from public.audit_logs a, public.business_languages l where a.action = 'receptionist.greeting_rebranded' and a.business_id = '$BA' and l.business_id = '$BA'")" = t ] \
  && ok "the audit rows record each industry default's and language row's updated_at as the migration wrote it" || bad "updated_at not recorded for industries or languages"
AFTER=$(snap); ROWS=$(q "select count(*) from public.audit_logs")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && [ "$(q "select count(*) from public.audit_logs")" = "$ROWS" ] && ok "running it twice changes and records nothing" || bad "second run"

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "the rollback restores the old text exactly (industries, drafts, languages)" || bad "rollback: $(ig dental)"
[ "$(ig dental)" = "$OLD_DENTAL" ] && [ "$(bg "$BA")" = "$OLD_DENTAL" ] && ok "dental and the draft say the old text again" || bad "rollback text"
[ "$(bg "$BE")|$(lg "$BE")" = "$NEW_DENTAL|$OLD_DENTAL" ] && ok "the rollback restores only the row the migration changed (language), not the receptionist greeting it left" || bad "rollback E: $(bg "$BE") / $(lg "$BE")"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same result" || bad "re-apply"

# a greeting changed to something else after the migration: the rollback leaves it (never rewrites a customization)
q "update public.ai_agent_configs set voice_config = jsonb_set(voice_config, '{greeting}', '\"Our own words now.\"') where business_id = '$BA'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(bg "$BA")" = "Our own words now." ] && [ "$(lg "$BA")" = "$OLD_DENTAL" ] \
  && ok "the rollback succeeds, leaves a greeting customized since and restores the language greeting" || bad "rollback with a customization: $(bg "$BA") / $(lg "$BA")"
"${P[@]}" -f "$F" > /dev/null 2>&1

# a language row replaced after the migration (zella_config_migration_restore deletes the row and inserts a snapshot
# copy): a row written since that holds the new text is not the migration's and stays; a restored copy of the very row
# the migration wrote is still put back
BR=$(mk 'Draft Replaced Language' ai_setup false "$OLD_DENTAL"); BS=$(mk 'Draft Restored Copy' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "insert into public.config_migration_snapshots (business_id, languages) select '$BS', to_jsonb(l) from public.business_languages l where l.business_id = '$BS'" > /dev/null
q "insert into public.config_migration_snapshots (business_id, languages) values ('$BR', jsonb_build_object('business_id', '$BR', 'primary_language', 'en-US', 'extra_languages', '[]'::jsonb, 'greeting', $(lit "$NEW_DENTAL")::text, 'updated_at', now()))" > /dev/null
q "select public.zella_config_migration_restore(id) from public.config_migration_snapshots where business_id in ('$BR', '$BS')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(bg "$BR")|$(lg "$BR")" = "$OLD_DENTAL|$NEW_DENTAL" ] \
  && ok "the rollback leaves a language row recreated since with the new text (not the migration's row)" || bad "replaced language row: $(bg "$BR") / $(lg "$BR")"
[ "$(bg "$BS")|$(lg "$BS")" = "$OLD_DENTAL|$OLD_DENTAL" ] && ok "the rollback still restores a restored copy of the row the migration wrote" || bad "restored copy: $(bg "$BS") / $(lg "$BS")"
"${P[@]}" -f "$F" > /dev/null 2>&1

# two runs change different rows of one draft: run 1 its receptionist greeting, run 2 only a language row added since.
# The rollback restores both (every run not undone yet), not only the rows of the latest audit row
BM=$(mk 'Draft Two Runs' ai_setup false "$OLD_DENTAL")
q "delete from public.business_languages where business_id = '$BM'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1
q "insert into public.business_languages (business_id, primary_language, extra_languages, greeting) values ('$BM', 'en-US', '{}', $(lit "$OLD_DENTAL"))" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1
RUNS=$(q "select count(*) from public.audit_logs where action = 'receptionist.greeting_rebranded' and business_id = '$BM'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$RUNS" = 2 ] && [ "$(bg "$BM")|$(lg "$BM")" = "$OLD_DENTAL|$OLD_DENTAL" ] \
  && ok "the rollback restores the rows of every run not undone yet (run 1's receptionist, run 2's language row)" || bad "two runs: runs=$RUNS $(bg "$BM") / $(lg "$BM")"
"${P[@]}" -f "$F" > /dev/null 2>&1

# run 1 changes both greetings, then the language row is put back and run 2 changes only it: each row is counted once
# by its final outcome, so the undo says restored 2, skipped 0, with no "left as it is" notice (#182 4794949514)
BN=$(mk 'Draft Both Then Language' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.business_languages set greeting = $(lit "$OLD_DENTAL") where business_id = '$BN'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1
OUT=$("${P[@]}" -f "$RB" 2>&1); RC=$?
UNDO=$(q "select (new_data ->> 'restored') || '/' || (new_data ->> 'skipped') from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BN' order by created_at desc limit 1")
[ $RC = 0 ] && [ "$(bg "$BN")|$(lg "$BN")" = "$OLD_DENTAL|$OLD_DENTAL" ] && [ "$UNDO" = 2/0 ] && ! grep -q "$BN.*language row" <<< "$OUT" \
  && ok "two runs over the same language row: the undo counts each row once (restored 2, skipped 0) and names nothing as left" || bad "row counts: $UNDO / $(grep "$BN" <<< "$OUT")"
"${P[@]}" -f "$F" > /dev/null 2>&1

# a draft the migration changed that has gone live since: the rollback leaves its live assistant as it is (NN-3), names
# it in a notice for the owner and records no undo for it, so it stays eligible if the owner later approves
BL=$(mk 'Draft Then Live' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.businesses set onboarding_status = 'active', is_active = true where id = '$BL'" > /dev/null
RBOUT=$("${P[@]}" -f "$RB" 2>&1); RBRC=$?
[ $RBRC = 0 ] && [ "$(bg "$BL")|$(lg "$BL")" = "$NEW_DENTAL|$NEW_DENTAL" ] && [ "$(ig dental)" = "$OLD_DENTAL" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BL'")" = 0 ] \
  && grep -q "$BL" <<< "$RBOUT" \
  && ok "the rollback leaves a business that went live since, names it for the owner, and still restores the rest" || bad "live since: $(bg "$BL") / $(lg "$BL") rc=$RBRC"
"${P[@]}" -f "$F" > /dev/null 2>&1

# a draft saved its receptionist after the migration with the same new text (the setup save writes the greeting and
# updated_at): that write is the draft's own, so the rollback leaves it and names it, and still restores the language row
BW=$(mk 'Draft Saved Same Text' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
[ "$(q "select (new_data -> 'config_updated_at' ->> c.id::text)::timestamptz = c.updated_at from public.audit_logs a, public.ai_agent_configs c
     where a.action = 'receptionist.greeting_rebranded' and a.business_id = '$BW' and c.business_id = '$BW'")" = t ] \
  && ok "the audit row records each receptionist configuration's updated_at as the migration wrote it" || bad "config_updated_at not recorded"
q "update public.ai_agent_configs set voice_config = jsonb_set(voice_config, '{greeting}', to_jsonb($(lit "$NEW_DENTAL")::text)), updated_at = now() where business_id = '$BW'" > /dev/null
RBOUT=$("${P[@]}" -f "$RB" 2>&1); RBRC=$?
[ $RBRC = 0 ] && [ "$(bg "$BW")|$(lg "$BW")" = "$NEW_DENTAL|$OLD_DENTAL" ] && grep -q "$BW" <<< "$RBOUT" \
  && ok "the rollback leaves a receptionist greeting the draft saved since, even with the same text, names it, and restores the language row" || bad "saved same text: $(bg "$BW") / $(lg "$BW") rc=$RBRC"
[ "$(q "select (new_data ->> 'restored') || '/' || (new_data ->> 'skipped') from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BW' order by created_at desc limit 1")" = 1/1 ] \
  && ok "the undo row counts what it restored and what it left (1 restored, 1 skipped)" || bad "undo counts: $(q "select new_data from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BW' order by created_at desc limit 1")"
"${P[@]}" -f "$F" > /dev/null 2>&1
# a draft whose receptionist and language greetings were both saved again since: nothing is restored, so no undo row
BN=$(mk 'Draft Nothing To Undo' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.ai_agent_configs set voice_config = jsonb_set(voice_config, '{greeting}', to_jsonb($(lit "$NEW_DENTAL")::text)), updated_at = now() where business_id = '$BN';
   update public.business_languages set greeting = $(lit "$NEW_DENTAL"), updated_at = now() where business_id = '$BN'" > /dev/null
RBOUT=$("${P[@]}" -f "$RB" 2>&1)
[ "$(q "select count(*) from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BN'")" = 0 ] && [ "$(bg "$BN")|$(lg "$BN")" = "$NEW_DENTAL|$NEW_DENTAL" ] && grep -q "$BN" <<< "$RBOUT" \
  && ok "a rollback that restores nothing for a draft writes no undo row for it (and names it)" || bad "empty undo: $(q "select count(*) from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BN'")"
"${P[@]}" -f "$F" > /dev/null 2>&1

# an operator writes the same new text to an industry default after the migration (its updated_at moves): that write is
# theirs, so the rollback leaves it and names it, and still restores every other industry
q "update public.industry_configurations c set terminology = jsonb_set(c.terminology, '{voice,greeting}', to_jsonb($(lit "$NEW_DENTAL")::text)), updated_at = clock_timestamp()
   from public.industries i where i.id = c.industry_id and i.slug = 'dental'" > /dev/null
RBOUT=$("${P[@]}" -f "$RB" 2>&1); RBRC=$?
[ $RBRC = 0 ] && [ "$(ig dental)" = "$NEW_DENTAL" ] && [ "$(ig legal)" = "Thank you for contacting our office. I'm Zella, your virtual legal receptionist. How can I assist you today?" ] && grep -q "dental" <<< "$RBOUT" \
  && ok "the rollback leaves an industry default an operator wrote since, even with the same text, names it, and restores the others" || bad "industry written since: $(ig dental) rc=$RBRC"
q "update public.industry_configurations c set terminology = jsonb_set(c.terminology, '{voice,greeting}', to_jsonb($(lit "$OLD_DENTAL")::text))
   from public.industries i where i.id = c.industry_id and i.slug = 'dental'" > /dev/null   # back to the old default for the checks below
"${P[@]}" -f "$F" > /dev/null 2>&1

# a draft going live while the migration runs: the migration waits for the activation and then leaves it (NN-3). A
# deterministic barrier (4794912742): a controller session holds an advisory lock; the activation updates the row, then
# waits for that lock; the migration is then seen waiting for the row before the controller lets the activation commit.
# A step that doesn't happen in time fails the check, never passes it.
BX=$(mk 'Draft Going Live' ai_setup false "$OLD_DENTAL")
seen() { local n; for n in $(seq 200); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid() and $1")" -ge 1 ] && return 0; sleep 0.05; done; return 1; }
"${P[@]}" -c "select pg_advisory_lock(7780); select pg_sleep(120)" > /dev/null 2>&1 &
CTL=$!; seen "query like '%pg_advisory_lock(7780)%' and wait_event = 'PgSleep'"; S0=$?
"${P[@]}" -c "begin; update public.businesses set onboarding_status = 'active', is_active = true where id = '$BX'; select pg_advisory_xact_lock(7780); commit;" > /dev/null 2>&1 &
ACT=$!; seen "wait_event = 'advisory' and query like '%onboarding_status = ''active''%'"; S1=$?
"${P[@]}" -f "$F" > /dev/null 2>&1 &
MIGP=$!; seen "wait_event_type = 'Lock' and wait_event <> 'advisory' and query like '%zella_greeting_brand%'"; S2=$?
q "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and query like '%pg_advisory_lock(7780)%' and query not like '%pg_terminate_backend%'" > /dev/null
wait "$ACT"; ACTRC=$?; wait "$MIGP"; MIG=$?; wait "$CTL" 2>/dev/null
[ $S0 = 0 ] && [ $S1 = 0 ] && [ $S2 = 0 ] && [ $ACTRC = 0 ] && [ $MIG = 0 ] && [ "$(bg "$BX")|$(lg "$BX")" = "$OLD_DENTAL|$OLD_DENTAL" ] \
  && ok "a business activated while the migration runs keeps its greeting (the migration is seen waiting, then sees it live)" || bad "activated during the migration: barrier $S0/$S1/$S2 rc $ACTRC/$MIG $(bg "$BX")"

# the not-yet-applied Hotels seed now writes the new wording
"${P[@]}" -f "$REPO/sql/zella_industry_hotels.sql" > /dev/null 2>&1
HOT=$(ig hotels)
[ "$HOT" = "Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help with your stay today?" ] && ok "the Hotels seed's default says Zella Voice" || bad "hotels: $HOT"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(ig hotels)" = "$HOT" ] && [ "$(ig dental)" = "$OLD_DENTAL" ] \
  && ok "the rollback leaves Hotels (seeded with the new text, never changed by the migration) and restores the others" || bad "rollback hotels: $(ig hotels)"
"${P[@]}" -f "$F" > /dev/null 2>&1

# a second apply that changes only the language greeting records no config ids: the rollback still restores the
# receptionist greeting the first apply changed (it reads every rebrand audit since the last undo, not only the latest)
BF=$(mk 'Draft Two Applies' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.business_languages set greeting = $(lit "$OLD_DENTAL") where business_id = '$BF'" > /dev/null   # the owner puts the old default back
"${P[@]}" -f "$F" > /dev/null 2>&1
[ "$(q "select string_agg(jsonb_array_length(new_data -> 'config_ids')::text, ',' order by created_at) from public.audit_logs where action = 'receptionist.greeting_rebranded' and business_id = '$BF'")" = "1,0" ] \
  && ok "two applies: the second audit names no receptionist config" || bad "two applies audit"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(bg "$BF")|$(lg "$BF")" = "$OLD_DENTAL|$OLD_DENTAL" ] \
  && ok "the rollback restores the receptionist greeting an earlier apply changed, not only the latest audit's rows" || bad "two applies rollback: $(bg "$BF") / $(lg "$BF")"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(bg "$BF")|$(lg "$BF")" = "$OLD_DENTAL|$OLD_DENTAL" ] && ok "and runs twice" || bad "two applies second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1

# a draft the migration changed that went live since: the rollback never changes a live assistant (NN-3)
BG=$(mk 'Draft Then Live' ai_setup false "$OLD_DENTAL")
"${P[@]}" -f "$F" > /dev/null 2>&1
q "update public.businesses set onboarding_status = 'active', is_active = true where id = '$BG'" > /dev/null
OUT=$("${P[@]}" -f "$RB" 2>&1); RC=$?
[ $RC = 0 ] && [ "$(bg "$BG")|$(lg "$BG")" = "$NEW_DENTAL|$NEW_DENTAL" ] && [ "$(bg "$BF")|$(lg "$BF")" = "$OLD_DENTAL|$OLD_DENTAL" ] \
  && ok "the rollback leaves a business that went live since (both greetings) and still restores the drafts" || bad "live since: $(bg "$BG") / $(lg "$BG")"
echo "$OUT" | grep -q "live" && ok "and names the skipped live business in a notice" || bad "live notice: $OUT"
[ "$(q "select count(*) from public.audit_logs where action = 'receptionist.greeting_rebrand_undone' and business_id = '$BG'")" = 0 ] \
  && ok "a skipped live business gets no undo audit row" || bad "live undo audit"
"${P[@]}" -f "$F" > /dev/null 2>&1

# no seed or migration that isn't applied yet still says "I'm Zella" in a greeting (applied ones are fixed by this migration)
STATIC=$(grep -rlE "I'{1,2}m Zella" "$REPO/sql" "$REPO/n8n/src" | grep -v -e "/zella_more_industries.sql$" -e "/zella_greeting_brand.sql$" -e "/rollback/zella_greeting_brand_rollback.sql$" | sed "s|$REPO/||")
[ -z "$STATIC" ] && ok "no other file in sql/ or n8n/src/ says \"I'm Zella\"" || bad "still in: $STATIC"
echo "$fails failed"; [ $fails -eq 0 ]
