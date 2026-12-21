-- Zella Voice: the admin dashboard's Help assistant page (D-346, owner 21 Dec 2026: "admin dashboard can control that
-- bot knowledge and everything from admin dashboard"; the page's mock-ups approved the same day; ARCHITECTURE §10.22.12).
-- The page edits the help library and the assistant's settings through sql/zella_support_chat.sql's functions. This
-- file adds what the page needs beyond them:
--   1. zella_assistant_model_keys(): the AI model settings whose approved values the assistant may use. They are the
--      settings of the text workers that call the same AI provider's Messages API (call summaries, knowledge drafts,
--      review replies, spam answers); the voice settings name another provider's models or a provider, so they never
--      reach the assistant's model picker.
--   2. zella_admin_assistant_settings() and _save(jsonb), replaced: the model picker lists, and a save accepts, only the
--      approved values of those settings (before, any value of any AI model setting, a provider's name included).
--      Everything else is as it was: support.manage reads and saves; the model only by a Zella Voice owner; the
--      protected rules answer PROTECTED.
--   3. zella_admin_assistant_test_begin(text,text,text): the Test tab's server step, for the support-assistant function
--      called with the admin's own sign in. support.manage only. It hides card numbers in the question (the same rule
--      as the chat), checks its length, writes an audit row (support_assistant.test, the question's length and source,
--      never its words), and answers the question as masked, the model setting, and the articles: published only, or
--      published plus the drafts (a draft's words in place of the published ones). Nothing is stored as a chat; no
--      business, sign-up or person's data is read, so a test can't reach another business (D-344).
--   4. zella_admin_help_article_save(...), replaced (CodeAnt on #931): the title is checked like the words. A card
--      number (the chat's rule, D-347) or a key in the title is refused with BAD_ARTICLE, as in the words; the library
--      is public. Everything else is as it was.
-- Rules: NN-3 (nothing here turns a switch on), NN-9 (card numbers never kept or sent), TEN-2 (each function checks
-- its caller), AI-19 (no model is named or set here), DB-3 (version guards).
-- Replaces (archived in zella_function_archive, restored by the rollback): the two settings functions above and the
-- article save.
-- Version guard (DB-3): every function this file owns is absent or exactly this file's version; each replaced one is
-- the version it was written against or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed
-- only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_support_chat.sql (and sql/zella_ai_model_gate.sql's ai_model_choices).
-- Verify: tests/help_assistant_admin/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_help_assistant_admin_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare d text; f record;
  owned constant jsonb := '{
    "public.zella_assistant_model_keys()": "d98589e14178779b283225658fbc13c3",
    "public.zella_admin_assistant_test_begin(text,text,text)": "5588d6f730337baa284b533017a053dc"
  }';
  replaced constant jsonb := '{
    "public.zella_admin_assistant_settings()": ["dc0510861e02fa8fe981b138e2fcc899", "a12dc6a86f3ae3e0f1a6f24575406321"],
    "public.zella_admin_assistant_settings_save(jsonb)": ["0677030534784f11ae4983f4e4be1ee2", "a8d36c7ce7d7b8022d16dd851e5709c3"],
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": ["ebfa78da3790b70342163a98c3b72cc8", "d5d85980a39a7a9bfddc850b4168a5e8"]
  }';
begin
  foreach d in array array['public.zella_admin_can(text)', 'public.zella_setting(text,jsonb)', 'public.zella_platform_is_approver(uuid)',
      'public.zella_support_setting(text,jsonb)', 'public.zella_support_chat_live()', 'public.zella_support_mask_cards(text)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_support_chat.sql first)', d;
    end if;
  end loop;
  if to_regclass('public.help_articles') is null or to_regclass('public.ai_model_choices') is null or to_regclass('public.audit_logs') is null
     or to_regclass('public.zella_function_archive') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing (apply sql/zella_support_chat.sql first)';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if to_regprocedure(f.key) is null or not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'VERSION_MISMATCH: % is not the version this file replaces (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
    if md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 1 and not exists (select 1 from public.zella_function_archive z
         where z.migration = 'zella_help_assistant_admin' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.key;
    end if;
  end loop;
end $$;

-- 0. the replaced functions, kept as they were (only the version this file was written against)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_help_assistant_admin', s.sig, pg_get_functiondef(s.sig::regprocedure), md5(pg_get_functiondef(s.sig::regprocedure))
  from (select key as sig, value ->> 0 as want from jsonb_each('{
    "public.zella_admin_assistant_settings()": ["dc0510861e02fa8fe981b138e2fcc899"],
    "public.zella_admin_assistant_settings_save(jsonb)": ["0677030534784f11ae4983f4e4be1ee2"],
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": ["ebfa78da3790b70342163a98c3b72cc8"]
  }'::jsonb)) s
 where md5(pg_get_functiondef(s.sig::regprocedure)) = s.want
on conflict (migration, signature) do nothing;

-- 1. the model settings the assistant may take its model from (the same provider's Messages API)
create or replace function public.zella_assistant_model_keys() returns text[]
language sql immutable set search_path = '' as $$
  select array['call_intel_model', 'knowledge_ai_model', 'review_ai_model', 'spam_ai_model'];
$$;

-- 2. the Behavior tab: the settings, the protected rules, and the approved models the assistant may use
create or replace function public.zella_admin_assistant_settings() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    'greeting', public.zella_support_setting('support_chat_greeting', 'null'::jsonb), 'chips', public.zella_support_setting('support_chat_chips', '[]'::jsonb),
    'wait_text', public.zella_support_setting('support_chat_wait_text', 'null'::jsonb),
    'abuse_threshold', public.zella_support_setting('support_chat_abuse_threshold', '3'::jsonb),
    'max_misses', public.zella_support_setting('support_chat_max_misses', '2'::jsonb),
    'critical_rules', public.zella_support_setting('support_chat_critical_rules', '{}'::jsonb),
    'model', public.zella_support_setting('support_chat_ai_model', 'null'::jsonb),
    'models', coalesce((select jsonb_agg(v order by v) from (select distinct c.value as v from public.ai_model_choices c
                where c.setting_key = any (public.zella_assistant_model_keys())) m), '[]'::jsonb),
    'live', public.zella_support_chat_live(),
    'protected', '["Every assistant message is labeled AI", "Never shares anything about another business", "Card numbers are hidden and never kept", "Threats call the team at once", "Abusive messages get a polite answer and are flagged"]'::jsonb,
    'can_publish', coalesce(public.zella_platform_is_approver(auth.uid()), false));
end $$;

create or replace function public.zella_admin_assistant_settings_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare k text; v jsonb; v_key text; old jsonb;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if jsonb_typeof(p) <> 'object' then raise exception 'BAD_SETTING'; end if;
  for k, v in select key, value from jsonb_each(p) loop
    v_key := case k when 'greeting' then 'support_chat_greeting' when 'chips' then 'support_chat_chips' when 'wait_text' then 'support_chat_wait_text'
      when 'abuse_threshold' then 'support_chat_abuse_threshold' when 'max_misses' then 'support_chat_max_misses'
      when 'critical_rules' then 'support_chat_critical_rules' when 'model' then 'support_chat_ai_model' end;
    if v_key is null then raise exception 'PROTECTED: %', k; end if;   -- the protected rules and the switch are not settings
    if k in ('greeting', 'wait_text') and (jsonb_typeof(v) <> 'string' or length(btrim(v #>> '{}')) not between 1 and case when k = 'greeting' then 300 else 120 end) then raise exception 'BAD_SETTING: %', k; end if;
    if k = 'chips' and (jsonb_typeof(v) <> 'array' or jsonb_array_length(v) > 6
        or exists (select 1 from jsonb_array_elements(v) x where jsonb_typeof(x) <> 'string' or length(btrim(x #>> '{}')) not between 1 and 60)) then raise exception 'BAD_SETTING: chips'; end if;
    if k = 'abuse_threshold' and (jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 1 and 10) then raise exception 'BAD_SETTING: abuse_threshold'; end if;
    if k = 'max_misses' and (jsonb_typeof(v) <> 'number' or (v #>> '{}')::numeric not between 1 and 5) then raise exception 'BAD_SETTING: max_misses'; end if;
    if k = 'critical_rules' and (jsonb_typeof(v) <> 'object' or exists (select 1 from jsonb_each(v) e
        where e.key not in ('billing', 'upset', 'service', 'repeated_error') or jsonb_typeof(e.value) <> 'boolean')) then raise exception 'BAD_SETTING: critical_rules'; end if;
    if k = 'model' then
      if not coalesce(public.zella_platform_is_approver(auth.uid()), false) then raise exception 'OWNER_ONLY'; end if;
      if jsonb_typeof(v) <> 'string' or not exists (select 1 from public.ai_model_choices c
          where c.value = v #>> '{}' and c.setting_key = any (public.zella_assistant_model_keys())) then raise exception 'BAD_SETTING: model'; end if;
    end if;
    select value into old from public.platform_settings where key = v_key;
    insert into public.platform_settings (key, value) values (v_key, v) on conflict (key) do update set value = excluded.value;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (null, auth.uid(), 'support_assistant.setting', 'platform_setting', null, jsonb_build_object('key', v_key, 'value', old), jsonb_build_object('key', v_key, 'value', v));
  end loop;
  return public.zella_admin_assistant_settings();
end $$;

-- 3. the Test tab: the question as masked, the model setting and the articles; audited, never a chat
create or replace function public.zella_admin_assistant_test_begin(p_question text, p_source text default 'published', p_step text default null)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_mask jsonb; v_q text; v_source text := coalesce(p_source, 'published');
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if v_source not in ('published', 'draft') then raise exception 'BAD_TEST'; end if;
  if p_step is not null and p_step not in ('account', 'consent', 'business', 'teach', 'voice', 'plan', 'review', 'pay', 'setup', 'waiting') then
    raise exception 'BAD_TEST';
  end if;
  v_mask := public.zella_support_mask_cards(coalesce(p_question, ''));
  v_q := btrim(v_mask ->> 'text');
  if length(v_q) not between 1 and 500 then raise exception 'BAD_TEST'; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, auth.uid(), 'support_assistant.test', 'help_assistant', null, null,
          jsonb_build_object('source', v_source, 'step', p_step, 'length', length(v_q), 'card_masked', (v_mask ->> 'masked')::boolean));
  return jsonb_build_object(
    'question', v_q, 'card_masked', (v_mask ->> 'masked')::boolean, 'source', v_source, 'step', p_step,
    'model', nullif(btrim(coalesce(public.zella_setting('support_chat_ai_model', 'null'::jsonb) #>> '{}', '')), ''),
    'articles', coalesce((select jsonb_agg(jsonb_build_object('slug', a.slug, 'topic', a.topic, 'audience', a.audience, 'title', a.title,
        'body', a.body, 'state', a.state) order by a.topic, a.slug)
      from (select h.slug, h.topic, h.audience,
                   case when v_source = 'draft' then coalesce(h.draft_title, h.title) else h.title end as title,
                   case when v_source = 'draft' then coalesce(h.draft_body, h.body) else h.body end as body,
                   case when v_source = 'draft' and (h.draft_body is not null or h.draft_title is not null or h.status = 'draft') then 'draft' else 'published' end as state
              from public.help_articles h
             where (h.status = 'published' or (v_source = 'draft' and h.status = 'draft'))) a
     where a.title is not null and a.body is not null), '[]'::jsonb));
end $$;

-- grants: the page's functions for signed in people (each checks the caller); the key list for everyone in the server
-- 4. an article's draft: the title is checked for a card number or a key like the words (the library is public)
create or replace function public.zella_admin_help_article_save(p_id uuid, p_slug text, p_topic text, p_audience text, p_title text, p_body text,
  p_source_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.help_articles; v_title text := btrim(coalesce(p_title, '')); v_body text := btrim(coalesce(p_body, ''));
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_title) not between 1 and 120 or length(v_body) not between 1 and 20000 then raise exception 'BAD_ARTICLE'; end if;
  if coalesce(p_audience, 'everyone') not in ('everyone', 'signup', 'business') or coalesce(p_topic, '') !~ '^[a-z][a-z_]{1,30}$' then raise exception 'BAD_ARTICLE'; end if;
  -- the library is public: a card number or a key never goes in, in the title or the words (NN-9, SEC-4)
  if (public.zella_support_mask_cards(v_title) ->> 'masked')::boolean or (public.zella_support_mask_cards(v_body) ->> 'masked')::boolean
     or v_title ~ '(sk|rk|pk)_(live|test)_[A-Za-z0-9]|whsec_[A-Za-z0-9]' or v_body ~ '(sk|rk|pk)_(live|test)_[A-Za-z0-9]|whsec_[A-Za-z0-9]' then
    raise exception 'BAD_ARTICLE';
  end if;
  if p_id is null then
    if coalesce(p_slug, '') !~ '^[a-z0-9][a-z0-9-]{1,60}$' then raise exception 'BAD_ARTICLE'; end if;
    if exists (select 1 from public.help_articles where slug = p_slug) then raise exception 'SLUG_TAKEN'; end if;
    insert into public.help_articles (slug, topic, audience, status, draft_title, draft_body, source_note, updated_by)
    values (p_slug, p_topic, coalesce(p_audience, 'everyone'), 'draft', v_title, v_body, left(p_source_note, 300), auth.uid()) returning * into h;
  else
    update public.help_articles set topic = p_topic, audience = coalesce(p_audience, audience), draft_title = v_title, draft_body = v_body,
      source_note = coalesce(left(p_source_note, 300), source_note), updated_by = auth.uid(), updated_at = now(),
      status = case when status = 'archived' then 'draft' else status end
     where id = p_id returning * into h;
    if h.id is null then raise exception 'NOT_FOUND'; end if;
  end if;
  perform public.zella_help_article_log(h, 'draft_saved');
  return public.zella_admin_help_article_get(h.id);
end $$;

revoke all on function public.zella_assistant_model_keys() from public, anon, authenticated;
grant execute on function public.zella_assistant_model_keys() to authenticated, service_role;
revoke all on function public.zella_admin_assistant_test_begin(text,text,text) from public, anon;
grant execute on function public.zella_admin_assistant_test_begin(text,text,text) to authenticated, service_role;
revoke all on function public.zella_admin_assistant_settings() from public, anon;
grant execute on function public.zella_admin_assistant_settings() to authenticated, service_role;
revoke all on function public.zella_admin_assistant_settings_save(jsonb) from public, anon;
grant execute on function public.zella_admin_assistant_settings_save(jsonb) to authenticated, service_role;

-- the end state: every owned and replaced function is this file's version
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_assistant_model_keys()": "d98589e14178779b283225658fbc13c3",
    "public.zella_admin_assistant_test_begin(text,text,text)": "5588d6f730337baa284b533017a053dc",
    "public.zella_admin_assistant_settings()": "a12dc6a86f3ae3e0f1a6f24575406321",
    "public.zella_admin_assistant_settings_save(jsonb)": "a8d36c7ce7d7b8022d16dd851e5709c3",
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": "d5d85980a39a7a9bfddc850b4168a5e8"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
end $$;
commit;
