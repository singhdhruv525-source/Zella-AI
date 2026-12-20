-- Rollback of sql/zella_ai_texting.sql (two way AI texting, the server rules). The owner's rule (16 Dec 2026, D-314):
-- it turns AI replies off and removes the AI's parts, and every text and conversation stays in the CRM.
--   1. Switches AI texting off first: ai_texting_live off and every business's switch off, so nothing more is texted.
--   2. Puts zella_inbox_reply and zella_plan_evaluate_internal back exactly as archived.
--   3. Removes what the file added: the triggers (zella_ai_text_enqueue on sms_messages, zella_ai_text_keyword on
--      followup_tasks, zella_business_plans_ai_texting on business_plans, zella_kick_ai_text_replies on ai_text_replies),
--      the safety net job zella_ai_text_replies, its seventeen functions, the table business_ai_texting (its settings)
--      and the switch ai_texting_live (platform_settings and live_switch_catalog).
--   Kept, never deleted (DB-4): every text (sms_messages), conversation and conversation message, the leads the AI's
--   texting saved, the keyword reply tasks; ai_text_replies when it holds any work item (the record of what the AI did;
--   dropped only when empty); business_plans.ai_texting when a saved Custom plan includes it (plan rows are never lost).
-- Refuses (ROLLBACK_DRIFT) and changes nothing when a function it restores or drops is neither this file's version nor
-- production's earlier one. Roll back the owner-provision-business actions setup_load_ai_texting and
-- setup_save_ai_texting and the n8n reply worker first. Needs the owner's approval before it is run on production.
-- Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare item record; d text; m text;
begin
  -- the two functions it changed: this file's version (then restored from the archive) or already production's
  for item in select * from (values
    ('public.zella_inbox_reply(uuid,text,text)', '8d3db8543bbbbfc915136ab877fbf71f', 'de7d6a964ff070b3dc35a71447a165ca'),
    ('public.zella_plan_evaluate_internal(jsonb)', 'd31217fb126732245ae40889bf38f6cb', '8374ce32766ae16d1f6f23f7edf5b098')
  ) as v(signature, ours, prior) loop
    m := md5(pg_get_functiondef(item.signature::regprocedure));
    if m not in (item.ours, item.prior) then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', item.signature; end if;
    if m = item.ours and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_ai_texting'
                                       and a.signature = item.signature and a.definition_md5 = item.prior) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', item.signature;
    end if;
  end loop;
  -- the functions it added: absent or exactly this file's
  for item in select * from (values
    ('public.zella_ai_texting_offer(uuid)', '97ece46ca1492a8e3275e8cdc4559e7d'),
    ('public.zella_ai_texting_state(uuid)', 'a88674a1ba3f2b115fe5e3a948fe6f8e'),
    ('public.zella_setup_load_ai_texting(uuid,uuid)', 'e201af951ef477a650b3b2a08e5c04a7'),
    ('public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb)', '6e0a2325654ccf24c166d84fef53eabf'),
    ('public.zella_business_plans_ai_texting_trg()', '2696b546d75cc15dd50103e6754f8dbb'),
    ('public.zella_ai_text_enqueue_trg()', '394fd4e49d6959055fb53e88aee32155'),
    ('public.zella_ai_text_decide(uuid)', 'a01e9ea310c72c56a66576b30b51769d'),
    ('public.zella_ai_text_handover(uuid,text,text)', '24748346cf640ba0a54495fd652ef646'),
    ('public.zella_ai_text_claim(integer)', '1150f7c8326b6bf5ec78fab16a5e5a73'),
    ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', 'c4a5b624394b61adab3bedd31398f805'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '439b9cf983c4cc351045a1b4af83c2f5'),
    ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '411ce017d690e0b3a632e1e0c4aa5de5'),
    ('public.zella_ai_text_answers(uuid,uuid)', '9141514d019674dbdceb072f1f2efbcf'),
    ('public.zella_ai_text_keyword_trg()', '14f0727aaa5df2b6e2c61ef905931bb7'),
    ('public.zella_dispatch_ai_text_replies()', 'e5f262bdb8f0f1a3002fbc82ff44fd13'),
    ('public.zella_kick_ai_text_replies()', '49cd497f6c04525f951f95348eeb41aa'),
    ('public.zella_ai_text_queue_check()', '7f92495a4c851195e1f42fbedc7fabe0')
  ) as v(signature, ours) loop
    if to_regprocedure(item.signature) is not null and md5(pg_get_functiondef(item.signature::regprocedure)) <> item.ours then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', item.signature;
    end if;
  end loop;
  -- 1. AI replies off first (the owner's rule, D-314): nothing more is texted from here on
  update public.platform_settings set value = 'false'::jsonb where key = 'ai_texting_live';
  if to_regclass('public.business_ai_texting') is not null then
    execute 'update public.business_ai_texting set enabled = false, updated_at = now() where enabled';
  end if;
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_ai_text_replies') then perform cron.unschedule('zella_ai_text_replies'); end if;
  end if;
  drop trigger if exists zella_ai_text_keyword on public.followup_tasks;
  if to_regclass('public.ai_text_replies') is not null then
    drop trigger if exists zella_kick_ai_text_replies on public.ai_text_replies;
  end if;
  drop trigger if exists zella_ai_text_enqueue on public.sms_messages;
  drop trigger if exists zella_business_plans_ai_texting on public.business_plans;
  -- production's versions back from the archive (only when this file's version is the live one)
  for item in select * from (values
    ('public.zella_inbox_reply(uuid,text,text)', '8d3db8543bbbbfc915136ab877fbf71f', 'de7d6a964ff070b3dc35a71447a165ca'),
    ('public.zella_plan_evaluate_internal(jsonb)', 'd31217fb126732245ae40889bf38f6cb', '8374ce32766ae16d1f6f23f7edf5b098')
  ) as v(signature, ours, prior) loop
    if md5(pg_get_functiondef(item.signature::regprocedure)) = item.ours then
      select a.definition into d from public.zella_function_archive a
       where a.migration = 'zella_ai_texting' and a.signature = item.signature and a.definition_md5 = item.prior;
      execute d;
      if md5(pg_get_functiondef(item.signature::regprocedure)) <> item.prior then raise exception 'ROLLBACK_DRIFT: % came out different', item.signature; end if;
    end if;
  end loop;
  drop function if exists public.zella_ai_text_queue_check();
  drop function if exists public.zella_kick_ai_text_replies();
  drop function if exists public.zella_dispatch_ai_text_replies();
  drop function if exists public.zella_ai_text_keyword_trg();
  drop function if exists public.zella_ai_text_answers(uuid,uuid);
  drop function if exists public.zella_ai_text_report(uuid,uuid,jsonb);
  drop function if exists public.zella_ai_text_tool(uuid,uuid,text,text,jsonb);
  drop function if exists public.zella_ai_text_claim(integer);
  drop function if exists public.zella_ai_text_decide(uuid);
  drop function if exists public.zella_ai_text_handover(uuid,text,text);
  drop function if exists public.zella_ai_text_enqueue_trg();
  drop function if exists public.zella_business_plans_ai_texting_trg();
  drop function if exists public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb);
  drop function if exists public.zella_setup_load_ai_texting(uuid,uuid);
  drop function if exists public.zella_ai_texting_state(uuid);
  drop function if exists public.zella_ai_texting_offer(uuid);
  drop function if exists public.zella_sms_queue_reply(uuid,uuid,uuid,text);
  -- the work items are the record of what the AI did: the table goes only when it is empty
  if to_regclass('public.ai_text_replies') is not null then
    execute 'select exists (select 1 from public.ai_text_replies)::text' into strict m;
    if not m::boolean then drop table public.ai_text_replies; end if;
  end if;
  drop table if exists public.business_ai_texting;
  -- a saved Custom plan's choice is kept with its plan row; the column goes only when no plan carries it
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_plans' and column_name = 'ai_texting') then
    execute 'select exists (select 1 from public.business_plans where ai_texting)::text' into strict m;
    if not m::boolean then alter table public.business_plans drop column ai_texting; end if;
  end if;
  delete from public.live_switch_catalog where key = 'ai_texting_live';
  delete from public.platform_settings where key = 'ai_texting_live';
  delete from public.zella_function_archive where migration = 'zella_ai_texting';
end $$;
commit;
