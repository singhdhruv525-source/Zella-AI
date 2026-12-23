#!/bin/bash
# The industry launch gate (sql/zella_industry_launch_gate.sql; ADMIN_GAPS #8, BIZ-8, owner decisions I4, I5, L6).
# A business is created in, or moved to, an industry only when the industry is launched, or in pilot and the business
# carries the pilot flag. Healthcare and dental stay closed (not launched).
#   BEFORE=1 tests/industry_launch_gate/run.sh   the behavior checks on today's state plus wt-ind's columns (they fail)
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_industry_launch_gate}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_industry_launch_gate   # applied (sql/MANIFEST): the state before it, then production now
trap 'for d in "$DB"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | grep -v '^$' | head -1; }   # (the lock select prints an empty row first)
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_industry_launch_gate.sql"; RB="$REPO/sql/rollback/zella_industry_launch_gate_rollback.sql"
# (never truncate: append only tables that belong to a business refuse it)
"${P[@]}" -c "delete from public.industries" > /dev/null || { echo "FAIL clearing the industries"; exit 1; }
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
# the expand block of wt-ind's sql/zella_admin_industries.sql (claude/admin-industries-page), verbatim in effect: the
# same three columns and two checks, created only when absent; regulated set by preset key only when key is new
WTIND="alter table public.industries add column if not exists key text;
  alter table public.industries add column if not exists launch_state text not null default 'not_launched';
  alter table public.industries add column if not exists regulated boolean not null default false;
  do \$\$ begin
  if not exists (select 1 from pg_constraint where conname = 'industries_launch_state_check' and conrelid = 'public.industries'::regclass) then
    alter table public.industries add constraint industries_launch_state_check check (launch_state in ('not_launched','pilot','launched'));
  end if; end \$\$;"
fn() { q "select md5(pg_get_functiondef('public.zella_create_business_draft(jsonb)'::regprocedure))"; }
LIVE=$(fn)
state() { echo "$(q "select count(*) from pg_trigger where tgname = 'zella_business_industry_gate_trg'")/$(q "select count(*) from information_schema.columns where table_name = 'businesses' and column_name = 'industry_pilot'")/$(q "select count(*) from information_schema.columns where table_name = 'industries' and column_name in ('launch_state','regulated')")/$(q "select count(*) from pg_proc where proname = 'zella_admin_business_pilot_set'")"; }

if ! zown_now; then
if [ -n "${BEFORE:-}" ]; then
  q "$WTIND" > /dev/null
else
  [ "$(state)" = 0/0/0/0 ] || bad "a clean database to start with: $(state)"
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 1/1/2/1 ] && ok "applies (trigger, pilot flag, launch state and regulated, pilot function)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; echo "$fails failed"; exit 1; }
  AFTER=$(fn)
  [ "$(q "select string_agg(slug, ',' order by slug) from public.industries where regulated")" = "childcare,dental,financial-services,healthcare,insurance,legal" ] \
    && ok "regulated set for the BIZ-8 industries when the column is added (I4)" || bad "regulated: $(q "select string_agg(slug, ',' order by slug) from public.industries where regulated")"
  # L7 (owner, 2 Dec 2026): every industry launched except the six regulated ones, by stable key, audited
  [ "$(q "select string_agg(slug, ',' order by slug) from public.industries where launch_state = 'not_launched'")" = "childcare,dental,financial-services,healthcare,insurance,legal" ] \
    && [ "$(q "select count(*) from public.industries where launch_state = 'launched'")" = 22 ] && ok "L7: 22 industries launched; healthcare, dental, legal, financial services, insurance and childcare stay not launched" \
    || bad "L7 states: $(q "select string_agg(slug || '=' || launch_state, ',' order by slug) from public.industries")"
  [ "$(q "select count(*) from public.audit_logs where action = 'industry.status_changed' and new_data ->> 'migration' = 'zella_industry_launch_gate'")" = 22 ] && ok "L7: each launch is audited" || bad "L7 audit"
  # an industry added after the first run is not part of the reviewed set: a rerun never launches it
  q "insert into public.industries (name, slug) values ('New Trade', 'new-trade')" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 1/1/2/1 ] && [ "$(fn)" = "$AFTER" ] \
    && [ "$(q "select count(*) from public.audit_logs where action = 'industry.status_changed'")" = 22 ] && ok "applies twice, same result (no second launch or audit row)" || bad "second apply"
  [ "$(q "select launch_state from public.industries where slug = 'new-trade'")" = not_launched ] && ok "L7: a rerun launches nothing beyond the first run's set (an industry added since stays not launched)" || bad "rerun launched new-trade"
  q "delete from public.industries where slug = 'new-trade'" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/0/0 ] && [ "$(fn)" = "$LIVE" ] && ok "rollback restores zella_create_business_draft and the launch states exactly and removes what this file added" || bad "rollback: $(state) $(fn)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/0/0 ] && ok "rollback runs twice" || bad "second rollback"
  # wt-ind first, then this file: its columns are reused, nothing else changes; rollback keeps wt-ind's columns
  q "$WTIND" > /dev/null
  q "update public.industries set regulated = true where slug = 'legal'" > /dev/null
  # choices someone already made: dental keyed by its stable key, plumbing in pilot, restaurant kept not launched on purpose
  q "update public.industries set key = 'dental' where slug = 'dental'; update public.industries set launch_state = 'pilot' where slug = 'plumbing'" > /dev/null
  q "insert into public.audit_logs (action, entity_type, entity_id, old_data, new_data) select 'industry.status_changed', 'industry', id, '{\"launch_state\":\"not_launched\"}', '{\"launch_state\":\"not_launched\",\"reason\":\"Owner keeps it closed\"}' from public.industries where slug = 'restaurant'" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 1/1/2/1 ] && [ "$(q "select string_agg(slug, ',') from public.industries where regulated")" = legal ] \
    && ok "after wt-ind's columns: applies, keeps their regulated values" || bad "after wt-ind: $(state)"
  [ "$(q "select string_agg(slug || '=' || launch_state, ',' order by slug) from public.industries where slug in ('beauty-salon','dental','legal','plumbing','restaurant')")" = "beauty-salon=launched,dental=not_launched,legal=not_launched,plumbing=pilot,restaurant=not_launched" ] \
    && ok "L7 never overwrites a launch state someone set (plumbing pilot, restaurant kept closed); regulated by stable key stay closed" \
    || bad "L7 with choices: $(q "select string_agg(slug || '=' || launch_state, ',' order by slug) from public.industries where slug in ('beauty-salon','dental','legal','plumbing','restaurant')")"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/2/0 ] && [ "$(q "select string_agg(slug || '=' || launch_state, ',' order by slug) from public.industries where launch_state <> 'not_launched'")" = "plumbing=pilot" ] \
    && ok "rollback after wt-ind's columns keeps them, undoes only its own launches" || bad "rollback with wt-ind: $(state) $(q "select string_agg(slug || '=' || launch_state, ',') from public.industries where launch_state <> 'not_launched'")"
  q "delete from public.audit_logs where action = 'industry.status_changed'" > /dev/null
  "${P[@]}" -c "alter table public.industries drop column key, drop column launch_state, drop column regulated" > /dev/null
  # this file first, then wt-ind's expand block: no error, same columns
  "${P[@]}" -f "$F" > /dev/null && q "$WTIND" > /dev/null && [ "$(state)" = 1/1/2/1 ] \
    && [ "$(q "select count(*) from pg_constraint where conname = 'industries_launch_state_check'")" = 1 ] && ok "then wt-ind's expand block runs cleanly on top (same names and types)" || bad "wt-ind after: $(state)"
  "${P[@]}" -c "alter table public.industries drop column key" > /dev/null
  # a businesses.industry_pilot column that existed before this file is not this file's to remove
  "${P[@]}" -f "$RB" > /dev/null
  q "alter table public.businesses add column industry_pilot boolean not null default false" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/1/0/0 ] && ok "rollback keeps an industry_pilot column that was there before" || bad "pre-existing industry_pilot: $(state)"
  "${P[@]}" -c "alter table public.businesses drop column industry_pilot" > /dev/null
  # regulated stays while sql/zella_document_second_person.sql's guard reads it
  "${P[@]}" -f "$F" > /dev/null
  q "create function public.zella_document_review_guard() returns trigger language plpgsql as \$\$ begin return new; end \$\$" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null && [ "$(q "select count(*) from information_schema.columns where table_name = 'industries' and column_name = 'regulated'")" = 1 ] \
    && ok "rollback keeps industries.regulated while the document review guard needs it" || bad "regulated with guard: $(state)"
  "${P[@]}" -c "drop function public.zella_document_review_guard(); alter table public.industries drop column regulated" > /dev/null
  # a different zella_create_business_draft is refused
  "${P[@]}" -f "$RB" > /dev/null
  q "create or replace function public.zella_create_business_draft(p_fields jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  [ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && [ "$(state)" = 0/0/0/0 ] && ok "refuses a zella_create_business_draft it wasn't written for, changing nothing" || bad "version guard: $(state)"
  "$REPO/tests/lib/build_live.sh" "$DB" --until zella_industry_launch_gate || exit 1
  "${P[@]}" -c "truncate public.industries cascade" > /dev/null 2>&1; "$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null
  "${P[@]}" -f "$F" > /dev/null || { bad "apply on a fresh copy"; exit 1; }
fi
fi

ind() { q "select id from public.industries where slug = '$1'"; }
SAL=$(ind beauty-salon); PLU=$(ind plumbing); HVA=$(ind hvac); DEN=$(ind dental); HEA=$(ind healthcare)
q "update public.industries set launch_state = 'pilot' where slug = 'hvac'" > /dev/null   # an owner's later choice
draft() { q "select public.zella_create_business_draft('$1'::jsonb) ->> 'business_id'"; }
uuid_ok() { [[ "$1" =~ ^[0-9a-f-]{36}$ ]]; }
# people: 1 a Zella Voice owner (platform.configure), 2 an admin with businesses.manage only, 3 a business's owner
U=c6000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@gate.test',now()), ('${U}2','support@gate.test',now()), ('${U}3','member@gate.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.manage')" > /dev/null
# pdraft <user> <aal> <fields>: the draft with a signed in person's session (who may set the pilot flag at creation)
pdraft() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '$2')::text, true);
  select public.zella_create_business_draft('$3'::jsonb) ->> 'business_id'; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }

# ---- creating a business (service role path the edge uses, and the keyed path)
R=$(draft "{\"name\":\"Closed Industry Co\",\"industry_id\":\"$(ind legal)\"}"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "create: legal is refused (not launched until legal review, L7)" || bad "create legal: $R"
R=$(draft "{\"name\":\"Smile Co\",\"industry_id\":\"$DEN\"}"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "create: dental stays closed (L6)" || bad "dental: $R"
R=$(pdraft 1 aal2 "{\"name\":\"Clinic Co\",\"industry_id\":\"$HEA\",\"industry_pilot\":true,\"industry_pilot_reason\":\"Pilot clinic chosen by the owner\"}"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "create: healthcare stays closed, even with a pilot flag (L6)" || bad "healthcare: $R"
R=$(draft "{\"name\":\"Glow Salon\",\"industry_id\":\"$SAL\"}"); uuid_ok "$R" && SALB=$R && ok "create: a launched industry is allowed" || bad "launched: $R"
R=$(draft "{\"name\":\"Cool Air\",\"industry_id\":\"$HVA\"}"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "create: a pilot industry without the pilot flag is refused" || bad "pilot no flag: $R"
PJ="{\"name\":\"Cool Air\",\"industry_id\":\"$HVA\",\"industry_pilot\":true,\"industry_pilot_reason\":\"First HVAC pilot, owner approved\"}"
[ "$(draft "$PJ")" = NOT_ALLOWED ] && ok "create: the pilot flag is refused with no signed in Zella Voice owner (the service role alone)" || bad "pilot no session: $(draft "$PJ")"
[ "$(pdraft 2 aal2 "$PJ")" = NOT_ALLOWED ] && ok "create: the pilot flag is refused for an admin without platform.configure" || bad "pilot support: $(pdraft 2 aal2 "$PJ")"
[ "$(pdraft 3 aal2 "$PJ")" = NOT_ALLOWED ] && ok "create: the pilot flag is refused for a signed in non admin" || bad "pilot member: $(pdraft 3 aal2 "$PJ")"
[ "$(pdraft 1 aal1 "$PJ")" = MFA_REQUIRED ] && ok "create: the pilot flag needs two step sign in" || bad "pilot aal1: $(pdraft 1 aal1 "$PJ")"
[ "$(q "select count(*) from public.businesses where name = 'Cool Air'")" = 0 ] && ok "create: a refused pilot flag saves nothing" || bad "refused pilot saved a business"
R=$(pdraft 1 aal2 "{\"name\":\"Cool Air\",\"industry_id\":\"$HVA\",\"industry_pilot\":true}"); [ "$R" = PILOT_REASON_REQUIRED ] && ok "create: the pilot flag needs a reason" || bad "pilot no reason: $R"
R=$(pdraft 1 aal2 "$PJ"); uuid_ok "$R" && PIL=$R && ok "create: a pilot industry with the pilot flag and a reason is allowed" || bad "pilot flagged: $R"
[ "$(q "select (new_data ->> 'reason') || '/' || user_id from public.audit_logs where business_id = '$PIL' and action = 'business.industry_pilot_set'")" = "First HVAC pilot, owner approved/${U}1" ] \
  && ok "create: the pilot flag is audited with its reason, in the same transaction" || bad "pilot audit"
R=$(q "select public.zella_create_business_draft('{\"name\":\"Keyed Co\",\"industry_id\":\"$(ind legal)\"}'::jsonb, gen_random_uuid()) ->> 'business_id'"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "create (with a creation key): refused too" || bad "keyed: $R"
R=$(q "insert into public.businesses (name, industry_id) values ('Direct Insert', '$(ind legal)') returning id"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "a direct insert (any path, service role included) is refused" || bad "direct insert: $R"
R=$(q "insert into public.businesses (name, industry_id, industry_pilot) values ('Direct Insert', '$DEN', true) returning id"); [ "$R" = INDUSTRY_NOT_LAUNCHED ] && ok "a pilot flag doesn't open a not launched industry" || bad "flag on not launched: $R"

# ---- changing the industry (zella_change_business_industry, the path the setup wizard uses)
chg() { q "select public.zella_change_business_industry('$1', '$2')"; }
[ "$(chg "$SALB" "$DEN")" = INDUSTRY_NOT_LAUNCHED ] && [ "$(q "select industry_id from public.businesses where id = '$SALB'")" = "$SAL" ] && ok "change: to a not launched industry is refused, nothing changed" || bad "change to dental"
[ "$(chg "$SALB" "$HVA")" = INDUSTRY_NOT_LAUNCHED ] && ok "change: to a pilot industry without the flag is refused" || bad "change to pilot no flag"
[ "$(chg "$SALB" "$PLU")" = "" ] && [ "$(q "select industry_id from public.businesses where id = '$SALB'")" = "$PLU" ] && ok "change: to a launched industry is allowed" || bad "change to launched"
[ "$(chg "$PIL" "$PLU")" = "" ] && [ "$(chg "$PIL" "$HVA")" = "" ] && ok "change: a flagged business may move back into its pilot industry" || bad "flagged change"
# a business already in a not launched industry keeps working (DB-5: existing rows untouched)
q "alter table public.businesses disable trigger zella_business_industry_gate_trg; insert into public.businesses (name, industry_id) values ('Old Dental', '$DEN'); alter table public.businesses enable trigger zella_business_industry_gate_trg" > /dev/null
OLD=$(q "select id from public.businesses where name = 'Old Dental'")
[ "$(q "update public.businesses set city = 'Springfield', industry_id = industry_id where id = '$OLD' returning city")" = Springfield ] && ok "an existing business in a not launched industry can still be saved (same industry)" || bad "existing business update"

# ---- the pilot flag on an existing business: platform.configure, two step sign in, a reason, audited
q "insert into public.business_members (business_id, user_id, role, status) values ('$SALB','${U}3','owner','active')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
pset() { as "$1" "select public.zella_admin_business_pilot_set('$2', $3, $4) ->> 'industry_pilot'" "${5:-aal2}"; }
[ "$(pset 3 "$SALB" true "'Owner wants to try it out'")" = NOT_ALLOWED ] && ok "pilot flag: a business's own owner is refused" || bad "member pilot_set"
[ "$(pset 2 "$SALB" true "'Support wants to try it out'")" = NOT_ALLOWED ] && ok "pilot flag: an admin without platform.configure is refused" || bad "support pilot_set"
[ "$(pset 1 "$SALB" true "'Owner wants to try it out'" aal1)" = MFA_REQUIRED ] && ok "pilot flag: needs two step sign in" || bad "aal1"
[ "$(pset 1 "$SALB" true "'short'")" = REASON_REQUIRED ] && [ "$(pset 1 "$SALB" true null)" = REASON_REQUIRED ] && ok "pilot flag: needs a reason of 10 to 500 characters" || bad "reason"
[ "$(pset 1 "$SALB" true "'Second HVAC pilot, owner approved'")" = true ] && [ "$(chg "$SALB" "$HVA")" = "" ] && ok "pilot flag set by a Zella Voice owner: the business may now move into the pilot industry" || bad "pilot_set then change"
[ "$(q "select (old_data ->> 'industry_pilot') || '>' || (new_data ->> 'industry_pilot') || ':' || (new_data ->> 'reason') from public.audit_logs where business_id = '$SALB' and action = 'business.industry_pilot_set'")" = "false>true:Second HVAC pilot, owner approved" ] \
  && ok "pilot flag: audited with before, after and reason" || bad "pilot_set audit"
[ "$(pset 1 "$SALB" true "'Second HVAC pilot, owner approved'")" = NO_CHANGE ] && ok "pilot flag: setting the same value is NO_CHANGE" || bad "no change"
[ "$(pset 1 00000000-0000-0000-0000-000000000000 true "'Second HVAC pilot, owner approved'")" = NOT_FOUND ] && ok "pilot flag: an unknown business is NOT_FOUND" || bad "not found"
[ "$(as 3 "update public.businesses set industry_pilot = true where id = '$SALB' returning id")" != "$SALB" ] && ok "members can't write the pilot flag themselves" || bad "member wrote the flag"
PRIV=$(q "select string_agg(has_function_privilege(r, 'public.zella_admin_business_pilot_set(uuid,boolean,text)', 'execute')::text, ',' order by r) from unnest(array['anon','public']) r")
[ "$PRIV" = "false,false" ] && ok "pilot flag: signed out callers can't run it" || bad "pilot_set grants: $PRIV"
[ "$(q "select prosecdef::text || array_to_string(proconfig, ',') from pg_proc where proname = 'zella_business_industry_gate'")" = "truesearch_path=public" ] && ok "the gate pins its search path" || bad "gate definition"

echo "$fails failed"; [ $fails -eq 0 ]
