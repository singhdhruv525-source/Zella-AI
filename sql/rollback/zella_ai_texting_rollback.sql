-- Rollback of sql/zella_ai_texting.sql (two way AI texting, the server rules). Puts zella_inbox_reply and
-- zella_plan_evaluate_internal back exactly as archived, and removes everything the file added: the two triggers
-- (zella_ai_text_enqueue on sms_messages, zella_business_plans_ai_texting on business_plans), its twelve functions, the
-- tables business_ai_texting and ai_text_replies, the column business_plans.ai_texting, and the switch ai_texting_live
-- (platform_settings and live_switch_catalog).
-- Refuses (ROLLBACK_DRIFT) and changes nothing when:
--   - a function it restores or drops is neither this file's version nor production's earlier one;
--   - any ai_text_replies row exists (work items are the record of what the AI did: never deleted, DB-4);
--   - a business_plans row carries ai_texting true (a Custom plan's saved choice: plan rows are never lost);
--   - a business has AI texting switched on (business_ai_texting.enabled), or ai_texting_live is on.
-- Settings rows that are all off go with their table (they are the same as no row). Text conversations, their messages
-- and the conversation links the trigger made stay as they are (customer data is never removed, DB-4).
-- Roll back the owner-provision-business actions setup_load_ai_texting and setup_save_ai_texting first (they call these
-- functions). Needs the owner's approval before it is run on production. Safe to run twice.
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
    ('public.zella_ai_texting_state(uuid)', '9b15e1d65cd9bd7e77cb13984cdfdfed'),
    ('public.zella_setup_load_ai_texting(uuid,uuid)', 'e201af951ef477a650b3b2a08e5c04a7'),
    ('public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb)', '0b74f53feacff8c84d472ec72b02c10e'),
    ('public.zella_business_plans_ai_texting_trg()', '2696b546d75cc15dd50103e6754f8dbb'),
    ('public.zella_ai_text_enqueue_trg()', '92a0ee38c100afe7e6d5ed47bceff21a'),
    ('public.zella_ai_text_decide(uuid)', 'e13bde73fbd5d228e03bc9673cf943cb'),
    ('public.zella_ai_text_handover(uuid,text,text)', '8b9dc5670d9b971f95f159997f016db0'),
    ('public.zella_ai_text_claim(integer)', '4f505b815dcba730ceb49fcd9d1c5c66'),
    ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', 'c4a5b624394b61adab3bedd31398f805'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '0b71bfc1d404c9d2a8e656a6bfb26cb2'),
    ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '411ce017d690e0b3a632e1e0c4aa5de5')
  ) as v(signature, ours) loop
    if to_regprocedure(item.signature) is not null and md5(pg_get_functiondef(item.signature::regprocedure)) <> item.ours then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', item.signature;
    end if;
  end loop;
  -- tables that may already be gone (a second run) are read with execute, never planned up front
  if to_regclass('public.ai_text_replies') is not null then
    execute 'select exists (select 1 from public.ai_text_replies)::text' into strict m;
    if m::boolean then raise exception 'ROLLBACK_DRIFT: AI text work items exist; they are kept, so this rollback does not run'; end if;
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_plans' and column_name = 'ai_texting') then
    execute 'select exists (select 1 from public.business_plans where ai_texting)::text' into strict m;
    if m::boolean then raise exception 'ROLLBACK_DRIFT: a saved Custom plan includes two way AI texting'; end if;
  end if;
  if to_regclass('public.business_ai_texting') is not null then
    execute 'select exists (select 1 from public.business_ai_texting where enabled)::text' into strict m;
    if m::boolean then raise exception 'ROLLBACK_DRIFT: a business has two way AI texting switched on; switch it off first'; end if;
  end if;
  if coalesce((select value from public.platform_settings where key = 'ai_texting_live'), 'false'::jsonb) <> 'false'::jsonb then
    raise exception 'ROLLBACK_DRIFT: ai_texting_live is on; turn it off first';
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
  drop table if exists public.ai_text_replies;
  drop table if exists public.business_ai_texting;
  alter table public.business_plans drop column if exists ai_texting;
  delete from public.live_switch_catalog where key = 'ai_texting_live';
  delete from public.platform_settings where key = 'ai_texting_live';
  delete from public.zella_function_archive where migration = 'zella_ai_texting';
end $$;
commit;
