-- Zella Voice: the Zella Voice Help chat (D-341, D-342; ARCHITECTURE §10.22). A message icon on every sign-up step opens
-- a chat with the Zella Voice assistant (an AI, always labeled so). The team is offered only when the business asks for
-- a person, and is called in at once when the issue is critical; a Zella Voice owner or support person then joins from
-- Support, Live chat, with everything about the business beside the chat. Rules NN-3 (the live switch
-- support_chat_live, off), NN-9 (card numbers are never kept: masked before anything is stored), TEN-2 (every read and
-- write goes through these functions or row security scoped to the caller), AI-19 (the model is the setting
-- support_chat_ai_model; this file sets none), DB-3 (version guards).
-- Purpose, in order:
--   1. Two tables: support_chats (one per conversation, tied to its person and, when there is one, their sign-up
--      application and draft business) and support_chat_messages (customer, assistant, team and system messages;
--      internal notes only the team reads). Row security: a person reads only their own chats and never a note; an
--      admin with support.manage reads every chat (for the live list). Nobody writes the tables directly.
--   2. The person's functions (signed in, while support_chat_live is on): open, mine, send, escalate (asked for a
--      person, or a step failing again and again), close and rate. Send masks card numbers (13 to 19 digits that pass
--      the Luhn check) before the text is stored and then applies the rules: a card number, a billing problem, a
--      security worry or an upset business (and, for a live business, Ava or calls failing) call the team at once; a
--      request for a person gets the "Connect me to the Zella Voice team" button; anything else is for the assistant.
--   3. The assistant's two server only functions, for the support-assistant edge function: claim (the person's open
--      chat, its last messages and their own sign-up step and status; a lease of 60 seconds) and report (a reply, an
--      unsure answer, a handover or a failure). Two unsure or failed answers call the team. Once the team is called
--      or a person joined, the assistant is silent: a late report is dropped.
--   4. The team's functions (support.manage): the list (critical first, then the longest wait), one chat with its
--      notes, join (one person at a time; take over says so), leave, post (a reply or an internal note), close, and
--      the business panel beside the chat (each section behind its own permission; phone numbers by their last 4
--      digits, calls as counts, no customer of the business).
--   5. The alert: a chat waiting for a person is a platform alert (support_chat_waiting): urgent when critical, a heads
--      up when the business asked; it resolves when someone joins or the chat closes.
--   6. The sweep (pg_cron, hourly): a chat with only the assistant closes after 24 quiet hours, one waiting for or with
--      the team after 7 quiet days; a closed chat is deleted after a year. A removed sign-up removes its chats.
-- What it adds: the two tables, their policies and grants, the setting support_chat_live (false), the cron job
-- zella_support_chat_sweep, the realtime publication entries when the publication exists, and the functions listed in
-- "owned" below. It replaces nothing.
-- Version guard (DB-3): every function this file owns is absent or exactly this file's version; otherwise
-- VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql and zella_signup_approval.sql (zella_signup_mask_email).
-- Verify: tests/support_chat/run.sh (isolated database only). Rollback: sql/rollback/zella_support_chat_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4); nothing here turns a switch on.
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
    "public.zella_support_chat_live()": "b0482f29dc984e3f5176158c597b91bf",
    "public.zella_support_luhn(text)": "8d7319404c16be0a93d9dc7d86405808",
    "public.zella_support_mask_cards(text)": "1f7f152f7ea28189c6f1ea85e7e0476f",
    "public.zella_support_chat_rules(text,boolean,jsonb)": "e96a462430aa30b32a520f188221f843",
    "public.zella_support_reason_words(text)": "d6f6b03db799a159a72d8f09561e7902",
    "public.zella_support_chat_bind(uuid)": "64e97ee411254cb089a763a27a5881d7",
    "public.zella_support_chat_add(uuid,text,text,uuid,text,boolean,jsonb,boolean)": "7f21aece5d4eeb81a10ee5d478848772",
    "public.zella_support_chat_escalate_to(uuid,text)": "3b24a75b3bb7668beb82770b3870bda7",
    "public.zella_support_message_json(public.support_chat_messages)": "06281ef45f4a6e2d29d18ca0535746b9",
    "public.zella_support_chat_json(public.support_chats)": "9fbdf984d43a039ddbe951d92753bd1e",
    "public.zella_support_chat_view(uuid,boolean)": "ebd6de9408343be9a932db0d998b3bd5",
    "public.zella_support_chat_open(text)": "784ed4b0ec79a29964a2d50e2ca89dc3",
    "public.zella_support_chat_mine()": "16478059341156a6c8627e9b551ee3bf",
    "public.zella_support_chat_send(text,text)": "2650a5528199406a08967b78ae4a7bc5",
    "public.zella_support_chat_escalate(text)": "bd56cb950893b2d9b19d34b2bbe32fcd",
    "public.zella_support_chat_close()": "462fc6f5b973f883e7301e120b8db221",
    "public.zella_support_chat_rate(uuid,text)": "5f8b03bf4943dafbc67e81519509ddf8",
    "public.zella_support_assistant_claim(uuid)": "a46c1c31bd54cef204f79c1e0512fe30",
    "public.zella_support_assistant_report(uuid,uuid,jsonb)": "c8ab7130d460c07a96126e577f4c298b",
    "public.zella_support_admin_name(uuid)": "8123dae0ba61b8384672cfea79ac617d",
    "public.zella_support_chat_audit(public.support_chats,text,jsonb)": "6583556e0d0b2c10ed2c22cc7cc447d5",
    "public.zella_admin_support_chats(text,text,integer)": "c1a4502b4b06fe3993121fc22479d682",
    "public.zella_admin_support_chat_get(uuid)": "a86cdefc923016f81c005a40d0f65e62",
    "public.zella_admin_support_chat_join(uuid,boolean)": "190f0ec675262015915a3764490bc371",
    "public.zella_admin_support_chat_leave(uuid)": "67ff2dfd6b6ea2a051fe3970134f2f94",
    "public.zella_admin_support_chat_post(uuid,text,boolean)": "9b86b60937688970f357f6715a7ea1e9",
    "public.zella_admin_support_chat_close(uuid)": "e3253c36051271b79f26c4eb4b81aeff",
    "public.zella_admin_support_chat_context(uuid)": "7ffca3105ea109a47271a7d7554531f5",
    "public.zella_support_setting(text,jsonb)": "cf7de75a05f76058323e5430bd9f82c1",
    "public.zella_support_wait()": "1050f90f5393d480d3a2d6300eee05e2",
    "public.zella_support_chat_abuse(text)": "010e24677d585f4df1d1c32c67fb21ea",
    "public.zella_support_chat_abuse_handle(uuid,uuid,text)": "d4a94b5fcedc8dcd539f48ac53b7023c",
    "public.zella_help_article_json(public.help_articles,boolean)": "b87419a2b21af85c7463de91e6da11b1",
    "public.zella_help_article_log(public.help_articles,text)": "cfd1ece32ecaae708f5d53e870c7a4a9",
    "public.zella_admin_help_articles(text,text,text)": "41dfd341a34ee9923775b351022bd220",
    "public.zella_admin_help_article_get(uuid)": "33888844dc7e8ac81ea82a98d73eb746",
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": "ebfa78da3790b70342163a98c3b72cc8",
    "public.zella_admin_help_article_publish(uuid)": "79075e9dc12894c6b5faf2709dc2992e",
    "public.zella_admin_help_article_archive(uuid)": "a7736ebb326226a3ded699f2241b7436",
    "public.zella_admin_help_article_restore(uuid,uuid)": "1d22c1726eac3902421e93f85dfb9017",
    "public.zella_help_seed_article(text,text,text,text,text,text)": "7ae71735fb8b91bc12e3c523fafea793",
    "public.zella_admin_assistant_settings()": "dc0510861e02fa8fe981b138e2fcc899",
    "public.zella_admin_assistant_settings_save(jsonb)": "0677030534784f11ae4983f4e4be1ee2",
    "public.zella_support_chat_sweep()": "a96c472b27f12e81067c190049a563dd"
  }';
begin
  foreach d in array array['public.zella_admin_can(text)', 'public.zella_setting(text,jsonb)', 'public.zella_signup_open_states()',
      'public.zella_signup_mask_email(text)', 'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)',
      'public.zella_resolve_platform_alerts(text,uuid,text,text)', 'public.zella_platform_is_approver(uuid)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply the sign-up files first)', d;
    end if;
  end loop;
  if to_regclass('public.signup_applications') is null or to_regclass('public.businesses') is null or to_regclass('public.platform_alerts') is null
     or to_regclass('public.audit_logs') is null or to_regclass('public.zella_function_archive') is null or to_regclass('public.platform_settings') is null
     or to_regclass('public.ai_model_choices') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing (apply sql/zella_self_signup.sql first)';
  end if;
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  -- the tables come only with this file's functions (a half applied state is refused)
  if to_regclass('public.support_chats') is not null and to_regprocedure('public.zella_support_chat_sweep()') is null then
    raise exception 'VERSION_MISMATCH: public.support_chats exists before this file';
  end if;
end $$;

-- 1. the tables ------------------------------------------------------------------------------------------------------
create table if not exists public.support_chats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  application_id uuid references public.signup_applications (id) on delete cascade,   -- a removed sign-up removes its chats
  business_id uuid references public.businesses (id) on delete cascade,
  surface text not null default 'signup' check (surface in ('signup', 'crm')),
  status text not null default 'assistant' check (status in ('assistant', 'waiting', 'team', 'closed')),
  step text check (step is null or step ~ '^[a-z_]{2,20}$'),
  escalation_reason text check (escalation_reason is null or escalation_reason in ('asked_for_person', 'abusive_language', 'critical_billing',
    'critical_repeated_error', 'critical_service', 'critical_upset', 'critical_security', 'critical_threat', 'cannot_answer')),
  critical boolean not null default false,
  escalated_at timestamptz,
  assigned_to uuid references auth.users (id) on delete set null,
  assigned_name text check (assigned_name is null or length(assigned_name) <= 80),
  joined_at timestamptz,
  closed_at timestamptz,
  closed_by text check (closed_by is null or closed_by in ('customer', 'team', 'system')),
  rating text check (rating is null or rating in ('up', 'down')),
  rated_at timestamptz,
  unsure_count integer not null default 0 check (unsure_count >= 0),
  abuse_count integer not null default 0 check (abuse_count >= 0),   -- abusive messages in this chat (D-345)
  answered_seq bigint not null default 0,          -- the last customer message the assistant answered
  claim_token uuid,                                -- the assistant's lease (server only)
  claimed_at timestamptz,
  claimed_seq bigint,
  last_customer_at timestamptz,
  last_message_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (id, business_id),
  check ((status = 'closed') = (closed_at is not null)),
  check (status <> 'team' or assigned_to is not null or assigned_name is not null)
);
comment on table public.support_chats is
  'Zella Voice Help chat: one row per conversation between a signed in person (a sign-up applicant, later a business) and the Zella Voice assistant and team; written only by the zella_support_ and zella_admin_support_ functions (ARCHITECTURE §10.22, sql/zella_support_chat.sql)';
-- one open chat per person
create unique index if not exists support_chats_one_open on public.support_chats (user_id) where status <> 'closed';
create index if not exists support_chats_queue on public.support_chats (status, critical desc, escalated_at) where status <> 'closed';
create index if not exists support_chats_closed on public.support_chats (closed_at) where status = 'closed';
create index if not exists support_chats_application on public.support_chats (application_id) where application_id is not null;
create index if not exists support_chats_business on public.support_chats (business_id, created_at desc) where business_id is not null;
create index if not exists support_chats_user on public.support_chats (user_id, created_at desc);

create table if not exists public.support_chat_messages (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  chat_id uuid not null,
  business_id uuid,
  sender_kind text not null check (sender_kind in ('customer', 'assistant', 'team', 'system')),
  internal boolean not null default false,
  body text not null check (length(body) between 1 and 4000),
  author_id uuid references auth.users (id) on delete set null,
  author_name text check (author_name is null or length(author_name) <= 80),
  actions jsonb not null default '[]'::jsonb check (jsonb_typeof(actions) = 'array' and pg_column_size(actions) <= 2048),
  card_masked boolean not null default false,
  flag text check (flag is null or flag in ('abusive', 'threat')),   -- kept in the record (D-345)
  created_at timestamptz not null default now(),
  foreign key (chat_id) references public.support_chats (id) on delete cascade,
  -- a message's business is always its chat's (TEN-2, REQ-DB-ISO-05)
  foreign key (chat_id, business_id) references public.support_chats (id, business_id) on update cascade on delete cascade,
  check (not internal or sender_kind = 'team')
);
comment on table public.support_chat_messages is
  'Zella Voice Help chat messages: the person''s, the assistant''s (AI), the team''s and system lines, plus internal team notes the person never reads; card numbers are masked before a row is written (ARCHITECTURE §10.22, sql/zella_support_chat.sql)';
create unique index if not exists support_chat_messages_seq on public.support_chat_messages (seq);
create index if not exists support_chat_messages_chat on public.support_chat_messages (chat_id, seq);

alter table public.support_chats enable row level security;
alter table public.support_chat_messages enable row level security;
revoke all on public.support_chats, public.support_chat_messages from anon, authenticated;
drop policy if exists support_chats_read on public.support_chats;
create policy support_chats_read on public.support_chats for select to authenticated
  using (user_id = (select auth.uid()) or (select public.zella_admin_can('support.manage')));
drop policy if exists support_chat_messages_read on public.support_chat_messages;
create policy support_chat_messages_read on public.support_chat_messages for select to authenticated
  using ((not internal and exists (select 1 from public.support_chats c where c.id = chat_id and c.user_id = (select auth.uid())))
         or (select public.zella_admin_can('support.manage')));
-- the columns a screen may read (the live updates; user_id for the messages' policy, a person's own row only); the
-- assistant's lease and the team member's id stay server side
grant select (id, user_id, surface, status, step, escalation_reason, critical, escalated_at, assigned_name, joined_at, closed_at, rating,
  last_message_at, created_at) on public.support_chats to authenticated;
grant select (id, seq, chat_id, sender_kind, internal, body, author_name, actions, card_masked, flag, created_at)
  on public.support_chat_messages to authenticated;

-- 2. the switch: off (NN-3; the owner turns it on) ---------------------------------------------------------------------
insert into public.platform_settings (key, value) values ('support_chat_live', 'false'::jsonb) on conflict (key) do nothing;

-- 2a. the assistant's settings the admin dashboard controls (D-346), with their defaults. The model
-- (support_chat_ai_model) has no default (AI-19). What is protected is not a setting at all: the "AI" label, the
-- no-other-business rule, card numbers hidden, threats and abuse handled (D-344, D-345).
insert into public.platform_settings (key, value) values
  ('support_chat_greeting', '"Hi, I''m the Zella Voice assistant. Ask me anything about Zella Voice."'::jsonb),
  ('support_chat_chips', '["What does Ava do?", "Which plan fits me?", "Why is my card held?", "I''m stuck on this step"]'::jsonb),
  ('support_chat_wait_text', '"Usually 5 to 10 minutes."'::jsonb),
  ('support_chat_abuse_threshold', '3'::jsonb),
  ('support_chat_max_misses', '2'::jsonb),
  ('support_chat_critical_rules', '{"billing": true, "upset": true, "service": true, "repeated_error": true}'::jsonb)
on conflict (key) do nothing;

-- 2b. the help library the assistant answers from (D-343, D-346): written for businesses, published by a Zella Voice
-- owner. The assistant reads only the published words (title, body); a draft waits in draft_title and draft_body.
create table if not exists public.help_articles (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9][a-z0-9-]{1,60}$'),
  topic text not null check (topic ~ '^[a-z][a-z_]{1,30}$'),
  audience text not null default 'everyone' check (audience in ('everyone', 'signup', 'business')),
  status text not null default 'draft' check (status in ('draft', 'published', 'archived')),
  title text check (title is null or length(title) between 1 and 120),
  body text check (body is null or length(body) between 1 and 20000),
  draft_title text check (draft_title is null or length(draft_title) between 1 and 120),
  draft_body text check (draft_body is null or length(draft_body) between 1 and 20000),
  source_note text check (source_note is null or length(source_note) <= 300),
  version integer not null default 0 check (version >= 0),
  published_at timestamptz,
  published_by uuid references auth.users (id) on delete set null,
  updated_by uuid references auth.users (id) on delete set null,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  check (status <> 'published' or (title is not null and body is not null))
);
comment on table public.help_articles is
  'The Zella Voice Help library (ARCHITECTURE §10.22.7, D-343, D-346): public articles for businesses the assistant answers from; published by a Zella Voice owner; written only by the zella_admin_help_ functions';
create index if not exists help_articles_topic on public.help_articles (topic, status);
create table if not exists public.help_article_versions (
  id uuid primary key default gen_random_uuid(),
  article_id uuid not null references public.help_articles (id) on delete cascade,
  version integer not null,
  action text not null check (action in ('draft_saved', 'published', 'archived', 'restored', 'seeded')),
  topic text not null, audience text not null, title text, body text,
  changed_by uuid references auth.users (id) on delete set null,
  changed_at timestamptz not null default now()
);
comment on table public.help_article_versions is
  'Every change to a help article (D-346): who, when, what it said; Restore copies a version back into the draft';
create index if not exists help_article_versions_article on public.help_article_versions (article_id, changed_at desc);
alter table public.help_articles enable row level security;
alter table public.help_article_versions enable row level security;
revoke all on public.help_articles, public.help_article_versions from anon, authenticated;

-- 3. small helpers ---------------------------------------------------------------------------------------------------
create or replace function public.zella_support_chat_live() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.zella_setting('support_chat_live', 'false'::jsonb) = 'true'::jsonb, false)
$$;

-- one of the assistant's settings (D-346), or its default
create or replace function public.zella_support_setting(p_key text, p_default jsonb) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(public.zella_setting(p_key, p_default), p_default)
$$;

-- the wait line shown when the team is called ("Usually 5 to 10 minutes.")
create or replace function public.zella_support_wait() returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(btrim(public.zella_support_setting('support_chat_wait_text', '"Usually 5 to 10 minutes."'::jsonb) #>> '{}'), ''), 'Usually 5 to 10 minutes.')
$$;

-- the Luhn check of a run of digits
create or replace function public.zella_support_luhn(p text) returns boolean
language plpgsql immutable set search_path = '' as $$
declare s integer := 0; d integer; i integer; n integer := length(p); alt boolean := false;
begin
  if p is null or p !~ '^[0-9]{13,19}$' then return false; end if;
  for i in reverse n..1 loop
    d := substr(p, i, 1)::integer;
    if alt then d := d * 2; if d > 9 then d := d - 9; end if; end if;
    s := s + d; alt := not alt;
  end loop;
  return s % 10 = 0;
end $$;

-- card numbers (NN-9; CodeAnt on #930; only real card numbers, owner D-347): a run of digits may have one space, dash
-- or dot between digits. A run is hidden whole as "[card number hidden]" (nothing of it is kept) and counts as a card
-- shared when: 13 to 19 digits and the whole run passes the Luhn check, or a 15 or 16 digit stretch inside it starting
-- with 3, 4, 5 or 6 does (a card glued to a few more digits); 20 or more digits and a 13 to 19 digit stretch inside it
-- starting with 3, 4, 5 or 6 passes (a card with digits after it). Anything else stays: order numbers that fail the
-- check, phone numbers, shorter numbers. The text is rebuilt left to right, one run at a time, so a run repeated inside
-- a longer one can't leave part of it. The same rule as support-assistant/logic.ts. { text, masked }
create or replace function public.zella_support_mask_cards(p text) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare v_rest text := coalesce(p, ''); v_out text := ''; m text; d text; v_at integer; n integer; i integer; w integer;
  v_card boolean; v_found boolean := false;
begin
  loop
    m := (regexp_match(v_rest, '[0-9](?:[ .-]?[0-9])*'))[1];
    exit when m is null;
    v_at := strpos(v_rest, m);
    d := regexp_replace(m, '[^0-9]', '', 'g'); n := length(d);
    v_card := false;
    if n between 13 and 19 then
      v_card := public.zella_support_luhn(d);
      foreach w in array array[15, 16] loop
        exit when v_card;
        for i in 1 .. n - w + 1 loop
          if substr(d, i, 1) in ('3', '4', '5', '6') and public.zella_support_luhn(substr(d, i, w)) then v_card := true; exit; end if;
        end loop;
      end loop;
    elsif n >= 20 then
      for w in 13 .. 19 loop
        exit when v_card;
        for i in 1 .. n - w + 1 loop
          if substr(d, i, 1) in ('3', '4', '5', '6') and public.zella_support_luhn(substr(d, i, w)) then v_card := true; exit; end if;
        end loop;
      end loop;
    end if;
    v_out := v_out || left(v_rest, v_at - 1) || case when v_card then '[card number hidden]' else m end;
    v_rest := substr(v_rest, v_at + length(m));
    v_found := v_found or v_card;
  end loop;
  return jsonb_build_object('text', v_out || v_rest, 'masked', v_found);
end $$;

-- The rules that never wait for the assistant (D-341). Answers a reason, 'person', or null. p_on: the owner's toggles
-- (support_chat_critical_rules: billing, upset, service); security is always on (protected).
--   critical_billing   a double or unknown charge, a refund or dispute
--   critical_security  someone else in the account, a stolen or leaked password
--   critical_upset     cancelling, or plainly angry
--   critical_service   a live business: Ava or calls not working
--   person             asks for a real person (offered the button; not called at once)
create or replace function public.zella_support_chat_rules(p text, p_live boolean, p_on jsonb default '{}'::jsonb) returns text
language plpgsql immutable set search_path = '' as $$
declare t text := lower(coalesce(p, '')); v_on jsonb := coalesce(p_on, '{}'::jsonb);
begin
  if coalesce((v_on ->> 'billing')::boolean, true) and t ~ '(charged (me )?(twice|two times|double|more than once|again)|double[ -]?charg|two charges|duplicate charge|(do ?n.?t|do not|did ?n.?t|did not) recogni[sz]e (this|the|that|a) charge|unrecogni[sz]ed charge|unknown charge|unauthori[sz]ed (charge|payment)|(did ?n.?t|did not|never) authori[sz]e|charge ?back|dispute|refund me|(want|need|get) (a |my )?refund|money back|stole my money)' then
    return 'critical_billing';
  end if;
  if t ~ '(hack(ed|er|ing)?|someone (else )?(has |is )?(logged|signed|got|getting) (in|into)|not me who|(account|password) (was |got |has been |is )?(stolen|compromised|leaked)|phish|identity theft)' then
    return 'critical_security';
  end if;
  if coalesce((v_on ->> 'upset')::boolean, true) and t ~ '(cancel (my|the|this) (account|subscription|plan|service|signup)|i.?m cancell?ing|want to cancel|worst|ridiculous|unacceptable|terrible|horrible|furious|lawyer|attorney|sue you|scam|fraud|rip ?off|waste of (my )?(time|money))' then
    return 'critical_upset';
  end if;
  if p_live and coalesce((v_on ->> 'service')::boolean, true) and t ~ '((ava|receptionist|assistant|phone|line) (is )?(not|is ?n.?t|stopped|won.?t|does ?n.?t|did ?n.?t) (answer|pick|work|ring)|calls? (are |is )?(failing|dropping|not (coming|going) through)|(not|no longer|stopped) (getting|receiving) (any )?calls|phone (is )?down)' then
    return 'critical_service';
  end if;
  if t ~ '((real|actual|live) (person|human|agent|people)|talk (to|with) (a |an )?(person|human|agent|someone|somebody)|speak (to|with) (a |an )?(person|human|agent|someone|somebody)|human (please|agent)|(support|service) (rep|agent|person)|your team)' then
    return 'person';
  end if;
  return null;
end $$;

-- Abusive messages (D-345, protected): 'threat' (harm to a person or place: always urgent) or 'abusive' (insults, slurs,
-- harassment), else null. The model's own reading adds what these words miss (zella_support_assistant_report).
create or replace function public.zella_support_chat_abuse(p text) returns text
language plpgsql immutable set search_path = '' as $$
declare t text := lower(coalesce(p, ''));
begin
  if t ~ '(i.?(ll| will|m going to|am going to|''m gonna|m gonna) (kill|hurt|shoot|stab|beat|find) (you|u|your|everyone)|i know where you (live|work)|(bomb|burn down|shoot up) (your|the) (office|building|place)|you.?(ll| will) (regret|pay for) this|watch your back)' then
    return 'threat';
  end if;
  if t ~ '(f+u+c+k+ ?(you|u|off|this|ing)|\mfuck|\mshit|\mbitch|\mbastard|\masshole|\mcunt|\mdickhead|\mmoron|\midiots?\M|\mstupid (bot|ai|people|company)|\mretard|shut (the f.*)?up|you (suck|are useless|are worthless|are garbage)|go to hell|screw you|piece of (shit|crap|garbage))' then
    return 'abusive';
  end if;
  return null;
end $$;

-- what a reason is called on the admin's screens and in the alert
create or replace function public.zella_support_reason_words(p text) returns text
language sql immutable set search_path = '' as $$
  select case p when 'asked_for_person' then 'Asked for a person' when 'critical_billing' then 'Critical: billing'
    when 'critical_repeated_error' then 'Critical: repeated error' when 'critical_service' then 'Critical: Ava or calls'
    when 'critical_upset' then 'Critical: upset' when 'critical_security' then 'Critical: security'
    when 'cannot_answer' then 'Critical: the assistant could not answer' when 'critical_threat' then 'Critical: threat'
    when 'abusive_language' then 'Abusive language' end
$$;

-- ties a chat to its person's open sign-up application and draft business (they appear as the sign-up goes on); the
-- messages follow the chat's business through the composite key
create or replace function public.zella_support_chat_bind(p_chat uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; a public.signup_applications;
begin
  select * into c from public.support_chats where id = p_chat for update;
  if c.id is null or c.status = 'closed' then return; end if;
  select * into a from public.signup_applications where user_id = c.user_id
   order by (status = any (public.zella_signup_open_states())) desc, started_at desc limit 1;
  if a.id is null then return; end if;
  if c.application_id is distinct from a.id or (a.business_id is not null and c.business_id is distinct from a.business_id) then
    update public.support_chats set application_id = a.id, business_id = coalesce(a.business_id, business_id) where id = c.id;
    update public.support_chat_messages set business_id = coalesce(a.business_id, c.business_id)
     where chat_id = c.id and business_id is distinct from coalesce(a.business_id, c.business_id);
  end if;
end $$;

-- one message, written only here
create or replace function public.zella_support_chat_add(p_chat uuid, p_kind text, p_body text, p_author uuid, p_author_name text,
  p_internal boolean, p_actions jsonb, p_masked boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_business uuid;
begin
  select business_id into v_business from public.support_chats where id = p_chat;
  insert into public.support_chat_messages (chat_id, business_id, sender_kind, internal, body, author_id, author_name, actions, card_masked)
  values (p_chat, v_business, p_kind, coalesce(p_internal, false), left(p_body, 4000), p_author, p_author_name,
          coalesce(p_actions, '[]'::jsonb), coalesce(p_masked, false))
  returning id into v_id;
  if not coalesce(p_internal, false) then
    update public.support_chats set last_message_at = now(),
      last_customer_at = case when p_kind = 'customer' then now() else last_customer_at end where id = p_chat;
  end if;
  return v_id;
end $$;

-- the team is called: the chat waits for a person, the person is told, the owners are alerted (urgent when critical).
-- A chat a person already joined, or a closed one, is left as it is; a waiting chat moves up to critical when needed.
create or replace function public.zella_support_chat_escalate_to(p_chat uuid, p_reason text) returns boolean
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_critical boolean := p_reason not in ('asked_for_person', 'abusive_language'); v_name text;
begin
  select * into c from public.support_chats where id = p_chat for update;
  if c.id is null or c.status in ('team', 'closed') then return false; end if;
  if c.status = 'waiting' and (c.critical or not v_critical) then return false; end if;
  -- moving up to critical: the heads up is replaced by an urgent alert
  if c.status = 'waiting' then
    perform public.zella_resolve_platform_alerts('support_chat_waiting', null, c.id::text, 'Moved up to critical');
  end if;
  update public.support_chats set status = 'waiting', escalation_reason = p_reason, critical = v_critical,
    escalated_at = coalesce(escalated_at, now()), claim_token = null, claimed_at = null, claimed_seq = null where id = c.id;
  if c.status = 'assistant' then
    perform public.zella_support_chat_add(c.id, 'system', 'Connecting you to the Zella Voice team', null, null, false, '[]'::jsonb, false);
  end if;
  select b.name into v_name from public.businesses b where b.id = c.business_id;
  perform public.zella_platform_alert('support_chat_waiting',
    case when v_critical then 'A business needs our team in chat' else 'A business asked for a person in chat' end,
    coalesce(v_name, 'A new signup, not named yet') || '. ' || public.zella_support_reason_words(p_reason) || '.',
    case when v_critical then 'urgent' else 'warning' end, null, c.id::text,
    jsonb_build_object('chat_id', c.id, 'reason', p_reason, 'business_id', c.business_id));
  return true;
end $$;

-- a message as a screen sees it (the person's screen never gets a note: they are filtered before this)
create or replace function public.zella_support_message_json(m public.support_chat_messages) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object('id', m.id, 'seq', m.seq, 'kind', m.sender_kind, 'internal', m.internal, 'body', m.body,
    'author', m.author_name, 'actions', m.actions, 'card_masked', m.card_masked, 'flag', m.flag, 'at', m.created_at)
$$;

-- a chat as its person sees it
create or replace function public.zella_support_chat_json(c public.support_chats) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object('id', c.id, 'status', c.status, 'step', c.step, 'reason', c.escalation_reason, 'critical', c.critical,
    'escalated_at', c.escalated_at, 'with', c.assigned_name, 'joined_at', c.joined_at, 'closed_at', c.closed_at, 'rating', c.rating,
    'created_at', c.created_at)
$$;

-- a chat and its messages for its person (no notes), or for the team (with notes)
create or replace function public.zella_support_chat_view(p_chat uuid, p_team boolean) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('chat', public.zella_support_chat_json(c),
    'messages', coalesce((select jsonb_agg(public.zella_support_message_json(m) order by m.seq) from public.support_chat_messages m
                           where m.chat_id = c.id and (p_team or not m.internal)), '[]'::jsonb))
    from public.support_chats c where c.id = p_chat
$$;

-- An abusive message or a threat (D-345, protected). The message keeps its flag. A threat calls the team at once
-- (always urgent). Abuse gets a polite, firm answer; at the owner's threshold (3 by default) in one chat the assistant
-- pauses its replies and marks the chat for the team ("Abusive language", a heads up, urgent only when the chat is
-- critical anyway). Answers true when the message was handled here.
create or replace function public.zella_support_chat_abuse_handle(p_chat uuid, p_message uuid, p_kind text) returns boolean
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_limit integer := greatest(1, coalesce((public.zella_support_setting('support_chat_abuse_threshold', '3'::jsonb) #>> '{}')::integer, 3));
begin
  if p_kind not in ('abusive', 'threat') then return false; end if;
  update public.support_chat_messages set flag = p_kind where id = p_message;
  select * into c from public.support_chats where id = p_chat for update;
  if c.id is null then return false; end if;
  update public.support_chats set abuse_count = abuse_count + 1 where id = c.id returning abuse_count into c.abuse_count;
  if p_kind = 'threat' then
    if c.status = 'assistant' then
      perform public.zella_support_chat_add(c.id, 'assistant', 'I want to help, but please keep this respectful. I''ve passed this chat to the Zella Voice team.',
        null, null, false, '[]'::jsonb, false);
    end if;
    perform public.zella_support_chat_escalate_to(c.id, 'critical_threat');
    return true;
  end if;
  if c.status <> 'assistant' then return true; end if;   -- a person is there or on the way: they read it
  if c.abuse_count >= v_limit then
    perform public.zella_support_chat_add(c.id, 'assistant', 'I''m pausing my replies here. The Zella Voice team will look at this chat. '
      || public.zella_support_wait(), null, null, false, '[]'::jsonb, false);
    perform public.zella_support_chat_escalate_to(c.id, 'abusive_language');
  else
    perform public.zella_support_chat_add(c.id, 'assistant', 'I want to help, but please keep this respectful. What can I help you with?',
      null, null, false, '[]'::jsonb, false);
  end if;
  return true;
end $$;

-- 4. the person's functions ------------------------------------------------------------------------------------------
-- open (or find) the person's chat; a new one starts with the assistant's greeting. At most 5 new chats a day.
create or replace function public.zella_support_chat_open(p_step text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.support_chats;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_support_chat_live() then return jsonb_build_object('live', false); end if;
  select * into c from public.support_chats where user_id = v_uid and status <> 'closed';
  if c.id is null then
    if (select count(*) from public.support_chats where user_id = v_uid and created_at > now() - interval '1 day') >= 5 then
      raise exception 'RATE_LIMITED';
    end if;
    insert into public.support_chats (user_id, step) values (v_uid, case when p_step ~ '^[a-z_]{2,20}$' then p_step end)
    on conflict (user_id) where status <> 'closed' do nothing
    returning * into c;
    if c.id is null then select * into c from public.support_chats where user_id = v_uid and status <> 'closed'; end if;
    if not exists (select 1 from public.support_chat_messages where chat_id = c.id) then
      perform public.zella_support_chat_bind(c.id);
      perform public.zella_support_chat_add(c.id, 'assistant', coalesce(nullif(btrim(public.zella_support_setting('support_chat_greeting',
        '"Hi, I''m the Zella Voice assistant. Ask me anything about Zella Voice."'::jsonb) #>> '{}'), ''),
        'Hi, I''m the Zella Voice assistant. Ask me anything about Zella Voice.'), null, null, false, '[]'::jsonb, false);
    end if;
  elsif p_step ~ '^[a-z_]{2,20}$' then
    update public.support_chats set step = p_step where id = c.id;
  end if;
  perform public.zella_support_chat_bind(c.id);
  return jsonb_build_object('live', true, 'chips', public.zella_support_setting('support_chat_chips', '[]'::jsonb))
    || public.zella_support_chat_view(c.id, false);
end $$;

-- the person's open chat (or their latest closed one from the last day, to rate it), and whether the chat is on
create or replace function public.zella_support_chat_mine() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_support_chat_live() then return jsonb_build_object('live', false); end if;
  select id into v_id from public.support_chats where user_id = v_uid
   order by (status <> 'closed') desc, coalesce(closed_at, created_at) desc limit 1;
  if v_id is null or exists (select 1 from public.support_chats where id = v_id and status = 'closed' and closed_at < now() - interval '1 day') then
    return jsonb_build_object('live', true, 'chat', null, 'messages', '[]'::jsonb, 'chips', public.zella_support_setting('support_chat_chips', '[]'::jsonb));
  end if;
  return jsonb_build_object('live', true, 'chips', public.zella_support_setting('support_chat_chips', '[]'::jsonb)) || public.zella_support_chat_view(v_id, false);
end $$;

-- a message from the person. At most 20 in 10 minutes, 2000 characters each. Answers { chat, messages, answer }: answer
-- true when the assistant should reply (the page then asks the support-assistant function).
create or replace function public.zella_support_chat_send(p_body text, p_step text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.support_chats; v_text text := btrim(coalesce(p_body, '')); v_mask jsonb; v_rule text;
        v_live boolean := false; v_answer boolean := false; v_from bigint; v_msg uuid; v_abuse text;
        v_on jsonb := public.zella_support_setting('support_chat_critical_rules', '{}'::jsonb);
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_support_chat_live() then raise exception 'NOT_AVAILABLE'; end if;
  if length(v_text) = 0 or length(v_text) > 2000 then raise exception 'BAD_MESSAGE'; end if;
  select * into c from public.support_chats where user_id = v_uid and status <> 'closed' for update;
  if c.id is null then raise exception 'NO_CHAT'; end if;
  if (select count(*) from public.support_chat_messages m join public.support_chats x on x.id = m.chat_id
       where x.user_id = v_uid and m.sender_kind = 'customer' and m.created_at > now() - interval '10 minutes') >= 20 then
    raise exception 'RATE_LIMITED';
  end if;
  if p_step ~ '^[a-z_]{2,20}$' then update public.support_chats set step = p_step where id = c.id; end if;
  perform public.zella_support_chat_bind(c.id);
  select * into c from public.support_chats where id = c.id;
  select coalesce(max(seq), 0) into v_from from public.support_chat_messages where chat_id = c.id;
  v_mask := public.zella_support_mask_cards(v_text);
  v_msg := public.zella_support_chat_add(c.id, 'customer', v_mask ->> 'text', v_uid, null, false, '[]'::jsonb, (v_mask ->> 'masked')::boolean);
  select coalesce(b.is_active and b.suspended_at is null, false) into v_live from public.businesses b where b.id = c.business_id;
  v_abuse := public.zella_support_chat_abuse(v_text);
  v_rule := public.zella_support_chat_rules(v_text, coalesce(v_live, false), v_on);
  if (v_mask ->> 'masked')::boolean then
    if c.status = 'assistant' then
      perform public.zella_support_chat_add(c.id, 'assistant', 'That looked like a card number, so I hid it and didn''t keep it. '
        || 'Please never send card numbers or passwords here. Card details go only in the payment step. '
        || 'I''m getting someone from the Zella Voice team to check everything is safe. ' || public.zella_support_wait(), null, null, false, '[]'::jsonb, false);
    end if;
    perform public.zella_support_chat_escalate_to(c.id, 'critical_security');
    if v_abuse is not null then update public.support_chat_messages set flag = v_abuse where id = v_msg; end if;
  elsif v_abuse = 'threat' then
    perform public.zella_support_chat_abuse_handle(c.id, v_msg, 'threat');
  elsif v_rule is not null and v_rule <> 'person' then
    if c.status = 'assistant' then
      perform public.zella_support_chat_add(c.id, 'assistant', case when v_abuse is not null
          then 'I want to help, but please keep this respectful. This needs our team, so I''m getting someone for you now. '
          else 'I''m sorry about that. This needs our team. I''m getting someone for you now. ' end
        || public.zella_support_wait() || ' You can close this; we''ll reply here.', null, null, false, '[]'::jsonb, false);
    end if;
    if v_abuse is not null then
      update public.support_chat_messages set flag = v_abuse where id = v_msg;
      update public.support_chats set abuse_count = abuse_count + 1 where id = c.id;
    end if;
    perform public.zella_support_chat_escalate_to(c.id, v_rule);
  elsif v_abuse = 'abusive' then
    perform public.zella_support_chat_abuse_handle(c.id, v_msg, 'abusive');
    update public.support_chats set answered_seq = (select max(seq) from public.support_chat_messages where chat_id = c.id and sender_kind = 'customer')
     where id = c.id;
  elsif v_rule = 'person' and c.status = 'assistant' then
    perform public.zella_support_chat_add(c.id, 'assistant', 'Of course. Someone from the Zella Voice team can join this chat. ' || public.zella_support_wait(),
      null, null, false, '[{"kind": "connect_team"}]'::jsonb, false);
    update public.support_chats set answered_seq = (select max(seq) from public.support_chat_messages where chat_id = c.id and sender_kind = 'customer')
     where id = c.id;
  elsif c.status = 'assistant' then
    v_answer := true;
  end if;
  return jsonb_build_object('answer', v_answer, 'chat', (select public.zella_support_chat_json(x) from public.support_chats x where x.id = c.id),
    'messages', coalesce((select jsonb_agg(public.zella_support_message_json(m) order by m.seq) from public.support_chat_messages m
                           where m.chat_id = c.id and m.seq > v_from and not m.internal), '[]'::jsonb));
end $$;

-- the person asks for the team (the "Connect me" button), or their page saw the same step fail 3 times
create or replace function public.zella_support_chat_escalate(p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.support_chats; v_reason text;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_support_chat_live() then raise exception 'NOT_AVAILABLE'; end if;
  v_reason := case p_reason when 'asked_for_person' then 'asked_for_person' when 'repeated_error' then 'critical_repeated_error' end;
  if v_reason is null then raise exception 'BAD_REASON'; end if;
  -- the owner's toggle: a page's repeated failures may be left to the assistant (D-346)
  if v_reason = 'critical_repeated_error'
     and not coalesce((public.zella_support_setting('support_chat_critical_rules', '{}'::jsonb) ->> 'repeated_error')::boolean, true) then
    raise exception 'NOT_AVAILABLE';
  end if;
  select * into c from public.support_chats where user_id = v_uid and status <> 'closed';
  if c.id is null then
    perform public.zella_support_chat_open(null);
    select * into c from public.support_chats where user_id = v_uid and status <> 'closed';
  end if;
  if c.status = 'assistant' then
    perform public.zella_support_chat_add(c.id, 'assistant', case when v_reason = 'asked_for_person'
      then 'Connecting you now. ' || public.zella_support_wait() || ' You can close this; we''ll reply here.'
      else 'That step keeps failing, so I''m getting someone from the Zella Voice team to help. ' || public.zella_support_wait() end,
      null, null, false, '[]'::jsonb, false);
  end if;
  perform public.zella_support_chat_escalate_to(c.id, v_reason);
  return public.zella_support_chat_view(c.id, false);
end $$;

-- the person closes their chat
create or replace function public.zella_support_chat_close() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.support_chats;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into c from public.support_chats where user_id = v_uid and status <> 'closed' for update;
  if c.id is null then raise exception 'NO_CHAT'; end if;
  perform public.zella_support_chat_add(c.id, 'system', 'You closed the chat', null, null, false, '[]'::jsonb, false);
  update public.support_chats set status = 'closed', closed_at = now(), closed_by = 'customer', claim_token = null where id = c.id;
  perform public.zella_resolve_platform_alerts('support_chat_waiting', null, c.id::text, 'The business closed the chat');
  return public.zella_support_chat_view(c.id, false);
end $$;

-- "Was this helpful?" on the person's own closed chat, once
create or replace function public.zella_support_chat_rate(p_chat_id uuid, p_rating text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.support_chats;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if p_rating not in ('up', 'down') then raise exception 'BAD_RATING'; end if;
  select * into c from public.support_chats where id = p_chat_id and user_id = v_uid for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status <> 'closed' then raise exception 'NOT_CLOSED'; end if;
  if c.rating is not null then raise exception 'ALREADY_RATED'; end if;
  update public.support_chats set rating = p_rating, rated_at = now() where id = c.id;
  return jsonb_build_object('ok', true, 'rating', p_rating);
end $$;

-- 5. the assistant (server only: the support-assistant edge function) -----------------------------------------------
-- The person's open chat while the assistant has something to answer. Answers { state: 'claimed', chat_id, token,
-- model, messages, context } or { state: 'not_available' | 'nothing' | 'busy' | 'handed_over' }. Without a model
-- (support_chat_ai_model, AI-19) nothing is guessed: the team is called.
create or replace function public.zella_support_assistant_claim(p_user_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; a public.signup_applications; b public.businesses; v_last bigint; v_token uuid := gen_random_uuid();
        v_model text := nullif(trim(public.zella_setting('support_chat_ai_model', 'null'::jsonb) #>> '{}'), ''); v_ind text;
begin
  if not public.zella_support_chat_live() then return jsonb_build_object('state', 'not_available'); end if;
  select * into c from public.support_chats where user_id = p_user_id and status <> 'closed' for update;
  if c.id is null or c.status <> 'assistant' then return jsonb_build_object('state', 'nothing'); end if;
  select max(seq) into v_last from public.support_chat_messages where chat_id = c.id and sender_kind = 'customer';
  if v_last is null or v_last <= c.answered_seq then return jsonb_build_object('state', 'nothing'); end if;
  if c.claim_token is not null and c.claimed_at > now() - interval '60 seconds' then return jsonb_build_object('state', 'busy'); end if;
  if v_model is null then
    perform public.zella_support_chat_add(c.id, 'assistant', 'I can''t answer right now, so I''m getting someone from the Zella Voice team. '
      || public.zella_support_wait(), null, null, false, '[]'::jsonb, false);
    update public.support_chats set answered_seq = v_last where id = c.id;
    perform public.zella_support_chat_escalate_to(c.id, 'cannot_answer');
    return jsonb_build_object('state', 'handed_over');
  end if;
  update public.support_chats set claim_token = v_token, claimed_at = now(), claimed_seq = v_last where id = c.id;
  select * into a from public.signup_applications where id = c.application_id;
  select * into b from public.businesses where id = c.business_id;
  select i.name into v_ind from public.industries i where i.id = b.industry_id;
  return jsonb_build_object('state', 'claimed', 'chat_id', c.id, 'token', v_token, 'model', v_model,
    'messages', coalesce((select jsonb_agg(jsonb_build_object('kind', m.sender_kind, 'body', m.body) order by m.seq)
                            from (select * from public.support_chat_messages where chat_id = c.id and not internal
                                   order by seq desc limit 20) m), '[]'::jsonb),
    -- their own sign-up only: the step, where it stands, what they picked; no other business, no customer data
    'context', jsonb_build_object('surface', c.surface, 'step', c.step, 'signup_status', a.status,
      'business_name', b.name, 'industry', v_ind, 'plan', a.draft #>> '{plan,tier}', 'interval', a.draft #>> '{plan,interval}',
      'card_held', a.status = 'held' or (a.status in ('checklist_done', 'submitted', 'changes_requested') and a.held_at is not null),
      'hold_ends', a.hold_deadline, 'live', coalesce(b.is_active and b.suspended_at is null, false)),
    'unsure_count', c.unsure_count,
    -- the published help library only (D-343, D-346): for everyone, plus sign-up or business articles as fits this person
    'articles', coalesce((select jsonb_agg(jsonb_build_object('slug', h.slug, 'topic', h.topic, 'title', h.title, 'body', h.body) order by h.topic, h.slug)
                            from public.help_articles h where h.status = 'published'
                             and (h.audience = 'everyone' or (h.audience = 'signup' and c.surface = 'signup')
                                  or (h.audience = 'business' and coalesce(b.is_active, false)))), '[]'::jsonb));
end $$;

-- The assistant's answer. p_outcome: { kind: 'reply', text, actions } | { kind: 'unsure', text } |
-- { kind: 'handover', reason, text } | { kind: 'abusive' | 'threat' } | { kind: 'failed', why }. Only with the lease of the chat's current claim, and
-- only while the assistant still has the chat (a person joining or the team being called makes it silent).
-- Answers { state: 'saved' | 'handed_over' | 'stale' }.
create or replace function public.zella_support_assistant_report(p_chat_id uuid, p_token uuid, p_outcome jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_kind text := p_outcome ->> 'kind'; v_text text; v_actions jsonb := '[]'::jsonb; v_reason text; x jsonb;
        v_step text;
begin
  select * into c from public.support_chats where id = p_chat_id for update;
  if c.id is null or c.claim_token is distinct from p_token or c.status <> 'assistant' then return jsonb_build_object('state', 'stale'); end if;
  update public.support_chats set claim_token = null, claimed_at = null, answered_seq = greatest(answered_seq, coalesce(claimed_seq, 0)), claimed_seq = null
   where id = c.id;
  v_text := btrim(coalesce(public.zella_support_mask_cards(left(coalesce(p_outcome ->> 'text', ''), 2000)) ->> 'text', ''));
  if v_kind = 'reply' and length(v_text) > 0 then
    -- only the buttons the screen knows: the team, a sign-up step, the plans
    for x in select value from jsonb_array_elements(case when jsonb_typeof(p_outcome -> 'actions') = 'array' then p_outcome -> 'actions' else '[]'::jsonb end) limit 3 loop
      v_step := x ->> 'step';
      if x ->> 'kind' = 'go_step' and v_step in ('account', 'consent', 'business', 'teach', 'voice', 'plan', 'review', 'pay', 'setup') then
        v_actions := v_actions || jsonb_build_array(jsonb_build_object('kind', 'go_step', 'step', v_step));
      elsif x ->> 'kind' in ('connect_team', 'open_plans') then
        v_actions := v_actions || jsonb_build_array(jsonb_build_object('kind', x ->> 'kind'));
      end if;
    end loop;
    perform public.zella_support_chat_add(c.id, 'assistant', v_text, null, null, false, v_actions, false);
    return jsonb_build_object('state', 'saved');
  elsif v_kind = 'handover' then
    v_reason := p_outcome ->> 'reason';
    if v_reason = 'asked_for_person' then
      perform public.zella_support_chat_add(c.id, 'assistant', coalesce(nullif(v_text, ''), 'Of course. Someone from the Zella Voice team can join this chat. ' || public.zella_support_wait()),
        null, null, false, '[{"kind": "connect_team"}]'::jsonb, false);
      return jsonb_build_object('state', 'saved');
    end if;
    if v_reason not in ('critical_billing', 'critical_repeated_error', 'critical_service', 'critical_upset', 'critical_security', 'critical_threat', 'cannot_answer') then
      v_reason := 'cannot_answer';
    end if;
    perform public.zella_support_chat_add(c.id, 'assistant', 'I''m sorry about that. This needs our team. I''m getting someone for you now. '
      || public.zella_support_wait() || ' You can close this; we''ll reply here.', null, null, false, '[]'::jsonb, false);
    perform public.zella_support_chat_escalate_to(c.id, v_reason);
    return jsonb_build_object('state', 'handed_over');
  elsif v_kind in ('abusive', 'threat') then
    -- the model read the person's last message as abusive or a threat: the same handling as the rules (D-345)
    perform public.zella_support_chat_abuse_handle(c.id, (select id from public.support_chat_messages where chat_id = c.id and sender_kind = 'customer'
      order by seq desc limit 1), v_kind);
    return jsonb_build_object('state', case when v_kind = 'threat' then 'handed_over' else 'saved' end);
  end if;
  -- unsure, failed, or an empty reply: two in one chat call the team
  update public.support_chats set unsure_count = unsure_count + 1 where id = c.id returning unsure_count into c.unsure_count;
  if c.unsure_count >= greatest(1, coalesce((public.zella_support_setting('support_chat_max_misses', '2'::jsonb) #>> '{}')::integer, 2)) then
    perform public.zella_support_chat_add(c.id, 'assistant', 'I''m not sure about this one, so I''m getting someone from the Zella Voice team. '
      || public.zella_support_wait(), null, null, false, '[]'::jsonb, false);
    perform public.zella_support_chat_escalate_to(c.id, 'cannot_answer');
    return jsonb_build_object('state', 'handed_over');
  end if;
  perform public.zella_support_chat_add(c.id, 'assistant', case when v_kind = 'unsure' and length(v_text) > 0 then v_text
    else 'Sorry, I couldn''t answer that just now. Could you ask it another way?' end, null, null, false, '[]'::jsonb, false);
  return jsonb_build_object('state', 'saved');
end $$;

-- 6. the team's functions (support.manage) ----------------------------------------------------------------------------
-- how a team member is named to the business: first name and last initial, else the start of their email
create or replace function public.zella_support_admin_name(p_user uuid) returns text
language sql stable security definer set search_path = public as $$
  select left(coalesce(
    nullif(btrim(concat_ws(' ', nullif(btrim(p.first_name), ''), case when nullif(btrim(p.last_name), '') is not null then left(btrim(p.last_name), 1) || '.' end)), ''),
    initcap(split_part(u.email, '@', 1)), 'Zella Voice'), 80)
    from auth.users u left join public.profiles p on p.id = u.id where u.id = p_user
$$;

create or replace function public.zella_support_chat_audit(c public.support_chats, p_action text, p_data jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, auth.uid(), 'support_chat.' || p_action, 'support_chat', c.id, coalesce(p_data, '{}'::jsonb))
$$;

-- the Live chat list: { rows, counts }. p_filter: waiting | assistant | team | closed | all. Critical first, then the
-- longest wait; then chats with the team, with the assistant, and closed ones, newest first. No phone numbers.
create or replace function public.zella_admin_support_chats(p_filter text default 'all', p_search text default null, p_limit integer default 50)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_filter text := coalesce(nullif(p_filter, ''), 'all'); v_search text := nullif(btrim(coalesce(p_search, '')), '');
        v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if v_filter not in ('waiting', 'assistant', 'team', 'closed', 'all') then raise exception 'BAD_FILTER'; end if;
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(r.j order by r.rank, r.k1, r.k2 desc) from (
      select jsonb_build_object('id', c.id, 'business', b.name, 'email', public.zella_signup_mask_email(u.email), 'status', c.status,
          'step', c.step, 'surface', c.surface, 'reason', c.escalation_reason, 'reason_words', public.zella_support_reason_words(c.escalation_reason),
          'critical', c.critical, 'escalated_at', c.escalated_at, 'with', c.assigned_name, 'mine', c.assigned_to = auth.uid(),
          'last_message_at', c.last_message_at, 'closed_at', c.closed_at, 'rating', c.rating, 'created_at', c.created_at,
          'signup_status', a.status, 'card_held', a.held_at is not null and a.hold_captured_at is null and a.hold_released_at is null,
          'hold_ends', case when a.held_at is not null and a.hold_captured_at is null and a.hold_released_at is null then a.hold_deadline end,
          'live', coalesce(b.is_active and b.suspended_at is null, false), 'plan', a.draft #>> '{plan,tier}') j,
        case c.status when 'waiting' then case when c.critical then 0 else 1 end when 'team' then 2 when 'assistant' then 3 else 4 end rank,
        case when c.status = 'waiting' then c.escalated_at end k1,
        coalesce(c.closed_at, c.last_message_at) k2
      from public.support_chats c join auth.users u on u.id = c.user_id
      left join public.businesses b on b.id = c.business_id
      left join public.signup_applications a on a.id = c.application_id
      where (v_filter = 'all' or c.status = v_filter)
        and (v_search is null or b.name ilike '%' || v_search || '%' or u.email ilike '%' || v_search || '%')
      order by case c.status when 'waiting' then case when c.critical then 0 else 1 end when 'team' then 2 when 'assistant' then 3 else 4 end,
        case when c.status = 'waiting' then c.escalated_at end, coalesce(c.closed_at, c.last_message_at) desc
      limit v_limit) r), '[]'::jsonb),
    'counts', (select jsonb_build_object('waiting', count(*) filter (where status = 'waiting'),
        'critical', count(*) filter (where status = 'waiting' and critical), 'assistant', count(*) filter (where status = 'assistant'),
        'team', count(*) filter (where status = 'team'), 'closed', count(*) filter (where status = 'closed'), 'all', count(*))
      from public.support_chats));
end $$;

-- one chat with its notes, for the team
create or replace function public.zella_admin_support_chat_get(p_chat_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.support_chats;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.support_chats where id = p_chat_id;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  return public.zella_support_chat_view(c.id, true)
    || jsonb_build_object('team', jsonb_build_object('assigned_to_me', c.assigned_to = auth.uid(), 'reason_words', public.zella_support_reason_words(c.escalation_reason),
         'last_message_at', c.last_message_at, 'surface', c.surface));
end $$;

-- join: the assistant stops and the person sees "<name> from Zella Voice joined the chat". One person at a time:
-- another's chat answers TAKEN unless p_take_over (said in the chat and audited).
create or replace function public.zella_admin_support_chat_join(p_chat_id uuid, p_take_over boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_me uuid := auth.uid(); v_name text;
begin
  if v_me is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.support_chats where id = p_chat_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status = 'closed' then raise exception 'CHAT_CLOSED'; end if;
  if c.assigned_to = v_me and c.status = 'team' then return public.zella_admin_support_chat_get(c.id); end if;
  if c.status = 'team' and c.assigned_to is distinct from v_me and not coalesce(p_take_over, false) then
    raise exception 'TAKEN: %', coalesce(c.assigned_name, 'Someone');
  end if;
  v_name := public.zella_support_admin_name(v_me);
  update public.support_chats set status = 'team', assigned_to = v_me, assigned_name = v_name, joined_at = now(),
    claim_token = null, claimed_at = null, claimed_seq = null where id = c.id;
  perform public.zella_support_chat_add(c.id, 'system', v_name || ' from Zella Voice joined the chat', v_me, v_name, false, '[]'::jsonb, false);
  perform public.zella_resolve_platform_alerts('support_chat_waiting', null, c.id::text, v_name || ' joined');
  perform public.zella_support_chat_audit(c, case when c.status = 'team' then 'take_over' else 'join' end,
    jsonb_build_object('from', c.assigned_name, 'reason', c.escalation_reason));
  return public.zella_admin_support_chat_get(c.id);
end $$;

-- leave: the chat waits for a person again (it stays in the waiting list)
create or replace function public.zella_admin_support_chat_leave(p_chat_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_me uuid := auth.uid();
begin
  if v_me is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.support_chats where id = p_chat_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status <> 'team' or c.assigned_to is distinct from v_me then raise exception 'NOT_IN_CHAT'; end if;
  update public.support_chats set status = 'waiting', assigned_to = null, assigned_name = null, joined_at = null,
    escalation_reason = coalesce(escalation_reason, 'asked_for_person'), escalated_at = now() where id = c.id;
  perform public.zella_support_chat_add(c.id, 'system', c.assigned_name || ' left the chat. The Zella Voice team will reply here.',
    v_me, c.assigned_name, false, '[]'::jsonb, false);
  perform public.zella_support_chat_audit(c, 'leave', '{}'::jsonb);
  return public.zella_admin_support_chat_get(c.id);
end $$;

-- a reply (only the person in the chat) or an internal note (anyone on the team, the person never reads it)
create or replace function public.zella_admin_support_chat_post(p_chat_id uuid, p_body text, p_internal boolean default false) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_me uuid := auth.uid(); v_text text := btrim(coalesce(p_body, '')); v_mask jsonb;
begin
  if v_me is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_text) = 0 or length(v_text) > 4000 then raise exception 'BAD_MESSAGE'; end if;
  select * into c from public.support_chats where id = p_chat_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if not coalesce(p_internal, false) and (c.status <> 'team' or c.assigned_to is distinct from v_me) then raise exception 'NOT_IN_CHAT'; end if;
  v_mask := public.zella_support_mask_cards(v_text);
  perform public.zella_support_chat_add(c.id, 'team', v_mask ->> 'text', v_me, public.zella_support_admin_name(v_me),
    coalesce(p_internal, false), '[]'::jsonb, (v_mask ->> 'masked')::boolean);
  if coalesce(p_internal, false) then perform public.zella_support_chat_audit(c, 'note', '{}'::jsonb); end if;
  return public.zella_admin_support_chat_get(c.id);
end $$;

-- close (anyone on the team); the person then sees "Was this helpful?"
create or replace function public.zella_admin_support_chat_close(p_chat_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.support_chats; v_me uuid := auth.uid(); v_name text;
begin
  if v_me is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.support_chats where id = p_chat_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status = 'closed' then return public.zella_admin_support_chat_get(c.id); end if;
  v_name := public.zella_support_admin_name(v_me);
  perform public.zella_support_chat_add(c.id, 'system', v_name || ' closed the chat', v_me, v_name, false, '[]'::jsonb, false);
  update public.support_chats set status = 'closed', closed_at = now(), closed_by = 'team', claim_token = null where id = c.id;
  perform public.zella_resolve_platform_alerts('support_chat_waiting', null, c.id::text, v_name || ' closed the chat');
  perform public.zella_support_chat_audit(c, 'close', '{}'::jsonb);
  return public.zella_admin_support_chat_get(c.id);
end $$;

-- Everything about the chat's business, beside the chat (D-342). Each section only for the permission that reads it
-- elsewhere ({ locked: true } otherwise): header and recent activity with support.manage, the sign-up with
-- businesses.view, billing with billing.view, Ava and phone with telephony.manage or ai.configure. Phone numbers by
-- their last 4 digits, calls as counts, tickets by date and count: nothing about the business's own customers.
create or replace function public.zella_admin_support_chat_context(p_chat_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.support_chats; a public.signup_applications; b public.businesses; v_email text; v_owner text; v_ind text;
        v_signup jsonb; v_billing jsonb; v_ava jsonb; v_activity jsonb; v_num text; v_id_status text; v_plan jsonb;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.support_chats where id = p_chat_id;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  select * into a from public.signup_applications where id = c.application_id;
  select * into b from public.businesses where id = c.business_id;
  select email into v_email from auth.users where id = c.user_id;
  select nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), '') into v_owner from public.profiles p where p.id = c.user_id;
  select i.name into v_ind from public.industries i where i.id = b.industry_id;
  if to_regclass('public.business_plans') is not null and b.id is not null then
    execute 'select jsonb_build_object(''tier'', tier, ''interval'', billing_interval) from public.business_plans where business_id = $1 order by version desc limit 1'
      into v_plan using b.id;
  end if;

  if coalesce(public.zella_admin_can('businesses.view'), false) then
    if a.id is not null then
      if to_regclass('public.business_verification_documents') is not null and a.business_id is not null then
        execute 'select status from public.business_verification_documents where business_id = $1 and kind = ''owner_identity'' and status <> ''replaced'' order by created_at desc limit 1'
          into v_id_status using a.business_id;
      end if;
      v_signup := jsonb_build_object('status', a.status, 'step', c.step, 'started_at', a.started_at, 'submitted_at', a.submitted_at,
        'held_at', a.held_at, 'hold_amount_minor', a.hold_amount_minor, 'hold_ends', a.hold_deadline, 'captured_at', a.hold_captured_at,
        'released_at', a.hold_released_at, 'id_status', v_id_status, 'decision', a.decision, 'application_id', a.id);
    end if;
  else
    v_signup := jsonb_build_object('locked', true);
  end if;

  if coalesce(public.zella_admin_can('billing.view'), false) then
    if b.id is not null and to_regclass('public.billing_invoices') is not null and to_regclass('public.billing_refunds') is not null then
      execute $q$select jsonb_build_object(
          'last_paid', (select jsonb_build_object('amount_minor', amount_paid_minor, 'currency', currency, 'at', paid_at) from public.billing_invoices
                         where business_id = $1 and paid_at is not null order by paid_at desc limit 1),
          'open_bills', (select count(*) from public.billing_invoices where business_id = $1 and status = 'open'),
          'paid_this_month', (select count(*) from public.billing_invoices where business_id = $1 and paid_at >= date_trunc('month', now())),
          'refunds', (select count(*) from public.billing_refunds where business_id = $1),
          'next_renewal', (select current_period_end from public.subscriptions where business_id = $1 and status in ('active', 'past_due')
                            order by current_period_end desc nulls last limit 1),
          'payment_stopped', (select past_due_since is not null from public.subscriptions where business_id = $1 order by created_at desc limit 1))$q$
        into v_billing using b.id;
    else
      v_billing := '{}'::jsonb;
    end if;
  else
    v_billing := jsonb_build_object('locked', true);
  end if;

  if coalesce(public.zella_admin_can('telephony.manage'), false) or coalesce(public.zella_admin_can('ai.configure'), false) then
    select right(e164, 4) into v_num from public.business_phone_numbers where business_id = b.id order by created_at desc limit 1;
    v_ava := jsonb_build_object('answering', coalesce(b.is_active and b.suspended_at is null, false), 'onboarding', b.onboarding_status,
      'voice', a.draft #>> '{voice,name}', 'number_last4', coalesce(v_num, case when a.reserved_number_masked ~ '[0-9]{4}$' then right(a.reserved_number_masked, 4) end),
      'phone_choice', a.phone_choice);
  else
    v_ava := jsonb_build_object('locked', true);
  end if;

  v_activity := jsonb_build_object(
    'calls_7_days', case when b.id is not null then (select count(*) from public.calls where business_id = b.id and created_at > now() - interval '7 days') end,
    'open_alerts', case when b.id is not null then (select count(*) from public.platform_alerts where business_id = b.id and status <> 'resolved') end,
    'open_tickets', case when b.id is not null then (select count(*) from public.support_tickets where business_id = b.id and status not in ('resolved', 'closed')) end,
    'last_ticket_at', case when b.id is not null then (select max(created_at) from public.support_tickets where business_id = b.id and status not in ('resolved', 'closed')) end,
    'past_chats', coalesce((select jsonb_agg(jsonb_build_object('at', x.created_at, 'reason_words', public.zella_support_reason_words(x.escalation_reason))
                              order by x.created_at desc)
                              from (select * from public.support_chats where user_id = c.user_id and id <> c.id order by created_at desc limit 3) x), '[]'::jsonb));

  return jsonb_build_object(
    'header', jsonb_build_object('business', b.name, 'business_id', b.id, 'industry', v_ind, 'owner', v_owner,
      'email', public.zella_signup_mask_email(v_email), 'time_zone', b.timezone,
      'plan', coalesce(v_plan, case when a.id is not null then jsonb_build_object('tier', a.draft #>> '{plan,tier}', 'interval', a.draft #>> '{plan,interval}') end),
      'state', case when a.id is not null and a.status = any (public.zella_signup_open_states()) then
                      case when a.status in ('submitted', 'changes_requested') then 'review' else 'signing_up' end
                    when b.id is not null and b.suspended_at is not null then 'paused'
                    when b.id is not null and b.is_active then 'live'
                    when a.id is not null then a.status else 'unknown' end),
    'signup', v_signup, 'billing', v_billing, 'ava', v_ava, 'activity', v_activity);
end $$;

-- 6b. the help library and the assistant's settings, controlled from the admin dashboard (D-346) ----------------------
-- Drafts and settings: support.manage. Publishing, archiving and the model: a Zella Voice owner (the owner or the
-- partner, zella_platform_is_approver). Every change is audited. Protected (not settings): the "AI" label, the
-- no-other-business rule, card numbers hidden, threats and abuse handled.
create or replace function public.zella_help_article_json(h public.help_articles, p_full boolean) returns jsonb
language sql stable set search_path = public as $$
  select jsonb_build_object('id', h.id, 'slug', h.slug, 'topic', h.topic, 'audience', h.audience, 'status', h.status, 'title', h.title,
    'has_draft', h.draft_body is not null or h.draft_title is not null, 'draft_title', h.draft_title, 'version', h.version,
    'published_at', h.published_at, 'updated_at', h.updated_at, 'source_note', h.source_note)
    || case when p_full then jsonb_build_object('body', h.body, 'draft_body', h.draft_body) else '{}'::jsonb end
$$;

create or replace function public.zella_help_article_log(h public.help_articles, p_action text) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into public.help_article_versions (article_id, version, action, topic, audience, title, body, changed_by)
  values (h.id, h.version, p_action, h.topic, h.audience, coalesce(h.draft_title, h.title), coalesce(h.draft_body, h.body), auth.uid());
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (null, auth.uid(), 'help_article.' || p_action, 'help_article', h.id, jsonb_build_object('slug', h.slug, 'version', h.version, 'status', h.status));
end $$;

-- the library list for the Help assistant page: { rows, counts }
create or replace function public.zella_admin_help_articles(p_status text default 'all', p_topic text default null, p_search text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_search text := nullif(btrim(coalesce(p_search, '')), '');
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object(
    'rows', coalesce((select jsonb_agg(public.zella_help_article_json(h, false) order by h.topic, h.slug) from public.help_articles h
      where (coalesce(p_status, 'all') = 'all' or h.status = p_status) and (p_topic is null or h.topic = p_topic)
        and (v_search is null or coalesce(h.title, h.draft_title) ilike '%' || v_search || '%' or coalesce(h.body, h.draft_body) ilike '%' || v_search || '%')), '[]'::jsonb),
    'counts', (select jsonb_build_object('all', count(*), 'published', count(*) filter (where status = 'published'),
      'draft', count(*) filter (where status = 'draft' or draft_body is not null), 'archived', count(*) filter (where status = 'archived'))
      from public.help_articles),
    'can_publish', coalesce(public.zella_platform_is_approver(auth.uid()), false));
end $$;

create or replace function public.zella_admin_help_article_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare h public.help_articles;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into h from public.help_articles where id = p_id;
  if h.id is null then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object('article', public.zella_help_article_json(h, true),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'action', v.action, 'title', v.title,
        'at', v.changed_at, 'by', public.zella_support_admin_name(v.changed_by)) order by v.changed_at desc)
      from (select * from public.help_article_versions where article_id = h.id order by changed_at desc limit 30) v), '[]'::jsonb),
    'can_publish', coalesce(public.zella_platform_is_approver(auth.uid()), false));
end $$;

-- a new article (p_id null) or a draft of an existing one; the published words don't change until Publish
create or replace function public.zella_admin_help_article_save(p_id uuid, p_slug text, p_topic text, p_audience text, p_title text, p_body text,
  p_source_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.help_articles; v_title text := btrim(coalesce(p_title, '')); v_body text := btrim(coalesce(p_body, ''));
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if length(v_title) not between 1 and 120 or length(v_body) not between 1 and 20000 then raise exception 'BAD_ARTICLE'; end if;
  if coalesce(p_audience, 'everyone') not in ('everyone', 'signup', 'business') or coalesce(p_topic, '') !~ '^[a-z][a-z_]{1,30}$' then raise exception 'BAD_ARTICLE'; end if;
  -- the library is public: a card number or a key never goes in (NN-9, SEC-4)
  if (public.zella_support_mask_cards(v_body) ->> 'masked')::boolean or v_body ~ '(sk|rk|pk)_(live|test)_[A-Za-z0-9]|whsec_[A-Za-z0-9]' then raise exception 'BAD_ARTICLE'; end if;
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

-- publish the draft: what the assistant reads from now on (a Zella Voice owner only)
create or replace function public.zella_admin_help_article_publish(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.help_articles;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not coalesce(public.zella_platform_is_approver(auth.uid()), false) then raise exception 'OWNER_ONLY'; end if;
  select * into h from public.help_articles where id = p_id for update;
  if h.id is null then raise exception 'NOT_FOUND'; end if;
  if h.draft_body is null and h.draft_title is null and h.status = 'published' then raise exception 'NOTHING_TO_PUBLISH'; end if;
  update public.help_articles set title = coalesce(draft_title, title), body = coalesce(draft_body, body), draft_title = null, draft_body = null,
    status = 'published', version = version + 1, published_at = now(), published_by = auth.uid(), updated_by = auth.uid(), updated_at = now()
   where id = h.id returning * into h;
  perform public.zella_help_article_log(h, 'published');
  return public.zella_admin_help_article_get(h.id);
end $$;

-- archive: the assistant stops using it (a Zella Voice owner only)
create or replace function public.zella_admin_help_article_archive(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.help_articles;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not coalesce(public.zella_platform_is_approver(auth.uid()), false) then raise exception 'OWNER_ONLY'; end if;
  update public.help_articles set status = 'archived', updated_by = auth.uid(), updated_at = now() where id = p_id returning * into h;
  if h.id is null then raise exception 'NOT_FOUND'; end if;
  perform public.zella_help_article_log(h, 'archived');
  return public.zella_admin_help_article_get(h.id);
end $$;

-- restore an earlier version into the draft (then Publish)
create or replace function public.zella_admin_help_article_restore(p_id uuid, p_version_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare h public.help_articles; v public.help_article_versions;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('support.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into v from public.help_article_versions where id = p_version_id and article_id = p_id;
  if v.id is null or v.body is null then raise exception 'NOT_FOUND'; end if;
  update public.help_articles set draft_title = v.title, draft_body = v.body, updated_by = auth.uid(), updated_at = now() where id = p_id returning * into h;
  perform public.zella_help_article_log(h, 'restored');
  return public.zella_admin_help_article_get(h.id);
end $$;

-- the first published version of each article, from docs/help (sql/seed/zella_help_articles_seed.sql; server only):
-- an article that already exists is left as it is, so the admin's own changes are never overwritten
create or replace function public.zella_help_seed_article(p_slug text, p_topic text, p_audience text, p_title text, p_body text, p_source_note text)
returns boolean
language plpgsql security definer set search_path = public as $$
declare h public.help_articles;
begin
  if exists (select 1 from public.help_articles where slug = p_slug) then return false; end if;
  insert into public.help_articles (slug, topic, audience, status, title, body, source_note, version, published_at)
  values (p_slug, p_topic, p_audience, 'published', p_title, p_body, left(p_source_note, 300), 1, now()) returning * into h;
  insert into public.help_article_versions (article_id, version, action, topic, audience, title, body) values (h.id, 1, 'seeded', h.topic, h.audience, h.title, h.body);
  return true;
end $$;

-- the assistant's settings for the Behavior tab, the protected rules, and the models it may use (the platform's list)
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
    'models', coalesce((select jsonb_agg(distinct value) from public.ai_model_choices), '[]'::jsonb),
    'live', public.zella_support_chat_live(),
    'protected', '["Every assistant message is labeled AI", "Never shares anything about another business", "Card numbers are hidden and never kept", "Threats call the team at once", "Abusive messages get a polite answer and are flagged"]'::jsonb,
    'can_publish', coalesce(public.zella_platform_is_approver(auth.uid()), false));
end $$;

-- save settings (support.manage); the model needs a Zella Voice owner and must be on the platform's model list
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
      if jsonb_typeof(v) <> 'string' or not exists (select 1 from public.ai_model_choices c where c.value = v #>> '{}') then raise exception 'BAD_SETTING: model'; end if;
    end if;
    select value into old from public.platform_settings where key = v_key;
    insert into public.platform_settings (key, value) values (v_key, v) on conflict (key) do update set value = excluded.value;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (null, auth.uid(), 'support_assistant.setting', 'platform_setting', null, jsonb_build_object('key', v_key, 'value', old), jsonb_build_object('key', v_key, 'value', v));
  end loop;
  return public.zella_admin_assistant_settings();
end $$;

-- 7. the sweep (pg_cron, hourly) -------------------------------------------------------------------------------------
create or replace function public.zella_support_chat_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare r record; n_quiet integer := 0; n_deleted integer := 0;
begin
  for r in select id, status from public.support_chats
            where (status = 'assistant' and last_message_at < now() - interval '24 hours')
               or (status in ('waiting', 'team') and last_message_at < now() - interval '7 days')
            order by last_message_at limit 500 for update skip locked loop
    perform public.zella_support_chat_add(r.id, 'system', 'This chat was closed because it was quiet for a while', null, null, false, '[]'::jsonb, false);
    update public.support_chats set status = 'closed', closed_at = now(), closed_by = 'system', claim_token = null where id = r.id;
    perform public.zella_resolve_platform_alerts('support_chat_waiting', null, r.id::text, 'Closed after a quiet while');
    n_quiet := n_quiet + 1;
  end loop;
  -- leases a crashed assistant call left behind
  update public.support_chats set claim_token = null, claimed_at = null, claimed_seq = null
   where claim_token is not null and claimed_at < now() - interval '5 minutes';
  -- a year after closing, the chat and its messages go
  with gone as (delete from public.support_chats where status = 'closed' and closed_at < now() - interval '1 year' returning 1)
  select count(*) into n_deleted from gone;
  return jsonb_build_object('closed', n_quiet, 'deleted', n_deleted);
end $$;

do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_support_chat_sweep') then
    v_id := cron.schedule('zella_support_chat_sweep', '23 * * * *', 'select public.zella_support_chat_sweep()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_support_chat', 'created: cron zella_support_chat_sweep', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- 8. live updates on the screens (Supabase Realtime), when the publication exists; row security still decides who
-- receives a row. Recorded, so the rollback removes only what this file added.
do $$
declare t text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then return; end if;
  foreach t in array array['support_chats', 'support_chat_messages'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_support_chat', 'created: realtime ' || t, 'added by this migration', md5('created'))
      on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

-- grants: the person's and the team's functions for signed in people (each checks the caller); the rest server only
do $$
declare f text;
begin
  foreach f in array array['zella_support_chat_live()', 'zella_support_luhn(text)', 'zella_support_mask_cards(text)', 'zella_support_chat_rules(text,boolean,jsonb)',
      'zella_support_setting(text,jsonb)', 'zella_support_wait()', 'zella_support_chat_abuse(text)', 'zella_support_chat_abuse_handle(uuid,uuid,text)',
      'zella_help_article_json(public.help_articles,boolean)', 'zella_help_article_log(public.help_articles,text)', 'zella_help_seed_article(text,text,text,text,text,text)',
      'zella_support_reason_words(text)', 'zella_support_chat_bind(uuid)', 'zella_support_chat_add(uuid,text,text,uuid,text,boolean,jsonb,boolean)',
      'zella_support_chat_escalate_to(uuid,text)', 'zella_support_message_json(public.support_chat_messages)', 'zella_support_chat_json(public.support_chats)',
      'zella_support_chat_view(uuid,boolean)', 'zella_support_assistant_claim(uuid)', 'zella_support_assistant_report(uuid,uuid,jsonb)',
      'zella_support_admin_name(uuid)', 'zella_support_chat_audit(public.support_chats,text,jsonb)', 'zella_support_chat_sweep()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_support_chat_open(text)', 'zella_support_chat_mine()', 'zella_support_chat_send(text,text)', 'zella_support_chat_escalate(text)',
      'zella_support_chat_close()', 'zella_support_chat_rate(uuid,text)', 'zella_admin_support_chats(text,text,integer)', 'zella_admin_support_chat_get(uuid)',
      'zella_admin_support_chat_join(uuid,boolean)', 'zella_admin_support_chat_leave(uuid)', 'zella_admin_support_chat_post(uuid,text,boolean)',
      'zella_admin_support_chat_close(uuid)', 'zella_admin_support_chat_context(uuid)', 'zella_admin_help_articles(text,text,text)',
      'zella_admin_help_article_get(uuid)', 'zella_admin_help_article_save(uuid,text,text,text,text,text,text)', 'zella_admin_help_article_publish(uuid)',
      'zella_admin_help_article_archive(uuid)', 'zella_admin_help_article_restore(uuid,uuid)', 'zella_admin_assistant_settings()',
      'zella_admin_assistant_settings_save(jsonb)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

-- the end state: every owned function is this file's version
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_support_chat_live()": "b0482f29dc984e3f5176158c597b91bf",
    "public.zella_support_luhn(text)": "8d7319404c16be0a93d9dc7d86405808",
    "public.zella_support_mask_cards(text)": "1f7f152f7ea28189c6f1ea85e7e0476f",
    "public.zella_support_chat_rules(text,boolean,jsonb)": "e96a462430aa30b32a520f188221f843",
    "public.zella_support_reason_words(text)": "d6f6b03db799a159a72d8f09561e7902",
    "public.zella_support_chat_bind(uuid)": "64e97ee411254cb089a763a27a5881d7",
    "public.zella_support_chat_add(uuid,text,text,uuid,text,boolean,jsonb,boolean)": "7f21aece5d4eeb81a10ee5d478848772",
    "public.zella_support_chat_escalate_to(uuid,text)": "3b24a75b3bb7668beb82770b3870bda7",
    "public.zella_support_message_json(public.support_chat_messages)": "06281ef45f4a6e2d29d18ca0535746b9",
    "public.zella_support_chat_json(public.support_chats)": "9fbdf984d43a039ddbe951d92753bd1e",
    "public.zella_support_chat_view(uuid,boolean)": "ebd6de9408343be9a932db0d998b3bd5",
    "public.zella_support_chat_open(text)": "784ed4b0ec79a29964a2d50e2ca89dc3",
    "public.zella_support_chat_mine()": "16478059341156a6c8627e9b551ee3bf",
    "public.zella_support_chat_send(text,text)": "2650a5528199406a08967b78ae4a7bc5",
    "public.zella_support_chat_escalate(text)": "bd56cb950893b2d9b19d34b2bbe32fcd",
    "public.zella_support_chat_close()": "462fc6f5b973f883e7301e120b8db221",
    "public.zella_support_chat_rate(uuid,text)": "5f8b03bf4943dafbc67e81519509ddf8",
    "public.zella_support_assistant_claim(uuid)": "a46c1c31bd54cef204f79c1e0512fe30",
    "public.zella_support_assistant_report(uuid,uuid,jsonb)": "c8ab7130d460c07a96126e577f4c298b",
    "public.zella_support_admin_name(uuid)": "8123dae0ba61b8384672cfea79ac617d",
    "public.zella_support_chat_audit(public.support_chats,text,jsonb)": "6583556e0d0b2c10ed2c22cc7cc447d5",
    "public.zella_admin_support_chats(text,text,integer)": "c1a4502b4b06fe3993121fc22479d682",
    "public.zella_admin_support_chat_get(uuid)": "a86cdefc923016f81c005a40d0f65e62",
    "public.zella_admin_support_chat_join(uuid,boolean)": "190f0ec675262015915a3764490bc371",
    "public.zella_admin_support_chat_leave(uuid)": "67ff2dfd6b6ea2a051fe3970134f2f94",
    "public.zella_admin_support_chat_post(uuid,text,boolean)": "9b86b60937688970f357f6715a7ea1e9",
    "public.zella_admin_support_chat_close(uuid)": "e3253c36051271b79f26c4eb4b81aeff",
    "public.zella_admin_support_chat_context(uuid)": "7ffca3105ea109a47271a7d7554531f5",
    "public.zella_support_setting(text,jsonb)": "cf7de75a05f76058323e5430bd9f82c1",
    "public.zella_support_wait()": "1050f90f5393d480d3a2d6300eee05e2",
    "public.zella_support_chat_abuse(text)": "010e24677d585f4df1d1c32c67fb21ea",
    "public.zella_support_chat_abuse_handle(uuid,uuid,text)": "d4a94b5fcedc8dcd539f48ac53b7023c",
    "public.zella_help_article_json(public.help_articles,boolean)": "b87419a2b21af85c7463de91e6da11b1",
    "public.zella_help_article_log(public.help_articles,text)": "cfd1ece32ecaae708f5d53e870c7a4a9",
    "public.zella_admin_help_articles(text,text,text)": "41dfd341a34ee9923775b351022bd220",
    "public.zella_admin_help_article_get(uuid)": "33888844dc7e8ac81ea82a98d73eb746",
    "public.zella_admin_help_article_save(uuid,text,text,text,text,text,text)": "ebfa78da3790b70342163a98c3b72cc8",
    "public.zella_admin_help_article_publish(uuid)": "79075e9dc12894c6b5faf2709dc2992e",
    "public.zella_admin_help_article_archive(uuid)": "a7736ebb326226a3ded699f2241b7436",
    "public.zella_admin_help_article_restore(uuid,uuid)": "1d22c1726eac3902421e93f85dfb9017",
    "public.zella_help_seed_article(text,text,text,text,text,text)": "7ae71735fb8b91bc12e3c523fafea793",
    "public.zella_admin_assistant_settings()": "dc0510861e02fa8fe981b138e2fcc899",
    "public.zella_admin_assistant_settings_save(jsonb)": "0677030534784f11ae4983f4e4be1ee2",
    "public.zella_support_chat_sweep()": "a96c472b27f12e81067c190049a563dd"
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
