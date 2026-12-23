#!/usr/bin/env bash
# Zella Voice: a Meta reply a worker claimed before the customer's erasure is never sent after it (D-139, D-232, PRV-5).
# Usage: meta_race.sh <db>, on a database already built with sql/zella_erase_customer_everything.sql applied (isolated
# test server only, QA-1; called by run.sh after its guard). Fake values only (SEC-4); nothing is sent anywhere (NN-3):
# the "worker" here is two database calls, the ones the Meta Sender workflow makes around its send.
# A reply to the customer is claimed (zella_meta_claim_outbox: status 'sending'; the worker now holds the recipient and
# the text). Session B, the owner, erases the customer and keeps its transaction open. Session W then makes the call the
# workflow makes before it sends (its "Get token" step, read from n8n/workflows/zella-meta-sender.json). B commits once
# W is seen waiting on a lock in pg_locks (the activity snapshot cleared before every look), or once W has finished
# (with no fence W never waits, which is the bug this test catches; the test also requires that W was seen waiting).
# W must get no token, so nothing is sent, and the
# worker's report (zella_meta_record_send, as the workflow sends it with no token: retry) must leave the reply cancelled,
# never queued again. Prints "META_RACE_OK" or "META_RACE_FAIL <why>". Run-unique application names; 10 second limits.
set -uo pipefail
DB=$1
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
BAPP="zr_meta_race_b_$$_$RANDOM"; WAPP="zr_meta_race_w_$$_$RANDOM"
BLOG=$(mktemp); WLOG=$(mktemp); trap 'rm -f "$BLOG" "$WLOG"' EXIT
# the RPC the workflow's "Get token" step calls (the generated workflow file, as it ships)
RPC=$(node -e '
  const w = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
  const n = w.nodes.find((x) => x.name === "Get token");
  const m = n && /\/rpc\/([a-z_]+)$/.exec(n.parameters.url || "");
  console.log(m ? m[1] : "");' "$REPO/n8n/workflows/zella-meta-sender.json")
case "$RPC" in
  zella_meta_token) WSQL() { echo "select public.zella_meta_token('$page') is not null"; } ;;            # by page: knows no row
  zella_meta_send_token) WSQL() { echo "select public.zella_meta_send_token('$oid') is not null"; } ;;   # by the claimed row
  *) echo "META_RACE_FAIL the workflow's Get token step calls '$RPC'"; exit 1 ;;
esac
page="9$(printf '%09d' $((RANDOM * 32768 + RANDOM)))"
ids=$("${P[@]}" <<SQL
with i as (select id from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1),
     b as (insert into public.businesses (name, industry_id, is_active) select 'Meta race test', id, true from i returning id),
     u as (insert into auth.users (id, email, email_confirmed_at) values (gen_random_uuid(), 'meta-race-' || gen_random_uuid() || '@example.com', now()) returning id),
     m as (insert into public.business_members (business_id, user_id, role, status) select b.id, u.id, 'owner', 'active' from b, u returning business_id),
     c as (insert into public.customers (business_id, first_name, phone) select id, 'METASECRET', '+15555550160' from b returning id, business_id),
     v as (insert into public.conversations (business_id, customer_id, channel, last_inbound_at) select business_id, id, 'messenger', now() from c returning id, business_id),
     k as (insert into public.meta_connections (business_id, page_id, page_name, status, token_secret) select business_id, '$page', 'Race page', 'connected', 'zr_meta_race_$page' from v returning business_id),
     o as (insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, conversation_id)
           select v.business_id, '$page', 'messenger', 'message', 'METASECRET-psid', 'METASECRET reply text', v.id from v, k returning id)
select c.business_id || ' ' || c.id || ' ' || u.id || ' ' || o.id from c, u, m, o;
SQL
)
read -r biz cust owner oid <<< "$ids"
[ -n "${oid:-}" ] || { echo "META_RACE_FAIL setup"; exit 1; }
"${P[@]}" -c "select vault.create_secret('fake-meta-page-token-for-tests-only', 'zr_meta_race_$page', 'meta race test')" > /dev/null || { echo "META_RACE_FAIL secret"; exit 1; }
# the worker claims the reply: it now holds the recipient and the text
claimed=$("${P[@]}" -c "select count(*) from jsonb_array_elements(public.zella_meta_claim_outbox(25)) x where x ->> 'id' = '$oid' and x ->> 'text' like 'METASECRET%'")
[ "$claimed" = 1 ] && [ "$("${P[@]}" -c "select status from public.meta_outbox where id = '$oid'")" = sending ] || { echo "META_RACE_FAIL the reply was not claimed ($claimed)"; exit 1; }
# B: the owner erases the customer, then keeps the transaction open until W waits on a lock or W has finished
( PGAPPNAME=$BAPP "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub', '$owner', 'role', 'authenticated', 'aal', 'aal1')::text, true)" \
    -c "set local role authenticated" -c "select public.zella_erase_customer('$biz', '$cust')" -c "reset role" \
    -c "do \$\$ declare n integer := 0; begin
          loop
            perform pg_stat_clear_snapshot();
            if exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                        where a.datname = current_database() and a.application_name = '$WAPP' and not l.granted) then
              raise notice 'WORKER_WAITED'; exit;
            end if;
            exit when exists (select 1 from pg_stat_activity a where a.datname = current_database() and a.application_name = '${WAPP}_done');
            n := n + 1; if n > 200 then raise exception 'META_RACE_TIMEOUT: the worker neither waited nor finished'; end if;
            perform pg_sleep(0.05); end loop; end \$\$" -c "commit" > "$BLOG" 2>&1; echo "b $?" >> "$BLOG" ) &
bpid=$!
# W starts only once B holds its erasure open (B is in its loop)
n=0; until [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$BAPP' and wait_event = 'PgSleep'")" = 1 ]; do
  n=$((n + 1)); [ $n -gt 200 ] && { wait "$bpid"; echo "META_RACE_FAIL the erasure never held: $(cat "$BLOG")"; exit 1; }
  kill -0 "$bpid" 2> /dev/null || { wait "$bpid"; echo "META_RACE_FAIL the erasure ended early: $(cat "$BLOG")"; exit 1; }
  "${P[@]}" -c "select pg_sleep(0.05)" > /dev/null; done
# W: the workflow's call before it sends; then it tells B it has finished (a session under the "done" name)
got=$(PGAPPNAME=$WAPP "${P[@]}" -c "$(WSQL)" 2> "$WLOG") || got="error: $(cat "$WLOG")"
PGAPPNAME=${WAPP}_done "${P[@]}" -c "select pg_sleep(1)" > /dev/null &
wait "$bpid"
grep -qx 'b 0' "$BLOG" || { echo "META_RACE_FAIL the erasure: $(cat "$BLOG")"; exit 1; }
# the worker reports as the workflow does: with a token it would have sent; without one, no_token, retry
if [ "$got" = t ]; then "${P[@]}" -c "select public.zella_meta_record_send('$oid', true, 'mid.race')" > /dev/null
else "${P[@]}" -c "select public.zella_meta_record_send('$oid', false, null, 'no_token_reconnect_needed', false, true)" > /dev/null; fi
row=$("${P[@]}" -c "select status || ' | ' || coalesce(last_error, '') || ' | ' || recipient || ' | ' || text_body from public.meta_outbox where id = '$oid'")
wait
if [ "$got" != f ]; then echo "META_RACE_FAIL the worker got a token for the erased customer's reply ($RPC: $got); row: $row"
elif [[ "$row" != "cancelled | erased | [removed] | [removed]" ]]; then echo "META_RACE_FAIL row after the worker's report: $row"
elif ! grep -q WORKER_WAITED "$BLOG"; then echo "META_RACE_FAIL the worker's call never waited for the open erasure (it was not synchronized on the locks)"
else echo META_RACE_OK; fi
