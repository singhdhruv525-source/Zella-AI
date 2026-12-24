#!/usr/bin/env bash
# Two way AI texting under load (owner, 15 Dec 2026: customer replies must not wait behind bulk work): 50 businesses,
# each with 4 customers texting at the same moment (200 texts), on an ISOLATED copy of production (never production,
# QA-1). The AI is faked: the worker here claims and reports the way n8n/workflows/zella-ai-text-replies.json does, with
# a fixed reply, so the time measured is the database's own (queueing, deciding, claiming, the reply path). Nothing is
# sent: no provider is called. Prints the time to queue and the time to clear, and checks exactly one reply per text.
#   tests/ai_texting/load.sh            (BUSINESSES=50 TEXTS=4 by default)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_ai_texting_load}
NB=${BUSINESSES:-50}; NT=${TEXTS:-4}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || exit 1
# production now has the file (sql/MANIFEST), so nothing is applied: what production does today is measured
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
CV=$("${P[@]}" -c "select version from public.pricing_catalog_versions where is_current")
# fixtures (test rows only): the price list's ai_texting rows, one industry, NB Apex businesses with their own number,
# an approved registration, AI texting on, NT customers each; both switches on inside this throwaway copy only
"${P[@]}" -c "set session_replication_role = replica;
  insert into public.pricing_addons (catalog_version, addon_code, kind, name, sort_order, price_cents, currency, billing)
  values ('$CV', 'ai_texting', 'service', 'Two way AI texting', 999, 1900, 'USD', 'monthly') on conflict do nothing;
  insert into public.pricing_addon_plans (catalog_version, addon_code, plan_code, availability, price_cents, max_quantity)
  values ('$CV', 'ai_texting', 'plan_apex', 'included', null, null) on conflict do nothing" > /dev/null
"${P[@]}" -c "
  insert into public.industries (id, name, slug, is_active, regulated, launch_state) values ('c8000000-0000-0000-0000-000000000001', 'Load Salons', 'zt-load', true, false, 'launched');
  insert into public.businesses (id, name, timezone, industry_id, onboarding_status)
    select ('b8000000-0000-0000-0000-' || lpad(g::text, 12, '0'))::uuid, 'Load Test ' || g, 'America/New_York', 'c8000000-0000-0000-0000-000000000001', 'active' from generate_series(1, $NB) g;
  insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
    select id, 1, 'apex', 'monthly', 0, 0, 100000, 0, 1, 1, 1, '{en}', 'zt-load-' || id, 'h', '$CV' from public.businesses where name like 'Load Test %';
  insert into public.business_phone_numbers (business_id, e164, status)
    select id, '+1555' || lpad(row_number() over (order by id)::text, 7, '0'), 'active' from public.businesses where name like 'Load Test %';
  insert into public.texting_registrations (business_id, status, approved_at) select id, 'approved', now() from public.businesses where name like 'Load Test %';
  insert into public.business_ai_texting (business_id, enabled) select id, true from public.businesses where name like 'Load Test %';
  insert into public.customers (business_id, first_name, phone)
    select b.id, 'Load', '+1666' || lpad((row_number() over (order by b.id, c))::text, 7, '0') from public.businesses b, generate_series(1, $NT) c where b.name like 'Load Test %';
  update public.platform_settings set value = 'true' where key = 'ai_texting_live';
  insert into public.platform_settings (key, value) values ('sms_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null || { echo "FAIL fixtures"; exit 1; }
"${P[@]}" -c "create table zt_envelopes (item_id uuid primary key, env jsonb)" > /dev/null
ms() { date +%s%3N; }
t0=$(ms)
# every customer texts at the same moment (the inbound path, as the provider's webhook calls it); each text is unique
"${P[@]}" -c "select count(public.zella_handle_inbound_sms_keyword(c.business_id, c.phone, 'Can I come in on Tuesday? ref' || left(md5(c.id::text), 10))) from public.customers c join public.businesses b on b.id = c.business_id where b.name like 'Load Test %'" > /dev/null
t1=$(ms)
queued=$("${P[@]}" -c "select count(*) from public.ai_text_replies where status = 'pending'")
# the worker: claim up to 10, reply to each, until nothing is left (as the n8n worker; several runs at once in production)
rounds=0
while :; do
  # each reply names the business and the text the envelope handed over, so a mix up between businesses shows below;
  # the envelope is also kept to check it carries only its own business
  n=$("${P[@]}" -c "with c as (select public.zella_ai_text_claim(10) j), i as (select x from c, jsonb_array_elements(c.j -> 'items') x),
      k as (insert into zt_envelopes select (x ->> 'itemId')::uuid, x from i)
    select count(public.zella_ai_text_report((x ->> 'itemId')::uuid, (x ->> 'claimToken')::uuid,
      jsonb_build_object('kind', 'reply', 'text', 'Reply from ' || (x ->> 'businessName') || ' to: ' || (x ->> 'inboundText')))) from i")
  rounds=$((rounds + 1)); [ "$n" = 0 ] && break; [ $rounds -gt 1000 ] && { echo "FAIL the queue did not clear"; exit 1; }
done
t2=$(ms)
done_n=$("${P[@]}" -c "select count(*) from public.ai_text_replies where status = 'done'")
out=$("${P[@]}" -c "select count(*) from public.sms_messages where direction = 'outbound' and business_id in (select id from public.businesses where name like 'Load Test %')")
want=$((NB * NT)); fails=0
echo "texts: $want from $NB businesses; queued: $queued in $((t1 - t0)) ms; cleared in $((t2 - t1)) ms over $((rounds - 1)) claims of up to 10"
echo "per text: $(( (t2 - t1) / want )) ms to answer once the AI's own time is left out"
[ "$queued" = "$want" ] && echo "PASS every text was queued once" || { echo "FAIL queued $queued of $want"; fails=1; }
[ "$done_n" = "$want" ] && echo "PASS every text was answered" || { echo "FAIL answered $done_n of $want"; fails=1; }
[ "$out" = "$want" ] && echo "PASS exactly one reply per text" || { echo "FAIL $out replies for $want texts"; fails=1; }
# one business's data never reaches another (owner, 16 Dec 2026): every reply is in the same business as the text, goes
# to the number that texted, from that business's own number, and carries that business's name and that customer's text
wrong=$("${P[@]}" -c "select count(*) from public.ai_text_replies r
  join public.sms_messages i on i.id = r.inbound_sms_id
  join public.businesses b on b.id = r.business_id
  join public.conversation_messages cm on cm.conversation_id = r.conversation_id and cm.sender_type = 'ai'
  where r.business_id in (select id from public.businesses where name like 'Load Test %')
    and (i.business_id <> r.business_id or cm.business_id <> r.business_id
         or cm.content not like 'Reply from ' || b.name || ' to: ' || i.message_body || '%')")
[ "$wrong" = 0 ] && echo "PASS every AI message is in its own business's conversation, about its own customer's text" || { echo "FAIL $wrong AI messages crossed businesses or customers"; fails=1; }
crossed=$("${P[@]}" -c "select count(*) from public.sms_messages o
  where o.direction = 'outbound' and o.business_id in (select id from public.businesses where name like 'Load Test %')
    and not exists (select 1 from public.sms_messages i where i.direction = 'inbound' and i.business_id = o.business_id
                     and i.from_number = o.to_number and o.message_body like '%' || split_part(i.message_body, ' ', 7) || '%')")
[ "$crossed" = 0 ] && echo "PASS every reply goes to the number that texted that business, about that text" || { echo "FAIL $crossed replies went to the wrong customer or business"; fails=1; }
# the number a queued reply is sent from is picked when it is sent (zella_text_sender, by the message's own business)
fromok=$("${P[@]}" -c "select count(*) from public.sms_messages o where o.direction = 'outbound' and o.business_id in (select id from public.businesses where name like 'Load Test %')
    and coalesce(public.zella_text_sender(o.business_id) ->> 'from', '') not in (select e164 from public.business_phone_numbers p where p.business_id = o.business_id)")
[ "$fromok" = 0 ] && echo "PASS every reply is sent from its own business's number" || { echo "FAIL $fromok replies would be sent from another business's number"; fails=1; }
leak=$("${P[@]}" -c "select count(*) from zt_envelopes e join public.ai_text_replies r on r.id = e.item_id, public.businesses b
  where b.name like 'Load Test %' and b.id <> r.business_id
    and (e.env::text like '%' || b.id || '%' or e.env::text like '%\"' || b.name || '\"%'
         or e.env::text like '%' || (select p.e164 from public.business_phone_numbers p where p.business_id = b.id limit 1) || '%')")
[ "$leak" = 0 ] && echo "PASS no envelope carries another business's id, name or number" || { echo "FAIL $leak envelopes carry another business's facts"; fails=1; }
"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1
exit $fails
