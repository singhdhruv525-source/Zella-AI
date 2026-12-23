#!/usr/bin/env bash
# Sourced by the runs that serve voice-rules locally: tests/calls/run.sh, tests/e2e/run.sh, tests/deploy/run_all.sh.
#   zvoice_start <checkout> <log folder>   the Supabase stand-in (tests/browser/local-backend.mjs, on ZDB) and that
#     checkout's voice-rules, each on a free port, and API set to the stand-in's address for the checks. False, with the
#     reason, when either doesn't answer
#   zvoice_stop    stops those two and nothing else
# Several agents run tests on one machine, so nothing here goes by a process's name: only the processes started here are
# stopped, each with its own process group. An exit stops them too, after whatever the script's own EXIT trap does.
# Test-only keys; nothing is sent. Its own check: tests/lib/local_voice_test.sh
ZVOICE_PIDS=()
zvoice_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
zvoice_stop() {
  local p; for p in ${ZVOICE_PIDS[@]+"${ZVOICE_PIDS[@]}"}; do kill -- "-$p" 2>/dev/null; done
  for p in ${ZVOICE_PIDS[@]+"${ZVOICE_PIDS[@]}"}; do wait "$p" 2>/dev/null; done
  ZVOICE_PIDS=(); }
# the port found free can be taken before the server listens on it (another run on this machine), so a start that fails is
# tried again on two new ones, three times in all
zvoice_start() {
  local n; for n in 1 2 3; do zvoice_try "$@" && return 0; done; return 1; }
zvoice_try() {
  local root=$1 logs=$2 back fn i key=sb_secret_local_test_only
  mkdir -p "$logs"; back=$(zvoice_port); fn=$(zvoice_port); export API=http://localhost:$back
  if [ -z "${ZVOICE_TRAP:-}" ]; then
    ZVOICE_TRAP=$(trap -p EXIT | sed -e "s/^trap -- '//" -e "s/' EXIT\$//" -e "s/'\\\\''/'/g")
    trap 'zvoice_stop; eval "${ZVOICE_TRAP# }"' EXIT; ZVOICE_TRAP=${ZVOICE_TRAP:- }
  fi
  # setsid: each gets a process group of its own, so what it starts itself (deno's launcher) stops with it
  PORT=$back ZFUNCTIONS="{\"voice-rules\":$fn}" setsid node "$REPO/tests/browser/local-backend.mjs" > "$logs/backend.log" 2>&1 &
  ZVOICE_PIDS+=($!)
  SUPABASE_URL=$API SUPABASE_ANON_KEY=sb_publishable_local_test_only ZELLA_SERVER_SECRET_KEY=$key SUPABASE_SERVICE_ROLE_KEY=$key \
    setsid deno run -A --no-lock --config "$root/web/supabase/functions/voice-rules/deno.json" "$root/tests/browser/run-function.ts" voice-rules "$fn" > "$logs/voice-rules.log" 2>&1 &
  ZVOICE_PIDS+=($!)
  for i in $(seq 1 60); do
    curl -s -o /dev/null "$API/" && grep -q "voice-rules on" "$logs/voice-rules.log" && return 0
    kill -0 "${ZVOICE_PIDS[0]}" 2>/dev/null && kill -0 "${ZVOICE_PIDS[1]}" 2>/dev/null || break   # one ended: its port was taken, or it can't start
    sleep 1
  done
  echo "voice-rules didn't start: $(tail -qn 2 "$logs/backend.log" "$logs/voice-rules.log" | tr '\n' ' ' | cut -c1-400)" >&2; zvoice_stop; return 1; }
