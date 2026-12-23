# Sourced by tests/admin_staff_invite/run.sh and tests/admin_staff_invite_manage/run.sh (needs P, q, ok, bad, RACE).
# The failed payment stop can begin through the subscription as well as through its switch (CodeAnt on #705): a
# payment provider's update to past_due that commits between an admin invitation path's last payment stop read and its
# commit must not let it save, count or reopen anything. Each path holds the business row, then the subscription row
# shared, taken without ever blocking on it (so it can't close a cycle with the daily zella_apply_payment_policy, which
# holds the subscription and then waits for the business, nor with the cancellation jobs, which hold the business and
# then update the subscription); a subscription held too long refuses PAYMENT_STOP_UNKNOWN, nothing changed.
# sub_races <business> <label> <call, eval'd, its answer goes to RACE> <a command whose output must not change>
sub_races() {
  local biz=$1 what=$2 call=$3 same=$4 prior before out holder
  prior=$(q "select status from public.subscriptions where business_id = '$biz'")
  q "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" > /dev/null
  out=$(mktemp)
  reset_sub() { q "do \$\$ begin if exists (select 1 from public.subscriptions where business_id = '$biz') then update public.subscriptions set status = 'active' where business_id = '$biz';
      else insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$biz', 'active', now() - interval '1 day', now() + interval '29 days'); end if; end \$\$" > /dev/null; }
  # 1 and 2 change only the subscription row: its own triggers are off in the holder (they write alert rows that hold
  # the business row too, which would hide a missing subscription lock behind the business row's)
  # 1. a provider update to past_due, committed while the call waits a moment for the subscription: the call sees it
  reset_sub; before=$(eval "$same")
  "${P[@]}" -c "begin" -c "set local session_replication_role = replica" -c "update public.subscriptions set status = 'past_due' where business_id = '$biz'" -c "select pg_sleep(0.4)" -c "commit" > "$out" 2>&1 &
  holder=$!; sleep 0.2; RACE=$(eval "$call"); wait "$holder"
  [ "$RACE/$(eval "$same")" = "PAUSED_FOR_PAYMENT/$before" ] && ok "$what: a subscription turned past_due meanwhile is waited for and honored, nothing changed" || bad "$what sub race short: $RACE / $(eval "$same") (was $before)"
  # 2. the subscription held longer than the call waits: refused, nothing changed (fails closed)
  reset_sub; before=$(eval "$same")
  "${P[@]}" -c "begin" -c "set local session_replication_role = replica" -c "update public.subscriptions set status = 'past_due' where business_id = '$biz'" -c "select pg_sleep(4)" -c "commit" > "$out" 2>&1 &
  holder=$!; sleep 0.2
  # meanwhile the receptionist writes a call for the business (its foreign key waits for the business row this call
  # holds): the call path is held up for the short wait only, never seconds (REL-1, SCL-4)
  local res; res=$(mktemp); ( eval "$call" > "$res" ) & local caller=$!; sleep 0.1
  local t0 t1; t0=$(date +%s%N)
  "${P[@]}" -c "begin" -c "insert into public.calls (business_id, direction) values ('$biz', 'inbound')" -c "rollback" > /dev/null 2>&1
  t1=$(date +%s%N); wait "$caller"; RACE=$(cat "$res"); rm -f "$res"; wait "$holder"
  [ "$RACE/$(eval "$same")" = "PAYMENT_STOP_UNKNOWN/$before" ] && ok "$what: a subscription held too long refuses, nothing changed" || bad "$what sub race long: $RACE / $(eval "$same") (was $before)"
  [ $(( (t1 - t0) / 1000000 )) -lt 900 ] && ok "$what: a call written for the business meanwhile waits under a second" || bad "$what voice path waited $(( (t1 - t0) / 1000000 )) ms"
  # 3. the daily payment policy's order (the subscription, then the business): no deadlock, the job finishes
  reset_sub; before=$(eval "$same")
  "${P[@]}" -c "begin" -c "select 1 from public.subscriptions where business_id = '$biz' for update" -c "select pg_sleep(1.2)" \
    -c "select 1 from public.businesses where id = '$biz' for update" -c "commit" > "$out" 2>&1 &
  holder=$!; sleep 0.3; RACE=$(eval "$call"); wait "$holder"; local rc=$?
  [ "$rc/$RACE/$(eval "$same")" = "0/PAYMENT_STOP_UNKNOWN/$before" ] && ! grep -q deadlock "$out" \
    && ok "$what: against the payment policy job's lock order, no deadlock; the job finishes and nothing changed here" || bad "$what policy order: rc $rc $RACE / $(eval "$same") $(grep -m1 ERROR "$out")"
  # 4. the cancellation jobs' order (the business, then the subscription): no deadlock, the cancellation is honored
  reset_sub; before=$(eval "$same")
  "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$biz' for update" -c "select pg_sleep(1.2)" \
    -c "update public.subscriptions set status = 'cancelled' where business_id = '$biz'" -c "update public.businesses set cancelled_at = now() where id = '$biz'" -c "commit" > "$out" 2>&1 &
  holder=$!; sleep 0.3; RACE=$(eval "$call"); wait "$holder"; rc=$?
  [ "$rc/$RACE/$(eval "$same")" = "0/BUSINESS_CLOSED/$before" ] && ! grep -q deadlock "$out" \
    && ok "$what: against the cancellation job's lock order, no deadlock; the cancellation is honored, nothing changed" || bad "$what cancel order: rc $rc $RACE / $(eval "$same") $(grep -m1 ERROR "$out")"
  q "update public.businesses set cancelled_at = null where id = '$biz'" > /dev/null
  q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null
  if [ -z "$prior" ]; then q "delete from public.subscriptions where business_id = '$biz'" > /dev/null
  else q "update public.subscriptions set status = '$prior' where business_id = '$biz'" > /dev/null; fi
  rm -f "$out"
}
