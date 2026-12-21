-- Zella Voice: undo sql/zella_signup_hold.sql exactly (D-340, the card hold): the 22 replaced functions come back from
-- zella_function_archive as they were, then this file's functions, its cron job, the switch signup_auto_approve_live
-- (only while off), the hold columns and the states held and hold_released go, and an automatic approval's empty
-- approver is no longer allowed. Refuses, changing nothing:
--   ROLLBACK_DRIFT   one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_IN_USE  self_signup_live or signup_auto_approve_live is on, or a sign-up holds or held a card, or was
--                    approved automatically (a person decides what happens to them first)
--   ROLLBACK_ARCHIVE a replaced function's archived definition is missing
-- Commands already queued in the billing outbox stay (it owns them). Read committed only, under the
-- zella_schema_change and zella_billing_chain locks. Safe to run twice.
-- Verify: tests/signup_hold/run.sh.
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
declare v_busy boolean;
begin
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'self_signup_live'), false) then
    raise exception 'ROLLBACK_IN_USE: self_signup_live is on; switch it off first';
  end if;
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'signup_auto_approve_live'), false) then
    raise exception 'ROLLBACK_IN_USE: signup_auto_approve_live is on; switch it off first';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications' and column_name = 'hold_payment_intent') then
    execute $q$select exists (select 1 from public.signup_applications where hold_payment_intent is not null or status in ('held', 'hold_released')
                                  or decision_source = 'auto')$q$ into v_busy;
    if v_busy then raise exception 'ROLLBACK_IN_USE: a sign-up holds or held a card, or was approved automatically; a person decides what happens to it first'; end if;
  end if;
  if exists (select 1 from public.signup_provision_jobs where approved_by is null) then
    raise exception 'ROLLBACK_IN_USE: a provisioning job has no approver (an automatic approval)';
  end if;
end $$;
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
    "public.zella_admin_signup_decide(uuid,text,text,jsonb,text)": ["706bab3c378ca3c1f3e84b2061500cef", "9f98db98ab187ea0efd779175a8b5b86"],
    "public.zella_stripe_on_checkout_session_completed(public.billing_events,jsonb)": ["02e0e712449f8c36e35777ba760ea618", "9cef2f7621648dacf457f107350083e2"],
    "public.zella_stripe_on_payment_intent_succeeded(public.billing_events,jsonb)": ["e23581f356b3bf09c0f116b2cee6b1f3", "0562735611ceb2fa2eeb08052ad0cdcf"]
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  -- a replaced function: this file's version, or already back at the archived one (a second run)
  for f in select key, value from jsonb_each(replaced) loop
    if not (f.value ? md5(pg_get_functiondef(f.key::regprocedure))) then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
end $$;
-- the replaced functions, as they were
do $$
declare a record; v_n int := 0;
begin
  for a in select signature, definition, definition_md5 from public.zella_function_archive
            where migration = 'zella_signup_hold' and signature not like 'created: %' loop
    if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
      execute a.definition;
      if md5(pg_get_functiondef(a.signature::regprocedure)) <> a.definition_md5 then
        raise exception 'ROLLBACK_ARCHIVE: % did not come back as archived', a.signature;
      end if;
    end if;
    v_n := v_n + 1;
  end loop;
  if v_n not in (0, 22) then raise exception 'ROLLBACK_ARCHIVE: % of 22 archived definitions found', v_n; end if;
  if v_n = 0 and to_regprocedure('public.zella_signup_hold_sweep()') is not null then
    raise exception 'ROLLBACK_ARCHIVE: the archived definitions are missing';
  end if;
end $$;
-- the cron job, only when this file made it (Supabase refuses a delete from cron.job: cron.unschedule)
do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_hold' and signature = 'created: cron zella_signup_hold_sweep')
     and exists (select 1 from cron.job where jobname = 'zella_signup_hold_sweep') then
    perform cron.unschedule('zella_signup_hold_sweep');
  end if;
end $$;
delete from public.zella_function_archive where migration = 'zella_signup_hold';
drop function if exists public.zella_signup_hold_sweep();
drop function if exists public.zella_signup_auto_decide(uuid);
drop function if exists public.zella_stripe_failed_signup_release(public.billing_outbox);
drop function if exists public.zella_stripe_failed_signup_capture(public.billing_outbox);
drop function if exists public.zella_stripe_failed_signup_subscription(public.billing_outbox);
drop function if exists public.zella_stripe_after_signup_subscription(public.billing_outbox);
drop function if exists public.zella_stripe_on_payment_intent_canceled(public.billing_events,jsonb);
drop function if exists public.zella_stripe_on_payment_intent_amount_capturable_updated(public.billing_events,jsonb);
drop function if exists public.zella_signup_hold_canceled(public.billing_events,jsonb,public.billing_stripe_links);
drop function if exists public.zella_stripe_grant_signup_capture(public.billing_events,jsonb,public.billing_stripe_links);
drop function if exists public.zella_signup_job_step(uuid,text,text);
drop function if exists public.zella_signup_provision_start(public.signup_applications,text,uuid);
drop function if exists public.zella_signup_hold_recorded(public.billing_events,jsonb,public.billing_stripe_links);
drop function if exists public.zella_signup_hold_session_completed(public.billing_events,jsonb,public.billing_stripe_links);
drop function if exists public.zella_signup_hold_link(jsonb,boolean);
drop function if exists public.zella_signup_hold_release(uuid,text);
drop function if exists public.zella_signup_hold_deadline(timestamp with time zone,timestamp with time zone);
drop function if exists public.zella_signup_hold_notice(uuid,text);
drop function if exists public.zella_signup_hold_state(public.signup_applications);
delete from public.platform_settings where key = 'signup_auto_approve_live' and value = 'false'::jsonb;
alter table public.signup_provision_jobs alter column approved_by set not null;
alter table public.signup_applications drop constraint if exists signup_applications_status_check;
alter table public.signup_applications add constraint signup_applications_status_check check (status in ('started', 'consented',
  'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed', 'paid', 'checklist_done', 'submitted',
  'changes_requested', 'approved', 'live', 'declined', 'refunded', 'abandoned'));
drop index if exists public.signup_applications_hold_deadline;
drop index if exists public.signup_applications_hold_payment_intent;
alter table public.signup_applications
  drop column if exists hold_checkout_id, drop column if exists hold_payment_intent, drop column if exists hold_amount_minor,
  drop column if exists held_at, drop column if exists hold_expires_at, drop column if exists hold_deadline,
  drop column if exists hold_risk_level, drop column if exists hold_card_country, drop column if exists hold_reminded_at,
  drop column if exists hold_alerted_at, drop column if exists hold_release_queued_at, drop column if exists hold_released_at,
  drop column if exists hold_release_reason, drop column if exists hold_captured_at, drop column if exists first_renewal_at,
  drop column if exists decision_source, drop column if exists auto_check, drop column if exists submit_count;
commit;
