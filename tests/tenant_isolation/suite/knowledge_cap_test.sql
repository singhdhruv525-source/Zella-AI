-- applies: sql/zella_admin_plans_page.sql sql/zella_pricing_v11.sql sql/zella_knowledge_cap.sql
-- D-276 §5.6: the knowledge word cap is per business. B's words never count for A, A's members can't read B's usage
-- and B's members can't read A's; B being over its limit never stops A approving.
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 1, 'core', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'zti-kcap-' || b, 'h'
  from unnest(array['a', 'b', 'c']) b;
-- B is far over Core's 5,000 (published by the server key), A has a little
insert into public.knowledge_items (business_id, kind, title, answer, status)
select '7e000000-0000-4000-8000-00000000000b', 'faq', 'B item ' || n, btrim(repeat('w ', 1999)), 'ready' from generate_series(1, 4) n;
insert into public.knowledge_items (business_id, kind, title, answer, status) values
  ('7e000000-0000-4000-8000-00000000000a', 'faq', 'Parking', 'Free parking behind the building.', 'ready');
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a3');   -- A's manager
do $$ declare j jsonb; begin
  j := public.zella_knowledge_usage('7e000000-0000-4000-8000-00000000000a');
  assert (j ->> 'used')::int = 6 and (j ->> 'limit')::int = 5000, format('A counts only its own words: %s', j);
  insert into public.knowledge_items (business_id, kind, title, answer, status)
  values ('7e000000-0000-4000-8000-00000000000a', 'faq', 'Hours', btrim(repeat('w ', 1500)), 'processing');   -- B over: A still approves
  begin perform public.zella_knowledge_usage('7e000000-0000-4000-8000-00000000000b'); raise exception 'A read B''s usage';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
  -- A's manager can't put an approved answer into B's knowledge base, whatever the words
  begin
    insert into public.knowledge_items (business_id, kind, title, answer, status)
    values ('7e000000-0000-4000-8000-00000000000b', 'faq', 'Forged', 'x y', 'processing');
    raise exception 'A wrote into B''s knowledge';
  exception when insufficient_privilege then null; when others then if sqlerrm not like 'NOT_ALLOWED%' and sqlerrm not like '%row-level security%' then raise; end if; end;
end $$;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000b3');   -- B's manager
do $$ begin
  begin
    insert into public.knowledge_items (business_id, kind, title, answer, status)
    values ('7e000000-0000-4000-8000-00000000000b', 'faq', 'More', 'two words', 'processing');
    raise exception 'B approved over its limit';
  exception when others then if sqlerrm not like 'KNOWLEDGE_LIMIT%' then raise; end if; end;
  begin perform public.zella_knowledge_usage('7e000000-0000-4000-8000-00000000000a'); raise exception 'B read A''s usage';
  exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
end $$;
reset role;
do $$ begin
  assert public.zella_knowledge_words('7e000000-0000-4000-8000-00000000000a') = 1507, 'A: 6 + 1,501';
  assert public.zella_knowledge_words('7e000000-0000-4000-8000-00000000000c') = 0, 'C: nothing';
end $$;
select 'PASS D-276 knowledge cap: B''s words never count for A; B over its limit never blocks A; neither reads the other''s usage; A can''t write into B''s knowledge base';
