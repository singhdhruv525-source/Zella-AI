-- Zella Voice: who may be called, texted or emailed (NN-8, PRN-1, REQ-COM-ISO-03).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights).
-- Purpose: a Call, Text or Email link in the CRM opens the team member's own phone or mail app, so no check runs when it is used. Each page kept its
-- own reading of the customer's switches (Home and Check ins kept none), and none but Messages read the consent record. This answers it once, by
-- the rule sending itself keeps (zella_can_contact): the customer's switches, then zella_consent_latest for a service message.
--   zella_contact_choices(business, up to 200 customers, up to 50 numbers) returns {"people": {id: {call, sms, email}}, "numbers": {number: {call, sms}}},
--   each "opted_out", "opted_in" or null (nothing recorded, which allows a service message). A number is for a caller who isn't on file: it is opted
--   out when its own record says so, or when a customer with that number is, by their switches or any record of theirs. Someone of another business, or a text without digits, is left out,
--   and the page takes a missing answer for no.
-- It only reads, for every active member with their second step done; no name, number or address is in the answer but the numbers asked about.
-- Needs: zella_clients (its gate), zella_consent_tie_opt_out (applied). Verify: tests/contact_choices/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_contact_choices_rollback.sql. Needs the owner's approval before it is applied to production (NN-4).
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
declare r record; v text := 'public.zella_contact_choices(uuid,uuid[],text[])';
begin
  for r in select * from (values
/*deps*/
  ('public.zella_clients_gate(uuid)', 'a0ea02c09ed13b8c40edc66458d78310'),
  ('public.zella_consent_latest(uuid,uuid,text,text,text,text)', '5791cc918f23bada18dd2f38f277cd4d'),
  ('public.zella_digits(text)', '6acee139ab7b068e36e2f84013d28651')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_contact_choices')
     and (to_regprocedure(v) is null or md5(pg_get_functiondef(to_regprocedure(v))) <> 'e4b5b26eeb2b452a255b7bdcb83d7263') then
    raise exception 'VERSION_MISMATCH: zella_contact_choices is not this file''s';
  end if;
end $$;

create or replace function public.zella_contact_choices(p_business_id uuid, p_customer_ids uuid[] default '{}', p_numbers text[] default '{}') returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_people jsonb; v_numbers jsonb;
begin
  perform public.zella_clients_gate(p_business_id);
  if cardinality(coalesce(p_customer_ids, '{}')) > 200 or cardinality(coalesce(p_numbers, '{}')) > 50 then raise exception 'TOO_MANY' using errcode = '22023'; end if;
  select jsonb_object_agg(c.id, jsonb_build_object(
      'call', case when c.do_not_contact or c.do_not_call then 'opted_out' else public.zella_consent_latest(p_business_id, c.id, c.digits, c.mail, 'call', 'transactional') end,
      'sms', case when c.do_not_contact or c.do_not_sms then 'opted_out' else public.zella_consent_latest(p_business_id, c.id, c.digits, c.mail, 'sms', 'transactional') end,
      'email', case when c.do_not_contact or c.do_not_email then 'opted_out' else public.zella_consent_latest(p_business_id, c.id, c.digits, c.mail, 'email', 'transactional') end))
    into v_people
    from (select k.id, k.do_not_contact, k.do_not_call, k.do_not_sms, k.do_not_email, public.zella_digits(k.phone) digits, lower(k.email) mail
            from public.customers k where k.business_id = p_business_id and k.id = any (p_customer_ids)) c;
  if cardinality(coalesce(p_numbers, '{}')) > 0 then
    with n as (select distinct x as number, public.zella_digits(x) as digits from unnest(p_numbers) x where public.zella_digits(x) is not null),
    held as (select k.id, public.zella_digits(k.phone) as digits, lower(k.email) as mail, k.do_not_contact or k.do_not_call as no_call, k.do_not_contact or k.do_not_sms as no_sms
               from public.customers k where k.business_id = p_business_id and k.phone is not null and public.zella_digits(k.phone) in (select n.digits from n)),
    theirs as (select h.digits, bool_or(h.no_call or public.zella_consent_latest(p_business_id, h.id, h.digits, h.mail, 'call', 'transactional') = 'opted_out') as no_call,
                      bool_or(h.no_sms or public.zella_consent_latest(p_business_id, h.id, h.digits, h.mail, 'sms', 'transactional') = 'opted_out') as no_sms from held h group by 1)
    select jsonb_object_agg(n.number, jsonb_build_object(
        'call', case when t.no_call then 'opted_out' else public.zella_consent_latest(p_business_id, null, n.digits, null, 'call', 'transactional') end,
        'sms', case when t.no_sms then 'opted_out' else public.zella_consent_latest(p_business_id, null, n.digits, null, 'sms', 'transactional') end))
      into v_numbers from n left join theirs t on t.digits = n.digits;
  end if;
  return jsonb_build_object('people', coalesce(v_people, '{}'), 'numbers', coalesce(v_numbers, '{}'));
end $$;

revoke all on function public.zella_contact_choices(uuid,uuid[],text[]) from public, anon, authenticated, service_role;
grant execute on function public.zella_contact_choices(uuid,uuid[],text[]) to authenticated;
do $$ begin
  if md5(pg_get_functiondef('public.zella_contact_choices(uuid,uuid[],text[])'::regprocedure)) <> 'e4b5b26eeb2b452a255b7bdcb83d7263' then
    raise exception 'VERSION_MISMATCH: zella_contact_choices is not this file''s version (%)', md5(pg_get_functiondef('public.zella_contact_choices(uuid,uuid[],text[])'::regprocedure));
  end if;
end $$;
commit;
