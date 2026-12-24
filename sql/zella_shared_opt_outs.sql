-- Zella Voice: an opt out holds for everyone in the business who shares the number or the address (NN-8, ARC-7). Owner, 24 Dec 2026: "Fix sending gap".
-- WHY: a person is often in the CRM twice. "Do not text", "Do not call", "Do not email" and "Do not contact" are switches on one record, and zella_can_contact read
--   only the record it was asked about, so a text, a call or an email could still go to that number through the other one. A STOP by text already held for the
--   number, as it is kept with the number. sql/zella_contact_choices.sql gives the team's own Call, Text and Email buttons this same rule.
-- WHAT: the new server-only zella_shared_opt_out(business, customer, digits, email, channel) says whether another customer of that business with the same number
--   (texts, calls, WhatsApp) or the same address (email) turned that channel, or everything, off. zella_can_contact asks it, so every send, claim and suggestion does. zella_send_refused, the last check
--   before a provider, asks it too for a number that is nobody's record. It runs after the lock on the number that a switch being turned on also takes (zella_opt_out_at_send).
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
declare r record; v text; mine text := md5(pg_get_functiondef(to_regprocedure('public.zella_shared_opt_out(uuid,uuid,text,text,text)')));
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_shared_opt_out') <> (case when mine is null then 0 else 1 end)
     or mine <> '436dbed83019d65d43c9ca726b231aa5' then raise exception 'VERSION_MISMATCH: another zella_shared_opt_out is there'; end if;
  for r in select * from (values ('customers_business_digits_idx', 'CREATE INDEX customers_business_digits_idx ON public.customers USING btree (business_id, zella_digits(phone))'), ('customers_business_mail_idx', 'CREATE INDEX customers_business_mail_idx ON public.customers USING btree (business_id, lower(email))')) x(name, def) loop
    if to_regclass('public.' || r.name) is not null and pg_get_indexdef(to_regclass('public.' || r.name)) is distinct from r.def then raise exception 'VERSION_MISMATCH: another % is there', r.name; end if;
  end loop;
  for r in select * from (values ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b', 'e6e9e633cc6d5653b9715502d63c214d'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'c7765390c1e6c1e6b084fb84a76f00a1', '79e8e2d6be840ac7cfd3e56928999989')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and (mine is null or not exists (select 1 from public.zella_function_archive where migration = 'zella_shared_opt_outs' and signature = r.sig and definition_md5 = r.old)) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original or a part of this file is missing', r.sig; end if;
  end loop;
end $do$;

create or replace function public.zella_shared_opt_out(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text) returns boolean
language sql stable security definer set search_path = '' as $f$
  select (p_channel in ('sms', 'call', 'whatsapp') and p_digits is not null and exists (select 1 from public.customers o
            where o.business_id = p_business_id and public.zella_digits(o.phone) = p_digits and o.id is distinct from p_customer_id
              and (o.do_not_contact or (p_channel = 'sms' and o.do_not_sms) or (p_channel = 'call' and o.do_not_call))))
      or (p_channel = 'email' and p_email is not null and exists (select 1 from public.customers o
            where o.business_id = p_business_id and lower(o.email) = p_email and o.id is distinct from p_customer_id and (o.do_not_contact or o.do_not_email)))
$f$;
revoke all on function public.zella_shared_opt_out(uuid,uuid,text,text,text) from public, anon, authenticated, service_role;
create index if not exists customers_business_digits_idx on public.customers (business_id, public.zella_digits(phone));
create index if not exists customers_business_mail_idx on public.customers (business_id, lower(email));

do $do$
declare r record; d text;
begin
  for r in select * from (values
    ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b', 'e6e9e633cc6d5653b9715502d63c214d', $old$  v_digits := public.zella_digits(c.phone); v_mail := lower(c.email);
$old$, $new$  v_digits := public.zella_digits(c.phone); v_mail := lower(c.email);
  -- zella_shared_opt_outs: another customer here with this number or address turned it off, often the same person's second record
  if public.zella_shared_opt_out(p_business_id, c.id, v_digits, v_mail, p_channel) then return false; end if;
$new$),
    ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'c7765390c1e6c1e6b084fb84a76f00a1', '79e8e2d6be840ac7cfd3e56928999989', $old$    -- by the one rule (zella_consent_latest, D-247): at the same moment$old$, $new$    if public.zella_shared_opt_out(p_business_id, null, public.zella_digits(p_number), null, p_channel) then return 'opted_out'; end if;   -- zella_shared_opt_outs: a customer with this number turned it off
    -- by the one rule (zella_consent_latest, D-247): at the same moment$new$)) x(sig, old, new, was, now) loop
    d := pg_get_functiondef(to_regprocedure(r.sig));
    continue when md5(d) = r.new;   -- applied already
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_shared_opt_outs', r.sig, d, md5(d));
    execute replace(d, r.was, r.now);
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.new then raise exception 'VERSION_MISMATCH: the edit of % gave another version', r.sig; end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_shared_opt_out(uuid,uuid,text,text,text)'::regprocedure)) <> '436dbed83019d65d43c9ca726b231aa5' then raise exception 'VERSION_MISMATCH: zella_shared_opt_out is not this file''s version'; end if;
end $do$;
commit;
