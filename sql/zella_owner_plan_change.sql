-- Zella Voice: only the business owner changes the plan, in Settings, Plan or by phone with a one-time code (owner
-- decisions, 13 Dec 2026; docs/PAYMENTS_ARCHITECTURE.md §6.6b, docs/DECISIONS.md D-290). Built switched off.
-- PURPOSE
--   The owner, in the web CRM (Settings, Plan):
--     zella_owner_plan_options(business)        what every member sees: Core, Nova and Apex from the price list
--                                               (amounts for owners, admins and managers only), the plan in force, the
--                                               open change, and whether this person can change it (the owner only)
--     zella_owner_plan_change_start(b, tier)    the owner only (code verified session): an upgrade gets Stripe's own
--                                               prorated preview; a downgrade is scheduled from the period end.
--                                               Payments off: a dry run, nothing changes (ARC-8)
--     zella_owner_plan_change_pay(b, change, amount)   "Pay $X and upgrade": the amount must be the preview the owner
--                                               saw (AMOUNT_CHANGED), then the existing confirm charges the saved card
--     zella_owner_plan_change_refresh(b, change) a fresh preview once 15 minutes have passed
--     zella_owner_plan_change_cancel(b, change)  before the owner confirmed: cancelled, nothing was sent to Stripe;
--                                               a scheduled downgrade: released at Stripe first; confirmed: refused
--                                               (PAYMENT_IN_PROGRESS, the payment is being taken)
--   By phone, an admin with billing.manage (two step sign in), in three steps:
--     zella_admin_plan_change_caller(business)  the owner on file (full name), their email and phone shown masked, and
--                                               whether texts are allowed (the owner's own "texts from Zella Voice"
--                                               choice, business_members.sms_alerts)
--     zella_admin_plan_change_code_send(b, owner, channel, name_confirmed)   a 6-digit code to the owner's email (always)
--                                               or phone (only with that choice on), lasting 10 minutes. Stored only as a
--                                               hash; never returned or shown. At most 1 a minute and 5 an hour per
--                                               business, 20 an hour per admin. Through the existing queues, which stay in
--                                               dry run while email_live / sms_live are off
--     zella_admin_plan_change_code_check(verification, code)   3 tries; then locked, the change stops, the owner is told
--     zella_admin_phone_plan_change_start(verification, tier)   within 30 minutes of the check, once: the same start as
--                                               the owner's, audited "Owner asked by phone, verified by <text|email> code"
--                                               with the admin's name
--     zella_admin_plan_change_send_link(change)  the "link" is the owner's own signed-in confirm page (Settings, Billing,
--                                               Plan changes), where the owner presses Pay. Only while the change waits
--                                               for the owner; at most 1 a minute and 5 in all
--     zella_admin_plan_change_waiting(business)  Billing's "Plan change waiting for payment" card
--     zella_admin_phone_plan_change_cancel(change, reason)   only before the owner confirmed (nothing sent to Stripe)
--   The code is never kept readable: plan_change_verifications holds its sha256; the email (code V1) and the text carry it
--   only until they are sent, used, locked or expired, then the stored words are masked (triggers and
--   zella_plan_change_code_wipe); code emails are hidden from business members' reads (a restrictive row rule) and
--   masked in zella_admin_platform_email_detail; the stored text message is masked as it is written.
-- DEPENDS ON: sql/zella_plan_change_on_effect.sql.
-- WHO CAN DO WHAT AFTER: business owners start, pay, refresh and cancel their own plan change; other members read the
--   plans without changing them (staff and viewers without amounts); admins with billing.manage verify and start by
--   phone; billing readers see the waiting card. Everything else is server only.
-- VERSION GUARD (DB-3): zella_admin_platform_email_detail must be production's version (archived first) or this file's;
--   each new function absent or this file's. SAFE TO RUN TWICE (DB-2).
-- VERIFY: tests/owner_plan_change/run.sh (isolated copy only).
-- ROLLBACK: sql/rollback/zella_owner_plan_change_rollback.sql (refuses while verifications exist; ROLLBACK_HAS_DATA).
-- Nothing is sent, charged or called: payments_live, email_live and sms_live stay off. Owner approval before production.
-- Rules: BIL-1, BIZ-7, NN-2, NN-3, NN-9, NN-11, SEC-5..9, SEC-18, TEN-1..5, TEN-9, PRV-7, DB-1..13, ARC-8, COM-1.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_admin_platform_email_detail(uuid)": ["94b421aa140fc4c0642d6366b02b3c5d", "39eeef47063fc7ebc41e11457d794dc8"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_code_mask(text)": "b9d7f1de80a1554b70cae469344c0ba2",
    "public.zella_plan_change_owner_contact(uuid,uuid)": "6194a44e736bf36ba34177c0d4f2cd45",
    "public.zella_plan_change_code_wipe(uuid)": "b32628ec29cdfc90ec0bfc4c125dc5f5",
    "public.zella_plan_change_codes_sweep(uuid)": "c354fb8af983411301dfec7a2664faa4",
    "public.zella_plan_change_email(uuid,uuid,text,text,text,text,text)": "3d125bf6b9ba01647163b175f81b6902",
    "public.zella_plan_change_text(uuid,uuid,uuid,text,text)": "6a613cea12bb8925c23ff93b07eae54c",
    "public.zella_plan_code_email_trg()": "ce7ab7030e315236f1573a5d2dcb7cb0",
    "public.zella_plan_code_sms_trg()": "b405b13ee1c20822126a2fc4d611fa18",
    "public.zella_plan_code_note_trg()": "8ae80132bf19fe371f9891b5f8fce114",
    "public.zella_owner_plan_options(uuid)": "abd446f665d21e0b17c47dfcbbc5eb1e",
    "public.zella_owner_plan_change_start(uuid,text)": "14cef55f189e5783c06fb55d5e578da1",
    "public.zella_owner_plan_change_pay(uuid,uuid,bigint)": "a65b0378f587d04bf71ad29c2a668f3b",
    "public.zella_owner_plan_change_refresh(uuid,uuid)": "d6acd44568c5a38333e292a87491d7c6",
    "public.zella_owner_plan_change_cancel(uuid,uuid)": "58ee1718d6a8bbb0a6a396f81505284b",
    "public.zella_admin_plan_change_caller(uuid)": "d7c39e1dc34f169ac11eb0e47ee07726",
    "public.zella_admin_plan_change_code_send(uuid,uuid,text,boolean)": "d891abdcc0487c96f1371c2e31c3ca7d",
    "public.zella_admin_plan_change_code_check(uuid,text)": "4991baf798ad3fe3e4a09832a2509367",
    "public.zella_admin_phone_plan_change_start(uuid,text)": "d4f346b1122fd1af4c7b0d44372dc513",
    "public.zella_admin_plan_change_send_link(uuid)": "db5f6311fd29472ac626d57b392df367",
    "public.zella_admin_plan_change_waiting(uuid)": "921d4c7c2322682eb03cdb4fa6252290",
    "public.zella_plan_change_link_refusal(billing_plan_changes)": "4cfee53f6ab387f06b39a575406b737f",
    "public.zella_admin_phone_plan_change_cancel(uuid,text)": "8644872987dcda43b47975a2d66b4be7"
  }';
begin
  if to_regprocedure('public.zella_plan_change_begin(uuid,text,text,text,uuid)') is null
     or to_regprocedure('public.zella_plan_change_cancel_preparing(uuid,uuid,text,text)') is null
     or to_regprocedure('public.zella_plan_change_subscription_ok(uuid)') is null
     or to_regprocedure('public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])') is null
     or to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null
     or to_regprocedure('extensions.gen_random_bytes(integer)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_change_on_effect.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_owner_plan_change', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Tables
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.plan_change_verifications (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete restrict,
  owner_user_id uuid not null,
  admin_user_id uuid not null,
  channel text not null check (channel in ('email', 'text')),
  destination_masked text not null check (length(destination_masked) between 3 and 80),
  name_confirmed boolean not null check (name_confirmed),   -- the admin confirmed the caller said the owner's full name
  code_hash text not null check (code_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null,
  tries integer not null default 0 check (tries between 0 and 3),
  status text not null default 'sent' check (status in ('sent', 'verified', 'locked', 'expired', 'used', 'cancelled')),
  verified_at timestamptz,
  used_at timestamptz,
  change_id uuid,
  created_at timestamptz not null default now(),
  constraint plan_change_verifications_id_business_key unique (id, business_id),
  constraint plan_change_verifications_change_fkey foreign key (change_id, business_id) references public.billing_plan_changes (id, business_id) on delete restrict
);
create index if not exists plan_change_verifications_business_idx on public.plan_change_verifications (business_id, created_at desc);
create index if not exists plan_change_verifications_admin_idx on public.plan_change_verifications (admin_user_id, created_at desc);
create index if not exists plan_change_verifications_change_idx on public.plan_change_verifications (change_id) where change_id is not null;
create unique index if not exists plan_change_verifications_one_sent_uidx on public.plan_change_verifications (business_id) where status = 'sent';
alter table public.plan_change_verifications enable row level security;
revoke all on public.plan_change_verifications from public, anon, authenticated;
grant select, insert, update on public.plan_change_verifications to service_role;

alter table public.billing_plan_changes add column if not exists verification_id uuid;
alter table public.billing_plan_changes add column if not exists link_sent_at timestamptz;
alter table public.billing_plan_changes add column if not exists link_sent_by uuid;
alter table public.billing_plan_changes add column if not exists links_sent integer not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'billing_plan_changes_verification_fkey') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_verification_fkey foreign key (verification_id, business_id)
      references public.plan_change_verifications (id, business_id) on delete restrict;
  end if;
  if not exists (select 1 from pg_constraint where conname = 'billing_plan_changes_links_sent_check') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_links_sent_check check (links_sent between 0 and 5);
  end if;
end $$;
create index if not exists billing_plan_changes_verification_idx on public.billing_plan_changes (verification_id) where verification_id is not null;

-- code emails are never readable by business members (the owner and the business's admins read platform_emails rows)
drop policy if exists platform_emails_no_plan_codes on public.platform_emails;
create policy platform_emails_no_plan_codes on public.platform_emails as restrictive for select to authenticated using (code <> 'V1');

-- ---------------------------------------------------------------------------------------------------------------
-- 2. The code, never readable
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_plan_code_mask(p text) returns text
language sql immutable set search_path = '' as $$
  select regexp_replace(p, '[0-9]{6}', '••••••', 'g');
$$;

-- An email with a code is masked as soon as it is finished (sent, dry run, suppressed, failed or held).
create or replace function public.zella_plan_code_email_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.code = 'V1' and new.status in ('sent', 'dry_run', 'suppressed', 'failed', 'held') then
    new.html := public.zella_plan_code_mask(new.html); new.text_body := public.zella_plan_code_mask(new.text_body);
  end if;
  return new;
end $$;
drop trigger if exists zella_plan_code_email on public.platform_emails;
create trigger zella_plan_code_email before update on public.platform_emails for each row execute function public.zella_plan_code_email_trg();

-- The stored copy of a code text is masked as it is written; the sender gets the words from the claim itself.
create or replace function public.zella_plan_code_sms_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.metadata ->> 'staff_alert' = 'true' and coalesce(new.metadata ->> 'dedupe_key', '') ~ '^staffsms:[0-9a-f-]{36}:'
     and exists (select 1 from public.staff_notifications n where n.id = split_part(new.metadata ->> 'dedupe_key', ':', 2)::uuid and n.kind = 'plan_change_code') then
    new.message_body := public.zella_plan_code_mask(new.message_body);
  end if;
  return new;
end $$;
drop trigger if exists zella_plan_code_sms on public.sms_messages;
create trigger zella_plan_code_sms before insert on public.sms_messages for each row execute function public.zella_plan_code_sms_trg();

-- The notification behind a code text is masked once the text is sent or skipped.
create or replace function public.zella_plan_code_note_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'plan_change_code' and new.sms_status in ('done', 'skipped', 'dry_run') then new.body := public.zella_plan_code_mask(new.body); end if;
  return new;
end $$;
drop trigger if exists zella_plan_code_note on public.staff_notifications;
create trigger zella_plan_code_note before update on public.staff_notifications for each row execute function public.zella_plan_code_note_trg();

-- Wipes a code's words wherever they wait: an unsent email is suppressed, a pending text skipped, both masked.
create or replace function public.zella_plan_change_code_wipe(p_verification uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.platform_emails set status = case when status in ('queued', 'sending') then 'suppressed' else status end,
         last_error = case when status in ('queued', 'sending') then 'The code was used, cancelled or expired' else last_error end,
         html = public.zella_plan_code_mask(html), text_body = public.zella_plan_code_mask(text_body)
   where code = 'V1' and dedupe_key = 'email:V1:' || p_verification;
  update public.staff_notifications set sms_status = case when sms_status in ('pending', 'sending') then 'skipped' else sms_status end,
         body = public.zella_plan_code_mask(body)
   where kind = 'plan_change_code' and entity_id = p_verification;
end $$;

-- Codes past their 10 minutes expire (with their words wiped). Called by the phone path's reads and writes.
create or replace function public.zella_plan_change_codes_sweep(p_business_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare v record; n integer := 0;
begin
  for v in update public.plan_change_verifications set status = 'expired'
            where status = 'sent' and expires_at <= now() and (p_business_id is null or business_id = p_business_id) returning id loop
    perform public.zella_plan_change_code_wipe(v.id); n := n + 1;
  end loop;
  return n;
end $$;

-- The owner on file: full name, email, phone, and whether they allow texts from Zella Voice.
create or replace function public.zella_plan_change_owner_contact(p_business_id uuid, p_owner uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r record; v_digits text; v_phone text; v_local text; v_dom text;
begin
  select m.user_id, m.sms_alerts, u.email, trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')) as name, p.phone into r
    from public.business_members m join auth.users u on u.id = m.user_id left join public.profiles p on p.id = m.user_id
   where m.business_id = p_business_id and m.user_id = p_owner and m.role = 'owner' and m.status = 'active';
  if r.user_id is null then return null; end if;
  v_digits := regexp_replace(coalesce(r.phone, ''), '\D', '', 'g');
  v_phone := case when coalesce(r.phone, '') like '+%' and length(v_digits) between 8 and 15 then '+' || v_digits
                  when length(v_digits) = 10 then '+1' || v_digits
                  when length(v_digits) = 11 and left(v_digits, 1) = '1' then '+' || v_digits end;
  v_local := split_part(coalesce(r.email, ''), '@', 1); v_dom := split_part(coalesce(r.email, ''), '@', 2);
  return jsonb_build_object('user_id', r.user_id, 'name', nullif(r.name, ''), 'email', r.email, 'phone', v_phone,
    'texts_allowed', coalesce(r.sms_alerts, false) and v_phone is not null,
    'email_masked', case when v_dom <> '' then left(v_local, 1) || '…@' || v_dom end,
    'phone_masked', case when v_phone is not null then '••• ' || right(v_phone, 4) end);
end $$;

-- An email from Zella Voice to the owner, through the platform outbox (dry run while email_live is off).
create or replace function public.zella_plan_change_email(p_business_id uuid, p_owner uuid, p_code text, p_key text, p_subject text, p_lines text, p_link text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c jsonb := public.zella_plan_change_owner_contact(p_business_id, p_owner); v_html text; v_text text; v_biz text;
begin
  if c is null or c ->> 'email' is null then return null; end if;
  select name into v_biz from public.businesses where id = p_business_id;
  v_text := p_lines || case when p_link is not null then E'\n\n' || p_link else '' end || E'\n\nZella Voice, for ' || coalesce(v_biz, 'your business') || '.';
  v_html := '<p>' || replace(replace(replace(replace(p_lines, '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), E'\n', '<br>') || '</p>'
         || case when p_link is not null then '<p><a href="' || replace(p_link, '"', '%22') || '">Open your plan change</a></p>' else '' end
         || '<p>Zella Voice, for ' || replace(replace(coalesce(v_biz, 'your business'), '&', '&amp;'), '<', '&lt;') || '.</p>';
  return public.zella_queue_platform_email(p_business_id, p_code, 'email:' || p_code || ':' || p_key, c ->> 'email', p_subject, v_html, v_text, true, p_owner);
end $$;

-- A text from Zella Voice to the owner, only when they allow texts (business_members.sms_alerts), through the existing
-- staff text path (zella_claim_staff_sms: sms_live and the platform number; dry while off).
create or replace function public.zella_plan_change_text(p_business_id uuid, p_owner uuid, p_entity uuid, p_kind text, p_words text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c jsonb := public.zella_plan_change_owner_contact(p_business_id, p_owner); v uuid;
begin
  if c is null or not (c ->> 'texts_allowed')::boolean then return null; end if;
  perform set_config('zella.notify_via', 'sms', true);
  v := public.zella_notify(p_business_id, p_kind, 'Plan change', p_words, 'urgent', null, p_entity, p_owner);
  perform set_config('zella.notify_via', '', true);
  -- not waiting to be sent (texts off: recorded as a dry run, sql/zella_staff_sms_dry_run.sql): a code is masked now
  if p_kind = 'plan_change_code' then
    update public.staff_notifications set body = public.zella_plan_code_mask(body) where id = v and coalesce(sms_status, '') not in ('pending', 'sending');
  end if;
  return v;
end $$;

-- Admins' message reader: a code email's words are masked whatever its state (the code is never shown to an admin).
create or replace function public.zella_admin_platform_email_detail(p_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare e public.platform_emails; v_name text;
begin
  perform public.zella_admin_require('businesses.view');
  select * into e from public.platform_emails where id = p_id;
  if e.id is null then raise exception 'NOT_FOUND'; end if;
  select name into v_name from public.businesses where id = e.business_id;
  perform public.zella_admin_audit('comms.platform_email_viewed', 'platform_email', e.id, e.business_id, null,
    jsonb_build_object('code', e.code, 'status', e.status));
  -- zella_owner_plan_change: a plan change code (V1) is never readable here
  if e.code = 'V1' then e.html := public.zella_plan_code_mask(e.html); e.text_body := public.zella_plan_code_mask(e.text_body); end if;
  return jsonb_build_object('id', e.id, 'business_id', e.business_id, 'business_name', v_name, 'code', e.code,
    'to_email', e.to_email, 'cc', to_jsonb(e.cc), 'subject', e.subject, 'html', e.html, 'text_body', e.text_body,
    'mandatory', e.mandatory, 'status', e.status, 'attempts', e.attempts, 'last_error', e.last_error,
    'created_at', e.created_at, 'sent_at', e.sent_at, 'next_attempt_at', e.next_attempt_at,
    'can_manage', public.zella_admin_can('comms.manage'));
end
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The owner, in Settings
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_owner_plan_options(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_role text; v_money boolean; o jsonb := public.zella_plan_step_options(); cur public.business_plans; s public.subscriptions;
  x jsonb; v_plans jsonb := '[]'::jsonb; v_open jsonb;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select role into v_role from public.business_members where business_id = p_business_id and user_id = auth.uid() and status = 'active';
  if v_role is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_money := v_role in ('owner', 'admin', 'manager');   -- TEN-9: staff never see money settings, viewers no amounts
  cur := public.zella_billing_plan_current(p_business_id);
  select * into s from public.subscriptions where business_id = p_business_id;
  for x in select * from jsonb_array_elements(coalesce(o -> 'plans', '[]'::jsonb)) loop
    v_plans := v_plans || jsonb_build_array(jsonb_build_object('tier', x ->> 'tier', 'name', x ->> 'name',
      'price_cents', case when v_money then (x #>> array[coalesce(cur.billing_interval, 'monthly'), 'price_cents'])::bigint end,
      'minutes', (x #>> array[coalesce(cur.billing_interval, 'monthly'), 'minutes'])::int,
      'locations', (x #>> array[coalesce(cur.billing_interval, 'monthly'), 'locations'])::int));
  end loop;
  if v_role = 'owner' then v_open := public.zella_owner_plan_change(p_business_id); end if;
  return jsonb_build_object('can_change', v_role = 'owner', 'role', v_role, 'currency', 'USD', 'catalog_version', o ->> 'catalog_version',
    'interval', coalesce(cur.billing_interval, 'monthly'), 'plans', v_plans,
    'custom_from_cents', case when v_money then (o #>> array['custom', 'from', case when cur.billing_interval = 'yearly' then 'yearly_price_cents' else 'monthly_price_cents' end])::bigint end,
    'current', case when cur.id is not null then jsonb_build_object('tier', cur.tier, 'price_cents', case when v_money then cur.price_cents end, 'minutes', cur.minutes) end,
    'period_end', s.current_period_end, 'payments_live', public.zella_payments_live(),
    -- CodeAnt on #811: whether a change can start now (one rule with the start): payments off is a dry run
    'subscription_active', public.zella_plan_change_subscription_ok(p_business_id),
    'change_available', not public.zella_payments_live() or public.zella_plan_change_subscription_ok(p_business_id),
    'stripe_managed', coalesce(s.provider = 'stripe' and s.status not in ('cancelled', 'expired'), false),
    'auto_pay_on', case when v_role = 'owner' then public.zella_extra_auto_debit_on(p_business_id) end, 'open', v_open);
end $$;

create or replace function public.zella_owner_plan_change_start(p_business_id uuid, p_tier text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);   -- the active owner, code verified session
  -- asked again for the same plan while it still waits: the same change (no second preview or schedule)
  select * into c from public.billing_plan_changes where business_id = p_business_id and to_tier = p_tier and created_by = auth.uid()
     and status in ('preparing', 'previewed', 'confirmed', 'scheduled') and not (status = 'previewed' and preview_expires_at <= now())
   order by created_at desc limit 1;
  if c.id is not null then return jsonb_build_object('dry_run', false, 'change_id', c.id, 'direction', c.direction, 'status', c.status, 'to_tier', c.to_tier, 'changed', false); end if;
  return public.zella_plan_change_begin(p_business_id, p_tier, 'owner', 'Owner chose it in Settings', auth.uid()) || jsonb_build_object('changed', true);
end $$;

create or replace function public.zella_owner_plan_change_pay(p_business_id uuid, p_change_id uuid, p_amount_minor bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if p_amount_minor is null then raise exception 'INVALID_INPUT'; end if;
  -- CodeAnt on #811: read under the change's lock, held to the confirm in this same transaction, so a preview replaced
  -- meanwhile is waited for and then refused, never charged at an amount the owner didn't see
  select * into c from public.billing_plan_changes where id = p_change_id and business_id = p_business_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status = 'previewed' and c.preview_total_minor is distinct from p_amount_minor then raise exception 'AMOUNT_CHANGED'; end if;
  return public.zella_owner_plan_change_confirm(p_business_id, p_change_id);
end $$;

create or replace function public.zella_owner_plan_change_refresh(p_business_id uuid, p_change_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into c from public.billing_plan_changes where id = p_change_id and business_id = p_business_id for update;
  if c.id is null or c.direction <> 'up' then raise exception 'NOT_FOUND'; end if;
  if c.status = 'preparing' or (c.status = 'previewed' and c.preview_expires_at > now()) then
    return jsonb_build_object('change_id', c.id, 'status', c.status, 'changed', false);
  end if;
  if c.status not in ('previewed', 'expired') then raise exception 'INVALID_INPUT'; end if;
  if exists (select 1 from public.billing_plan_changes where subscription_id = c.subscription_id and id <> c.id
               and status in ('preparing', 'previewed', 'confirmed', 'scheduled')) then raise exception 'CHANGE_OPEN'; end if;
  update public.billing_plan_changes set status = 'preparing', preview_total_minor = null, preview_expires_at = null, proration_date = null, updated_at = now()
   where id = c.id;
  perform public.zella_plan_change_next(c.id);
  return jsonb_build_object('change_id', c.id, 'status', 'preparing', 'changed', true);
end $$;

create or replace function public.zella_owner_plan_change_cancel(p_business_id uuid, p_change_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  select * into c from public.billing_plan_changes where id = p_change_id and business_id = p_business_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status = 'cancelled' then return jsonb_build_object('change_id', c.id, 'status', c.status, 'changed', false); end if;
  if c.status = 'confirmed' then raise exception 'PAYMENT_IN_PROGRESS'; end if;
  if c.status = 'scheduled' then
    if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
    return public.zella_plan_change_release(c.id, 'Owner cancelled it in Settings', auth.uid());
  end if;
  -- CodeAnt on #811: one cancel for a change still being set up (a downgrade's queued schedule request included)
  return public.zella_plan_change_cancel_preparing(c.id, auth.uid(), 'owner', null);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. By phone: verify, choose, send the link (billing.manage, two step sign in)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_plan_change_caller(p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb := '[]'::jsonb; m record; c jsonb; ver public.plan_change_verifications;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  perform public.zella_plan_change_codes_sweep(p_business_id);
  for m in select user_id from public.business_members where business_id = p_business_id and role = 'owner' and status = 'active' order by created_at, user_id loop
    c := public.zella_plan_change_owner_contact(p_business_id, m.user_id);
    v := v || jsonb_build_array(jsonb_build_object('user_id', c ->> 'user_id', 'name', c ->> 'name', 'email_masked', c ->> 'email_masked',
      'phone_masked', case when (c ->> 'texts_allowed')::boolean then c ->> 'phone_masked' end, 'texts_allowed', (c ->> 'texts_allowed')::boolean));
  end loop;
  select * into ver from public.plan_change_verifications where business_id = p_business_id and admin_user_id = auth.uid()
     and status in ('sent', 'verified') order by created_at desc limit 1;
  return jsonb_build_object('owners', v, 'payments_live', public.zella_payments_live(),
    'subscription_active', public.zella_plan_change_subscription_ok(p_business_id),
    'change_available', not public.zella_payments_live() or public.zella_plan_change_subscription_ok(p_business_id),
    'verification', case when ver.id is not null then jsonb_build_object('id', ver.id, 'status', ver.status, 'channel', ver.channel,
      'destination', ver.destination_masked, 'expires_at', ver.expires_at, 'tries_left', 3 - ver.tries, 'owner_user_id', ver.owner_user_id) end);
end $$;

create or replace function public.zella_admin_plan_change_code_send(p_business_id uuid, p_owner uuid, p_channel text, p_name_confirmed boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c jsonb; v_code text; ver public.plan_change_verifications; v_prev uuid; v_delivery text; v_id uuid := gen_random_uuid(); v_note uuid;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_channel not in ('email', 'text') then raise exception 'INVALID_INPUT'; end if;
  if p_name_confirmed is not true then raise exception 'NAME_NOT_CONFIRMED'; end if;
  perform 1 from public.businesses where id = p_business_id for update;   -- one send at a time per business
  c := public.zella_plan_change_owner_contact(p_business_id, p_owner);
  if c is null then raise exception 'NOT_FOUND'; end if;
  if p_channel = 'text' and not (c ->> 'texts_allowed')::boolean then raise exception 'TEXT_NOT_ALLOWED'; end if;
  if p_channel = 'email' and c ->> 'email_masked' is null then raise exception 'NO_EMAIL'; end if;
  perform public.zella_plan_change_codes_sweep(p_business_id);
  -- CodeAnt on #811: the per-admin hourly limit is counted under a lock per admin (after the business lock, always in
  -- that order), so codes for two businesses at the same moment can't both pass it
  perform pg_advisory_xact_lock(hashtextextended('zella_plan_code_admin:' || auth.uid()::text, 0));
  if exists (select 1 from public.plan_change_verifications where business_id = p_business_id and created_at > now() - interval '1 minute') then raise exception 'TOO_SOON'; end if;
  if (select count(*) from public.plan_change_verifications where business_id = p_business_id and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from public.plan_change_verifications where admin_user_id = auth.uid() and created_at > now() - interval '1 hour') >= 20 then
    raise exception 'TOO_MANY_CODES';
  end if;
  -- a new code replaces one still waiting (its words wiped)
  for v_prev in update public.plan_change_verifications set status = 'cancelled' where business_id = p_business_id and status = 'sent' returning id loop
    perform public.zella_plan_change_code_wipe(v_prev);
  end loop;
  v_code := lpad(((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text, 6, '0');
  insert into public.plan_change_verifications (id, business_id, owner_user_id, admin_user_id, channel, destination_masked, name_confirmed, code_hash, expires_at)
  values (v_id, p_business_id, p_owner, auth.uid(), p_channel, case p_channel when 'text' then c ->> 'phone_masked' else c ->> 'email_masked' end, true,
          encode(sha256(convert_to(v_id::text || ':' || v_code, 'UTF8')), 'hex'), now() + interval '10 minutes')
  returning * into ver;
  if p_channel = 'email' then
    perform public.zella_plan_change_email(p_business_id, p_owner, 'V1', ver.id::text, 'Your Zella Voice code',
      'Your Zella Voice code is ' || v_code || E'.\nRead it to the Zella Voice team member on your call. It works for 10 minutes.\nIf you are not on a call with Zella Voice, do not share it, and tell us.', null);
    v_delivery := case when coalesce((select value::text = 'true' from public.platform_settings where key = 'email_live'), false) then 'queued' else 'dry_run' end;
  else
    v_note := public.zella_plan_change_text(p_business_id, p_owner, ver.id, 'plan_change_code',
      'Your code is ' || v_code || '. Read it to the Zella Voice team member on your call. It works for 10 minutes.');
    -- what the text path recorded: waiting for the sender, or a dry run while texts are off
    v_delivery := case when (select sms_status from public.staff_notifications where id = v_note) in ('pending', 'sending')
                            and coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false) then 'queued' else 'dry_run' end;
  end if;
  v_code := null;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'billing.plan_change_code_sent', 'plan_change_verification', ver.id, jsonb_build_object('channel', ver.channel,
    'to', ver.destination_masked, 'owner_user_id', p_owner, 'expires_at', ver.expires_at, 'name_confirmed', true, 'delivery', v_delivery));
  return jsonb_build_object('verification_id', ver.id, 'channel', ver.channel, 'destination', ver.destination_masked, 'expires_at', ver.expires_at,
    'tries_left', 3, 'delivery', v_delivery);
end $$;

-- 3 tries; the answer is a result, not an error, so a wrong try and a lock are kept.
create or replace function public.zella_admin_plan_change_code_check(p_verification_id uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ver public.plan_change_verifications;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into ver from public.plan_change_verifications where id = p_verification_id for update;
  if ver.id is null or ver.admin_user_id <> auth.uid() then raise exception 'NOT_FOUND'; end if;
  if ver.status <> 'sent' then return jsonb_build_object('result', ver.status, 'tries_left', 3 - ver.tries); end if;
  if ver.expires_at <= now() then
    update public.plan_change_verifications set status = 'expired' where id = ver.id;
    perform public.zella_plan_change_code_wipe(ver.id);
    return jsonb_build_object('result', 'expired', 'tries_left', 3 - ver.tries);
  end if;
  if coalesce(p_code, '') !~ '^[0-9]{6}$' then raise exception 'INVALID_INPUT'; end if;
  if encode(sha256(convert_to(ver.id::text || ':' || p_code, 'UTF8')), 'hex') = ver.code_hash then
    update public.plan_change_verifications set status = 'verified', verified_at = now(), tries = tries + 1 where id = ver.id returning * into ver;
    perform public.zella_plan_change_code_wipe(ver.id);
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (ver.business_id, auth.uid(), 'billing.plan_change_owner_verified', 'plan_change_verification', ver.id,
            jsonb_build_object('channel', ver.channel, 'owner_user_id', ver.owner_user_id, 'tries', ver.tries));
    return jsonb_build_object('result', 'verified', 'tries_left', 3 - ver.tries, 'channel', ver.channel);
  end if;
  update public.plan_change_verifications set tries = tries + 1, status = case when tries + 1 >= 3 then 'locked' else status end
   where id = ver.id returning * into ver;
  if ver.status = 'locked' then
    perform public.zella_plan_change_code_wipe(ver.id);
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (ver.business_id, auth.uid(), 'billing.plan_change_code_locked', 'plan_change_verification', ver.id, jsonb_build_object('channel', ver.channel, 'tries', ver.tries));
    -- the owner is told: in the app, and by email
    perform public.zella_notify(ver.business_id, 'plan_change_stopped', 'A plan change by phone was stopped',
      'Someone on a call with Zella Voice gave the wrong code 3 times, so nothing changed. If that was not you, tell Zella Voice.', 'warning', 'settings', ver.id, ver.owner_user_id);
    perform public.zella_plan_change_email(ver.business_id, ver.owner_user_id, 'V2', ver.id::text, 'A plan change by phone was stopped',
      'Someone on a call with Zella Voice gave the wrong code 3 times, so nothing changed on your plan.' || E'\nIf that was not you, reply to this email or call Zella Voice.', null);
    return jsonb_build_object('result', 'locked', 'tries_left', 0);
  end if;
  return jsonb_build_object('result', 'wrong', 'tries_left', 3 - ver.tries);
end $$;

create or replace function public.zella_admin_phone_plan_change_start(p_verification_id uuid, p_tier text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare ver public.plan_change_verifications; r jsonb; v_says text; v_admin text;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into ver from public.plan_change_verifications where id = p_verification_id for update;
  if ver.id is null or ver.admin_user_id <> auth.uid() then raise exception 'NOT_FOUND'; end if;
  if ver.status <> 'verified' or ver.verified_at <= now() - interval '30 minutes' then raise exception 'VERIFICATION_REQUIRED'; end if;
  -- the owner must still be the active owner
  if public.zella_plan_change_owner_contact(ver.business_id, ver.owner_user_id) is null then raise exception 'VERIFICATION_REQUIRED'; end if;
  v_says := 'Owner asked by phone, verified by ' || ver.channel || ' code';
  v_admin := coalesce(nullif(trim((select coalesce(first_name, '') || ' ' || coalesce(last_name, '') from public.profiles where id = auth.uid())), ''),
                      (select email from auth.users where id = auth.uid()));
  r := public.zella_plan_change_begin(ver.business_id, p_tier, 'phone', v_says, auth.uid());
  update public.plan_change_verifications set status = 'used', used_at = now(), change_id = (r ->> 'change_id')::uuid where id = ver.id;
  if r ->> 'change_id' is not null then
    update public.billing_plan_changes set verification_id = ver.id where id = (r ->> 'change_id')::uuid;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (ver.business_id, auth.uid(), 'billing.plan_change_by_phone', 'plan_change_verification', ver.id, jsonb_build_object('says', v_says,
    'admin_name', v_admin, 'channel', ver.channel, 'owner_user_id', ver.owner_user_id, 'to_tier', p_tier, 'change_id', r ->> 'change_id',
    'dry_run', (r ->> 'dry_run')::boolean));
  return r || jsonb_build_object('says', v_says);
end $$;

-- One rule (ARC-7, CodeAnt on #811): whether the owner's link may be sent now. The send refuses with this code; the
-- waiting card's "Send link again" is offered only when it is null, so the two never disagree.
create or replace function public.zella_plan_change_link_refusal(c public.billing_plan_changes) returns text
language sql stable security definer set search_path = public as $$
  select case when c.id is null or c.origin <> 'phone' then 'NOT_FOUND'
              when c.direction <> 'up' or c.status not in ('preparing', 'previewed') then 'LINK_NOT_AVAILABLE'
              when c.links_sent >= 5 then 'TOO_MANY_LINKS'
              when c.link_sent_at is not null and c.link_sent_at > now() - interval '1 minute' then 'TOO_SOON' end;
$$;

-- The owner's own confirm page, by email (always) and text (only with texts allowed). No amount and no code in it.
create or replace function public.zella_admin_plan_change_send_link(p_change_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; ver public.plan_change_verifications; v_app text; v_link text; v_by text[] := '{}'; v_refusal text; v_not text[] := '{}'; v_note uuid;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  v_refusal := public.zella_plan_change_link_refusal(c);
  if v_refusal is not null then raise exception '%', v_refusal; end if;
  select * into ver from public.plan_change_verifications where id = c.verification_id and business_id = c.business_id;
  if ver.id is null then raise exception 'NOT_FOUND'; end if;
  v_app := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
  if v_app is null or v_app !~ '^https://[^/?#]+' then raise exception 'APP_URL_MISSING'; end if;
  v_link := rtrim(v_app, '/') || '/app/settings/billing/changes?change=' || c.id;
  -- CodeAnt on #811 (NN-11): a channel counts as on its way only when its switch is on; switched off, it is recorded
  -- as not sent (a dry run), never as sent
  if public.zella_plan_change_email(c.business_id, ver.owner_user_id, 'V3', c.id || ':' || (c.links_sent + 1), 'Confirm your new Zella Voice plan',
       'You asked Zella Voice to change your plan to ' || initcap(c.to_tier) || '.' || E'\nSign in to see the amount due now and pay it with your saved card. Nothing changes until you do.', v_link) is not null then
    if coalesce((select value::text = 'true' from public.platform_settings where key = 'email_live'), false) then v_by := v_by || 'email'::text;
    else v_not := v_not || 'email'::text; end if;
  end if;
  v_note := public.zella_plan_change_text(c.business_id, ver.owner_user_id, c.id, 'plan_change_link',
       'To finish your plan change to ' || initcap(c.to_tier) || ', sign in and pay here: ' || v_link);
  if v_note is not null then
    if (select sms_status from public.staff_notifications where id = v_note) in ('pending', 'sending')
       and coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false) then v_by := v_by || 'text'::text;
    else v_not := v_not || 'text'::text; end if;
  end if;
  perform public.zella_notify(c.business_id, 'plan_upgrade', 'Your plan change is ready to pay', 'Open Settings, Billing, Plan changes to see the amount and pay.', 'info', 'settings', c.id, ver.owner_user_id);
  update public.billing_plan_changes set link_sent_at = now(), link_sent_by = auth.uid(), links_sent = links_sent + 1, updated_at = now() where id = c.id returning * into c;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, auth.uid(), 'billing.plan_change_link_sent', 'billing_plan_change', c.id, jsonb_build_object('by', to_jsonb(v_by), 'not_sent', to_jsonb(v_not), 'links_sent', c.links_sent));
  return jsonb_build_object('change_id', c.id, 'sent_at', c.link_sent_at, 'links_sent', c.links_sent, 'by', to_jsonb(v_by), 'not_sent', to_jsonb(v_not));
end $$;

create or replace function public.zella_admin_plan_change_waiting(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.billing_plan_changes; po public.business_plans; v_manage boolean := public.zella_admin_can('billing.manage'); s public.subscriptions;
begin
  if not public.zella_admin_billing_reader() then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.billing_plan_changes where business_id = p_business_id and status in ('preparing', 'previewed', 'confirmed', 'scheduled')
   order by created_at desc limit 1;
  if c.id is null then return null; end if;
  select * into po from public.business_plans where id = c.from_plan_id;
  select * into s from public.subscriptions where id = c.subscription_id;
  return jsonb_build_object('change_id', c.id, 'direction', c.direction, 'origin', c.origin,
    'status', case when c.status = 'previewed' and c.preview_expires_at <= now() then 'expired' else c.status end,
    'from_tier', po.tier, 'to_tier', coalesce(c.to_tier, (select tier from public.business_plans where id = c.to_plan_id)),
    'amount_today_minor', c.preview_total_minor, 'currency', 'USD', 'starts_at', case when c.direction = 'down' then s.current_period_end end,
    'link_sent_at', c.link_sent_at, 'links_sent', c.links_sent,
    'link_sent_by', (select coalesce(nullif(trim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''), u.email)
                       from auth.users u left join public.profiles p on p.id = u.id where u.id = c.link_sent_by),
    'can_send_again', v_manage and public.zella_plan_change_link_refusal(c) is null,
    -- D-290 (CodeAnt on #811): an owner-started change is the owner's to cancel, never an admin's
    'can_cancel', v_manage and c.origin <> 'owner' and c.status in ('preparing', 'previewed'),
    'payment_taking', c.status = 'confirmed');
end $$;

create or replace function public.zella_admin_phone_plan_change_cancel(p_change_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  perform public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_reason is null or length(trim(p_reason)) < 5 then raise exception 'REASON_REQUIRED'; end if;
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  -- D-290 (CodeAnt on #811): only the owner cancels a change the owner started; checked under the change's lock
  if c.origin = 'owner' then raise exception 'NOT_ALLOWED'; end if;
  if c.status = 'cancelled' then return jsonb_build_object('change_id', c.id, 'status', c.status, 'changed', false); end if;
  if c.status = 'confirmed' then raise exception 'PAYMENT_IN_PROGRESS'; end if;
  if c.status not in ('preparing', 'previewed') then raise exception 'INVALID_INPUT'; end if;
  perform public.zella_plan_change_cancel_preparing(c.id, auth.uid(), 'admin', p_reason);   -- CodeAnt on #811: one cancel
  if c.verification_id is not null then
    perform public.zella_notify(c.business_id, 'plan_upgrade', 'Your plan change was cancelled', 'Nothing was charged and your plan stays as it is.', 'info', 'settings', c.id,
      (select owner_user_id from public.plan_change_verifications where id = c.verification_id));
  end if;
  return jsonb_build_object('change_id', c.id, 'status', 'cancelled', 'changed', true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Rights
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_plan_code_mask(text)', 'zella_plan_change_owner_contact(uuid,uuid)', 'zella_plan_change_code_wipe(uuid)',
    'zella_plan_change_codes_sweep(uuid)', 'zella_plan_change_email(uuid,uuid,text,text,text,text,text)', 'zella_plan_change_text(uuid,uuid,uuid,text,text)',
    'zella_plan_code_email_trg()', 'zella_plan_code_sms_trg()', 'zella_plan_code_note_trg()', 'zella_plan_change_link_refusal(billing_plan_changes)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_owner_plan_options(uuid)', 'zella_owner_plan_change_start(uuid,text)', 'zella_owner_plan_change_pay(uuid,uuid,bigint)',
    'zella_owner_plan_change_refresh(uuid,uuid)', 'zella_owner_plan_change_cancel(uuid,uuid)', 'zella_admin_plan_change_caller(uuid)',
    'zella_admin_plan_change_code_send(uuid,uuid,text,boolean)', 'zella_admin_plan_change_code_check(uuid,text)',
    'zella_admin_phone_plan_change_start(uuid,text)', 'zella_admin_plan_change_send_link(uuid)', 'zella_admin_plan_change_waiting(uuid)',
    'zella_admin_phone_plan_change_cancel(uuid,text)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_admin_platform_email_detail(uuid)": "39eeef47063fc7ebc41e11457d794dc8",
    "public.zella_plan_code_mask(text)": "b9d7f1de80a1554b70cae469344c0ba2",
    "public.zella_plan_change_owner_contact(uuid,uuid)": "6194a44e736bf36ba34177c0d4f2cd45",
    "public.zella_plan_change_code_wipe(uuid)": "b32628ec29cdfc90ec0bfc4c125dc5f5",
    "public.zella_plan_change_codes_sweep(uuid)": "c354fb8af983411301dfec7a2664faa4",
    "public.zella_plan_change_email(uuid,uuid,text,text,text,text,text)": "3d125bf6b9ba01647163b175f81b6902",
    "public.zella_plan_change_text(uuid,uuid,uuid,text,text)": "6a613cea12bb8925c23ff93b07eae54c",
    "public.zella_plan_code_email_trg()": "ce7ab7030e315236f1573a5d2dcb7cb0",
    "public.zella_plan_code_sms_trg()": "b405b13ee1c20822126a2fc4d611fa18",
    "public.zella_plan_code_note_trg()": "8ae80132bf19fe371f9891b5f8fce114",
    "public.zella_owner_plan_options(uuid)": "abd446f665d21e0b17c47dfcbbc5eb1e",
    "public.zella_owner_plan_change_start(uuid,text)": "14cef55f189e5783c06fb55d5e578da1",
    "public.zella_owner_plan_change_pay(uuid,uuid,bigint)": "a65b0378f587d04bf71ad29c2a668f3b",
    "public.zella_owner_plan_change_refresh(uuid,uuid)": "d6acd44568c5a38333e292a87491d7c6",
    "public.zella_owner_plan_change_cancel(uuid,uuid)": "58ee1718d6a8bbb0a6a396f81505284b",
    "public.zella_admin_plan_change_caller(uuid)": "d7c39e1dc34f169ac11eb0e47ee07726",
    "public.zella_admin_plan_change_code_send(uuid,uuid,text,boolean)": "d891abdcc0487c96f1371c2e31c3ca7d",
    "public.zella_admin_plan_change_code_check(uuid,text)": "4991baf798ad3fe3e4a09832a2509367",
    "public.zella_admin_phone_plan_change_start(uuid,text)": "d4f346b1122fd1af4c7b0d44372dc513",
    "public.zella_admin_plan_change_send_link(uuid)": "db5f6311fd29472ac626d57b392df367",
    "public.zella_admin_plan_change_waiting(uuid)": "921d4c7c2322682eb03cdb4fa6252290",
    "public.zella_plan_change_link_refusal(billing_plan_changes)": "4cfee53f6ab387f06b39a575406b737f",
    "public.zella_admin_phone_plan_change_cancel(uuid,text)": "8644872987dcda43b47975a2d66b4be7"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: %', s; end if;
  end loop;
end $$;

commit;
