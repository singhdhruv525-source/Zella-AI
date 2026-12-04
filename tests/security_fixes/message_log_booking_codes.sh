#!/usr/bin/env bash
# Build the current manifest and test the outbound log migration without sending any messages.
set -euo pipefail
cd "$(dirname "$0")/../.."
host=${ZPG_HOST:-/var/lib/postgresql/zella-sec}
port=${ZPG_PORT:-55433}
db=zbooking_logs
. tests/lib/isolated_guard.sh
zella_require_isolated "$host" "$port" "$db"
bash tests/lib/build_live.sh "$db"
psql -X -h "$host" -p "$port" -U postgres -d "$db" -v ON_ERROR_STOP=1 \
  -f tests/security_fixes/message_log_booking_codes.sql
