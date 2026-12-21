-- Zella Voice: self sign-up redesign (D-340): a card hold charged only at approval, automatic approval of clean
-- sign-ups, the hold timeout job and the quick Teach Ava step before payment. ARCHITECTURE §10.21.15 (the design),
-- PAYMENTS_ARCHITECTURE §16.5 and §16.8. Rules NN-3 (live switches: self_signup_live, signup_auto_approve_live,
-- payments_live, email_live), NN-9 (card data never reaches Zella Voice), DB-3 (version guards), TEN-2.
-- Purpose, in order:
--   1. Payment opens a Checkout Session in payment mode: one PaymentIntent for the first period, the setup fee and the
--      add-ons, capture_method manual (a hold, nothing charged), setup_future_usage off_session (the card saved for
--      renewals), cards and wallets only (zella_signup_checkout_continue, replaced). The recurring plan and add-on
--      prices are still made at Payment, for the subscription at approval.
--   2. The hold is recorded only from Stripe: payment_intent.amount_capturable_updated for our own stored PaymentIntent
--      (linked from checkout.session.completed or its metadata), requires_capture, the quoted amount, our customer and
--      the agreement recorded at Pay (zella_signup_hold_recorded). The application moves to "held" with the hold's
--      deadline: the earlier of 6 days after the hold and Stripe's capture_before minus 12 hours. No agreement, or a
--      second hold: released at once, never captured.
--   3. After payment the checklist adds the seven Teach Ava cards and the hold (zella_signup_checklist_items); Submit
--      needs both (zella_signup_submit) and then runs the automatic approval check (zella_signup_auto_decide), behind
--      signup_auto_approve_live (OFF here). Clean sign-ups are approved with the platform default AI model.
--   4. Approval (by a person or automatically) queues the capture as provisioning step 1 (zella_signup_provision_start);
--      payment_intent.succeeded confirms it (zella_stripe_grant_signup_capture: the first period paid, our own invoice
--      record and receipt document, A1 "Welcome, payment received"); then the subscription is made with the saved card,
--      its first renewal one period later and no invoice now. A decline releases the hold (no refund: nothing was
--      charged). Stripe's cancel confirms it (payment_intent.canceled, zella_signup_hold_canceled).
--   5. The hold timeout job (zella_signup_hold_sweep, pg_cron every 15 minutes): day 4 reminder, day 5 alert to the
--      Zella Voice owners, release at the deadline; an approved hold is never released by the job.
--   6. The quick Teach Ava step: Teach Ava's "top_questions" section (1 to 3 questions with answers) moves the
--      application on; the seven cards stay editable and are required at Submit.
-- What it adds: columns on signup_applications (the hold, the decision's source, the automatic check, the submit
-- count), the states held and hold_released, the platform setting signup_auto_approve_live (false), the cron job
-- zella_signup_hold_sweep, two Stripe event types and their handlers, the after/failed hooks of the outbox kinds
-- signup_capture, signup_subscription and signup_release, and the functions listed in "owned" below.
-- Replaces (archived in zella_function_archive, restored by the rollback): the functions listed in "replaced" below.
-- Version guard (DB-3): every function this file owns is absent or exactly this file's version; each replaced one is
-- the version it was written against or this file's; otherwise VERSION_MISMATCH and nothing changes. Read committed
-- only, under the zella_schema_change and zella_billing_chain locks. Safe to run twice.
-- Needs, applied first: sql/zella_self_signup.sql, zella_signup_checkout.sql, zella_signup_checklist.sql and
-- zella_signup_approval.sql (and the renewal checkout files they need).
-- Verify: tests/signup_hold/run.sh (isolated database only). Rollback: sql/rollback/zella_signup_hold_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4); nothing here turns a switch on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare d text; f record;
  owned constant jsonb := '{
    "public.zella_signup_hold_state(public.signup_applications)": "56ee115e4411cd1300336c75441d5fd2",
    "public.zella_signup_hold_notice(uuid,text)": "3805011637a27a6c27fb908172f03f01",
    "public.zella_signup_hold_deadline(timestamp with time zone,timestamp with time zone)": "a2f88d0b4d2132d0e5f0e59f349e73b9",
    "public.zella_signup_hold_release(uuid,text)": "ea623bfbe068fcdd131bd97e257ffd95",
    "public.zella_signup_hold_link(jsonb,boolean)": "0c79c98ac880dcfd666bad26cc3fa841",
    "public.zella_signup_hold_session_completed(public.billing_events,jsonb,public.billing_stripe_links)": "31a33feb9e7763ba16d97d1943eb2072",
    "public.zella_signup_hold_recorded(public.billing_events,jsonb,public.billing_stripe_links)": "52d2942a70f1b6cd02f5c1784c2b8070",
    "public.zella_signup_provision_start(public.signup_applications,text,uuid)": "1877b936726485ad8d2a2d45808d277c",
    "public.zella_signup_job_step(uuid,text,text)": "3831b21b6dd74adc585b554d1d913428",
    "public.zella_stripe_grant_signup_capture(public.billing_events,jsonb,public.billing_stripe_links)": "ff1def611d212df1c840b121bef6428b",
    "public.zella_signup_hold_canceled(public.billing_events,jsonb,public.billing_stripe_links)": "3a4096fd7962b63eb2ae773f307c086f",
    "public.zella_stripe_on_payment_intent_amount_capturable_updated(public.billing_events,jsonb)": "a8f61b672bf5d589bb46fbdc1aeebc89",
    "public.zella_stripe_on_payment_intent_canceled(public.billing_events,jsonb)": "0caa3ccfc587f0dcaa74aff351c7ea08",
    "public.zella_stripe_after_signup_subscription(public.billing_outbox)": "9d1fb05420fdc2de62bd370fb73af514",
    "public.zella_stripe_failed_signup_subscription(public.billing_outbox)": "9c9e695a82774e02e76c867ecaca61aa",
    "public.zella_stripe_failed_signup_capture(public.billing_outbox)": "698f66760ec1fba7cfee924d4ef8d071",
    "public.zella_stripe_failed_signup_release(public.billing_outbox)": "05df37f729fffb8222490515b867fd83",
    "public.zella_signup_auto_decide(uuid)": "fbad8cd8d2816472c4b90dfdcc38e448",
    "public.zella_signup_hold_sweep()": "2de0d4da5f74ed2a3b1a103639788cce"
  }';
  -- replaced: [the version this file was written against, this file's version]
  replaced constant jsonb := '{
    "public.zella_stripe_event_types()": ["1a4b6e49cbb33ef2925eb62e9405d29f", "4759b128a7ee61f1b9564baca806b3e6"],
    "public.zella_signup_rank(text)": ["b8a9b676927030c162fba29ca31da682", "66b26f50214f1dc8ddbbd38f35904b6c"],
    "public.zella_signup_open_states()": ["fd515162289a5897f85adb0e14a5265c", "2caf9695983f4ead6a5b40bb1c261ca6"],
    "public.zella_signup_gate(text,integer)": ["6961ee2f725ea82c55b91b5e02946598", "5db3963b17d4280b9e6f2073b94e200b"],
    "public.zella_signup_teach_save(text,jsonb,boolean)": ["3bf3d8a3c05be21d440c00110078afa6", "8122306fe4de648ce172893902980554"],
    "public.zella_signup_refund_promise()": ["b81436b240e24876743ac851f4d0e3c3", "58c5ffc4b374f2f0ebd20e1289f52ff4"],
    "public.zella_signup_checkout_preview()": ["93ba6d2311c1833494296a05c2b87b3d", "1d07acff2d458b119d94135f43b00b0c"],
    "public.zella_signup_checkout_start(text,bigint)": ["8f8ee346c15ecafcd6b0fd4069b06ecd", "cfe8950abcc727e0f7e904f6b5581322"],
    "public.zella_signup_checkout_agree(text,bigint)": ["cfebc7cf8c0fd46d5ce2ce481e1c56bc", "e8a32c6d6d3759a3928b22e07aa13e85"],
    "public.zella_signup_checkout_continue(uuid,boolean)": ["a5a01add7c11336234e4cf7d49009107", "7bafbc9d17c786d1b57f10967b77661a"],
    "public.zella_signup_checkout_status()": ["cdf204d1ebb7e3df325a9e1ebc3c45a6", "206e2cbb56b56a6bd5b0dac3ffe2aafc"],
    "public.zella_signup_checklist_gate(text)": ["12ae65f90bfbdac4cc18e35f2e065ffd", "77d4231aa8cbf0797b8ec3ffaa44fc69"],
    "public.zella_signup_checklist_items(public.signup_applications)": ["e7557dcaa71f93a3d4602a8d434617df", "f975c29bcd191cc36cb8304987538b0c"],
    "public.zella_signup_checklist_advance(uuid)": ["9945690a7df81b3ae6cb3fcc225155e8", "65590cc194e2a35da8af236aebc1a7f0"],
    "public.zella_signup_checklist_status()": ["539063eb78fdbeb76d20dfa0edc12f13", "34e375d148fa864632d91f58f4735e25"],
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": ["f3c30c4cd2c2beeafcacaabd263c9f85", "67831cc0dc073c23a5550ed290e38cf1"],
    "public.zella_signup_submit()": ["19364814a1c23863e7eb34192d0d2e0b", "55415ada3dd5d45d53219c824fd858d0"],
    "public.zella_admin_signup_row(public.signup_applications)": ["53161c6eb2b1b38d6f1a36ef7e2573f1", "2138e2caa803041149ce79ae4887098f"],
    "public.zella_admin_signup_get(uuid)": ["87e50d47bbfd5b028ce9e99a872c970d", "9c40f8d5eae2ecdad59c86834ab7296c"],
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": ["893dd55539685aed1df4195811ebbcef", "6e7a201c3f14d728aa4ddfb51e084610"],
    "public.zella_stripe_on_checkout_session_completed(public.billing_events,jsonb)": ["02e0e712449f8c36e35777ba760ea618", "9cef2f7621648dacf457f107350083e2"],
    "public.zella_stripe_on_payment_intent_succeeded(public.billing_events,jsonb)": ["e23581f356b3bf09c0f116b2cee6b1f3", "0562735611ceb2fa2eeb08052ad0cdcf"]
  }';
begin
  foreach d in array array['public.zella_signup_audit(public.signup_applications,text,jsonb)', 'public.zella_signup_checkout_quote(public.signup_applications)',
      'public.zella_signup_refund_state(uuid)', 'public.zella_signup_html(text)', 'public.zella_signup_risk_words(jsonb)',
      'public.zella_billing_outbox_add(uuid,text,text,text,text,jsonb,text,uuid)', 'public.zella_stripe_link_add(text,text,uuid,boolean,text,uuid,bigint)',
      'public.zella_stripe_link(text,text)', 'public.zella_stripe_customer(uuid)', 'public.zella_billing_open_period(uuid,timestamp with time zone)',
      'public.zella_ledger_post(uuid,text,jsonb)', 'public.zella_document_create(uuid,text,text,jsonb)', 'public.zella_minor_to_amount(bigint,text)',
      'public.zella_queue_platform_email(uuid,text,text,text,text,text,text,boolean,uuid,text[])', 'public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)',
      'public.zella_resolve_platform_alerts(text,uuid,text,text)', 'public.zella_when_words(timestamp with time zone,text,boolean)',
      'public.zella_subject_time_zone(uuid,uuid)', 'public.zella_setting(text,jsonb)', 'public.zella_payments_live()',
      'public.zella_billing_renewal_paid(public.billing_events,jsonb,public.billing_stripe_links)'] loop
    if to_regprocedure(d) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply the sign-up files and the billing chain first)', d;
    end if;
  end loop;
  if to_regclass('public.signup_applications') is null or to_regclass('public.signup_checkouts') is null
     or to_regclass('public.signup_provision_jobs') is null or to_regclass('public.billing_checkout_plan_addons') is null
     or to_regclass('public.billing_invoices') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing (apply sql/zella_signup_approval.sql first)';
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
    -- this file's version is only trusted with its archived original there (the rollback puts that back)
    if md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 1 and not exists (select 1 from public.zella_function_archive z
         where z.migration = 'zella_signup_hold' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.key;
    end if;
  end loop;
  -- the columns this file adds come only with its functions (a half applied state is refused)
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications' and column_name = 'hold_deadline')
     and to_regprocedure('public.zella_signup_hold_sweep()') is null then
    raise exception 'VERSION_MISMATCH: signup_applications.hold_deadline exists before this file';
  end if;
end $$;

-- 0. the replaced functions, kept as they were (only the version this file was written against)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_signup_hold', s.sig, pg_get_functiondef(s.sig::regprocedure), md5(pg_get_functiondef(s.sig::regprocedure))
  from (select key as sig, value ->> 0 as want from jsonb_each('{
    "public.zella_stripe_event_types()": ["1a4b6e49cbb33ef2925eb62e9405d29f", "4759b128a7ee61f1b9564baca806b3e6"],
    "public.zella_signup_rank(text)": ["b8a9b676927030c162fba29ca31da682", "66b26f50214f1dc8ddbbd38f35904b6c"],
    "public.zella_signup_open_states()": ["fd515162289a5897f85adb0e14a5265c", "2caf9695983f4ead6a5b40bb1c261ca6"],
    "public.zella_signup_gate(text,integer)": ["6961ee2f725ea82c55b91b5e02946598", "5db3963b17d4280b9e6f2073b94e200b"],
    "public.zella_signup_teach_save(text,jsonb,boolean)": ["3bf3d8a3c05be21d440c00110078afa6", "8122306fe4de648ce172893902980554"],
    "public.zella_signup_refund_promise()": ["b81436b240e24876743ac851f4d0e3c3", "58c5ffc4b374f2f0ebd20e1289f52ff4"],
    "public.zella_signup_checkout_preview()": ["93ba6d2311c1833494296a05c2b87b3d", "1d07acff2d458b119d94135f43b00b0c"],
    "public.zella_signup_checkout_start(text,bigint)": ["8f8ee346c15ecafcd6b0fd4069b06ecd", "cfe8950abcc727e0f7e904f6b5581322"],
    "public.zella_signup_checkout_agree(text,bigint)": ["cfebc7cf8c0fd46d5ce2ce481e1c56bc", "e8a32c6d6d3759a3928b22e07aa13e85"],
    "public.zella_signup_checkout_continue(uuid,boolean)": ["a5a01add7c11336234e4cf7d49009107", "7bafbc9d17c786d1b57f10967b77661a"],
    "public.zella_signup_checkout_status()": ["cdf204d1ebb7e3df325a9e1ebc3c45a6", "206e2cbb56b56a6bd5b0dac3ffe2aafc"],
    "public.zella_signup_checklist_gate(text)": ["12ae65f90bfbdac4cc18e35f2e065ffd", "77d4231aa8cbf0797b8ec3ffaa44fc69"],
    "public.zella_signup_checklist_items(public.signup_applications)": ["e7557dcaa71f93a3d4602a8d434617df", "f975c29bcd191cc36cb8304987538b0c"],
    "public.zella_signup_checklist_advance(uuid)": ["9945690a7df81b3ae6cb3fcc225155e8", "65590cc194e2a35da8af236aebc1a7f0"],
    "public.zella_signup_checklist_status()": ["539063eb78fdbeb76d20dfa0edc12f13", "34e375d148fa864632d91f58f4735e25"],
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": ["f3c30c4cd2c2beeafcacaabd263c9f85", "67831cc0dc073c23a5550ed290e38cf1"],
    "public.zella_signup_submit()": ["19364814a1c23863e7eb34192d0d2e0b", "55415ada3dd5d45d53219c824fd858d0"],
    "public.zella_admin_signup_row(public.signup_applications)": ["53161c6eb2b1b38d6f1a36ef7e2573f1", "2138e2caa803041149ce79ae4887098f"],
    "public.zella_admin_signup_get(uuid)": ["87e50d47bbfd5b028ce9e99a872c970d", "9c40f8d5eae2ecdad59c86834ab7296c"],
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": ["893dd55539685aed1df4195811ebbcef", "6e7a201c3f14d728aa4ddfb51e084610"],
    "public.zella_stripe_on_checkout_session_completed(public.billing_events,jsonb)": ["02e0e712449f8c36e35777ba760ea618", "9cef2f7621648dacf457f107350083e2"],
    "public.zella_stripe_on_payment_intent_succeeded(public.billing_events,jsonb)": ["e23581f356b3bf09c0f116b2cee6b1f3", "0562735611ceb2fa2eeb08052ad0cdcf"]
  }'::jsonb)) s
 where md5(pg_get_functiondef(s.sig::regprocedure)) = s.want
on conflict (migration, signature) do nothing;

-- 1. the hold on the application (server only, except the few columns the applicant's screens read)
alter table public.signup_applications drop constraint if exists signup_applications_status_check;
alter table public.signup_applications add constraint signup_applications_status_check check (status in ('started', 'consented',
  'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed', 'paid', 'held', 'hold_released',
  'checklist_done', 'submitted', 'changes_requested', 'approved', 'live', 'declined', 'refunded', 'abandoned'));
alter table public.signup_applications
  add column if not exists hold_checkout_id uuid references public.billing_checkouts (id) on delete set null,
  add column if not exists hold_payment_intent text check (hold_payment_intent is null or hold_payment_intent ~ '^pi_[A-Za-z0-9_]{1,250}$'),
  add column if not exists hold_amount_minor bigint check (hold_amount_minor is null or hold_amount_minor > 0),
  add column if not exists held_at timestamptz,
  add column if not exists hold_expires_at timestamptz,          -- Stripe's capture_before
  add column if not exists hold_deadline timestamptz,            -- the earlier of 6 days and capture_before minus 12 hours
  add column if not exists hold_risk_level text check (hold_risk_level is null or hold_risk_level ~ '^[a-z_]{2,30}$'),
  add column if not exists hold_card_country text check (hold_card_country is null or hold_card_country ~ '^[A-Z]{2}$'),
  add column if not exists hold_reminded_at timestamptz,
  add column if not exists hold_alerted_at timestamptz,
  add column if not exists hold_release_queued_at timestamptz,
  add column if not exists hold_released_at timestamptz,
  add column if not exists hold_release_reason text check (hold_release_reason is null or hold_release_reason in
    ('decline', 'review_timeout', 'no_agreement', 'duplicate', 'hold_lapsed', 'stripe_expired')),
  add column if not exists hold_captured_at timestamptz,
  add column if not exists first_renewal_at timestamptz,         -- the subscription's billing_cycle_anchor
  add column if not exists decision_source text check (decision_source is null or decision_source in ('person', 'auto')),
  add column if not exists auto_check jsonb check (auto_check is null or pg_column_size(auto_check) <= 8192),
  add column if not exists submit_count integer not null default 0 check (submit_count >= 0);
grant select (held_at, hold_deadline, hold_amount_minor, hold_released_at, hold_release_reason, hold_captured_at, decision_source)
  on public.signup_applications to authenticated;
create unique index if not exists signup_applications_hold_payment_intent on public.signup_applications (hold_payment_intent) where hold_payment_intent is not null;
create index if not exists signup_applications_hold_deadline on public.signup_applications (hold_deadline)
  where hold_payment_intent is not null and hold_captured_at is null and hold_released_at is null and hold_release_queued_at is null;
-- an automatic approval has no person behind it
alter table public.signup_provision_jobs alter column approved_by drop not null;

-- 2. the switch for automatic approval: off (NN-3; the owner turns it on)
insert into public.platform_settings (key, value) values ('signup_auto_approve_live', 'false'::jsonb) on conflict (key) do nothing;

-- 3. the two Stripe events the hold needs
create or replace function public.zella_stripe_event_types() returns text[]
language sql immutable set search_path = '' as $$
  select array['checkout.session.completed', 'checkout.session.expired',
    'customer.subscription.created', 'customer.subscription.updated', 'customer.subscription.deleted', 'customer.subscription.trial_will_end',
    'customer.subscription.pending_update_expired', 'customer.updated',
    'invoice.created', 'invoice.finalized', 'invoice.paid', 'invoice.payment_failed', 'invoice.payment_action_required', 'invoice.voided', 'invoice.deleted',
    'payment_intent.succeeded', 'payment_intent.payment_failed', 'payment_intent.requires_action',
    'payment_intent.amount_capturable_updated', 'payment_intent.canceled',   -- zella_signup_hold (D-340)
    'refund.created', 'refund.updated', 'refund.failed', 'charge.refunded',
    'charge.dispute.created', 'charge.dispute.updated', 'charge.dispute.closed', 'charge.dispute.funds_withdrawn', 'charge.dispute.funds_reinstated'];
$$;

-- 4. the states (replaced): held counts like paid; a released hold goes back to payment
create or replace function public.zella_signup_rank(p text) returns integer
language sql immutable set search_path = public as $$
  select case p when 'held' then 8 when 'hold_released' then 7
    else array_position(array['started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved',
                              'plan_chosen', 'reviewed', 'paid', 'checklist_done', 'submitted'], p) end
$$;
create or replace function public.zella_signup_open_states() returns text[]
language sql immutable set search_path = public as $$
  select array['started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed',
               'paid', 'held', 'hold_released', 'checklist_done', 'submitted', 'changes_requested']
$$;

create or replace function public.zella_signup_gate(p_action text, p_need integer) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_ip text;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  -- per user: 30 actions a minute and 600 a day (one row per key and window, never a global counter)
  if not public.zella_rate_limit('signup:u:' || v_uid, 30, 60) or not public.zella_rate_limit('signup:ud:' || v_uid, 600, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  -- per IP, when the request carries one (PostgREST passes the headers): 300 a minute
  v_ip := nullif(btrim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1)), '');
  if v_ip is not null and not public.zella_rate_limit('signup:ip:' || v_ip, 300, 60) then
    raise exception 'RATE_LIMITED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_uid::text, 0));
  select * into a from public.signup_applications
   where user_id = v_uid and status = any (public.zella_signup_open_states()) for update;
  if a.id is null then
    if p_need > 0 then raise exception 'NO_APPLICATION'; end if;
    return null;
  end if;
  -- under review: nothing changes until Zella Voice decides (or asks for changes)
  if a.status = 'submitted' and p_action not in ('start', 'status') then raise exception 'UNDER_REVIEW'; end if;
  -- changes asked (D-338): only the steps named in the request reopen
  if a.status = 'changes_requested' then
    if p_action in ('start', 'status') then return a; end if;
    if p_action in ('business', 'teach', 'voice')
       and exists (select 1 from jsonb_array_elements(case when jsonb_typeof(a.changes_requested -> 'items') = 'array'
                                                           then a.changes_requested -> 'items' else '[]'::jsonb end) x
                    where x ->> 'area' = p_action) then
      return a;
    end if;
    raise exception 'STEP_CLOSED';
  end if;
  -- the hold was released (D-340): the owner pays again from Review; nothing else changes until then
  if a.status = 'hold_released' then
    if p_action in ('start', 'status', 'payment') then return a; end if;
    raise exception 'STEP_CLOSED';
  end if;
  -- after payment (owner, 21 Dec 2026, D-339): the owner may still edit the consent, business, Teach Ava and voice
  -- steps until approval; the plan and the review are paid for and stay closed (plan changes go through Billing)
  if a.status in ('paid', 'held', 'checklist_done') then
    if p_action in ('start', 'status', 'consent', 'business', 'teach', 'voice') then return a; end if;
    raise exception 'STEP_CLOSED';
  end if;
  if p_need > 0 and coalesce(public.zella_signup_rank(a.status), 0) < p_need then
    raise exception 'STEP_NOT_READY';
  end if;
  return a;
end $$;

-- 5. Teach Ava (replaced): the quick step before payment is the top questions callers ask (1 to 3, each with its
-- answer); it moves the application on. The seven cards stay editable before and after payment, and Submit needs them.
create or replace function public.zella_signup_teach_save(p_section text, p_content jsonb, p_confirmed boolean default true) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_hash text; v_teach jsonb; v_all boolean; v_quick boolean; v_n int;
  sections constant text[] := array['services', 'hours', 'service_area', 'questions', 'emergencies', 'transfers', 'never_say'];
begin
  a := public.zella_signup_gate('teach', 3);
  if p_section is null or not (p_section = any (sections || 'top_questions'::text)) then raise exception 'BAD_SECTION'; end if;
  if p_content is null or pg_column_size(p_content) > 32768 then raise exception 'TOO_LARGE'; end if;
  if p_section = 'services' and coalesce(p_confirmed, false)
     and coalesce(jsonb_array_length(case when jsonb_typeof(p_content -> 'items') = 'array' then p_content -> 'items' end), 0) = 0 then
    raise exception 'SERVICES_REQUIRED';
  end if;
  if p_section = 'top_questions' and coalesce(p_confirmed, false) then
    v_n := coalesce(jsonb_array_length(case when jsonb_typeof(p_content -> 'items') = 'array' then p_content -> 'items' end), 0);
    if v_n < 1 or v_n > 3 or exists (select 1 from jsonb_array_elements(p_content -> 'items') x
         where jsonb_typeof(x) <> 'object' or length(btrim(coalesce(x ->> 'question', ''))) not between 3 and 300
            or length(btrim(coalesce(x ->> 'answer', ''))) not between 1 and 1000) then
      raise exception 'TOP_QUESTIONS_REQUIRED';
    end if;
  end if;
  v_hash := md5(p_content::text);
  v_teach := coalesce(a.draft -> 'teach', '{}'::jsonb) || jsonb_build_object(p_section,
               jsonb_build_object('content', p_content, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false), 'at', now()));
  v_all := (select bool_and(coalesce((v_teach -> s ->> 'confirmed')::boolean, false)) from unnest(sections) s);
  v_quick := coalesce((v_teach #>> '{top_questions,confirmed}')::boolean, false);
  update public.signup_applications set draft = jsonb_set(draft, '{teach}', v_teach, true),
         status = case when v_quick and public.zella_signup_rank(status) < 4 then 'teach_saved' else status end,
         review = case when review is not null then review || '{"stale": true}'::jsonb end,
         updated_at = now()
   where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'teach', jsonb_build_object('section', p_section, 'hash', v_hash, 'confirmed', coalesce(p_confirmed, false)));
  -- after payment the cards are part of the checklist
  if a.status in ('paid', 'held', 'checklist_done') then perform public.zella_signup_checklist_advance(a.id); end if;
  return jsonb_build_object('status', (select status from public.signup_applications where id = a.id), 'section', p_section, 'hash', v_hash,
    'all_confirmed', v_all, 'quick_done', v_quick);
end $$;

-- 6. the promise kept with every agreement (replaced): a hold, charged only at approval (D-340, replacing D-323's refund)
create or replace function public.zella_signup_refund_promise() returns text
language sql immutable set search_path = '' as $$
  select 'No free trial. We hold this amount on your card and charge it only when Zella Voice approves your business. If we can''t approve it, we release the hold and you aren''t charged.'::text
$$;

-- 7. the price (replaced): a released hold pays again at the same quote; after the hold, the held checkout's quote
create or replace function public.zella_signup_checkout_preview() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; q jsonb;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into a from public.signup_applications where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  -- Review (plan chosen) and Payment (reviewed, or a released hold) show the server's own total, never a sum made in the browser
  if a.status in ('plan_chosen', 'reviewed', 'hold_released') then
    q := public.zella_signup_checkout_quote(a);
    if q is null then raise exception 'PLAN_CHANGED'; end if;
  elsif a.status in ('paid', 'held', 'checklist_done', 'submitted', 'changes_requested') then
    select x.quote into q from public.signup_checkouts x join public.billing_checkouts k on k.id = x.checkout_id
     where x.application_id = a.id and k.status in ('paid', 'completed') order by k.created_at desc limit 1;
  else
    raise exception 'STEP_NOT_READY';
  end if;
  return jsonb_build_object('quote', q, 'refund_promise', public.zella_signup_refund_promise());
end $$;

-- 8. the applicant starts (or picks up) the payment (replaced): also after a released hold ("Pay again")
create or replace function public.zella_signup_checkout_start(p_idempotency_key text, p_expected_total_minor bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; q jsonb; p public.business_plans; c public.billing_checkouts; v_sel text; v_key text;
  v_attempt int; v_pkey text; x jsonb;
begin
  a := public.zella_signup_gate('payment', 7);   -- the switch, signed in, the limits, the caller's own open application, reviewed
  if a.status not in ('reviewed', 'hold_released') then raise exception 'STEP_NOT_READY'; end if;
  if p_idempotency_key is null or p_idempotency_key !~ '^[A-Za-z0-9_-]{8,100}$' then raise exception 'INVALID_INPUT'; end if;
  if a.business_id is null then raise exception 'STEP_NOT_READY'; end if;
  if coalesce((a.review ->> 'stale')::boolean, true) then raise exception 'REVIEW_STALE'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  if exists (select 1 from public.signup_checkouts s where s.application_id = a.id and s.held_at is not null) then raise exception 'PAYMENT_HELD'; end if;
  -- a hold still on the card (its release not confirmed by Stripe yet): wait for it
  if a.hold_payment_intent is not null and a.hold_released_at is null then raise exception 'HOLD_ACTIVE'; end if;
  q := public.zella_signup_checkout_quote(a);
  if q is null then raise exception 'PLAN_CHANGED'; end if;
  -- the total the page showed (from the preview): a different total now is refused, nothing made
  if p_expected_total_minor is null or p_expected_total_minor <> (q ->> 'total_minor')::bigint then raise exception 'PRICE_CHANGED'; end if;
  perform 1 from public.businesses where id = a.business_id for update;   -- one start at a time per draft business
  v_sel := md5(q::text);
  v_key := 's' || md5(a.id::text || '|' || v_sel);
  -- the same priced choice (a reload, another tab): the same checkout (an expired or failed one is followed by a new attempt)
  select k.* into c from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id
   where s.application_id = a.id and k.selection_key = v_key order by k.created_at desc limit 1;
  if c.id is not null and (c.status in ('expired', 'failed') or (c.status = 'open' and c.expires_at <= now())) then c := null; end if;
  if c.id is null then
    -- the application's latest live checkout, locked: one at a time
    select k.* into c from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id
     where s.application_id = a.id and k.status in ('preparing', 'open', 'expiring', 'completed') order by k.created_at desc limit 1 for update of k;
    if c.id is not null and c.status = 'completed' then
      return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', 'completed', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
    end if;
    if c.id is not null and c.status in ('preparing', 'open') then
      if c.status = 'open' and c.expires_at > now() and c.stripe_session_id is not null then
        -- a different choice while a session could still be paid: Stripe expires it first; a new one comes after
        update public.billing_checkouts set status = 'expiring', url = null, updated_at = now() where id = c.id;
        perform public.zella_billing_outbox_add(a.business_id, 'checkout_expire', 'checkoutexpire:' || c.id, 'POST',
          '/v1/checkout/sessions/' || c.stripe_session_id || '/expire', '{}'::jsonb, 'signup_checkout', c.id);
        select * into c from public.billing_checkouts where id = c.id;
      else
        update public.billing_checkouts set status = 'expired', updated_at = now() where id = c.id;
        c := null;
      end if;
    end if;
  end if;
  if c.id is not null and c.status = 'expiring' then
    return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', 'expiring', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
  end if;
  if c.id is null then
    -- the plan's row for the draft business, from the price list (never typed), one per priced choice
    v_pkey := 'signup:' || a.id || ':' || v_sel;
    select * into p from public.business_plans where business_id = a.business_id and idempotency_key = v_pkey;
    if p.id is null then
      insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails,
          team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
          effective_from, idempotency_key, values_hash, created_by, catalog_version)
      values (a.business_id, coalesce((select max(version) from public.business_plans where business_id = a.business_id), 0) + 1,
          q ->> 'tier', q ->> 'interval', (q ->> 'plan_minor')::bigint, (q ->> 'setup_minor')::bigint, 'USD',
          coalesce((q #>> '{plan,minutes}')::int, 0), coalesce((q #>> '{plan,texts}')::int, 0), coalesce((q #>> '{plan,emails}')::int, 0),
          coalesce((q #>> '{plan,team_seats}')::int, 1000), coalesce((q #>> '{plan,phone_numbers}')::int, 1), coalesce((q #>> '{plan,locations}')::int, 1),
          array['en'], false, (q #>> '{plan,overage_cents_per_minute}')::int, '{}'::jsonb, '{}'::jsonb, '[]'::jsonb,
          now(), v_pkey, md5((q -> 'plan')::text), auth.uid(), q ->> 'catalog_version')
      returning * into p;
    end if;
    v_attempt := (select count(*) from public.billing_checkouts where business_id = a.business_id and selection_key = v_key) + 1;
    insert into public.billing_checkouts (business_id, business_plan_id, mode, first_amount_minor, setup_fee_minor, trial_end_at, idempotency_key,
        selection_key, desired_autopay, created_by, ui_mode)
    values (a.business_id, p.id, 'pay', (q ->> 'total_minor')::bigint, (q ->> 'setup_minor')::bigint, null, v_key || '-' || v_attempt,
        v_key, true, auth.uid(), 'custom')
    returning * into c;
    insert into public.signup_checkouts (checkout_id, application_id, business_id, quote, refund_promise, created_by)
    values (c.id, a.id, a.business_id, q, public.zella_signup_refund_promise(), auth.uid());
    for x in select * from jsonb_array_elements(q -> 'addons') loop
      insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval)
      values (c.id, a.business_id, x ->> 'code', q ->> 'catalog_version', (x ->> 'quantity')::int, (x ->> 'unit_minor')::bigint, q ->> 'interval');
    end loop;
    perform public.zella_signup_audit(a, 'payment_started', jsonb_build_object('checkout_id', c.id, 'amount_minor', c.first_amount_minor,
      'tier', q ->> 'tier', 'interval', q ->> 'interval', 'pay_again', a.status = 'hold_released',
      'addons', (select coalesce(jsonb_agg(x2 ->> 'code'), '[]'::jsonb) from jsonb_array_elements(q -> 'addons') x2)));
  end if;
  return jsonb_build_object('checkout_id', c.id, 'business_id', a.business_id, 'status', c.status, 'mode', c.mode,
    'amount_minor', c.first_amount_minor, 'currency', 'usd',
    'quote', (select s.quote from public.signup_checkouts s where s.checkout_id = c.id));
end $$;

-- 9. the agreement at Authorize (replaced): also after a released hold
create or replace function public.zella_signup_checkout_agree(p_consent_hash text, p_expected_total_minor bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; q jsonb; c public.billing_checkouts; s public.signup_checkouts; v_text text;
begin
  a := public.zella_signup_gate('payment', 7);
  if a.status not in ('reviewed', 'hold_released') then raise exception 'STEP_NOT_READY'; end if;
  if p_consent_hash is null or p_consent_hash !~ '^[0-9a-f]{64}$' then raise exception 'CONSENT_REQUIRED'; end if;
  if coalesce((a.review ->> 'stale')::boolean, true) then raise exception 'REVIEW_STALE'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  -- the approved words exactly (D-329); no figures in them, the amounts are on the same page from the server
  v_text := public.zella_billing_autopay_consent_text(true);
  perform public.zella_billing_consent_check(v_text, p_consent_hash);
  q := public.zella_signup_checkout_quote(a);
  if q is null then raise exception 'PLAN_CHANGED'; end if;
  -- the application's open checkout, locked: the one Stripe's form on the page belongs to
  select k.* into c from public.billing_checkouts k join public.signup_checkouts x on x.checkout_id = k.id
   where x.application_id = a.id and k.status = 'open' and k.expires_at > now() order by k.created_at desc limit 1 for update of k;
  if c.id is null then raise exception 'CHECKOUT_NOT_READY'; end if;
  select * into s from public.signup_checkouts where checkout_id = c.id for update;
  if s.held_at is not null then raise exception 'PAYMENT_HELD'; end if;
  -- the price again: the total shown, the server's price now and what this checkout charges must all be the same
  if p_expected_total_minor is null or p_expected_total_minor <> (q ->> 'total_minor')::bigint or s.quote <> q
     or c.first_amount_minor <> (q ->> 'total_minor')::bigint then
    raise exception 'PRICE_CHANGED';
  end if;
  perform public.zella_billing_consent_record(a.business_id, 'checkout', c.id, v_text, p_consent_hash, c.first_amount_minor, true,
    (s.quote ->> 'renewal_minor')::bigint,
    coalesce((select jsonb_agg(jsonb_build_object('code', pa.addon_code, 'price_cents', pa.unit_minor) order by pa.addon_code)
                from public.billing_checkout_plan_addons pa where pa.checkout_id = c.id), '[]'::jsonb));
  if s.consent_sha256 is null then
    update public.signup_checkouts set consent_sha256 = p_consent_hash, agreed_at = now() where checkout_id = c.id;
    perform public.zella_signup_audit(a, 'payment_agreed', jsonb_build_object('checkout_id', c.id, 'amount_minor', c.first_amount_minor));
  end if;
  return jsonb_build_object('checkout_id', c.id, 'status', 'agreed', 'amount_minor', c.first_amount_minor, 'currency', 'usd');
end $$;

-- 10. the Stripe commands of a sign-up checkout (replaced): the customer, the product, the recurring plan and add-on
-- prices (kept for the subscription made at approval), then a Checkout Session in PAYMENT mode with a manual capture
-- (the hold), the card saved for renewals, one time lines on our product (first period, setup fee, each add-on's first
-- period), cards and wallets only. Never receipt_email: Zella Voice sends its own receipt (A1).
create or replace function public.zella_signup_checkout_continue(p_checkout_id uuid, p_livemode boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; p public.business_plans; s public.signup_checkouts; o public.billing_outbox; pa public.billing_checkout_plan_addons;
  v_live boolean := coalesce(p_livemode, false); v_cus text; v_prod text; v_price text; v_app text; v_back text; v_lines jsonb;
begin
  select * into c from public.billing_checkouts where id = p_checkout_id for update;
  select * into s from public.signup_checkouts where checkout_id = p_checkout_id;
  if c.id is null or s.checkout_id is null then return null; end if;
  -- a command already waiting (the expiry, or a step not sent yet): that one first
  select * into o from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status in ('pending', 'retry_wait')
   order by created_at limit 1;
  if o.id is not null then return o.id; end if;
  -- a command Stripe refused for good (a setup step, or the expiry of an earlier session) never leaves this checkout
  -- waiting: it fails, and the next start is a new attempt (an 'expiring' one too, which start would keep answering)
  if exists (select 1 from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status = 'held') then
    update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id and status in ('preparing', 'expiring');
    return null;
  end if;
  if c.status <> 'preparing' then return null; end if;
  if exists (select 1 from public.billing_outbox where local_kind = 'signup_checkout' and local_id = c.id and status = 'sending') then return null; end if;
  select * into p from public.business_plans where id = c.business_plan_id;
  v_cus := (select stripe_id from public.billing_stripe_links where business_id = c.business_id and kind = 'customer' and livemode = v_live);
  v_prod := (select stripe_id from public.billing_stripe_links where business_id = c.business_id and kind = 'product' and livemode = v_live order by created_at limit 1);
  v_price := (select stripe_id from public.billing_stripe_links where local_id = p.id and local_kind = 'plan_price' and livemode = v_live);
  select * into pa from public.billing_checkout_plan_addons x where x.checkout_id = c.id and not exists (select 1 from public.billing_stripe_links l
    where l.kind = 'price' and l.local_kind = 'plan_addon_price' and l.local_id = x.id and l.livemode = v_live) order by x.addon_code limit 1;
  if v_cus is null then
    o := public.zella_billing_outbox_add(c.business_id, 'customer', 'customer:' || c.business_id, 'POST', '/v1/customers',
      jsonb_build_object('metadata', jsonb_build_object('business_id', c.business_id)), 'signup_checkout', c.id);
  elsif v_prod is null then
    o := public.zella_billing_outbox_add(c.business_id, 'product', 'product:' || c.business_id, 'POST', '/v1/products',
      jsonb_build_object('name', 'Zella Voice plan', 'metadata', jsonb_build_object('business_id', c.business_id)), 'signup_checkout', c.id);
  elsif v_price is null then
    -- the recurring plan price: not on the session; the subscription at approval uses it
    o := public.zella_billing_outbox_add(c.business_id, 'price', 'price:' || p.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', p.price_cents,
        'recurring', jsonb_build_object('interval', case p.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', p.id, 'kind', 'plan_price')), 'signup_checkout', c.id);
  elsif pa.id is not null then
    -- each add-on chosen: a recurring price at its server price, for the subscription at approval
    o := public.zella_billing_outbox_add(c.business_id, 'price', 'price:planaddon:' || pa.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', pa.unit_minor,
        'recurring', jsonb_build_object('interval', case pa.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', pa.id, 'kind', 'plan_addon_price', 'addon_code', pa.addon_code)),
      'signup_checkout', c.id);
  else
    -- the session opens before the agreement (Stripe's form shows on arrival); the agreement is recorded at Authorize
    -- (zella_signup_checkout_agree), and a hold without it is released at once (zella_signup_hold_recorded)
    v_app := nullif(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '');
    if v_app is null or v_app !~ '^https://[^/?#]+' then raise exception 'APP_URL_MISSING'; end if;
    v_back := rtrim(v_app, '/') || '/signup/pay?checkout=';
    -- one time lines on our product: the plan's first period, the setup fee, each add-on's first period (the quote)
    v_lines := jsonb_build_array(jsonb_build_object('price_data', jsonb_build_object('currency', 'usd', 'product', v_prod,
                 'unit_amount', (s.quote ->> 'plan_minor')::bigint), 'quantity', 1))
      || case when coalesce((s.quote ->> 'setup_minor')::bigint, 0) > 0 then jsonb_build_array(jsonb_build_object('price_data',
           jsonb_build_object('currency', 'usd', 'product', v_prod, 'unit_amount', (s.quote ->> 'setup_minor')::bigint), 'quantity', 1)) else '[]'::jsonb end
      || coalesce((select jsonb_agg(jsonb_build_object('price_data', jsonb_build_object('currency', 'usd', 'product', v_prod,
                     'unit_amount', (x ->> 'unit_minor')::bigint), 'quantity', (x ->> 'quantity')::int) order by x ->> 'code')
                     from jsonb_array_elements(coalesce(s.quote -> 'addons', '[]'::jsonb)) x), '[]'::jsonb);
    o := public.zella_billing_outbox_add(c.business_id, 'checkout_session', 'checkout:' || c.id, 'POST', '/v1/checkout/sessions',
      jsonb_build_object('mode', 'payment', 'customer', v_cus, 'client_reference_id', c.id, 'line_items', v_lines,
        -- Stripe's Payment Element and Express Checkout in our page; Stripe returns to return_url only when a payment
        -- method needs a redirect, and the return proves nothing: the server confirms from Stripe's events
        'ui_mode', 'custom', 'return_url', v_back || 'return&session_id={CHECKOUT_SESSION_ID}',
        -- cards only (Apple Pay and Google Pay carry a card): a bank account can't be held, and the approved autopay
        -- words say "saved card" (D-329)
        'payment_method_types', jsonb_build_array('card'),
        'payment_intent_data', jsonb_build_object('capture_method', 'manual', 'setup_future_usage', 'off_session',
          'description', 'Zella Voice sign-up (held until approval)',
          'metadata', jsonb_build_object('business_id', c.business_id, 'checkout_id', c.id, 'signup_application_id', s.application_id, 'kind', 'signup_hold')),
        'metadata', jsonb_build_object('business_id', c.business_id, 'checkout_id', c.id, 'plan_version_id', c.business_plan_id,
          'signup_application_id', s.application_id)), 'signup_checkout', c.id);
  end if;
  if o.status = 'held' then
    update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id;
    return null;
  end if;
  return o.id;
end $$;

-- 11. the applicant's view of their payment (replaced): held, released and paid (only from Stripe's capture)
create or replace function public.zella_signup_checkout_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; c public.billing_checkouts; s public.signup_checkouts;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into a from public.signup_applications where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  select k.* into c from public.billing_checkouts k join public.signup_checkouts x on x.checkout_id = k.id
   where x.application_id = a.id order by k.created_at desc limit 1;
  select * into s from public.signup_checkouts where checkout_id = c.id;
  return jsonb_build_object('application_status', a.status, 'business_id', a.business_id,
    'payment', case when a.hold_captured_at is not null or (a.status = 'paid' and a.hold_payment_intent is null) then 'paid'
                    when a.status = 'hold_released' and c.status in ('preparing', 'expiring') then 'preparing'
                    when a.status = 'hold_released' and c.status = 'open' and c.expires_at > now() then 'open'
                    when a.status = 'hold_released' then 'released'
                    when a.hold_payment_intent is not null and a.hold_released_at is null
                         and a.status in ('held', 'checklist_done', 'submitted', 'changes_requested') then 'held'
                    when a.status in ('paid', 'checklist_done', 'submitted', 'changes_requested') then 'paid'
                    when exists (select 1 from public.signup_checkouts h where h.application_id = a.id and h.held_at is not null) then 'needs_review'
                    when c.id is null then 'not_started'
                    when c.status in ('completed', 'paid') then 'processing'
                    when c.status = 'open' and c.expires_at > now() then 'open'
                    when c.status in ('preparing', 'expiring') then 'preparing'
                    else 'not_started' end,
    'hold', case when a.hold_payment_intent is not null then jsonb_build_object('held_at', a.held_at, 'deadline', a.hold_deadline,
      'amount_minor', a.hold_amount_minor, 'released_at', a.hold_released_at, 'released_reason', a.hold_release_reason,
      'captured_at', a.hold_captured_at) end,
    'checkout_id', c.id, 'amount_minor', c.first_amount_minor, 'currency', 'usd',
    'quote', s.quote, 'refund_promise', public.zella_signup_refund_promise());
end $$;

-- 12. the checklist (replaced): it opens from held; it needs the seven Teach Ava cards and a valid hold. While changes
-- are asked it keeps sql/zella_signup_approval.sql's rule (the #928 review): a checklist row reopens only when its area
-- was asked (the ID photo for an "id" item, the phone for a "phone" item, the test call for a Teach Ava or receptionist
-- item); notifications are never a reason; Submit stays open so the owner can send it back.
create or replace function public.zella_signup_checklist_gate(p_action text) returns public.signup_applications
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); a public.signup_applications; v_areas text[];
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'SELF_SIGNUP_OFF';
  end if;
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_rate_limit('signup:u:' || v_uid, 30, 60) or not public.zella_rate_limit('signup:ud:' || v_uid, 600, 86400) then
    raise exception 'RATE_LIMITED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_signup_user:' || v_uid::text, 0));
  select * into a from public.signup_applications
   where user_id = v_uid and status = any (public.zella_signup_open_states()) for update;
  if a.id is null then raise exception 'NO_APPLICATION'; end if;
  if a.status = 'submitted' then raise exception 'ALREADY_SUBMITTED'; end if;
  if a.status not in ('paid', 'held', 'checklist_done', 'changes_requested') then raise exception 'STEP_NOT_READY'; end if;
  if a.status = 'changes_requested' and p_action is distinct from 'submit' then
    v_areas := case p_action when 'identity_upload' then array['id'] when 'number' then array['phone']
                             when 'test_call' then array['teach', 'voice'] else '{}'::text[] end;
    if not exists (select 1 from jsonb_array_elements(case when jsonb_typeof(a.changes_requested -> 'items') = 'array'
                                                          then a.changes_requested -> 'items' else '[]'::jsonb end) x
                    where x ->> 'area' = any (v_areas)) then
      raise exception 'STEP_CLOSED';
    end if;
  end if;
  return a;
end $$;

-- the hold as the checklist sees it: held, ending (less than 2 days to the deadline), released, captured; a sign-up
-- paid before the hold (status paid, no hold) counts as paid
create or replace function public.zella_signup_hold_state(a public.signup_applications) returns text
language sql stable set search_path = public as $$
  select case when a.hold_payment_intent is null then case when a.status = 'paid' or a.hold_captured_at is not null then 'paid' else 'none' end
              when a.hold_captured_at is not null then 'captured'
              when a.hold_released_at is not null or a.hold_release_queued_at is not null or a.hold_deadline <= now() then 'released'
              when a.hold_deadline - now() < interval '48 hours' then 'ending'
              else 'held' end
$$;

create or replace function public.zella_signup_checklist_items(a public.signup_applications) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d record; v_id text; c jsonb := coalesce(a.draft -> 'checklist', '{}'::jsonb); v_phone text; v_cards int; v_hold text;
  cards constant text[] := array['services', 'hours', 'service_area', 'questions', 'emergencies', 'transfers', 'never_say'];
begin
  select status, review_note into d from public.business_verification_documents
   where business_id = a.business_id and kind = 'owner_identity' and status <> 'replaced'
   order by created_at desc limit 1;
  v_id := case d.status when 'verified' then 'done' when 'pending_review' then 'in_review' when 'rejected' then 'needs_new' else 'todo' end;
  v_phone := case when a.phone_choice = 'new' and a.reserved_area_code is not null then 'done'
                  when a.phone_choice = 'keep' and a.forward_number_e164 is not null then 'done' else 'todo' end;
  v_cards := (select count(*) from unnest(cards) s where coalesce((a.draft #>> array['teach', s, 'confirmed'])::boolean, false));
  v_hold := public.zella_signup_hold_state(a);
  return jsonb_build_object(
    'id', jsonb_build_object('state', v_id, 'note', case when d.status = 'rejected' then d.review_note end),
    'phone', jsonb_build_object('state', v_phone, 'choice', a.phone_choice, 'area_code', a.reserved_area_code,
      'number_masked', case when a.forward_number_e164 is not null then '•••' || right(a.forward_number_e164, 4) end,
      'carrier', a.forward_carrier, 'forward_when', c #>> '{phone,forward_when}'),
    'notifications', jsonb_build_object('state', case when c ? 'notifications' then 'done' else 'todo' end,
      'prefs', c -> 'notifications'),
    'test_call', jsonb_build_object('state', coalesce(c #>> '{test_call,state}', 'todo'), 'requested_at', a.test_call_at,
      'max_seconds', 120),
    -- D-340: the seven Teach Ava cards moved here from before payment
    'teach', jsonb_build_object('state', case when v_cards = cardinality(cards) then 'done' else 'todo' end, 'confirmed', v_cards,
      'total', cardinality(cards), 'cards', (select jsonb_object_agg(s, coalesce((a.draft #>> array['teach', s, 'confirmed'])::boolean, false)) from unnest(cards) s)),
    'hold', jsonb_build_object('state', v_hold, 'deadline', a.hold_deadline, 'amount_minor', a.hold_amount_minor),
    'ready', v_id in ('in_review', 'done') and v_phone = 'done' and c ? 'notifications' and v_cards = cardinality(cards)
             and v_hold in ('held', 'ending', 'paid'));
end $$;

create or replace function public.zella_signup_checklist_advance(p_app uuid) returns text
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_ready boolean;
begin
  select * into a from public.signup_applications where id = p_app for update;
  if a.id is null or a.status not in ('paid', 'held', 'checklist_done') then return a.status; end if;
  v_ready := (public.zella_signup_checklist_items(a) ->> 'ready')::boolean;
  if v_ready and a.status in ('paid', 'held') then
    update public.signup_applications set status = 'checklist_done', updated_at = now() where id = a.id;
    return 'checklist_done';
  elsif not v_ready and a.status = 'checklist_done' then
    update public.signup_applications set status = case when a.hold_payment_intent is not null then 'held' else 'paid' end, updated_at = now()
     where id = a.id returning status into a.status;
    return a.status;
  end if;
  return a.status;
end $$;

create or replace function public.zella_signup_checklist_status() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; v_on boolean;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  v_on := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false);
  select * into a from public.signup_applications
   where user_id = auth.uid() and status = any (public.zella_signup_open_states());
  if a.id is null then
    -- the Waiting screen's answer once Zella Voice decides: the latest decision of the last 30 days (a decline's reason,
    -- its refund (before the hold) or the released hold; never who decided or the review's notes)
    select * into a from public.signup_applications
     where user_id = auth.uid() and status in ('approved', 'live', 'declined', 'refunded') and updated_at > now() - interval '30 days'
     order by updated_at desc limit 1;
    return jsonb_build_object('available', v_on, 'application', null,
      'decided', case when a.id is null then null
                      when a.status in ('declined', 'refunded') then jsonb_build_object('status', a.status, 'reason', a.decision_reason,
                        'refund', public.zella_signup_refund_state(a.id),
                        'hold_released', a.hold_payment_intent is not null and a.hold_captured_at is null)
                      else jsonb_build_object('status', a.status, 'automatic', a.decision_source = 'auto') end);
  end if;
  -- changes asked: what Zella Voice asked the owner to change, shown on the checklist and Waiting screens
  return jsonb_build_object('available', v_on, 'application', jsonb_build_object('id', a.id, 'status', a.status,
      'business_id', a.business_id, 'submitted_at', a.submitted_at,
      'changes_requested', case when a.status = 'changes_requested' then a.changes_requested end,
      'changes_message', case when a.status = 'changes_requested' then a.decision_reason end,
      'hold', case when a.hold_payment_intent is not null then jsonb_build_object('state', public.zella_signup_hold_state(a),
        'deadline', a.hold_deadline, 'amount_minor', a.hold_amount_minor, 'released_reason', a.hold_release_reason,
        'approved', a.decision = 'approved') end),
    'items', case when a.status in ('paid', 'held', 'checklist_done', 'changes_requested', 'submitted') then public.zella_signup_checklist_items(a) end,
    'changes', case when a.status = 'changes_requested' then jsonb_build_object('items', a.changes_requested -> 'items',
      'message', coalesce(a.changes_requested ->> 'message', a.decision_reason), 'at', a.changes_requested ->> 'at') end,
    'number_search_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false),
    'test_calls_open', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'setup_test_calls_live'), false),
    'review_minutes', 10);
end $$;

create or replace function public.zella_signup_identity_document_add(p_business_id uuid, p_user uuid, p_kind text, p_path text,
  p_file_name text, p_mime text, p_size integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; d record;
begin
  select * into a from public.signup_applications
   where user_id = p_user and business_id = p_business_id and status in ('paid', 'held', 'checklist_done', 'changes_requested') for update;
  if a.id is null then raise exception 'NOT_ALLOWED'; end if;
  if p_kind is distinct from 'owner_identity'
     or p_path is null or p_path !~ ('^' || p_business_id::text || '/owner_identity/[0-9a-f-]{36}\.(pdf|jpg|png|webp|heic)$')
     or p_mime is null or p_mime not in ('application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic')
     or p_size is null or p_size not between 1 and 10485760
     or p_file_name is null or length(p_file_name) not between 1 and 200 then
    raise exception 'INVALID_INPUT';
  end if;
  if exists (select 1 from public.business_verification_documents where file_path = p_path) then raise exception 'INVALID_INPUT'; end if;
  if exists (select 1 from public.business_verification_documents where business_id = p_business_id and kind = 'owner_identity' and status = 'verified') then
    raise exception 'UPLOAD_NOT_ALLOWED';
  end if;
  update public.business_verification_documents set status = 'replaced', updated_at = now()
   where business_id = p_business_id and kind = 'owner_identity' and status <> 'replaced';
  insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, uploaded_by)
  values (p_business_id, 'owner_identity', p_path, p_file_name, p_mime, p_size, p_user)
  returning id, status, created_at into d;
  perform public.zella_signup_audit(a, 'identity_uploaded', jsonb_build_object('document_id', d.id, 'file_name', p_file_name));
  perform public.zella_signup_checklist_advance(a.id);
  select * into a from public.signup_applications where id = a.id;
  return jsonb_build_object('document', jsonb_build_object('status', d.status, 'uploaded_at', d.created_at),
                            'items', public.zella_signup_checklist_items(a), 'status', a.status);
end 
$$;

-- 13. the applicant's notices about the hold (recorded; emails sent only while email_live is on). Codes Y1 to Y5 are
-- the five hold templates (D-340), written here as J1 to J3 are in sql/zella_signup_approval.sql. Y, because G, U and J
-- are taken (docs/BILLING_EMAILS.md, docs/BUSINESS_EMAILS.md, sql/zella_email_must.sql, the approval file).
create or replace function public.zella_signup_hold_notice(p_app uuid, p_code text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_name text; v_email text; v_tz text; v_amount text; v_when text; v_subject text; v_text text;
begin
  select * into a from public.signup_applications where id = p_app;
  if a.id is null or p_code not in ('Y1', 'Y2', 'Y3', 'Y4', 'Y5') then return; end if;
  select name into v_name from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;
  v_tz := public.zella_subject_time_zone(a.business_id, null);
  v_amount := '$' || to_char(coalesce(a.hold_amount_minor, 0) / 100.0, 'FM999,999,990.00');
  v_when := public.zella_when_words(a.hold_deadline, v_tz, true);
  if p_code = 'Y1' then
    v_subject := 'Card held, nothing charged yet';
    v_text := 'We placed a hold of ' || v_amount || ' on your card for ' || coalesce(v_name, 'your business')
      || '. Nothing is charged until Zella Voice approves your business. Finish your checklist by ' || v_when
      || ' so we can review it in time. If we can''t approve it, we release the hold and you aren''t charged.';
  elsif p_code = 'Y2' then
    v_subject := 'Finish your checklist, the hold ends on ' || public.zella_when_words(a.hold_deadline, v_tz, false);
    v_text := 'Your checklist for ' || coalesce(v_name, 'your business') || ' isn''t finished yet. The hold of ' || v_amount
      || ' on your card ends on ' || v_when || '. Finish your checklist and send it for review before then. If the hold ends first, we release it and you can pay again.';
  elsif p_code = 'Y3' then
    v_subject := 'We released the hold on your card';
    v_text := 'We couldn''t review ' || coalesce(v_name, 'your business') || ' in time, so we released the hold on your card. You weren''t charged. You can pay again to continue; everything you entered is kept.';
  elsif p_code = 'Y4' then
    v_subject := 'About your Zella Voice signup';
    v_text := 'Zella Voice couldn''t approve ' || coalesce(v_name, 'your business') || E'.\n\n' || coalesce(a.decision_reason, '')
      || E'\n\nWe released the hold on your card. You weren''t charged.';
  else
    v_subject := 'Pay again to go live';
    v_text := 'Zella Voice approved ' || coalesce(v_name, 'your business') || ', but the hold on your card ended before we could charge it. You weren''t charged. Pay again and we charge it right away, then Ava goes live.';
  end if;
  insert into public.notifications (business_id, user_id, type, title, message, action_url, metadata)
  values (a.business_id, a.user_id, 'signup_hold', v_subject, left(v_text, 1000), '/signup/status',
          jsonb_build_object('application_id', a.id, 'code', p_code));
  if v_email is not null then
    perform public.zella_queue_platform_email(a.business_id, p_code, 'email:' || p_code || ':' || a.id || ':' || coalesce(a.hold_payment_intent, 'none'),
      v_email, v_subject, '<p>' || replace(public.zella_signup_html(v_text), E'\n', '<br>') || '</p>', v_text, true, a.user_id, '{}');
  end if;
end $$;

-- 14. the hold's deadline: the earlier of 6 days after the hold and Stripe's capture_before minus 12 hours
create or replace function public.zella_signup_hold_deadline(p_held timestamptz, p_capture_before timestamptz) returns timestamptz
language sql immutable set search_path = public as $$
  select least(p_held + interval '6 days', coalesce(p_capture_before, p_held + interval '7 days') - interval '12 hours')
$$;

-- 15. release a hold (server only): Stripe cancels the PaymentIntent; the application changes only when Stripe confirms
-- (payment_intent.canceled). Once per hold (its own key); never a captured one.
create or replace function public.zella_signup_hold_release(p_app uuid, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications;
begin
  if p_reason is null or p_reason not in ('decline', 'review_timeout', 'no_agreement', 'duplicate', 'hold_lapsed', 'stripe_expired') then raise exception 'INVALID_INPUT'; end if;
  select * into a from public.signup_applications where id = p_app for update;
  if a.id is null or a.hold_payment_intent is null or a.hold_captured_at is not null or a.hold_released_at is not null then return 'nothing'; end if;
  if a.hold_release_queued_at is not null then return 'queued'; end if;
  perform public.zella_billing_outbox_add(a.business_id, 'signup_release', 'signup-release:' || a.hold_payment_intent, 'POST',
    '/v1/payment_intents/' || a.hold_payment_intent || '/cancel', jsonb_build_object('cancellation_reason', 'abandoned'), 'signup_application', a.id);
  update public.signup_applications set hold_release_queued_at = now(), hold_release_reason = p_reason, updated_at = now() where id = a.id returning * into a;
  perform public.zella_signup_audit(a, 'hold_release_queued', jsonb_build_object('reason', p_reason));
  return 'queued';
end $$;

-- 16. the PaymentIntent of a sign-up hold, linked to its checkout: from the stored link, or on first sight from its
-- metadata when it names our own sign-up checkout, our session, this business and our customer
create or replace function public.zella_signup_hold_link(o jsonb, p_livemode boolean) returns public.billing_stripe_links
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'payment_intent'); c public.billing_checkouts;
begin
  if l.stripe_id is not null then return l; end if;
  if coalesce(o #>> '{metadata,kind}', '') <> 'signup_hold' then return null; end if;
  if coalesce(o #>> '{metadata,checkout_id}', '') !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    raise exception 'BINDING: signup hold % names no checkout', o ->> 'id';
  end if;
  select k.* into c from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id
   where k.id = (o #>> '{metadata,checkout_id}')::uuid;
  if c.id is null or c.business_id::text is distinct from o #>> '{metadata,business_id}' then
    raise exception 'BINDING: signup hold % is not for one of our sign-up checkouts', o ->> 'id';
  end if;
  if c.stripe_session_id is null then raise exception 'WAITING: the session of signup hold % is not recorded yet', o ->> 'id'; end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(c.business_id) then raise exception 'BINDING: signup hold customer is not this business''s'; end if;
  return public.zella_stripe_link_add(o ->> 'id', 'payment_intent', c.business_id, p_livemode, 'signup_hold', c.id, c.first_amount_minor);
end $$;

-- 17. checkout.session.completed of a sign-up hold: the session links its PaymentIntent (the hold itself is recorded
-- from payment_intent.amount_capturable_updated)
create or replace function public.zella_signup_hold_session_completed(e public.billing_events, o jsonb, l public.billing_stripe_links) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts;
begin
  select * into c from public.billing_checkouts where id = l.local_id for update;
  if c.id is null then raise exception 'BINDING: no checkout for this session'; end if;
  if coalesce(o ->> 'payment_intent', o #>> '{payment_intent,id}', '') !~ '^pi_[A-Za-z0-9_]{1,250}$' then raise exception 'BINDING: signup session has no payment'; end if;
  if (o ->> 'amount_total')::bigint is distinct from c.first_amount_minor or lower(coalesce(o ->> 'currency', '')) <> 'usd' then
    raise exception 'BINDING: signup session total % but the checkout says %', o ->> 'amount_total', c.first_amount_minor;
  end if;
  perform public.zella_stripe_link_add(coalesce(o ->> 'payment_intent', o #>> '{payment_intent,id}'), 'payment_intent', l.business_id, l.livemode,
    'signup_hold', c.id, c.first_amount_minor);
  update public.billing_checkouts set status = 'completed', updated_at = now() where id = c.id and status in ('preparing', 'open', 'expiring');
  -- the hold's events that waited for this link are due again now
  update public.billing_events set next_attempt_at = now()
   where pipeline = 'stripe_v2' and status = 'received' and ordering_key = coalesce(o ->> 'payment_intent', o #>> '{payment_intent,id}') and error like 'WAITING:%';
  update public.billing_events set business_id = l.business_id where id = e.id;
  return 'applied';
end $$;

-- 18. the hold, recorded only from Stripe (payment_intent.amount_capturable_updated, the object fetched with its
-- latest charge): our PaymentIntent, requires_capture, manual capture, the quote's amount in USD, our customer, the
-- agreement recorded at Authorize. No agreement or a second hold: released at once, never captured.
create or replace function public.zella_signup_hold_recorded(e public.billing_events, o jsonb, l public.billing_stripe_links) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; s public.signup_checkouts; a public.signup_applications; ch jsonb := o -> 'latest_charge';
  v_cap timestamptz; v_held timestamptz := now(); v_job uuid;
begin
  select * into c from public.billing_checkouts where id = l.local_id for update;
  select * into s from public.signup_checkouts where checkout_id = l.local_id for update;
  if c.id is null or s.checkout_id is null then raise exception 'BINDING: signup hold has no checkout'; end if;
  select * into a from public.signup_applications where id = s.application_id for update;
  if o ->> 'status' is distinct from 'requires_capture' then
    if o ->> 'status' in ('succeeded', 'canceled') then return 'older'; end if;   -- a later state already: its own event handles it
    raise exception 'BINDING: signup hold is %, not requires_capture', o ->> 'status';
  end if;
  if o ->> 'capture_method' is distinct from 'manual' then raise exception 'BINDING: signup payment is not a hold'; end if;
  if lower(o ->> 'currency') <> 'usd' or (o ->> 'amount')::bigint is distinct from c.first_amount_minor
     or (o ->> 'amount')::bigint is distinct from l.expected_amount_minor or (o ->> 'amount_capturable')::bigint is distinct from c.first_amount_minor then
    raise exception 'BINDING: held % but the sign-up costs %', o ->> 'amount_capturable', c.first_amount_minor;
  end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(c.business_id) then raise exception 'BINDING: signup hold customer is not this business''s'; end if;
  if o #>> '{metadata,checkout_id}' is distinct from c.id::text then raise exception 'BINDING: signup hold names another checkout'; end if;
  if a.hold_payment_intent = o ->> 'id' then return 'applied'; end if;   -- recorded already
  if jsonb_typeof(ch) <> 'object' then raise exception 'the hold''s latest charge was not fetched'; end if;   -- tried again
  -- no agreement for THIS checkout: never captured; released at once and the owners told
  if s.consent_sha256 is null or not exists (select 1 from public.billing_payment_consents k where k.payment_kind = 'checkout'
       and k.payment_id = c.id and k.consent_sha256 = s.consent_sha256) then
    update public.signup_checkouts set held_at = now(), held_reason = 'no_agreement' where checkout_id = c.id;
    perform public.zella_billing_outbox_add(c.business_id, 'signup_release', 'signup-release:' || (o ->> 'id'), 'POST',
      '/v1/payment_intents/' || (o ->> 'id') || '/cancel', jsonb_build_object('cancellation_reason', 'abandoned'), 'signup_application', a.id);
    perform public.zella_platform_alert('signup_payment_review', 'A signup card hold had no recorded agreement', 'The hold is being released.', 'urgent',
      c.business_id, 'signup_hold_no_agreement:' || (o ->> 'id'), jsonb_build_object('checkout_id', c.id));
    if a.id is not null then perform public.zella_signup_audit(a, 'hold_released_no_agreement', jsonb_build_object('checkout_id', c.id)); end if;
    return 'applied';
  end if;
  -- the application must be waiting for this payment; a second hold (another tab, a late event) is released
  if a.id is null or a.status not in ('reviewed', 'hold_released') or (a.hold_payment_intent is not null and a.hold_released_at is null) then
    perform public.zella_billing_outbox_add(c.business_id, 'signup_release', 'signup-release:' || (o ->> 'id'), 'POST',
      '/v1/payment_intents/' || (o ->> 'id') || '/cancel', jsonb_build_object('cancellation_reason', 'duplicate'), 'signup_application', a.id);
    perform public.zella_platform_alert('signup_payment_review', 'A second signup card hold was released', null, 'warning',
      c.business_id, 'signup_hold_duplicate:' || (o ->> 'id'), jsonb_build_object('checkout_id', c.id));
    return 'applied';
  end if;
  v_cap := to_timestamp(nullif(ch #>> '{payment_method_details,card,capture_before}', '')::double precision);
  update public.signup_applications set
         status = case when decision = 'approved' then 'approved' else 'held' end,
         hold_checkout_id = c.id, hold_payment_intent = o ->> 'id', hold_amount_minor = (o ->> 'amount')::bigint,
         held_at = v_held, hold_expires_at = coalesce(v_cap, v_held + interval '7 days'),
         hold_deadline = public.zella_signup_hold_deadline(v_held, v_cap),
         hold_risk_level = case when ch #>> '{outcome,risk_level}' ~ '^[a-z_]{2,30}$' then ch #>> '{outcome,risk_level}' end,
         hold_card_country = case when ch #>> '{payment_method_details,card,country}' ~ '^[A-Z]{2}$' then ch #>> '{payment_method_details,card,country}' end,
         hold_reminded_at = null, hold_alerted_at = null, hold_release_queued_at = null, hold_released_at = null, hold_release_reason = null,
         updated_at = now()
   where id = a.id returning * into a;
  update public.billing_checkouts set status = 'completed', updated_at = now() where id = c.id and status in ('preparing', 'open', 'expiring');
  perform public.zella_signup_audit(a, 'hold_recorded', jsonb_build_object('checkout_id', c.id, 'amount_minor', a.hold_amount_minor,
    'deadline', a.hold_deadline, 'risk_level', a.hold_risk_level, 'card_country', a.hold_card_country));
  if a.decision = 'approved' then
    -- approved earlier, the earlier hold lapsed: this one is charged at once (D-340)
    v_job := public.zella_signup_provision_start(a, (select ai_model from public.signup_provision_jobs where application_id = a.id), null);
  else
    perform public.zella_signup_hold_notice(a.id, 'Y1');
    perform public.zella_signup_checklist_advance(a.id);   -- a checklist finished before a released hold is done again
  end if;
  update public.billing_events set business_id = c.business_id where id = e.id;
  return 'applied';
end $$;

-- 19. provisioning starts (approval by a person or automatically, or a new hold after an approved one lapsed): one job
-- per application, the capture first (step 1, payment), every other step waiting for the runner (build step 6)
create or replace function public.zella_signup_provision_start(a public.signup_applications, p_model text, p_actor uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_job uuid; v_hold boolean := a.hold_payment_intent is not null and a.hold_captured_at is null and a.hold_released_at is null
  and a.hold_release_queued_at is null;
begin
  insert into public.signup_provision_jobs (application_id, business_id, steps, ai_model, approved_by)
  values (a.id, a.business_id, (select jsonb_agg(jsonb_build_object('key', k, 'state',
        case when k = 'two_step_offer' then 'optional' when k = 'payment' and v_hold then 'running' else 'waiting' end) order by o)
      from unnest(array['payment', 'draft', 'number', 'receptionist', 'number_link', 'texting', 'automations', 'welcome_email',
                        'go_live_checks', 'two_step_offer']) with ordinality t(k, o)), p_model, p_actor)
  on conflict (application_id) do nothing returning id into v_job;
  if v_job is null then
    select id into v_job from public.signup_provision_jobs where application_id = a.id;
    if v_hold then
      update public.signup_provision_jobs set status = 'waiting', updated_at = now(),
             steps = (select jsonb_agg(case when x ->> 'key' = 'payment' then x || '{"state": "running"}'::jsonb else x end order by o)
                        from jsonb_array_elements(steps) with ordinality t(x, o))
       where id = v_job;
    end if;
  end if;
  -- the capture: the full held amount (Stripe's default), once per hold
  if v_hold then
    perform public.zella_billing_outbox_add(a.business_id, 'signup_capture', 'signup-capture:' || a.hold_payment_intent, 'POST',
      '/v1/payment_intents/' || a.hold_payment_intent || '/capture', '{}'::jsonb, 'signup_application', a.id);
  end if;
  return v_job;
end $$;

-- a provisioning step's state (server only)
create or replace function public.zella_signup_job_step(p_app uuid, p_key text, p_state text) returns void
language sql security definer set search_path = public as $$
  update public.signup_provision_jobs set updated_at = now(),
         status = case when p_state = 'failed' then 'failed' else status end,
         steps = (select jsonb_agg(case when x ->> 'key' = p_key then x || jsonb_build_object('state', p_state) else x end order by o)
                    from jsonb_array_elements(steps) with ordinality t(x, o))
   where application_id = p_app
$$;

-- 20. the capture, confirmed only by Stripe (payment_intent.succeeded for the application's own hold): the first period
-- paid (our payment and ledger rows, the subscription's first period with the plan's allowances, our own invoice record
-- and receipt document, A1 "Welcome, payment received"), then the subscription with the saved card, its first renewal
-- one period later and no invoice now
create or replace function public.zella_stripe_grant_signup_capture(e public.billing_events, o jsonb, l public.billing_stripe_links) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; s public.signup_checkouts; a public.signup_applications; p public.business_plans; per public.billing_periods;
  v_amount bigint := (o ->> 'amount_received')::bigint; v_at timestamptz := now(); v_anchor timestamptz; v_items jsonb; v_pm text; v_card text;
  v_inv uuid; v_doc uuid;
begin
  select * into c from public.billing_checkouts where id = l.local_id for update;
  select * into s from public.signup_checkouts where checkout_id = l.local_id;
  if c.id is null or s.checkout_id is null then raise exception 'BINDING: signup capture has no checkout'; end if;
  select * into a from public.signup_applications where hold_payment_intent = o ->> 'id' for update;
  if o ->> 'status' <> 'succeeded' then raise exception 'BINDING: signup payment is not succeeded'; end if;
  if lower(o ->> 'currency') <> 'usd' or v_amount is distinct from c.first_amount_minor or v_amount is distinct from l.expected_amount_minor then
    raise exception 'BINDING: captured % but the sign-up costs %', v_amount, c.first_amount_minor;
  end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(c.business_id) then raise exception 'BINDING: signup capture customer is not this business''s'; end if;
  if a.id is null or a.id <> s.application_id or a.hold_checkout_id is distinct from c.id then raise exception 'BINDING: a capture of a hold that is not the application''s'; end if;
  if a.hold_captured_at is not null then return 'applied'; end if;   -- applied already
  if a.decision is distinct from 'approved' then raise exception 'BINDING: a signup hold was captured without an approval'; end if;
  select * into p from public.business_plans where id = c.business_plan_id;
  v_anchor := v_at + case when p.billing_interval = 'yearly' then interval '1 year' else interval '1 month' end;
  v_pm := coalesce(o #>> '{payment_method,id}', o ->> 'payment_method');
  v_card := case when o #>> '{latest_charge,payment_method_details,card,last4}' ~ '^[0-9]{4}$'
                 then 'card ending ' || (o #>> '{latest_charge,payment_method_details,card,last4}') end;
  -- the money: our payment row and the ledger
  insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, payment_method, paid_at, metadata)
  values (c.business_id, public.zella_minor_to_amount(v_amount, 'usd'), v_amount, 'usd', 'succeeded', 'stripe', o ->> 'id', v_card, v_at,
          jsonb_build_object('kind', 'signup_first_period', 'checkout_id', c.id, 'bound', true))
  on conflict (provider, external_payment_id) where external_payment_id is not null do nothing;
  perform public.zella_ledger_post(c.business_id, 'payment:' || (o ->> 'id'), jsonb_build_array(jsonb_build_object('account', 'cash', 'amount', v_amount),
    jsonb_build_object('account', 'revenue', 'amount', -v_amount)));
  -- the subscription's first period: from the capture to the first renewal (the Stripe subscription is linked when made)
  insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end, billing_event_at, metadata)
  values (c.business_id, 'active', p.billing_interval, 'stripe', v_at, v_anchor, v_at,
          jsonb_build_object('checkout_id', c.id, 'first_period_payment_intent', o ->> 'id'))
  on conflict (business_id) do update set status = 'active', billing_interval = excluded.billing_interval, provider = 'stripe',
         current_period_start = excluded.current_period_start, current_period_end = excluded.current_period_end,
         past_due_since = null, metadata = subscriptions.metadata || excluded.metadata, updated_at = now()
   where subscriptions.status in ('pending_payment', 'cancelled', 'expired') or subscriptions.external_subscription_id is null;
  update public.billing_checkouts set status = 'paid', updated_at = now() where id = c.id;
  per := public.zella_billing_open_period(c.business_id, v_at);
  -- our own invoice record and receipt (Stripe has no invoice for the first period; its receipt emails stay off)
  insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, billing_reason, currency, total_minor, amount_due_minor,
                                       amount_paid_minor, period_start, period_end, payment_intent, lines, livemode, paid_at)
  values (c.business_id, 'zv_signup_' || (o ->> 'id'), 'first', 'paid', 'signup_first_period', 'usd', v_amount, 0, v_amount, v_at, v_anchor,
          o ->> 'id', jsonb_build_array(jsonb_build_object('description', initcap(coalesce(s.quote ->> 'tier', 'Zella Voice')) || ' plan, first '
              || case when p.billing_interval = 'yearly' then 'year' else 'month' end, 'amount', (s.quote ->> 'plan_minor')::bigint))
            || case when coalesce((s.quote ->> 'setup_minor')::bigint, 0) > 0 then jsonb_build_array(jsonb_build_object('description', 'Setup fee',
                 'amount', (s.quote ->> 'setup_minor')::bigint)) else '[]'::jsonb end
            || coalesce((select jsonb_agg(jsonb_build_object('description', x ->> 'name', 'amount', (x ->> 'amount_minor')::bigint) order by x ->> 'code')
                           from jsonb_array_elements(coalesce(s.quote -> 'addons', '[]'::jsonb)) x), '[]'::jsonb),
          l.livemode, v_at)
  on conflict (stripe_invoice_id) do nothing returning id into v_inv;
  v_doc := public.zella_document_create(c.business_id, 'receipt', 'signup_capture:' || (o ->> 'id'), jsonb_build_object('amount_minor', v_amount,
    'paid_at', v_at, 'period_start', v_at, 'period_end', v_anchor, 'invoice_id', v_inv, 'card', v_card, 'quote', s.quote));
  update public.signup_applications set hold_captured_at = v_at, first_renewal_at = v_anchor, updated_at = now() where id = a.id returning * into a;
  -- the subscription: the plan's and each add-on's recurring price, the saved card, the first renewal one period later
  select jsonb_agg(jsonb_build_object('price', k.stripe_id, 'quantity', q.quantity) order by q.o) into v_items
    from (select p.id as local_id, 'plan_price' as kind, 1 as quantity, 0 as o
          union all select x.id, 'plan_addon_price', x.quantity, 1 from public.billing_checkout_plan_addons x where x.checkout_id = c.id) q
    join public.billing_stripe_links k on k.kind = 'price' and k.local_kind = q.kind and k.local_id = q.local_id and k.livemode = l.livemode;
  if v_items is null or jsonb_array_length(v_items) <> 1 + (select count(*) from public.billing_checkout_plan_addons x where x.checkout_id = c.id)
     or v_pm is null then
    perform public.zella_platform_alert('signup_subscription_failed', 'A signup was charged but its subscription could not be made',
      'A recurring price or the saved card is missing.', 'urgent', c.business_id, 'signup_subscription:' || a.id, jsonb_build_object('application_id', a.id));
    perform public.zella_signup_job_step(a.id, 'payment', 'failed');
  else
    perform public.zella_billing_outbox_add(c.business_id, 'signup_subscription', 'signup-subscription:' || a.id, 'POST', '/v1/subscriptions',
      jsonb_build_object('customer', o ->> 'customer', 'items', v_items, 'default_payment_method', v_pm,
        'billing_cycle_anchor', floor(extract(epoch from v_anchor))::bigint, 'proration_behavior', 'none',
        'metadata', jsonb_build_object('business_id', c.business_id, 'checkout_id', c.id, 'first_period_payment_intent', o ->> 'id')),
      'signup_application', a.id);
  end if;
  perform public.zella_signup_audit(a, 'hold_captured', jsonb_build_object('amount_minor', v_amount, 'first_renewal_at', v_anchor, 'invoice_id', v_inv));
  update public.billing_events set business_id = c.business_id where id = e.id;
  return 'applied';
end $$;

-- 21. Stripe confirms a release (ours, a lapsed hold, or Stripe's own expiry): nothing was charged
create or replace function public.zella_signup_hold_canceled(e public.billing_events, o jsonb, l public.billing_stripe_links) returns text
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_reason text;
begin
  if o ->> 'status' is distinct from 'canceled' then raise exception 'BINDING: signup hold is %, not canceled', o ->> 'status'; end if;
  select * into a from public.signup_applications where hold_payment_intent = o ->> 'id' for update;
  update public.billing_events set business_id = l.business_id where id = e.id;
  -- a hold that was never the application's (no agreement, a second hold): released, nothing else changes
  if a.id is null then return 'applied'; end if;
  if a.hold_captured_at is not null or a.hold_released_at is not null then return 'applied'; end if;
  v_reason := coalesce(a.hold_release_reason, case when a.decision = 'approved' then 'hold_lapsed' else 'stripe_expired' end);
  update public.signup_applications set hold_released_at = now(), hold_release_reason = v_reason,
         status = case when status in ('declined', 'refunded', 'abandoned') then status else 'hold_released' end, updated_at = now()
   where id = a.id returning * into a;
  update public.billing_checkouts set status = 'expired', updated_at = now() where id = a.hold_checkout_id and status = 'completed';
  perform public.zella_signup_audit(a, 'hold_released', jsonb_build_object('reason', v_reason));
  if v_reason = 'hold_lapsed' then
    perform public.zella_signup_job_step(a.id, 'payment', 'failed');
    perform public.zella_signup_hold_notice(a.id, 'Y5');
    perform public.zella_platform_alert('signup_hold_lapsed', 'An approved signup''s card hold ended before it was charged',
      'The owner was asked to pay again.', 'urgent', a.business_id, 'signup_hold_lapsed:' || (o ->> 'id'), jsonb_build_object('application_id', a.id));
  elsif v_reason in ('review_timeout', 'stripe_expired') then
    perform public.zella_signup_hold_notice(a.id, 'Y3');
  end if;
  perform public.zella_resolve_platform_alerts('signup_hold_ending', a.business_id, a.id::text, 'released');
  return 'applied';
end $$;

-- 22. the event handlers (zella_stripe_apply_event finds them by name)
create or replace function public.zella_stripe_on_payment_intent_amount_capturable_updated(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_signup_hold_link(o, e.livemode);
begin
  if l.stripe_id is null or l.local_kind is distinct from 'signup_hold' then return 'ignored'; end if;   -- only sign-up holds are manual captures
  return public.zella_signup_hold_recorded(e, o, l);
end $$;

create or replace function public.zella_stripe_on_payment_intent_canceled(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'payment_intent');
begin
  if l.stripe_id is null or l.local_kind is distinct from 'signup_hold' then return 'ignored'; end if;
  return public.zella_signup_hold_canceled(e, o, l);
end $$;

-- (replaced) checkout.session.completed: a sign-up's session in payment mode links its hold; everything else as before
create or replace function public.zella_stripe_on_checkout_session_completed(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'checkout_session'); c public.billing_checkouts; p public.business_plans;
begin
  if l.stripe_id is null then raise exception 'BINDING: checkout session is not ours'; end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(l.business_id) then raise exception 'BINDING: checkout customer is not this business''s'; end if;
  if o ->> 'status' is distinct from 'complete' then raise exception 'BINDING: checkout session is not complete'; end if;
  if l.local_kind is distinct from 'checkout' then return 'ignored'; end if;   -- packs bought through Checkout are handled by their own flow
  -- zella_signup_hold (D-340): a sign-up's session is a one-time payment held until approval, not a subscription
  if o ->> 'mode' = 'payment' and exists (select 1 from public.signup_checkouts s where s.checkout_id = l.local_id) then
    return public.zella_signup_hold_session_completed(e, o, l);
  end if;
  select * into c from public.billing_checkouts where id = l.local_id for update;
  -- the add ons on Stripe's session are exactly the ones we recorded for this checkout (owner, 27 Nov 2026)
  if coalesce(o #>> '{metadata,addons}', '') is distinct from coalesce(public.zella_billing_checkout_addon_codes(c.id), '') then raise exception 'BINDING: checkout add ons differ from our record'; end if;
  select * into p from public.business_plans where id = c.business_plan_id;
  if o ->> 'mode' is distinct from 'subscription' or coalesce(o ->> 'subscription', '') = '' then raise exception 'BINDING: checkout has no subscription'; end if;
  perform public.zella_stripe_link_add(o ->> 'subscription', 'subscription', l.business_id, l.livemode, 'checkout', c.id, null);
  insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, metadata)
  values (l.business_id, 'pending_payment', p.billing_interval, 'stripe', o ->> 'subscription', jsonb_build_object('checkout_id', c.id))
  on conflict (business_id) do update set external_subscription_id = excluded.external_subscription_id, provider = 'stripe', updated_at = now()
   where subscriptions.status in ('pending_payment', 'cancelled', 'expired') or subscriptions.external_subscription_id is null;
  update public.billing_checkouts set status = case when status in ('preparing', 'open', 'expiring') then 'completed' else status end, stripe_subscription_id = o ->> 'subscription', updated_at = now()
   where id = c.id;
  -- the events that were waiting for this link are due again now (their invoice.paid usually is among them)
  update public.billing_events set next_attempt_at = now()
   where pipeline = 'stripe_v2' and status = 'received' and ordering_key = o ->> 'subscription' and error like 'WAITING:%';
  update public.billing_events set business_id = l.business_id where id = e.id;
  return 'applied';
end 
$$;

-- (replaced) payment_intent.succeeded: a sign-up hold's capture is confirmed by zella_stripe_grant_signup_capture
create or replace function public.zella_stripe_on_payment_intent_succeeded(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'payment_intent'); p public.pack_purchases; per public.billing_periods; v_amount bigint := (o ->> 'amount')::bigint;
begin
  if l.stripe_id is null then
    -- our own pack command whose answer isn't recorded yet (sent, reply pending): wait for its link, never drop the event
    if coalesce(o #>> '{metadata,purchase_id}', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and exists (select 1 from public.billing_outbox b where b.kind = 'payment_intent' and b.local_kind = 'pack'
                    and b.local_id = (o #>> '{metadata,purchase_id}')::uuid and b.status in ('pending', 'sending', 'retry_wait', 'held')) then
      raise exception 'WAITING: pack payment % is not linked yet', o ->> 'id';
    end if;
    -- zella_renewal_checkout: our renewal payment whose answer isn't recorded yet waits; one with no link is never dropped
    if coalesce(o #>> '{metadata,renewal_checkout_id}', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and exists (select 1 from public.billing_outbox b where b.kind = 'renewal_payment' and b.local_kind = 'renewal'
                    and b.local_id = (o #>> '{metadata,renewal_checkout_id}')::uuid and b.status in ('pending', 'sending', 'retry_wait', 'held')) then
      raise exception 'WAITING: renewal payment % is not linked yet', o ->> 'id';
    end if;
    if coalesce(o #>> '{metadata,renewal_checkout_id}', '') <> '' then raise exception 'BINDING: renewal payment % has no link to its checkout', o ->> 'id'; end if;
    -- one of our packs' payments with no link: never dropped (money may have been taken); a person checks it
    if coalesce(o #>> '{metadata,purchase_id}', '') <> '' then raise exception 'BINDING: pack payment % has no link to its purchase', o ->> 'id'; end if;
    -- zella_signup_hold: a sign-up hold is linked before it can be captured; one with no link waits, never dropped
    if coalesce(o #>> '{metadata,kind}', '') = 'signup_hold' then raise exception 'WAITING: signup hold % is not linked yet', o ->> 'id'; end if;
    return 'ignored';   -- a plan invoice's payment: invoice.paid handles it
  end if;
  if l.local_kind = 'renewal' then return public.zella_billing_renewal_paid(e, o, l); end if;   -- zella_renewal_checkout
  if l.local_kind = 'signup_hold' then return public.zella_stripe_grant_signup_capture(e, o, l); end if;   -- zella_signup_hold
  if l.local_kind is distinct from 'pack' then return 'ignored'; end if;
  select * into p from public.pack_purchases where id = l.local_id for update;
  if p.id is null or p.business_id <> l.business_id then raise exception 'BINDING: no purchase for this payment'; end if;
  if o ->> 'status' <> 'succeeded' then raise exception 'BINDING: payment is not succeeded'; end if;
  if lower(o ->> 'currency') <> 'usd' or v_amount <> p.price_cents or v_amount <> l.expected_amount_minor then raise exception 'BINDING: paid % but the pack costs %', v_amount, p.price_cents; end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(p.business_id) then raise exception 'BINDING: customer is not this business''s'; end if;
  if p.status = 'granted' then return 'applied'; end if;   -- already granted
  if p.status <> 'pending' then raise exception 'BINDING: purchase is %', p.status; end if;
  select * into per from public.billing_periods where id = p.period_id;
  update public.pack_purchases set status = 'granted', settled_at = least(coalesce(e.event_created_at, now()), now()) where id = p.id;
  insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
  values (p.business_id, p.period_id, p.resource, 'pack', p.id, p.quantity, (p.purchased_at + interval '90 days') /* P9 */);
  insert into public.payments (business_id, subscription_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
  values (p.business_id, (select id from public.subscriptions where business_id = p.business_id), public.zella_minor_to_amount(v_amount, 'usd'), v_amount, 'usd', 'succeeded', 'stripe', o ->> 'id', now(),
          jsonb_build_object('kind', 'pack', 'purchase_id', p.id, 'bound', true))
  on conflict (provider, external_payment_id) where external_payment_id is not null do nothing;
  perform public.zella_ledger_post(p.business_id, 'payment:' || (o ->> 'id'), jsonb_build_array(jsonb_build_object('account', 'cash', 'amount', v_amount), jsonb_build_object('account', 'revenue', 'amount', -v_amount)));
  perform public.zella_notify_owners(p.business_id, 'pack_added', 'Pack added', p.quantity || ' ' || p.resource || ' added, available until ' || public.zella_when_words((p.purchased_at + interval '90 days') /* P9 */, public.zella_subject_time_zone(p.business_id, null)) || '.', 'info', 'settings');
  update public.billing_events set business_id = p.business_id where id = e.id;
  return 'applied';
end 
$$;

-- 23. the outbox hooks of the three commands
-- the subscription made: linked to the checkout (its renewals bind like any plan's), step 1 done
create or replace function public.zella_stripe_after_signup_subscription(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications;
begin
  select * into a from public.signup_applications where id = r.local_id for update;
  if a.id is null or coalesce(r.stripe_id, '') !~ '^sub_[A-Za-z0-9_]{1,250}$' then return; end if;
  perform public.zella_stripe_link_add(r.stripe_id, 'subscription', r.business_id, coalesce((r.response ->> 'livemode')::boolean, false), 'checkout', a.hold_checkout_id, null);
  update public.subscriptions set external_subscription_id = r.stripe_id, provider = 'stripe', updated_at = now()
   where business_id = r.business_id and (external_subscription_id is null or external_subscription_id = r.stripe_id);
  update public.billing_checkouts set stripe_subscription_id = r.stripe_id, updated_at = now() where id = a.hold_checkout_id and stripe_subscription_id is null;
  perform public.zella_signup_job_step(a.id, 'payment', 'done');
  update public.billing_events set next_attempt_at = now()
   where pipeline = 'stripe_v2' and status = 'received' and ordering_key = r.stripe_id and error like 'WAITING:%';
  perform public.zella_signup_audit(a, 'subscription_created', jsonb_build_object('first_renewal_at', a.first_renewal_at));
end $$;

create or replace function public.zella_stripe_failed_signup_subscription(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_signup_job_step(r.local_id, 'payment', 'failed');
  perform public.zella_platform_alert('signup_subscription_failed', 'A signup was charged but its subscription could not be made',
    'Stripe, the payment service, refused it. Provisioning waits until it is made.', 'urgent', r.business_id, 'signup_subscription:' || r.local_id, '{}'::jsonb);
end $$;

-- the capture refused for good (the hold lapsed or was cancelled): the approval is kept, the owner pays again
create or replace function public.zella_stripe_failed_signup_capture(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications;
begin
  select * into a from public.signup_applications where id = r.local_id for update;
  if a.id is null or a.hold_captured_at is not null or a.hold_released_at is not null then return; end if;
  update public.signup_applications set hold_released_at = now(), hold_release_reason = 'hold_lapsed', status = 'hold_released', updated_at = now()
   where id = a.id returning * into a;
  update public.billing_checkouts set status = 'expired', updated_at = now() where id = a.hold_checkout_id and status = 'completed';
  perform public.zella_signup_job_step(a.id, 'payment', 'failed');
  perform public.zella_signup_hold_notice(a.id, 'Y5');
  perform public.zella_signup_audit(a, 'hold_released', jsonb_build_object('reason', 'hold_lapsed'));
end $$;

create or replace function public.zella_stripe_failed_signup_release(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_platform_alert('signup_release_failed', 'A signup card hold could not be released',
    'Release it in Stripe, the payment service, by hand.', 'urgent', r.business_id, 'signup_release:' || r.local_id, '{}'::jsonb);
end $$;

-- 24. automatic approval at Submit (D-340, §10.21.15): every rule checked again here, in this transaction; behind
-- signup_auto_approve_live. Answers whether it approved and, if not, the reasons in words for the reviewer.
create or replace function public.zella_signup_auto_decide(p_app uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; v_rules jsonb := '[]'::jsonb; v_ok boolean; v_default text; v_job uuid;
  v_name text; v_email text; v_text text; v_subject text;
begin
  select * into a from public.signup_applications where id = p_app for update;
  if a.id is null or a.status <> 'submitted' then return jsonb_build_object('approved', false, 'reasons', '[]'::jsonb); end if;
  select * into b from public.businesses where id = a.business_id;
  v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
  v_rules := jsonb_build_array(
    jsonb_build_object('rule', 'switch', 'ok', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'signup_auto_approve_live'), false),
      'words', 'Automatic approval is off'),
    jsonb_build_object('rule', 'no_match', 'ok', coalesce(jsonb_array_length(case when jsonb_typeof(a.risk_flags -> 'matches') = 'array' then a.risk_flags -> 'matches' end), 0) = 0
        and not coalesce((a.risk_flags ->> 'strong')::boolean, false),
      'words', 'It looks like another business: ' || coalesce(nullif(array_to_string(array(select jsonb_array_elements_text(public.zella_signup_risk_words(a.risk_flags))), '; '), ''), 'a match')),
    jsonb_build_object('rule', 'no_other_roles', 'ok', coalesce(jsonb_array_length(case when jsonb_typeof(a.risk_flags -> 'existing_owner_of') = 'array' then a.risk_flags -> 'existing_owner_of' end), 0) = 0
        and coalesce(jsonb_array_length(case when jsonb_typeof(a.risk_flags -> 'staff_at') = 'array' then a.risk_flags -> 'staff_at' end), 0) = 0,
      'words', 'This person already owns or works at another business'),
    jsonb_build_object('rule', 'industry_open', 'ok', exists (select 1 from public.industries i where i.id = b.industry_id and i.is_active
        and i.launch_state = 'launched' and not coalesce(i.regulated, false)),
      'words', 'The industry needs our team'),
    jsonb_build_object('rule', 'id_uploaded', 'ok', exists (select 1 from public.business_verification_documents d where d.business_id = a.business_id
        and d.kind = 'owner_identity' and d.status not in ('replaced', 'rejected')),
      'words', 'No ID photo yet'),
    jsonb_build_object('rule', 'hold_good', 'ok', public.zella_signup_hold_state(a) in ('held', 'ending') and a.hold_deadline > now() + interval '24 hours'
        and a.hold_amount_minor is not distinct from (select k.first_amount_minor from public.billing_checkouts k where k.id = a.hold_checkout_id)
        and exists (select 1 from public.signup_checkouts s join public.billing_payment_consents k on k.payment_kind = 'checkout' and k.payment_id = s.checkout_id
                     and k.consent_sha256 = s.consent_sha256 where s.checkout_id = a.hold_checkout_id),
      'words', 'The card hold isn''t valid for at least another day'),
    jsonb_build_object('rule', 'fraud_check', 'ok', a.hold_risk_level is not distinct from 'normal',
      'words', 'The payment service''s fraud check wasn''t normal'),
    jsonb_build_object('rule', 'us_card', 'ok', a.hold_card_country is not distinct from 'US',
      'words', 'The card isn''t from the United States'),
    jsonb_build_object('rule', 'first_submission', 'ok', a.submit_count = 1 and a.changes_requested is null,
      'words', 'Sent back after changes'),
    jsonb_build_object('rule', 'default_model', 'ok', v_default is not null,
      'words', 'No default AI model is set'));
  v_ok := not exists (select 1 from jsonb_array_elements(v_rules) r where not (r ->> 'ok')::boolean);
  update public.signup_applications set auto_check = jsonb_build_object('at', now(), 'approved', v_ok, 'rules', v_rules,
         'free_email', coalesce((a.risk_flags ->> 'free_email')::boolean, false)) where id = a.id returning * into a;
  if not v_ok then
    return jsonb_build_object('approved', false, 'reasons', (select coalesce(jsonb_agg(r ->> 'words' order by o), '[]'::jsonb)
      from jsonb_array_elements(v_rules) with ordinality t(r, o) where not (r ->> 'ok')::boolean and r ->> 'rule' <> 'switch'));
  end if;
  -- approved: the platform default AI model (ai_model null), no person behind it
  update public.signup_applications set status = 'approved', decision = 'approved', decision_source = 'auto', decision_reason = null,
         decided_at = now(), decided_by = null, updated_at = now() where id = a.id returning * into a;
  v_job := public.zella_signup_provision_start(a, null, null);
  select name into v_name from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;
  v_subject := 'Your Zella Voice signup is approved';
  v_text := 'Good news: Zella Voice approved ' || coalesce(v_name, 'your business') || '. We''re charging the amount we held on your card, then connecting your number and Ava. We''ll tell you when Ava is live.';
  insert into public.notifications (business_id, user_id, type, title, message, action_url, metadata)
  values (a.business_id, a.user_id, 'signup_decision', v_subject, v_text, '/signup/status', jsonb_build_object('application_id', a.id, 'decision', 'approved', 'automatic', true));
  if v_email is not null then
    perform public.zella_queue_platform_email(a.business_id, 'J1', 'email:J1:' || a.id, v_email, v_subject,
      '<p>' || replace(public.zella_signup_html(v_text), E'\n', '<br>') || '</p>', v_text, true, a.user_id, '{}');
  end if;
  perform public.zella_resolve_platform_alerts('signup_submitted', a.business_id, a.id::text, 'approved');
  perform public.zella_platform_alert('signup_auto_approved', 'A signup was approved automatically',
    coalesce(v_name, 'A business') || ' was approved automatically. Check its ID photo.', 'info', a.business_id, 'signup_auto:' || a.id,
    jsonb_build_object('application_id', a.id));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (a.business_id, null, 'signup.auto_approved', 'signup_application', a.id, jsonb_build_object('status', 'submitted'),
          jsonb_build_object('status', 'approved', 'rules', v_rules, 'job_id', v_job, 'ai_model_default', true));
  return jsonb_build_object('approved', true, 'reasons', '[]'::jsonb, 'job_id', v_job);
end $$;

-- 25. Submit (replaced): the seven Teach Ava cards and a valid hold too; then the automatic approval check
create or replace function public.zella_signup_submit() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v jsonb; v_missing text[] := '{}'; v_name text; v_auto jsonb;
begin
  a := public.zella_signup_checklist_gate('submit');
  v := public.zella_signup_checklist_items(a);
  if (v #>> '{id,state}') not in ('in_review', 'done') then v_missing := v_missing || 'id'::text; end if;
  if (v #>> '{phone,state}') <> 'done' then v_missing := v_missing || 'phone'::text; end if;
  if (v #>> '{notifications,state}') <> 'done' then v_missing := v_missing || 'notifications'::text; end if;
  if (v #>> '{teach,state}') <> 'done' then v_missing := v_missing || 'teach'::text; end if;
  if (v #>> '{hold,state}') not in ('held', 'ending', 'paid') then v_missing := v_missing || 'hold'::text; end if;
  if cardinality(v_missing) > 0 then raise exception 'CHECKLIST_INCOMPLETE: %', array_to_string(v_missing, ','); end if;
  update public.signup_applications set status = 'submitted', submitted_at = now(), submit_count = submit_count + 1, updated_at = now()
   where id = a.id returning * into a;
  select name into v_name from public.businesses where id = a.business_id;
  perform public.zella_platform_alert('signup_submitted', 'A new signup is ready for review',
    coalesce(v_name, 'A business') || ' finished its checklist. Review it in New signups.', 'warning',
    a.business_id, a.id::text, jsonb_build_object('application_id', a.id, 'test_call', v #>> '{test_call,state}'));
  perform public.zella_signup_audit(a, 'submitted', jsonb_build_object('test_call', v #>> '{test_call,state}', 'submit_count', a.submit_count));
  v_auto := public.zella_signup_auto_decide(a.id);
  if (v_auto ->> 'approved')::boolean then
    return jsonb_build_object('status', 'approved', 'automatic', true);
  end if;
  return jsonb_build_object('status', 'submitted', 'review_minutes', 10);
end $$;

-- 26. the admin's queue row and review (replaced): the hold's deadline, "Approved automatically", "ID to check"
create or replace function public.zella_admin_signup_row(a public.signup_applications) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', a.id, 'business_id', a.business_id, 'business_name', b.name, 'industry', i.name,
    'plan', jsonb_build_object('tier', a.draft #>> '{plan,tier}', 'interval', a.draft #>> '{plan,interval}'),
    'submitted_at', a.submitted_at, 'status', a.status, 'decided_at', a.decided_at,
    'waiting_minutes', case when a.status = 'submitted' then floor(extract(epoch from now() - a.submitted_at) / 60)::int end,
    'risk', public.zella_signup_risk_words(a.risk_flags), 'strong', coalesce((a.risk_flags ->> 'strong')::boolean, false),
    'email_masked', public.zella_signup_mask_email(u.email),
    'phone_masked', case when b.phone is not null and length(regexp_replace(b.phone, '\D', '', 'g')) >= 4
                         then '•••' || right(regexp_replace(b.phone, '\D', '', 'g'), 4) end,
    'hold', case when a.hold_payment_intent is not null then jsonb_build_object('state', public.zella_signup_hold_state(a),
      'deadline', a.hold_deadline, 'hours_left', case when public.zella_signup_hold_state(a) in ('held', 'ending')
        then greatest(0, floor(extract(epoch from a.hold_deadline - now()) / 3600))::int end) end,
    'automatic', a.decision_source = 'auto',
    'id_to_check', a.decision_source = 'auto' and not exists (select 1 from public.business_verification_documents d
      where d.business_id = a.business_id and d.kind = 'owner_identity' and d.status = 'verified'))
    from (select 1) one
    left join public.businesses b on b.id = a.business_id
    left join public.industries i on i.id = b.industry_id
    left join auth.users u on u.id = a.user_id
$$;

create or replace function public.zella_admin_signup_get(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare a public.signup_applications; b public.businesses; d record; q jsonb; v_paid bigint; v_paid_at timestamptz; j public.signup_provision_jobs;
        v_default text; v_email text; v_card text;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  select * into a from public.signup_applications where id = p_id;
  if a.id is null or a.submitted_at is null then raise exception 'NOT_FOUND'; end if;   -- only sign-ups sent for review
  select * into b from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;
  select id, status, kind, mime_type, created_at, review_note into d from public.business_verification_documents
   where business_id = a.business_id and kind = 'owner_identity' and status <> 'replaced' order by created_at desc limit 1;
  select x.quote into q from public.signup_checkouts x join public.billing_checkouts k on k.id = x.checkout_id
   where x.application_id = a.id and k.status in ('paid', 'completed') order by k.created_at desc limit 1;
  select sum(amount_minor), max(paid_at) into v_paid, v_paid_at from public.payments
   where business_id = a.business_id and provider = 'stripe' and status = 'succeeded';
  select payment_method into v_card from public.payments
   where business_id = a.business_id and provider = 'stripe' and status = 'succeeded' order by paid_at desc nulls last limit 1;
  select * into j from public.signup_provision_jobs where application_id = a.id;
  v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
  return jsonb_build_object(
    'row', public.zella_admin_signup_row(a),
    'business', jsonb_build_object('name', b.name, 'website', b.website, 'timezone', b.timezone,
      'address', nullif(concat_ws(', ', b.address_line_1, b.city, nullif(concat_ws(' ', b.state, b.postal_code), '')), ''),
      'locations', a.draft ->> 'locations'),
    'owner', jsonb_build_object('email_masked', public.zella_signup_mask_email(v_email),
      'consents', (select coalesce(jsonb_object_agg(key, value -> 'at'), '{}'::jsonb) from jsonb_each(coalesce(a.consents, '{}'::jsonb)))),
    'receptionist', jsonb_build_object('name', a.draft #>> '{voice,receptionist_name}', 'voice', a.draft #>> '{voice,name}',
      'languages', a.draft #> '{voice,languages}', 'greeting', a.draft #>> '{voice,greeting}'),
    'teach', (select coalesce(jsonb_object_agg(key, jsonb_build_object('confirmed', coalesce((value ->> 'confirmed')::boolean, false),
        'items', case when jsonb_typeof(value #> '{content,items}') = 'array' then jsonb_array_length(value #> '{content,items}') end,
        'content', value -> 'content')), '{}'::jsonb) from jsonb_each(coalesce(a.draft -> 'teach', '{}'::jsonb))),
    'plan', jsonb_build_object('tier', coalesce(q ->> 'tier', a.draft #>> '{plan,tier}'), 'interval', coalesce(q ->> 'interval', a.draft #>> '{plan,interval}'),
      'plan_minor', q -> 'plan_minor', 'setup_minor', q -> 'setup_minor', 'addons', coalesce(q -> 'addons', '[]'::jsonb),
      'total_minor', q -> 'total_minor', 'currency', coalesce(q ->> 'currency', 'usd')),
    'payment', jsonb_build_object('paid_minor', coalesce(v_paid, 0), 'paid_at', v_paid_at,
      'card_last4', case when v_card ~ '[0-9]{4}$' then right(v_card, 4) end,
      'autopay_agreed_at', (select x.agreed_at from public.signup_checkouts x where x.application_id = a.id and x.agreed_at is not null order by x.agreed_at desc limit 1),
      -- D-340: the card hold (charged only at approval)
      'hold', case when a.hold_payment_intent is not null then jsonb_build_object('state', public.zella_signup_hold_state(a),
        'amount_minor', a.hold_amount_minor, 'held_at', a.held_at, 'deadline', a.hold_deadline, 'captured_at', a.hold_captured_at,
        'released_at', a.hold_released_at, 'released_reason', a.hold_release_reason,
        'fraud_check', case a.hold_risk_level when 'normal' then 'Normal' when 'elevated' then 'Elevated' when 'highest' then 'Highest' end,
        'card_us', a.hold_card_country = 'US') end),
    'id_document', case when d.id is not null then jsonb_build_object('id', d.id, 'status', d.status, 'mime_type', d.mime_type,
      'uploaded_at', d.created_at, 'note', d.review_note) end,
    'phone', jsonb_build_object('choice', a.phone_choice, 'area_code', a.reserved_area_code,
      'number_masked', case when a.forward_number_e164 is not null then '•••' || right(a.forward_number_e164, 4) end,
      'carrier', a.forward_carrier),
    'test_call', jsonb_build_object('state', coalesce(a.draft #>> '{checklist,test_call,state}', 'todo'), 'at', a.test_call_at),
    'risk', public.zella_signup_risk_words(a.risk_flags),
    'decision', case when a.decision is not null then jsonb_build_object('decision', a.decision, 'reason', a.decision_reason,
      'changes', a.changes_requested, 'decided_at', a.decided_at, 'by_me', a.decided_by = auth.uid(), 'automatic', a.decision_source = 'auto') end,
    -- the automatic approval check's result in words (what made it wait for a person), and a free email address as a note
    'auto_check', case when a.auto_check is not null then jsonb_build_object('approved', (a.auto_check ->> 'approved')::boolean,
      'reasons', (select coalesce(jsonb_agg(r ->> 'words' order by o), '[]'::jsonb) from jsonb_array_elements(coalesce(a.auto_check -> 'rules', '[]'::jsonb))
                    with ordinality t(r, o) where not (r ->> 'ok')::boolean and r ->> 'rule' <> 'switch'),
      'switch_off', exists (select 1 from jsonb_array_elements(coalesce(a.auto_check -> 'rules', '[]'::jsonb)) r where r ->> 'rule' = 'switch' and not (r ->> 'ok')::boolean),
      'free_email', coalesce((a.auto_check ->> 'free_email')::boolean, false)) end,
    'refund', public.zella_signup_refund_state(a.id),
    'job', case when j.id is not null then jsonb_build_object('id', j.id, 'status', j.status, 'steps', j.steps,
      'ai_model', j.ai_model, 'ai_model_default', j.ai_model is null, 'created_at', j.created_at) end,
    'can_decide', coalesce(public.zella_platform_is_approver(auth.uid()), false),
    'reasons', public.zella_signup_reasons(),
    -- the photo opens through the Verification desk's document_view, which needs businesses.manage
    'can_open_id', coalesce(public.zella_admin_can('businesses.manage'), false),
    'models', jsonb_build_object('default', v_default,
      'choices', coalesce((select jsonb_agg(jsonb_build_object('value', c.value, 'is_default', c.value is not distinct from v_default,
          'eval_state', coalesce((select case when e.passed then 'passed' else 'failed' end from public.ai_model_eval_runs e
                                   where e.setting_key = c.setting_key and e.value = c.value order by e.seq desc limit 1), 'none'),
          'eval_at', (select max(e.recorded_at) from public.ai_model_eval_runs e where e.setting_key = c.setting_key and e.value = c.value))
        order by c.added_at, c.value) from public.ai_model_choices c where c.setting_key = 'voice_llm_model'), '[]'::jsonb)));
end 
$$;

create or replace function public.zella_admin_signup_decide(p_id uuid, p_decision text, p_reason text, p_changes jsonb, p_ai_model text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); a public.signup_applications; v_before text; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
        v_model text := nullif(btrim(coalesce(p_ai_model, '')), ''); v_default text; v_items jsonb; v_job uuid; v_name text; v_email text;
        p record; s record; r public.billing_refunds; v_free bigint; v_refunds int := 0; v_total bigint := 0; v_words text;
        v_subject text; v_text text; v_html text; v_code text; v_key text; v_pick jsonb; v_codes jsonb;
begin
  if v_actor is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not coalesce(public.zella_platform_is_approver(v_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  if not public.zella_signup_fresh_code() then raise exception 'FRESH_CODE_REQUIRED'; end if;
  if p_decision is null or p_decision not in ('approve', 'changes_requested', 'decline') then raise exception 'INVALID_INPUT'; end if;
  select * into a from public.signup_applications where id = p_id for update;
  if a.id is null or a.submitted_at is null then raise exception 'NOT_FOUND'; end if;
  -- the same decision again (a second click, a second tab): nothing changes, nothing is sent or refunded twice
  if (p_decision = 'approve' and a.status in ('approved', 'live'))
     or (p_decision = 'decline' and a.status in ('declined', 'refunded'))
     or (p_decision = 'changes_requested' and a.status = 'changes_requested') then
    return jsonb_build_object('status', a.status, 'decision', a.decision, 'changed', false, 'refund', public.zella_signup_refund_state(a.id));
  end if;
  if a.status in ('approved', 'live', 'declined', 'refunded') then raise exception 'ALREADY_DECIDED'; end if;
  if a.status = 'changes_requested' and p_decision <> 'decline' then raise exception 'WAITING_FOR_CHANGES'; end if;
  if a.status not in ('submitted', 'changes_requested') then raise exception 'NOT_SUBMITTED'; end if;
  -- D-340: a held sign-up is approved only while its hold can still be charged
  if p_decision = 'approve' and a.hold_payment_intent is not null and public.zella_signup_hold_state(a) not in ('held', 'ending') then
    raise exception 'HOLD_RELEASED';
  end if;
  v_before := a.status;
  select name into v_name from public.businesses where id = a.business_id;
  select email into v_email from auth.users where id = a.user_id;

  if p_decision = 'approve' then
    if v_model is null then raise exception 'MODEL_REQUIRED'; end if;
    v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
    if v_model = 'default' then
      if v_default is null then raise exception 'MODEL_REQUIRED'; end if;   -- no platform default to fall back on
      v_model := null;
    else
      if not exists (select 1 from public.ai_model_choices where setting_key = 'voice_llm_model' and value = v_model) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
      if not coalesce((select e.passed from public.ai_model_eval_runs e where e.setting_key = 'voice_llm_model' and e.value = v_model
                        order by e.seq desc limit 1), false) then raise exception 'NEEDS_PASSING_EVAL'; end if;
    end if;
    if v_reason is not null and length(v_reason) > 1000 then raise exception 'REASON_TOO_LONG'; end if;
    if v_model is not null then
      insert into public.business_ai_models (business_id, model, reason, set_by, set_at)
      values (a.business_id, v_model, 'Chosen at signup approval', v_actor, now())
      on conflict (business_id) do update set model = excluded.model, reason = excluded.reason, set_by = excluded.set_by, set_at = excluded.set_at;
      perform public.zella_actor_audit(v_actor, 'business.ai_model_set', 'business', a.business_id, a.business_id,
        '{}'::jsonb, jsonb_build_object('model', v_model, 'reason', 'Chosen at signup approval'));
    end if;
    update public.signup_applications set status = 'approved', decision = 'approved', decision_reason = v_reason, decision_source = 'person',
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    -- one job; with a hold, step 1 is its capture (D-340)
    v_job := public.zella_signup_provision_start(a, v_model, v_actor);
    v_code := 'J1'; v_key := 'email:J1:' || a.id;
    v_subject := 'Your Zella Voice signup is approved';
    v_text := 'Good news: Zella Voice approved ' || coalesce(v_name, 'your business') || '. Ava is getting ready: we''re connecting your number and Ava now. We''ll tell you when Ava is live.';
  elsif p_decision = 'changes_requested' then
    -- picked from the server's list (D-338): codes only, each once, at least one; the note is optional
    if p_changes is null or jsonb_typeof(p_changes) <> 'array' or jsonb_array_length(p_changes) = 0 then raise exception 'CHANGES_REQUIRED'; end if;
    if exists (select 1 from jsonb_array_elements(p_changes) x where jsonb_typeof(x) <> 'string'
                  or not exists (select 1 from jsonb_array_elements(public.zella_signup_reasons() -> 'changes') c where c ->> 'code' = x #>> '{}'))
       or (select count(*) from jsonb_array_elements_text(p_changes)) <> (select count(distinct x) from jsonb_array_elements_text(p_changes) x) then
      raise exception 'INVALID_INPUT';
    end if;
    if v_reason is not null and length(v_reason) > 500 then raise exception 'NOTE_TOO_LONG'; end if;
    v_codes := p_changes;
    v_items := (select jsonb_agg(c order by o) from jsonb_array_elements(public.zella_signup_reasons() -> 'changes') with ordinality t(c, o)
                 where p_changes ? (c ->> 'code'));
    update public.signup_applications set status = 'changes_requested', decision = 'changes_requested', decision_reason = v_reason,
           changes_requested = jsonb_strip_nulls(jsonb_build_object('items', v_items, 'note', v_reason, 'message', v_reason, 'at', now())),
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    select string_agg('- ' || (x ->> 'words'), E'\n' order by o) into v_words from jsonb_array_elements(v_items) with ordinality t(x, o);
    v_code := 'J2'; v_key := 'email:J2:' || a.id || ':' || floor(extract(epoch from a.decided_at))::bigint;
    v_subject := 'Zella Voice needs a few changes';
    v_text := 'Zella Voice looked over ' || coalesce(v_name, 'your business') || E' and needs a few changes:\n' || v_words
      || coalesce(E'\n\n' || v_reason, '') || E'\n\nSign in to fix them, then send your signup back for review.';
  else
    -- one reason picked from the server's list (D-338); the note is optional, required for "other"
    select c into v_pick from jsonb_array_elements(public.zella_signup_reasons() -> 'decline') c
     where p_changes is not null and jsonb_typeof(p_changes) = 'object' and c ->> 'code' = p_changes ->> 'reason';
    if v_pick is null then raise exception 'REASON_REQUIRED'; end if;
    if v_reason is not null and length(v_reason) > 500 then raise exception 'NOTE_TOO_LONG'; end if;
    if (v_pick ->> 'note_required')::boolean and (v_reason is null or length(v_reason) < 10) then raise exception 'NOTE_REQUIRED'; end if;
    v_codes := jsonb_build_object('reason', v_pick ->> 'code');
    -- what the business reads: the reason's words, then the note ("Other" shows the note alone)
    v_reason := case when v_pick ->> 'code' = 'other' then v_reason else (v_pick ->> 'words') || coalesce(E'\n\n' || v_reason, '') end;
    update public.signup_applications set status = 'declined', decision = 'declined', decision_reason = v_reason, decision_source = 'person',
           decided_at = now(), decided_by = v_actor, updated_at = now() where id = a.id returning * into a;
    -- D-340: a held sign-up was never charged: the hold is released, nothing is refunded
    if a.hold_payment_intent is not null and a.hold_captured_at is null then
      perform public.zella_signup_hold_release(a.id, 'decline');
    end if;
    -- before the hold (a sign-up paid in full): the full refund: every payment of the sign-up, what it still has free, one refund per payment (its own key)
    for p in select * from public.payments
              where business_id = a.business_id and provider = 'stripe' and status = 'succeeded'
                and external_payment_id is not null and coalesce(amount_minor, 0) > 0 order by created_at for update loop
      v_free := p.amount_minor - public.zella_refund_reserved(p.id);
      continue when v_free <= 0;
      r := null;
      insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason, idempotency_key,
                                          requested_by, decided_by, decision_reason, decided_at)
      values (a.business_id, p.id, 'error', v_free, 'sending', 'Signup declined', 'signup_decline:' || p.id,
              v_actor, v_actor, left(v_reason, 500), now())
      on conflict (business_id, idempotency_key) do nothing returning * into r;
      continue when r.id is null;
      perform public.zella_billing_outbox_add(r.business_id, 'refund', 'refund:' || r.id, 'POST', '/v1/refunds',
        jsonb_build_object('payment_intent', p.external_payment_id, 'amount', r.amount_minor,
          'metadata', jsonb_build_object('refund_id', r.id, 'business_id', r.business_id)), 'refund', r.id);
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (r.business_id, v_actor, 'billing.refund_approved', 'billing_refund', r.id, jsonb_build_object('status', 'requested'),
              jsonb_build_object('status', r.status, 'amount_minor', r.amount_minor, 'reason', 'Signup declined'));
      v_refunds := v_refunds + 1; v_total := v_total + r.amount_minor;
    end loop;
    -- the subscription ends at once (nothing more is charged)
    for s in select * from public.subscriptions where business_id = a.business_id and provider = 'stripe'
              and external_subscription_id is not null and status not in ('cancelled', 'expired') for update loop
      perform public.zella_billing_outbox_add(a.business_id, 'cancel', 'signup_decline:' || s.id, 'DELETE',
        '/v1/subscriptions/' || s.external_subscription_id, '{}'::jsonb, 'subscription', s.id);
    end loop;
    -- nothing left to refund (earlier refunds already cover every payment, #928 review): settled here, as the trigger would
    update public.signup_applications sa set status = 'refunded', updated_at = now()
     where sa.business_id = a.business_id and sa.status = 'declined'
       and exists (select 1 from public.payments py where py.business_id = a.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                     and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0)
       and not exists (select 1 from public.payments py where py.business_id = a.business_id and py.provider = 'stripe' and py.status = 'succeeded'
                         and py.external_payment_id is not null and coalesce(py.amount_minor, 0) > 0
                         and (select coalesce(sum(rx.amount_minor), 0) from public.billing_refunds rx
                               where rx.payment_id = py.id and rx.status = 'processed') < py.amount_minor)
       and not exists (select 1 from public.billing_refunds rx where rx.business_id = a.business_id
                         and rx.idempotency_key like 'signup_decline:%' and rx.status not in ('processed', 'failed', 'rejected'));
    select * into a from public.signup_applications where id = a.id;
    v_total := coalesce((select sum(x.amount_minor) from public.billing_refunds x where x.business_id = a.business_id
                          and x.idempotency_key like 'signup_decline:%'), 0);
    v_code := case when a.hold_payment_intent is not null and a.hold_captured_at is null then 'Y4' else 'J3' end;
    v_key := 'email:' || v_code || ':' || a.id;
    v_subject := 'About your Zella Voice signup';
    v_text := 'Zella Voice couldn''t approve ' || coalesce(v_name, 'your business') || E'.\n\n' || v_reason
      || case when v_total > 0 then E'\n\nWe started a full refund of $' || to_char(v_total / 100.0, 'FM999,999,990.00')
           || ', the setup fee included. It usually shows on your card in 5 to 10 business days.'
           when v_code = 'Y4' then E'\n\nWe released the hold on your card. You weren''t charged.'
           when (public.zella_signup_refund_state(a.id) ->> 'amount_minor')::bigint > 0
           then case when a.status = 'refunded' then E'\n\nYour payments were already refunded in full, so nothing more is charged or refunded.'
                     else E'\n\nYour payments are already being refunded in full, so nothing more is charged.' end else '' end;
  end if;

  -- the applicant: in the app and by email (recorded; sent only while email_live is on)
  insert into public.notifications (business_id, user_id, type, title, message, action_url, metadata)
  values (a.business_id, a.user_id, 'signup_decision', v_subject, left(v_text, 1000), '/signup/status',
          jsonb_build_object('application_id', a.id, 'decision', a.decision));
  if v_email is not null then
    v_html := '<p>' || replace(public.zella_signup_html(v_text), E'\n', '<br>') || '</p>';
    perform public.zella_queue_platform_email(a.business_id, v_code, v_key, v_email, v_subject, v_html, v_text, true, a.user_id, '{}');
  end if;
  perform public.zella_resolve_platform_alerts('signup_submitted', a.business_id, a.id::text, a.decision);
  perform public.zella_actor_audit(v_actor, 'signup.' || a.decision, 'signup_application', a.id, a.business_id,
    jsonb_build_object('status', v_before),
    jsonb_strip_nulls(jsonb_build_object('status', a.status, 'reason', a.decision_reason, 'codes', v_codes, 'ai_model', v_model,
      'ai_model_default', case when p_decision = 'approve' then v_model is null end, 'job_id', v_job,
      'refunds', case when p_decision = 'decline' then v_refunds end, 'refund_minor', case when p_decision = 'decline' then v_total end,
      'hold_release', case when p_decision = 'decline' and v_code = 'Y4' then true end,
      'fresh_code', true)));
  return jsonb_build_object('status', a.status, 'decision', a.decision, 'changed', true, 'job_id', v_job,
    'refund', public.zella_signup_refund_state(a.id));
end 
$$;

-- 27. the hold timeout job (pg_cron, every 15 minutes): in batches of 100, each application on its own row (skip
-- locked), each action once (the markers on the application). Day 4 (48 hours before the deadline), not submitted:
-- remind the applicant. Day 5 (24 hours before), submitted or changes asked, nobody decided: alert the Zella Voice
-- owners. The deadline, not approved: release (review_timeout). Approved holds are never released here.
create or replace function public.zella_signup_hold_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.signup_applications; v_name text; n_remind int := 0; n_alert int := 0; n_release int := 0;
begin
  for a in select * from public.signup_applications
            where hold_payment_intent is not null and hold_captured_at is null and hold_released_at is null and hold_release_queued_at is null
              and status in ('held', 'checklist_done', 'submitted', 'changes_requested')
              and hold_deadline <= now() + interval '48 hours'
            order by hold_deadline limit 100 for update skip locked loop
    if a.hold_deadline <= now() then
      perform public.zella_signup_hold_release(a.id, 'review_timeout');
      n_release := n_release + 1;
    elsif a.status in ('submitted', 'changes_requested') then
      if a.hold_alerted_at is null and a.hold_deadline <= now() + interval '24 hours' then
        select name into v_name from public.businesses where id = a.business_id;
        perform public.zella_platform_alert('signup_hold_ending', 'A signup''s card hold ends soon',
          coalesce(v_name, 'A business') || ': decide before ' || public.zella_when_words(a.hold_deadline, 'America/New_York', true)
            || ' or the hold is released.', 'urgent', a.business_id, a.id::text, jsonb_build_object('application_id', a.id, 'deadline', a.hold_deadline));
        update public.signup_applications set hold_alerted_at = now() where id = a.id;
        n_alert := n_alert + 1;
      end if;
    elsif a.hold_reminded_at is null then
      perform public.zella_signup_hold_notice(a.id, 'Y2');
      update public.signup_applications set hold_reminded_at = now() where id = a.id;
      n_remind := n_remind + 1;
    end if;
  end loop;
  return jsonb_build_object('reminded', n_remind, 'alerted', n_alert, 'released', n_release);
end $$;

-- 28. the job, scheduled when pg_cron is there (recorded, so the rollback removes only what this file made)
do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_signup_hold_sweep') then
    v_id := cron.schedule('zella_signup_hold_sweep', '*/15 * * * *', 'select public.zella_signup_hold_sweep()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_signup_hold', 'created: cron zella_signup_hold_sweep', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

-- grants: the applicant's functions keep theirs; everything new is server only
do $$
declare f text;
begin
  foreach f in array array['zella_signup_hold_state(public.signup_applications)', 'zella_signup_hold_notice(uuid,text)',
      'zella_signup_hold_deadline(timestamp with time zone,timestamp with time zone)', 'zella_signup_hold_release(uuid,text)',
      'zella_signup_hold_link(jsonb,boolean)', 'zella_signup_hold_session_completed(public.billing_events,jsonb,public.billing_stripe_links)',
      'zella_signup_hold_recorded(public.billing_events,jsonb,public.billing_stripe_links)', 'zella_signup_provision_start(public.signup_applications,text,uuid)',
      'zella_signup_job_step(uuid,text,text)', 'zella_stripe_grant_signup_capture(public.billing_events,jsonb,public.billing_stripe_links)',
      'zella_signup_hold_canceled(public.billing_events,jsonb,public.billing_stripe_links)',
      'zella_stripe_on_payment_intent_amount_capturable_updated(public.billing_events,jsonb)', 'zella_stripe_on_payment_intent_canceled(public.billing_events,jsonb)',
      'zella_stripe_after_signup_subscription(public.billing_outbox)', 'zella_stripe_failed_signup_subscription(public.billing_outbox)',
      'zella_stripe_failed_signup_capture(public.billing_outbox)', 'zella_stripe_failed_signup_release(public.billing_outbox)',
      'zella_signup_auto_decide(uuid)', 'zella_signup_hold_sweep()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- after: every function is this file's version (a concurrent change can't slip in)
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_hold_state(public.signup_applications)": "56ee115e4411cd1300336c75441d5fd2",
    "public.zella_signup_hold_notice(uuid,text)": "3805011637a27a6c27fb908172f03f01",
    "public.zella_signup_hold_deadline(timestamp with time zone,timestamp with time zone)": "a2f88d0b4d2132d0e5f0e59f349e73b9",
    "public.zella_signup_hold_release(uuid,text)": "ea623bfbe068fcdd131bd97e257ffd95",
    "public.zella_signup_hold_link(jsonb,boolean)": "0c79c98ac880dcfd666bad26cc3fa841",
    "public.zella_signup_hold_session_completed(public.billing_events,jsonb,public.billing_stripe_links)": "31a33feb9e7763ba16d97d1943eb2072",
    "public.zella_signup_hold_recorded(public.billing_events,jsonb,public.billing_stripe_links)": "52d2942a70f1b6cd02f5c1784c2b8070",
    "public.zella_signup_provision_start(public.signup_applications,text,uuid)": "1877b936726485ad8d2a2d45808d277c",
    "public.zella_signup_job_step(uuid,text,text)": "3831b21b6dd74adc585b554d1d913428",
    "public.zella_stripe_grant_signup_capture(public.billing_events,jsonb,public.billing_stripe_links)": "ff1def611d212df1c840b121bef6428b",
    "public.zella_signup_hold_canceled(public.billing_events,jsonb,public.billing_stripe_links)": "3a4096fd7962b63eb2ae773f307c086f",
    "public.zella_stripe_on_payment_intent_amount_capturable_updated(public.billing_events,jsonb)": "a8f61b672bf5d589bb46fbdc1aeebc89",
    "public.zella_stripe_on_payment_intent_canceled(public.billing_events,jsonb)": "0caa3ccfc587f0dcaa74aff351c7ea08",
    "public.zella_stripe_after_signup_subscription(public.billing_outbox)": "9d1fb05420fdc2de62bd370fb73af514",
    "public.zella_stripe_failed_signup_subscription(public.billing_outbox)": "9c9e695a82774e02e76c867ecaca61aa",
    "public.zella_stripe_failed_signup_capture(public.billing_outbox)": "698f66760ec1fba7cfee924d4ef8d071",
    "public.zella_stripe_failed_signup_release(public.billing_outbox)": "05df37f729fffb8222490515b867fd83",
    "public.zella_signup_auto_decide(uuid)": "fbad8cd8d2816472c4b90dfdcc38e448",
    "public.zella_signup_hold_sweep()": "2de0d4da5f74ed2a3b1a103639788cce"
  }';
  replaced constant jsonb := '{
    "public.zella_stripe_event_types()": ["1a4b6e49cbb33ef2925eb62e9405d29f", "4759b128a7ee61f1b9564baca806b3e6"],
    "public.zella_signup_rank(text)": ["b8a9b676927030c162fba29ca31da682", "66b26f50214f1dc8ddbbd38f35904b6c"],
    "public.zella_signup_open_states()": ["fd515162289a5897f85adb0e14a5265c", "2caf9695983f4ead6a5b40bb1c261ca6"],
    "public.zella_signup_gate(text,integer)": ["6961ee2f725ea82c55b91b5e02946598", "5db3963b17d4280b9e6f2073b94e200b"],
    "public.zella_signup_teach_save(text,jsonb,boolean)": ["3bf3d8a3c05be21d440c00110078afa6", "8122306fe4de648ce172893902980554"],
    "public.zella_signup_refund_promise()": ["b81436b240e24876743ac851f4d0e3c3", "58c5ffc4b374f2f0ebd20e1289f52ff4"],
    "public.zella_signup_checkout_preview()": ["93ba6d2311c1833494296a05c2b87b3d", "1d07acff2d458b119d94135f43b00b0c"],
    "public.zella_signup_checkout_start(text,bigint)": ["8f8ee346c15ecafcd6b0fd4069b06ecd", "cfe8950abcc727e0f7e904f6b5581322"],
    "public.zella_signup_checkout_agree(text,bigint)": ["cfebc7cf8c0fd46d5ce2ce481e1c56bc", "e8a32c6d6d3759a3928b22e07aa13e85"],
    "public.zella_signup_checkout_continue(uuid,boolean)": ["a5a01add7c11336234e4cf7d49009107", "7bafbc9d17c786d1b57f10967b77661a"],
    "public.zella_signup_checkout_status()": ["cdf204d1ebb7e3df325a9e1ebc3c45a6", "206e2cbb56b56a6bd5b0dac3ffe2aafc"],
    "public.zella_signup_checklist_gate(text)": ["12ae65f90bfbdac4cc18e35f2e065ffd", "77d4231aa8cbf0797b8ec3ffaa44fc69"],
    "public.zella_signup_checklist_items(public.signup_applications)": ["e7557dcaa71f93a3d4602a8d434617df", "f975c29bcd191cc36cb8304987538b0c"],
    "public.zella_signup_checklist_advance(uuid)": ["9945690a7df81b3ae6cb3fcc225155e8", "65590cc194e2a35da8af236aebc1a7f0"],
    "public.zella_signup_checklist_status()": ["539063eb78fdbeb76d20dfa0edc12f13", "34e375d148fa864632d91f58f4735e25"],
    "public.zella_signup_identity_document_add(uuid,uuid,text,text,text,text,integer)": ["f3c30c4cd2c2beeafcacaabd263c9f85", "67831cc0dc073c23a5550ed290e38cf1"],
    "public.zella_signup_submit()": ["19364814a1c23863e7eb34192d0d2e0b", "55415ada3dd5d45d53219c824fd858d0"],
    "public.zella_admin_signup_row(public.signup_applications)": ["53161c6eb2b1b38d6f1a36ef7e2573f1", "2138e2caa803041149ce79ae4887098f"],
    "public.zella_admin_signup_get(uuid)": ["87e50d47bbfd5b028ce9e99a872c970d", "9c40f8d5eae2ecdad59c86834ab7296c"],
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": ["893dd55539685aed1df4195811ebbcef", "6e7a201c3f14d728aa4ddfb51e084610"],
    "public.zella_stripe_on_checkout_session_completed(public.billing_events,jsonb)": ["02e0e712449f8c36e35777ba760ea618", "9cef2f7621648dacf457f107350083e2"],
    "public.zella_stripe_on_payment_intent_succeeded(public.billing_events,jsonb)": ["e23581f356b3bf09c0f116b2cee6b1f3", "0562735611ceb2fa2eeb08052ad0cdcf"]
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is null or md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key,
        case when to_regprocedure(f.key) is not null then md5(pg_get_functiondef(f.key::regprocedure)) end;
    end if;
  end loop;
  for f in select key, value from jsonb_each(replaced) loop
    if md5(pg_get_functiondef(f.key::regprocedure)) <> f.value ->> 1 then
      raise exception 'VERSION_MISMATCH: % did not end as this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;
commit;
