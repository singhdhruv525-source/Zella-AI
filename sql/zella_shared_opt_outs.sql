-- Zella Voice: an opt out holds for everyone in the business who shares the number or the address (NN-8, ARC-7). Owner, 24 Dec 2026: "Fix sending gap".
-- WHY: a person is often in the CRM twice. "Do not text", "Do not call", "Do not email" and "Do not contact" are switches on one record, and zella_can_contact read
--   only the record it was asked about, so a text, a call or an email could still go to that number through the other one. A STOP by text already held for the
--   number, as it is kept with the number. sql/zella_contact_choices.sql gives the team's own Call, Text and Email buttons this same rule.
-- WHAT: the new server-only zella_shared_opt_out(business, customer, digits, email, channel, purpose) says whether another customer of that business with the same number
--   (texts, calls, WhatsApp) or the same address (email) said no: by a switch for that channel or for everything, or by their consent record (zella_consent_latest). zella_can_contact asks it, so every send, claim and suggestion does. zella_send_refused, the last check
--   before a provider, asks it too for the number a call really goes to, when that is nobody's record or not the customer's own (a callback to another number; review of #1012), and reads that number's own consent record. It runs after the lock on the number that a switch being turned on also takes (zella_opt_out_at_send).
--   Members of a family who share a number are closed together. Turning the switch off on the record that has it opens it again. Email is not closed by a shared number, nor texts by a shared address.
--   A merged customer's old record has no number or address (zella_merge_customers clears them), so it closes nothing. Another business's customers never count (NN-1).
-- WHAT IS WAITING: nothing is rewritten. A message already waiting for the other record is refused when its turn comes.
-- Two indexes on customers, for the lookup by number and by address. They are made in this transaction, which holds writes to customers while it runs: a moment at today's size.
-- VERSION GUARD (DB-3): both functions production's versions (originals in zella_function_archive) or this file's, and the rest missing or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- NEEDS: sql/zella_send_refused_opt_out.sql (applied). sql/zella_message_suggestions.sql goes first: it checks zella_can_contact's version.
-- Safe to run twice (DB-2). TESTS: tests/shared_opt_outs/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_shared_opt_outs_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare r record; v text; mine text := md5(pg_get_functiondef(to_regprocedure('public.zella_shared_opt_out(uuid,uuid,text,text,text,text)')));
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_shared_opt_out') <> (case when mine is null then 0 else 1 end)
     or mine <> '3f53c635d1bfdd7d6d060d47629edae6' then raise exception 'VERSION_MISMATCH: another zella_shared_opt_out is there'; end if;
  for r in select * from (values ('customers_business_digits_idx', 'CREATE INDEX customers_business_digits_idx ON public.customers USING btree (business_id, zella_digits(phone))'), ('customers_business_mail_idx', 'CREATE INDEX customers_business_mail_idx ON public.customers USING btree (business_id, lower(email))')) x(name, def) loop
    if to_regclass('public.' || r.name) is not null and pg_get_indexdef(to_regclass('public.' || r.name)) is distinct from r.def then raise exception 'VERSION_MISMATCH: another % is there', r.name; end if;
  end loop;
  for r in select * from (values ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b', 'e36f0d64222e2b6829feb9842bdc3865'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'c7765390c1e6c1e6b084fb84a76f00a1', 'a6547510e7a092a20fb7724f73822033')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and (mine is null or not exists (select 1 from public.zella_function_archive where migration = 'zella_shared_opt_outs' and signature = r.sig and definition_md5 = r.old)) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original or a part of this file is missing', r.sig; end if;
  end loop;
end $do$;

create or replace function public.zella_shared_opt_out(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text, p_purpose text) returns boolean
language sql security definer set search_path = '' as $f$
  select (p_channel in ('sms', 'call', 'whatsapp') and p_digits is not null and exists (select 1 from public.customers o
            where o.business_id = p_business_id and public.zella_digits(o.phone) = p_digits and o.id is distinct from p_customer_id
              and (o.do_not_contact or (p_channel = 'sms' and o.do_not_sms) or (p_channel = 'call' and o.do_not_call)
                   or public.zella_consent_latest(p_business_id, o.id, p_digits, lower(o.email), p_channel, p_purpose) = 'opted_out')))
      or (p_channel = 'email' and p_email is not null and exists (select 1 from public.customers o
            where o.business_id = p_business_id and lower(o.email) = p_email and o.id is distinct from p_customer_id
              and (o.do_not_contact or o.do_not_email
                   or public.zella_consent_latest(p_business_id, o.id, public.zella_digits(o.phone), p_email, p_channel, p_purpose) = 'opted_out')))
$f$;
revoke all on function public.zella_shared_opt_out(uuid,uuid,text,text,text,text) from public, anon, authenticated, service_role;
create index if not exists customers_business_digits_idx on public.customers (business_id, public.zella_digits(phone));
create index if not exists customers_business_mail_idx on public.customers (business_id, lower(email));

insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_shared_opt_outs', x.sig, pg_get_functiondef(x.sig::regprocedure), x.old from (values ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'c7765390c1e6c1e6b084fb84a76f00a1')) x(sig, old) where md5(pg_get_functiondef(x.sig::regprocedure)) = x.old;

CREATE OR REPLACE FUNCTION public.zella_can_contact(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text DEFAULT 'transactional'::text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.customers; v_latest text; v_digits text; v_mail text;
begin
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;
  if not found then return false; end if;
  if c.do_not_contact then return false; end if;
  if p_channel = 'sms' and c.do_not_sms then return false; end if;
  if p_channel = 'call' and c.do_not_call then return false; end if;
  if p_channel = 'email' and c.do_not_email then return false; end if;
  v_digits := public.zella_digits(c.phone); v_mail := lower(c.email);
  -- zella_shared_opt_outs: another customer here with this number or address said no, often the same person's second record
  if public.zella_shared_opt_out(p_business_id, c.id, v_digits, v_mail, p_channel, p_purpose) then return false; end if;
  -- zella_consent_tie_opt_out (D-247): the one effective-consent rule, shared with the customer merge; an opt-out wins a tie
  v_latest := public.zella_consent_latest(p_business_id, c.id, v_digits, v_mail, p_channel, p_purpose);
  if v_latest = 'opted_out' then return false; end if;
  if p_purpose = 'marketing' then return coalesce(v_latest = 'opted_in', false); end if;
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_send_refused(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text, p_meta jsonb, p_number text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; v_status text; v_other boolean := false;
begin
  if p_customer_id is not null then
    -- key share first: an erasure or merge (for update) is waited for here, before anything else is held
    select phone, email into c from public.customers where id = p_customer_id and business_id = p_business_id for key share;
    if not found then return 'customer_missing'; end if;
    v_other := public.zella_digits(p_number) is not null and public.zella_digits(p_number) is distinct from public.zella_digits(c.phone);
    -- zella_shared_opt_outs: when it goes to another number than the customer's own, both numbers are held first, the smaller one before the other, so two sends never wait for each other
    if v_other then
      perform public.zella_contact_address_lock(p_business_id, least(public.zella_digits(c.phone), public.zella_digits(p_number)), null, null, true);
      perform public.zella_contact_address_lock(p_business_id, greatest(public.zella_digits(c.phone), public.zella_digits(p_number)), null, null, true);
    end if;
    perform public.zella_contact_address_lock(p_business_id, c.phone, c.email, p_customer_id, true);
    if not public.zella_can_contact(p_business_id, p_customer_id, p_channel, p_purpose) then return 'opted_out'; end if;
    if v_other and (public.zella_shared_opt_out(p_business_id, null, public.zella_digits(p_number), null, p_channel, p_purpose)
        or coalesce(public.zella_consent_latest(p_business_id, null, public.zella_digits(p_number), null, p_channel, p_purpose) = 'opted_out', false)) then return 'opted_out'; end if;
  elsif public.zella_digits(p_number) is not null then   -- a caller who is no customer yet: their number's latest answer
    perform public.zella_contact_address_lock(p_business_id, p_number, null, null, true);
    if public.zella_shared_opt_out(p_business_id, null, public.zella_digits(p_number), null, p_channel, p_purpose) then return 'opted_out'; end if;   -- zella_shared_opt_outs: a customer with this number said no
    -- by the one rule (zella_consent_latest, D-247): at the same moment the opt-out wins, and an opt-in dated in the future doesn't count yet
    if public.zella_consent_latest(p_business_id, null, public.zella_digits(p_number), null, p_channel, p_purpose) = 'opted_out' then return 'opted_out'; end if;
  end if;
  -- cancelled since it was claimed (the booking moved, the business stopped it)
  if p_meta ? 'reminder_id' then
    select status into v_status from public.appointment_reminders where id::text = lower(p_meta ->> 'reminder_id') and business_id = p_business_id for update;
  elsif p_meta ? 'task_id' then
    select status into v_status from public.followup_tasks where id::text = lower(p_meta ->> 'task_id') and business_id = p_business_id for update;
  end if;
  if v_status = 'cancelled' then return 'cancelled'; end if;
  return null;
end $function$;

do $do$ begin
  if md5(pg_get_functiondef('public.zella_can_contact(uuid,uuid,text,text)'::regprocedure)) <> 'e36f0d64222e2b6829feb9842bdc3865' or md5(pg_get_functiondef('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'::regprocedure)) <> 'a6547510e7a092a20fb7724f73822033'
     or md5(pg_get_functiondef('public.zella_shared_opt_out(uuid,uuid,text,text,text,text)'::regprocedure)) <> '3f53c635d1bfdd7d6d060d47629edae6' then raise exception 'VERSION_MISMATCH: a function is not this file''s version'; end if;
end $do$;
commit;
