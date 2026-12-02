-- Rollback of sql/zella_transfer_numbers_us.sql: removes the routing guard trigger, its function and
-- zella_us_destination_problem. Numbers saved while the rule was on are left as they are (they are US numbers). Refuses
-- (ROLLBACK_DRIFT) if either function is not the version that file made. Deletes no customer data. Safe to run twice.
begin;

do $$
declare s text; known constant jsonb := '{
  "public.zella_us_destination_problem(text)": "31193651d3ace0d13756f84b0b2b3777",
  "public.zella_agent_routing_guard()": "fcfca0e93f867feb99a5dff4d5715d24"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_transfer_numbers_us.sql made', s;
    end if;
  end loop;
end $$;

drop trigger if exists zella_agent_routing_guard_trg on public.ai_agent_configs;
drop function if exists public.zella_agent_routing_guard();
drop function if exists public.zella_us_destination_problem(text);

commit;
