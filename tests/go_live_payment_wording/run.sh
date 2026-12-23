#!/usr/bin/env bash
# sql/zella_go_live_payment_wording.sql on an ISOLATED copy of production's database (tests/lib/build_live.sh). Never
# production. Before: the payment row says "First payment confirmed" with no payment. After: the three wordings, the
# not_needed flag only without a payment, the gate's answers unchanged for every row; apply twice, rollback twice
# (exactly the archived body), drift refused both ways.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zt_go_live_payment_$$
. "$REPO/tests/lib/own_state.sh" zella_go_live_payment_wording
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_go_live_payment_wording.sql"; RB="$REPO/sql/rollback/zella_go_live_payment_wording_rollback.sql"
fp() { q "select md5(pg_get_functiondef('public.zella_activation_checks(uuid)'::regprocedure))"; }
B1=$(q "insert into public.businesses (name, industry_id) select 'Pay One', id from public.industries limit 1 returning id" | head -1)
B2=$(q "insert into public.businesses (name, industry_id) select 'Pay Two', id from public.industries limit 1 returning id" | head -1)
row() { q "select c->>'label' || '|' || (c->>'ok') || '|' || coalesce(c->>'not_needed', '-') from jsonb_array_elements(public.zella_activation_checks('$1')->'checks') c where c->>'key' = 'payment'"; }
gate() { q "select string_agg(c->>'key' || '=' || (c->>'ok'), ',' order by c->>'key') from jsonb_array_elements(public.zella_activation_checks('$1')->'checks') c"; }

if ! zown_now; then
before_fp=$(fp); [ "$before_fp" = "04c12adfc77e83f79483eb4ceb038742" ] && ok "starts from production's version" || bad "start fp $before_fp"
[ "$(row "$B1")" = "First payment confirmed|true|-" ] && ok "before: payments off, nothing paid, yet the row says 'First payment confirmed' (the problem)" || bad "before: $(row "$B1")"
g_before=$(gate "$B1")

"${P[@]}" -f "$F" > /dev/null && ok "applies" || bad "apply"
[ "$(fp)" = "695095b914c7022f1ce4c965dccd4662" ] && ok "makes exactly the tested version" || bad "after fp $(fp)"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "695095b914c7022f1ce4c965dccd4662" ] && ok "applies again, unchanged" || bad "second apply"
fi
[ "$(row "$B1")" = "First payment: not needed until payments are live|true|true" ] && ok "payments off, nothing paid: 'not needed until payments are live', flagged not_needed" || bad "off: $(row "$B1")"
if ! zown_now; then
[ "$(gate "$B1")" = "$g_before" ] && ok "the gate's answers are unchanged for every check" || bad "gate changed: $(gate "$B1")"
fi

# payments on: a business that passed the step while payments were off, and one that paid
q "update public.platform_settings set value = 'true'::jsonb where key = 'payments_live'" > /dev/null
q "insert into public.owner_onboarding (business_id) values ('$B1') on conflict do nothing" > /dev/null
q "insert into public.owner_onboarding_steps (business_id, step, completed_at) values ('$B1', 'payment', now())" > /dev/null
[ "$(row "$B1")" = "First payment: step passed before payments were live|true|true" ] && ok "payments on, step passed while off: says so, never 'confirmed'" || bad "passed earlier: $(row "$B1")"
[ "$(row "$B2")" = "First payment confirmed|false|-" ] && ok "payments on, nothing paid: not done, no flag" || bad "on, unpaid: $(row "$B2")"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payments_live'" > /dev/null

if ! zown_now; then
# rollback
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$before_fp" ] && ok "rollback restores the exact original" || bad "rollback $(fp)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$before_fp" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "695095b914c7022f1ce4c965dccd4662" ] && ok "applies again after the rollback" || bad "re-apply"

# drift: another body is refused by both, and nothing changes
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_activation_checks(uuid)'::regprocedure), 'A test call passed', 'A test call passed!'); end \$\$" > /dev/null
d=$(fp)
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && [ "$(fp)" = "$d" ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fp)" = "$d" ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
fi
echo "$fails failed"; [ $fails -eq 0 ]
