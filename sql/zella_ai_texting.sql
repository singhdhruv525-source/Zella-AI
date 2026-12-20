-- Zella Voice: two way AI texting, the server rules (architecture §14.3, REQ-MSG-40 to REQ-MSG-47; owner approval to
-- start, 15 Dec 2026; owner decisions D-313 (plans, Custom per business); NN-3, NN-6, NN-8, ARC-2, ARC-4,
-- ARC-7, ARC-8, TEN-1 to TEN-13, COM-1, COM-3, COM-7, COM-12, AI-1, AI-3, AI-6, AI-13, BIL-9, DB-1 to DB-4, DB-13).
-- A customer replies by text and the AI receptionist answers, with the same tools and rules it uses on calls. Built
-- behind two switches that stay off: nothing is texted by this file or by anything it adds while either is off.
--
-- Purpose:
--   1. Who may have it (D-313). The price list's ai_texting add-on decides it for the business's plan tier,
--      read from the CURRENT catalog version, never pinned: availability 'included' (Apex) = allowed; 'price' (Core,
--      Nova, $19 a month) = allowed only with the business's ai_texting add-on chosen or active; 'contract' (Custom) =
--      allowed only when the business's saved Custom plan includes it; no row or 'not_available' = not offered.
--      The Custom plan's choice is a new column business_plans.ai_texting (default false), taken from the Custom plan's
--      values: zella_plan_evaluate_internal accepts "ai_texting" (true only for Custom; exact text replacement, original
--      archived), and a BEFORE INSERT trigger copies it from the approved custom_plan_requests row into the plan version
--      (the plan rows themselves stay immutable). Core, Nova and Apex plan rows always carry false.
--   2. business_ai_texting: one row per business (business_id, TEN-1): the business's own switch (enabled, default
--      off), whether the AI may book, move and cancel by text, and the most AI replies per conversation per hour (1 to
--      5, default 3; REQ-MSG-42's loop guard). Row security on; owners, admins and managers read it; only the server
--      writes it (zella_setup_save_ai_texting).
--   3. The platform switch ai_texting_live (platform_settings, false), in live_switch_catalog, so it is turned on only
--      by two people (zella_live_switches.sql), and turned off by one.
--   4. Setup reads and saves (server only, the Create Business wizard's Automations step through owner-provision-business):
--      zella_setup_load_ai_texting(actor, business) and zella_setup_save_ai_texting(actor, business, input, context).
--      Refusals: INVALID_INPUT, NOT_FOUND, NOT_ALLOWED (zella_setup_save_authorize), PLAN_NOT_INCLUDED, REGULATED_STAFF_ONLY,
--      TEXTING_NOT_LIVE (switching on while ai_texting_live is off; a setting already on stays on and can be switched off).
--      Every save writes an audit row with the values before and after (DB-13).
--   5. The work queue ai_text_replies (ARC-4): one row per inbound text of a business that has the switch on, unique
--      per inbound message (REQ-MSG-42: exactly one reply). Made by an AFTER INSERT trigger on sms_messages, so the
--      existing inbound path (zella_receive_inbound_sms, zella_handle_inbound_sms_keyword) is not changed and STOP is
--      still handled first, by it (REQ-MSG-41, NN-8). STOP, START and HELP never make a row; the trigger never fails the
--      inbound insert (any error is a platform alert), so an opt-out is never lost. It threads the text into the
--      customer's open text conversation (made with the AI as its owner when there is none), so the team sees it in
--      the inbox. A text from a number that isn't a customer yet is saved as a new lead (source text_message, lead stage
--      new) and answered as any other (owner, 16 Dec 2026, D-314); with AI texting off nothing changes for it.
--   6. zella_ai_text_claim(limit) (server only, SKIP LOCKED, at most 50): decides each due row in the database:
--      business not active; opted out (zella_can_contact); the team owns the conversation (conversations.ai_handled
--      false: a team member took over or replied, zella_inbox_handover; the AI stays silent until a person hands it
--      back with zella_inbox_handover(conversation, true));
--      the business switch off; message only mode; a regulated industry (handed to the team, REQ-MSG-44); not in the
--      plan; the hourly reply cap (handed to the team); the text allowance used (zella_message_gate); texting not ready
--      (no own number or registration not approved, zella_text_sender); either switch off (dry run with the reason);
--      the contact window (COM-3: a reply to the customer's own text goes at once, zella_contact_window 'immediate'; at
--      night too, owner, 16 Dec 2026, D-314: the claim says whether the business is open, and when it is closed the AI
--      says so and offers to book or take a message).
--      Keyword replies (owner, 16 Dec 2026, D-314, "AI answers all"): while the AI really answers a customer's texts
--      (zella_ai_text_answers), a keyword rule's own reply task (CONFIRM, a new time, after hours) is kept as skipped,
--      outcome ai_answers (zella_ai_text_keyword_trg on followup_tasks): its action still happens (an appointment
--      confirmed, the team told), and the claim tells the AI what it did (keywordActions). STOP, START and HELP stay
--      with the carrier's compliance path, before any AI; the AI never texts a number that opted out.
--      Only a row that passes everything is handed to the worker, with a claim token valid 2 minutes and the context it
--      needs (business name, customer's first name, the conversation's last 10 messages of the last 7 days).
--   7. zella_ai_text_tool(item, token, tool, action, args): the call tools, bound to the claimed row's business and
--      verified sender (TEN-4, TEN-13): 'booking' (zella_ai_booking: availability, book) and 'manage_booking'
--      (zella_ai_manage_booking: find, reschedule, cancel; the confirmation code rule applies as on calls). The phone or
--      caller number always comes from the inbound text, never from the AI's arguments. Book, move and cancel are
--      refused when the business turned bookings by text off. Each result is logged on the row (no personal data).
--   8. zella_ai_text_report(item, token, outcome): 'reply' queues exactly one text through the same path as a typed
--      inbox reply (zella_sms_queue_reply: opt-out, the stop line rule D-245/D-250, the business's own number and the
--      dry run while texting is off are applied when it is sent, by zella_prepare_sms and the sender); a reply that says
--      a booking changed is refused (BOOKING_NOT_CONFIRMED) unless a book, move or cancel tool call on this row
--      succeeded (REQ-MSG-43, AI-3); a team takeover during the work wins (no text). 'handover' (angry, sensitive,
--      complex, uncertain, asked_for_person, emergency, with an optional note for the team): the AI pauses, the
--      conversation is the team's, a staff notification record is made (in app; nothing is sent by this file).
--      'failed': retried with a growing delay, then a dead letter and a platform alert (AUT-5).
--   9. zella_sms_queue_reply: the text part of zella_inbox_reply moved into one function both use (ARC-7).
--      zella_inbox_reply is replaced with a version that calls it (same checks, same errors, same rows; original archived).
--  10. Metering (REQ-MSG-47, BIL-9, CST-1): each AI reply records usage_records usage_type 'ai_text_reply' (no charge:
--      only 'ai_call' rows are charged); the text itself counts against the plan's text allowance like every text.
--  11. The reply worker is woken by the text (the owner's rule: every automation is event based; ARCHITECTURE §15):
--      a new work item calls the n8n reply worker at once (zella_kick_ai_text_replies, once per statement, never able
--      to fail the insert), a once a minute job is only the safety net (zella_ai_text_replies), and texts waiting more
--      than 5 minutes raise one platform alert (zella_ai_text_queue_check). Customer replies have their own queue,
--      apart from reminders and other bulk texting. The trigger and the job are created switched OFF; the worker is
--      called the way every n8n worker is (n8n_base_url, the vault secret zella_n8n_secret, n8n_dispatch_enabled).
--
-- Version guard (DB-3): every function this file calls or replaces must be production's version (md5 read from the
-- isolated copy of production, tests/lib/build_live.sh, 15 Dec 2026), or already this file's; each new function must be
-- absent or exactly this file's. Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Who can do what after it: the server (service_role) runs the setup, queue and tool functions; owners, admins and
-- managers read their own business's settings and queue rows; nobody signed in writes either table; staff take over and
-- hand back with the existing inbox functions.
-- Order: after zella_pricing_v12 (its ai_texting add-on rows; without them every plan reads "not offered").
-- Verify: tests/ai_texting/run.sh (isolated local test database only).
-- Rollback (DB-4, NN-10): sql/rollback/zella_ai_texting_rollback.sql, exact; refuses while any ai_text_replies row exists
-- or a business_plans row carries ai_texting true (customer and plan data are never deleted).
-- Needs the owner's approval before it is applied (NN-4). Turning ai_texting_live on is a separate step for both
-- owners (NN-3), and only after the worker and the AI evaluation set exist (AI-15, AI-16).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare item record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.live_switch_catalog') is null
     or to_regclass('public.pricing_addon_plans') is null or to_regclass('public.business_addons') is null
     or to_regclass('public.custom_plan_requests') is null or to_regclass('public.usage_records') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for item in select * from (values
    ('public.zella_inbox_reply(uuid,text,text)', 'de7d6a964ff070b3dc35a71447a165ca', '8d3db8543bbbbfc915136ab877fbf71f'),
    ('public.zella_plan_evaluate_internal(jsonb)', '8374ce32766ae16d1f6f23f7edf5b098', 'd31217fb126732245ae40889bf38f6cb'),
    ('public.zella_inbox_handover(uuid,boolean,uuid)', '35bd085ecfa6b103b9734bb8b2ebb43f', null),
    ('public.zella_inbox_conv(uuid)', 'fe6a8bce42a583c187b5c38edfceb310', null),
    ('public.zella_setup_save_authorize(uuid)', 'b2d51cd6db1ad6435647bb7d895ec67d', null),
    ('public.zella_text_sender(uuid)', '17b86c9c2803653f762215b0d507de75', null),
    ('public.zella_contact_window(text,uuid,uuid,timestamptz,uuid,time,time)', '4f90f61f7b64b1423e7500e6cf5a68ec', null),
    ('public.zella_sms_stop_keyword(text)', '0276cafa78919152e37bccd086becb50', null),
    ('public.zella_handle_inbound_sms_keyword(uuid,text,text)', '8edd6d1e4963e5c3e1bbb7474b543e00', null),
    ('public.zella_receive_inbound_sms(text,text,text,text)', 'bebfccdb3557921a25fd7c8b78aa89f1', null),
    ('public.zella_business_open(uuid,timestamp with time zone)', 'de75f600847bcbe2dff5f2574619f50e', null),
    ('public.zella_sms_e164(text)', 'fef9a91ba4db8e2acfdefb966ac3dbba', null),
    ('public.zella_setting(text,jsonb)', '6d3e55c3b42ff90f053a7320d6945e6e', null),
    ('public.zella_brain_context(uuid)', 'dc1b2a0247fd05cffd11698fccd9ea9b', null),
    ('public.zella_brain_search(uuid,text,integer)', 'c02c9bf89c19c585cbff98da3c145240', null),
    ('public.zella_ai_booking(text,uuid,text,jsonb)', '3241f334d1adcdbad549a465e3c57e6e', '66f76c38e5cccbcaf1244ddd42631b15'),
    ('public.zella_ai_manage_booking(text,uuid,text,jsonb)', '4e44bde81572948e1df7dc516f1c8e14', '6495116f0458a0dfca123450a988767b'),
    ('public.zella_message_only(uuid)', '176ea134ef1067b01619d89c5ff4decd', null),
    ('public.zella_billing_plan_current(uuid)', '5c7df01ae4b8677d8a9ba9c26ed6e1ff', 'f43971ed6a43fadfef9c775609be3137'),
    ('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)', 'b8220d3a9794169b0a7e28ec0d14546b', null),
    ('public.zella_can_contact(uuid,uuid,text,text)', 'db66f83dd854c97d30c5ee08b6b310db', null),
    ('public.zella_message_gate(uuid,text,text)', '24229c6249e231969e280c7de614474c', null),
    ('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)', '5621f2af7308bd91ebba81e5052fd570', null),
    ('public.zella_sms_add_stop_line(text,text)', '87c62bc8b15e85df639ba4917bb958ab', null),
    ('public.zella_sms_has_stop_line(text,text)', '8bbcfe7e53dac3416816c28b773c14e5', null),
    ('public.zella_sms_stop_line_key(uuid,text)', '2250885d191adc68daeb784d0546e75a', null)
  ) as expected(signature, checksum, after_checksum) loop
    -- after_checksum: for a function this file replaces, its own result (a second run); for one it only calls, the
    -- version the files queued before this one leave (zella_ai_dates, zella_plan_change_on_effect and others)
    if to_regprocedure(item.signature) is null
       or md5(pg_get_functiondef(to_regprocedure(item.signature))) not in (item.checksum, coalesce(item.after_checksum, item.checksum)) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', item.signature;
    end if;
  end loop;
  -- the functions this file adds: absent, or exactly this file's
  for item in select * from (values
    ('public.zella_ai_texting_offer(uuid)', '97ece46ca1492a8e3275e8cdc4559e7d'),
    ('public.zella_ai_texting_state(uuid)', '9b15e1d65cd9bd7e77cb13984cdfdfed'),
    ('public.zella_setup_load_ai_texting(uuid,uuid)', 'e201af951ef477a650b3b2a08e5c04a7'),
    ('public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb)', '4df7c9143ae5ca07009defdc64fc6e87'),
    ('public.zella_business_plans_ai_texting_trg()', '2696b546d75cc15dd50103e6754f8dbb'),
    ('public.zella_ai_text_enqueue_trg()', '394fd4e49d6959055fb53e88aee32155'),
    ('public.zella_ai_text_decide(uuid)', '7407e4d40a16b4848ae3e95ad9cbf265'),
    ('public.zella_ai_text_handover(uuid,text,text)', '8b9dc5670d9b971f95f159997f016db0'),
    ('public.zella_ai_text_claim(integer)', '079df751c75969257f666fae8d0b67f9'),
    ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', 'c4a5b624394b61adab3bedd31398f805'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '439b9cf983c4cc351045a1b4af83c2f5'),
    ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '411ce017d690e0b3a632e1e0c4aa5de5'),
    ('public.zella_ai_text_answers(uuid,uuid)', '9141514d019674dbdceb072f1f2efbcf'),
    ('public.zella_ai_text_keyword_trg()', '14f0727aaa5df2b6e2c61ef905931bb7'),
    ('public.zella_dispatch_ai_text_replies()', 'e5f262bdb8f0f1a3002fbc82ff44fd13'),
    ('public.zella_kick_ai_text_replies()', '49cd497f6c04525f951f95348eeb41aa'),
    ('public.zella_ai_text_queue_check()', '7f92495a4c851195e1f42fbedc7fabe0')
  ) as expected(signature, checksum) loop
    if to_regprocedure(item.signature) is not null and md5(pg_get_functiondef(to_regprocedure(item.signature))) <> item.checksum then
      raise exception 'VERSION_MISMATCH: % is not this file''s version', item.signature;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The Custom plan's choice (D-313)
-- ---------------------------------------------------------------------------------------------------------------
alter table public.business_plans add column if not exists ai_texting boolean not null default false;
comment on column public.business_plans.ai_texting is
  'Two way AI texting included in this plan version: only a Custom plan may say true (its own choice, D-313); Apex includes it through the price list, Core and Nova through the add-on.';

create or replace function pg_temp.zella_ai_texting_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_ai_texting', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;
do $$ begin
  perform pg_temp.zella_ai_texting_swap('public.zella_plan_evaluate_internal(jsonb)', '8374ce32766ae16d1f6f23f7edf5b098',
    E'  if p_values ? ''contact_limits'' and jsonb_typeof(p_values -> ''contact_limits'') <> ''object'' then e := e || ''contact_limits''::text; end if;\n',
    E'  if p_values ? ''contact_limits'' and jsonb_typeof(p_values -> ''contact_limits'') <> ''object'' then e := e || ''contact_limits''::text; end if;\n'
    || E'  /* zella_ai_texting: two way AI texting is a Custom plan''s own choice (owner, 15 Dec 2026); Core, Nova and Apex never carry it */\n'
    || E'  if coalesce(jsonb_typeof(p_values -> ''ai_texting''), ''null'') = ''null'' then\n'
    || E'    if p_values ->> ''tier'' = ''custom'' then v := v || jsonb_build_object(''ai_texting'', false); end if;\n'
    || E'  elsif jsonb_typeof(p_values -> ''ai_texting'') <> ''boolean''\n'
    || E'        or ((p_values ->> ''ai_texting'')::boolean and p_values ->> ''tier'' is distinct from ''custom'') then\n'
    || E'    e := e || ''ai_texting''::text;\n'
    || E'  elsif p_values ->> ''tier'' = ''custom'' then\n'
    || E'    v := v || jsonb_build_object(''ai_texting'', (p_values ->> ''ai_texting'')::boolean);\n'
    || E'  end if;\n');
end $$;

-- a Custom plan version takes the choice from the approved request it was made from (zella_admin_custom_plan_decide
-- writes idempotency_key 'custom:<request id>'); every other tier is false
create or replace function public.zella_business_plans_ai_texting_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v boolean;
begin
  if new.tier is distinct from 'custom' then
    new.ai_texting := false;
  elsif coalesce(new.idempotency_key, '') like 'custom:%' then
    select case when jsonb_typeof(r.plan_values -> 'ai_texting') = 'boolean' then (r.plan_values ->> 'ai_texting')::boolean end into v
      from public.custom_plan_requests r
     where r.business_id = new.business_id and r.id::text = substr(new.idempotency_key, 8);
    new.ai_texting := coalesce(v, false);
  end if;
  return new;
end $$;
drop trigger if exists zella_business_plans_ai_texting on public.business_plans;
create trigger zella_business_plans_ai_texting before insert on public.business_plans
  for each row execute function public.zella_business_plans_ai_texting_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Settings and the platform switch
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.business_ai_texting (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  enabled boolean not null default false,
  bookings_by_text boolean not null default true,
  max_replies_per_hour integer not null default 3 check (max_replies_per_hour between 1 and 5),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);
comment on table public.business_ai_texting is
  'Two way AI texting settings per business: its own switch (off by default), bookings by text, and the most AI replies per conversation per hour. Written only by zella_setup_save_ai_texting.';
alter table public.business_ai_texting enable row level security;
revoke all on public.business_ai_texting from public, anon, authenticated;
grant select on public.business_ai_texting to authenticated;
grant all on public.business_ai_texting to service_role;
drop policy if exists business_ai_texting_read on public.business_ai_texting;
create policy business_ai_texting_read on public.business_ai_texting for select to authenticated
  using (public.zella_has_role(business_id, array['owner', 'admin', 'manager']));
drop policy if exists zella_mfa_required on public.business_ai_texting;
create policy zella_mfa_required on public.business_ai_texting as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));

insert into public.platform_settings (key, value) values ('ai_texting_live', 'false'::jsonb) on conflict (key) do nothing;
insert into public.live_switch_catalog (key, sort) values ('ai_texting_live', 200) on conflict (key) do nothing;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The work queue (ARC-4)
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.ai_text_replies (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  conversation_id uuid not null,
  inbound_sms_id uuid not null,
  customer_id uuid,
  status text not null default 'pending'
    check (status in ('pending', 'claimed', 'done', 'skipped', 'dry_run', 'handed_over', 'dead_letter', 'cancelled')),
  reason text check (reason is null or reason ~ '^[a-z][a-z_]{1,59}$'),
  handover_note text check (handover_note is null or length(handover_note) <= 500),
  attempts integer not null default 0 check (attempts between 0 and 20),
  max_attempts integer not null default 3 check (max_attempts between 1 and 10),
  due_at timestamptz not null default now(),
  claim_token uuid,
  claimed_at timestamptz,
  claim_expires_at timestamptz,
  tool_log jsonb not null default '[]'::jsonb check (jsonb_typeof(tool_log) = 'array'),
  reply_sms_id uuid,
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- REQ-MSG-42: exactly one AI reply per inbound text
  constraint ai_text_replies_one_per_inbound unique (inbound_sms_id),
  constraint ai_text_replies_business_id_id_key unique (business_id, id),
  constraint ai_text_replies_claim_check check ((status = 'claimed') = (claim_token is not null and claim_expires_at is not null)),
  -- TEN-5: every link stays inside the business
  constraint ai_text_replies_conversation_same_biz foreign key (business_id, conversation_id)
    references public.conversations(business_id, id) on delete cascade,
  constraint ai_text_replies_inbound_same_biz foreign key (business_id, inbound_sms_id)
    references public.sms_messages(business_id, id) on delete cascade,
  constraint ai_text_replies_reply_same_biz foreign key (business_id, reply_sms_id)
    references public.sms_messages(business_id, id),
  constraint ai_text_replies_customer_same_biz foreign key (business_id, customer_id)
    references public.customers(business_id, id)
);
comment on table public.ai_text_replies is
  'Two way AI texting work items: one per inbound text of a business with AI texting on, claimed by the AI worker (SKIP LOCKED), each ending as done, skipped, dry_run, handed_over, dead_letter or cancelled with its reason.';
create index if not exists ai_text_replies_due_idx on public.ai_text_replies (due_at) where status = 'pending';
create index if not exists ai_text_replies_claimed_idx on public.ai_text_replies (claim_expires_at) where status = 'claimed';
create index if not exists ai_text_replies_conversation_idx on public.ai_text_replies (business_id, conversation_id, created_at);
create index if not exists ai_text_replies_customer_idx on public.ai_text_replies (business_id, customer_id);
create index if not exists ai_text_replies_reply_idx on public.ai_text_replies (business_id, reply_sms_id);
alter table public.ai_text_replies enable row level security;
revoke all on public.ai_text_replies from public, anon, authenticated;
grant select on public.ai_text_replies to authenticated;
grant all on public.ai_text_replies to service_role;
drop policy if exists ai_text_replies_read on public.ai_text_replies;
create policy ai_text_replies_read on public.ai_text_replies for select to authenticated
  using (public.zella_has_role(business_id, array['owner', 'admin', 'manager']));
drop policy if exists zella_mfa_required on public.ai_text_replies;
create policy zella_mfa_required on public.ai_text_replies as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Who may have it, and the settings as the setup step shows them
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_ai_texting_offer(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; v_cat text; ap public.pricing_addon_plans; a public.pricing_addons; v_offer text; v_addon boolean;
begin
  b := public.zella_billing_plan_current(p_business_id);
  select version into v_cat from public.pricing_catalog_versions where is_current;
  if b.id is not null and v_cat is not null then
    select * into ap from public.pricing_addon_plans where catalog_version = v_cat and addon_code = 'ai_texting' and plan_code = 'plan_' || b.tier;
    select * into a from public.pricing_addons where catalog_version = v_cat and addon_code = 'ai_texting';
  end if;
  v_addon := exists (select 1 from public.business_addons x where x.business_id = p_business_id and x.addon_code = 'ai_texting'
                      and x.status in ('chosen', 'active') and (x.stop_at is null or x.stop_at > now()));
  v_offer := case ap.availability
               when 'included' then 'included'
               when 'price' then 'addon'
               when 'contract' then case when coalesce(b.ai_texting, false) then 'included' else 'custom_not_included' end
               else 'not_offered' end;
  return jsonb_build_object('offer', v_offer, 'plan', b.tier,
    'allowed', v_offer = 'included' or (v_offer = 'addon' and v_addon),
    'addonActive', v_addon,
    'addonPriceMinor', case when v_offer = 'addon' then coalesce(ap.price_cents, a.price_cents) end,
    'currency', coalesce(a.currency, 'USD'));
end $$;

create or replace function public.zella_ai_texting_state(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.business_ai_texting; o jsonb := public.zella_ai_texting_offer(p_business_id); v_sender jsonb := public.zella_text_sender(p_business_id);
begin
  select * into s from public.business_ai_texting where business_id = p_business_id;
  return jsonb_build_object(
    'offer', o ->> 'offer', 'plan', o -> 'plan', 'addonPriceMinor', o -> 'addonPriceMinor', 'currency', o ->> 'currency',
    'addonActive', (o ->> 'addonActive')::boolean,
    'enabled', coalesce(s.enabled, false), 'bookingsByText', coalesce(s.bookings_by_text, true),
    'maxRepliesPerHour', coalesce(s.max_replies_per_hour, 3),
    'regulated', coalesce((select i.regulated from public.businesses b join public.industries i on i.id = b.industry_id where b.id = p_business_id), false),
    'platformLive', coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false),
    'textingReady', jsonb_build_object('registrationApproved', v_sender ->> 'registration' = 'approved',
                                       'numberActive', v_sender ->> 'number' is not null));
end $$;

create or replace function public.zella_setup_load_ai_texting(p_actor uuid, p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor);
begin
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  return public.zella_ai_texting_state(p_business_id);
end $$;

create or replace function public.zella_setup_save_ai_texting(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_before jsonb; v_after jsonb; o jsonb;
begin
  if jsonb_typeof(p_input) is distinct from 'object'
     or exists (select 1 from jsonb_object_keys(p_input) k where k not in ('enabled', 'bookingsByText', 'maxRepliesPerHour'))
     or jsonb_typeof(p_input -> 'enabled') is distinct from 'boolean'
     or jsonb_typeof(p_input -> 'bookingsByText') is distinct from 'boolean'
     or jsonb_typeof(p_input -> 'maxRepliesPerHour') is distinct from 'number'
     or (p_input ->> 'maxRepliesPerHour') !~ '^[1-5]$' then
    raise exception 'INVALID_INPUT';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select jsonb_build_object('enabled', s.enabled, 'bookingsByText', s.bookings_by_text, 'maxRepliesPerHour', s.max_replies_per_hour)
    into v_before from public.business_ai_texting s where s.business_id = p_business_id;
  if (p_input ->> 'enabled')::boolean then
    -- never switched on while Zella Voice texting isn't live; a setting already on stays on and can be switched off
    -- (CodeAnt on #846)
    if not coalesce((v_before ->> 'enabled')::boolean, false)
       and not coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false) then
      raise exception 'TEXTING_NOT_LIVE';
    end if;
    if coalesce((select i.regulated from public.industries i where i.id = b.industry_id), false) then raise exception 'REGULATED_STAFF_ONLY'; end if;
    o := public.zella_ai_texting_offer(p_business_id);
    if not coalesce((o ->> 'allowed')::boolean, false) then raise exception 'PLAN_NOT_INCLUDED' using detail = o ->> 'offer'; end if;
  end if;
  insert into public.business_ai_texting as s (business_id, enabled, bookings_by_text, max_replies_per_hour, updated_by, updated_at)
  values (p_business_id, (p_input ->> 'enabled')::boolean, (p_input ->> 'bookingsByText')::boolean, (p_input ->> 'maxRepliesPerHour')::int, v_actor, now())
  on conflict (business_id) do update set enabled = excluded.enabled, bookings_by_text = excluded.bookings_by_text,
    max_replies_per_hour = excluded.max_replies_per_hour, updated_by = excluded.updated_by, updated_at = now();
  v_after := jsonb_build_object('enabled', (p_input ->> 'enabled')::boolean, 'bookingsByText', (p_input ->> 'bookingsByText')::boolean,
                                'maxRepliesPerHour', (p_input ->> 'maxRepliesPerHour')::int);
  if v_before is distinct from v_after then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, v_actor, 'ai_texting.settings_updated', 'business', p_business_id, v_before,
            v_after || jsonb_build_object('context', case when jsonb_typeof(p_context) = 'object' then p_context else '{}'::jsonb end));
  end if;
  return public.zella_ai_texting_state(p_business_id);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. A typed reply and an AI reply go through one text path (ARC-7): zella_inbox_reply's text part, unchanged
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_sms_queue_reply(p_business_id uuid, p_customer_id uuid, p_conversation_id uuid, p_body text) returns uuid
language plpgsql security definer set search_path = public as $$
declare p public.customers; v_biz public.businesses; v_text text; v_lang text; v_add boolean; v_key text; v_reserved boolean := false; v_sms uuid;
begin
  select * into p from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then raise exception 'NO_RECIPIENT'; end if;
  if coalesce(p.do_not_contact, false) or coalesce(p.do_not_sms, false) then raise exception 'OPTED_OUT'; end if;
  if nullif(trim(coalesce(p.phone, '')), '') is null then raise exception 'NO_RECIPIENT'; end if;
  select * into v_biz from public.businesses where id = p_business_id;
  -- zella_sms_stop_line (owner D-245 (b)): the stop line at most once per business, number and the business's local
  -- day, in its language, only when the reply lacks it; the day's row decides it, race-free
  v_text := trim(p_body);
  -- every reply fits in one text of 1600 characters, with or without the line (CodeAnt P2s on #727): the sender's
  -- words are never cut
  if length(v_text) > 1600 then raise exception 'MESSAGE_TOO_LONG'; end if;
  v_lang := coalesce((select l.primary_language from public.business_languages l where l.business_id = p_business_id), 'en-US');
  -- the day is recorded by every reply, one that already carries the line too (CodeAnt P2 on #727), so a later reply
  -- that day never adds it again; the line is added only to the day's first reply, and only when that reply lacks it
  begin
    -- only what's needed (PRV-4, PRV-5, SCL-3): a keyed hash of the business and the number (owner D-249), never the
    -- number, and this business's days older than two are purged here. The number is the full one (CodeAnt P2 on
    -- #727): all its digits, a ten digit US number with its leading 1, so two numbers that share their last ten digits
    -- never share a day
    delete from public.zella_sms_stop_line_days
     where business_id = p_business_id and local_day < (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date - 2;
    v_key := public.zella_sms_stop_line_key(p_business_id, p.phone);
    if v_key is null then
      v_add := true;   -- no key configured (D-249): every reply carries the line and no day is recorded (COM-7, NN-8)
    else
      insert into public.zella_sms_stop_line_days (business_id, number_hash, local_day)
      values (p_business_id, v_key, (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date)
      on conflict do nothing returning true into v_reserved;
      v_reserved := coalesce(v_reserved, false);   -- this reply reserved the day: its message is named on the row below
      -- the day counts as "line given" only once a reply with the line reached sent or delivered (confirmed_at, set by
      -- the release trigger; the coordinator's ruling on #727, COM-7, NN-8): until then every reply carries the line
      v_add := not exists (select 1 from public.zella_sms_stop_line_days d
                            where d.business_id = p_business_id and d.number_hash = v_key and d.confirmed_at is not null
                              and d.local_day = (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date);
    end if;
    if coalesce(v_add, false) and not public.zella_sms_has_stop_line(v_text, v_lang) then
      -- with the line the text must still fit in 1600 characters: the sender's words are never cut (CodeAnt P2 on #727)
      if length(public.zella_sms_add_stop_line(v_text, v_lang)) > 1600 then raise exception 'MESSAGE_TOO_LONG'; end if;
      v_text := public.zella_sms_add_stop_line(v_text, v_lang);
    end if;
  end;
  insert into public.sms_messages (business_id, customer_id, conversation_id, direction, status, from_number, to_number, message_body)
  values (p_business_id, p.id, p_conversation_id, 'outbound', 'queued', coalesce(v_biz.phone, ''), p.phone, v_text)
  returning id into v_sms;
  -- the day row names the reply that reserved it, so only that message releases it (CodeAnt P2 on #727; the
  -- coordinator's ruling (a)); same business, key and day, the row this transaction just wrote
  if v_reserved then
    update public.zella_sms_stop_line_days set message_id = v_sms
     where business_id = p_business_id and number_hash = v_key
       and local_day = (now() at time zone coalesce(v_biz.timezone, 'America/New_York'))::date;
  end if;
  return v_sms;
end $$;

do $$
declare d text := pg_get_functiondef('public.zella_inbox_reply(uuid,text,text)'::regprocedure);
begin
  if md5(d) = 'de7d6a964ff070b3dc35a71447a165ca' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_ai_texting', 'public.zella_inbox_reply(uuid,text,text)', d, md5(d)) on conflict (migration, signature) do nothing;
  end if;
end $$;
create or replace function public.zella_inbox_reply(p_conversation_id uuid, p_body text, p_subject text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.conversations; p public.customers; v_msg uuid; v_text text; v_sms uuid;
begin
  c := public.zella_inbox_conv(p_conversation_id);
  if nullif(trim(coalesce(p_body, '')), '') is null then raise exception 'MESSAGE_REQUIRED'; end if;
  if c.channel not in ('sms', 'email') then raise exception 'CHANNEL_NOT_SUPPORTED'; end if;
  if c.customer_id is null then raise exception 'NO_RECIPIENT'; end if;
  select * into p from public.customers where id = c.customer_id;
  if coalesce(p.do_not_contact, false) or (c.channel = 'sms' and coalesce(p.do_not_sms, false)) or (c.channel = 'email' and coalesce(p.do_not_email, false)) then
    raise exception 'OPTED_OUT';
  end if;
  if c.channel = 'sms' then
    -- one text path for typed and AI replies (zella_ai_texting, ARC-7): the stop line, the 1600 character limit and the row
    v_sms := public.zella_sms_queue_reply(c.business_id, p.id, c.id, p_body);
    select message_body into v_text from public.sms_messages where id = v_sms;
  else
    if nullif(trim(coalesce(p.email, '')), '') is null then raise exception 'NO_RECIPIENT'; end if;
    insert into public.email_messages (business_id, customer_id, conversation_id, direction, status, from_email, to_email, subject, body_text)
    values (c.business_id, p.id, c.id, 'outbound', 'queued', '', p.email, coalesce(nullif(trim(p_subject), ''), c.subject, 'Re: your message'), trim(p_body));
  end if;
  insert into public.conversation_messages (conversation_id, sender_type, message_type, content, metadata)
  values (c.id, 'agent', 'text', coalesce(v_text, trim(p_body)), jsonb_build_object('sent_by', auth.uid(), 'delivery', 'queued'))
  returning id into v_msg;
  update public.conversations set ai_handled = false, handover_at = coalesce(handover_at, now()), last_read_at = now(),
         assigned_to = coalesce(assigned_to, auth.uid()), status = 'open', updated_at = now() where id = c.id;
  return 'queued';
end $function$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. An inbound text becomes a work item (never fails the inbound insert: an opt-out is never lost, NN-8)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_ai_text_enqueue_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_conv uuid; v_word text; v_cust uuid := new.customer_id;
begin
  if new.direction is distinct from 'inbound' then return null; end if;
  -- STOP and the other keywords stay with zella_handle_inbound_sms_keyword, before any AI (REQ-MSG-41)
  v_word := upper(regexp_replace(trim(coalesce(new.message_body, '')), '[^A-Za-z]', '', 'g'));
  if public.zella_sms_stop_keyword(new.message_body) is not null or v_word in ('START', 'UNSTOP', 'HELP', 'INFO') then return null; end if;
  if not exists (select 1 from public.business_ai_texting s where s.business_id = new.business_id and s.enabled) then return null; end if;
  begin
    -- a number that isn't a customer yet: saved as a new lead, and the AI replies normally (owner, 16 Dec 2026, D-314)
    if v_cust is null then
      if public.zella_sms_e164(new.from_number) is null then return null; end if;
      insert into public.customers (business_id, phone, source, lead_stage)
      values (new.business_id, public.zella_sms_e164(new.from_number), 'text_message', 'new') returning id into v_cust;
      update public.sms_messages set customer_id = v_cust where id = new.id and business_id = new.business_id;
    end if;
    v_conv := new.conversation_id;
    if v_conv is null then
      select c.id into v_conv from public.conversations c
       where c.business_id = new.business_id and c.customer_id = v_cust and c.channel = 'sms' and c.status <> 'closed'
       order by c.last_message_at desc nulls last, c.created_at desc limit 1;
      if v_conv is null then
        insert into public.conversations (business_id, customer_id, channel, status, ai_handled)
        values (new.business_id, v_cust, 'sms', 'open', true) returning id into v_conv;
      end if;
      update public.sms_messages set conversation_id = v_conv where id = new.id and business_id = new.business_id;
    end if;
    insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, metadata)
    values (v_conv, new.business_id, 'customer', 'text', new.message_body, jsonb_build_object('sms_id', new.id));
    update public.conversations set last_message_at = now(), last_inbound_at = now(), status = 'open', updated_at = now() where id = v_conv;
    insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id)
    values (new.business_id, v_conv, new.id, v_cust)
    on conflict (inbound_sms_id) do nothing;
  exception when others then
    begin
      perform public.zella_platform_alert('ai_text_enqueue_failed', 'An inbound text was not given to the AI',
        'The text is kept and the team was told as usual; the AI did not see it.', 'warning', new.business_id,
        'ai_text_enqueue:' || new.id, jsonb_build_object('error', left(sqlerrm, 200)));
    exception when others then
      raise warning 'ai texting enqueue skipped for text %: %', new.id, sqlerrm;
    end;
  end;
  return null;
end $$;
drop trigger if exists zella_ai_text_enqueue on public.sms_messages;
create trigger zella_ai_text_enqueue after insert on public.sms_messages
  for each row execute function public.zella_ai_text_enqueue_trg();

-- whether the AI really answers this customer's texts now (owner, 16 Dec 2026, D-314: "AI answers all"): the business
-- has it on and in its plan, both switches are on, texting is ready, the industry isn't regulated, the business isn't
-- in message only mode, the customer can be texted and the team doesn't own the conversation. Only then a keyword
-- rule's own reply is left to the AI; otherwise the rule replies as before, so a customer is never left without one.
create or replace function public.zella_ai_text_answers(p_business_id uuid, p_customer_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select s.enabled from public.business_ai_texting s where s.business_id = p_business_id), false)
     and coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false)
     and coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false)
     and coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false)
     and public.zella_text_sender(p_business_id) ->> 'reason' is null
     and not coalesce((select i.regulated from public.businesses b join public.industries i on i.id = b.industry_id where b.id = p_business_id), false)
     and not public.zella_message_only(p_business_id)
     and p_customer_id is not null and public.zella_can_contact(p_business_id, p_customer_id, 'sms', 'transactional')
     and not exists (select 1 from public.conversations c where c.business_id = p_business_id and c.customer_id = p_customer_id
                       and c.channel = 'sms' and c.status <> 'closed' and not coalesce(c.ai_handled, false))
$$;
revoke all on function public.zella_ai_text_answers(uuid, uuid) from public, anon, authenticated;

-- a keyword rule's reply task (CONFIRM, a new time, after hours) is kept, as skipped with outcome ai_answers, while the
-- AI answers: its action (an appointment confirmed, the team told about a new time) still happens; only its text is
-- left to the AI, which is told about it. HELP's reply (reply_help) is the carrier's, never touched.
create or replace function public.zella_ai_text_keyword_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.channel = 'sms' and new.kind in ('reply_confirmed', 'reply_reschedule', 'reply_after_hours') and new.status = 'pending' then
    begin
      if public.zella_ai_text_answers(new.business_id, new.customer_id) then
        new.status := 'skipped'; new.outcome := 'ai_answers'; new.completed_at := now();
      end if;
    exception when others then
      raise warning 'ai texting keyword check skipped for task: %', sqlerrm;   -- the rule replies as before
    end;
  end if;
  return new;
end $$;
revoke all on function public.zella_ai_text_keyword_trg() from public, anon, authenticated;
drop trigger if exists zella_ai_text_keyword on public.followup_tasks;
create trigger zella_ai_text_keyword before insert on public.followup_tasks
  for each row execute function public.zella_ai_text_keyword_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 7. The rules, the claim, the tools and the report
-- ---------------------------------------------------------------------------------------------------------------
-- the team takes over: the AI pauses, the conversation is the team's (REQ-MSG-44, REQ-MSG-45, AI-6); a staff
-- notification record (in app; this file sends nothing)
create or replace function public.zella_ai_text_handover(p_item_id uuid, p_reason text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.ai_text_replies; v_words text;
begin
  select * into r from public.ai_text_replies where id = p_item_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_words := case p_reason
    when 'angry' then 'the customer sounds upset'
    when 'sensitive' then 'it is a sensitive topic'
    when 'complex' then 'it needs a person'
    when 'uncertain' then 'the AI was not sure of the answer'
    when 'asked_for_person' then 'the customer asked for a person'
    when 'emergency' then 'it may be urgent'
    when 'regulated_industry' then 'texts in this industry are answered by the team'
    when 'reply_limit' then 'the AI reached its reply limit for this hour'
    when 'booking_not_confirmed' then 'a booking change could not be confirmed'
    else 'it needs a person' end;
  update public.conversations set ai_handled = false, handover_at = now(), status = 'open',
         priority = case when p_reason in ('angry', 'emergency') then 'high' else priority end, updated_at = now()
   where id = r.conversation_id and business_id = r.business_id;
  insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, metadata)
  values (r.conversation_id, r.business_id, 'system', 'text', 'The AI receptionist handed this conversation to the team: ' || v_words || '.',
          jsonb_build_object('ai_handover', p_reason) || case when nullif(trim(coalesce(p_note, '')), '') is not null
                                                              then jsonb_build_object('note', left(trim(p_note), 500)) else '{}'::jsonb end);
  perform public.zella_notify(r.business_id, 'ai_texting_handover', 'A text conversation needs a person',
    'The AI receptionist handed it to the team: ' || v_words || '.', case when p_reason in ('angry', 'emergency') then 'warning' else 'info' end,
    'inbox', r.conversation_id, null);
  update public.ai_text_replies set status = 'handed_over', reason = p_reason, handover_note = left(nullif(trim(coalesce(p_note, '')), ''), 500),
         claim_token = null, claim_expires_at = null, finished_at = now(), updated_at = now()
   where id = p_item_id;
end $$;

-- the decision for one item, in order; returns {decision: reply | skip | dry_run | handover | later, reason, at}
create or replace function public.zella_ai_text_decide(p_item_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r public.ai_text_replies; b public.businesses; c public.conversations; s public.business_ai_texting; m public.sms_messages;
  v_sender jsonb; v_at timestamptz; v_reg boolean;
begin
  select * into r from public.ai_text_replies where id = p_item_id;
  select * into b from public.businesses where id = r.business_id;
  select * into c from public.conversations where id = r.conversation_id and business_id = r.business_id;
  select * into s from public.business_ai_texting where business_id = r.business_id;
  select * into m from public.sms_messages where id = r.inbound_sms_id and business_id = r.business_id;
  if b.id is null or b.suspended_at is not null or b.cancelled_at is not null or not coalesce(b.is_active, true)
     or coalesce(b.onboarding_status, '') <> 'active' then
    return jsonb_build_object('decision', 'skip', 'reason', 'business_not_active');
  end if;
  if r.customer_id is null or not public.zella_can_contact(r.business_id, r.customer_id, 'sms', 'transactional') then
    return jsonb_build_object('decision', 'skip', 'reason', 'opted_out');
  end if;
  if c.id is null or not coalesce(c.ai_handled, false) then
    return jsonb_build_object('decision', 'skip', 'reason', 'team_owns_conversation');
  end if;
  -- a keyword rule's own reply (CONFIRM, a new time, after hours) isn't sent while the AI answers: the AI answers every
  -- text and gets the rule's action as information (owner, 16 Dec 2026, D-314; zella_ai_text_keyword_trg). HELP never
  -- reaches here (the carrier's own reply, before any AI).
  if not coalesce(s.enabled, false) then return jsonb_build_object('decision', 'skip', 'reason', 'business_switch_off'); end if;
  if public.zella_message_only(r.business_id) then return jsonb_build_object('decision', 'skip', 'reason', 'message_only'); end if;
  v_reg := coalesce((select i.regulated from public.industries i where i.id = b.industry_id), false);
  if v_reg then return jsonb_build_object('decision', 'handover', 'reason', 'regulated_industry'); end if;
  if not coalesce((public.zella_ai_texting_offer(r.business_id) ->> 'allowed')::boolean, false) then
    return jsonb_build_object('decision', 'skip', 'reason', 'plan_not_included');
  end if;
  -- replies sent in the last hour and texts already claimed for an answer both count, so a batch or a second worker
  -- never goes past the cap (CodeAnt on #851; the claim takes a per conversation lock before deciding)
  if (select count(*) from public.ai_text_replies x where x.business_id = r.business_id and x.conversation_id = r.conversation_id
        and x.id <> r.id and ((x.status = 'done' and x.finished_at > now() - interval '1 hour')
                               or (x.status = 'claimed' and x.claim_expires_at >= now()))) >= s.max_replies_per_hour then
    return jsonb_build_object('decision', 'handover', 'reason', 'reply_limit');
  end if;
  if not coalesce((public.zella_message_gate(r.business_id, 'sms', 'ai_text_reply') ->> 'allow')::boolean, false) then
    return jsonb_build_object('decision', 'skip', 'reason',
      case when public.zella_message_gate(r.business_id, 'sms', 'ai_text_reply') ->> 'reason' = 'no_active_plan' then 'no_active_plan' else 'allowance_used' end);
  end if;
  v_sender := public.zella_text_sender(r.business_id);
  if v_sender ->> 'reason' is not null then return jsonb_build_object('decision', 'dry_run', 'reason', v_sender ->> 'reason'); end if;
  if not coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false) then
    return jsonb_build_object('decision', 'dry_run', 'reason', 'ai_texting_off');
  end if;
  if not coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false) then
    return jsonb_build_object('decision', 'dry_run', 'reason', 'texting_off');
  end if;
  -- COM-3: a reply to the customer's own text goes at once
  v_at := public.zella_contact_window('immediate', r.business_id, r.customer_id, now());
  if v_at > now() then return jsonb_build_object('decision', 'later', 'reason', 'contact_hours', 'at', v_at); end if;
  return jsonb_build_object('decision', 'reply');
end $$;

create or replace function public.zella_ai_text_claim(p_limit integer default 10) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.ai_text_replies; d jsonb; v_token uuid; v_out jsonb := '[]'::jsonb; v_lim integer := least(greatest(coalesce(p_limit, 10), 1), 50);
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  -- a claim that timed out goes back to pending, or to the dead letters when its tries are used up (ARC-4, AUT-5)
  for r in select * from public.ai_text_replies where status = 'claimed' and claim_expires_at < now() order by claim_expires_at limit 100 for update skip locked loop
    if r.attempts >= r.max_attempts then
      update public.ai_text_replies set status = 'dead_letter', reason = 'claim_timed_out', claim_token = null, claim_expires_at = null,
             finished_at = now(), updated_at = now() where id = r.id;
      perform public.zella_platform_alert('ai_text_dead_letter', 'An AI text reply was not finished',
        'The AI worker did not finish a reply after its tries. The text is in the inbox for the team.', 'warning', r.business_id,
        'ai_text_reply:' || r.id, '{}'::jsonb);
    else
      update public.ai_text_replies set status = 'pending', claim_token = null, claim_expires_at = null,
             due_at = now() + make_interval(mins => power(2, r.attempts)::int), updated_at = now() where id = r.id;
    end if;
  end loop;
  for r in select * from public.ai_text_replies where status = 'pending' and due_at <= now() order by due_at, id limit v_lim for update skip locked loop
    -- one claim at a time per conversation, so two workers count each other's claims against the cap
    perform pg_advisory_xact_lock(hashtextextended('zella_ai_text_conversation:' || r.conversation_id::text, 0));
    d := public.zella_ai_text_decide(r.id);
    if d ->> 'decision' = 'reply' then
      v_token := gen_random_uuid();
      update public.ai_text_replies set status = 'claimed', claim_token = v_token, claimed_at = now(), claim_expires_at = now() + interval '4 minutes',
             attempts = attempts + 1, updated_at = now() where id = r.id;
      v_out := v_out || jsonb_build_array(jsonb_build_object(
        'itemId', r.id, 'claimToken', v_token, 'businessId', r.business_id, 'conversationId', r.conversation_id,
        'businessName', (select b.name from public.businesses b where b.id = r.business_id),
        'customerFirstName', (select nullif(trim(c.first_name), '') from public.customers c where c.id = r.customer_id and c.business_id = r.business_id),
        'bookingsByText', (select s.bookings_by_text from public.business_ai_texting s where s.business_id = r.business_id),
        -- the same facts and settings the call uses (zella_brain_context, zella_brain_search): the AI states facts only
        -- from these; the model is the platform's call model (voice_llm_model, AI-19)
        'model', nullif(trim(public.zella_setting('voice_llm_model', '""'::jsonb) #>> '{}'), ''),
        'business', (public.zella_brain_context(r.business_id) - 'tools'),
        'knowledge', public.zella_brain_search(r.business_id, (select m.message_body from public.sms_messages m where m.id = r.inbound_sms_id), 3),
        -- night texts (owner, 16 Dec 2026, D-314): the AI replies any time; when closed it says so and offers to book or
        -- take a message
        'businessOpen', coalesce((public.zella_business_open(r.business_id, now()) ->> 'open')::boolean, true),
        -- what a keyword rule did with this text, as information for the AI (its own reply wasn't sent)
        'keywordActions', (select coalesce(jsonb_agg(distinct case f.kind when 'reply_confirmed' then 'appointment_confirmed'
                             when 'reply_reschedule' then 'new_time_requested_team_told' else 'after_hours' end), '[]'::jsonb)
                             from public.followup_tasks f where f.business_id = r.business_id and f.customer_id = r.customer_id
                              and f.outcome = 'ai_answers' and f.created_at >= (select m.created_at from public.sms_messages m where m.id = r.inbound_sms_id)),
        'inboundText', (select m.message_body from public.sms_messages m where m.id = r.inbound_sms_id and m.business_id = r.business_id),
        'recent', (select coalesce(jsonb_agg(jsonb_build_object('from', x.sender_type, 'text', x.content, 'at', x.created_at) order by x.created_at), '[]'::jsonb)
                     from (select cm.sender_type, cm.content, cm.created_at from public.conversation_messages cm
                            where cm.conversation_id = r.conversation_id and cm.business_id = r.business_id
                              and cm.created_at > now() - interval '7 days' and cm.sender_type in ('customer', 'ai', 'agent')
                            order by cm.created_at desc limit 10) x)));
    elsif d ->> 'decision' = 'handover' then
      perform public.zella_ai_text_handover(r.id, d ->> 'reason', null);
    elsif d ->> 'decision' = 'later' then
      update public.ai_text_replies set due_at = (d ->> 'at')::timestamptz, reason = d ->> 'reason', updated_at = now() where id = r.id;
    else
      update public.ai_text_replies set status = case when d ->> 'decision' = 'dry_run' then 'dry_run' else 'skipped' end,
             reason = d ->> 'reason', finished_at = now(), updated_at = now() where id = r.id;
    end if;
  end loop;
  return jsonb_build_object('items', v_out);
end $$;

create or replace function public.zella_ai_text_tool(p_item_id uuid, p_claim_token uuid, p_tool text, p_action text, p_args jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.ai_text_replies; s public.business_ai_texting; v_from text; v_args jsonb; v_res jsonb;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  select * into r from public.ai_text_replies where id = p_item_id for update;
  if not found or r.status <> 'claimed' or r.claim_token is distinct from p_claim_token or r.claim_expires_at < now() then
    raise exception 'CLAIM_INVALID';
  end if;
  if not ((p_tool = 'booking' and p_action in ('availability', 'book')) or (p_tool = 'manage_booking' and p_action in ('find', 'reschedule', 'cancel'))) then
    raise exception 'BAD_TOOL';
  end if;
  select * into s from public.business_ai_texting where business_id = r.business_id;
  if p_action in ('book', 'reschedule', 'cancel') and not coalesce(s.bookings_by_text, false) then
    v_res := jsonb_build_object('ok', false, 'status', 'not_allowed',
      'say', 'This business handles booking changes by text through its team. Say the team will follow up, then hand the conversation to the team.');
  else
    -- TEN-4: the number comes from the inbound text the provider verified, never from the AI's arguments
    select m.from_number into v_from from public.sms_messages m where m.id = r.inbound_sms_id and m.business_id = r.business_id;
    v_args := (case when jsonb_typeof(p_args) = 'object' then p_args else '{}'::jsonb end) - 'phone' - 'caller_number';
    if p_tool = 'booking' then
      v_res := public.zella_ai_booking(null, r.business_id, p_action, v_args || jsonb_build_object('phone', v_from));
    else
      v_res := public.zella_ai_manage_booking(null, r.business_id, p_action, v_args || jsonb_build_object('caller_number', v_from));
    end if;
  end if;
  update public.ai_text_replies set tool_log = tool_log || jsonb_build_array(jsonb_build_object(
           'tool', p_tool, 'action', p_action, 'ok', coalesce((v_res ->> 'ok')::boolean, false), 'status', v_res ->> 'status', 'at', now())),
         updated_at = now()
   where id = r.id;
  return v_res;
end $$;

create or replace function public.zella_ai_text_report(p_item_id uuid, p_claim_token uuid, p_outcome jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.ai_text_replies; c public.conversations; v_kind text := p_outcome ->> 'kind'; v_body text; v_sms uuid; v_start timestamptz;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  if jsonb_typeof(p_outcome) is distinct from 'object' or v_kind not in ('reply', 'handover', 'failed') then raise exception 'INVALID_INPUT'; end if;
  select * into r from public.ai_text_replies where id = p_item_id for update;
  -- an expired claim can't report, as it can't use a tool: its item is the sweep's to take back (CodeAnt on #851)
  if not found or r.status <> 'claimed' or r.claim_token is distinct from p_claim_token or r.claim_expires_at < now() then raise exception 'CLAIM_INVALID'; end if;
  if v_kind = 'failed' then
    if r.attempts >= r.max_attempts then
      update public.ai_text_replies set status = 'dead_letter', reason = 'worker_failed', claim_token = null, claim_expires_at = null,
             finished_at = now(), updated_at = now() where id = r.id;
      perform public.zella_platform_alert('ai_text_dead_letter', 'An AI text reply was not finished',
        'The AI worker failed after its tries. The text is in the inbox for the team.', 'warning', r.business_id, 'ai_text_reply:' || r.id, '{}'::jsonb);
      return jsonb_build_object('result', 'dead_letter');
    end if;
    update public.ai_text_replies set status = 'pending', reason = 'worker_failed', claim_token = null, claim_expires_at = null,
           due_at = now() + make_interval(mins => power(2, r.attempts)::int), updated_at = now() where id = r.id;
    return jsonb_build_object('result', 'retry');
  end if;
  if v_kind = 'handover' then
    if coalesce(p_outcome ->> 'reason', '') not in ('angry', 'sensitive', 'complex', 'uncertain', 'asked_for_person', 'emergency')
       or (p_outcome ? 'note' and (jsonb_typeof(p_outcome -> 'note') <> 'string' or length(p_outcome ->> 'note') > 500)) then
      raise exception 'INVALID_INPUT';
    end if;
    perform public.zella_ai_text_handover(r.id, p_outcome ->> 'reason', p_outcome ->> 'note');
    return jsonb_build_object('result', 'handed_over');
  end if;
  -- a reply
  v_body := nullif(trim(coalesce(p_outcome ->> 'text', '')), '');
  if jsonb_typeof(p_outcome -> 'text') is distinct from 'string' or v_body is null or length(v_body) > 1200
     or (p_outcome ? 'bookingChanged' and jsonb_typeof(p_outcome -> 'bookingChanged') <> 'boolean') then
    raise exception 'INVALID_INPUT';
  end if;
  -- REQ-MSG-43: a change is described as done only after the booking backend confirmed it on this item
  if coalesce((p_outcome ->> 'bookingChanged')::boolean, false)
     and not exists (select 1 from jsonb_array_elements(r.tool_log) t
                      where t ->> 'action' in ('book', 'reschedule', 'cancel') and (t ->> 'ok')::boolean) then
    raise exception 'BOOKING_NOT_CONFIRMED';
  end if;
  -- the team took over (or the customer opted out) while the AI worked: the team wins, nothing is texted
  select * into c from public.conversations where id = r.conversation_id and business_id = r.business_id for update;
  if not coalesce(c.ai_handled, false) then
    update public.ai_text_replies set status = 'skipped', reason = 'team_owns_conversation', claim_token = null, claim_expires_at = null,
           finished_at = now(), updated_at = now() where id = r.id;
    return jsonb_build_object('result', 'skipped', 'reason', 'team_owns_conversation');
  end if;
  if not public.zella_can_contact(r.business_id, r.customer_id, 'sms', 'transactional') then
    update public.ai_text_replies set status = 'skipped', reason = 'opted_out', claim_token = null, claim_expires_at = null,
           finished_at = now(), updated_at = now() where id = r.id;
    return jsonb_build_object('result', 'skipped', 'reason', 'opted_out');
  end if;
  v_sms := public.zella_sms_queue_reply(r.business_id, r.customer_id, r.conversation_id, v_body);
  insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, metadata)
  select r.conversation_id, r.business_id, 'ai', 'text', m.message_body, jsonb_build_object('sms_id', v_sms, 'delivery', 'queued')
    from public.sms_messages m where m.id = v_sms;
  update public.conversations set last_message_at = now(), updated_at = now() where id = r.conversation_id;
  update public.ai_text_replies set status = 'done', reason = null, reply_sms_id = v_sms, claim_token = null, claim_expires_at = null,
         finished_at = now(), updated_at = now() where id = r.id;
  -- REQ-MSG-47, BIL-9: metered per business, never charged here
  v_start := date_trunc('month', now());
  insert into public.usage_records (business_id, usage_type, quantity, unit, period_start, period_end, source_id, idempotency_key, occurred_at, metadata)
  values (r.business_id, 'ai_text_reply', 1, 'reply', v_start, v_start + interval '1 month', r.id, 'ai_text_reply:' || r.id, now(), '{}'::jsonb)
  on conflict (idempotency_key) where idempotency_key is not null do nothing;
  return jsonb_build_object('result', 'queued');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7b. The reply worker is woken by the text, not a timer (the owner's rule: every automation is event based, as
--     email, sql/zella_email_delivery.sql; ARCHITECTURE §15). Customer replies have their own queue (ai_text_replies),
--     apart from reminders and other bulk texting, so they never wait behind it (owner, 15 Dec 2026).
-- ---------------------------------------------------------------------------------------------------------------
-- calls the n8n reply worker (n8n/workflows/zella-ai-text-replies.json, at <n8n_base_url>/webhook/zella/run/ai-text-replies,
-- with the same vault secret zella_n8n_secret and master switch n8n_dispatch_enabled as every other worker,
-- sql/zella_dispatcher.sql) when anything is due. The worker claims, decides with the rules above and reports; while a
-- switch is off the claim records a dry run and nothing is texted.
create or replace function public.zella_dispatch_ai_text_replies() returns text
language plpgsql security definer set search_path = public as $$
declare v_base text := nullif(trim(public.zella_setting('n8n_base_url', '""'::jsonb) #>> '{}'), ''); v_secret text; n integer;
begin
  if not coalesce(public.zella_setting('n8n_dispatch_enabled', 'true'::jsonb) = 'true'::jsonb, true) then return 'switched_off'; end if;
  if v_base is null or v_base !~ '^https://' then return 'not_set_up'; end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_n8n_secret' limit 1;
  if v_secret is null or v_secret = '' then return 'no_secret'; end if;
  select count(*) into n from public.ai_text_replies
   where (status = 'pending' and due_at <= now()) or (status = 'claimed' and claim_expires_at < now());
  if n = 0 then return 'nothing_due'; end if;
  -- one worker run per text that is due, at most 10 at once: each run claims one text, so its lease covers the AI, a
  -- tool and the AI again (CodeAnt on #851); more than 10 wait for the next kick or the safety net
  for i in 1 .. least(n, 10) loop
    perform net.http_post(url := v_base || '/webhook/zella/run/ai-text-replies',
                          headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                          body := '{}'::jsonb, timeout_milliseconds := 25000);
  end loop;
  return 'called';
end $$;

-- a new work item wakes the worker at once: once per statement, never able to fail the insert that fired it (the text
-- is kept either way). Created switched OFF: turning it on is a live switch for the owner
--   alter table public.ai_text_replies enable trigger zella_kick_ai_text_replies;
create or replace function public.zella_kick_ai_text_replies() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.zella_dispatch_ai_text_replies();
  exception when others then
    raise warning 'zella_kick_ai_text_replies: %', sqlerrm;   -- the next kick or the safety net picks the text up
  end;
  return null;
end $$;
do $$ begin
  if not exists (select 1 from pg_trigger where tgname = 'zella_kick_ai_text_replies' and tgrelid = 'public.ai_text_replies'::regclass) then
    create trigger zella_kick_ai_text_replies after insert on public.ai_text_replies for each statement execute function public.zella_kick_ai_text_replies();
    alter table public.ai_text_replies disable trigger zella_kick_ai_text_replies;
  end if;
end $$;

-- customer texts waiting too long for the AI (owner, 15 Dec 2026: replies must not wait): one platform alert while any
-- has waited more than 5 minutes past its time, only while ai_texting_live is on (before that nothing is meant to run).
-- Returns how many are waiting.
create or replace function public.zella_ai_text_queue_check() returns integer
language plpgsql security definer set search_path = public as $$
declare n integer; v_oldest timestamptz;
begin
  select count(*), min(due_at) into n, v_oldest from public.ai_text_replies where status = 'pending' and due_at < now() - interval '5 minutes';
  if n > 0 and coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false) then
    perform public.zella_platform_alert('ai_text_queue_waiting', 'Customer texts are waiting for the AI',
      n || ' customer texts have waited more than 5 minutes for an AI reply. The team sees them in the inbox.', 'warning', null,
      'ai_text_queue_waiting', jsonb_build_object('waiting', n, 'oldest_minutes', floor(extract(epoch from now() - v_oldest) / 60)));
  end if;
  return n;
end $$;

-- the safety net: every minute, for retries, a claim that timed out and anything a kick missed, plus the waiting check;
-- created switched OFF like the other timed jobs (turning it on is a live switch for the owner)
do $$ declare v_id bigint; begin
  if to_regnamespace('cron') is not null and not exists (select 1 from cron.job where jobname = 'zella_ai_text_replies') then
    v_id := cron.schedule('zella_ai_text_replies', '* * * * *', 'select public.zella_dispatch_ai_text_replies(); select public.zella_ai_text_queue_check()');
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job(job_id := v_id, active := false);
    else
      update cron.job set active = false where jobid = v_id;
    end if;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 8. Execute rights: the server only (SEC-6, SEC-7)
-- ---------------------------------------------------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array['public.zella_ai_texting_offer(uuid)', 'public.zella_ai_texting_state(uuid)',
    'public.zella_setup_load_ai_texting(uuid,uuid)', 'public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb)',
    'public.zella_business_plans_ai_texting_trg()', 'public.zella_ai_text_enqueue_trg()', 'public.zella_ai_text_decide(uuid)',
    'public.zella_ai_text_handover(uuid,text,text)', 'public.zella_ai_text_claim(integer)', 'public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)',
    'public.zella_ai_text_report(uuid,uuid,jsonb)', 'public.zella_sms_queue_reply(uuid,uuid,uuid,text)',
    'public.zella_ai_text_answers(uuid,uuid)', 'public.zella_ai_text_keyword_trg()', 'public.zella_dispatch_ai_text_replies()',
    'public.zella_kick_ai_text_replies()', 'public.zella_ai_text_queue_check()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;

-- the result is exactly this file's
do $$
declare item record;
begin
  for item in select * from (values
    ('public.zella_inbox_reply(uuid,text,text)', '8d3db8543bbbbfc915136ab877fbf71f'),
    ('public.zella_plan_evaluate_internal(jsonb)', 'd31217fb126732245ae40889bf38f6cb'),
    ('public.zella_ai_texting_offer(uuid)', '97ece46ca1492a8e3275e8cdc4559e7d'),
    ('public.zella_ai_texting_state(uuid)', '9b15e1d65cd9bd7e77cb13984cdfdfed'),
    ('public.zella_setup_load_ai_texting(uuid,uuid)', 'e201af951ef477a650b3b2a08e5c04a7'),
    ('public.zella_setup_save_ai_texting(uuid,uuid,jsonb,jsonb)', '4df7c9143ae5ca07009defdc64fc6e87'),
    ('public.zella_business_plans_ai_texting_trg()', '2696b546d75cc15dd50103e6754f8dbb'),
    ('public.zella_ai_text_enqueue_trg()', '394fd4e49d6959055fb53e88aee32155'),
    ('public.zella_ai_text_decide(uuid)', '7407e4d40a16b4848ae3e95ad9cbf265'),
    ('public.zella_ai_text_handover(uuid,text,text)', '8b9dc5670d9b971f95f159997f016db0'),
    ('public.zella_ai_text_claim(integer)', '079df751c75969257f666fae8d0b67f9'),
    ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', 'c4a5b624394b61adab3bedd31398f805'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '439b9cf983c4cc351045a1b4af83c2f5'),
    ('public.zella_sms_queue_reply(uuid,uuid,uuid,text)', '411ce017d690e0b3a632e1e0c4aa5de5'),
    ('public.zella_ai_text_answers(uuid,uuid)', '9141514d019674dbdceb072f1f2efbcf'),
    ('public.zella_ai_text_keyword_trg()', '14f0727aaa5df2b6e2c61ef905931bb7'),
    ('public.zella_dispatch_ai_text_replies()', 'e5f262bdb8f0f1a3002fbc82ff44fd13'),
    ('public.zella_kick_ai_text_replies()', '49cd497f6c04525f951f95348eeb41aa'),
    ('public.zella_ai_text_queue_check()', '7f92495a4c851195e1f42fbedc7fabe0')
  ) as expected(signature, checksum) loop
    if md5(pg_get_functiondef(to_regprocedure(item.signature))) <> item.checksum then
      raise exception 'VERSION_MISMATCH: % did not come out as this file''s version', item.signature;
    end if;
  end loop;
end $$;
commit;
