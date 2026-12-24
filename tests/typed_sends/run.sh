#!/usr/bin/env bash
# sql/zella_typed_sends.sql: a text or email typed in Messages, and the AI's own text, all the way: written by a person through the app's own
# function, handed out, checked, sent by the REAL workflow file (n8n/workflows/zella-message-sender.json) to a PRETEND Telnyx, Resend and Gmail,
# and shown as delivered when the provider says so. On an ISOLATED copy of production now and the pending files before it, never production
# (QA-1); made up people only (SEC-4); no provider is ever called. BEFORE=1 leaves the file out: the check marked "before" then holds.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-ztypeds_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_typed_sends
pcy_cycle
o=$(ZDB=$DB node "$HERE/flow.mjs"); rc=$?; echo "$o"; passes=$((passes + $(grep -c '^PASS' <<< "$o"))); fails=$((fails + $(grep -c '^FAIL' <<< "$o"))); [ "$rc" = 0 ] || [ "$(grep -c '^FAIL' <<< "$o")" != 0 ] || bad "flow.mjs ended early"
[ "${BEFORE:-0}" = 1 ] && { pcy_end; exit; }
# undone only when no worker has a message
q "update public.sms_messages set status = 'queued', metadata = (metadata - 'send_unknown') || '{\"typed\": {\"until\": \"2999-01-01T00:00:00Z\"}}' where id = (select id from public.sms_messages where direction = 'outbound' and conversation_id is not null and not metadata ? 'dedupe_key' limit 1)" > /dev/null
has "the rollback waits for a message that is out" "$(run "$RB")" ROLLBACK_BUSY
q "update public.sms_messages set status = 'sent', metadata = metadata - 'typed' where metadata ? 'typed'" > /dev/null
pcy_drift "create or replace function public.zella_failed_work(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$"
pcy_end
