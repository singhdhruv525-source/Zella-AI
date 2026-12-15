-- Synthetic rows (committed) so the copy is real: the Batch 3 fixture's businesses, rows from last year to now.
\set ON_ERROR_STOP on
\ir ../batch3/fixture.sql
insert into public.automations (id, business_id, name, trigger_type) values
  ('b3000000-0000-0000-0000-0000000a0101', 'b3000000-0000-0000-0000-0000000000a1', 'Seed automation', 'manual');
insert into public.audit_logs (business_id, user_id, action, entity_type, created_at)
select case when i % 2 = 0 then 'b3000000-0000-0000-0000-0000000000a1'::uuid else 'b3000000-0000-0000-0000-0000000000b1'::uuid end,
       null, 'seed.action', 'seed', now() - make_interval(days => i * 7) from generate_series(1, 60) i;
insert into public.notifications (business_id, user_id, type, title, created_at, is_read)
select 'b3000000-0000-0000-0000-0000000000a1', 'b3000000-0000-0000-0000-00000000000a', 'seed', 'Seed ' || i, now() - make_interval(days => i * 11), i % 3 = 0 from generate_series(1, 30) i;
insert into public.automation_runs (automation_id, business_id, status, created_at)
select 'b3000000-0000-0000-0000-0000000a0101', 'b3000000-0000-0000-0000-0000000000a1', 'completed', now() - make_interval(days => i * 13) from generate_series(1, 20) i;
