-- Zella Voice: undo sql/zella_support_chat.sql exactly (D-341, the Zella Voice Help chat): this file's functions, its
-- cron job and realtime entries (only those it made), the two chat tables and the switch support_chat_live (only while
-- off) go. It replaced nothing, so nothing comes back. Refuses, changing nothing:
--   ROLLBACK_DRIFT   one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_IN_USE  support_chat_live is on, or any chat exists (they are people's messages: a person decides what
--                    happens to them first; nothing here deletes them)
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/support_chat/run.sh.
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
declare v_busy boolean := false;
begin
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'support_chat_live'), false) then
    raise exception 'ROLLBACK_IN_USE: support_chat_live is on; switch it off first';
  end if;
  if to_regclass('public.support_chats') is not null then
    execute 'select exists (select 1 from public.support_chats)' into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: chats exist; a person decides what happens to them first'; end if;
  end if;
end $$;
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_support_chat_live()": "b0482f29dc984e3f5176158c597b91bf",
    "public.zella_support_luhn(text)": "8d7319404c16be0a93d9dc7d86405808",
    "public.zella_support_mask_cards(text)": "1c22837053acbd1c5eb9801a310cfb15",
    "public.zella_support_chat_rules(text,boolean)": "3b7469e4312ec3597f68c2a82f784ec3",
    "public.zella_support_reason_words(text)": "ed2de5b3e993ade5cf0e7a9aeff77b6d",
    "public.zella_support_chat_bind(uuid)": "64e97ee411254cb089a763a27a5881d7",
    "public.zella_support_chat_add(uuid,text,text,uuid,text,boolean,jsonb,boolean)": "7f21aece5d4eeb81a10ee5d478848772",
    "public.zella_support_chat_escalate_to(uuid,text)": "8f72fa0d921f23f6413e298eb556a227",
    "public.zella_support_message_json(public.support_chat_messages)": "61fbad2517dc9425b8cbe9cbadcd0ebc",
    "public.zella_support_chat_json(public.support_chats)": "9fbdf984d43a039ddbe951d92753bd1e",
    "public.zella_support_chat_view(uuid,boolean)": "ebd6de9408343be9a932db0d998b3bd5",
    "public.zella_support_chat_open(text)": "90f26b82d086cfc965b3f5131d991b9f",
    "public.zella_support_chat_mine()": "bbb78a2402a6ef7f7802fedd18075ffc",
    "public.zella_support_chat_send(text,text)": "63fc882e507c0e70e18dd7f67169bccb",
    "public.zella_support_chat_escalate(text)": "b2408ccd8a9e8668acf317cc6054b852",
    "public.zella_support_chat_close()": "462fc6f5b973f883e7301e120b8db221",
    "public.zella_support_chat_rate(uuid,text)": "5f8b03bf4943dafbc67e81519509ddf8",
    "public.zella_support_assistant_claim(uuid)": "c03a70faa4c063c76e91d8fcc6bd8ee9",
    "public.zella_support_assistant_report(uuid,uuid,jsonb)": "17777973d8b3db464782e62124b2bea6",
    "public.zella_support_admin_name(uuid)": "8123dae0ba61b8384672cfea79ac617d",
    "public.zella_support_chat_audit(public.support_chats,text,jsonb)": "6583556e0d0b2c10ed2c22cc7cc447d5",
    "public.zella_admin_support_chats(text,text,integer)": "c1a4502b4b06fe3993121fc22479d682",
    "public.zella_admin_support_chat_get(uuid)": "a86cdefc923016f81c005a40d0f65e62",
    "public.zella_admin_support_chat_join(uuid,boolean)": "190f0ec675262015915a3764490bc371",
    "public.zella_admin_support_chat_leave(uuid)": "67ff2dfd6b6ea2a051fe3970134f2f94",
    "public.zella_admin_support_chat_post(uuid,text,boolean)": "9b86b60937688970f357f6715a7ea1e9",
    "public.zella_admin_support_chat_close(uuid)": "e3253c36051271b79f26c4eb4b81aeff",
    "public.zella_admin_support_chat_context(uuid)": "7ffca3105ea109a47271a7d7554531f5",
    "public.zella_support_chat_sweep()": "a96c472b27f12e81067c190049a563dd"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;

-- the cron job, only when this file made it (Supabase refuses a delete from cron.job: cron.unschedule)
do $$
begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_support_chat' and signature = 'created: cron zella_support_chat_sweep')
     and exists (select 1 from cron.job where jobname = 'zella_support_chat_sweep') then
    perform cron.unschedule('zella_support_chat_sweep');
  end if;
end $$;

-- the realtime entries this file added
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then return; end if;
  foreach t in array array['support_chats', 'support_chat_messages'] loop
    if exists (select 1 from public.zella_function_archive where migration = 'zella_support_chat' and signature = 'created: realtime ' || t)
       and exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime drop table public.%I', t);
    end if;
  end loop;
end $$;

-- the functions (the person's and the team's first, then the helpers they call)
drop function if exists public.zella_support_chat_sweep();
drop function if exists public.zella_admin_support_chat_context(uuid);
drop function if exists public.zella_admin_support_chat_close(uuid);
drop function if exists public.zella_admin_support_chat_post(uuid, text, boolean);
drop function if exists public.zella_admin_support_chat_leave(uuid);
drop function if exists public.zella_admin_support_chat_join(uuid, boolean);
drop function if exists public.zella_admin_support_chat_get(uuid);
drop function if exists public.zella_admin_support_chats(text, text, integer);
drop function if exists public.zella_support_assistant_report(uuid, uuid, jsonb);
drop function if exists public.zella_support_assistant_claim(uuid);
drop function if exists public.zella_support_chat_rate(uuid, text);
drop function if exists public.zella_support_chat_close();
drop function if exists public.zella_support_chat_escalate(text);
drop function if exists public.zella_support_chat_send(text, text);
drop function if exists public.zella_support_chat_mine();
drop function if exists public.zella_support_chat_open(text);
drop function if exists public.zella_support_admin_name(uuid);
drop function if exists public.zella_support_chat_view(uuid, boolean);
drop function if exists public.zella_support_chat_escalate_to(uuid, text);
drop function if exists public.zella_support_chat_add(uuid, text, text, uuid, text, boolean, jsonb, boolean);
drop function if exists public.zella_support_chat_bind(uuid);
drop function if exists public.zella_support_reason_words(text);
drop function if exists public.zella_support_chat_rules(text, boolean);
drop function if exists public.zella_support_mask_cards(text);
drop function if exists public.zella_support_luhn(text);
drop function if exists public.zella_support_chat_live();
do $$
begin
  if to_regclass('public.support_chats') is not null then
    drop function if exists public.zella_support_chat_audit(public.support_chats, text, jsonb);
    drop function if exists public.zella_support_chat_json(public.support_chats);
  end if;
  if to_regclass('public.support_chat_messages') is not null then
    drop function if exists public.zella_support_message_json(public.support_chat_messages);
  end if;
end $$;

-- the tables (empty: checked above)
drop table if exists public.support_chat_messages;
drop table if exists public.support_chats;

-- the switch, only while off; the archive rows this file wrote
delete from public.platform_settings where key = 'support_chat_live' and value = 'false'::jsonb;
delete from public.zella_function_archive where migration = 'zella_support_chat';
commit;
