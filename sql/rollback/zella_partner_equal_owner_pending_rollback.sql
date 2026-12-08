-- Rollback of sql/zella_partner_equal_owner_pending.sql: each function it changed goes back exactly as archived (the
-- zella_owner role alone is "the owner" there again). A function it skipped (its file wasn't applied) or never changed
-- is left alone. Refuses with ROLLBACK_DRIFT, changing nothing, when a function it changed is no longer its version (a
-- later migration changed it: roll that back first) or an archived original is missing. Roll this back before
-- sql/rollback/zella_partner_equal_owner_rollback.sql, and before rolling back any file it changed. No data is touched.
-- Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare k record; d text; m text;
  known constant jsonb := '{
    "public.zella_ai_model_choice_add(uuid,text,text,text)": ["dbcb8f4231e766cc61336068a8565e76", "bcfa1e41126d454c10e9565ac665a6db"],
    "public.zella_ai_model_decide(uuid,uuid,boolean,text)": ["a9e5296218c65e32741ea9c76684b4fb", "c1274e6b6eaed07ebaec08eaf0370bba"],
    "public.zella_ai_model_cancel(uuid,uuid)": ["dcb9fd71e2cd6824574ed012f04085ba", "25ec59f36872573483d1f8cb9fa7c737"],
    "public.zella_ai_model_overview(uuid)": ["f98fd30b664c327880e96277a88ebede", "d3710986167c8829360d63c7900d9b20"],
    "public.zella_can_approve(uuid)": ["3100aaba49e53f520bec13460dae0038", "75e89b6814242c23a8c191c5b638c94b"],
    "public.zella_admin_approver_status()": ["63a3cce3db9894dd47457fe22d404161", "5d93dd7ef29cd6d702522aacb2294b65"],
    "public.zella_admin_approver_grant(uuid,boolean,text)": ["b388af9addbfcfeac09137db07120c0a", "622c426a8085ab41848057415fbfe279"],
    "public.zella_plan_discount_limit_trg()": ["8e4cc091469896d4ac3a33b85019d1fe", "87c90ef58bf438b07faeb9217ffcf2b7"],
    "public.zella_offer_transition(uuid,text,text)": ["676bf09845fae5af1155a2abf6af79e8", "a42823a82c616cf0bec3cc7b544c35ac"],
    "public.zella_admin_business_notes(uuid,integer)": ["9c5db2728fdc0f378e82f02fc5395348", "c244bb4dd2e8755d539bafe2fd618ef7"],
    "public.zella_admin_business_note_remove(uuid,text)": ["731b9ef313f6a721f678b9052b65a464", "5a2911608fc1405ea02cd42b5fe12ccc"],
    "public.zella_setup_save_authorize(uuid)": ["98adef2a844c88a9d3b294312d7f7955", "b2d51cd6db1ad6435647bb7d895ec67d"],
    "public.zella_business_email_actor_can(uuid,uuid)": ["68a21ec08372af683c9048189406b871", "9acefdcb30676aea856145d94d15ead7"],
    "public.zella_business_email_platform_admin(uuid,uuid)": ["6ae555b8484689dcd6ba4558fdbabc22", "4b5e6cbc8b9fe9b57c4a76098121b2a9"],
    "public.zella_billing_actor_role(uuid,uuid)": ["36204062b31908aa0d102b6c41ecdb18", "ce68198717b1b954fc1d44e02ac9e897"]
  }';
begin
  -- every function checked before any is changed
  for k in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(known) loop
    m := case when to_regprocedure(k.sig) is null then null else md5(pg_get_functiondef(k.sig::regprocedure)) end;
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_partner_equal_owner_pending' and a.signature = k.sig) then
      continue;   -- never changed (its file wasn't applied when this file ran)
    end if;
    if m is distinct from k.after and m is distinct from k.before then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_partner_equal_owner_pending.sql made', k.sig;
    end if;
    if m = k.after and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_partner_equal_owner_pending'
                                     and a.signature = k.sig and a.definition_md5 = k.before) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', k.sig;
    end if;
  end loop;
  for k in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(known) loop
    if to_regprocedure(k.sig) is null or md5(pg_get_functiondef(k.sig::regprocedure)) <> k.after then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending' and signature = k.sig and definition_md5 = k.before;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_partner_equal_owner_pending';
end $$;

commit;
