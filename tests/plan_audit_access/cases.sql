-- Run by tests/plan_audit_access/run.sh on an ISOLATED copy of production's database. Synthetic rows, rolled back.
-- The finding (CodeRabbit PR #211): billing.plan_saved audit rows hold the plan's prices and, on production, Zella
-- Voice's own cost estimate and margin warnings (old_data and new_data). The member read policy on audit_logs let every
-- active member of the business, staff and viewers included, read them straight from the table (TEN-9; costs are for
-- the two Zella Voice owners only, D-72). Owners read their plan through Billing, which is unchanged.
-- Owner decision (4 Dec 2026, TEN-9): every other billing.* row (refunds, disputes, plan changes) is hidden from staff
-- and viewers; the business's owners, admins and managers still read them. Plan save rows stay hidden from every
-- member, since they hold Zella Voice's costs (D-72).
begin;
set local session_replication_role = replica;   -- fixtures only: skip triggers while inserting
insert into public.businesses (id, name) values
  ('a1000000-0000-4000-8000-000000000001', 'Audit A'), ('a1000000-0000-4000-8000-000000000002', 'Audit B');
insert into public.business_members (business_id, user_id, role, status) values
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000001', 'owner', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000002', 'admin', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000003', 'staff', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000004', 'viewer', 'active'),
  ('a1000000-0000-4000-8000-000000000001', 'a2000000-0000-4000-8000-000000000006', 'manager', 'active'),
  ('a1000000-0000-4000-8000-000000000002', 'a2000000-0000-4000-8000-000000000005', 'owner', 'active');
insert into public.audit_logs (business_id, action, entity_type, old_data, new_data) values
  ('a1000000-0000-4000-8000-000000000001', 'billing.plan_saved', 'business_plan',
   '{"minutes":500,"price_cents":4900,"estimate":{"margin_percent":12}}',
   '{"version":2,"values":{"price_cents":5900},"estimate":{"margin_percent":25},"acknowledged_warnings":[{"code":"loss","reason":"Test"}]}'),
  ('a1000000-0000-4000-8000-000000000001', 'automation.updated', 'automation', null, '{"enabled":true}'),
  ('a1000000-0000-4000-8000-000000000002', 'automation.updated', 'automation', null, '{"enabled":false}'),
  ('a1000000-0000-4000-8000-000000000001', 'billing.refund_requested', 'billing_refund', null, '{"amount_cents":2500}'),
  ('a1000000-0000-4000-8000-000000000001', 'billing.dispute_opened', 'billing_dispute', null, '{"amount_cents":9900}'),
  ('a1000000-0000-4000-8000-000000000002', 'billing.refund_requested', 'billing_refund', null, '{"amount_cents":100}');
insert into public.customers (id, business_id, first_name) values ('a3000000-0000-4000-8000-000000000001', 'a1000000-0000-4000-8000-000000000001', 'Audit');
set local session_replication_role = origin;

create temp table seen (who text, plan_rows int, automation_rows int, billing_a int, billing_b int) on commit drop;
grant insert on seen to authenticated;
do $$
declare r record;
begin
  for r in select * from (values ('owner', 'a2000000-0000-4000-8000-000000000001'), ('admin', 'a2000000-0000-4000-8000-000000000002'),
                                 ('staff', 'a2000000-0000-4000-8000-000000000003'), ('viewer', 'a2000000-0000-4000-8000-000000000004'),
                                 ('manager', 'a2000000-0000-4000-8000-000000000006'),
                                 ('other business owner', 'a2000000-0000-4000-8000-000000000005')) v(who, uid) loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', r.uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    execute 'set local role authenticated';
    insert into seen select r.who,
      (select count(*) from public.audit_logs where action = 'billing.plan_saved'),
      (select count(*) from public.audit_logs where entity_type = 'automation'),
      (select count(*) from public.audit_logs where action like 'billing.%' and business_id = 'a1000000-0000-4000-8000-000000000001'),
      (select count(*) from public.audit_logs where action like 'billing.%' and business_id = 'a1000000-0000-4000-8000-000000000002');
    execute 'reset role';
  end loop;
end $$;

do $$
declare s record;
begin
  for s in select * from seen loop
    assert s.plan_rows = 0, format('%s read %s plan save audit row(s) (prices and Zella Voice costs)', s.who, s.plan_rows);
    assert s.automation_rows = 1, format('%s sees %s automation history rows, expected their own business''s 1', s.who, s.automation_rows);
    assert s.billing_a = case when s.who in ('owner', 'admin', 'manager') then 2 else 0 end,
      format('%s sees %s of business A''s other billing rows', s.who, s.billing_a);
    assert s.billing_b = case when s.who = 'other business owner' then 1 else 0 end,
      format('%s sees %s of business B''s billing rows', s.who, s.billing_b);
  end loop;
end $$;

-- the functions members call that read audit_logs as their owner (security definer) follow the same rules (CodeAnt,
-- PR #257): the security log is for owners and admins, returns only action, type, time and who, and leaves out plan
-- save rows; the customer timeline returns only that customer's own change rows
do $$
declare r record; v jsonb;
begin
  for r in select * from (values ('owner', 'a2000000-0000-4000-8000-000000000001'), ('admin', 'a2000000-0000-4000-8000-000000000002'),
                                 ('staff', 'a2000000-0000-4000-8000-000000000003'), ('viewer', 'a2000000-0000-4000-8000-000000000004'))
                         v(who, uid) loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', r.uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    execute 'set local role authenticated';
    begin
      v := public.zella_security_log('a1000000-0000-4000-8000-000000000001');
      assert r.who in ('owner', 'admin'), format('%s read the security log', r.who);
      -- the plan save row is hidden here too, as from the table (D-72); the business's other rows still show
      assert not v @> '[{"action": "billing.plan_saved"}]', format('the security log listed a plan save row to the %s', r.who);
      assert v @> '[{"action": "billing.refund_requested"}]' and v @> '[{"action": "automation.updated"}]',
        format('the security log lost the business''s other rows for the %s', r.who);
      assert v::text not like '%price%' and v::text not like '%margin%' and v::text not like '%amount%',
        format('the security log handed %s a billing row''s values', r.who);
    exception when others then
      if sqlerrm not like 'NOT_ALLOWED%' or r.who in ('owner', 'admin') then raise; end if;
    end;
    v := public.zella_customer_timeline('a1000000-0000-4000-8000-000000000001', 'a3000000-0000-4000-8000-000000000001');
    assert v::text not like '%billing%' and v::text not like '%price%' and v::text not like '%margin%',
      format('the customer timeline showed %s a billing row', r.who);
    execute 'reset role';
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
