-- Zella Voice: an outgoing text or email goes only to the verified customer of the same business, or, when it names no
-- customer, to an active member of that business (tenant isolation audit F-05, Sev2; owner, 5 Dec 2026, D-166, D-167;
-- docs/TENANT_ISOLATION_AUDIT.md; REQ-AUT-ISO-01, REQ-AUT-ISO-02, REQ-COM-ISO-02).
--
-- WHY: zella_log_outbound_sms and zella_log_outbound_email, the last database step before the provider, checked that
-- the customer belongs to the business but recorded whatever destination the worker passed in (p_to). The workers
-- send to that same value. So a worker holding Business A's reminder could log, and then send, A's text for A's
-- customer to Business B's customer's number or address, and a log call with no customer accepted any destination
-- (TEN-3, TEN-5, TEN-13). Proven on the isolated copy: tests/tenant_isolation/proof_test.sql case F-05.
--
-- WHAT: one guard, zella_dispatch_destination_guard, before insert or update on sms_messages and email_messages, for
-- outgoing rows (direction outbound), whatever their status (dry runs too, so the record stays true):
--   - with a customer: the destination must be that customer's own phone number or email address, where the customer
--     belongs to the row's business. Phone numbers are compared in the one +E.164 form zella_prepare_sms and
--     zella_claim_staff_sms use (zella_sms_destination); an email destination must be exactly one valid address
--     (production's zella_valid_email: no comma, semicolon, space or angle bracket, one @, a dot in the domain, at most
--     254 characters, the rule of zella_prepare_email and zella_claim_owner_emails) and is compared lower case and
--     trimmed. So a stored value holding two addresses never passes, even though it matches itself. So the number or address the worker sends to can only be the customer's own.
--   - with no customer: the destination must be the phone number (profiles.phone, the source of zella_claim_staff_sms)
--     or sign in email (the source of zella_claim_owner_emails) of an active member of the row's business. Every
--     writer of outgoing rows without a customer was listed from the function bodies, applied and built: team alert
--     texts (zella_claim_staff_sms, sql/zella_staff_sms.sql, sql/zella_staff_sms_dry_run.sql) and owner emails (n8n
--     Owner Emails through zella_log_outbound_email). Every customer message names its customer (zella_prepare_sms and
--     zella_prepare_email refuse without one).
--   - otherwise DESTINATION_MISMATCH (DB-12; errcode 23514, check_violation, as the other tenant guards): nothing is
--     logged and nothing is sent. The worker records the refusal on its item as it does any failed database call
--     (AUT-4): a reminder is tried again in 10 minutes, then marked failed and the business told it could not be sent
--     (zella_complete_reminder); a follow-up task is tried again in 15 minutes up to its attempts, then failed
--     (zella_complete_followup_task); an owner email is marked failed (zella_finish_owner_email). Growing delays and a
--     dead letter queue (ARC-4) are not part of this file. A retry under the same dedupe key is checked too: the guard
--     runs on the attempted insert before its duplicate key is found.
--   - a retry under an existing dedupe key (the log functions requeue the stored row, and the worker sends to the
--     destination it passed) must name exactly that row's customer and destination (same +E.164 or address); another
--     customer, no customer, or another member's number is refused, and the stored row stays as it was.
--   - a stored message keeps its direction: no update may change it (no writer does), so an outgoing row can't be
--     flipped to inbound, moved and flipped back. An outgoing message keeps its business too (no writer moves one),
--     even when the other business has a member or customer with the same number.
--   - a stored message keeps its recipient: an update may not point a row at another destination or another customer
--     (a retry by update, as sql/zella_business_email_send.sql writes to_email = p_to on a failed email, or any direct
--     write), even one that would pass on its own; the same destination in another form is fine. Clearing a
--     destination (erasure) and the foreign key's cleanup of a deleted customer are the only changes allowed. That
--     cleanup turns a message still queued into blocked (metadata.blocked_reason = 'customer_deleted', destination
--     kept), so it can't be sent; sent and other history stays as it was, and a requeue of it is refused.
--   - on an update the guard runs when the destination, the customer, the business or the direction changes, and
--     whenever the row becomes sendable again (status moves to queued from any other status: a failed text requeued,
--     or a row written before this guard, which is then refused unless its destination passes; the row itself is
--     never rewritten, DB-5). Receipts and history updates (sent, delivered, failed, erasure of a destination) are
--     untouched. A customer deleted later keeps its history: customer_id set to null by the foreign key (the customer
--     row is already gone) passes; clearing customer_id by hand while the customer exists is checked like a new
--     destination, so it is refused unless the destination is an active member's.
-- It does not change any function, so it works the same under every version of zella_log_outbound_sms (production's,
-- sql/zella_texting_sender.sql's, sql/zella_texting_range_guard.sql's) and zella_log_outbound_email (production's,
-- sql/zella_business_email_send.sql's), and those files' version guards are unaffected: they apply before or after it.
-- Inbound rows, consent and opt-out are untouched: an opt-out is still recorded and still stops every later message
-- (NN-8); this guard only ever refuses, it never lets a message through that another check refused.
--
-- EXISTING ROWS (DB-5): never checked or rewritten. The file reports how many outgoing rows would not pass (NOTICE,
-- before any table lock; the read only query in docs/admin/DEPLOY_ORDER.md under this file gives the same numbers).
-- If any outgoing row already queued (the one status a worker sends) would not pass, it stops (QUEUED_MISMATCH with
-- the count) and changes nothing; the owner reviews those rows (read only listing in DEPLOY_ORDER).
-- VERSION GUARD (DB-3): the three functions absent or exactly this file's (see VERIFY). Otherwise VERSION_MISMATCH and
-- nothing changes. SAFE TO RUN TWICE (DB-2). Read committed, under the zella_schema_change lock. Then sms_messages
-- and email_messages are locked against writes until commit (reads go on), so no message lands between the queued
-- check and the new triggers; the triggers then take the lock no reader may hold. Each lock is waited for at most
-- 10 s (NOWAIT in a loop), else LOCK_BUSY and nothing changes.
-- DEPENDENCIES: production's sms_messages, email_messages, customers, business_members, profiles, auth.users,
-- zella_valid_email.
-- WHO CAN DO WHAT AFTER: unchanged. The functions are server only (no grant to anyone; the triggers run them).
-- VERIFY: select md5(pg_get_functiondef('public.zella_sms_destination(text)'::regprocedure)),
--                md5(pg_get_functiondef('public.zella_dispatch_destination_ok(uuid,uuid,text,text)'::regprocedure)),
--                md5(pg_get_functiondef('public.zella_dispatch_destination_guard()'::regprocedure));
--           -- 0b8f40ab34fb826c9e231c59169c18f1, 7cbefabbb16b2faf013b3413bd3d7ef9, 4f212ddbbd84ed4cf6c923a84843f47e
--         and the triggers zella_dispatch_destination on public.sms_messages and public.email_messages exist.
-- TESTS: tests/dispatch_destination/run.sh, tests/tenant_isolation/suite/dispatch_destination_test.sql,
--        tests/security/run.sh (isolated Postgres only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_dispatch_destination_rollback.sql drops the two triggers and the three
-- functions exactly; it changes no rows.
-- NOT DONE HERE: the consent row lock of the dispatch boundary (REQ-AUT-06), a structured mismatch record (REC, G6).
-- DEPLOY: database only. Applying it is a production change and needs the owner's approval (NN-4).
-- Rules: NN-1, NN-4, NN-8, NN-10, TEN-3, TEN-5, TEN-13, SEC-5, SEC-7, SEC-9, DB-1 to DB-5, DB-8, DB-12, AUT-4, ARC-7.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_sms_destination(text)": "0b8f40ab34fb826c9e231c59169c18f1",
    "public.zella_dispatch_destination_ok(uuid,uuid,text,text)": "7cbefabbb16b2faf013b3413bd3d7ef9",
    "public.zella_dispatch_destination_guard()": "4f212ddbbd84ed4cf6c923a84843f47e"
  }';
begin
  if to_regclass('public.sms_messages') is null or to_regclass('public.email_messages') is null
     or to_regclass('public.customers') is null or to_regclass('public.business_members') is null or to_regclass('public.profiles') is null
     or to_regprocedure('public.zella_valid_email(text)') is null then
    raise exception 'VERSION_MISMATCH: a table this file needs is missing';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- The one +E.164 form of a phone number (the rule of zella_prepare_sms and zella_claim_staff_sms); null when invalid.
create or replace function public.zella_sms_destination(p_phone text) returns text
language plpgsql immutable set search_path = public as $$
declare v_raw text := coalesce(p_phone, ''); v_digits text := regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
begin
  if v_raw like '+%' and length(v_digits) between 8 and 15 then return '+' || v_digits;
  elsif length(v_digits) = 10 then return '+1' || v_digits;
  elsif length(v_digits) = 11 and left(v_digits, 1) = '1' then return '+' || v_digits;
  end if;
  return null;
end $$;

-- Is p_to (channel 'sms' or 'email') a destination Business p_business_id may send to for customer p_customer_id?
create or replace function public.zella_dispatch_destination_ok(p_business_id uuid, p_customer_id uuid, p_channel text, p_to text)
returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_to text;
begin
  if p_business_id is null or p_channel not in ('sms', 'email') then return false; end if;
  -- an email destination is exactly one valid address (zella_valid_email, the rule of prepare and the owner email claim)
  v_to := case when p_channel = 'sms' then public.zella_sms_destination(p_to)
               when public.zella_valid_email(p_to) then lower(trim(p_to)) end;
  if v_to is null then return false; end if;
  if p_customer_id is not null then
    return exists (select 1 from public.customers c where c.id = p_customer_id and c.business_id = p_business_id
                     and v_to = case when p_channel = 'sms' then public.zella_sms_destination(c.phone) else lower(trim(c.email)) end);
  end if;
  if p_channel = 'sms' then
    return exists (select 1 from public.business_members bm join public.profiles p on p.id = bm.user_id
                    where bm.business_id = p_business_id and bm.status = 'active' and public.zella_sms_destination(p.phone) = v_to);
  end if;
  return exists (select 1 from public.business_members bm join auth.users u on u.id = bm.user_id
                  where bm.business_id = p_business_id and bm.status = 'active' and lower(trim(u.email)) = v_to);
end $$;

create or replace function public.zella_dispatch_destination_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_channel text := case when tg_table_name = 'sms_messages' then 'sms' else 'email' end;
  v_new text; v_old text; v_same_customer boolean; v_key text; v_found boolean; v_prev_customer uuid; v_prev_to text;
begin
  -- a message's direction never changes (no writer does it): flipping a row to inbound, moving it, and flipping it
  -- back would otherwise pass every check below
  if tg_op = 'UPDATE' and new.direction is distinct from old.direction then
    raise exception 'DESTINATION_MISMATCH: a stored % message keeps its direction', v_channel
      using errcode = 'check_violation';
  end if;
  -- an outgoing message's business never changes either (no writer does it): its content belongs to its business
  if tg_op = 'UPDATE' and new.direction = 'outbound' and new.business_id is distinct from old.business_id then
    raise exception 'DESTINATION_MISMATCH: a stored outgoing % keeps its business', v_channel
      using errcode = 'check_violation';
  end if;
  if new.direction is distinct from 'outbound' then return new; end if;
  v_new := case when v_channel = 'sms' then to_jsonb(new) ->> 'to_number' else to_jsonb(new) ->> 'to_email' end;
  if tg_op = 'UPDATE' then
    v_old := case when v_channel = 'sms' then to_jsonb(old) ->> 'to_number' else to_jsonb(old) ->> 'to_email' end;
    -- the customer is unchanged, or cleared by the foreign key's own cleanup (ON DELETE SET NULL: the customer row is
    -- already gone); clearing it by hand while the customer exists is checked like a new destination
    v_same_customer := new.customer_id is not distinct from old.customer_id
      or (new.customer_id is null and not exists (select 1 from public.customers c where c.id = old.customer_id));
    -- that cleanup also makes a message still queued unsendable: its verified recipient is gone, so it becomes
    -- blocked with the reason (destination kept). It reacts to the delete; sent and other history is left as it was
    if new.customer_id is null and old.customer_id is not null and v_same_customer
       and old.status = 'queued' and new.status = 'queued' then
      new.status := 'blocked';
      new.metadata := coalesce(new.metadata, '{}'::jsonb) || jsonb_build_object('blocked_reason', 'customer_deleted');
    end if;
    -- a row becoming sendable again (queued, the one status a worker sends; e.g. a failed text requeued, or an old
    -- row from before this guard) is always checked; receipts and history updates are not
    if v_same_customer and new.business_id is not distinct from old.business_id and new.direction is not distinct from old.direction
       and not (new.status = 'queued' and old.status is distinct from 'queued') then
      if v_new is not distinct from v_old then return new; end if;                    -- status, receipt, body updates
      if v_new is null and v_old is not null then return new; end if;                -- clearing a destination (erasure)
    end if;
    -- a stored message keeps its recipient: an update (a retry by update, as sql/zella_business_email_send.sql does
    -- with to_email = p_to, or any direct write) may not point it at another destination or another customer, even
    -- one that would pass on its own; the same destination in another form (case, spacing, number format) is fine
    if not v_same_customer
       or (v_new is not null and (case when v_channel = 'sms' then public.zella_sms_destination(v_old) else lower(trim(v_old)) end)
           is distinct from (case when v_channel = 'sms' then public.zella_sms_destination(v_new) else lower(trim(v_new)) end)) then
      raise exception 'DESTINATION_MISMATCH: a stored outgoing % keeps the customer and destination it was logged for', v_channel
        using errcode = 'check_violation';
    end if;
  end if;
  if not public.zella_dispatch_destination_ok(new.business_id, new.customer_id, v_channel, v_new) then
    raise exception 'DESTINATION_MISMATCH: an outgoing % goes only to the customer it names, or to an active member of its business', v_channel
      using errcode = 'check_violation';   -- 23514, as the other tenant guards
  end if;
  -- a retry under an existing dedupe key (the log functions requeue the stored row and the worker sends to the value
  -- it passed) must name that row's customer and destination exactly; anything else is refused
  v_key := new.metadata ->> 'dedupe_key';
  if tg_op = 'INSERT' and v_key is not null then
    if v_channel = 'sms' then
      select true, m.customer_id, m.to_number into v_found, v_prev_customer, v_prev_to from public.sms_messages m
       where m.business_id = new.business_id and m.metadata ->> 'dedupe_key' = v_key;
    else
      select true, m.customer_id, m.to_email into v_found, v_prev_customer, v_prev_to from public.email_messages m
       where m.business_id = new.business_id and m.metadata ->> 'dedupe_key' = v_key;
    end if;
    if v_found and (new.customer_id is distinct from v_prev_customer
        or (case when v_channel = 'sms' then public.zella_sms_destination(v_prev_to) else lower(trim(v_prev_to)) end)
           is distinct from (case when v_channel = 'sms' then public.zella_sms_destination(v_new) else lower(trim(v_new)) end)) then
      raise exception 'DESTINATION_MISMATCH: a retry of an outgoing % goes only to the customer and destination it was first logged for', v_channel
        using errcode = 'check_violation';
    end if;
  end if;
  return new;
end $$;

revoke all on function public.zella_sms_destination(text) from public, anon, authenticated;
revoke all on function public.zella_dispatch_destination_ok(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.zella_dispatch_destination_guard() from public, anon, authenticated;

-- Existing rows are never checked or changed; report how many outgoing rows would not pass today (DB-5). Counted
-- before any table lock is taken, so this full scan blocks no writes. It is a report only: a row written after it
-- cannot be sent without a check (a queued one is caught by the check below, under the write lock; any other row is
-- checked by the guard when it moves to queued).
do $$
declare n_sms bigint; n_email bigint;
begin
  select count(*) into n_sms from public.sms_messages m
   where m.direction = 'outbound' and not public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'sms', m.to_number);
  select count(*) into n_email from public.email_messages m
   where m.direction = 'outbound' and not public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'email', m.to_email);
  raise notice 'zella_dispatch_destination: existing outgoing rows that would not pass today (not changed): % texts, % emails', n_sms, n_email;
end $$;

-- From here to commit no message write may land: the two tables are locked against writes (reads go on). NOWAIT in a
-- loop, so the file never waits holding a lock; after 10 s busy it stops (LOCK_BUSY) and, as the whole file is one
-- transaction, nothing changes.
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.sms_messages, public.email_messages in share row exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: sms_messages or email_messages stayed busy for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;

-- An old row already queued (the one status a worker sends) whose destination would not pass: the file stops and
-- changes nothing (QUEUED_MISMATCH with the count). Such rows are never rewritten here (DB-5); the owner reviews them
-- with the read only listing in docs/admin/DEPLOY_ORDER.md under this file. Checked under the write lock, so no row
-- written after the history count above escapes it. The scan reads only outgoing queued rows' destinations.
do $$
declare n bigint;
begin
  select (select count(*) from public.sms_messages m where m.direction = 'outbound' and m.status = 'queued'
            and not public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'sms', m.to_number))
       + (select count(*) from public.email_messages m where m.direction = 'outbound' and m.status = 'queued'
            and not public.zella_dispatch_destination_ok(m.business_id, m.customer_id, 'email', m.to_email))
    into n;
  if n > 0 then
    raise exception 'QUEUED_MISMATCH: % outgoing queued message(s) go to a destination that would not pass; nothing was changed. Review them first (docs/admin/DEPLOY_ORDER.md).', n;
  end if;
end $$;

-- The trigger change itself needs a lock no reader may hold (access exclusive). Taken the same way, NOWAIT in a loop,
-- so a long read never leaves the file waiting while it holds message writes; after 10 s it stops (LOCK_BUSY).
do $$
declare i integer := 0;
begin
  loop
    begin
      lock table public.sms_messages, public.email_messages in access exclusive mode nowait;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: sms_messages or email_messages stayed in use for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;
end $$;

drop trigger if exists zella_dispatch_destination on public.sms_messages;
create trigger zella_dispatch_destination before insert or update on public.sms_messages
  for each row execute function public.zella_dispatch_destination_guard();
drop trigger if exists zella_dispatch_destination on public.email_messages;
create trigger zella_dispatch_destination before insert or update on public.email_messages
  for each row execute function public.zella_dispatch_destination_guard();
commit;
