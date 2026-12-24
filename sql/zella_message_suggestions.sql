-- Zella Voice: suggested replies to customers' texts, and every text in its conversation (owner, 23 Dec 2026, D-369).
-- Rules: NN-3 (switch off), NN-6, NN-8, TEN-1, TEN-5, ARC-4, COM-5, COM-12, AI-1, AI-4, AI-5, AI-13, PRV-3, DB-1 to DB-4, REQ-MSG-41, 44, 45, 47.
-- Purpose:
--   1. zella_ai_text_enqueue_trg, replaced: every inbound text except STOP, START and HELP goes into the customer's text
--      conversation, whatever the plan. Before, only a business with AI texting on had that, so without it a customer's text was
--      in the text log and the owner's notice but not in Messages. A number that isn't a customer yet becomes a new lead for
--      every business (D-314 did it with AI texting on), except one somebody blocked. One our spam check flags, or
--      in a held number range (sms_range_holds), gets a conversation to check (spam 'review') and no customer: Not spam makes the
--      lead, so junk never fills Leads. Whenever the number becomes a customer's, its conversations, texts and incidents are linked. The conversation is the receptionist's
--      only where it really answers texts now; otherwise the team's. It never fails the text (platform alert, as before).
--   2. When the receptionist ends a text without a reply (its row in ai_text_replies: skipped, dry run, dead letter), the
--      conversation becomes the team's in the same transaction, so it is on To do. Not for spam or an opt out.
--   3. text_suggestion_jobs, new, server only: one work item per text the team has to answer. The AI worker claims it
--      (zella_text_suggestion_claim), and zella_text_suggestion_report writes at most a waiting row in message_drafts, tied to
--      the conversation and the text it answers (two new columns). Nothing here sends anything. None for spam, a blocked
--      sender, an opt out, a business that isn't active or is stopped for a failed payment, or a text a keyword rule answers.
--      A newer text, any reply, handing back, closing, spam or an opt out ends it (superseded).
--   4. A regulated or sensitive business: only that one message and the business's own facts go to the AI, never the
--      customer's name or what was said before; the worker's rules forbid advice. No prices or promotions, anywhere.
--   5. zella_list_drafts also returns kind and conversation_id. zella_decide_draft sends a suggested reply through
--      zella_message_send with the suggestion's id as its request id: once, as the person who pressed Send, with the opt out and
--      the stop line rules of every reply. Follow ups an automation drafted work as before.
--   6. zella_ai_text_decide, zella_ai_text_report, zella_ai_text_answers: a conversation marked as spam is never answered.
--      zella_export_left_out names the new queue (machinery, not exported).
-- Switches, both off: text_suggestions_live (live_switch_catalog, two people) and the worker's trigger and job. Limit:
-- text_suggestions_daily_cap, 200 a day for one business. Each asked suggestion is a usage record ai_text_suggestion, never charged.
-- Backfill: none. Production had 0 inbound texts on 23 Dec 2026 (read only).
-- Version guard (DB-3): what it calls or replaces must be the version it was written for; all of this file or none. Read
-- committed, zella_schema_change lock, safe to run twice.
-- NEEDS, applied first: sql/zella_crm_messages.sql. Verify: tests/message_suggestions/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_message_suggestions_rollback.sql, exact. Needs the owner's approval before production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$ declare e record; v text; n_new integer; n_old integer := 0; n_here integer := 0; n_export integer; begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.ai_text_replies') is null or to_regclass('public.live_switch_catalog') is null
     or not exists (select 1 from pg_attribute where attrelid = 'public.conversations'::regclass and attname = 'waiting' and not attisdropped) then
    raise exception 'VERSION_MISMATCH: apply sql/zella_crm_messages.sql first';
  end if;
  for e in select * from (values
    ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '4557dc2feaa2d69eaec9766914d687f7'),
    ('public.zella_conversation_touch()', '9424cb22f6a4087e35839187e4ecd77e'),
    ('public.zella_brain_context(uuid)', 'dc1b2a0247fd05cffd11698fccd9ea9b'),
    ('public.zella_brain_search(uuid,text,integer)', 'c02c9bf89c19c585cbff98da3c145240'),
    ('public.zella_spam_listed(uuid,text,text,text)', '2068e335666db07fc6043678b6dbfc56'),
    ('public.zella_payment_stop(uuid)', '36a01986d367e6cae1eb0b62d7be2f29'),
    ('public.zella_sms_stop_keyword(text)', 'f059fab185429dc542d3ac4df456113a'),
    ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b'),
    ('public.zella_spam_assess(uuid,text,text,text,text,jsonb)', '26b3a0b8aef3b084e372c36bcc49a61d'),
    ('public.zella_sms_range(text)', '460b52e9a7ce4ae7b2713070bd14b670')
  ) x(sig, want) loop
    if to_regprocedure(e.sig) is null or md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', e.sig; end if;
  end loop;
  -- the functions it replaces: all as before (kept in the archive), or all this file's with their archive
  for e in select * from (values
    ('public.zella_ai_text_enqueue_trg()', 'ec715072a61e3a20f4dc3c0157d7d583', '6765bc6af7c0bd545cea8af651380cf0'),
    ('public.zella_list_drafts(uuid)', '01943ec2c8812f93618ac459c872f356', 'cf533602b130849210e0a2af565c2a6a'),
    ('public.zella_decide_draft(uuid,boolean,text)', 'fbc5e5cb88180e385d982e66936af8b4', 'c9d5059c26f3e9f872527e5e8a8c76fb'),
    ('public.zella_ai_text_decide(uuid)', 'a01e9ea310c72c56a66576b30b51769d', '28bdd49b77030661072829ef6702387e'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '439b9cf983c4cc351045a1b4af83c2f5', 'c6a1b9b3eeb6706ad8b29d62d3d93984'),
    ('public.zella_ai_text_answers(uuid,uuid)', '9141514d019674dbdceb072f1f2efbcf', 'db13f8aac38c2886f9b32520cd57c55c')
  ) x(sig, was, now) loop
    v := md5(pg_get_functiondef(to_regprocedure(e.sig)));
    if v = e.was then
      n_old := n_old + 1;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_message_suggestions', e.sig, pg_get_functiondef(to_regprocedure(e.sig)), v) on conflict (migration, signature) do nothing;
    elsif v is distinct from e.now then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig; end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_message_suggestions' and z.signature = e.sig and z.definition_md5 = e.was) then
      raise exception 'VERSION_MISMATCH: the archived % is missing', e.sig;
    end if;
  end loop;
  for e in select * from (values
    ('public.zella_text_keyword(uuid,text,text)', '339536487477bb2f1cf969243c147561'),
    ('public.zella_text_looks_spam(uuid,text,text)', '8c98a8fa67e5fbd2e28d96d7ffadc8d2'),
    ('public.zella_text_sender_lead(uuid)', '147a7c5f547d7896634b36ab60ad1845'),
    ('public.zella_text_sender_link(uuid,uuid,text)', '98ef25e875f04292236a56c671efd082'),
    ('public.zella_text_sender_known_trg()', '7feb6ab6cbe1d13d2caad127d621b54b'),
    ('public.zella_text_suggestion_end(uuid,text)', '0ed2d66b144dcacabd281635deab9df0'),
    ('public.zella_text_suggestion_block(uuid)', '1ca9976c8ab592fa5fa09f7179d80ac3'),
    ('public.zella_text_suggestion_ask(uuid)', '49e31a2542d6d734421a9afa95774b34'),
    ('public.zella_text_suggestion_sms_trg()', '284cf5991d3d8a40116ba64cca0cfd06'),
    ('public.zella_text_suggestion_reply_trg()', 'fc557cb373d311cb502495dae3902bfe'),
    ('public.zella_text_suggestion_message_trg()', 'fd22808a45950418aca72c98b5809792'),
    ('public.zella_text_suggestion_conversation_trg()', 'd01351a0f434b06fb0c52932bb11c44e'),
    ('public.zella_text_suggestion_opt_out_trg()', '1a23e7528d4fc43be5b6fd4fe16335d0'),
    ('public.zella_text_has_price_or_promotion(text)', 'c11d63d6a5b1bd2a4bc3eb64d8f70259'),
    ('public.zella_text_suggestion_failed(uuid,text)', '42806d150debab34cfbfd9891c1ef01e'),
    ('public.zella_text_suggestion_claim(integer)', '59dd9883c90c791ca2f920f95dc99960'),
    ('public.zella_text_suggestion_report(uuid,uuid,jsonb)', 'b650f0d54b03e3d0d5de2a756f901d48'),
    ('public.zella_dispatch_text_suggestions()', '28c5057867072118ab968ed3514a2791'),
    ('public.zella_kick_text_suggestions()', '3f58a74b30522095d8e997b7876127c6')
  ) x(sig, want) loop
    if to_regprocedure(e.sig) is not null then
      n_here := n_here + 1;
      if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'VERSION_MISMATCH: % is not this file''s version', e.sig; end if;
    end if;
  end loop;
  -- the export list is one that other files extend too: only this file's own name in it is looked at
  select (length(d) - length(replace(d, '''store_lookup_guards'',', ''))) / length('''store_lookup_guards'',') into n_export from (select pg_get_functiondef(to_regprocedure('public.zella_export_left_out()')) d) x;
  if n_export is distinct from 1 then raise exception 'VERSION_MISMATCH: public.zella_export_left_out() is not a version this file was written for'; end if;
  if not (n_old = 6 and n_here = 0) and not (n_old = 0 and n_here = 19) then raise exception 'VERSION_MISMATCH: this file is only partly applied'; end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The work queue (ARC-4), and what ties a suggestion to its conversation
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.text_suggestion_jobs (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  conversation_id uuid not null,
  inbound_sms_id uuid not null,
  customer_id uuid not null,
  status text not null default 'pending' check (status in ('pending', 'claimed', 'done', 'skipped', 'superseded', 'dead_letter')),
  reason text check (reason is null or reason ~ '^[a-z][a-z_]{1,59}$'),
  attempts integer not null default 0 check (attempts between 0 and 20),
  max_attempts integer not null default 2 check (max_attempts between 1 and 5),
  due_at timestamptz not null default now(),
  claim_token uuid,
  claimed_at timestamptz,
  claim_expires_at timestamptz,
  finished_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint text_suggestion_jobs_one_per_inbound unique (inbound_sms_id),
  constraint text_suggestion_jobs_claim_check check ((status = 'claimed') = (claim_token is not null and claim_expires_at is not null)),
  -- TEN-5: every link stays inside the business
  constraint text_suggestion_jobs_conversation_same_biz foreign key (business_id, conversation_id)
    references public.conversations(business_id, id) on delete cascade,
  constraint text_suggestion_jobs_inbound_same_biz foreign key (business_id, inbound_sms_id)
    references public.sms_messages(business_id, id) on delete cascade,
  constraint text_suggestion_jobs_customer_same_biz foreign key (business_id, customer_id)
    references public.customers(business_id, id) on delete cascade
);
comment on table public.text_suggestion_jobs is
  'Suggested replies to customers'' texts (D-369): one work item per inbound text the receptionist does not answer itself, claimed by the AI worker. It only ever writes a suggestion into message_drafts; nothing is sent from here. Server only.';
create index if not exists text_suggestion_jobs_due_idx on public.text_suggestion_jobs (due_at) where status = 'pending';
create index if not exists text_suggestion_jobs_claimed_idx on public.text_suggestion_jobs (claim_expires_at) where status = 'claimed';
create index if not exists text_suggestion_jobs_cap_idx on public.text_suggestion_jobs (business_id, claimed_at);
create index if not exists text_suggestion_jobs_conversation_idx on public.text_suggestion_jobs (business_id, conversation_id);
create index if not exists text_suggestion_jobs_inbound_idx on public.text_suggestion_jobs (business_id, inbound_sms_id);
create index if not exists text_suggestion_jobs_customer_idx on public.text_suggestion_jobs (business_id, customer_id);
alter table public.text_suggestion_jobs enable row level security;
revoke all on public.text_suggestion_jobs from public, anon, authenticated;
grant all on public.text_suggestion_jobs to service_role;
drop policy if exists zella_mfa_required on public.text_suggestion_jobs;
create policy zella_mfa_required on public.text_suggestion_jobs as restrictive for all to authenticated
  using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));

alter table public.message_drafts add column if not exists conversation_id uuid, add column if not exists inbound_sms_id uuid;
comment on column public.message_drafts.conversation_id is 'The text conversation this suggested reply belongs to (D-369); null for a follow up an automation drafted.';
comment on column public.message_drafts.inbound_sms_id is 'The customer''s text this suggested reply answers (D-369).';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'message_drafts_conversation_same_biz') then
    alter table public.message_drafts
      add constraint message_drafts_conversation_same_biz foreign key (business_id, conversation_id) references public.conversations(business_id, id) on delete cascade,
      add constraint message_drafts_inbound_same_biz foreign key (business_id, inbound_sms_id) references public.sms_messages(business_id, id) on delete set null (inbound_sms_id),
      drop constraint message_drafts_status_check,
      add constraint message_drafts_status_check check (status = any (array['pending', 'sent', 'dismissed', 'superseded']));
  end if;
end $$;
create unique index if not exists message_drafts_one_waiting_per_conversation on public.message_drafts (conversation_id) where status = 'pending' and conversation_id is not null;
create index if not exists message_drafts_conversation_idx on public.message_drafts (business_id, conversation_id) where conversation_id is not null;
create index if not exists message_drafts_inbound_idx on public.message_drafts (business_id, inbound_sms_id) where inbound_sms_id is not null;

-- finds the texts of a number that has no customer
create index if not exists sms_messages_unknown_sender_idx on public.sms_messages (business_id, (public.zella_digits(from_number))) where direction = 'inbound' and customer_id is null;

insert into public.platform_settings (key, value) values ('text_suggestions_live', 'false'::jsonb), ('text_suggestions_daily_cap', '200'::jsonb) on conflict (key) do nothing;
insert into public.live_switch_catalog (key, sort) values ('text_suggestions_live', 202) on conflict (key) do nothing;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Every text goes into its conversation, whatever the plan
-- ---------------------------------------------------------------------------------------------------------------
-- STOP, START, HELP and the other words the keyword handler answers before anything else (REQ-MSG-41). YES is the opt in word
-- only for a number that opted out, as the handler reads it; otherwise it is a reply
create or replace function public.zella_text_keyword(p_business_id uuid, p_from text, p_body text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.zella_sms_stop_keyword(p_body) is not null or w in ('START', 'UNSTOP', 'HELP', 'INFO')
      or (w = 'YES' and exists (select 1 from public.contact_consents cc where cc.business_id = p_business_id
                                  and cc.phone_digits = public.zella_digits(p_from) and cc.channel = 'sms' and cc.status = 'opted_out'))
    from (select upper(regexp_replace(trim(coalesce(p_body, '')), '[^A-Za-z]', '', 'g')) as w) x
$$;

-- a text from a number nobody knows that our spam check flags, by the check's own rule (zella_spam_record), or whose number range
-- is held for pumping: nobody becomes a lead by it. A check that fails flags nothing
create or replace function public.zella_text_looks_spam(p_business_id uuid, p_from text, p_body text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare a jsonb;
begin
  if exists (select 1 from public.sms_range_holds h where h.range_prefix = public.zella_sms_range(p_from) and h.status = 'held') then return true; end if;
  a := public.zella_spam_assess(p_business_id, 'sms', p_from, null, p_body, '{}'::jsonb);
  return coalesce(a ->> 'action' <> 'allowed' and (a ->> 'level' <> 'low' or a ->> 'action' = 'blocked'), false);
exception when others then
  raise warning 'spam look skipped for a new number: %', sqlerrm; return false;
end $$;

create or replace function public.zella_ai_text_enqueue_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_conv uuid := new.conversation_id; v_cust uuid := new.customer_id; v_on boolean; v_ai boolean; v_spam text;
begin
  if new.direction is distinct from 'inbound' or public.zella_text_keyword(new.business_id, new.from_number, new.message_body) then return null; end if;
  begin
    v_on := exists (select 1 from public.business_ai_texting s where s.business_id = new.business_id and s.enabled);
    -- who owns a conversation: the receptionist only where AI texting is on and really running, and never in a regulated
    -- industry (COM-12, D-369); otherwise the team, so the text is on its To do list at once
    v_ai := v_on and public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb and public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb
      and not coalesce((select i.regulated from public.businesses b join public.industries i on i.id = b.industry_id where b.id = new.business_id), false);
    if v_cust is null then
      if public.zella_sms_e164(new.from_number) is null then return null; end if;
      -- two texts at once from one new number make one person: the second waits here, then finds them
      perform pg_advisory_xact_lock(hashtextextended('zella_text_from:' || new.business_id || public.zella_digits(new.from_number), 0));
      select c.id into v_cust from public.customers c
       where c.business_id = new.business_id and public.zella_digits(c.phone) = public.zella_digits(new.from_number)
       order by (c.status = 'archived'), (select max(x.last_message_at) from public.conversations x where x.business_id = c.business_id and x.customer_id = c.id and x.channel = 'sms') desc nulls last, c.created_at, c.id limit 1;
      if v_cust is null then
        -- the conversation this number already writes in, while nobody has said it isn't spam. Locked and read again: somebody
        -- pressing Not spam at this moment finishes first, and then it has its customer
        select c.id into v_conv from public.sms_messages m join public.conversations c on c.id = m.conversation_id and c.business_id = m.business_id
         where m.business_id = new.business_id and public.zella_digits(m.from_number) = public.zella_digits(new.from_number) and m.direction = 'inbound' and m.customer_id is null
           and c.customer_id is null and c.channel = 'sms' order by c.last_message_at desc nulls last, c.id limit 1;
        if v_conv is not null then
          select c.customer_id into v_cust from public.conversations c where c.id = v_conv for update;
        -- a number somebody blocked is never a lead and needs no checking; the text itself is kept, and spam protection counts it
        elsif public.zella_spam_listed(new.business_id, 'sms', new.from_number, null) ->> 'list' = 'block' then return null;
        elsif public.zella_text_looks_spam(new.business_id, new.from_number, new.message_body) then
          -- junk never fills Leads: a conversation to check, with no customer. Not spam makes the lead (zella_text_sender_lead)
          insert into public.conversations (business_id, channel, status, ai_handled, spam) values (new.business_id, 'sms', 'open', false, 'review') returning id into v_conv;
        else
          -- a number that isn't a customer yet: saved as a new lead (owner, 16 Dec 2026, D-314; for every business since D-369)
          insert into public.customers (business_id, phone, source, lead_stage)
          values (new.business_id, public.zella_sms_e164(new.from_number), 'text_message', 'new') returning id into v_cust;
        end if;
      end if;
      update public.sms_messages set customer_id = v_cust, conversation_id = coalesce(v_conv, conversation_id) where id = new.id and business_id = new.business_id;
    end if;
    if v_conv is null then
      -- one open conversation per customer and channel (the same lock as zella_message_send). One marked as spam stays the one
      -- its sender writes in, also when it is closed
      perform pg_advisory_xact_lock(hashtextextended('zella_message_conv:' || v_cust || 'sms', 0));
      select c.id into v_conv from public.conversations c
       where c.business_id = new.business_id and c.customer_id = v_cust and c.channel = 'sms' and (c.status <> 'closed' or c.spam is not null)
       order by (c.status = 'closed'), c.last_message_at desc nulls last, c.created_at desc limit 1;
      if v_conv is null then
        insert into public.conversations (business_id, customer_id, channel, status, ai_handled)
        values (new.business_id, v_cust, 'sms', 'open', v_ai) returning id into v_conv;
      end if;
      update public.sms_messages set conversation_id = v_conv where id = new.id and business_id = new.business_id;
    end if;
    insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, metadata)
    values (v_conv, new.business_id, 'customer', 'text', new.message_body, jsonb_build_object('sms_id', new.id));
    -- a conversation the receptionist had and can't answer now is the team's
    update public.conversations set last_message_at = now(), last_inbound_at = now(), ai_handled = ai_handled and v_ai,
           status = case when spam is null then 'open' else status end, updated_at = now() where id = v_conv returning spam into v_spam;
    if v_on and v_spam is null then
      insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id)
      values (new.business_id, v_conv, new.id, v_cust)
      on conflict (inbound_sms_id) do nothing;
    end if;
  exception when others then
    begin
      perform public.zella_platform_alert('ai_text_enqueue_failed', 'An inbound text was not given to the AI',
        'The text is kept and the team was told as usual, but it is not in the business''s Messages and the AI did not see it.', 'warning', new.business_id,
        'ai_text_enqueue:' || new.id, jsonb_build_object('error', left(sqlerrm, 200)));
    exception when others then
      raise warning 'ai texting enqueue skipped for text %: %', new.id, sqlerrm;
    end;
  end;
  return null;
end $$;

-- Not spam after all: the sender becomes a lead. zella_text_sender_known, below, links the conversation and its texts
create or replace function public.zella_text_sender_lead(p_conversation_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_business uuid; v_from text; v_cust uuid;
begin
  select c.business_id, m.from_number into v_business, v_from from public.conversations c join public.sms_messages m on m.conversation_id = c.id and m.business_id = c.business_id and m.direction = 'inbound'
   where c.id = p_conversation_id and c.customer_id is null order by m.created_at desc, m.id limit 1;
  if public.zella_sms_e164(v_from) is null then return; end if;
  select k.id into v_cust from public.customers k where k.business_id = v_business and public.zella_digits(k.phone) = public.zella_digits(v_from) order by (k.status = 'archived'), k.created_at, k.id limit 1;
  if v_cust is null then insert into public.customers (business_id, phone, source, lead_stage) values (v_business, public.zella_sms_e164(v_from), 'text_message', 'new');
  else perform public.zella_text_sender_link(v_business, v_cust, v_from); end if;
end $$;
-- the conversations, texts and spam incidents of a number that had no customer get theirs, so merges, exports and erasure of the
-- customer hold them too (PRV-5). A conversation to check stays one to check
create or replace function public.zella_text_sender_link(p_business_id uuid, p_customer_id uuid, p_phone text) returns void
language plpgsql security definer set search_path = public as $$
declare v_conv uuid;
begin
  for v_conv in select distinct c.id from public.sms_messages m join public.conversations c on c.id = m.conversation_id and c.business_id = m.business_id
     where m.business_id = p_business_id and public.zella_digits(m.from_number) = public.zella_digits(p_phone) and m.direction = 'inbound' and m.customer_id is null
       and c.customer_id is null and c.channel = 'sms' order by c.id loop
    update public.conversations set customer_id = p_customer_id, updated_at = now() where id = v_conv and customer_id is null;
    update public.sms_messages set customer_id = p_customer_id where conversation_id = v_conv and business_id = p_business_id and customer_id is null;
    update public.spam_incidents set customer_id = p_customer_id where business_id = p_business_id and channel = 'sms' and sender = public.zella_digits(p_phone) and customer_id is null;
  end loop;
end $$;
-- the number becomes known, however: Not spam, a call, a form, somebody types it in
create or replace function public.zella_text_sender_known_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_text_sender_link(new.business_id, new.id, new.phone);
  return null;
exception when others then
  raise warning 'texts of a number not linked to its customer: %', sqlerrm; return null;   -- the customer is always saved
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Asking for a suggestion, and ending one
-- ---------------------------------------------------------------------------------------------------------------
-- The one lock order everywhere: the conversation, then the work item, then the suggestion.
-- ends what waits in a conversation: its work items and its suggestion. Never sent; kept as superseded
create or replace function public.zella_text_suggestion_end(p_conversation_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare v_business uuid := (select c.business_id from public.conversations c where c.id = p_conversation_id);
begin
  update public.text_suggestion_jobs set status = 'superseded', reason = p_reason, claim_token = null, claim_expires_at = null, finished_at = now(), updated_at = now()
   where business_id = v_business and conversation_id = p_conversation_id and status in ('pending', 'claimed');
  update public.message_drafts set status = 'superseded', decided_at = now()
   where business_id = v_business and conversation_id = p_conversation_id and status = 'pending';
end $$;

-- why no suggestion is made for this text now, or null when one may be
create or replace function public.zella_text_suggestion_block(p_sms_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare s public.sms_messages; b public.businesses; c public.conversations;
begin
  if not coalesce(public.zella_setting('text_suggestions_live', 'false'::jsonb) = 'true'::jsonb, false) then return 'switch_off'; end if;
  select * into s from public.sms_messages where id = p_sms_id and direction = 'inbound';
  if s.id is null or s.conversation_id is null or s.customer_id is null then return 'no_conversation'; end if;
  select * into b from public.businesses where id = s.business_id;
  if b.id is null or b.suspended_at is not null or b.cancelled_at is not null or not coalesce(b.is_active, true) or coalesce(b.onboarding_status, '') <> 'active' then return 'business_not_active'; end if;
  if coalesce((public.zella_payment_stop(s.business_id) ->> 'enforced')::boolean, false) then return 'payment_stopped'; end if;
  select * into c from public.conversations where id = s.conversation_id and business_id = s.business_id;
  if c.id is null or c.status = 'closed' then return 'conversation_closed'; end if;
  if c.spam is not null then return 'spam'; end if;
  if public.zella_spam_listed(s.business_id, 'sms', s.from_number, null) ->> 'list' = 'block' then return 'blocked_sender'; end if;
  if not public.zella_can_contact(s.business_id, s.customer_id, 'sms', 'transactional') then return 'opted_out'; end if;
  if public.zella_text_keyword(s.business_id, s.from_number, s.message_body) then return 'keyword'; end if;
  if c.ai_handled then return 'receptionist_answers'; end if;
  -- only the newest message, while nobody answered it
  if not c.waiting or exists (select 1 from public.conversation_messages m join public.conversation_messages own
                                on own.conversation_id = m.conversation_id and own.sender_type = 'customer' and own.metadata ->> 'sms_id' = s.id::text
              where m.conversation_id = c.id and m.sender_type in ('customer', 'agent', 'ai') and m.created_at > own.created_at) then return 'answered'; end if;
  -- a keyword rule answers it by itself (CONFIRM, a new time)
  if exists (select 1 from public.followup_tasks f where f.business_id = s.business_id and f.customer_id = s.customer_id and f.channel = 'sms'
               and f.kind in ('reply_confirmed', 'reply_reschedule') and f.created_at = s.created_at) then return 'keyword'; end if;
  return null;
end $$;

create or replace function public.zella_text_suggestion_ask(p_sms_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.zella_text_suggestion_block(p_sms_id) is not null then return; end if;
  insert into public.text_suggestion_jobs (business_id, conversation_id, inbound_sms_id, customer_id)
  select s.business_id, s.conversation_id, s.id, s.customer_id from public.sms_messages s where s.id = p_sms_id
  on conflict (inbound_sms_id) do nothing;
end $$;

-- a new text, once it has its conversation and spam protection has looked at it (triggers run in name order)
create or replace function public.zella_text_suggestion_sms_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_text_suggestion_ask(new.id);
  return null;
exception when others then
  raise warning 'suggested reply not asked for text %: %', new.id, sqlerrm; return null;   -- the text itself is never lost
end $$;
-- the receptionist ended a text without answering it: the conversation is the team's in the same transaction, so it is on the
-- To do list at once. handover_at says a real handover only. Spam and an opt out wait for nobody
create or replace function public.zella_text_suggestion_reply_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.reason is not null and new.reason in ('spam', 'opted_out') then return null; end if;
  update public.conversations set ai_handled = false, updated_at = now() where id = new.conversation_id and business_id = new.business_id and ai_handled;
  begin
    perform public.zella_text_suggestion_ask(new.inbound_sms_id);
  exception when others then
    raise warning 'suggested reply not asked for text %: %', new.inbound_sms_id, sqlerrm;
  end;
  return null;
end $$;
-- anything the customer, the team or the receptionist writes ends the suggestion for the message before it. The conversation's
-- row is already locked by zella_conversation_touch, which runs first
create or replace function public.zella_text_suggestion_message_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_text_suggestion_end(new.conversation_id, case when new.sender_type = 'customer' then 'newer_message' else 'answered' end);
  return null;
end $$;
-- closed, spam, or the receptionist's again: ended. The team's again with the customer's last message unanswered: one is asked for
create or replace function public.zella_text_suggestion_conversation_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_sms text;
begin
  if old.spam is not null and new.spam is null and new.customer_id is null and new.channel = 'sms' then perform public.zella_text_sender_lead(new.id); end if;
  if new.spam is not null or new.status = 'closed' or new.ai_handled then
    perform public.zella_text_suggestion_end(new.id, case when new.spam is not null then 'spam' when new.status = 'closed' then 'conversation_closed' else 'receptionist_answers' end);
  elsif new.waiting and not old.waiting then
    begin
      select m.metadata ->> 'sms_id' into v_sms from public.conversation_messages m
       where m.conversation_id = new.id and m.sender_type in ('customer', 'agent', 'ai') order by m.created_at desc, (m.sender_type = 'customer'), m.id limit 1;
      if v_sms is not null then perform public.zella_text_suggestion_ask(v_sms::uuid); end if;
    exception when others then
      raise warning 'suggested reply not asked for conversation %: %', new.id, sqlerrm;
    end;
  end if;
  return null;
end $$;
-- an opt out ends the person's suggestions. One a person is deciding this moment is left to that decision, which checks the
-- opt out itself; never waited for, so an opt out is never held up (NN-8)
create or replace function public.zella_text_suggestion_opt_out_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.message_drafts set status = 'superseded', decided_at = now()
   where id in (select d.id from public.message_drafts d join public.customers c on c.id = d.customer_id and c.business_id = d.business_id
                 where d.business_id = new.business_id and d.status = 'pending' and d.conversation_id is not null
                   and (d.customer_id = new.customer_id or public.zella_digits(c.phone) = new.phone_digits) for update of d skip locked);
  return null;
exception when others then
  raise warning 'suggested replies not ended after an opt out: %', sqlerrm; return null;   -- still refused when somebody presses Send
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The worker's claim and report (server only)
-- ---------------------------------------------------------------------------------------------------------------
-- the rule zella_decide_draft has for every suggested message
create or replace function public.zella_text_has_price_or_promotion(p_body text) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(p_body ~ '[$€£]' or p_body ~* '\m(sale|discount|offer ends|promo)\M' or p_body ~* '%\s*off\M', false)
$$;

create or replace function public.zella_text_suggestion_failed(p_job_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.text_suggestion_jobs set status = 'dead_letter', reason = p_reason, claim_token = null, claim_expires_at = null, finished_at = now(), updated_at = now() where id = p_job_id;
  perform public.zella_platform_alert('text_suggestion_failed', 'Suggested replies are not being written',
    'The AI worker did not write a suggested reply after its tries. The customer''s text is in Messages as usual, without a suggestion.', 'warning', null, 'text_suggestion_failed', '{}'::jsonb);
end $$;

create or replace function public.zella_text_suggestion_claim(p_limit integer default 10) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.text_suggestion_jobs; v_block text; v_token uuid; v_out jsonb := '[]'::jsonb; v_careful boolean; v_cap integer; v_set text;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  -- one claim at a time, so the daily limit is counted right
  perform pg_advisory_xact_lock(hashtextextended('zella_text_suggestion_claim', 0));
  v_set := public.zella_setting('text_suggestions_daily_cap', '200'::jsonb) #>> '{}';
  v_cap := case when v_set ~ '^[0-9]{1,6}$' then v_set::integer else 200 end;
  for r in select * from public.text_suggestion_jobs where status = 'claimed' and claim_expires_at < now() order by claim_expires_at limit 100 for update skip locked loop
    if r.attempts >= r.max_attempts then perform public.zella_text_suggestion_failed(r.id, 'claim_timed_out');
    else update public.text_suggestion_jobs set status = 'pending', reason = 'claim_timed_out', claim_token = null, claim_expires_at = null, due_at = now(), updated_at = now() where id = r.id; end if;
  end loop;
  for r in select * from public.text_suggestion_jobs where status = 'pending' and due_at <= now() order by due_at, id limit least(greatest(coalesce(p_limit, 10), 1), 50) for update skip locked loop
    v_block := case when r.created_at < now() - interval '6 hours' then 'too_old' else public.zella_text_suggestion_block(r.inbound_sms_id) end;
    -- our cost, not the business's: at most this many a day for one business
    if v_block is null and (select count(*) from public.text_suggestion_jobs j where j.business_id = r.business_id and j.claimed_at > now() - interval '24 hours') >= v_cap then v_block := 'daily_cap'; end if;
    if v_block is not null then
      update public.text_suggestion_jobs set status = 'skipped', reason = v_block, finished_at = now(), updated_at = now() where id = r.id;
      continue;
    end if;
    v_token := gen_random_uuid();
    update public.text_suggestion_jobs set status = 'claimed', reason = null, claim_token = v_token, claimed_at = now(), claim_expires_at = now() + interval '2 minutes', attempts = attempts + 1, updated_at = now() where id = r.id;
    -- a regulated or sensitive business: only this one message and the business's own facts, never who wrote or what was said before (PRV-3, AI-5)
    v_careful := coalesce((select coalesce(i.regulated, false) or coalesce(i.sensitive, false) from public.businesses b join public.industries i on i.id = b.industry_id where b.id = r.business_id), true);
    v_out := v_out || jsonb_build_array(jsonb_build_object(
      'itemId', r.id, 'claimToken', v_token, 'careful', v_careful,
      'businessName', (select b.name from public.businesses b where b.id = r.business_id),
      'model', nullif(trim(public.zella_setting('voice_llm_model', '""'::jsonb) #>> '{}'), ''),
      -- the same facts the call and the text answers use (AI-1)
      'business', (public.zella_brain_context(r.business_id) - 'tools'),
      'knowledge', public.zella_brain_search(r.business_id, (select m.message_body from public.sms_messages m where m.id = r.inbound_sms_id), 3),
      'businessOpen', coalesce((public.zella_business_open(r.business_id, now()) ->> 'open')::boolean, true),
      'inboundText', (select m.message_body from public.sms_messages m where m.id = r.inbound_sms_id and m.business_id = r.business_id),
      'customerFirstName', case when not v_careful then (select nullif(trim(c.first_name), '') from public.customers c where c.id = r.customer_id and c.business_id = r.business_id) end,
      'recent', case when v_careful then '[]'::jsonb else (select coalesce(jsonb_agg(jsonb_build_object('from', x.sender_type, 'text', x.content) order by x.created_at), '[]'::jsonb)
                   from (select cm.sender_type, cm.content, cm.created_at from public.conversation_messages cm
                          where cm.conversation_id = r.conversation_id and cm.business_id = r.business_id and cm.created_at > now() - interval '7 days'
                            and cm.sender_type in ('customer', 'ai', 'agent') order by cm.created_at desc limit 10) x) end));
  end loop;
  return jsonb_build_object('items', v_out);
end $$;

-- what the AI answered: a suggestion, none, or failed. Nothing is ever sent from here
create or replace function public.zella_text_suggestion_report(p_item_id uuid, p_claim_token uuid, p_outcome jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.text_suggestion_jobs; v_kind text := p_outcome ->> 'kind'; v_body text; v_block text; v_start timestamptz := date_trunc('month', now());
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  if jsonb_typeof(p_outcome) is distinct from 'object' or v_kind is null or v_kind not in ('suggestion', 'none', 'failed') then raise exception 'INVALID_INPUT'; end if;
  v_body := nullif(trim(coalesce(p_outcome ->> 'text', '')), '');
  if v_kind = 'suggestion' and (jsonb_typeof(p_outcome -> 'text') is distinct from 'string' or v_body is null or length(v_body) > 300) then raise exception 'INVALID_INPUT'; end if;
  perform 1 from public.conversations c where c.id = (select j.conversation_id from public.text_suggestion_jobs j where j.id = p_item_id) for update;
  select * into r from public.text_suggestion_jobs where id = p_item_id for update;
  if not found then raise exception 'CLAIM_INVALID'; end if;
  -- the AI was asked: counted once per text for our own cost, never charged to the business (BIL-9, CST-1)
  if v_kind <> 'failed' and (r.status = 'superseded' or r.claim_token = p_claim_token) then
    insert into public.usage_records (business_id, usage_type, quantity, unit, period_start, period_end, source_id, idempotency_key, occurred_at, metadata)
    values (r.business_id, 'ai_text_suggestion', 1, 'suggestion', v_start, v_start + interval '1 month', r.id, 'ai_text_suggestion:' || r.id, now(), '{}'::jsonb)
    on conflict (idempotency_key) where idempotency_key is not null do nothing;
  end if;
  -- the customer wrote again, somebody answered, or it was closed while the AI worked: nothing is suggested
  if r.status = 'superseded' then return jsonb_build_object('result', 'superseded'); end if;
  if r.status <> 'claimed' or p_claim_token is null or r.claim_token is distinct from p_claim_token or r.claim_expires_at < now() then raise exception 'CLAIM_INVALID'; end if;
  if v_kind = 'failed' then
    if r.attempts >= r.max_attempts then perform public.zella_text_suggestion_failed(r.id, 'worker_failed'); return jsonb_build_object('result', 'dead_letter'); end if;
    update public.text_suggestion_jobs set status = 'pending', reason = 'worker_failed', claim_token = null, claim_expires_at = null, due_at = now() + interval '1 minute', updated_at = now() where id = r.id;
    return jsonb_build_object('result', 'retry');
  end if;
  v_block := case when v_kind = 'none' then 'no_suggestion' when public.zella_text_has_price_or_promotion(v_body) then 'price_or_promotion' else public.zella_text_suggestion_block(r.inbound_sms_id) end;
  if v_block is null then
    insert into public.message_drafts (business_id, customer_id, body, reason, conversation_id, inbound_sms_id)
    values (r.business_id, r.customer_id, v_body, null, r.conversation_id, r.inbound_sms_id);
  end if;
  update public.text_suggestion_jobs set status = case when v_block is null then 'done' else 'skipped' end, reason = v_block, claim_token = null, claim_expires_at = null, finished_at = now(), updated_at = now() where id = r.id;
  return jsonb_strip_nulls(jsonb_build_object('result', case when v_block is null then 'suggested' else 'skipped' end, 'reason', v_block));
end $$;

-- the worker is woken by the text, as the text answers' worker is (ARCHITECTURE section 15); both are created switched OFF
create or replace function public.zella_dispatch_text_suggestions() returns text
language plpgsql security definer set search_path = public as $$
declare v_base text := nullif(trim(public.zella_setting('n8n_base_url', '""'::jsonb) #>> '{}'), ''); v_secret text; n integer;
begin
  if not coalesce(public.zella_setting('n8n_dispatch_enabled', 'true'::jsonb) = 'true'::jsonb, true) then return 'switched_off'; end if;
  if v_base is null or v_base !~ '^https://' then return 'not_set_up'; end if;
  select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_n8n_secret' limit 1;
  if v_secret is null or v_secret = '' then return 'no_secret'; end if;
  select count(*) into n from public.text_suggestion_jobs where (status = 'pending' and due_at <= now()) or (status = 'claimed' and claim_expires_at < now());
  if n = 0 then return 'nothing_due'; end if;
  for i in 1 .. least(n, 10) loop   -- each run claims one text
    perform net.http_post(url := v_base || '/webhook/zella/run/text-suggestions', headers := jsonb_build_object('Content-Type', 'application/json', 'X-Zella-Secret', v_secret),
                          body := '{}'::jsonb, timeout_milliseconds := 25000);
  end loop;
  return 'called';
end $$;
create or replace function public.zella_kick_text_suggestions() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin perform public.zella_dispatch_text_suggestions();
  exception when others then raise warning 'zella_kick_text_suggestions: %', sqlerrm; end;
  return null;
end $$;

do $$ declare v_id bigint; begin
  if not exists (select 1 from pg_trigger where tgname = 'zella_kick_text_suggestions' and tgrelid = 'public.text_suggestion_jobs'::regclass) then
    create trigger zella_kick_text_suggestions after insert on public.text_suggestion_jobs for each statement execute function public.zella_kick_text_suggestions();
    alter table public.text_suggestion_jobs disable trigger zella_kick_text_suggestions;
  end if;
  if to_regnamespace('cron') is not null and not exists (select 1 from cron.job where jobname = 'zella_text_suggestions') then
    v_id := cron.schedule('zella_text_suggestions', '* * * * *', 'select public.zella_dispatch_text_suggestions()');
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then perform cron.alter_job(job_id := v_id, active := false);
    else update cron.job set active = false where jobid = v_id; end if;
  end if;
end $$;

create or replace trigger zella_text_sender_known after insert or update of phone on public.customers for each row when (new.phone is not null) execute function public.zella_text_sender_known_trg();
create or replace trigger zella_text_suggestion after insert on public.sms_messages for each row when (new.direction = 'inbound') execute function public.zella_text_suggestion_sms_trg();
create or replace trigger zella_text_suggestion after update of status on public.ai_text_replies for each row
  when (new.status is distinct from old.status and new.status in ('skipped', 'dry_run', 'handed_over', 'dead_letter', 'cancelled')) execute function public.zella_text_suggestion_reply_trg();
create or replace trigger zella_text_suggestion after insert on public.conversation_messages for each row when (new.sender_type in ('customer', 'agent', 'ai')) execute function public.zella_text_suggestion_message_trg();
create or replace trigger zella_text_suggestion after update of status, spam, ai_handled on public.conversations for each row
  when (new.status is distinct from old.status or new.spam is distinct from old.spam or new.ai_handled is distinct from old.ai_handled) execute function public.zella_text_suggestion_conversation_trg();
create or replace trigger zzz_zella_text_suggestion after insert on public.contact_consents for each row when (new.status = 'opted_out' and new.channel = 'sms') execute function public.zella_text_suggestion_opt_out_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 5. The team's list and its decision
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_list_drafts(p_business_id uuid) returns jsonb
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'body', d.body, 'reason', d.reason, 'customer_id', d.customer_id,
            'customer', nullif(trim(coalesce(c.first_name, '') || ' ' || coalesce(c.last_name, '')), ''), 'created_at', d.created_at,
            'kind', case when d.conversation_id is null then 'follow_up' else 'reply' end, 'conversation_id', d.conversation_id) order by d.created_at)
          from public.message_drafts d join public.customers c on c.id = d.customer_id
         where d.business_id = p_business_id and d.status = 'pending'
           -- one that can't be sent any more is never offered
           and (d.conversation_id is null or public.zella_can_contact(d.business_id, d.customer_id, 'sms', 'transactional'))), '[]'::jsonb);
end $$;

create or replace function public.zella_decide_draft(p_draft_id uuid, p_send boolean, p_body text default null) returns text
language plpgsql security definer set search_path to 'public', 'pg_temp' as $$
declare d public.message_drafts; c public.conversations; v_body text; v_id uuid; v_visit uuid; v_review boolean;
begin
  select * into d from public.message_drafts where id = p_draft_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  if not public.zella_has_role(d.business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  -- a reply in a conversation (D-369): its conversation is locked first, as every reply does, so a new message, a typed reply
  -- and two people pressing Send wait for each other
  if d.conversation_id is not null then select * into c from public.conversations where id = d.conversation_id and business_id = d.business_id for update; end if;
  select * into d from public.message_drafts where id = p_draft_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if d.status <> 'pending' then raise exception 'ALREADY_DECIDED' using detail = d.status; end if;
  if p_send then
    v_body := coalesce(nullif(trim(p_body), ''), d.body);
    if d.conversation_id is null then v_body := left(v_body, 300); end if;
    if public.zella_text_has_price_or_promotion(v_body) then raise exception 'NO_MARKETING_OR_PRICES'; end if;
    if d.conversation_id is not null then
      if c.id is null or c.customer_id is distinct from d.customer_id or not public.zella_can_contact(d.business_id, d.customer_id, 'sms', 'transactional') then raise exception 'CANNOT_REACH'; end if;
      -- decided first, so the reply below doesn't end it as answered; any refusal undoes both. The suggestion's own id is the
      -- request id: the reply path never sends it twice, and records it as the person's (sender agent)
      update public.message_drafts set status = 'sent', decided_by = auth.uid(), decided_at = now() where id = d.id;
      perform public.zella_message_send(d.business_id, d.id, v_body, d.conversation_id);
    else
      -- zella_checkins_one_per_visit (COM-4): an after-visit draft, whose entity is this customer's booking, is that visit's check-in
      v_visit := (select ap.id from public.appointments ap where ap.id = d.entity_id and ap.business_id = d.business_id and ap.customer_id = d.customer_id);
      -- a draft that asks for a review stays a review request, as the automation marks it when it isn't a draft (its text
      -- carries the business's review link, which is how the automation's {review_link} is written): never a check-in
      -- (CodeAnt on #285) the draft's own mark when the automation made it so (review_request); the link check is only for
      -- a draft made before zella_checkins_one_per_visit, which has no mark
      v_review := coalesce(d.review_request, (select position(b.setup_data ->> 'review_link' in v_body) > 0 from public.businesses b
                             where b.id = d.business_id and nullif(b.setup_data ->> 'review_link', '') is not null), false);
      v_id := public.zella_queue_customer_message(d.business_id, d.customer_id, 'record_status_update',
                jsonb_build_object('status_line', v_body, 'status', 'draft', 'record_title', case when v_visit is not null then 'your visit' else '' end, 'review', v_review), interval '0', v_visit, interval '0');
      if v_id is null then raise exception 'CANNOT_REACH'; end if;
      update public.message_drafts set status = 'sent', decided_by = auth.uid(), decided_at = now() where id = d.id;
    end if;
  else
    update public.message_drafts set status = 'dismissed', decided_by = auth.uid(), decided_at = now() where id = d.id;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (d.business_id, auth.uid(), case when p_send then 'draft_sent' else 'draft_dismissed' end, 'message_draft', d.id, jsonb_build_object('customer_id', d.customer_id));
  return case when p_send then 'queued' else 'dismissed' end;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Spam is never answered by the receptionist, and the export list names the new queue
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare e record; d text; begin
  for e in select * from (values
    ('public.zella_ai_text_decide(uuid)', '  if c.id is null or not coalesce(c.ai_handled, false) then',
     E'  if c.spam is not null then return jsonb_build_object(''decision'', ''skip'', ''reason'', ''spam''); end if;\n  if c.id is null or not coalesce(c.ai_handled, false) then'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', '  if not coalesce(c.ai_handled, false) then', '  if c.spam is not null or not coalesce(c.ai_handled, false) then'),
    ('public.zella_ai_text_answers(uuid,uuid)', 'and c.channel = ''sms'' and c.status <> ''closed'' and not coalesce(c.ai_handled, false))',
     'and c.channel = ''sms'' and (c.spam is not null or (c.status <> ''closed'' and not coalesce(c.ai_handled, false))))'),
    ('public.zella_export_left_out()', '''store_lookup_guards'',', '''store_lookup_guards'', ''text_suggestion_jobs'',')
  ) x(sig, was, now) loop
    d := pg_get_functiondef(e.sig::regprocedure);
    continue when position(e.now in d) > 0;
    if length(d) - length(replace(d, e.was, '')) <> length(e.was) then raise exception 'PATCH_FAILED: %', e.sig; end if;
    execute replace(d, e.was, e.now);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 7. Execute rights (SEC-6, SEC-7), and the result is exactly this file's
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare e record; begin
  for e in select * from (values
    ('public.zella_text_keyword(uuid,text,text)', '339536487477bb2f1cf969243c147561'),
    ('public.zella_text_looks_spam(uuid,text,text)', '8c98a8fa67e5fbd2e28d96d7ffadc8d2'),
    ('public.zella_text_sender_lead(uuid)', '147a7c5f547d7896634b36ab60ad1845'),
    ('public.zella_text_sender_link(uuid,uuid,text)', '98ef25e875f04292236a56c671efd082'),
    ('public.zella_text_sender_known_trg()', '7feb6ab6cbe1d13d2caad127d621b54b'),
    ('public.zella_text_suggestion_end(uuid,text)', '0ed2d66b144dcacabd281635deab9df0'),
    ('public.zella_text_suggestion_block(uuid)', '1ca9976c8ab592fa5fa09f7179d80ac3'),
    ('public.zella_text_suggestion_ask(uuid)', '49e31a2542d6d734421a9afa95774b34'),
    ('public.zella_text_suggestion_sms_trg()', '284cf5991d3d8a40116ba64cca0cfd06'),
    ('public.zella_text_suggestion_reply_trg()', 'fc557cb373d311cb502495dae3902bfe'),
    ('public.zella_text_suggestion_message_trg()', 'fd22808a45950418aca72c98b5809792'),
    ('public.zella_text_suggestion_conversation_trg()', 'd01351a0f434b06fb0c52932bb11c44e'),
    ('public.zella_text_suggestion_opt_out_trg()', '1a23e7528d4fc43be5b6fd4fe16335d0'),
    ('public.zella_text_has_price_or_promotion(text)', 'c11d63d6a5b1bd2a4bc3eb64d8f70259'),
    ('public.zella_text_suggestion_failed(uuid,text)', '42806d150debab34cfbfd9891c1ef01e'),
    ('public.zella_text_suggestion_claim(integer)', '59dd9883c90c791ca2f920f95dc99960'),
    ('public.zella_text_suggestion_report(uuid,uuid,jsonb)', 'b650f0d54b03e3d0d5de2a756f901d48'),
    ('public.zella_dispatch_text_suggestions()', '28c5057867072118ab968ed3514a2791'),
    ('public.zella_kick_text_suggestions()', '3f58a74b30522095d8e997b7876127c6')
  ) x(sig, want) loop
    execute format('revoke all on function %s from public, anon, authenticated', e.sig);
    execute format('grant execute on function %s to service_role', e.sig);
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'VERSION_MISMATCH: % did not come out as this file''s version', e.sig; end if;
  end loop;
  for e in select * from (values
    ('public.zella_ai_text_enqueue_trg()', '6765bc6af7c0bd545cea8af651380cf0'),
    ('public.zella_list_drafts(uuid)', 'cf533602b130849210e0a2af565c2a6a'),
    ('public.zella_decide_draft(uuid,boolean,text)', 'c9d5059c26f3e9f872527e5e8a8c76fb'),
    ('public.zella_ai_text_decide(uuid)', '28bdd49b77030661072829ef6702387e'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', 'c6a1b9b3eeb6706ad8b29d62d3d93984'),
    ('public.zella_ai_text_answers(uuid,uuid)', 'db13f8aac38c2886f9b32520cd57c55c')
  ) x(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'VERSION_MISMATCH: % did not come out as this file''s version', e.sig; end if;
  end loop;
end $$;
commit;
