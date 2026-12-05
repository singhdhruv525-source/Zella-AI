-- applies: sql/zella_record_suggestion_tenant.sql
-- F-03 (Sev1): a booking's suggested record never names another business's record, and nobody can set it directly.
insert into public.crm_record_types (business_id, key, singular, plural, statuses, appointment_link)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'pets', 'Pet', 'Pets', '["active"]', true from unnest(array['a', 'b', 'c']) b;
insert into public.crm_records (id, business_id, type_key, title, status, customer_id) values
 ('7e000000-0000-4000-8000-0000000003ca', '7e000000-0000-4000-8000-00000000000a', 'pets', 'Pet of A', 'active', '7e000000-0000-4000-8000-0000000000ca'),
 ('7e000000-0000-4000-8000-0000000003cb', '7e000000-0000-4000-8000-00000000000b', 'pets', 'PRIVATE PET OF B', 'active', null),
 ('7e000000-0000-4000-8000-0000000003cc', '7e000000-0000-4000-8000-00000000000c', 'pets', 'Pet of C', 'active', '7e000000-0000-4000-8000-0000000000cc');
-- new bookings get their own business's suggestion
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time)
select ('7e000000-0000-4000-8000-0000000002d' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, ('7e000000-0000-4000-8000-0000000000c' || b)::uuid,
       'Grooming ' || b, now() + interval '3 days', now() + interval '3 days 1 hour' from unnest(array['a', 'c']) b;
set local role authenticated;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a3');   -- A's manager
do $$ declare j jsonb; begin
  update public.appointments set record_suggested_id = '7e000000-0000-4000-8000-0000000003cb' where id = '7e000000-0000-4000-8000-0000000002da';
  j := public.zella_appointments_needing_record('7e000000-0000-4000-8000-00000000000a', 7);
  assert (select record_suggested_id from public.appointments where id = '7e000000-0000-4000-8000-0000000002da')
         is distinct from '7e000000-0000-4000-8000-0000000003cb', 'A''s booking must never keep B''s record as its suggestion';
  assert j::text not like '%PRIVATE PET OF B%' and j::text not like '%7e000000-0000-4000-8000-0000000003cb%',
         'A''s manager must not read B''s record, its title or its ID, through the suggestion';
  assert j::text like '%Pet of A%', 'A still sees its own suggestion';
end $$;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000c3');   -- C's manager, working at the same time
do $$ declare j jsonb; begin
  j := public.zella_appointments_needing_record('7e000000-0000-4000-8000-00000000000c', 7);
  assert j::text like '%Pet of C%' and j::text not like '%Pet of A%' and j::text not like '%PRIVATE PET OF B%', 'C sees only its own';
  begin perform public.zella_appointments_needing_record('7e000000-0000-4000-8000-00000000000a', 7); raise exception 'C read A''s list';
  exception when others then if sqlerrm not like '%NOT_ALLOWED%' then raise; end if; end;
end $$;
reset role;
select 'PASS F-03 record suggestion: A cannot point at or read B''s record; A and C keep their own suggestions; C cannot read A''s list';
