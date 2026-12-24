-- Exact rollback of sql/zella_task_board.sql: brings zella_complete_task and zella_ai_text_tool back from zella_function_archive, drops
-- what it made and the four columns it added to crm_tasks. Tasks stay, with their time, person and level as they are now; the team's
-- notes, who finished each task and where it came from are lost. The audit trail stays.
-- Roll the web app and the AI Text Replies workflow back first: they use these.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an archived original is
-- missing or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$
declare a public.zella_function_archive; r record;
  olds constant jsonb := '{"public.zella_complete_task(uuid,boolean)": "4fc8bea9c483d6c7928823ce9b5ae8ad", "public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)": "c4a5b624394b61adab3bedd31398f805"}';
begin
  if not exists (select 1 from jsonb_each_text(olds) o where md5(pg_get_functiondef(to_regprocedure(o.key))) is distinct from o.value)
     and to_regprocedure('public.zella_task_story(uuid)') is null then return; end if;
  for r in select * from (/*mine*/ values
  ('public.zella_complete_task(uuid,boolean)', '47c2648310777af5260894e87b13c136'),
  ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', '44c1b9db1dab0879b67b6ff8a07b3ace'),
  ('public.zella_task_links()', '43c6ee133be0d6e98b727c7f8a7fd111'),
  ('public.zella_task_person(uuid,uuid,text)', 'f95d090fd1fcc9f7f8f03b7403f63065'),
  ('public.zella_task_mine(uuid)', 'b00c553ff5b6e1f5a91030ca22a68c2f'),
  ('public.zella_task_input_time(jsonb)', 'a59693c0a1ffd07bcae819ae3a7ff19b'),
  ('public.zella_task_input_id(jsonb)', 'c38c8e90edb21372efb56a3ad3f10421'),
  ('public.zella_task_day_end(uuid,timestamptz)', '9f91f2225a8939881392f31069350e1f'),
  ('public.zella_task_change(uuid,jsonb)', 'e5a218120fe213e7ba7f01f12b77cdf9'),
  ('public.zella_task_note(uuid,text)', 'f401189894d08f3fb72d61393bf9ec6f'),
  ('public.zella_task_reopen(uuid)', '8e8fd5e7910f4b1a70e44f2996dce1aa'),
  ('public.zella_task_add(uuid,jsonb)', '1bd5b6f4205b3ed58a949c79e2c476a6'),
  ('public.zella_task_story(uuid)', '46dfbd74344a4d7d995ff5b47a136c39')/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  for r in select key sig, value want from jsonb_each_text(olds) loop
    select * into a from public.zella_function_archive z where z.migration = 'zella_task_board' and z.signature = r.sig;
    if not found or a.definition_md5 <> r.want or md5(a.definition) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop trigger zella_task_links on public.crm_tasks;
  drop function public.zella_task_links();
  drop function public.zella_task_change(uuid, jsonb);
  drop function public.zella_task_note(uuid, text);
  drop function public.zella_task_add(uuid, jsonb);
  drop function public.zella_task_reopen(uuid);
  drop function public.zella_task_story(uuid);
  drop function public.zella_task_mine(uuid);
  drop function public.zella_task_person(uuid, uuid, text);
  drop function public.zella_task_day_end(uuid, timestamptz);
  drop function public.zella_task_input_time(jsonb);
  drop function public.zella_task_input_id(jsonb);
  drop index public.crm_tasks_call_idx, public.crm_tasks_conversation_idx;
  alter table public.crm_tasks drop column notes, drop column completed_by, drop column conversation_id, drop column call_id;
  delete from public.zella_function_archive where migration = 'zella_task_board';
end $$;
commit;
