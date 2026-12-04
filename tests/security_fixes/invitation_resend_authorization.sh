#!/usr/bin/env bash
# Test the resend policy and exact rollback on an isolated copy of each supported schema version (never production):
# the cases fail without the file; the file applies twice; the rollback (twice, through sql/rollback/run.sh) restores the
# function and its grants exactly; the file and the rollback refuse a drifted function.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zpr_invitation_resend_$$   # one database per run, dropped at the end, so overlapping runs never share one
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
bash "$REPO/tests/lib/build_live.sh" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
apply() { "${P[@]}" -f "$REPO/sql/$1.sql"; }
rollback() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_invitation_resend_authorization_rollback.sql" \
  -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
state() {
  "${P[@]}" -c "select pg_get_functiondef(oid), proacl, proowner from pg_proc
                where oid = 'public.zella_resend_invitation(uuid)'::regprocedure"
}
FN="'public.zella_resend_invitation(uuid)'::regprocedure"
# drift: someone changed the function's body since (one extra statement); restore: put the saved definition back
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($FN), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
pg_def() { "${P[@]}" -c "select pg_get_functiondef($FN)"; }
restore() { printf '%s;\n' "$1" | "${P[@]}" -f - > /dev/null; }

cases() {
  "${P[@]}" <<'SQL'
begin;
-- The schema-only fixture has no plan data. Keep the real role checks and rate limit functions.
create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add integer default 1)
returns boolean language sql as $$ select true $$;

do $$
declare
  biz uuid;
  own uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  recipient uuid := gen_random_uuid();
  stf uuid := gen_random_uuid();
  other_owner uuid := gen_random_uuid();
  other_biz uuid;
  test record;
  invite_before public.business_invitations;
  invite_after public.business_invitations;
  outcome text;
begin
  insert into public.businesses (name) values ('Resend test') returning id into biz;
  insert into auth.users (id, email) values
    (own, 'owner@resend.test'), (adm, 'admin@resend.test'), (recipient, 'recipient@resend.test');
  insert into auth.users (id, email) values (stf, 'staff@example.com'), (other_owner, 'other-owner@example.com');
  insert into public.businesses (name) values ('Other resend test') returning id into other_biz;
  insert into public.business_members (business_id, user_id, role, status)
    values (biz, own, 'owner', 'active'), (biz, adm, 'admin', 'active'), (biz, stf, 'staff', 'active'),
           (other_biz, other_owner, 'owner', 'active');

  for test in select * from (values
    (adm, 'admin', 'ONLY_OWNER_CAN_INVITE_ADMIN'),
    (adm, 'owner', 'NOT_ALLOWED'),
    (own, 'owner', 'NOT_ALLOWED'),
    (own, 'admin', 'renewed'),
    (adm, 'staff', 'renewed'),
    (stf, 'staff', 'NOT_ALLOWED'),          -- wrong role
    (other_owner, 'staff', 'NOT_ALLOWED'),  -- another business's owner (TEN-7)
    (other_owner, 'admin', 'NOT_ALLOWED')
  ) as t(actor, invited_role, expected) loop
    insert into public.business_invitations
      (business_id, email, owner_name, invited_by, auth_user_id, role, status, invited_at, expires_at)
    values (biz, 'recipient@resend.test', 'Recipient', own, recipient, test.invited_role, 'expired',
            now() - interval '15 days', now() - interval '1 day') returning * into invite_before;

    perform set_config('request.jwt.claims',
      jsonb_build_object('sub', test.actor, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    set local role authenticated;
    begin
      perform public.zella_resend_invitation(invite_before.id);
      outcome := 'renewed';
    exception when raise_exception then
      outcome := sqlerrm;
    end;
    reset role;

    assert outcome = test.expected, format('renewing %s: expected %s; got %s', test.invited_role, test.expected, outcome);
    select * into strict invite_after from public.business_invitations where id = invite_before.id;
    if outcome = 'renewed' then
      assert invite_after.status = 'pending' and invite_after.expires_at = now() + interval '14 days'
         and invite_after.role = invite_before.role and invite_after.auth_user_id = invite_before.auth_user_id,
         'authorized renewal must preserve role and recipient binding';
    else
      assert invite_after is not distinct from invite_before, 'denied renewal changed the invitation';
    end if;
    delete from public.business_invitations where id = invite_before.id;
  end loop;
end $$;
rollback;
SQL
}

check() {
  local before after def out
  before=$(state)
  if cases > /dev/null 2>&1; then echo "FAIL the cases passed without the migration"; exit 1; fi
  def=$(pg_def); drift
  if out=$(apply zella_invitation_resend_authorization 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]]
  restore "$def"; [[ "$(state)" == "$before" ]]
  apply zella_invitation_resend_authorization
  after=$(state)
  apply zella_invitation_resend_authorization
  [[ "$(state)" == "$after" ]]
  cases
  def=$(pg_def); drift
  if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]]
  restore "$def"; [[ "$(state)" == "$after" ]]
  rollback
  rollback
  [[ "$(state)" == "$before" ]]
  echo "PASS resend permissions (fail without the file), idempotence, exact rollback and drift refused on $1"
}

check "production's schema"
# Match the date cosmetics test suite's pending prerequisites.
for migration in zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window zella_business_clock zella_ai_dates zella_date_cosmetics; do
  apply "$migration"
done
check "the date cosmetics version"
