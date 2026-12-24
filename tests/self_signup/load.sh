#!/usr/bin/env bash
# Many sign-ups at once (owner, 21 Dec 2026): sql/zella_self_signup.sql under load, on an ISOLATED copy of production's
# schema only (never production, QA-1). Made up users only.
#   USERS (default 300) users at once, each in its own connection, running start, consent (3), business, Teach Ava (8),
#   voice and plan; every 10th user shares a website with others (so the duplicate check's per-value locks are used).
#   Then RETRIES (default 50) parallel calls of the same business save with the same key from one more user.
# Pass: no deadlock; every call ends in success or a clear refusal code; one application and one business per user;
# no application or business tied to another user (no cross-tenant leak); the retries make one business. Prints p50,
# p95 and max per call (ms). This proves the database logic under concurrency on this machine, not production
# capacity: the real limits are Supabase's connection pool and plan (docs/admin/deploy-steps for this file).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zss_load_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zss_live_tpl}; USERS=${USERS:-300}; RETRIES=${RETRIES:-50}; PAR=${PAR:-80}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
W=$(mktemp -d); trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; rm -rf "$W"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# production now has the file (sql/MANIFEST), so nothing is applied: what production does today is measured
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live';
   update public.platform_settings set value = value || '[{\"id\": \"v-katie\", \"name\": \"Katie\", \"language\": \"en\", \"provider\": \"cartesia\"}]'::jsonb where key = 'voice_tts_choices';
   insert into public.legal_documents (kind, version, title, body, status) values ('terms', '1.0-load', 'Terms', 'Made up terms.', 'draft');
   insert into auth.users (id, email) select ('10ad0000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid, 'load' || i || '@load' || (i % 37) || '.test'
     from generate_series(1, $USERS + 1) i" > /dev/null || { echo "FAIL fixtures"; exit 1; }
sha() { q "select encode(sha256(convert_to($1, 'UTF8')), 'hex')"; }
TV=$(q "select public.zella_legal_current('terms') ->> 'version'"); TH=$(sha "public.zella_legal_current('terms') ->> 'body'")
PV=$(q "select public.zella_legal_current('privacy') ->> 'version'"); PH=$(sha "public.zella_legal_current('privacy') ->> 'body'")
CV=$(q "select value ->> 'version' from public.platform_settings where key = 'signup_calls_consent'"); CH=$(sha "(select value ->> 'text' from public.platform_settings where key = 'signup_calls_consent')")

# the hours as Create Business's day picker holds them (D-351), and the questions the voice step waits for since the shorter Teach step
WEEK='{"days":{'; for d in mon tue wed thu fri; do WEEK="$WEEK\"$d\":{\"closed\":false,\"open\":\"08:00\",\"close\":\"18:00\",\"extra\":[]},"; done
WEEK="$WEEK\"sat\":{\"closed\":true},\"sun\":{\"closed\":true}}}"
# one script per user: every call in its own transaction, signed in as that user, timed
for i in $(seq 1 "$USERS"); do
  uid="10ad0000-0000-0000-0000-$(printf '%012d' "$i")"; site=$([ $((i % 10)) = 0 ] && echo "shared$((i % 3)).test" || echo "site$i.test")
  {
    echo "\\set ON_ERROR_STOP 0"
    call() { echo "begin; select set_config('request.jwt.claims', '{\"sub\":\"$uid\",\"role\":\"authenticated\"}', true); set local role authenticated;"
             echo "select 'T|$1|' || extract(epoch from clock_timestamp())::text;"; echo "select 'R|$1|' || ($2)::text;"
             echo "select 'E|$1|' || extract(epoch from clock_timestamp())::text; commit;"; }
    call start "public.zella_signup_start()"
    call consent "public.zella_signup_consent('terms', '$TV', '$TH')"
    call consent "public.zella_signup_consent('privacy', '$PV', '$PH')"
    call consent "public.zella_signup_consent('calls', '$CV', '$CH')"
    call business "public.zella_signup_business_save('{\"name\":\"Load Shop $i\",\"industry_id\":\"$IND\",\"website\":\"$site\",\"phone\":\"512555$(printf '%04d' "$i")\"}', '20ad0000-0000-0000-0000-$(printf '%012d' "$i")')"
    for s in services service_area questions emergencies transfers never_say; do
      call teach "public.zella_signup_teach_save('$s', '{\"items\":[{\"name\":\"Item $i\"}]}', true)"
    done
    call teach "public.zella_signup_teach_save('hours', '$WEEK', true)"
    call teach "public.zella_signup_teach_save('top_questions', '{\"items\":[{\"question\":\"Do you do repairs?\",\"answer\":\"Yes, item $i.\"}]}', true)"
    call voice "public.zella_signup_voice_save('v-katie', array['en'], 'Ava', null)"
    call plan "public.zella_signup_plan_choose('nova', 'monthly', null)"
  } > "$W/u$i.sql"
done
start=$(date +%s.%N)
seq 1 "$USERS" | xargs -P "$PAR" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/u{}.sql' > '$W/u{}.out' 2>&1"
end=$(date +%s.%N)

# the retries: one user, the same save with the same key, all at once
RU="10ad0000-0000-0000-0000-$(printf '%012d' $((USERS + 1)))"
{ echo "begin; select set_config('request.jwt.claims', '{\"sub\":\"$RU\",\"role\":\"authenticated\"}', true); set local role authenticated;"
  echo "select public.zella_signup_start(); select public.zella_signup_consent('terms', '$TV', '$TH'); select public.zella_signup_consent('privacy', '$PV', '$PH'); select public.zella_signup_consent('calls', '$CV', '$CH'); commit;"; } > "$W/r0.sql"
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d "$DB" -f "$W/r0.sql" > /dev/null 2>&1
echo "begin; select set_config('request.jwt.claims', '{\"sub\":\"$RU\",\"role\":\"authenticated\"}', true); set local role authenticated; select 'R|retry|' || public.zella_signup_business_save('{\"name\":\"Retry Shop\",\"industry_id\":\"$IND\"}', '30ad0000-0000-0000-0000-000000000001')::text; commit;" > "$W/r.sql"
seq 1 "$RETRIES" | xargs -P "$RETRIES" -I{} sh -c "psql -h '$ZPG_HOST' -p '$ZPG_PORT' -U postgres -qtAX -d '$DB' -f '$W/r.sql' > '$W/r{}.out' 2>&1"

fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
cat "$W"/u*.out "$W"/r*.out > "$W/all.out"
dl=$(grep -ci deadlock "$W/all.out"); [ "$dl" = 0 ] && ok "no deadlock" || bad "$dl deadlocks"
errs=$(grep -E 'ERROR:' "$W/all.out" | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/' | sort | uniq -c | tr '\n' ' ')
[ -z "$errs" ] && ok "every call succeeded" || { odd=$(grep -E 'ERROR:' "$W/all.out" | grep -vE 'ERROR: +([A-Z_]{4,}|current transaction is aborted)' | head -3); [ -z "$odd" ] && ok "refusals all have a clear code: $errs" || bad "unclear errors: $odd"; }
apps=$(q "select count(*) from public.signup_applications"); biz=$(q "select count(*) from public.businesses where origin = 'self_signup'")
[ "$apps" = "$((USERS + 1))" ] && ok "one application per user ($apps)" || bad "applications: $apps"
[ "$biz" = "$((USERS + 1))" ] && ok "one business per user, the retries included ($biz)" || bad "businesses: $biz"
done_n=$(q "select count(*) from public.signup_applications where status = 'plan_chosen'"); [ "$done_n" = "$USERS" ] && ok "every user reached the plan step ($done_n)" || bad "reached plan: $done_n"
leak=$(q "select count(*) from public.signup_applications s join public.businesses b on b.id = s.business_id
            where b.name <> 'Load Shop ' || ltrim(right(s.user_id::text, 12), '0') and b.name <> 'Retry Shop'")
[ "$leak" = 0 ] && ok "no application tied to another user's business" || bad "cross-tenant: $leak"
dupb=$(q "select count(*) from (select business_id from public.signup_applications group by 1 having count(*) > 1) x"); [ "$dupb" = 0 ] && ok "no business shared" || bad "shared: $dupb"
rb=$(grep -h '^R|retry|' "$W"/r*.out | sed -E 's/.*"business_id": "([^"]+)".*/\1/' | sort -u | wc -l); [ "$rb" = 1 ] && ok "$RETRIES retries of the same save: one business" || bad "retries made $rb businesses"
shared=$(q "select count(*) from public.signup_applications s where s.norm_domain like 'shared%' and jsonb_array_length(s.risk_flags -> 'matches') > 0")
want=$(q "select count(*) from public.signup_applications where norm_domain like 'shared%'")
[ "$shared" = "$want" ] && ok "every shared website was flagged ($shared of $want)" || bad "flags under load: $shared of $want"
# timings per call
python3 -I - "$W/all.out" <<'PY'
import sys, collections
t = {}; d = collections.defaultdict(list); f = None
for line in open(sys.argv[1]):
    p = line.strip().split('|')
    if len(p) == 3 and p[0] == 'T': f = (p[1], float(p[2]))
    elif len(p) == 3 and p[0] == 'E' and f and f[0] == p[1]: d[p[1]].append((float(p[2]) - f[1]) * 1000); f = None
for k in ['start', 'consent', 'business', 'teach', 'voice', 'plan']:
    v = sorted(d[k])
    if v: print(f"TIME {k:9s} n={len(v):5d} p50={v[len(v)//2]:7.1f} ms p95={v[int(len(v)*0.95)-1]:7.1f} ms max={v[-1]:7.1f} ms")
PY
echo "TIME total wall $(python3 -c "print(round($end-$start,1))") s for $USERS users ($PAR connections at once)"
[ "$fails" = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
