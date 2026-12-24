#!/usr/bin/env bash
# Many paid sign-ups finishing their checklist at once (sql/zella_signup_checklist.sql under load), on an ISOLATED copy
# of production's schema only (never production, QA-1). Made up users only.
#   USERS (default 300) paid applicants at once, each in its own connection: phone choice (every other one keeps their
#   own number), notifications, the ID photo (recorded as the server would), then Submit. Then RETRIES (default 50)
#   parallel Submits from one more applicant.
# Pass: no deadlock; every call ends in success or a clear refusal code; every applicant submitted exactly once; one
# alert per application; no application touched another user's business; the retries submit once.
# This proves the database logic under concurrency on this machine, not production capacity (the deploy steps say what
# to check on the real plan).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsck_load_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsck_live_tpl}; USERS=${USERS:-300}; RETRIES=${RETRIES:-50}; PAR=${PAR:-80}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
W=$(mktemp -d); trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; rm -rf "$W"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# production now has the file (sql/MANIFEST), so nothing is applied: what production does today is measured
IND=$(q "select id from public.industries where slug = 'plumbing'")
N=$((USERS + 1))
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live';
   insert into auth.users (id, email) select ('20ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'chk' || i || '@load.test' from generate_series(1, $N) i;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     select ('21ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'Load Shop ' || i, '$IND', 'started', false, 'America/Chicago', 'self_signup'
     from generate_series(1, $N) i;
   -- Teach Ava answered and confirmed, the card held: a submission needs both (CHECKLIST_INCOMPLETE otherwise)
   insert into public.signup_applications (user_id, business_id, draft, hold_payment_intent, hold_amount_minor, held_at, hold_deadline, status)
     select ('20ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, ('21ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
            jsonb_build_object('teach', (select jsonb_object_agg(s, jsonb_build_object('content', '{\"items\": [{\"name\": \"Item\"}]}'::jsonb, 'hash', 'h', 'confirmed', true, 'at', now()))
              from unnest(array['services', 'hours', 'service_area', 'questions', 'emergencies', 'transfers', 'never_say', 'top_questions']) s)),
            'pi_chk_' || i, 50000, now(), now() + interval '6 days', 'held'
     from generate_series(1, $N) i" > /dev/null || { echo "FAIL fixtures"; exit 1; }

for i in $(seq 1 "$N"); do
  uid="20ad0000-0000-0000-0000-$(printf '%012d' "$i")"; biz="21ad0000-0000-0000-0000-$(printf '%012d' "$i")"
  phone=$([ $((i % 2)) = 0 ] && echo "'keep', '{\"number\":\"512555$(printf '%04d' "$i")\",\"carrier\":\"verizon\"}'" || echo "'new', '{\"area_code\":\"512\"}'")
  {
    echo "\\set ON_ERROR_STOP 0"
    call() { echo "begin; select set_config('request.jwt.claims', '{\"sub\":\"$uid\",\"role\":\"authenticated\"}', true); set local role authenticated;"
             echo "select 'T|$1|' || extract(epoch from clock_timestamp())::text;"; echo "select 'R|$1|' || ($2)::text;"
             echo "select 'E|$1|' || extract(epoch from clock_timestamp())::text; commit;"; }
    call phone "public.zella_signup_number_reserve($phone)"
    call notify "public.zella_signup_notifications_save('{\"email\":true,\"events\":[\"new_call\"]}')"
    echo "select 'T|id|' || extract(epoch from clock_timestamp())::text;"
    echo "select 'R|id|' || public.zella_signup_identity_document_add('$biz', '$uid', 'owner_identity', '$biz/owner_identity/$(printf '%08d' "$i")-0000-0000-0000-000000000000.jpg', 'id.jpg', 'image/jpeg', 1000)::text;"
    echo "select 'E|id|' || extract(epoch from clock_timestamp())::text;"
    [ "$i" -le "$USERS" ] && call submit "public.zella_signup_submit()"
  } > "$W/u$i.sql"
done
start=$(date +%s.%N)
seq 1 "$N" | xargs -P "$PAR" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/u{}.sql' > '$W/u{}.out' 2>&1"
end=$(date +%s.%N)
# the retries: the last applicant presses Submit RETRIES times at once
RU="20ad0000-0000-0000-0000-$(printf '%012d' "$N")"
echo "begin; select set_config('request.jwt.claims', '{\"sub\":\"$RU\",\"role\":\"authenticated\"}', true); set local role authenticated; select 'R|retry|' || public.zella_signup_submit()::text; commit;" > "$W/r.sql"
seq 1 "$RETRIES" | xargs -P "$RETRIES" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/r.sql' > '$W/r{}.out' 2>&1"

fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
cat "$W"/u*.out "$W"/r*.out > "$W/all.out"
dl=$(grep -ci deadlock "$W/all.out"); [ "$dl" = 0 ] && ok "no deadlock" || bad "$dl deadlocks"
errs=$(grep -E 'ERROR:' "$W/all.out" | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/' | sort | uniq -c | tr '\n' ' ')
[ -z "$errs" ] && ok "every call succeeded" || { odd=$(grep -E 'ERROR:' "$W/all.out" | grep -vE 'ERROR: +([A-Z_]{4,}|current transaction is aborted)' | head -3); [ -z "$odd" ] && ok "refusals all have a clear code: $errs" || bad "unclear errors: $odd"; }
sub=$(q "select count(*) from public.signup_applications where status = 'submitted'"); [ "$sub" = "$N" ] && ok "every applicant submitted ($sub), the retries once" || bad "submitted: $sub of $N"
al=$(q "select count(*) from public.platform_alerts where kind = 'signup_submitted'"); [ "$al" = "$N" ] && ok "one alert per application ($al)" || bad "alerts: $al"
rs=$(grep -h '^R|retry|' "$W"/r*.out | wc -l); [ "$rs" = 1 ] && ok "$RETRIES Submits at once: one succeeds, the rest refused" || bad "retry successes: $rs"
leak=$(q "select count(*) from public.business_verification_documents d join public.signup_applications s on s.business_id = d.business_id where d.uploaded_by <> s.user_id")
[ "$leak" = 0 ] && ok "no document on another user's business" || bad "cross-tenant: $leak"
python3 -I - "$W/all.out" <<'PY'
import sys, collections
d = collections.defaultdict(list); f = None
for line in open(sys.argv[1]):
    p = line.strip().split('|')
    if len(p) == 3 and p[0] == 'T': f = (p[1], float(p[2]))
    elif len(p) == 3 and p[0] == 'E' and f and f[0] == p[1]: d[p[1]].append((float(p[2]) - f[1]) * 1000); f = None
for k in ['phone', 'notify', 'id', 'submit']:
    v = sorted(d[k])
    if v: print(f"TIME {k:7s} n={len(v):5d} p50={v[len(v)//2]:7.1f} ms p95={v[int(len(v)*0.95)-1]:7.1f} ms max={v[-1]:7.1f} ms")
PY
echo "TIME total wall $(python3 -c "print(round($end-$start,1))") s for $N applicants ($PAR connections at once)"
[ "$fails" = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
