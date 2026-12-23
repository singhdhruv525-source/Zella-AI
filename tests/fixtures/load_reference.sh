#!/usr/bin/env bash
# Loads tests/fixtures/reference_config.sql (production CONFIGURATION, no customer data; UI-35) into a database on the
# ISOLATED test server only. Anything else is refused by tests/lib/isolated_guard.sh before any SQL runs: a network
# host, a hosted (Supabase) database, a server whose data directory is not the throwaway test cluster, or a database
# name that is not a test name (z..., lower case). Idempotent: loading twice leaves the same rows.
#   tests/fixtures/load_reference.sh <db>        (env ZPG_HOST, ZPG_PORT; defaults are the isolated server)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
DB="${1:-}"; [ -n "$DB" ] || { echo "usage: $0 <test database>" >&2; exit 2; }
. "$REPO/tests/lib/isolated_guard.sh"   # also clears PGHOST, PGHOSTADDR, PGSERVICE, ... so nothing can redirect psql
H=${ZPG_HOST:-/var/lib/postgresql/zella-sec}; P=${ZPG_PORT:-55433}
zella_require_isolated "$H" "$P" "$DB" || exit 1
PSQL=(psql -h "$H" -p "$P" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# since 21 Dec 2026 (sql/zella_cartesia_only_voices.sql, D-335) the platform's voices are Cartesia only, and this file still
# holds the November voice list: a copy with that rule keeps its own three voice settings (production's), refused otherwise
skip='^$'; [ "$("${PSQL[@]}" -c "select count(*) from pg_trigger where tgname = 'zella_voice_cartesia_only' and tgrelid = 'public.platform_settings'::regclass")" = 0 ] \
  || skip="^  \('voice_tts_(choices|provider|voice_id)', "
grep -vE "$skip" "$HERE/reference_config.sql" | "${PSQL[@]}" -f - > /dev/null || { echo "load_reference: loading failed" >&2; exit 1; }
# production since 15 Dec 2026 (sql/zella_industry_launch_gate.sql, BIZ-8): every industry is launched except the six
# regulated ones, by slug. New rows start as not launched, so a copy that has the gate gets production's states here
"${PSQL[@]}" -c "do \$\$ begin if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state')
  and exists (select 1 from pg_trigger where tgname = 'zella_business_industry_gate_trg') then
  update public.industries set regulated = slug in ('healthcare', 'dental', 'legal', 'financial-services', 'insurance', 'childcare'),
    launch_state = case when slug in ('healthcare', 'dental', 'legal', 'financial-services', 'insurance', 'childcare') then 'not_launched' else 'launched' end;
  end if; end \$\$" > /dev/null || { echo "load_reference: launch states failed" >&2; exit 1; }
"${PSQL[@]}" -c "select 'industries=' || (select count(*) from public.industries)
  || ' modules=' || (select count(*) from public.industry_modules)
  || ' platform_templates=' || (select count(*) from public.message_templates where business_id is null)
  || ' configurations=' || (select count(*) from public.industry_configurations)
  || ' automation_defaults=' || (select count(*) from public.industry_automation_defaults)
  || ' live_switches_on=' || (select count(*) from public.platform_settings where (key like '%\_live' or key = 'n8n_dispatch_enabled') and value <> 'false'::jsonb)"
