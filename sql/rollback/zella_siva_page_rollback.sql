-- Exact rollback of sql/zella_siva_page.sql: the five functions, who reads the receptionist's settings, and the call record as they were; the page's functions
-- and the switch go. What it does to data: a receptionist switched off answers calls again; a published version, its name, voice and greeting stay as they are; a call
-- recorded as sent on by the switch keeps its record, and then the old check stays NOT VALID. Safe to run twice. The web app before this file goes first.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
create or replace function pg_temp.olds() returns table (sig text, want text, mine text) language sql as $$ values
  ('public.zella_save_agent_config_draft(uuid,jsonb)', '0d38ef1fff2aa7a0b24083a6fb60b1ad', 'c7e5b537ffc19d8cf6a1e5375331a1e2'),
  ('public.zella_validate_agent_config(uuid)', '6280a8e86e54b569934c9bb1bf8cf404', '2dcabc684d8bea8b1c4e44f532ace97e'),
  ('public.zella_publish_agent_config(uuid)', 'b20c1d05c2d91c14419b7585bf83da63', '11902398c643a98ec958a3edd39711f4'),
  ('public.zella_agent_config_current(uuid)', '3437c0329f387ba93d32e105a4e947d8', '3a331e394717316338acc820ded89429'),
  ('public.zella_assistant_for_call(text,text,text)', 'e4ca56fd5136e16e2b1aebdf871e69e6', 'f8a408cc8bbdb13bfd2934815be094d2')
$$;
do $$
declare r record; v_old integer; v_mine integer; v_new integer;
begin
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want), count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = mine) into v_old, v_mine from pg_temp.olds();
  select count(*) into v_new from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'zella\_siva\_%' or proname = 'zella_booking_rules_save');
  if v_old = 5 and v_new = 0 then return; end if;   -- rolled back already
  if v_mine <> 5 or v_new <> 14 or (select md5(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C")) from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'zella\_siva\_%' or proname = 'zella_booking_rules_save')) <> '7fe3522e77ba3eb83191913668517a6a' then
    raise exception 'ROLLBACK_DRIFT: a function is not this file''s; nothing was changed';
  end if;
  for r in select o.*, z.definition from pg_temp.olds() o left join public.zella_function_archive z on z.migration = 'zella_siva_page' and z.signature = o.sig and z.definition_md5 = o.want and md5(z.definition) = o.want loop
    if r.definition is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', r.sig; end if;
    execute r.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % did not come back as it was', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_siva_page';
  drop function public.zella_booking_rules_save(uuid,jsonb,text), public.zella_siva_agent(uuid,boolean), public.zella_siva_answering(uuid,boolean,boolean), public.zella_siva_changes(jsonb,jsonb), public.zella_siva_draft(uuid), public.zella_siva_draft_discard(uuid,text), public.zella_siva_draft_move(uuid,boolean), public.zella_siva_draft_save(uuid,jsonb,text), public.zella_siva_hold(uuid,text), public.zella_siva_page(uuid), public.zella_siva_publish(uuid,text), public.zella_siva_restore(uuid,uuid,text), public.zella_siva_state(uuid), public.zella_siva_week(uuid);
  alter table public.ai_agents drop column answers_calls;
  alter table public.assistant_deliveries drop constraint assistant_deliveries_outcome_check;
  alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage',
    'over_call_limit', 'forwarded_payment', 'closed_payment')) not valid;
  if not exists (select 1 from public.assistant_deliveries where outcome = 'forwarded_off') then alter table public.assistant_deliveries validate constraint assistant_deliveries_outcome_check; end if;
  drop policy agent_config_versions_select on public.agent_config_versions;
  create policy agent_config_versions_read on public.agent_config_versions for select to authenticated using (public.zella_is_member(business_id));
  create policy agent_config_versions_select on public.agent_config_versions for select to authenticated using (public.zella_is_member(business_id));
  drop policy ai_agent_configs_select on public.ai_agent_configs;
  create policy "business members can view ai agent configs" on public.ai_agent_configs for select to authenticated
    using (exists (select 1 from public.ai_agents a where a.id = ai_agent_configs.agent_id and public.is_business_member(a.business_id)));
end $$;
commit;
