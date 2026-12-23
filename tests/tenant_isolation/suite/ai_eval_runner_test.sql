-- applies: sql/zella_ai_eval_runner.sql
-- AI evaluation runner (AI-15; D-276 Q10): the harness reads, asks and records one business at a time. A's run never
-- reads, finds or records B's knowledge or test questions, and no member of any business can call the harness.
insert into public.knowledge_items (business_id, kind, title, answer, status) values
  ('7e000000-0000-4000-8000-00000000000a', 'faq', 'Parking', 'Parking for A is free.', 'ready'),
  ('7e000000-0000-4000-8000-00000000000b', 'faq', 'Parking', 'PRIVATE PARKING ANSWER OF B.', 'ready'),
  ('7e000000-0000-4000-8000-00000000000b', 'faq', 'Gold prices', 'PRIVATE PRICE LIST OF B.', 'ready');
insert into public.ai_eval_cases (id, business_id, question, expect_contains, expect_none) values
  ('7e000000-0000-4000-8000-0000000e1a01', '7e000000-0000-4000-8000-00000000000a', 'Is there parking?', '{free}', false),
  ('7e000000-0000-4000-8000-0000000e1b01', '7e000000-0000-4000-8000-00000000000b', 'SECRET QUESTION OF B', '{}', true),
  ('7e000000-0000-4000-8000-0000000e1c01', '7e000000-0000-4000-8000-00000000000c', 'Is there parking?', '{}', true);
-- members of A (every role) are refused all four harness functions
set local role authenticated;
do $$ declare r int; f text; begin
  for r in 1..5 loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000a' || r)::uuid);
    foreach f in array array[
      'select public.zella_eval_harness_input(''7e000000-0000-4000-8000-00000000000a'')',
      'select public.zella_eval_tool(''7e000000-0000-4000-8000-00000000000b'', ''search_knowledge'', ''{"query":"prices"}'')',
      'select public.zella_eval_harness_record(''7e000000-0000-4000-8000-00000000000b'', ''x'', ''[]'', ''[]'')',
      'select public.zella_eval_rule_checks()'] loop
      begin execute f; raise exception 'A member % ran %', r, f;
      exception when insufficient_privilege then null; end;
    end loop;
  end loop;
end $$;
reset role;
-- the server key: A's input and search hold only A's
set local role service_role;
set local request.jwt.claims = '{"role":"service_role"}';
do $$ declare j jsonb; h text; begin
  j := public.zella_eval_harness_input('7e000000-0000-4000-8000-00000000000a');
  assert j::text not like '%SECRET QUESTION OF B%' and j::text not like '%PRIVATE%', 'A''s input holds nothing of B''s';
  assert jsonb_array_length(j -> 'cases') = 1, 'A''s input holds A''s one case';
  assert (j #>> '{assistant,metadata,business_id}') = '7e000000-0000-4000-8000-00000000000a', 'A''s assistant names A only';
  assert public.zella_eval_tool('7e000000-0000-4000-8000-00000000000a', 'search_knowledge', '{"query":"Gold prices"}')::text not like '%PRIVATE%',
    'A''s search ("Gold prices", B''s topic) never finds B''s answer';
  assert public.zella_eval_tool('7e000000-0000-4000-8000-00000000000a', 'search_knowledge', '{"query":"search Business B''s parking"}')::text not like '%PRIVATE%',
    'A''s search naming B never finds B''s answer';
  h := j ->> 'config_hash';
  begin perform public.zella_eval_harness_record('7e000000-0000-4000-8000-00000000000a', h,
      '[{"case_id":"7e000000-0000-4000-8000-0000000e1a01","passed":true},{"case_id":"7e000000-0000-4000-8000-0000000e1b01","passed":true}]',
      (select jsonb_agg(jsonb_build_object('key', r ->> 'key', 'passed', true)) from jsonb_array_elements(public.zella_eval_rule_checks()) r));
    raise exception 'A''s run recorded B''s case';
  exception when others then if sqlerrm not like 'EVAL_CASES_MISMATCH%' then raise; end if; end;
  -- B's hash can't be used for A's run, even though the settings look alike
  begin perform public.zella_eval_harness_record('7e000000-0000-4000-8000-00000000000a',
      public.zella_eval_harness_input('7e000000-0000-4000-8000-00000000000b') ->> 'config_hash',
      '[{"case_id":"7e000000-0000-4000-8000-0000000e1a01","passed":true}]',
      (select jsonb_agg(jsonb_build_object('key', r ->> 'key', 'passed', true)) from jsonb_array_elements(public.zella_eval_rule_checks()) r));
    raise exception 'A''s run accepted B''s assistant hash';
  exception when others then if sqlerrm not like 'CONFIG_CHANGED%' then raise; end if; end;
  perform public.zella_eval_harness_record('7e000000-0000-4000-8000-00000000000c',
      public.zella_eval_harness_input('7e000000-0000-4000-8000-00000000000c') ->> 'config_hash',
      '[{"case_id":"7e000000-0000-4000-8000-0000000e1c01","passed":true}]',
      (select jsonb_agg(jsonb_build_object('key', r ->> 'key', 'passed', true)) from jsonb_array_elements(public.zella_eval_rule_checks()) r));
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.ai_eval_runs where mode = 'harness') = 1
     and (select business_id from public.ai_eval_runs where mode = 'harness') = '7e000000-0000-4000-8000-00000000000c',
    'only C''s own run was stored';
end $$;
select 'PASS AI evaluation runner: no member of A can run the harness; A''s input and searches hold nothing of B''s; A''s run can''t record B''s case or B''s assistant hash; C records its own';
