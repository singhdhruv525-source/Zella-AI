#!/usr/bin/env bash
# Many admin decisions at once (sql/zella_signup_approval.sql under load), on an ISOLATED copy of production's schema
# only (never production, QA-1). Made up users, payments and model names only.
#   APPS (default 50) submitted sign-ups decided at once, each in its own connection by one Zella Voice owner with a
#   fresh authenticator code: every third declined (each with two paid payments and a subscription), every third asked
#   for changes, the rest approved. Then CLICKS (default 30) parallel clicks on ONE more sign-up: half approve, half
#   decline, as two owners double clicking in two tabs.
# Pass: no deadlock; every call ends in success or a clear refusal code; each application decided exactly once with
# the decision asked; one job per approval; exactly one refund per paid payment and one cancel per subscription; one
# email per decision; the clicked sign-up ends with one decision, and at most one job or one set of refunds.
# This proves the database logic under concurrency on this machine, not production capacity.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsap_load_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsap_live_tpl}; APPS=${APPS:-50}; CLICKS=${CLICKS:-30}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
W=$(mktemp -d); trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; rm -rf "$W"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in zella_renewal_checkout zella_autopay_consent zella_self_signup zella_signup_checkout zella_signup_checklist zella_signup_approval; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL apply $f"; exit 1; }
done
IND=$(q "select id from public.industries where slug = 'plumbing'")
N=$((APPS + 1)); OWNER=30ad0000-0000-0000-0000-0000000000aa
uid() { echo "31ad0000-0000-0000-0000-$(printf '%012d' "$1")"; }; biz() { echo "32ad0000-0000-0000-0000-$(printf '%012d' "$1")"; }
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@load.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner') on conflict do nothing;
   insert into auth.users (id, email) select ('31ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'su' || i || '@load.test' from generate_series(1, $N) i;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     select ('32ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'Load Shop ' || i, '$IND', 'started', false, 'America/Chicago', 'self_signup' from generate_series(1, $N) i;
   insert into public.signup_applications (user_id, business_id, status, submitted_at)
     select ('31ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, ('32ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'submitted', now() - make_interval(mins => i)
     from generate_series(1, $N) i;
   insert into public.payments (business_id, amount, currency, status, provider, external_payment_id, amount_minor, paid_at)
     select ('32ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 499, 'usd', 'succeeded', 'stripe', 'pi_load_' || i || '_' || k, 49900, now()
     from generate_series(1, $N) i, generate_series(1, 2) k where i % 3 = 0 or i = $N;
   insert into public.subscriptions (business_id, status, provider, external_subscription_id, billing_interval)
     select ('32ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'active', 'stripe', 'sub_load_' || i, 'monthly' from generate_series(1, $N) i where i % 3 = 0 or i = $N;
   insert into public.platform_settings (key, value) values ('voice_llm_model', '\"model-default\"') on conflict (key) do update set value = excluded.value;
   insert into public.ai_model_choices (setting_key, value, reason, added_by) values ('voice_llm_model', 'model-default', 'Load list', '$OWNER') on conflict do nothing;
   select public.zella_ai_model_eval_record('voice_llm_model', 'model-default', true, 10, 0, 'load run')" > /dev/null || { echo "FAIL fixtures"; exit 1; }
CL="select set_config('request.jwt.claims', json_build_object('sub', '$OWNER', 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text, true); set local role authenticated;"
for i in $(seq 1 "$APPS"); do
  case $((i % 3)) in
    0) call="'decline', 'We could not confirm the business is real.', null, null" ;;
    1) call="'approve', null, null, 'model-default'" ;;
    2) call="'changes_requested', 'Please send a clearer photo ID.', '[{\"area\": \"id\"}]', null" ;;
  esac
  { echo "\\set ON_ERROR_STOP 0"; echo "begin; $CL"; echo "select 'T|d|' || extract(epoch from clock_timestamp())::text;"
    echo "select 'R|d|' || public.zella_admin_signup_decide((select id from public.signup_applications where user_id = '$(uid "$i")'), $call)::text;"
    echo "select 'E|d|' || extract(epoch from clock_timestamp())::text; commit;"; } > "$W/u$i.sql"
done
start=$(date +%s.%N)
seq 1 "$APPS" | xargs -P "$APPS" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/u{}.sql' > '$W/u{}.out' 2>&1"
end=$(date +%s.%N)
LAST=$(q "select id from public.signup_applications where user_id = '$(uid "$N")'")
for k in $(seq 1 "$CLICKS"); do
  if [ $((k % 2)) = 0 ]; then call="'approve', null, null, 'model-default'"; else call="'decline', 'Two tabs at once, declined in one.', null, null"; fi
  echo "\\set ON_ERROR_STOP 0
begin; $CL select 'R|click|' || (public.zella_admin_signup_decide('$LAST', $call) ->> 'changed'); commit;" > "$W/c$k.sql"
done
seq 1 "$CLICKS" | xargs -P "$CLICKS" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/c{}.sql' > '$W/c{}.out' 2>&1"

fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
cat "$W"/u*.out "$W"/c*.out > "$W/all.out"
dl=$(grep -ci deadlock "$W/all.out"); [ "$dl" = 0 ] && ok "no deadlock" || bad "$dl deadlocks"
errs=$(grep -E 'ERROR:' "$W/all.out" | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/' | sort | uniq -c | tr '\n' ' ')
[ -z "$errs" ] && ok "every call succeeded" || { odd=$(grep -E 'ERROR:' "$W/all.out" | grep -vE 'ERROR: +[A-Z_]{4,}' | head -3); [ -z "$odd" ] && ok "refusals all have a clear code: $errs" || bad "unclear errors: $odd"; }
want=$(python3 -c "n=$APPS; print(len([i for i in range(1,n+1) if i%3==1]), len([i for i in range(1,n+1) if i%3==2]), len([i for i in range(1,n+1) if i%3==0]))")
read -r WA WC WD <<< "$want"
r=$(q "select count(*) filter (where status = 'approved') || ' ' || count(*) filter (where status = 'changes_requested') || ' ' || count(*) filter (where status = 'declined') from public.signup_applications where id <> '$LAST'")
[ "$r" = "$WA $WC $WD" ] && ok "$APPS decisions at once: each decided as asked ($WA approved, $WC changes, $WD declined)" || bad "decisions: $r (want $WA $WC $WD)"
r=$(q "select count(*) from public.signup_provision_jobs j join public.signup_applications a on a.id = j.application_id where a.id <> '$LAST'"); [ "$r" = "$WA" ] && ok "one job per approval ($r)" || bad "jobs: $r"
r=$(q "select count(*) from public.billing_refunds r join public.signup_applications a on a.business_id = r.business_id where a.id <> '$LAST'"); [ "$r" = "$((WD * 2))" ] && ok "one refund per paid payment ($r)" || bad "refunds: $r"
r=$(q "select count(*) from public.billing_outbox o join public.signup_applications a on a.business_id = o.business_id where a.id <> '$LAST' and o.kind = 'cancel'"); [ "$r" = "$WD" ] && ok "one cancel per subscription ($r)" || bad "cancels: $r"
r=$(q "select count(*) from public.platform_emails e join public.signup_applications a on a.business_id = e.business_id where a.id <> '$LAST'"); [ "$r" = "$APPS" ] && ok "one email per decision ($r)" || bad "emails: $r"
ch=$(grep -h '^R|click|true' "$W"/c*.out | wc -l); [ "$ch" = 1 ] && ok "$CLICKS clicks on one sign-up: one decision made" || bad "click changes: $ch"
r=$(q "select a.status || ':' || (select count(*) from public.signup_provision_jobs where application_id = a.id) || ':' || (select count(*) from public.billing_refunds where business_id = a.business_id)
        || ':' || (select count(*) from public.billing_outbox where business_id = a.business_id) || ':' || (select count(*) from public.platform_emails where business_id = a.business_id) from public.signup_applications a where a.id = '$LAST'")
[ "$r" = "approved:1:0:0:1" ] || [ "$r" = "declined:0:2:3:1" ] && ok "the clicked sign-up: one outcome, never both, never twice ($r)" || bad "clicked: $r"
python3 -I - "$W/all.out" <<'PY'
import sys
v = []; t = None
for line in open(sys.argv[1]):
    p = line.strip().split('|')
    if len(p) == 3 and p[0] == 'T': t = float(p[2])
    elif len(p) == 3 and p[0] == 'E' and t is not None: v.append((float(p[2]) - t) * 1000); t = None
v.sort()
if v: print(f"TIME decide n={len(v)} p50={v[len(v)//2]:.1f} ms p95={v[int(len(v)*0.95)-1]:.1f} ms max={v[-1]:.1f} ms")
PY
echo "TIME total wall $(python3 -c "print(round($end-$start,1))") s for $APPS decisions at once"
[ "$fails" = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
