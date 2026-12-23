#!/usr/bin/env bash
# Sourced by tests that run the real owner-provision-business edge function under Deno against the local stand in
# (tests/browser/local-backend.mjs, every read capped at 1,000 rows like PostgREST's max_rows). Needs REPO, DB, B,
# BPORT and FPORT. Local test servers and the isolated database only, never production (QA-1). Test people only.
#   zella_start_provision_stand_in   starts both servers (stopped, and LOG removed, when the script exits), waits for
#                                    them and signs in ADMIN, RO and OWNER; ANON is the public test key
#   call <token> <json>              posts to owner-provision-business; prints the HTTP status, the body goes to $LOG/out
token() { curl -s "$B/auth/v1/token?grant_type=password" -H 'content-type: application/json' -d "{\"email\":\"$1\",\"password\":\"Test-pass-1\"}" | python3 -c 'import sys,json;print(json.load(sys.stdin).get("access_token",""))'; }
call() { curl -s -o "$LOG/out" -w '%{http_code}' "$B/functions/v1/owner-provision-business" -H "authorization: Bearer $1" -H "apikey: $ANON" -H 'content-type: application/json' -d "$2"; }
zella_start_provision_stand_in() {
  LOG=$(mktemp -d)
  ZDB=$DB PORT=$BPORT ZMAX_ROWS=1000 ZTEST_PASSWORD_AAL2=1 ZFUNCTIONS="{\"owner-provision-business\":$FPORT}" node "$REPO/tests/browser/local-backend.mjs" > "$LOG/backend.log" 2>&1 &
  BPID=$!
  SUPABASE_URL=$B SUPABASE_ANON_KEY=sb_publishable_local_test_only ZELLA_SERVER_SECRET_KEY=sb_secret_local_test_only ZELLA_APP_URL=http://localhost:5160 \
    deno run -A --no-lock --config "$REPO/web/supabase/functions/owner-provision-business/deno.json" "$REPO/tests/browser/run-function.ts" owner-provision-business $FPORT > "$LOG/fn.log" 2>&1 &
  FPID=$!
  # what the suite already does at its end (dropping its database) still runs, after the servers have let go of it
  local before; before=$(trap -p EXIT); before=${before#trap -- }; before=${before% EXIT}; eval "ZPROV_BEFORE=${before:-''}"
  trap 'kill $BPID $FPID 2>/dev/null; wait $BPID $FPID 2>/dev/null; rm -rf "$LOG"; eval "$ZPROV_BEFORE"' EXIT
  for _ in $(seq 60); do grep -q "on $FPORT" "$LOG/fn.log" 2>/dev/null && grep -q "stand-in" "$LOG/backend.log" 2>/dev/null && break; sleep 0.5; done
  ADMIN=$(token admin@zella.test); RO=$(token readonly@zella.test); OWNER=$(token owner@glow.test); ANON=sb_publishable_local_test_only
}
