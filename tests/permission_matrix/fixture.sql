-- One made up business with a person in each role, another business's owner, and one of everything the cases change. Test data only.
set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('5c270000-0000-4000-8000-0000000000' || k)::uuid, k || '@matrix.test', now() from unnest(array['01','02','03','04','05','09','0a']) k;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
  ('5c270000-0000-4000-8000-00000000a001', 'Matrix Salon', 'America/Chicago', true, 'active', (select industry_id from public.industry_automation_defaults order by industry_id limit 1)),
  ('5c270000-0000-4000-8000-00000000b001', 'Other Salon', 'America/Chicago', true, 'active', null);
insert into public.business_members (business_id, user_id, role, status) values
  ('5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-000000000001', 'owner', 'active'), ('5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-000000000002', 'admin', 'active'),
  ('5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-000000000003', 'manager', 'active'), ('5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-000000000004', 'staff', 'active'),
  ('5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-000000000005', 'viewer', 'active'), ('5c270000-0000-4000-8000-00000000b001', '5c270000-0000-4000-8000-000000000009', 'owner', 'active');
insert into public.platform_admins (user_id, role, is_active) values ('5c270000-0000-4000-8000-00000000000a', 'zella_owner', true);
insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('5c270000-0000-4000-8000-00000000c001', '5c270000-0000-4000-8000-00000000a001', 'Ava', 'receptionist', true);
insert into public.ai_agent_configs (agent_id, business_id, system_prompt) values ('5c270000-0000-4000-8000-00000000c001', '5c270000-0000-4000-8000-00000000a001', 'You answer the phone for Matrix Salon.');
insert into public.agent_config_versions (id, business_id, agent_id, version, config, status) values
  ('5c270000-0000-4000-8000-00000000c011', '5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-00000000c001', 1, '{"system_prompt": "You answer the phone for Matrix Salon.", "escalation_rules": {"to": "owner"}}', 'superseded'),
  ('5c270000-0000-4000-8000-00000000c012', '5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-00000000c001', 2, '{"system_prompt": "You answer the phone for Matrix Salon, politely.", "escalation_rules": {"to": "owner"}}', 'draft'),
  ('5c270000-0000-4000-8000-00000000c013', '5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-00000000c001', 3, '{"system_prompt": "You answer the phone for Matrix Salon, briefly.", "escalation_rules": {"to": "owner"}}', 'valid');
insert into public.staff_members (id, business_id, name, phone) values ('5c270000-0000-4000-8000-00000000d001', '5c270000-0000-4000-8000-00000000a001', 'Sam', '+15555550123');
insert into public.on_call_shifts (id, business_id, staff_id, kind, weekday, starts, ends) values ('5c270000-0000-4000-8000-00000000d011', '5c270000-0000-4000-8000-00000000a001', '5c270000-0000-4000-8000-00000000d001', 'weekly', 1, '18:00', '08:00');
insert into public.automations (id, business_id, name, trigger_type, status) values ('5c270000-0000-4000-8000-00000000e001', '5c270000-0000-4000-8000-00000000a001', 'Reminders', 'appointment_reminder', 'active');
insert into public.cross_sell_rules (id, business_id, after_service, suggestion) values ('5c270000-0000-4000-8000-00000000e011', '5c270000-0000-4000-8000-00000000a001', 'Haircut', 'Beard trim');
insert into public.business_closures (id, business_id, starts_on, ends_on, label) values ('5c270000-0000-4000-8000-00000000e021', '5c270000-0000-4000-8000-00000000a001', current_date + 40, current_date + 40, 'Holiday');
insert into public.integrations (id, business_id, provider, integration_type, status) values ('5c270000-0000-4000-8000-00000000f001', '5c270000-0000-4000-8000-00000000a001', 'shopify', 'store', 'active');
insert into public.meta_connections (business_id, page_id, status) values ('5c270000-0000-4000-8000-00000000a001', 'page-1', 'connected');
insert into public.website_forms (id, business_id, name) values ('5c270000-0000-4000-8000-00000000f011', '5c270000-0000-4000-8000-00000000a001', 'Website');
insert into public.data_rights_requests (id, business_id, kind, requester_name) values ('5c270000-0000-4000-8000-00000000f021', '5c270000-0000-4000-8000-00000000a001', 'export', 'Pat Tester');
insert into public.google_lead_keys (business_id, key_hash, key_hint) values ('5c270000-0000-4000-8000-00000000a001', 'x', 'abcd');
set session_replication_role = origin;

-- one try as one person, always undone: yes (it worked), no (refused for the role), or the error that isn't about the role
create schema zpmt; grant usage on schema zpmt to authenticated;
create function zpmt.try(p_uid uuid, p_sql text, p_read boolean) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  begin
    execute 'set local role authenticated';
    execute p_sql into v;
    raise exception using errcode = 'ZT001', message = coalesce(v, '');
  exception
    when sqlstate 'ZT001' then return case when p_read and sqlerrm in ('', '0', 'false') then 'no' else 'yes' end;
    when others then return case when sqlerrm ~ '^NOT_ALLOWED' or sqlerrm ~ 'permission denied|row-level security' then 'no' else 'error: ' || left(sqlerrm, 120) end;
  end;
end $$;
