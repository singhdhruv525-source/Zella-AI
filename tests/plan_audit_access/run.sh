#!/usr/bin/env bash
# Exercise the actual plan writer and RLS on an isolated copy of the tracked production schema.
set -euo pipefail
cd "$(dirname "$0")/../.."
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zaudit_plan_access
bash tests/lib/build_live.sh "$DB"
psql -X -v ON_ERROR_STOP=1 -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -f tests/plan_audit_access/test.sql
