-- Zella Voice: deleting a business removes all of its data, or says why not (22 Dec 2026). Rules PRV-4 and REQ-PRV-01 (a
-- cancelled business's data is deleted; only audit and security records stay; a legal hold always wins), PRV-5 (every
-- copy), ACC-10 (audit history stays), D-229 (export files), TEN-1 (never another business's rows), DB-3.
-- The gaps, on production's structure (read only, 22 Dec 2026; the purge switch is off and nothing has been purged):
--   * the purge deleted the business row and trusted the database to remove the rest. Rows without such a link stayed:
--     lead_submissions (names, numbers, messages), email_events, staff_handovers, sensitive_approvals, the copies in a
--     business export, two backup tables, the old words of its automations;
--   * other rows made the delete fail with a database error: a location's go-live steps, test calls, number choice, extra
--     days or closing record, a self sign-up's set up job or staff notes, and 17 billing tables the check didn't name. In the
--     daily job that error stopped every other business's deletion too;
--   * the saved sign ins of its calendars, mailbox and Meta pages stayed in Supabase Vault;
--   * the approved purge of a cancelled business didn't queue its calls for deletion at the voice provider (the owner's
--     own request did); deleting a draft left its logo in the public bucket.
-- Purpose:
--   1. zella_business_purge_rules(): every table that holds a business's data and doesn't go with its row: deleted, kept
--      with the reason the documents give, waiting for the owner's decision, or stopping the purge.
--   2. zella_business_purge_unlisted(): read from the catalog, the tables in neither group. Always none: a new table must be
--      linked to its business (on delete cascade) or listed, else the test fails and a purge refuses
--      (PURGE_LIST_INCOMPLETE).
--   3. zella_business_purge_stop(business): why it can't be purged now (LEGAL_HOLD, BILLING_RECORDS_KEPT,
--      OFFER_HISTORY_KEPT, NUMBERS_STILL_ASSIGNED, ASSISTANT_ACTIVE, PURGE_LIST_INCOMPLETE,
--      EMAIL_CODE_UNCLASSIFIED, EMAIL_BEING_SENT, NUMBER_BEING_BOUGHT,
--      EMAIL_DOMAIN_BEING_REMOVED, WORK_IN_PROGRESS), or null; _stops: every reason.
--      zella_business_purge_sending() lists the queues a worker may have something of the business from at a provider now:
--      texts, emails, calls, social and review replies, calendar entries, a number being bought. The purge waits, as short as
--      the claim lasts, and what it deletes is the same.
--      billing_email_intents holds every account email, not only billing: zella_business_purge_email_codes() says which stop a
--      purge (money) and which are deleted (the rest); one in neither list stops it (D-364).
--   4. zella_business_purge_files(business): its files in storage.
--   5. zella_business_purge_rows(business): removes everything that doesn't go with the row: provider copies queued, Vault
--      secrets, listed rows, open exports ended. Under the legal hold lock; refuses with (3).
--      It ends a number order never placed (cancelled, kept), and raises an alert of Zella Voice's own, ids only, for an email
--      domain Resend never confirmed removing and for a receptionist or a call that Vapi never answered about.
--   5b. zella_number_order_deletion_guard: no number is asked for, approved, placed or sent again for a business that is being
--      deleted (BUSINESS_BEING_DELETED) or is closed (BUSINESS_CLOSED): triggers on number_orders and number_order_attempts.
--   6 to 8. The three places that delete a business use them: the approved purge, the daily purge of accounts their owner
--      asked to delete (one that fails waits with an alert and no longer stops the others; files left to remove raise an
--      alert), and deleting a never finished draft (also refused for these, every reason in NOT_A_DRAFT).
-- What is kept, the approvals, the periods, the switch (off) and the audit entries are as before. Nothing is deleted by
-- applying this file, and nothing new is scheduled.
-- Replaces (archived in zella_function_archive): zella_business_purge_execute, zella_business_deletion_purge_due and
-- zella_delete_draft_business, at production's versions.
-- Version guard (DB-3): the new functions are absent or this file's; the replaced ones production's or this file's (with
-- their archive); otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change
-- lock. Safe to run twice.
-- Verify: tests/business_purge_complete/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_business_purge_complete_rollback.sql.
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
declare f record;
  owned constant jsonb := '{
    "public.zella_business_purge_email_codes()": "f0851aa6073a6b945c6e69a2e324be42",
    "public.zella_business_purge_rules()": "46677cda97297e483988ec6fc3979cca",
    "public.zella_business_purge_unlisted()": "4902a2f8690c31bb78e0e6236444b2ed",
    "public.zella_business_purge_sending()": "c398c50d3ca899c5efb04e29d510faab",
    "public.zella_number_order_deletion_guard()": "48467f5d1ef958855ef4625a17a04a76",
    "public.zella_business_purge_stops(uuid)": "5534af7f929ff97a96494325185fa1e2",
    "public.zella_business_purge_stop(uuid)": "ec3e67ddc98fa6cd64170b67b9545c30",
    "public.zella_business_purge_files(uuid)": "b40d088c6cbf1bf3d40b580612fe1a35",
    "public.zella_business_purge_rows(uuid)": "0f61df5f018ed8a4e5f47b9f284c2a7b"
  }';
  replaced constant jsonb := '{
    "public.zella_business_purge_execute(uuid,uuid,text)": ["e224a1fefa197dc7c3b2e7290cc7fb95", "f3271b6986d71af939e0ae0c532e0e07"],
    "public.zella_business_deletion_purge_due()": ["e35b7e44e4d303e48f4662674fa94515", "24ea93376c5257363951dd24ffe27c2d"],
    "public.zella_delete_draft_business(uuid,uuid,text,text)": ["adf46ff14e17b8c53afd18f9985c4969", "115b05eb7105a5f3525e3ae1b894cf00"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('vault.secrets') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null or to_regprocedure('public.zella_queue_provider_deletion(uuid,text,text)') is null
     or to_regprocedure('public.zella_assistant_on_business_delete()') is null or to_regprocedure('public.zella_signup_draft_purge(uuid,text,uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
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
         where z.migration = 'zella_business_purge_complete' and z.signature = f.key and z.definition_md5 = f.value ->> 0) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing', f.key;
    end if;
    -- 0. the replaced ones, kept as they were
    if md5(pg_get_functiondef(f.key::regprocedure)) = f.value ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_business_purge_complete', f.key, pg_get_functiondef(f.key::regprocedure), f.value ->> 0);
    end if;
  end loop;
end $$;

-- 1a. the emails a business gets through billing_email_intents (sql/zella_email_intents_one_queue.sql), which holds far more than
-- billing: which are a record of money (billing: the purge stops, as for every billing table) and which are not (account: they
-- go with the business): D-364 (owner, 23 Dec 2026). How long billing records are kept after a deletion is
-- still open. A code in neither list stops the purge (EMAIL_CODE_UNCLASSIFIED), and tests/business_purge_complete fails when the catalogue (_shared/businessEmails.js) or the database has one
create or replace function public.zella_business_purge_email_codes() returns table (code text, kind text)
language sql immutable set search_path = '' as $$
  select c, 'billing' from unnest(string_to_array(
    'A1 A2 A3 A4 A5 A6 B1 B2 B3 B4 B5 C1 C2 C3 C4 C5 C6 C7 D1 D2 D3 D4 D5 D6 D7 D8 D9 E1 E2 E3 E4 E5 E6 E7 E8 E9 E10 E11 E12 E13 E14 E15 '
    || 'F1 F2 F3 F4 F5 F6 F7 F8 F9 G1 G2 G3 G4 G5 G6 G7 G8 H1 H2 H3 H4 H5 H6 I1 I2 '   -- the billing families
    || 'P2 '            -- an extra location was asked for: holds its monthly price
    || 'M1 '            -- read only for an unpaid bill (retired): holds the amount due and the invoice
    || 'U1 U2 U3 U4', ' ')) c   -- texts and emails used of the plan's paid period: written only with a billing period, which stops a purge too
  union all
  select c, 'account' from unnest(string_to_array(
    'P1 P3 P4 P5 P6 P7 P8 P9 P10 P11 P12 P13 P14 P15 P16 S7 '   -- locations and phone numbers
    || 'M2 M3 M4 M5 M6 M8 M9 M10 M11 M12 M13 M14 M15 M16 M17 M18 M21 M22 M23 M24 M25 M27', ' ')) c;   -- service, access, privacy and safety
$$;

-- 1. what the purge does with every table that holds a business's data and isn't removed with the business itself
create or replace function public.zella_business_purge_rules() returns table (tbl text, rule text, code text, match text, reason text)
language sql immutable set search_path = '' as $$
  -- rule: delete  removed by the purge, just before the business (match: which rows, $1 is the business)
  --       keep    stays, with the reason the documents give
  --       owner   stays for now: the documents don't say, so it is the owner's decision
  --       blocks  while the business has any, the purge refuses with code
  -- A table that goes with the business (on delete cascade) needs no row here. A table named here that doesn't exist (its
  -- own file isn't applied yet) is passed over, so either file may be applied first.
  select * from (values
    ('lead_submissions',               'delete', null, 'business_id = $1', 'Website, social and Google leads: names, numbers and messages (PRV-4)'),
    ('email_events',                   'delete', null, 'business_id = $1', 'Delivery events with the address a customer''s email went to (PRV-4)'),
    ('staff_handovers',                'delete', null, 'business_id = $1', 'Notes on work moved between team members (PRV-4)'),
    ('sensitive_approvals',            'delete', null, 'business_id = $1', 'Approval requests with their details; who approved or refused stays in audit_logs (PRV-4)'),
    ('signup_provision_jobs',          'delete', null, 'business_id = $1', 'The set up steps of a self sign-up (PRV-4)'),
    ('location_close_moves',           'delete', null, 'business_id = $1', 'What a closing location''s bookings became (PRV-4)'),
    ('location_extra_periods',         'delete', null, 'business_id = $1', 'Days an extra location was live, metered only, never charged here (PRV-4)'),
    ('location_go_live_checks',        'delete', null, 'business_id = $1', 'Go-live steps of a location (PRV-4)'),
    ('location_test_calls',            'delete', null, 'business_id = $1', 'Test calls of a location (PRV-4)'),
    ('location_number_choices',        'delete', null, 'business_id = $1', 'How a location gets its number, with the number (PRV-4)'),
    ('business_export_rows',           'delete', null, 'job_id in (select j.id from public.business_export_jobs j where j.business_id = $1)', 'A whole business export''s copy of the business''s rows (PRV-4, PRV-5)'),
    ('business_export_tables',         'delete', null, 'job_id in (select j.id from public.business_export_jobs j where j.business_id = $1)', 'Which tables that copy holds (PRV-4)'),
    ('business_document_cleanup',      'delete', null, 'path like $1::text || ''/%''', 'Paths of the business''s unconfirmed uploads (PRV-4)'),
    ('retention_removed_files',        'delete', null, 'file_path like $1::text || ''/%''', 'Paths of verification files already removed; the removal stays in audit_logs (PRV-4)'),
    ('zella_text_archive',             'delete', null, 'tbl = ''automations'' and row_key in (select a.id::text from public.automations a where a.business_id = $1)', 'Earlier words of the business''s own automations (PRV-5, every copy)'),
    ('zella_call_attempts_cap_backup', 'delete', null, 'business_id = $1', 'Earlier settings of the business''s callbacks and automations (PRV-5, every copy)'),
    ('backup_20261104_records',        'delete', null, 'business_id = $1', 'A manual copy of the business''s records (PRV-5, every copy)'),
    ('backup_20261104_types',          'delete', null, 'business_id = $1', 'A manual copy of the business''s record types (PRV-5, every copy)'),
    ('billing_email_intents',          'delete', null, 'business_id = $1 and code in (select e.code from public.zella_business_purge_email_codes() e where e.kind = ''account'')',
                                       'The same queue''s emails that are not about money: names, numbers and locations (PRV-4, D-364)'),
    ('legal_holds',                    'delete', null, 'business_id = $1 and released_at is not null', 'Released holds; an active one stops the purge (PRV-4)'),
    ('audit_logs',                     'keep', null, null, 'Audit history is never deleted with a business: business_id becomes null (ACC-10, PRV-4: 7 years)'),
    ('audit_logs_pre_partition',       'keep', null, null, 'Audit history (ACC-10, PRV-4: 7 years)'),
    ('business_deletion_requests',     'keep', null, null, 'The record of the deletion itself, with the business''s name (ACC-10)'),
    ('retention_purge_runs',           'keep', null, null, 'The record of the purge: who approved it, the counts and the files still to remove (REQ-PRV-01)'),
    ('business_purge_notices',         'keep', null, null, 'The notice that the data was deleted; its address is erased once it is sent (AA29)'),
    ('provider_deletions',             'keep', null, null, 'The queue that deletes the copies at the voice provider: ids only, business_id becomes null (REQ-PRV-01, D-118)'),
    ('business_export_jobs',           'keep', null, null, 'Kept with business_id null so the export''s files are still removed (D-229)'),
    ('export_file_purges',             'keep', null, null, 'Kept with business_id null so the export''s files are still removed (D-229)'),
    ('tenant_mismatches',              'keep', null, null, 'Platform security record, ids only (PRV-4: 7 years)'),
    ('quarantined_events',             'keep', null, null, 'Provider events that map to no business or to more than one: no message text, swept after 90 days (tenant isolation F-11; from sql/zella_quarantined_events.sql)'),
    ('ai_change_rollouts',             'keep', null, null, 'Zella Voice''s own AI model rollouts: only which business was the pilot, which becomes null'),
    ('number_orders',                  'owner', null, null, 'Phone number orders and releases, with the number; business_id becomes null'),
    ('number_order_attempts',          'owner', null, null, 'Each try to buy a number, with the number: it follows its order in number_orders (from sql/zella_signup_provision.sql)'),
    ('offer_events',                   'owner', null, null, 'History of offer changes; business_id becomes null'),
    ('payments',                       'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: how long it is kept after a business is deleted is not decided'),
    ('customer_charge_payments',       'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('usage_charges',                  'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_periods',                'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_events',                 'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_checkouts',              'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_checkout_addons',        'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_disputes',               'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_email_intents',          'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1 and code in (select e.code from public.zella_business_purge_email_codes() e where e.kind = ''billing'')',
                                       'Billing notices, kept like the other billing records: not decided (zella_business_purge_email_codes)'),
    ('billing_email_intents',          'blocks', 'EMAIL_CODE_UNCLASSIFIED', 'business_id = $1 and code not in (select e.code from public.zella_business_purge_email_codes() e)',
                                       'An email of a kind nobody has placed yet: it may be a billing notice, so nothing is deleted until it is placed'),
    ('billing_extra_lines',            'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_invoices',               'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_outbox',                 'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_payment_consents',       'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_plan_changes',           'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_quarantine',             'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_refunds',                'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('billing_stripe_links',           'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('ledger_operation_keys',          'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('money_ledger',                   'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('plan_change_verifications',      'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('renewal_checkouts',              'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('renewal_change_invoices',        'blocks', 'BILLING_RECORDS_KEPT', 'business_id = $1', 'Billing: not decided'),
    ('offer_redemptions',              'blocks', 'OFFER_HISTORY_KEPT', 'business_id = $1', 'Offers used: not decided'),
    ('business_phone_numbers',         'blocks', 'NUMBERS_STILL_ASSIGNED', 'business_id = $1', 'Release the numbers first: that is where the provider''s copies are dealt with')
  ) r(tbl, rule, code, match, reason);
$$;

-- 2. tables that hold a business's data and are neither removed with the business nor in the rules: always none. Read
-- from the catalog, so a new table can't be forgotten: tests/business_purge_complete/run.sh fails, and a purge refuses
create or replace function public.zella_business_purge_unlisted() returns setof text
language sql stable security definer set search_path = '' as $$
  with recursive t as (
    select c.oid, c.relname from pg_catalog.pg_class c
     where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'p') and not c.relispartition),
  fk as (
    select k.conrelid as child, k.confrelid as parent, k.confdeltype as del, k.conkey as cols,
           (select bool_and(a.attnotnull) from pg_catalog.pg_attribute a where a.attrelid = k.conrelid and a.attnum = any (k.conkey)) as always
      from pg_catalog.pg_constraint k where k.contype = 'f' and k.conparentid = 0),
  gone as (   -- removed with the business: through its own link, or always with a row that is
    select fk.child as oid from fk where fk.parent = 'public.businesses'::regclass and fk.del = 'c'
    union
    select fk.child from gone join fk on fk.parent = gone.oid and fk.del = 'c' and fk.always),
  rules as (select r.tbl from public.zella_business_purge_rules() r),
  names as (   -- each column that names a business: by what its foreign key points to, whatever it is called, or by its name when it has none
    select a.attrelid as oid, a.attnum, a.attname
      from pg_catalog.pg_attribute a join t on t.oid = a.attrelid
     where a.attnum > 0 and not a.attisdropped
       and (exists (select 1 from fk where fk.child = a.attrelid and fk.parent = 'public.businesses'::regclass and a.attnum = any (fk.cols))
            or (a.attname ~ '(^|_)business(_id|_ids)?$' and a.atttypid in ('uuid'::regtype, 'uuid[]'::regtype)))),
  mine as (   -- holds a business's data: names a business, or hangs from a table that does
    select names.oid from names
    union
    select fk.child from mine join fk on fk.parent = mine.oid)
  select distinct t.relname::text from t join mine using (oid)
   where t.oid <> 'public.businesses'::regclass and t.relname not in (select tbl from rules)
     and (t.oid not in (select oid from gone)
          -- a column that names a business and isn't followed: the row stays when that business goes. Followed means: its own link
          -- to businesses takes the row along, or it is part of a link that always takes the row along with one that goes; a plain
          -- business_id says the same business as the row it always goes with
          or exists (select 1 from names n where n.oid = t.oid
                      and not exists (select 1 from fk where fk.child = n.oid and fk.del = 'c' and n.attnum = any (fk.cols)
                                        and (fk.parent = 'public.businesses'::regclass or (fk.always and fk.parent in (select oid from gone))))
                      and not (n.attname = 'business_id' and exists (select 1 from fk where fk.child = n.oid and fk.del = 'c' and fk.always
                                        and fk.parent in (select oid from gone)))))
   order by 1;
$$;

-- 2b. work of the business a worker has taken and may be doing at a provider now. busy: which of its rows; null: a queue whose
-- worker can't send without the business, so it never makes the purge wait (it is locked all the same, so a claim and a
-- purge never wait for each other). Each claim ends by itself, after the time its own queue gives up on it, so the next run
-- purges. A new queue must be placed here or in tests/business_purge_complete/claimed_tables.txt
create or replace function public.zella_business_purge_sending() returns table (tbl text, busy text, code text, reason text)
language sql immutable set search_path = '' as $$
  select * from (values
    ('platform_emails',                'status = ''sending'' and next_attempt_at > now()', 'EMAIL_BEING_SENT', 'An account email, a staff alert included, at the email provider'),
    ('number_orders',                  'kind = ''purchase'' and status = ''placing''', 'NUMBER_BEING_BOUGHT', 'A number being bought: it would be bought, and paid for, for nobody. Settled, or handed to a person, within about 3 hours'),
    ('sms_messages',                   'direction = ''outbound'' and status = ''queued'' and metadata ->> ''rate_limited'' is distinct from ''true'' and greatest(created_at, updated_at) > now() - interval ''30 minutes''', 'WORK_IN_PROGRESS', 'A text to a customer or the team: written here just before it is sent'),
    ('email_messages',                 'direction = ''outbound'' and status = ''queued'' and greatest(created_at, updated_at) > now() - interval ''30 minutes''', 'WORK_IN_PROGRESS', 'An email to a customer: written here just before it is sent'),
    ('callbacks',                      'status = ''in_progress'' and auto_call and locked_at > now() - interval ''45 minutes''', 'WORK_IN_PROGRESS', 'A call back being placed'),
    ('outbound_call_attempts',         'status in (''placing'', ''placed'', ''unknown'') and started_at > now() - interval ''1 day''', 'WORK_IN_PROGRESS', 'A call asked of the voice provider, going on or being looked up there (about 4 hours at most): its id, which its deletion there needs, would be lost'),
    ('followup_tasks',                 'status = ''in_progress'' and channel = ''call'' and claimed_at > now() - interval ''45 minutes''', 'WORK_IN_PROGRESS', 'A follow-up call being placed; its texts and emails are in sms_messages and email_messages'),
    ('meta_outbox',                    'status = ''sending'' and claimed_at > now() - interval ''10 minutes''', 'WORK_IN_PROGRESS', 'A reply on Messenger, Instagram or WhatsApp'),
    ('reviews',                        'status = ''posting'' and post_claimed_at > now() - interval ''15 minutes''', 'WORK_IN_PROGRESS', 'A public reply to a Google review'),
    ('calendar_sync_queue',            'status = ''in_progress'' and claimed_at > now() - interval ''30 minutes''', 'WORK_IN_PROGRESS', 'An appointment being written to the business''s own calendar'),
    ('business_assistants',            'sync in (''claimed'', ''sending'') and greatest(sent_at, claimed_at) > now() - interval ''10 minutes''', 'WORK_IN_PROGRESS', 'A receptionist being saved at the voice provider: its id would be lost and the copy would stay there'),
    ('business_messaging_profiles',    'status = ''creating'' and claimed_at > now() - interval ''5 minutes''', 'WORK_IN_PROGRESS', 'A texting profile being made at the texting provider'),
    ('business_email_domain_removals', 'status in (''pending'', ''sending'') and created_at > now() - interval ''7 days''', 'EMAIL_DOMAIN_BEING_REMOVED', 'An email domain still to be removed at the email provider: its queue would be lost. It gives up after 5 tries (about 5 hours); one that failed, or that nothing moved for a week, is handed to a person instead'),
    ('staff_notifications',            null, 'WORK_IN_PROGRESS', 'Its email is sent from platform_emails and its text from sms_messages, which both need the business'),
    ('appointment_reminders',          null, 'WORK_IN_PROGRESS', 'Its text or email is sent from sms_messages or email_messages, which both need the business')
  ) s(tbl, busy, code, reason);
$$;

-- 3. every reason a business can't be purged now, most important first (none: an empty list). Read before anything is
-- removed, and again by the removal itself. zella_business_purge_stop is the first one, or null
create or replace function public.zella_business_purge_stops(p_business uuid) returns text[]
language plpgsql stable security definer set search_path = '' as $$
declare r record; v_has boolean; v_left text; v_out text[] := '{}';
begin
  if public.zella_retention_on_hold(p_business) then v_out := array_append(v_out, 'LEGAL_HOLD'); end if;
  select string_agg(u, ', ') into v_left from public.zella_business_purge_unlisted() u;
  if v_left is not null then v_out := array_append(v_out, 'PURGE_LIST_INCOMPLETE: ' || v_left); end if;
  for r in select x.tbl, x.code, x.match from public.zella_business_purge_rules() x where x.rule = 'blocks'
            order by array_position(array['BILLING_RECORDS_KEPT', 'OFFER_HISTORY_KEPT', 'NUMBERS_STILL_ASSIGNED', 'EMAIL_CODE_UNCLASSIFIED'], x.code), x.tbl loop
    if r.code = any (v_out) or to_regclass('public.' || quote_ident(r.tbl)) is null then continue; end if;
    execute format('select exists (select 1 from public.%I where %s)', r.tbl, r.match) into v_has using p_business;
    if v_has then v_out := array_append(v_out, r.code); end if;
  end loop;
  -- the same rule as zella_assistant_on_business_delete: never purge a business whose assistant still answers
  if exists (select 1 from public.business_assistants a where a.business_id = p_business
              and (a.lifecycle = 'active' or (a.lifecycle = 'wanted' and a.vapi_assistant_id is not null))) then
    v_out := array_append(v_out, 'ASSISTANT_ACTIVE');
  end if;
  -- something of the business is being sent, or done at a provider, now: removing its row would lose what happened to it, and
  -- it could still arrive after the business is gone
  for r in select x.tbl, x.code, x.busy from public.zella_business_purge_sending() x where x.busy is not null
            order by array_position(array['EMAIL_BEING_SENT', 'NUMBER_BEING_BOUGHT', 'EMAIL_DOMAIN_BEING_REMOVED', 'WORK_IN_PROGRESS'], x.code), x.tbl loop
    if r.code = any (v_out) or to_regclass('public.' || quote_ident(r.tbl)) is null then continue; end if;
    execute format('select exists (select 1 from public.%I where business_id = $1 and %s)', r.tbl, r.busy) into v_has using p_business;
    if v_has then v_out := array_append(v_out, r.code); end if;
  end loop;
  return v_out;
end $$;
create or replace function public.zella_business_purge_stop(p_business uuid) returns text
language sql stable security definer set search_path = '' as $$ select (public.zella_business_purge_stops(p_business))[1] $$;

-- 4. the business's files in storage, each as bucket/path. Export files are under the export's id and are removed with
-- the export (D-229)
create or replace function public.zella_business_purge_files(p_business uuid) returns text[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct x order by x), '{}') from (
    select 'business-documents/' || d.file_path as x from public.business_verification_documents d where d.business_id = p_business and d.file_path is not null
    union select 'record-files/' || f.path from public.crm_record_files f where f.business_id = p_business and f.path is not null
    union select o.bucket_id || '/' || o.name from storage.objects o
     where o.bucket_id in ('business-documents', 'record-files', 'brand-assets') and o.name like p_business::text || '/%') s;
$$;

-- 5. removes everything of one business that doesn't go with its row, then the caller deletes the row in the same
-- transaction. Answers how many rows went per table
create or replace function public.zella_business_purge_rows(p_business uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; v_n bigint; v_out jsonb := '{}'; v_why text; v_secrets text[];
begin
  if p_business is null or not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- the same lock as zella_legal_hold_place: a hold never lands in the middle of a purge
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  -- the business's queues are locked, so nothing in them is claimed for sending from here on (a claim skips a locked row) and
  -- nothing can be added (the callers hold the business's row); something being claimed at this moment stops the purge, never
  -- waited for. A worker still preparing a message finds no business and sends nothing
  for r in select x.tbl, x.code from public.zella_business_purge_sending() x order by x.code, x.tbl loop
    if to_regclass('public.' || quote_ident(r.tbl)) is null then continue; end if;
    begin
      execute format('select 1 from public.%I where business_id = $1 for update nowait', r.tbl) using p_business;
    exception when lock_not_available then raise exception '%', r.code;
    end;
  end loop;
  v_why := public.zella_business_purge_stop(p_business);
  if v_why is not null then raise exception '%', v_why; end if;
  -- the copies at the voice provider: queued with the business still there, sent only while vapi_deletion_live is on
  perform public.zella_queue_provider_deletion(p_business, c.external_call_id, 'business_deletion') from public.calls c
    where c.business_id = p_business and c.external_call_id is not null;
  -- a call the provider placed and never reported on has no row in calls, only its attempt (sql/zella_send_unknown.sql)
  if to_regclass('public.outbound_call_attempts') is not null then
    execute $q$select public.zella_queue_provider_deletion($1, a.provider_call_id, 'business_deletion') from public.outbound_call_attempts a
      where a.business_id = $1 and a.provider_call_id is not null$q$ using p_business;
  end if;
  -- the saved sign ins of its calendars, mailbox and Meta pages (Supabase Vault), unless another business names the same one
  select array_agg(n) into v_secrets from (
    select vault_secret_name as n from public.calendar_connections where business_id = p_business
    union select token_secret from public.meta_connections where business_id = p_business
    union select mailbox_secret_name from public.business_email_senders where business_id = p_business) x
   where n is not null
     and not exists (select 1 from public.calendar_connections c where c.vault_secret_name = n and c.business_id <> p_business)
     and not exists (select 1 from public.meta_connections m where m.token_secret = n and m.business_id <> p_business)
     and not exists (select 1 from public.business_email_senders e where e.mailbox_secret_name = n and e.business_id <> p_business);
  delete from vault.secrets s where s.name = any (v_secrets);
  get diagnostics v_n = row_count;
  if v_n > 0 then v_out := v_out || jsonb_build_object('vault_secrets', v_n); end if;
  -- (the alerts for a person are further down; this one is here because its table may not exist yet, as above)
  if to_regclass('public.outbound_call_attempts') is not null then
    for r in execute $q$select a.id, a.started_at from public.outbound_call_attempts a
                         where a.business_id = $1 and a.provider_call_id is null and a.status in ('placing', 'unknown', 'held')$q$ using p_business loop
      perform public.zella_platform_alert('call_copy_unconfirmed', 'A deleted business''s call may still be at Vapi',
        'Vapi never answered whether it made this call, so Zella Voice has no id for it. In Vapi, look for the call named ' || r.id || ', asked for at '
          || to_char(r.started_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC, and remove it by hand if it is there.',
        'warning', null, 'call_copy_unconfirmed:' || r.id, jsonb_build_object('attempt_id', r.id, 'started_at', r.started_at));
    end loop;
  end if;
  -- a number asked for or approved but never placed: its order ends here and stays as a record, so nobody can buy it later
  for r in update public.number_orders set status = 'cancelled', error = 'The business was deleted before this number was bought.', updated_at = now()
            where business_id = p_business and kind = 'purchase' and status in ('requested', 'approved') returning id loop
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (p_business, 'telephony.number_order_cancelled', 'number_order', r.id, jsonb_build_object('status', 'cancelled', 'reason', 'business_deleted'));
  end loop;
  -- what may stay at a provider and only a person can settle: an alert of Zella Voice's own (no business on it, so it stays when
  -- the business's alerts go), ids only, never its name, domain or settings. Nothing is asked of the provider here
  for r in select d.id, d.resend_domain_id from public.business_email_domain_removals d
            where d.business_id = p_business and d.status not in ('done', 'skipped')
              and not exists (select 1 from public.platform_alerts a where a.kind = 'business_email_domain_removal_failed'
                                and a.meta ->> 'removal_id' = d.id::text and a.status = 'resolved') loop
    perform public.zella_platform_alert('business_email_domain_removal_failed', 'A deleted business''s email domain may still be in Resend',
      'Resend never confirmed removing the domain with id ' || r.resend_domain_id || '. Look it up in Resend and remove it by hand.',
      'warning', null, 'business_email_domain_removal:' || r.id, jsonb_build_object('removal_id', r.id, 'resend_domain_id', r.resend_domain_id));
  end loop;
  for r in select a.id, a.create_key, a.sent_at from public.business_assistants a
            where a.business_id = p_business and a.vapi_assistant_id is null
              and (a.sync in ('sending', 'unknown') or (a.sync = 'claimed' and a.in_flight_operation = 'reconcile')
                   -- given up on, or put back in the queue, with the answer still missing
                   or exists (select 1 from public.business_assistant_events l where l.assistant_row = a.id and l.kind = 'lost'
                                and not exists (select 1 from public.business_assistant_events s where s.assistant_row = a.id and s.id > l.id
                                                  and (s.kind = 'created' or (s.kind = 'reconciled' and (s.detail ->> 'found' = 'true' or (s.detail ->> 'reads')::int >= 2))))))
  loop
    perform public.zella_platform_alert('assistant_copy_unconfirmed', 'A deleted business''s receptionist may still be at Vapi',
      'Saving it at Vapi never got an answer, so Zella Voice has no id for it. In Vapi, look for the assistant whose metadata has zella_create_key '
        || r.create_key || coalesce(', made about ' || to_char(r.sent_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC', '') || ', and remove it by hand if it is there.',
      'warning', null, 'assistant_copy_unconfirmed:' || r.id, jsonb_build_object('assistant_row_id', r.id, 'create_key', r.create_key, 'sent_at', r.sent_at));
  end loop;
  for r in select x.tbl, x.match from public.zella_business_purge_rules() x where x.rule = 'delete' order by x.tbl loop
    if to_regclass('public.' || quote_ident(r.tbl)) is null then continue; end if;
    execute format('delete from public.%I where %s', r.tbl, r.match) using p_business;
    get diagnostics v_n = row_count;
    if v_n > 0 then v_out := v_out || jsonb_build_object(r.tbl, v_n); end if;
  end loop;
  -- an export still open ends now, so nothing more is copied and its files are due for removal (D-229)
  update public.business_export_jobs set status = 'expired', claim_token = null, expires_at = least(coalesce(expires_at, now()), now())
   where business_id = p_business and status in ('requested', 'approved', 'running', 'ready');
  -- the notes on a self sign-up are append-only except when the signup's data is removed (zella_signup_draft_purge)
  perform set_config('zella.signup_notes_purge', 'on', true);
  return v_out;
end $$;

-- 5b. a phone number is never asked for, approved, placed or bought for a business that is being deleted or is closed: said by
-- the database, for the Numbers page and the workers alike (before, an order approved earlier could still be placed). An
-- order still waiting when the business goes is ended by the purge below. Releases are not touched: nothing is bought
create or replace function public.zella_number_order_deletion_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_biz uuid;
begin
  if tg_table_name = 'number_orders' then
    if new.kind <> 'purchase' or new.status not in ('requested', 'approved', 'placing') then return new; end if;
    v_biz := new.business_id;
  else   -- number_order_attempts: the first time it is sent, and the one time it is sent again
    if tg_op = 'UPDATE' and new.sends <= old.sends then return new; end if;
    select o.business_id into v_biz from public.number_orders o where o.id = new.order_id and o.kind = 'purchase';
  end if;
  if exists (select 1 from public.business_deletion_requests d where d.business_id = v_biz and d.status in ('requested', 'confirmed', 'blocked')) then
    raise exception 'BUSINESS_BEING_DELETED: no phone number is bought for a business that is being deleted';
  end if;
  if exists (select 1 from public.businesses b where b.id = v_biz and b.cancelled_at is not null) then
    raise exception 'BUSINESS_CLOSED: no phone number is bought for a closed business';
  end if;
  return new;
end $$;
create or replace trigger zella_number_order_deletion_guard before insert or update of status on public.number_orders
  for each row execute function public.zella_number_order_deletion_guard();
create or replace trigger zella_number_order_deletion_guard before insert or update of sends on public.number_order_attempts
  for each row execute function public.zella_number_order_deletion_guard();

-- 6. the approved purge of a cancelled business
CREATE OR REPLACE FUNCTION public.zella_business_purge_execute(p_actor uuid, p_run uuid, p_confirm_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.retention_purge_runs; p public.data_retention_policies; b public.businesses; v_paths text[]; v_audit int; v_why text; v_removed jsonb;
begin
  -- the same lock as zella_legal_hold_place, taken first as zella_business_purge_files_resume does
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  select * into r from public.retention_purge_runs where id = p_run for update;
  if r.id is null or r.data_class <> 'cancelled_business' or r.business_id is null then raise exception 'NOT_FOUND'; end if;
  if p_actor is null or not coalesce(p_actor = any (array_remove(array[r.owner_approved_by, r.second_approved_by], null)), false) then raise exception 'APPROVER_REQUIRED'; end if;
  if not public.zella_actor_can(p_actor, 'security.manage') then raise exception 'NOT_ALLOWED'; end if;
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'retention_purge_enabled'), false) then raise exception 'PURGE_SWITCHED_OFF'; end if;
  if r.status <> 'approved' then raise exception 'NOT_APPROVED'; end if;
  select * into p from public.data_retention_policies where data_class = 'cancelled_business';
  if p.legal_status <> 'approved' then raise exception 'LEGAL_REVIEW_PENDING'; end if;
  select * into b from public.businesses where id = r.business_id for update;
  if b.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if coalesce(p_confirm_name, '') <> b.name then raise exception 'CONFIRM_MISMATCH'; end if;
  if not exists (select 1 from public.zella_retention_candidates('cancelled_business', now() - make_interval(days => p.days)) where row_id = b.id) then
    raise exception 'NOT_PAST_RETENTION';
  end if;
  if r.export_offered_at is null or r.export_offered_at > now() - interval '14 days' then raise exception 'EXPORT_OFFER_TOO_RECENT'; end if;
  if (select confdeltype from pg_constraint where conrelid = 'public.audit_logs'::regclass and conname = 'audit_logs_business_id_fkey') is distinct from 'n'
     or position('deleted_business_id' in pg_get_functiondef('public.zella_audit_privileged()'::regprocedure)) = 0 then
    raise exception 'AUDIT_HISTORY_AT_RISK: needs sql/zella_draft_delete.sql and audit_logs.business_id not CASCADE (ACC-10)';
  end if;
  v_why := public.zella_business_purge_stop(b.id);   -- billing, offers, numbers, a new table nobody listed
  if v_why is not null then raise exception '%', v_why; end if;

  update public.retention_purge_runs set status = 'running', executed_by = p_actor, executed_at = now(), updated_at = now() where id = r.id;
  v_paths := public.zella_business_purge_files(b.id);
  v_removed := public.zella_business_purge_rows(b.id);
  select count(*) into v_audit from public.audit_logs where business_id = b.id;
  perform public.zella_actor_audit(p_actor, 'business.purged', 'business', b.id, null,
    jsonb_build_object('name', b.name, 'industry_id', b.industry_id, 'created_at', b.created_at, 'cancelled_at', b.cancelled_at, 'retention_until', b.retention_until),
    jsonb_build_object('run', r.id, 'export_offered_at', r.export_offered_at, 'export_offer', r.export_offer_note, 'audit_rows_kept', v_audit,
                       'files_to_remove', coalesce(array_length(v_paths, 1), 0), 'rows_removed_apart', v_removed));
  delete from public.businesses where id = b.id;
  update public.retention_purge_runs set status = case when coalesce(array_length(v_paths, 1), 0) > 0 then 'files_pending' else 'done' end,
         removed_count = 1, file_paths = v_paths, updated_at = now() where id = r.id returning * into r;
  return to_jsonb(r) - 'items';
end $function$;

-- 7. the daily purge of accounts their owner asked to delete
CREATE OR REPLACE FUNCTION public.zella_business_deletion_purge_due()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_deletion_requests; b public.businesses; v_run public.retention_purge_runs; v_paths text[]; v_audit int; v_why text; v_removed jsonb; v_n int := 0;
begin
  if not coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'retention_purge_enabled'), false) then
    return jsonb_build_object('skipped', 'switched_off');
  end if;
  -- the same lock as lane G's purges and zella_legal_hold_place: a hold never lands in the middle of a purge
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  for r in select * from public.business_deletion_requests where status in ('confirmed', 'blocked') and purge_after <= now() order by purge_after for update skip locked loop
    begin   -- one business that can't be checked or removed never stops the others: it waits, with an alert
    select * into b from public.businesses where id = r.business_id for update;
    v_why := case
      when b.id is null then 'BUSINESS_NOT_FOUND'
      -- like lane G's purge: the cancelled business period must be legally approved
      when (select legal_status from public.data_retention_policies where data_class = 'cancelled_business') is distinct from 'approved' then 'LEGAL_REVIEW_PENDING'
      when public.zella_retention_on_hold(b.id) then 'LEGAL_HOLD'
      when (select confdeltype from pg_constraint where conrelid = 'public.audit_logs'::regclass and conname = 'audit_logs_business_id_fkey') is distinct from 'n'
           or position('deleted_business_id' in pg_get_functiondef('public.zella_audit_privileged()'::regprocedure)) = 0 then 'AUDIT_HISTORY_AT_RISK'
      else public.zella_business_purge_stop(b.id) end;
    if v_why is not null then
      update public.business_deletion_requests set status = 'blocked', last_error = v_why where id = r.id;
      perform public.zella_platform_alert('business_deletion_blocked', 'An account deletion is waiting', r.business_name || ': ' || v_why, 'warning', r.business_id, r.id::text);
      continue;
    end if;
    insert into public.retention_purge_runs (data_class, business_id, status, requested_by, request_reason, cutoff, items, item_count, owner_approved_by, owner_approved_at, executed_by, executed_at)
    values ('cancelled_business', b.id, 'running', r.requested_by, 'The owner asked to delete the account', now(), jsonb_build_array(jsonb_build_object('source', 'businesses', 'id', b.id)), 1,
            r.confirmed_by, r.confirmed_at, r.confirmed_by, now()) returning * into v_run;
    v_paths := public.zella_business_purge_files(b.id);
    v_removed := public.zella_business_purge_rows(b.id);
    select count(*) into v_audit from public.audit_logs where business_id = b.id;
    perform public.zella_actor_audit(r.confirmed_by, 'business.purged', 'business', b.id, null,
      jsonb_build_object('name', b.name, 'industry_id', b.industry_id, 'created_at', b.created_at),
      jsonb_build_object('run', v_run.id, 'deletion_request', r.id, 'requested_at', r.requested_at, 'confirmed_at', r.confirmed_at,
                         'audit_rows_kept', v_audit, 'files_to_remove', coalesce(array_length(v_paths, 1), 0), 'rows_removed_apart', v_removed));
    delete from public.businesses where id = b.id;
    update public.retention_purge_runs set status = case when coalesce(array_length(v_paths, 1), 0) > 0 then 'files_pending' else 'done' end,
           removed_count = 1, file_paths = v_paths, updated_at = now() where id = v_run.id;
    update public.business_deletion_requests set status = 'purged', purged_at = now(), run_id = v_run.id, last_error = null where id = r.id;
    -- nothing removes a person's request's files by itself: an approver does, in Settings, Data and privacy
    if coalesce(array_length(v_paths, 1), 0) > 0 then
      perform public.zella_platform_alert('business_deletion_blocked', 'The files of a deleted account are waiting', array_length(v_paths, 1) || ' file(s) are still in storage. Finish the run in Settings, Data and privacy.',
        'warning', null, 'files:' || v_run.id::text, jsonb_build_object('run_id', v_run.id));
    end if;
    v_n := v_n + 1;
    exception when others then
      update public.business_deletion_requests set status = 'blocked', last_error = left(sqlerrm, 300) where id = r.id;
      perform public.zella_platform_alert('business_deletion_blocked', 'An account deletion is waiting', r.business_name || ': ' || left(sqlerrm, 300), case when sqlerrm in ('EMAIL_BEING_SENT', 'NUMBER_BEING_BOUGHT', 'EMAIL_DOMAIN_BEING_REMOVED', 'WORK_IN_PROGRESS') then 'warning' else 'urgent' end, r.business_id, r.id::text);
    end;
  end loop;
  return jsonb_build_object('purged', v_n);
end $function$;

-- 8. deleting a never finished draft
CREATE OR REPLACE FUNCTION public.zella_delete_draft_business(p_business_id uuid, p_actor uuid, p_confirm_name text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  b public.businesses;
  v_reason text := public.zella_admin_reason(p_reason);
  v_blockers text[] := '{}';
  v_paths text[];
  v_earlier jsonb;
  v_industry text;
  v_why text;
  v_code text;
  v_new text;
  v_files text[];
  v_removed jsonb;
begin
  if not exists (select 1 from platform_admins where user_id = p_actor and is_active and role in ('zella_owner', 'super_admin'))
     and not coalesce(public.zella_platform_is_approver(p_actor), false) then   /* zella_partner_equal_owner: either owner */
    raise exception 'NOT_ALLOWED';
  end if;
  -- The business's members and invitations are locked first, without waiting (NOWAIT): an owner accepting their
  -- invitation (zella_accept_my_invitations, zella_accept_staff_invitations_v2) holds or takes those rows, so an
  -- acceptance either finished before (and the checks below see it) or waits for this delete. NOWAIT means this never
  -- waits in a different order from them (no deadlock): while one is in progress the answer is BUSY, try again.
  begin
    perform 1 from business_members where business_id = p_business_id for update nowait;
    perform 1 from business_invitations where business_id = p_business_id for update nowait;
  exception when lock_not_available then
    raise exception 'BUSY: an invitation for this business is being accepted right now';
  end;
  select * into b from businesses where id = p_business_id for update;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if lower(trim(coalesce(p_confirm_name, ''))) <> lower(trim(b.name)) then raise exception 'NAME_MISMATCH'; end if;

  if b.onboarding_status in ('testing', 'ready', 'active') then v_blockers := array_append(v_blockers, 'setup_finished'); end if;
  if b.is_active then v_blockers := array_append(v_blockers, 'active'); end if;
  if b.cancelled_at is not null or b.cancel_at is not null then v_blockers := array_append(v_blockers, 'cancelled'); end if;
  if exists (select 1 from business_invitations where business_id = b.id and status = 'accepted') then v_blockers := array_append(v_blockers, 'owner_accepted'); end if;
  if exists (select 1 from business_members where business_id = b.id and status = 'active') then v_blockers := array_append(v_blockers, 'members'); end if;
  if exists (select 1 from calls where business_id = b.id) then v_blockers := array_append(v_blockers, 'calls'); end if;
  if exists (select 1 from business_phone_numbers where business_id = b.id) then v_blockers := array_append(v_blockers, 'phone_numbers'); end if;
  if exists (select 1 from subscriptions where business_id = b.id) then v_blockers := array_append(v_blockers, 'subscriptions'); end if;
  if exists (select 1 from payments where business_id = b.id) then v_blockers := array_append(v_blockers, 'payments'); end if;
  if exists (select 1 from assistant_deliveries where business_id = b.id) then v_blockers := array_append(v_blockers, 'assistant_deliveries'); end if;
  if exists (select 1 from offer_redemptions where business_id = b.id) or exists (select 1 from offer_events where business_id = b.id) then
    v_blockers := array_append(v_blockers, 'offers');
  end if;
  -- and every reason the purge itself would refuse: a legal hold, billing records of any kind, numbers, offers, an
  -- assistant that still answers, or a table nobody listed (zella_business_purge_stops)
  foreach v_why in array public.zella_business_purge_stops(b.id) loop
    if cardinality(v_blockers) = 0 and v_why like 'PURGE_LIST_INCOMPLETE%' then v_new := v_why; end if;
    v_code := case split_part(v_why, ':', 1) when 'BILLING_RECORDS_KEPT' then 'billing' when 'OFFER_HISTORY_KEPT' then 'offers'
                when 'NUMBERS_STILL_ASSIGNED' then 'phone_numbers' else lower(split_part(v_why, ':', 1)) end;
    if not v_code = any (v_blockers) and not (v_code = 'billing' and 'payments' = any (v_blockers)) then v_blockers := array_append(v_blockers, v_code); end if;
  end loop;
  -- a table nobody listed as the only reason: said with the table's name, for the developer
  if v_new is not null and cardinality(v_blockers) = 1 then raise exception '%', v_new; end if;
  if cardinality(v_blockers) > 0 then
    raise exception 'NOT_A_DRAFT: %', array_to_string(v_blockers, ',');
  end if;

  select coalesce(array_agg(distinct p), '{}') into v_paths from (
    select file_path as p from business_verification_documents where business_id = b.id and file_path is not null
    union select name from storage.objects where bucket_id = 'business-documents' and name like b.id::text || '/%') x;
  -- the business's audit rows stay (business_id becomes empty): their ids go in the deletion entry
  select coalesce(jsonb_agg(id order by created_at), '[]'::jsonb) into v_earlier from (
    select id, created_at from audit_logs where business_id = b.id order by created_at limit 1000) a;
  select name into v_industry from industries where id = b.industry_id;

  -- the files outside business-documents (its logo is in the public bucket), then what doesn't go with the row
  select coalesce(array_agg(f order by f), '{}') into v_files from unnest(public.zella_business_purge_files(b.id)) f where f not like 'business-documents/%';
  v_removed := public.zella_business_purge_rows(b.id);

  delete from businesses where id = b.id;

  -- after the delete, with business_id null; it keeps what audit_logs can't (no name column)
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, p_actor, 'business.draft_deleted', 'business', b.id,
    jsonb_build_object('business_id', b.id, 'name', b.name, 'industry', v_industry, 'onboarding_status', b.onboarding_status,
                       'created_at', b.created_at, 'updated_at', b.updated_at, 'earlier_audit_ids', v_earlier),
    jsonb_build_object('reason', v_reason, 'files_to_remove', cardinality(v_paths) + cardinality(v_files), 'rows_removed_apart', v_removed));

  return jsonb_build_object('business_id', b.id, 'name', b.name, 'paths', to_jsonb(v_paths), 'other_files', to_jsonb(v_files));
end
$function$;

revoke all on function public.zella_business_purge_email_codes(), public.zella_business_purge_rules(), public.zella_business_purge_unlisted(), public.zella_business_purge_sending(), public.zella_business_purge_stops(uuid), public.zella_business_purge_stop(uuid),
  public.zella_business_purge_files(uuid), public.zella_business_purge_rows(uuid), public.zella_number_order_deletion_guard() from public, anon, authenticated;
grant execute on function public.zella_business_purge_email_codes(), public.zella_business_purge_rules(), public.zella_business_purge_unlisted(), public.zella_business_purge_sending(), public.zella_business_purge_stops(uuid), public.zella_business_purge_stop(uuid) to service_role;
revoke all on function public.zella_business_purge_files(uuid), public.zella_business_purge_rows(uuid), public.zella_number_order_deletion_guard() from service_role;   -- only the three functions above

do $$ declare v_left text; begin
  select string_agg(u, ', ') into v_left from public.zella_business_purge_unlisted() u;
  if v_left is not null then raise exception 'PURGE_LIST_INCOMPLETE: % hold(s) a business''s data and is neither removed with it nor in zella_business_purge_rules', v_left; end if;
end $$;
commit;
