-- Test copies only, never production. A test that writes "a business that is live" in one INSERT is refused since
-- sql/zella_fallback_number_required.sql: a live business needs a fallback number, which hangs on its receptionist. With this
-- file such an INSERT goes the way a real business does, in the same statement: the business in setup, a default receptionist
-- with a fallback number, then live. That file's checks all stay on and see each step. Does nothing before it is applied.
-- Loaded by tests/lib/build_live.sh into a suite's own copy when the suite exports ZLIVE_BUSINESSES=1, never into a template.
-- A default receptionist the test writes itself takes the place of the one made here; its settings get the number when they
-- name none, and settings with the number are made at its commit when the test writes none. A test about fallback numbers, or about a business without a receptionist, doesn't use this.
do $live$ begin
  if to_regprocedure('public.zella_fallback_number_guard()') is null then return; end if;
  create schema if not exists zella_test;
  create table if not exists zella_test.receptionists (business_id uuid primary key, agent_id uuid not null);
  create table if not exists zella_test.settings (agent_id uuid primary key);   -- made at commit below
  -- the businesses one INSERT writes as live: noted before the row, made live after it
  create or replace function zella_test.live_before() returns trigger language plpgsql security definer set search_path = public as $f$
  begin
    if new.onboarding_status = 'active' then
      new.id := coalesce(new.id, gen_random_uuid());
      perform set_config('zella_test.live', coalesce(current_setting('zella_test.live', true), '') || new.id || ' ', true);
      new.onboarding_status := 'started';
    end if;
    return new;
  end $f$;
  create or replace function zella_test.live_after() returns trigger language plpgsql security definer set search_path = public as $f$
  declare v_live text := coalesce(current_setting('zella_test.live', true), ''); v_agent uuid := gen_random_uuid();
  begin
    if position(new.id::text in v_live) = 0 then return null; end if;
    perform set_config('zella_test.live', replace(v_live, new.id || ' ', ''), true);
    insert into zella_test.receptionists values (new.id, v_agent);
    insert into public.ai_agents (id, business_id, name, is_default, agent_type) values (v_agent, new.id, 'Receptionist', true, 'receptionist');
    insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values (v_agent, new.id, '{"fallback_number": "+12125550186"}');
    update public.businesses set onboarding_status = 'active' where id = new.id;
    return null;
  end $f$;
  -- a business the test wrote in setup and now sets live by hand, without any receptionist: it gets one first
  create or replace function zella_test.live_update() returns trigger language plpgsql security definer set search_path = public as $f$
  declare v_agent uuid := gen_random_uuid();
  begin
    if new.onboarding_status = 'active' and old.onboarding_status is distinct from 'active'
       and not exists (select 1 from public.ai_agents where business_id = new.id and is_default) then
      insert into zella_test.receptionists values (new.id, v_agent) on conflict (business_id) do update set agent_id = excluded.agent_id;
      insert into public.ai_agents (id, business_id, name, is_default, agent_type) values (v_agent, new.id, 'Receptionist', true, 'receptionist');
      insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values (v_agent, new.id, '{"fallback_number": "+12125550186"}');
    end if;
    return new;
  end $f$;
  create or replace function zella_test.own_receptionist() returns trigger language plpgsql security definer set search_path = public as $f$
  begin
    if new.is_default then
      update public.ai_agents a set is_default = false from zella_test.receptionists r where r.business_id = new.business_id and a.id = r.agent_id and a.id <> new.id;
      delete from public.ai_agents a using zella_test.receptionists r where r.business_id = new.business_id and a.id = r.agent_id and a.id <> new.id;
    end if;
    return null;
  end $f$;
  create or replace function zella_test.settings_at_commit() returns trigger language plpgsql security definer set search_path = public as $f$
  begin
    if exists (select 1 from public.ai_agents a join zella_test.receptionists r using (business_id) where a.id = new.id and a.is_default)
       and not exists (select 1 from public.ai_agent_configs c where c.agent_id = new.id) then
      insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values (new.id, new.business_id, '{"fallback_number": "+12125550186"}');
      insert into zella_test.settings values (new.id) on conflict do nothing;
    end if;
    return null;
  end $f$;
  create or replace function zella_test.own_settings() returns trigger language plpgsql security definer set search_path = public as $f$
  begin
    if new.escalation_rules ->> 'fallback_number' is null and exists (select 1 from zella_test.receptionists r join public.ai_agents a on a.business_id = r.business_id where a.id = new.agent_id) then
      new.escalation_rules := coalesce(new.escalation_rules, '{}') || '{"fallback_number": "+12125550186"}';
    end if;
    -- the test writes the settings after its receptionist's commit: they replace the ones made there
    delete from zella_test.settings where agent_id = new.agent_id;
    if found then
      update public.ai_agents set is_default = false where id = new.agent_id;
      delete from public.ai_agent_configs where agent_id = new.agent_id;
      update public.ai_agents set is_default = true where id = new.agent_id;
    end if;
    return new;
  end $f$;
  create or replace trigger a_zella_test_live before insert on public.businesses for each row execute function zella_test.live_before();
  create or replace trigger zz_zella_test_live after insert on public.businesses for each row execute function zella_test.live_after();
  create or replace trigger a_zella_test_live_update before update of onboarding_status on public.businesses for each row execute function zella_test.live_update();
  create or replace trigger a_zella_test_own after insert on public.ai_agents for each row execute function zella_test.own_receptionist();
  drop trigger if exists a_zella_test_settings on public.ai_agents;
  create constraint trigger a_zella_test_settings after insert on public.ai_agents deferrable initially deferred for each row execute function zella_test.settings_at_commit();
  create or replace trigger a_zella_test_own before insert on public.ai_agent_configs for each row execute function zella_test.own_settings();
end $live$;
