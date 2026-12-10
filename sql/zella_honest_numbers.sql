-- Zella Voice: honest numbers on the admin's Voice page (ADMIN_GAPS #10, gaps-B AI-15 and AI-16; NN-11, UX-1).
-- Before: zella_admin_voice_overview gave an answer rate whenever there was an inbound call, so 28 inbound calls with
-- 0 completed read "Answer rate 100%" (answered counts answered_at, set before a call completes). And
-- zella_admin_routing_missing answered only how many receptionists lack a number, so with no receptionist at all the
-- screen said "Every business with an AI receptionist has a transfer and a fallback number".
-- Now:
--   zella_admin_voice_overview: answer_rate (answered ÷ inbound, as before) only once at least one inbound call in the
--     period completed; otherwise null with answer_rate_reason 'no_calls' (no inbound call) or 'not_enough_calls'
--     (inbound calls, none completed). answer_rate_reason is null when a rate is given. Every other field unchanged.
--   zella_admin_routing_missing: adds receptionists, the number of receptionists it checked (default receptionist of
--     a business that isn't cancelled), so the screen can say "No business has an AI receptionist yet".
-- The Messaging page's "Sent" and the bell's count are fixed in the web app (they already had honest sources:
-- sms.sent and email.accepted, and a count query on platform_alerts); see web/tests/honestNumbers.test.mjs.
-- Two functions changed by exact text replacement of production's versions (md5 checked first, archived for the
-- rollback). Who can do what after it: unchanged (businesses.view). Safe to run twice. Needs the owner's approval
-- before it is applied to production (NN-4).
-- Verify: select public.zella_admin_voice_overview(null, null) ->> 'answer_rate_reason' as a signed in admin.
-- Rollback: sql/rollback/zella_honest_numbers_rollback.sql. Tests: tests/honest_numbers/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; r jsonb; v_bad text;
  known constant jsonb := '{
    "public.zella_admin_voice_overview(timestamp with time zone,timestamp with time zone)": ["97b18e34d4c66ea2d688da3741d75181", "4c18a6e28a80fc1a5666774398ac38c9",
      ["    ''answer_rate'', case when (r ->> ''inbound'')::int > 0\n",
       "    -- zella_honest_numbers: a rate only once an inbound call completed (NN-11), else why not\n    ''answer_rate_reason'', case when (r ->> ''inbound'')::int = 0 then ''no_calls''\n                               when not exists (select 1 from public.calls where direction = ''inbound'' and status = ''completed'' and created_at >= v_from and created_at < v_to)\n                               then ''not_enough_calls'' end,\n    ''answer_rate'', case when (r ->> ''inbound'')::int > 0\n                          and exists (select 1 from public.calls where direction = ''inbound'' and status = ''completed'' and created_at >= v_from and created_at < v_to)\n"]],
    "public.zella_admin_routing_missing(integer,integer)": ["e3b06eca2cfa77abdcd6d998197e95f8", "3224676a835a7ea1926fa8a94ac1be4e",
      ["  select jsonb_build_object(''total'', (select count(*) from missing), ",
       "  select jsonb_build_object(''receptionists'', (select count(*) from routing), ''total'', (select count(*) from missing), "]]
  }';
begin
  -- check every function first, so a mismatch changes nothing
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d not in (known -> s ->> 0, known -> s ->> 1) then v_bad := s; end if;
  end loop;
  if v_bad is not null then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', v_bad; end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 1 then continue; end if;   -- already this file's version
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_honest_numbers', s, d, md5(d)) on conflict (migration, signature) do nothing;
    for r in select value from jsonb_array_elements(known -> s) with ordinality x(value, n) where n > 2 loop
      if position(r ->> 0 in d) = 0 then raise exception 'VERSION_MISMATCH: % lacks the text this file changes', s; end if;
      d := replace(d, r ->> 0, r ->> 1);
    end loop;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % did not come out as expected', s; end if;
  end loop;
end $$;

commit;
