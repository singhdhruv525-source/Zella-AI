#!/usr/bin/env bash
# sql/zella_legal_hold_deletions.sql on an isolated copy of production's schema: the test fails without the file and
# passes with it (applied twice); the rollback refuses while a deletion is cancelled, then (twice) restores everything
# exactly; the file applies again. Never production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_legal_hold_del_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_legal_hold_deletions.sql"; RB="$REPO/sql/rollback/zella_legal_hold_deletions_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
# a business already on hold when the file is applied (review on #232): its queued and failed deletions are cancelled by
# the file itself, and a deletion the old worker had claimed counts as possibly sent (the old worker sent right away)
H=f1000000-0000-0000-0000-000000000001; HB=f2000000-0000-0000-0000-00000000000a; OB=f2000000-0000-0000-0000-00000000000b
HO=f1000000-0000-0000-0000-000000000002; RLB=f2000000-0000-0000-0000-00000000000c
"${P[@]}" > /dev/null <<SQL
insert into auth.users (id, email, invited_at) values ('$H', 'pre-sec@example.com', now());
insert into auth.users (id, email, invited_at) values ('$HO', 'pre-owner@example.com', now());
insert into public.platform_admins (user_id, role) values ('$H', 'security_admin'), ('$HO', 'zella_owner');
insert into public.platform_role_permissions (role, permission) values ('security_admin', 'security.manage') on conflict do nothing;
insert into public.businesses (id, name) values ('$HB', 'On hold before'), ('$OB', 'No hold before'), ('$RLB', 'Released while the file applies');
select public.zella_legal_hold_place('$H', '$HB', 'Counsel asked before the file');
select public.zella_legal_hold_place('$H', '$RLB', 'Counsel asked before the file');
insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason, status, attempts) values
  ('vapi', 'call', 'zp-q', '$HB', 'retention', 'queued', 0), ('vapi', 'call', 'zp-f', '$HB', 'retention', 'failed', 2),
  ('vapi', 'call', 'zp-s', '$HB', 'retention', 'sending', 1), ('vapi', 'call', 'zp-o', '$OB', 'retention', 'queued', 0),
  ('vapi', 'call', 'zp-r', '$RLB', 'retention', 'queued', 0);
SQL
# read committed only: at repeatable read the file refuses and changes nothing
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$F"; } | "${P[@]}" -f - 2>&1) && { echo "FAIL the file ran at repeatable read"; exit 1; }
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL isolation: $out"; exit 1; }
echo "PASS the file refuses at any isolation but read committed (ISOLATION_REQUIRED)"
before=$(fp)
# a release of RB in progress while the file applies (review on #232): the file waits for it (it locks legal_holds before
# it reconciles), so RB's deletion, released, stays queued; never cancelled under a hold that no longer exists
RH=$("${P[@]}" -c "select id from public.legal_holds where business_id = '$RLB'")
{ printf "begin;\nselect public.zella_legal_hold_release('$HO', '$RH', 'Counsel released it');\nselect pg_sleep(2);\ncommit;\n" | "${P[@]}" > /dev/null 2>&1; } & RPID=$!
sleep 0.6
"${P[@]}" -f "$F"; wait $RPID
"${P[@]}" -f "$F"
r=$("${P[@]}" -c "select string_agg(external_id || '=' || status || '/' || (dispatched_at is not null), ',' order by external_id) from public.provider_deletions where external_id like 'zp-%'")
[ "$r" = "zp-f=cancelled/false,zp-o=queued/false,zp-q=cancelled/false,zp-r=queued/false,zp-s=sending/true" ] || { echo "FAIL a hold placed before the file: $r"; exit 1; }
echo "PASS a hold placed before the file: its queued and failed deletions are cancelled on apply, a claimed one counts as may have been sent, other businesses untouched"
echo "PASS a release in progress while the file applies: the file waits for it, and the released business's deletion stays queued"
"${P[@]}" -f "$HERE/test.sql"
bash "$HERE/race.sh" "$DB" || exit 1
# a cancelled deletion blocks the rollback, and nothing changes
"${P[@]}" -c "insert into public.provider_deletions (provider, object_kind, external_id, reason, status) values ('vapi', 'call', 'zt-kept', 'retention', 'cancelled')"
applied=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran with a cancelled deletion"; exit 1; }
[[ "$out" == *ROLLBACK_BLOCKED* ]] && [ "$(fp)" = "$applied" ] || { echo "FAIL rollback guard: $out"; exit 1; }
echo "PASS the rollback refuses while a deletion is cancelled, changing nothing"
"${P[@]}" -c "delete from public.provider_deletions where external_id = 'zt-kept' or external_id like 'zp-%' or external_id like 'zr-%'"
# the rollback checks the trigger and the status check themselves, not only the functions (review on #232)
"${P[@]}" -c "drop trigger zella_provider_deletion_hold on public.provider_deletions;
  create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row when (new.business_id is not null) execute function public.zella_provider_deletion_hold_trg()"
changed=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran over a changed trigger"; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$changed" ] || { echo "FAIL trigger drift: $out"; exit 1; }
"${P[@]}" -c "drop trigger zella_provider_deletion_hold on public.provider_deletions;
  create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row execute function public.zella_provider_deletion_hold_trg()"
echo "PASS the rollback refuses a changed trigger (ROLLBACK_DRIFT), changing nothing"
"${P[@]}" -c "alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
  check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled', 'paused']))"
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran over a changed status check"; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] && "${P[@]}" -c "select pg_get_constraintdef(oid) from pg_constraint where conname = 'provider_deletions_status_check'" | grep -q paused \
  || { echo "FAIL status check drift: $out"; exit 1; }
"${P[@]}" -c "alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
  check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled']))"
echo "PASS the rollback refuses a changed status check (ROLLBACK_DRIFT), changing nothing"
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$RB"; } | "${P[@]}" -f - 2>&1) && { echo "FAIL the rollback ran at repeatable read"; exit 1; }
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL rollback isolation: $out"; exit 1; }
echo "PASS the rollback refuses at any isolation but read committed (ISOLATION_REQUIRED)"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] && [ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_legal_hold_deletions'")" = 0 ] \
  || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# a changed function stops the file, and nothing changes
"${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef('public.zella_provider_deletion_dispatch(uuid)'::regprocedure), 'begin', 'begin perform 1;'); end \$\$"
drifted=$(fp)
out=$("${P[@]}" -f "$F" 2>&1) && { echo "FAIL the file ran over a changed dispatch function"; exit 1; }
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drifted" ] || { echo "FAIL forward drift: $out"; exit 1; }
echo "PASS a changed function stops the file (VERSION_MISMATCH), changing nothing"
