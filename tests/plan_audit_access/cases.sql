-- Run by tests/plan_audit_access/run.sh on an ISOLATED copy of production's database. Synthetic rows, rolled back.
-- The finding (CodeRabbit PR #211): billing.plan_saved audit rows hold the plan's prices and, on production, Zella
-- Voice's own cost estimate and margin warnings (old_data and new_data). The member read policy on audit_logs let every
-- active member of the business, staff and viewers included, read them straight from the table (TEN-9; costs are for
-- the two Zella Voice owners only, D-72). Owners read their plan through Billing, which is unchanged.
begin;
set local session_replication_role = replica;   -- fixtures only: skip triggers while inserting
insert into public.businesses (id, name) values
  ('a1000000-0000-4000-8000-000000000001', 'Audit A'), ('a1000000-0000-4000-8000-000000000002', 'Audit B');
insert into public.business_members (business_id, user_id, role, status) values
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000001', 'owner', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000002', 'admin', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000003', 'staff', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000004', 'viewer', 'active'),
  ('a1000000-0000-4000-8000-000000000002', 'a2000000-0000-4000-8000-000000000005', 'owner', 'active');
insert into public.audit_logs (business_id, action, entity_type, old_data, new_data) values
  ('a1000000-0000-4000-8000-000000000001', 'billing.plan_saved', 'business_plan',
   '{"minutes":500,"price_cents":4900,"estimate":{"margin_percent":12}}',
   '{"version":2,"values":{"price_cents":5900},"estimate":{"margin_percent":25},"acknowledged_warnings":[{"code":"loss","reason":"Test"}]}'),
  ('a1000000-0000-4000-8000-000000000001', 'automation.updated', 'automation', null, '{"enabled":true}'),
  ('a1000000-0000-4000-8000-000000000002', 'automation.updated', 'automation', null, '{"enabled":false}');
set local session_replication_role = origin;

create temp table seen (who text, plan_rows int, automation_rows int) on commit drop;
grant insert on seen to authenticated;
do $$
declare r record;
begin
  for r in select * from (values ('owner', 'a2000000-0000-4000-8000-000000000001'), ('admin', 'a2000000-0000-4000-8000-000000000002'),
                                 ('staff', 'a2000000-0000-4000-8000-000000000003'), ('viewer', 'a2000000-0000-4000-8000-000000000004'),
                                 ('other business owner', 'a2000000-0000-4000-8000-000000000005')) v(who, uid) loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', r.uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    execute 'set local role authenticated';
    insert into seen select r.who,
      (select count(*) from public.audit_logs where action = 'billing.plan_saved'),
      (select count(*) from public.audit_logs where entity_type = 'automation');
    execute 'reset role';
  end loop;
end $$;

do $$
declare s record;
begin
  for s in select * from seen loop
    assert s.plan_rows = 0, format('%s read %s plan save audit row(s) (prices and Zella Voice costs)', s.who, s.plan_rows);
    assert s.automation_rows = 1, format('%s sees %s automation history rows, expected their own business''s 1', s.who, s.automation_rows);
  end loop;
end $$;

-- server code (service role) and the audit trail keep the rows and their snapshots unchanged
set local role service_role;
do $$ begin
  assert (select count(*) from public.audit_logs where action = 'billing.plan_saved'
            and business_id = 'a1000000-0000-4000-8000-000000000001' and new_data ? 'estimate' and old_data ? 'estimate') = 1,
    'the service role lost the plan save row or its snapshots';
end $$;
reset role;
rollback;
