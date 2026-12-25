-- Zella Voice: an erased person's own name used as a JSON key goes too (D-139 follow up 3, PRV-5; CodeAnt on #696). A key
-- with a space was removed already; a one word name was kept word for word in notification metadata, event payloads,
-- workflow steps, Meta payloads, usage problems and audit values. Any case, spacing, accents or a name inside a longer
-- key count; ordinary words and the product's own keys stay. When a name is also a word of the product's own table and
-- column names (Price), only that word in the product's own spelling (price, price_note) stays; "Price" goes.
-- Isolated test database only (QA-1); fake names; everything is rolled back.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid(); biz uuid; r record; ev uuid; nb uuid; ex uuid; au uuid; got text; want text; k text; c uuid; other uuid; j jsonb; nb_before jsonb;
begin
  set local session_replication_role = replica;
  insert into public.businesses (name, industry_id, is_active) select 'Name keys test', id, true from public.industries where launch_state = 'launched' order by slug limit 1 returning id into biz;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'names-' || owner_id || '@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active');
  insert into public.customers (business_id, first_name) values (biz, 'Neighbour') returning id into other;
  insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
    values (biz, 'form.submitted', 'website', 'names-other', jsonb_build_object('customer_id', other, 'Zelda', 'x')) returning id into nb;
  select to_jsonb(e) into nb_before from public.automation_events e where id = nb;
  for r in select * from (values
    -- first, last, company, the Meta name | keys that go | keys that stay
    ('Zelda', 'Price', 'Acmeworks LLC', 'Zee Bee',
     array['zelda', 'Zelda', 'ZELDA', 'zelda_notes', 'notesForZelda', 'zelda2', 'zelda-notes', 'zeldaprice', 'ZeldaPrice', 'zelda_price', 'price_zelda', 'PRICE_ZELDA', 'Price', 'PRICE', 'Price-Note',
           'acmeworks', 'Acmeworks', 'acmeworks_llc', 'AcmeWorksLLC', 'zeebee', 'zee_bee', 'zee', 'Zelda Price', 'zelda@example.com'],
     array['price', 'price_note', 'customer_id', 'status', 'first_name', 'zeldas', 'rezelda', 'llc', 'notes', 'nestedList', 'text']),
    ('José', 'Díaz-Luna', 'Casa', null,
     array['jose', 'José', 'JOSE', 'josé_x', 'diaz', 'Díaz', 'luna', 'diazluna', 'joseDiazLuna', 'DiazLunaJose', 'casa', 'CASA'],
     array['customer_id', 'status', 'joses', 'casas', 'casablanca', 'lunar', 'created_at']),
    ('Li', 'O''Brien', null, null, array['li', 'LI', 'li_note', 'obrien', 'OBrien', 'o_brien', 'li_obrien'], array['customer_id', 'line', 'list', 'link', 'brienne', 'o', 'limit']),
    ('Mary Ann', 'de la Cruz', null, null, array['mary', 'maryann', 'MaryAnn', 'cruz', 'delacruz', 'de_la_cruz', 'ann'], array['customer_id', 'de', 'la', 'annual', 'channel']),
    ('Message', null, null, null, array['Message', 'MESSAGE'], array['customer_id', 'message', 'message_id', 'messageSender', 'last_message']),
    ('', null, '247', null, array[]::text[], array['customer_id', 'status', 'x']),
    ('李雷', null, null, null, array['李雷'], array['customer_id', 'status'])) v(f, l, co, meta, goes, stays)
  loop
    insert into public.customers (business_id, first_name, last_name, company_name) values (biz, r.f, r.l, r.co) returning id into c;
    if r.meta is not null then insert into public.meta_contacts (business_id, channel, external_id, display_name, customer_id) values (biz, 'messenger', 'names-psid', r.meta, c); end if;
    select jsonb_object_agg(x, 'v') into j from unnest(r.goes || r.stays) x;
    j := j || jsonb_build_object('customer_id', c);
    insert into public.automation_events (business_id, event_type, source, idempotency_key, payload)
      values (biz, 'form.submitted', 'website', 'names-' || c, jsonb_build_object('customer_id', c, 'nested', jsonb_build_array(j))) returning id into ev;
    insert into public.workflow_executions (business_id, workflow_key, event_id, status, steps) values (biz, 'x', ev, 'succeeded', jsonb_build_array(j)) returning id into ex;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data) values (biz, owner_id, 'customer.updated', 'customer', c, j, j) returning id into au;
    set local session_replication_role = origin;
    perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    if public.zella_erase_customer(biz, c) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;
    set local session_replication_role = replica;
    for j in select e.payload #> '{nested,0}' from public.automation_events e where id = ev union all select steps -> 0 from public.workflow_executions where id = ex
             union all select old_data from public.audit_logs where id = au union all select new_data from public.audit_logs where id = au loop
      select string_agg(x, ', ') into got from unnest(r.goes) x where j ? x;
      if got is not null then raise exception 'TEST_FAIL: the name of "% %" is still a key: %', r.f, coalesce(r.l, ''), got; end if;
      select string_agg(x, ', ') into got from unnest(r.stays) x where not j ? x;
      if got is not null then raise exception 'TEST_FAIL: an ordinary key went with "% %": %', r.f, coalesce(r.l, ''), got; end if;
      if (select count(*) from jsonb_object_keys(j)) <> (select count(distinct x) from unnest(r.goes || r.stays || 'customer_id'::text) x) then raise exception 'TEST_FAIL: a key was lost: %', j; end if;
      if j ->> 'customer_id' is distinct from c::text then raise exception 'TEST_FAIL: the id went: %', j; end if;
    end loop;
  end loop;
  if (select to_jsonb(e) from public.automation_events e where id = nb) is distinct from nb_before then raise exception 'TEST_FAIL: another customer''s event changed'; end if;
end $$;
rollback;
