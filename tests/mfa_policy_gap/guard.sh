#!/usr/bin/env bash
# The guard for the two step sign in policy (audit Q1, 22 Dec 2026): checks the FINAL state, production's copy plus every
# pending file in deploy order, so a table made by any later file is seen. tests/mfa_policy_gap/run.sh checks only the
# state around its own file, which is how 31 tables went unnoticed. ISOLATED database only, never production.
#   tests/mfa_policy_gap/guard.sh             builds that state, checks it, drops it
#   tests/mfa_policy_gap/guard.sh --db <db>   checks an isolated database that is already built (changes nothing)
# Exits 1 and names each table when: signed in people or visitors can reach a table (any table or column grant) that has
# no zella_mfa_required policy of the exact known form, or that has row security off; or a table with any policy, or a
# server only table with row security, lacks it (a later grant would open it) and isn't in allow.txt with a reason. A monthly partition is covered by its parent's policy, as reads go
# through the parent, but only while the partition has no grant of its own.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
if [ "${1:-}" = --db ]; then
  DB=${2:?--db needs a database name}
  . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
else
  DB=zmfaguard_$$_$RANDOM; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmfaguard_tpl_$$_$RANDOM}
  . "$REPO/tests/lib/name_claim.sh"
  zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
  zclaim_build || { echo "FAIL guard: could not build $DB"; exit 1; }
fi
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -XqtA -v ON_ERROR_STOP=1 -d "$DB")
if [ "${1:-}" != --db ]; then
  order=$(cd "$REPO" && node scripts/deploy_order.mjs) || { echo "FAIL guard: could not read the deploy order"; exit 1; }
  for f in $(grep -v ' skip:' <<< "$order"); do
    out=$("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1) || { echo "FAIL guard: pending file $f does not apply: $(grep -m1 ERROR <<< "$out")"; exit 1; }
  done
fi
ALLOW=${ZMFA_ALLOW:-$HERE/allow.txt}   # another list only for this guard's own tests
allowed=$(grep -vE '^(#|$)' "$ALLOW"); [ -r "$ALLOW" ] || { echo "FAIL guard: no allow list at $ALLOW"; exit 1; }
badline=$(grep -vE '^$|^[a-z0-9_]+\|.{20,}$' <<< "$allowed" | head -1)
[ -z "$badline" ] || { echo "FAIL guard: allow list line without a table and a real reason: $badline"; exit 1; }
out=$("${P[@]}" -v allow="$(cut -d'|' -f1 <<< "$allowed" | paste -sd,)" 2>&1 <<'SQL'
with t as (
  select c.oid, c.relname, c.relrowsecurity rls, c.relispartition part,
         exists (select 1 from unnest(array['anon', 'authenticated']) r
                  where has_any_column_privilege(r, c.oid, 'select, insert, update, references') or has_table_privilege(r, c.oid, 'delete, truncate, trigger')) reach,
         exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname and p.policyname <> 'zella_mfa_required') ruled,
         c.relname = any (string_to_array(:'allow', ',')) excused,
         exists (select 1 from pg_policies p where p.schemaname = 'public' and p.policyname = 'zella_mfa_required'
                    and p.tablename = (select r.relname from pg_class r where r.oid = case when c.relispartition then pg_partition_root(c.oid) else c.oid end)
                    and p.permissive = 'RESTRICTIVE' and p.cmd = 'ALL' and p.roles = '{authenticated}'
                    and replace(p.qual, 'public.', '') in ('( SELECT zella_mfa_satisfied() AS zella_mfa_satisfied)', 'zella_mfa_satisfied()')
                    and p.with_check is not distinct from p.qual) covered
    from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p'))
select 'BAD ' || relname || ': ' || case
         when reach and not rls then 'signed in people or visitors can reach it and row security is off'
         when reach and part then 'a partition with a grant of its own, so its parent''s two step policy does not cover it'
         when reach then 'signed in people or visitors can reach it without the two step policy'
         when ruled then 'it has a policy, but not the two step one'
         else 'server only, no two step policy: a later grant would open it' end
  from t where (reach and (not rls or part or not covered)) or ((rls or ruled) and not covered and not excused) order by reach desc, relname;
-- a stale excuse is a finding too: the table is gone, or has the policy now
select 'BAD ' || a || ': on the allow list, but it is not a table without the policy; take it off' from unnest(string_to_array(:'allow', ',')) a
 where not exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relname = a and c.relkind in ('r', 'p'))
    or exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = a and p.policyname = 'zella_mfa_required');
select 'CHECKED ' || count(*) || ' tables, ' || count(*) filter (where relispartition) || ' of them partitions' from pg_class
 where relnamespace = 'public'::regnamespace and relkind in ('r', 'p') and relrowsecurity;
SQL
) || { echo "FAIL guard: $(grep -m1 ERROR <<< "$out")"; exit 1; }
# no count line, or a count of nothing, is no result (never a pass)
grep -qE '^CHECKED [1-9][0-9]* tables' <<< "$out" || { echo "FAIL guard: no result: $out"; exit 1; }
if grep -q '^BAD ' <<< "$out"; then sed -n 's/^BAD /FAIL guard: /p' <<< "$out"; echo "$(grep -c '^BAD ' <<< "$out") tables break the two step sign in rule"; exit 1; fi
ZCLAIM_STATUS=0
echo "PASS guard: every table with row security carries the two step sign in policy (${out#CHECKED }), and none that people can reach is without it"
