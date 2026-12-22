#!/usr/bin/env bash
# Self sign-up step 6, the setting up after approval (sql/zella_signup_provision.sql; ARCHITECTURE §10.21.6, D-351), on
# an ISOLATED copy of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy
# order), never production (QA-1). Made up people and businesses only (SEC-4); no provider is reached: every switch stays
# off unless a check turns one on, and no worker runs.
# Checks:
#   * the same result: one business made through Create Business's saves and one through sign-up, approval and this
#     runner, with the same answers, end with the same rows in every business table (ids, times and where it came from
#     aside); written first, before the runner existed (BEFORE=1 runs it without the file)
#   * apply, again, the rollback exact (and twice), apply again; drift refused
#   * nothing moves before the payment; the draft step runs once; running again changes nothing
#   * each switch off: number and receptionist wait in words, nothing is bought or asked for
#   * a failing save: tried again after 1 and 5 minutes, failed on the third try with one urgent alert; Try again
#     (businesses.manage only, audited) puts it back
#   * two workers at once: one runs a job, the other skips it
#   * the admin read: businesses.view only, words not codes
#   * the owner's four answers (22 Dec 2026, D-351), written first: the hours card is Create Business's day picker and
#     becomes real opening times (a card confirmed without real times is refused); the industry's default automations
#     are on from the start, as the wizard saves them (the plan decides which may be on); the applicant's own verified
#     account becomes the active owner with no invitation email, only once, never someone else; with number buying on,
#     the signup's approval is the number's approval: one order, asked for and approved as the approver, never two
#   * the number worker (D-356), written first: searches claimed at most 5 a run, one worker each, with a token; the area
#     code, then the business's state; a search that didn't work waits, then fails; nothing found stops with one alert and
#     Pick a number, Search again starts a new round; the approved order placed once and assigned as the business's number
#   * one purchase, never two (7e): recorded before it is sent, one sender, one checker, not found believed only after 30
#     minutes and 4 clean checks, sent once more at most, else one alert and a person; rollback refused while unsettled
#   * an automatic approval acts as Zella Voice (D-356): every audit row keeps its user_id, names Zella Voice automatic
#     approval and carries enabled_by (who switched it on); the Numbers page and the signup page say so; a person's
#     approval, and the same owner's own action, keep the person and no label; nobody can give themselves the label
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsprov_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsprov_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
claims() { echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', '${2:-aal1}')::text"; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', $(claims "$1" "${3:-aal1}"), true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | pick; }
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_signup_provision$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_provision.sql"; RB="$REPO/sql/rollback/zella_signup_provision_rollback.sql"
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'c ' || table_name || '.' || column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '') from information_schema.columns where table_schema = 'public'
 union all select 'i ' || indexname || ' ' || indexdef from pg_indexes where schemaname = 'public'
 union all select 'r ' || grantee || ' ' || specific_name || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 'j ' || jobname || ' ' || schedule from cron.job
 union all select 'a ' || migration || ' ' || signature from public.zella_function_archive) t"

if [ -z "${BEFORE:-}" ]; then
  BEFORE_SNAP=$(q "$SNAP")
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
  [ "$(q "select count(*) from cron.job where jobname = 'zella_signup_provision_sweep' and schedule = '* * * * *'")" = "1" ] && ok "the runner looks every minute" || bad "cron"
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  [ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, columns, indexes, grants, cron, archive)" || bad "rollback not exact"
  [ "$(q "select count(*) from pg_trigger where tgname = 'zella_audit_system_actor' and not tgisinternal")" = "0" ] && ok "the rollback removes the audit trigger" || bad "trigger left"
  [ "$(q "select count(*) from public.platform_settings where key = 'signup_number_worker_url'")" = "0" ] && ok "and the worker's address setting it made" || bad "setting left"
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
  q "create or replace function public.zella_signup_provision_words(p_key text, p_state text, p_reason text) returns text language sql immutable as \$\$ select 'x' \$\$" > /dev/null
  r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused" || bad "drift apply: $r"
  r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
  q "drop function public.zella_signup_provision_words(text, text, text)" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back once the drifted function is gone" || bad "rollback after drift: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
  # the replaced function: refused when it was changed since, and when this file's version has lost its original
  T="public.zella_signup_teach_save(text,jsonb,boolean)"
  q "create table public.zz_teach as select * from public.zella_function_archive where migration = 'zella_signup_provision' and signature = '$T'" > /dev/null
  q "create or replace function public.zella_signup_teach_save(p_section text, p_content jsonb, p_confirmed boolean default true) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "a changed Teach Ava save: apply refused" || bad "teach drift apply: $r"
  r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "a changed Teach Ava save: rollback refused" || bad "teach drift rollback: $r"
  q "do \$\$ begin execute (select definition from public.zz_teach); end \$\$" > /dev/null
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again once it is production's version" || bad "teach restore apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
  q "delete from public.zella_function_archive where migration = 'zella_signup_provision' and signature = '$T'" > /dev/null
  r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_ARCHIVE" ] && ok "its original lost: rollback refused" || bad "archive lost rollback: $r"
  r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "its original lost: apply refused" || bad "archive lost apply: $r"
  q "insert into public.zella_function_archive select * from public.zz_teach; drop table public.zz_teach" > /dev/null
  "${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies once its original is back" || bad "archive back: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
fi

# --- fixtures: an approver, two applicants, plumbing open to sign-up
U=6e000000-0000-0000-0000-0000000000; OWNER=${U}0a; PARTNER=${U}0b; SUPPORT=${U}0c; A1=${U}a1; A2=${U}a2; A3=${U}a3
IND=$(q "select id from public.industries where slug = 'plumbing'")
VOICE=$(q "select c ->> 'id' from jsonb_array_elements(public.zella_voice_choices()) c where coalesce(c ->> 'language', 'en') like 'en%' order by 1 limit 1")
q "update public.industries set is_active = true, launch_state = 'launched', regulated = false where id = '$IND';
   insert into auth.users (id, email, raw_user_meta_data, invited_at) values ('$OWNER', 'owner@prov.test', '{}', now()), ('$PARTNER', 'partner@prov.test', '{}', now()),
     ('$SUPPORT', 'support@prov.test', '{}', now()),
     ('$A1', 'alex@provpipe.test', '{\"full_name\": \"Alex Rivera\"}', now()), ('$A2', 'sam@provtwo.test', '{\"full_name\": \"Sam Lee\"}', now()),
     ('$A3', 'kim@provthree.test', '{\"full_name\": \"Kim Park\"}', now());
   update auth.users set email_confirmed_at = now() where id in ('$A1', '$A2');
   insert into public.profiles (id, first_name) values ('$OWNER', 'Owner'), ('$PARTNER', 'Partner'), ('$SUPPORT', 'Support') on conflict do nothing;
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$PARTNER', 'zella_owner'), ('$SUPPORT', 'support_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view') on conflict do nothing;
   update public.platform_settings set value = 'true'::jsonb where key in ('self_signup_live', 'payments_live');
   update public.platform_settings set value = 'false'::jsonb where key in ('email_live', 'number_orders_enabled', 'dedicated_receptionist_live')" > /dev/null || { echo "FAIL fixtures"; exit 1; }
# the hours as Create Business's day picker holds them (D-351): Monday to Friday 8:00 AM to 6:00 PM, a break on Wednesday,
# Saturday closed, Sunday not set
WEEK='{"days": {"mon": {"closed": false, "open": "08:00", "close": "18:00", "extra": []},
  "tue": {"closed": false, "open": "08:00", "close": "18:00", "extra": []},
  "wed": {"closed": false, "open": "08:00", "close": "12:00", "extra": [{"open": "13:00", "close": "18:00"}]},
  "thu": {"closed": false, "open": "08:00", "close": "18:00", "extra": []},
  "fri": {"closed": false, "open": "08:00", "close": "18:00", "extra": []},
  "sat": {"closed": true, "open": "", "close": "", "extra": []},
  "sun": {"closed": false, "open": "", "close": "", "extra": []}}}'
# one applicant through sign-up's own functions (consent is set directly: it is not part of the business's records)
signup() {   # $1 user, $2 business name, $3 key
  as "$1" "select public.zella_signup_start()" > /dev/null
  q "update public.signup_applications set status = 'consented' where user_id = '$1'" > /dev/null
  as "$1" "select public.zella_signup_business_save(jsonb_build_object('name', '$2', 'industry_id', '$IND', 'phone', '+15125550100',
    'website', 'https://$3.test', 'address_line_1', '100 Main St', 'city', 'Austin', 'state', 'TX', 'postal_code', '78701', 'timezone', 'America/Chicago'), '$3'::uuid) ->> 'status'" > /dev/null
  for s in "services|{\"items\": [{\"name\": \"Drain cleaning\", \"price\": \"From \$149\"}, {\"name\": \"Water heater repair\", \"price\": \"From \$299\"}]}" \
           "hours|$WEEK" \
           "service_area|{\"items\": [{\"place\": \"Austin\"}, {\"place\": \"Round Rock\"}], \"note\": \"25 miles around\"}" \
           "questions|{\"items\": [{\"q\": \"Do you work weekends?\", \"a\": \"Saturdays, 9 to 1\"}]}" \
           "emergencies|{\"items\": [{\"kind\": \"Burst pipe\"}], \"then\": \"Puts the caller through to the person on call\"}" \
           "transfers|{\"items\": [{\"name\": \"Jordan, on call\", \"when\": \"Emergencies\"}]}" \
           "never_say|{\"items\": [{\"rule\": \"Never promise a same day visit\"}]}" \
           "top_questions|{\"items\": [{\"question\": \"Do you fix water heaters?\", \"answer\": \"Yes, same day when we can\"}]}"; do
    as "$1" "select public.zella_signup_teach_save('${s%%|*}', '${s#*|}'::jsonb, true) ->> 'status'" > /dev/null
  done
  as "$1" "select public.zella_signup_voice_save('$VOICE', array['en'], 'Ava', 'Thanks for calling $2, this is Ava.') ->> 'status'" > /dev/null
  as "$1" "select public.zella_signup_plan_choose('nova', 'monthly', array[]::text[]) ->> 'status'" > /dev/null
  q "update public.signup_applications set phone_choice = 'keep', forward_number_e164 = '+15125550123',
       draft = jsonb_set(draft, '{checklist}', coalesce(draft -> 'checklist', '{}'::jsonb) || '{\"phone\": {\"forward_when\": \"always\"}}'::jsonb),
       status = 'approved', decision = 'approved', decided_by = '$OWNER', decided_at = now() where user_id = '$1'" > /dev/null
  q "select id from public.signup_applications where user_id = '$1'"
}
APP1=$(signup "$A1" "Rivera Pipe Pros" "6e000000-0000-0000-0000-00000000b001")
B1=$(q "select business_id from public.signup_applications where id = '$APP1'")
[ -n "$B1" ] && ok "sign-up made its draft business" || bad "sign-up fixtures"
JOB1=$(srv "select public.zella_signup_provision_start(a, null, '$OWNER') from public.signup_applications a where a.id = '$APP1'")

# --- the same result as Create Business (written first)
# the business tables a setup writes, compared as rows with their ids, times, foreign ids and origin set aside
NORM="create or replace function pg_temp.norm(j jsonb) returns jsonb language sql immutable as \$\$
     select coalesce(jsonb_object_agg(k, case when jsonb_typeof(v) = 'object' then pg_temp.norm(v) else v end), '{}'::jsonb) from jsonb_each(j) e(k, v)
      where k not in ('id', 'business_id', 'created_at', 'updated_at', 'creation_key', 'origin', 'invited_by', 'saved_steps', 'saved_steps_from', 'expires_at', 'token_hash', 'inbound_email_token')
        and not (jsonb_typeof(v) = 'string' and (v #>> '{}' ~ '^[0-9a-f]{8}-[0-9a-f]{4}-' or v #>> '{}' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:'))
   \$\$"
SHOT="create or replace function pg_temp.shot(p uuid) returns table (t text, rows text) language plpgsql as \$\$
declare r record; v text;
begin
  for r in select c.table_name from information_schema.columns c join information_schema.tables x on x.table_schema = c.table_schema and x.table_name = c.table_name
            where c.table_schema = 'public' and c.column_name = 'business_id' and x.table_type = 'BASE TABLE'
              and c.table_name !~ '^(signup_|audit_logs|platform_alerts|zella_|billing_|rate_limits)' order by 1 loop
    execute format('select string_agg(pg_temp.norm(to_jsonb(z))::text, E''\n'' order by pg_temp.norm(to_jsonb(z))::text) from public.%I z where z.business_id = \$1', r.table_name) into v using p;
    if v is not null then t := r.table_name; rows := v; return next; end if;
  end loop;
  select pg_temp.norm(to_jsonb(b))::text into v from public.businesses b where b.id = p; t := 'businesses'; rows := v; return next;
end \$\$"
r=$(srv "select public.zella_signup_setup_inputs('$APP1') ? 'receptionist'")
if [ "$r" = "t" ]; then
  # Create Business: the same answers through the wizard's saves, as the admin, the business made by its own save
  KEY=6e000000-0000-0000-0000-00000000c001
  BA=$(srv "select public.zella_setup_save_business('$OWNER', null, public.zella_signup_setup_inputs('$APP1') -> 'business', '$KEY', '{}') ->> 'businessId'")
  for s in owner integrations receptionist operations; do
    r=$(srv "select public.zella_setup_save_$s('$OWNER', '$BA', public.zella_signup_setup_inputs('$APP1') -> '$s', '{}') ->> 'businessId'")
    [ "$r" = "$BA" ] || bad "Create Business $s: $r"
  done
  # the wizard's Automations step for this industry, unchanged (D-351: on from the start, the same rows)
  r=$(srv "select public.zella_setup_save_automations('$OWNER', '$BA', public.zella_signup_automation_inputs('$B1'), '{}') ->> 'businessId'")
  [ "$r" = "$BA" ] || bad "Create Business automations: $r"
  # Create Business's owner once they accept the invitation (zella_accept_my_invitations): sign-up reaches this at once (D-351)
  q "insert into public.business_members (business_id, user_id, role, status) values ('$BA', '$A1', 'owner', 'active');
     update public.business_invitations set status = 'accepted', accepted_at = now(), auth_user_id = '$A1' where business_id = '$BA' and role = 'owner'" > /dev/null
  "${P[@]}" -c "$NORM" -c "$SHOT" -c "drop table if exists public.zz_shot_a" -c "create table public.zz_shot_a as select * from pg_temp.shot('$BA')" > /dev/null
  q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{\"state\": \"done\"}' else x end order by o)
       from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB1'" > /dev/null
  srv "select public.zella_signup_provision_tick('$JOB1')" > /dev/null
  r=$(q "select x ->> 'state' from public.signup_provision_jobs, jsonb_array_elements(steps) x where id = '$JOB1' and x ->> 'key' = 'draft'")
  [ "$r" = "done" ] && ok "the draft step ran" || bad "draft step: $r $(q "select x from public.signup_provision_jobs, jsonb_array_elements(steps) x where id = '$JOB1' and x ->> 'key' = 'draft'")"
  "${P[@]}" -c "$NORM" -c "$SHOT" -c "drop table if exists public.zz_shot_b" -c "create table public.zz_shot_b as select * from pg_temp.shot('$B1')" > /dev/null
  q "select key, a.value, b.value from jsonb_each((select rows::jsonb from public.zz_shot_a where t = 'businesses')) a
       full join jsonb_each((select rows::jsonb from public.zz_shot_b where t = 'businesses')) b using (key) where a.value is distinct from b.value" | cut -c1-400
  DIFF=$(q "select string_agg(coalesce(a.t, b.t), ', ' order by coalesce(a.t, b.t)) from public.zz_shot_a a full join public.zz_shot_b b on a.t = b.t where a.rows is distinct from b.rows")
  [ -z "$DIFF" ] && ok "the same result: every business table matches Create Business" || {
    bad "the same result: these tables differ: $DIFF"
    for t in $(tr -d ' ' <<< "$DIFF" | tr ',' ' '); do
      echo "  -- $t, Create Business:"; q "select rows from public.zz_shot_a where t = '$t'" | head -5 | cut -c1-600
      echo "  -- $t, sign-up:"; q "select rows from public.zz_shot_b where t = '$t'" | head -5 | cut -c1-600
    done; }
  q "drop table if exists public.zz_shot_a; drop table if exists public.zz_shot_b" > /dev/null
  # the hours are real opening times (D-351): Monday to Friday, two ranges on Wednesday, nothing on Saturday or Sunday
  r=$(q "select string_agg(weekday || ' ' || to_char(opens, 'HH24:MI') || '-' || to_char(closes, 'HH24:MI'), ', ' order by weekday, opens) from public.business_hours where business_id = '$B1'")
  [ "$r" = "1 08:00-18:00, 2 08:00-18:00, 3 08:00-12:00, 3 13:00-18:00, 4 08:00-18:00, 5 08:00-18:00" ] && ok "the hours card became real opening times" || bad "hours: $r"
  # the industry's default automations are on from the start, within the plan (D-351)
  r=$(q "select count(*) from public.automations where business_id = '$B1' and trigger_type in ('appointment_reminder', 'appointment_confirmation', 'no_show_follow_up', 'missed_call_follow_up', 'new_lead_callback', 'post_appointment_follow_up', 'quote_follow_up', 'lead_reactivation', 'waitlist_offer', 'staff_unavailable')")
  [ "$r" = "10" ] && ok "every standard automation is set up" || bad "automations: $r"
  [ "$(q "select status <> 'disabled' from public.automations where business_id = '$B1' and trigger_type = 'appointment_reminder'")" = "t" ] && ok "an industry default the plan includes is on" || bad "reminder on"
  [ "$(q "select status from public.automations where business_id = '$B1' and trigger_type = 'quote_follow_up'")" = "disabled" ] && ok "a default the plan doesn't include stays off" || bad "quote off"
  # the applicant's own account is the active owner, the invitation accepted, no email (D-351)
  [ "$(q "select role || ':' || status from public.business_members where business_id = '$B1' and user_id = '$A1'")" = "owner:active" ] && ok "the applicant is the business's active owner" || bad "seat: $(q "select role, status from public.business_members where business_id = '$B1'")"
  [ "$(q "select status || ':' || (auth_user_id = '$A1') from public.business_invitations where business_id = '$B1' and role = 'owner'")" = "accepted:true" ] && ok "their invitation is accepted, never sent" || bad "invitation"
  [ "$(q "select count(*) from public.audit_logs where business_id = '$B1' and action = 'invitation.accepted' and new_data ->> 'source' = 'signup_approval'")" = "1" ] && ok "the seat is audited" || bad "seat audit"
else
  bad "the same result: the sign-up's answers can't become Create Business's inputs yet ($r)"
fi
[ -n "${BEFORE:-}" ] && { echo "passed $passes, failed $fails"; [ "$fails" = 0 ]; exit; }

step() { q "select x ->> '$3' from public.signup_provision_jobs, jsonb_array_elements(steps) x where id = '$1' and x ->> 'key' = '$2'"; }
# --- running again changes nothing (idempotent)
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'draft' then x || '{\"state\": \"waiting\"}' else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB1'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB1')" > /dev/null
r=$(q "select count(*) from public.business_invitations where business_id = '$B1' and role = 'owner'")
[ "$r" = "1" ] && ok "running the draft step again makes no second owner invitation" || bad "invitations: $r"
[ "$(q "select count(*) from public.ai_agents where business_id = '$B1' and agent_type = 'receptionist'")" = "1" ] && ok "and no second receptionist" || bad "agents"
[ "$(q "select count(*) from public.audit_logs where business_id = '$B1' and action = 'invitation.accepted'")" = "1" ] && ok "and the seat isn't made twice" || bad "seat twice"
[ "$(q "select count(*) from public.automations where business_id = '$B1' and trigger_type = 'appointment_reminder'")" = "1" ] && ok "and no second automation" || bad "automations twice"

# --- every switch off: the later steps wait in words, nothing is asked of a provider
[ "$(step "$JOB1" number reason)" = "switch:number_orders_enabled" ] && ok "number waits for number buying to be turned on" || bad "number: $(step "$JOB1" number reason)"
[ "$(step "$JOB1" receptionist reason)" = "switch:dedicated_receptionist_live" ] && ok "receptionist waits for receptionists to be turned on" || bad "receptionist: $(step "$JOB1" receptionist reason)"
[ "$(q "select count(*) from public.number_orders where business_id = '$B1'")" = "0" ] && ok "no number order is placed" || bad "number orders"
[ "$(q "select count(*) from public.business_assistants where business_id = '$B1'")" = "0" ] && ok "no receptionist is asked for" || bad "assistants"
[ "$(step "$JOB1" texting state)" = "later" ] && ok "texting registration is a Finish setting up card" || bad "texting"
[ "$(step "$JOB1" automations state)" = "done" ] && ok "the automations step is done with the draft (on from the start)" || bad "automations step: $(step "$JOB1" automations state)"
[ "$(step "$JOB1" welcome_email reason)" = "email_off" ] && ok "the welcome email is recorded, sent once emails are on" || bad "welcome"
[ "$(step "$JOB1" go_live_checks reason)" = "needs_earlier_steps" ] && ok "go live checks wait for the steps above" || bad "go live: $(step "$JOB1" go_live_checks reason)"
[ "$(q "select coalesce(is_active, false) from public.businesses where id = '$B1'")" = "f" ] && ok "the business is not active (BIZ-9)" || bad "active"
q "update public.platform_settings set value = 'true'::jsonb where key = 'number_orders_enabled'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB1')" > /dev/null
[ "$(step "$JOB1" number reason)" = "number_search" ] && ok "number buying on: the number worker finds one" || bad "number on: $(step "$JOB1" number reason)"
[ "$(q "select count(*) from public.number_orders where business_id = '$B1'")" = "0" ] && ok "still nothing bought by the runner" || bad "orders on"
# the signup's approval is the number's approval (D-351): one order, asked for and approved as the approver
r=$(srv "select public.zella_signup_number_order('$JOB1', '+1 (512) 555-0147') ->> 'status'")
[ "$r" = "approved" ] && ok "the number is approved with the signup" || bad "number order: $r"
[ "$(q "select count(*) || ':' || bool_and(requested_by = '$OWNER' and decided_by = '$OWNER' and purpose = 'main') from public.number_orders where business_id = '$B1'")" = "1:true" ] \
  && ok "one order, asked for and approved as the person who approved the signup" || bad "order row: $(q "select status, requested_by, decided_by from public.number_orders where business_id = '$B1'")"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved' and new_data ->> 'with_signup' = '$APP1'")" = "1" ] && ok "the approval is audited with the signup" || bad "order audit"
r=$(srv "select public.zella_signup_number_order('$JOB1', '+15125550147') ->> 'repeated'"); [ "$r" = "true" ] && ok "asking again gets the same order" || bad "repeat: $r"
r=$(srv "select public.zella_signup_number_order('$JOB1', '+15125550199')"); [ "$r" = "KEY_REUSED" ] && ok "a second number for the same signup is refused" || bad "second number: $r"
[ "$(q "select count(*) from public.number_orders where business_id = '$B1'")" = "1" ] && ok "never two numbers" || bad "orders: $(q "select count(*) from public.number_orders where business_id = '$B1'")"
srv "select public.zella_signup_provision_tick('$JOB1')" > /dev/null
[ "$(step "$JOB1" number reason)" = "number_buying" ] && ok "the step says the number is being bought" || bad "buying: $(step "$JOB1" number reason)"
r=$(as "$OWNER" "select public.zella_signup_number_order('$JOB1', '+15125550147')" aal2)
[ "$r" = "permission denied for function zella_signup_number_order" ] && ok "a signed in person can't call it (server only)" || bad "grant: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'number_orders_enabled'" > /dev/null
r=$(srv "select public.zella_signup_number_order('$JOB1', '+15125550147')"); [ "$r" = "SWITCH_OFF" ] && ok "number buying off: nothing is ordered (NN-3)" || bad "switch off: $r"

# --- nothing moves before the payment
APP2=$(signup "$A2" "Lee Drains" "6e000000-0000-0000-0000-00000000b002")
JOB2=$(srv "select public.zella_signup_provision_start(a, null, '$OWNER') from public.signup_applications a where a.id = '$APP2'")
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
[ "$(step "$JOB2" draft state)" = "waiting" ] && [ "$(step "$JOB2" draft attempts)" = "" ] && ok "nothing moves before the payment" || bad "before payment: $(step "$JOB2" draft state)"

# --- a failing save: 1 and 5 minutes, failed on the third try with one alert, Try again
q "update public.signup_provision_jobs set approved_by = '$SUPPORT', steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{\"state\": \"done\"}' else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB2'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
[ "$(step "$JOB2" draft attempts)" = "1" ] && [ "$(step "$JOB2" draft reason)" = "retrying" ] && ok "a failing save waits and is tried again" || bad "first failure: $(step "$JOB2" draft state) $(step "$JOB2" draft attempts)"
r=$(q "select round(extract(epoch from ((x ->> 'next_at')::timestamptz - now())) / 60) from public.signup_provision_jobs, jsonb_array_elements(steps) x where id = '$JOB2' and x ->> 'key' = 'draft'")
[ "$r" = "1" ] && ok "after 1 minute" || bad "first wait: $r"
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
[ "$(step "$JOB2" draft attempts)" = "1" ] && ok "not before its time" || bad "early retry"
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'draft' then x || jsonb_build_object('next_at', now() - interval '1 second') else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB2'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
r=$(q "select round(extract(epoch from ((x ->> 'next_at')::timestamptz - now())) / 60) from public.signup_provision_jobs, jsonb_array_elements(steps) x where id = '$JOB2' and x ->> 'key' = 'draft'")
[ "$(step "$JOB2" draft attempts)" = "2" ] && [ "$r" = "5" ] && ok "then after 5 minutes" || bad "second wait: $r"
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'draft' then x || jsonb_build_object('next_at', now() - interval '1 second') else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB2'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB2')" > /dev/null
[ "$(step "$JOB2" draft state)" = "failed" ] && [ "$(q "select status from public.signup_provision_jobs where id = '$JOB2'")" = "failed" ] && ok "the third failure marks it failed" || bad "third: $(step "$JOB2" draft state)"
[ "$(q "select count(*) || ':' || max(severity) || ':' || max(occurrences) from public.platform_alerts where kind = 'signup_provision_failed' and meta ->> 'job' = '$JOB2'")" = "1:urgent:1" ] \
  && ok "one urgent alert for the owners, once" || bad "alert: $(q "select count(*), max(occurrences) from public.platform_alerts where kind = 'signup_provision_failed'")"
r=$(as "$SUPPORT" "select public.zella_admin_signup_provision_retry('$APP2', 'draft')" aal2); [ "$r" = "NOT_ALLOWED" ] && ok "Try again needs businesses.manage" || bad "retry rights: $r"
q "update public.signup_provision_jobs set approved_by = '$OWNER' where id = '$JOB2'" > /dev/null
r=$(as "$PARTNER" "select public.zella_admin_signup_provision_retry('$APP2', 'draft') ->> 'status'" aal2); [ "$r" = "running" ] && ok "Try again puts it back" || bad "retry: $r"
srv "select public.zella_signup_provision_sweep(10)" > /dev/null
[ "$(step "$JOB2" draft state)" = "done" ] && ok "and the runner finishes it" || bad "retry done: $(step "$JOB2" draft state) $(step "$JOB2" draft error)"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.provision_retried' and user_id = '$PARTNER'")" = "1" ] && ok "Try again is audited" || bad "retry audit"
r=$(as "$PARTNER" "select public.zella_admin_signup_provision_retry('$APP2', 'draft')" aal2); [ "$r" = "NOT_FAILED" ] && ok "a step that isn't failed can't be retried" || bad "retry twice: $r"

# --- a new number's area code, and two workers at once ordering one number (D-351)
q "update public.signup_applications set phone_choice = 'new', reserved_area_code = '737', forward_number_e164 = null where id = '$APP2';
   update public.platform_settings set value = 'true'::jsonb where key = 'number_orders_enabled'" > /dev/null
r=$(srv "select public.zella_signup_number_order('$JOB2', '+15125550188')"); [ "$r" = "AREA_CODE_MISMATCH" ] && ok "a number outside the chosen area code is refused" || bad "area: $r"
B2=$(q "select business_id from public.signup_applications where id = '$APP2'")
( srv "select public.zella_signup_number_order('$JOB2', '+17375550101') ->> 'status'" > /dev/null 2>&1 & )
( srv "select public.zella_signup_number_order('$JOB2', '+17375550101') ->> 'status'" > /dev/null 2>&1 & )
sleep 2; wait
[ "$(q "select count(*) || ':' || min(status) from public.number_orders where business_id = '$B2'")" = "1:approved" ] && ok "two workers at once: one order" || bad "two workers: $(q "select count(*), min(status) from public.number_orders where business_id = '$B2'")"
q "update public.platform_settings set value = 'false'::jsonb where key = 'number_orders_enabled'" > /dev/null

# --- the owner's seat only for the verified person who sent the signup (D-351)
APP3=$(signup "$A3" "Park Plumbing" "6e000000-0000-0000-0000-00000000b003")
JOB3=$(srv "select public.zella_signup_provision_start(a, null, '$OWNER') from public.signup_applications a where a.id = '$APP3'")
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{\"state\": \"done\"}' else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB3'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB3')" > /dev/null
[ "$(step "$JOB3" draft error)" = "OWNER_NOT_VERIFIED" ] && ok "an applicant whose email isn't verified doesn't get the seat" || bad "unverified: $(step "$JOB3" draft state) $(step "$JOB3" draft error)"
B3=$(q "select business_id from public.signup_applications where id = '$APP3'")
[ "$(q "select count(*) from public.business_members where business_id = '$B3' and status = 'active'")" = "0" ] && ok "and nothing of the draft step is kept" || bad "partial seat"
q "update auth.users set email_confirmed_at = now() where id = '$A3';
   insert into public.business_members (business_id, user_id, role, status) values ('$B3', '$A2', 'owner', 'active')" > /dev/null
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'draft' then x || jsonb_build_object('next_at', now() - interval '1 second') else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB3'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB3')" > /dev/null
[ "$(step "$JOB3" draft error)" = "OWNER_SEAT_TAKEN" ] && ok "never someone else's seat: a business with another active owner is refused" || bad "seat taken: $(step "$JOB3" draft error)"
q "delete from public.business_members where business_id = '$B3' and user_id = '$A2'" > /dev/null
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'draft' then x || jsonb_build_object('next_at', now() - interval '1 second') else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB3'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB3')" > /dev/null
[ "$(step "$JOB3" draft state):$(q "select role || ':' || status from public.business_members where business_id = '$B3' and user_id = '$A3'")" = "done:owner:active" ] \
  && ok "once verified, the person who sent the signup gets the seat" || bad "verified seat: $(step "$JOB3" draft state) $(step "$JOB3" draft error)"

# --- the hours card is confirmed only with real opening times (D-351)
A4=${U}a4
q "insert into auth.users (id, email, raw_user_meta_data, invited_at, email_confirmed_at) values ('$A4', 'lee@provfour.test', '{}', now(), now())" > /dev/null
as "$A4" "select public.zella_signup_start()" > /dev/null
q "update public.signup_applications set status = 'consented' where user_id = '$A4'" > /dev/null
as "$A4" "select public.zella_signup_business_save(jsonb_build_object('name', 'Four Pipes', 'industry_id', '$IND', 'phone', '+15125550104',
  'website', 'https://four.test', 'address_line_1', '4 Main St', 'city', 'Austin', 'state', 'TX', 'postal_code', '78701', 'timezone', 'America/Chicago'), '6e000000-0000-0000-0000-00000000b004'::uuid)" > /dev/null
BAD='{"days": {"mon": {"closed": false, "open": "18:00", "close": "08:00"}, "tue": {"closed": true}, "wed": {"closed": true}, "thu": {"closed": true}, "fri": {"closed": true}, "sat": {"closed": true}, "sun": {"closed": true}}}'
r=$(as "$A4" "select public.zella_signup_teach_save('hours', '$BAD'::jsonb, true)"); [ "$r" = "HOURS_INVALID" ] && ok "hours closing before they open can't be confirmed" || bad "hours invalid: $r"
r=$(as "$A4" "select public.zella_signup_teach_save('hours', '{\"items\": [{\"days\": \"Monday to Friday\", \"hours\": \"8 to 6\"}]}'::jsonb, true)"); [ "$r" = "HOURS_INVALID" ] && ok "hours in words can't be confirmed any more" || bad "words: $r"
r=$(as "$A4" "select public.zella_signup_teach_save('hours', '$BAD'::jsonb, false) ->> 'section'"); [ "$r" = "hours" ] && ok "unfinished hours still save as a draft" || bad "draft hours: $r"
r=$(as "$A4" "select public.zella_signup_teach_save('hours', '$WEEK'::jsonb, true) ->> 'section'"); [ "$r" = "hours" ] && ok "real opening times are confirmed" || bad "good hours: $r"
r=$(srv "select public.zella_signup_week_problem('{\"mon\": {\"closed\": false, \"open\": \"09:00\", \"close\": \"12:00\", \"extra\": [{\"open\": \"11:00\", \"close\": \"14:00\"}]}, \"tue\": {\"closed\": true}, \"wed\": {\"closed\": true}, \"thu\": {\"closed\": true}, \"fri\": {\"closed\": true}, \"sat\": {\"closed\": true}, \"sun\": {\"closed\": true}}')")
[ "$r" = "On mon the hours overlap." ] && ok "overlapping hours are named" || bad "overlap: $r"
r=$(srv "select public.zella_signup_week_problem('{\"mon\": {\"closed\": true}, \"tue\": {\"closed\": true}, \"wed\": {\"closed\": true}, \"thu\": {\"closed\": true}, \"fri\": {\"closed\": true}, \"sat\": {\"closed\": true}, \"sun\": {\"closed\": true}}')")
[ "$r" = "Enter the opening hours for at least one day." ] && ok "a week with no open day is refused" || bad "closed week: $r"

# --- the admin read: businesses.view, words not codes
r=$(as "$A1" "select public.zella_admin_signup_provision('$APP1')"); [ "$r" = "NOT_ALLOWED" ] && ok "an applicant can't read the setting up" || bad "applicant read: $r"
r=$(as "$SUPPORT" "select (select string_agg(s ->> 'words', '|') from jsonb_array_elements(public.zella_admin_signup_provision('$APP1') -> 'steps') s)" aal2)
[[ "$r" == *"Waiting for receptionists to be turned on"* && "$r" == *"Done by the business in Finish setting up"* && "$r" != *"switch:"* ]] && ok "the admin reads each step in words" || bad "words: $r"
r=$(as "$SUPPORT" "select public.zella_admin_signup_provision('$APP1') ->> 'can_retry'" aal2); [ "$r" = "false" ] && ok "a read only admin sees no Try again" || bad "can_retry: $r"

# --- two workers at once: one runs a job, the other skips it
q "update public.signup_provision_jobs set next_run_at = now() + interval '1 hour' where id not in ('$JOB1', '$JOB2');
   update public.signup_provision_jobs set next_run_at = now() - interval '1 minute', status = 'running' where id in ('$JOB1', '$JOB2')" > /dev/null
( "${P[@]}" -c "begin" -c "select id from public.signup_provision_jobs where id = '$JOB1' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 & )
sleep 0.5
r=$(srv "select public.zella_signup_provision_sweep(10) ->> 'ran'")
[ "$r" = "1" ] && ok "a second worker skips the job the first is running" || bad "concurrency: $r"
wait

# --- D-356: the number worker finds and buys the first number; an automatic approval acts as Zella Voice. Written before
# the worker existed (run against the old file they fail). No provider is reached: the worker's provider answers are fed
# to the functions it calls.
A5=${U}a5
q "insert into auth.users (id, email, raw_user_meta_data, invited_at, email_confirmed_at) values ('$A5', 'pat@provfive.test', '{\"full_name\": \"Pat Doe\"}', now(), now());
   insert into public.live_switch_requests (switch_key, reason, requested_by, status, decided_by, decided_at)
     values ('signup_auto_approve_live', 'Clean signups are approved automatically', '$PARTNER', 'applied', '$OWNER', now())" > /dev/null
APP5=$(signup "$A5" "Doe Drains" "6e000000-0000-0000-0000-00000000b005")
q "update public.signup_applications set phone_choice = 'new', reserved_area_code = '737', forward_number_e164 = null, decided_by = null where id = '$APP5'" > /dev/null
B5=$(q "select business_id from public.signup_applications where id = '$APP5'")
JOB5=$(srv "select public.zella_signup_provision_start(a, null, null) from public.signup_applications a where a.id = '$APP5'")
q "update public.signup_provision_jobs set approved_by = null, steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{\"state\": \"done\"}' else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB5'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB5')" > /dev/null
[ "$(step "$JOB5" draft state)" = "done" ] && ok "an automatic approval sets the business up" || bad "auto draft: $(step "$JOB5" draft state) $(step "$JOB5" draft error)"
# the audit keeps who is accountable: user_id is never touched; the row says Zella Voice did it and who switched it on
AUTO="new_data ->> 'actor' = 'zella_voice_automatic_approval' and new_data ->> 'actor_name' = 'Zella Voice automatic approval' and new_data ->> 'enabled_by' = '$OWNER'"
r=$(q "select count(*) || '|' || count(*) filter (where $AUTO) from public.audit_logs where business_id = '$B5' and user_id = '$OWNER'")
[ "${r%|*}" -gt 0 ] && [ "${r%|*}" = "${r#*|}" ] && ok "every audit row of an automatic approval keeps the enabling owner's id, names Zella Voice automatic approval and carries enabled_by" || bad "auto audit rows (all|labelled): $r"
r=$(q "select count(*) from public.audit_logs where user_id is null and new_data ->> 'actor' = 'zella_voice_automatic_approval'")
[ "$r" = "0" ] && ok "no automatic row loses its user id" || bad "rows without a user: $r"
# the approval's own row (signup.auto_approved, written with no person by the applied approval, in the transaction that makes
# the job) says who had it switched on; the same row written later, outside that transaction, gets nothing
q "insert into auth.users (id, email, raw_user_meta_data, invited_at, email_confirmed_at) values ('${U}a7', 'lou@provseven.test', '{}', now(), now())" > /dev/null
APP7=$(signup "${U}a7" "Seven Pipes" "6e000000-0000-0000-0000-00000000b007")
q "begin; insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) select a.business_id, null, 'signup.auto_approved', 'signup_application', a.id,
     jsonb_build_object('status', 'approved', 'job_id', public.zella_signup_provision_start(a, null, null)) from public.signup_applications a where a.id = '$APP7'; commit" > /dev/null
r=$(q "select coalesce(user_id::text, 'none') || '|' || ($AUTO) from public.audit_logs where action = 'signup.auto_approved' and entity_id = '$APP7'")
[ "$r" = "none|true" ] && ok "the approval's own row names Zella Voice automatic approval and carries enabled_by" || bad "approval row: $r"
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data) select a.business_id, null, 'signup.auto_approved', 'signup_application', a.id,
     jsonb_build_object('test', 'late', 'job_id', j.id) from public.signup_applications a join public.signup_provision_jobs j on j.application_id = a.id where a.id = '$APP7'" > /dev/null
r=$(q "select new_data ? 'actor' from public.audit_logs where action = 'signup.auto_approved' and new_data ->> 'test' = 'late'")
[ "$r" = "f" ] && ok "the same row written outside the approval's transaction gets no label" || bad "late approval row: $r"
# the same owner's own action on the same business is theirs alone
q "select set_config('request.jwt.claims', json_build_object('sub', '$OWNER', 'role', 'authenticated')::text, false); select public.zella_admin_audit('test.manual', 'business', '$B5', '$B5', null, '{\"by\": \"hand\"}')" > /dev/null
r=$(q "select user_id || '|' || new_data::text from public.audit_logs where action = 'test.manual'")
[ "$r" = "$OWNER|{\"by\": \"hand\"}" ] && ok "a manual action by the same owner keeps their user id and no label" || bad "manual: $r"
# a caller that sets the settings itself (today's names and the first version's) can't hide or label its own action, even
# on an automatically approved business: only the job's own transaction, recorded on the job row by the server, counts
FORGE="select set_config('zella.system_job', '$JOB5', true), set_config('zella.system_actor', 'signup_auto_approval', true), set_config('zella.system_delegate', '$OWNER', true)"
q "begin; select set_config('request.jwt.claims', json_build_object('sub', '$OWNER', 'role', 'authenticated')::text, true); $FORGE; select public.zella_admin_audit('test.forged_setting', 'business', '$B5', '$B5', null, '{\"by\": \"hand\"}'); commit" > /dev/null
r=$(q "select coalesce(user_id::text, 'nobody') || '|' || new_data::text from public.audit_logs where action = 'test.forged_setting'")
[ "$r" = "$OWNER|{\"by\": \"hand\"}" ] && ok "setting the settings by hand hides nothing: the person's id stays and no label is added" || bad "forged setting: $r"
# nor can a detail that claims the label get it
q "select public.zella_actor_audit('$OWNER', 'test.forged_detail', 'business', '$B5', '$B5', null, '{\"actor\": \"zella_voice_automatic_approval\", \"actor_name\": \"Zella Voice automatic approval\", \"enabled_by\": \"$PARTNER\", \"kept\": 1}')" > /dev/null
r=$(q "select user_id || '|' || new_data::text from public.audit_logs where action = 'test.forged_detail'")
[ "$r" = "$OWNER|{\"kept\": 1}" ] && ok "a detail claiming the label outside the job loses the claim, never the person" || bad "forged detail: $r"
r=$(as "$OWNER" "select public.zella_signup_provision_context(j) from public.signup_provision_jobs j limit 1" aal2); [[ "$r" == "permission denied"* ]] && ok "a signed in person can't start the job's context" || bad "context grant: $r"
r=$(as "$OWNER" "update public.signup_provision_jobs set updated_at = now() where id = '$JOB5'" aal2); [[ "$r" == "permission denied"* ]] && ok "nor write the job row that proves it" || bad "job write: $r"
r=$(as "$PARTNER" "select public.zella_admin_signup_provision('$APP5') ->> 'approved_by_words'" aal2)
[ "$r" = "Approved automatically by Zella Voice automatic approval" ] && ok "the signup page says Approved automatically" || bad "approved words: $r"
# a person's approval keeps the person
[ "$(q "select count(*) from public.audit_logs where business_id = '$B1' and user_id = '$OWNER'")" != "0" ] && ok "a person's approval keeps the person in the audit" || bad "manual audit"
# the worker: nothing to search while number buying is off
[ "$(srv "select public.zella_signup_number_claim(5)")" = "[]" ] && ok "number buying off: the worker finds nothing to search (NN-3)" || bad "claim off"
[ "$(srv "select public.zella_dispatch_signup_number()")" = "switch_off" ] && ok "and isn't woken" || bad "dispatch off"
q "update public.platform_settings set value = 'true'::jsonb where key = 'number_orders_enabled'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB5')" > /dev/null
[ "$(step "$JOB5" number reason)" = "number_search" ] && ok "number buying on: the step waits for the worker" || bad "search reason: $(step "$JOB5" number reason)"
[ "$(srv "select public.zella_dispatch_signup_number()")" = "not_set_up" ] && ok "the worker isn't woken until its address is set" || bad "dispatch not set up"
C=$(srv "select public.zella_signup_number_claim(5)")
T5=$(q "select x ->> 'token' from jsonb_array_elements('$C'::jsonb) x where x ->> 'job' = '$JOB5'")
[ -n "$T5" ] && [ "$(q "select x ->> 'area_code' || ':' || (x ->> 'state') from jsonb_array_elements('$C'::jsonb) x where x ->> 'job' = '$JOB5'")" = "737:TX" ] \
  && ok "the worker claims the search with the chosen area code and the state" || bad "claim: $C"
[ "$(srv "select jsonb_array_length(public.zella_signup_number_claim(5))")" = "0" ] && ok "a second worker gets nothing while it is claimed" || bad "double claim"
r=$(srv "select public.zella_signup_number_found('$JOB5', gen_random_uuid(), '+17375550155', 'area_code')"); [ "$r" = "CLAIM_LOST" ] && ok "an answer with an old claim is refused" || bad "old token: $r"
# a search that didn't work: tried again after a minute, failed on the third, one alert
r=$(srv "select public.zella_signup_number_error('$JOB5', '$T5', 'Telnyx did not answer') ->> 'attempts'"); [ "$r" = "1" ] && ok "a search that didn't work is tried again" || bad "error 1: $r"
[ "$(srv "select jsonb_array_length(public.zella_signup_number_claim(5))")" = "0" ] && ok "after a wait, not at once (rate limited)" || bad "no wait"
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'number' then jsonb_set(x, '{search,next_at}', to_jsonb(now() - interval '1 second')) else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB5'" > /dev/null
T5=$(srv "select x ->> 'token' from jsonb_array_elements(public.zella_signup_number_claim(5)) x where x ->> 'job' = '$JOB5'")
r=$(srv "select public.zella_signup_number_found('$JOB5', '$T5', '+15125550177', 'same_state', 'CA')"); [ "$r" = "REGION_MISMATCH" ] && ok "a number from another state is refused" || bad "region: $r"
r=$(srv "select public.zella_signup_number_found('$JOB5', '$T5', '+15125550177', 'nearby')"); [ "$r" = "BAD_RULE" ] && ok "an unknown search rule is refused" || bad "rule: $r"
# found in the business's state, as the fallback: ordered and approved with the signup, as Zella Voice
r=$(srv "select public.zella_signup_number_found('$JOB5', '$T5', '+15125550177', 'same_state', 'TX') ->> 'status'")
[ "$r" = "approved" ] && ok "the fallback number in the business's state is ordered and approved with the signup" || bad "found: $r"
[ "$(q "select count(*) from public.number_orders where business_id = '$B5'")" = "1" ] && ok "one order" || bad "orders 5"
L=$(srv "select x ->> 'requested_by_email' || '|' || (x ->> 'decided_by_email') || '|' || (x ->> 'automatic') from jsonb_array_elements(public.zella_number_orders_list('$OWNER', 50, '$B5')) x")
[ "$L" = "Zella Voice automatic approval|Zella Voice automatic approval|true" ] && ok "the Numbers page shows Zella Voice automatic approval, not a person" || bad "list: $L"
[ "$(step "$JOB5" number reason)" = "number_buying" ] && ok "the step says the number is being bought" || bad "buying 5: $(step "$JOB5" number reason)"
# placing: one worker claims the order, the answer is recorded, the number becomes the business's main number
PC=$(srv "select string_agg(x ->> 'job', ',') from jsonb_array_elements(public.zella_signup_number_place_claim(5)) x")
O5=$(q "select id from public.number_orders where business_id = '$B5'")
[[ ",$PC," == *",$JOB5,"* ]] && [ "$(q "select status from public.number_orders where id = '$O5'")" = "placing" ] && ok "the worker claims the approved order to place it" || bad "place claim: $PC"
[ "$(srv "select jsonb_array_length(public.zella_signup_number_place_claim(5))")" = "0" ] && ok "a second worker never places it again" || bad "double place"
r=$(srv "select public.zella_signup_number_place_finish('$JOB5', '$O5', 'completed', 'tnx-order-1', 'tnx-num-1', 'vapi-num-1', null) ->> 'status'")
[ "$r" = "completed" ] && ok "the bought number is recorded" || bad "finish: $r"
[ "$(q "select count(*) from public.business_phone_numbers where business_id = '$B5' and e164 = '+15125550177' and vapi_phone_number_id = 'vapi-num-1'")" = "1" ] \
  && ok "and assigned to the business as its number, with its receptionist link" || bad "assigned"
[ "$(step "$JOB5" number state)" = "done" ] && ok "the number step is done" || bad "number done: $(step "$JOB5" number state) $(step "$JOB5" number reason) $(step "$JOB5" number error)"
r=$(q "select count(*) || '|' || count(*) filter (where $AUTO) from public.audit_logs where business_id = '$B5' and action like 'telephony.%' and user_id = '$OWNER'")
[ "${r%|*}" -gt 0 ] && [ "${r%|*}" = "${r#*|}" ] && ok "every number audit row says so too, with the owner's id kept" || bad "number audit rows (all|labelled): $r"
r=$(as "$OWNER" "select public.zella_signup_number_claim(5)" aal2); [ "$r" = "permission denied for function zella_signup_number_claim" ] && ok "the worker's functions are server only" || bad "claim grant: $r"
# nothing found anywhere: the search stops, the owners are alerted, Pick a number; Search again starts a new round
APP6U=${U}a6
q "insert into auth.users (id, email, raw_user_meta_data, invited_at, email_confirmed_at) values ('$APP6U', 'ray@provsix.test', '{}', now(), now())" > /dev/null
APP6=$(signup "$APP6U" "Six Pipes" "6e000000-0000-0000-0000-00000000b006")
q "update public.signup_applications set phone_choice = 'new', reserved_area_code = '737', forward_number_e164 = null where id = '$APP6'" > /dev/null
B6=$(q "select business_id from public.signup_applications where id = '$APP6'")
JOB6=$(srv "select public.zella_signup_provision_start(a, null, '$OWNER') from public.signup_applications a where a.id = '$APP6'")
q "update public.signup_provision_jobs set steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{\"state\": \"done\"}' else x end order by o)
     from jsonb_array_elements(steps) with ordinality t(x, o)) where id = '$JOB6'" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
T6=$(srv "select x ->> 'token' from jsonb_array_elements(public.zella_signup_number_claim(5)) x where x ->> 'job' = '$JOB6'")
srv "select public.zella_signup_number_none('$JOB6', '$T6', '[\"737\", \"Austin, TX\", \"TX\"]')" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
[ "$(step "$JOB6" number reason)" = "no_number_found" ] && ok "nothing found: the step waits for a person" || bad "none: $(step "$JOB6" number reason)"
[ "$(q "select count(*) from public.platform_alerts where kind = 'signup_number_not_found' and dedupe_key = 'signup_number:$JOB6'")" = "1" ] && ok "with one urgent alert to the owners" || bad "none alert"
r=$(as "$PARTNER" "select (select s ->> 'action' || '|' || (s ->> 'words') from jsonb_array_elements(public.zella_admin_signup_provision('$APP6') -> 'steps') s where s ->> 'key' = 'number')" aal2)
[ "$r" = "pick_number|No number found in the chosen area code or the business's state. Pick a number." ] && ok "the signup page offers Pick a number, in words" || bad "pick: $r"
[ "$(srv "select jsonb_array_length(public.zella_signup_number_claim(5))")" = "0" ] && ok "and the worker stops searching" || bad "stopped"
as "$PARTNER" "select set_config('zella.system_job', '$JOB6', true), set_config('zella.system_actor', 'signup_auto_approval', true), set_config('zella.system_delegate', '$PARTNER', true); select public.zella_admin_signup_provision_retry('$APP6', 'number')" aal2 > /dev/null
r=$(q "select coalesce(user_id::text, 'nobody') || '|' || (new_data ? 'actor') from public.audit_logs where action = 'signup.provision_retried' and business_id = '$B6' order by created_at desc limit 1")
[ "$r" = "$PARTNER|false" ] && ok "a signed in admin who sets the settings first is still named on their own action" || bad "forged by a client: $r"
srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
[ "$(step "$JOB6" number reason):$(step "$JOB6" number round)" = "number_search:1" ] && ok "Search again: a new search in a new round" || bad "search again: $(step "$JOB6" number reason) $(step "$JOB6" number round)"
# --- one purchase, never two (7e): Telnyx has no idempotency key on number orders, so every purchase (this worker's and the
# Numbers page's) is recorded before it is sent and looked up, never repeated blindly. Written before the functions.
bk() { q "update public.number_order_attempts set $2 where order_id = '$1'" > /dev/null; }                       # move the clock
due() { bk "$1" "next_check_at = now() - interval '1 second', lease_until = null"; }
tok() { srv "select x ->> 'token' from jsonb_array_elements(public.zella_number_order_check_claim(5)) x where x #>> '{order,id}' = '$1'"; }
chk() { due "$1"; local t; t=$(tok "$1"); srv "select public.zella_number_order_check_result('$1', '$t', '$2', '${3:-}', null) ->> 'next'"; }
alerts() { q "select count(*) from public.platform_alerts where kind = 'number_order_unresolved' and dedupe_key = 'number_order_unresolved:$1'"; }
buying() {   # an order of the Numbers page (no signup behind it), asked by the partner, approved and claimed by the owner
  local id; id=$(srv "select public.zella_number_order_request('$PARTNER', 'purchase', '$1', null, null, 'A spare line', gen_random_uuid()) ->> 'id'")
  srv "select public.zella_number_order_decide('$OWNER', '$id', true, 'Fine')" > /dev/null; srv "select public.zella_number_order_claim('$OWNER', '$id')" > /dev/null; echo "$id"; }
NO1=$(buying +17375550201)
r=$(srv "select public.zella_number_order_attempt_start('$NO1') ->> 'send'"); [ "$r" = "true" ] && ok "the purchase is recorded before it is sent" || bad "attempt start: $r"
[ "$(q "select reference || '|' || e164 || '|' || sends from public.number_order_attempts where order_id = '$NO1'")" = "zella-voice-$NO1|+17375550201|1" ] && ok "with our reference and the number" || bad "attempt row"
r=$(srv "select public.zella_number_order_attempt_start('$NO1') ->> 'send'"); [ "$r" = "false" ] && ok "only one caller may ever send it" || bad "second start: $r"
[ "$(srv "select jsonb_array_length(public.zella_number_order_check_claim(5))")" = "0" ] && ok "a check waits until the sender must have finished" || bad "early check"
r=$(q "select next_check_at <= now() + interval '2 minutes' from public.number_order_attempts where order_id = '$NO1'"); [ "$r" = "t" ] && ok "a crash after sending is covered: a check is due by itself" || bad "crash cover: $r"
srv "select public.zella_number_order_attempt_unresolved('$NO1', 'Telnyx didn''t answer (TimeoutError)', null)" > /dev/null
[ "$(q "select status || '|' || (error like 'Telnyx didn''t answer%checking%') from public.number_orders where id = '$NO1'")" = "placing|true" ] && ok "an unknown outcome leaves the order being placed, said in words" || bad "unresolved words: $(q "select status || error from public.number_orders where id = '$NO1'")"
r=$(srv "select public.zella_number_order_request('$PARTNER', 'purchase', '+17375550201', null, null, 'Again', gen_random_uuid())"); [ "$r" = "ORDER_OPEN" ] && ok "the number can't be ordered again meanwhile" || bad "order open: $r"
due "$NO1"; T1=$(tok "$NO1"); [ -n "$T1" ] && [ -z "$(tok "$NO1")" ] && ok "one worker at a time checks it" || bad "check claim"
r=$(srv "select public.zella_number_order_check_result('$NO1', gen_random_uuid(), 'absent', null, null)"); [ "$r" = "CLAIM_LOST" ] && ok "an old check's answer is refused" || bad "check token: $r"
srv "select public.zella_number_order_check_result('$NO1', '$T1', 'absent', null, null)" > /dev/null
r="$(chk "$NO1" absent)$(chk "$NO1" absent)$(chk "$NO1" absent)$(chk "$NO1" absent)"; [ "$r" = "waitwaitwaitwait" ] && ok "not found is no proof before 30 minutes, however often it was checked" || bad "too early: $r"
bk "$NO1" "last_sent_at = now() - interval '31 minutes'"
r=$(chk "$NO1" lookup_failed 'no answer'); r="$r$(chk "$NO1" absent)$(chk "$NO1" absent)$(chk "$NO1" absent)"; [ "$r" = "waitwaitwaitwait" ] && ok "a failed lookup starts the clean checks again" || bad "reset: $r"
r=$(chk "$NO1" absent); [ "$r" = "send" ] && [ "$(q "select sends from public.number_order_attempts where order_id = '$NO1'")" = "2" ] && ok "30 minutes and four clean checks in a row: sent once more, recorded first" || bad "send: $r"
bk "$NO1" "last_sent_at = now() - interval '31 minutes'"
r="$(chk "$NO1" absent)$(chk "$NO1" absent)$(chk "$NO1" absent)$(chk "$NO1" absent)"; [ "$r" = "waitwaitwaitstop" ] && ok "never a third time: it stops for a person" || bad "third: $r"
srv "select public.zella_number_order_settle('$NO1', 'needs_check', null, null, null, 'Stopped')" > /dev/null
[ "$(alerts "$NO1")" = "1" ] && [ "$(q "select status from public.number_orders where id = '$NO1'")" = "needs_check" ] && ok "with one urgent alert to the owners" || bad "stop alert: $(alerts "$NO1")"
[ "$(srv "select jsonb_array_length(public.zella_number_order_check_claim(5))")" = "0" ] && ok "and nothing checks or sends it any more" || bad "after stop"
# the lookup itself fails
NO2=$(buying +17375550202); srv "select public.zella_number_order_attempt_start('$NO2')" > /dev/null
r="$(chk "$NO2" lookup_failed)$(chk "$NO2" lookup_failed)$(chk "$NO2" lookup_failed)"; [ "$r" = "waitwaitstop" ] && [ "$(alerts "$NO2")" = "1" ] && ok "three failed lookups: stopped, one alert, nothing sent" || bad "lookup: $r $(alerts "$NO2")"
r=$(chk "$NO2" lookup_failed); [ "$r" = "stop" ] && [ "$(alerts "$NO2")" = "1" ] && ok "a stop that wasn't recorded is said again, still one alert" || bad "stop again: $r"
# still processing, then too long; found, adopted as the approver
NO3=$(buying +17375550203); srv "select public.zella_number_order_attempt_start('$NO3')" > /dev/null
[ "$(chk "$NO3" pending)" = "wait" ] && ok "an order Telnyx is still processing is looked at again" || bad "pending"
bk "$NO3" "provider_order_id = 'ord-9'"; [ "$(chk "$NO3" absent)" = "stop" ] && ok "an order seen once that is gone later is unclear: a person looks" || bad "seen then absent"
srv "select public.zella_number_order_settle('$NO3', 'completed', 'ord-9', 'num-9', 'vapi-9', null)" > /dev/null
[ "$(q "select status || '|' || provider_order_id || '|' || provider_number_id from public.number_orders where id = '$NO3'")" = "completed|ord-9|num-9" ] && ok "an order found at Telnyx is adopted" || bad "adopt"
[ "$(q "select user_id || '|' || (new_data ? 'actor') from public.audit_logs where action = 'telephony.number_order_completed' and entity_id = '$NO3'")" = "$OWNER|false" ] && ok "in the name of the person who approved it" || bad "adopt audit"
# nobody checks (the worker is down, or an older caller crashed with nothing recorded): the database itself stops it
NO4=$(buying +17375550204); q "update public.number_orders set updated_at = now() - interval '4 hours' where id = '$NO4'" > /dev/null
srv "select public.zella_dispatch_signup_number()" > /dev/null
[ "$(q "select status from public.number_orders where id = '$NO4'")|$(alerts "$NO4")" = "needs_check|1" ] && ok "a purchase nobody settled in 3 hours goes to a person, with one alert" || bad "watch: $(q "select status from public.number_orders where id = '$NO4'") $(alerts "$NO4")"
# the switch: nothing is sent, and nothing is checked, while number buying is off
NO5=$(buying +17375550205)
q "update public.platform_settings set value = 'false'::jsonb where key = 'number_orders_enabled'" > /dev/null
r=$(srv "select public.zella_number_order_attempt_start('$NO5')"); [ "$r" = "SWITCH_OFF" ] && ok "switched off at the last moment: nothing may be sent (NN-3)" || bad "switch at start: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'number_orders_enabled'" > /dev/null
r=$(as "$OWNER" "select public.zella_number_order_check_claim(1)" aal2); [[ "$r" == "permission denied"* ]] && ok "the purchase functions are server only" || bad "attempt grant: $r"
r=$(as "$OWNER" "select count(*) from public.number_order_attempts" aal2); [[ "$r" == "permission denied"* ]] && ok "and so is the record" || bad "attempt table: $r"
out=$("$REPO/tests/mfa_policy_gap/guard.sh" --db "$DB" 2>&1) && ok "every table, the new one too, carries the two step sign in rule" || bad "two step rule: $(grep -m1 FAIL <<< "$out")"
# a signup whose number was taken in between looks for another by itself; a purchase that needs a check says so
T6=$(srv "select x ->> 'token' from jsonb_array_elements(public.zella_signup_number_claim(5)) x where x ->> 'job' = '$JOB6'")
srv "select public.zella_signup_number_found('$JOB6', '$T6', '+17375550301', 'area_code')" > /dev/null
srv "select public.zella_signup_number_place_claim(5)" > /dev/null; O6=$(q "select id from public.number_orders where e164 = '+17375550301'")
srv "select public.zella_signup_number_place_finish('$JOB6', '$O6', 'failed', null, null, null, 'This number was taken before it could be bought (422: no longer available)')" > /dev/null
[ "$(step "$JOB6" number state):$(step "$JOB6" number reason):$(step "$JOB6" number round)" = "waiting:number_search:2" ] && ok "a number taken in between: another one is searched for by itself, in a new round" || bad "taken: $(step "$JOB6" number state) $(step "$JOB6" number reason) $(step "$JOB6" number round)"
T6=$(srv "select x ->> 'token' from jsonb_array_elements(public.zella_signup_number_claim(5)) x where x ->> 'job' = '$JOB6'")
srv "select public.zella_signup_number_found('$JOB6', '$T6', '+17375550302', 'area_code')" > /dev/null
srv "select public.zella_signup_number_place_claim(5)" > /dev/null; O6=$(q "select id from public.number_orders where e164 = '+17375550302'")
srv "select public.zella_number_order_attempt_start('$O6')" > /dev/null; srv "select public.zella_number_order_attempt_unresolved('$O6', 'Telnyx didn''t answer', null)" > /dev/null
srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
[ "$(srv "select jsonb_array_length(public.zella_signup_number_claim(5))")" = "0" ] && ok "while a signup's purchase is unresolved no other number is searched for" || bad "searched while unresolved"
srv "select public.zella_number_order_settle('$O6', 'needs_check', null, null, null, 'Stopped')" > /dev/null; srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
[ "$(step "$JOB6" number reason)" = "number_check" ] && ok "a signup's purchase that needs a check says so on its step" || bad "check reason: $(step "$JOB6" number reason)"
[ "$(alerts "$O6")" = "1" ] && ok "and alerts the owners once" || bad "signup check alert: $(alerts "$O6")"
srv "select public.zella_number_order_resolve('$OWNER', '$O6', 'failed', 'Not at Telnyx', null, null)" > /dev/null; srv "select public.zella_signup_provision_tick('$JOB6')" > /dev/null
[ "$(step "$JOB6" number state):$(step "$JOB6" number reason)" = "failed:number_order_failed" ] && ok "a person records it wasn't bought: the step waits for Try again" || bad "resolved: $(step "$JOB6" number state) $(step "$JOB6" number reason)"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback is refused while a purchase is unresolved" || bad "rollback in use: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'number_orders_enabled'" > /dev/null

# --- rollback refused while a job uses this file's columns? (no: the columns are expand only and dropped with the data)
echo "passed $passes, failed $fails"
[ "$fails" = 0 ]
