-- Zella Voice: who may be called, texted or emailed (NN-8, PRN-1, REQ-COM-ISO-03).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights).
-- Purpose: a Call, Text or Email link in the CRM opens the team member's own phone or mail app, so no check runs when it is used. Each page kept its
-- own reading of the customer's switches (Home and Check ins kept none), and none but Messages read the consent record. This answers it once, by
-- the rule sending itself keeps (zella_can_contact): the customer's switches, then zella_consent_latest for a service message.
--   zella_contact_choices(business, up to 200 customers, up to 50 numbers) returns {"people": {id: {call, sms, email}}, "numbers": {number: {call, sms}}},
--   each "opted_out", "opted_in" or null (nothing recorded, which allows a service message). A number or an address
--   that several customers share is closed for all of them when one of them opted out, by their switches or any record of theirs. A number asked about by itself is for a
--   caller who isn't on file: opted out when its own record says so, or when a customer with that number is. Someone of another business, or a text without digits, is left out,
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
     and (to_regprocedure(v) is null or md5(pg_get_functiondef(to_regprocedure(v))) <> '97cfe8b87d1180a50101dc2b8f2ebf21') then
    raise exception 'VERSION_MISMATCH: zella_contact_choices is not this file''s';
  end if;
end $$;

create or replace function public.zella_contact_choices(p_business_id uuid, p_customer_ids uuid[] default '{}', p_numbers text[] default '{}') returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_people jsonb; v_numbers jsonb;
begin
  perform public.zella_clients_gate(p_business_id);
  if cardinality(coalesce(p_customer_ids, '{}')) > 200 or cardinality(coalesce(p_numbers, '{}')) > 50 then raise exception 'TOO_MANY' using errcode = '22023'; end if;
  -- asked: the customers and the numbers in question. held: everyone here with one of those numbers or addresses, the asked customers themselves included.
  -- An opt out of any of them closes the number, or the address, for all who share it (review of #1006)
  with asked as (select k.id, public.zella_digits(k.phone) as digits, lower(k.email) as mail from public.customers k where k.business_id = p_business_id and k.id = any (p_customer_ids)),
  n as (select distinct x as number, public.zella_digits(x) as digits from unnest(p_numbers) x where public.zella_digits(x) is not null),
  held as materialized (select k.id, public.zella_digits(k.phone) as digits, lower(k.email) as mail, k.do_not_contact or k.do_not_call as no_call, k.do_not_contact or k.do_not_sms as no_sms, k.do_not_contact or k.do_not_email as no_email
             from public.customers k where k.business_id = p_business_id and (k.id = any (p_customer_ids)
               or public.zella_digits(k.phone) in (select a.digits from asked a where a.digits is not null union select n.digits from n) or lower(k.email) in (select a.mail from asked a where a.mail is not null))),
  says as materialized (select h.*, case when h.no_call then 'opted_out' else public.zella_consent_latest(p_business_id, h.id, h.digits, h.mail, 'call', 'transactional') end as call,
                  case when h.no_sms then 'opted_out' else public.zella_consent_latest(p_business_id, h.id, h.digits, h.mail, 'sms', 'transactional') end as sms,
                  case when h.no_email then 'opted_out' else public.zella_consent_latest(p_business_id, h.id, h.digits, h.mail, 'email', 'transactional') end as email from held h),
  by_number as (select s.digits, bool_or(s.call = 'opted_out') as no_call, bool_or(s.sms = 'opted_out') as no_sms from says s where s.digits is not null group by 1),
  by_mail as (select s.mail, bool_or(s.email = 'opted_out') as no_email from says s where s.mail is not null group by 1)
  select (select jsonb_object_agg(s.id, jsonb_build_object('call', case when d.no_call then 'opted_out' else s.call end, 'sms', case when d.no_sms then 'opted_out' else s.sms end,
                                                           'email', case when m.no_email then 'opted_out' else s.email end))
            from says s left join by_number d on d.digits = s.digits left join by_mail m on m.mail = s.mail where s.id = any (p_customer_ids)),
         (select jsonb_object_agg(n.number, jsonb_build_object(
              'call', case when d.no_call then 'opted_out' else public.zella_consent_latest(p_business_id, null, n.digits, null, 'call', 'transactional') end,
              'sms', case when d.no_sms then 'opted_out' else public.zella_consent_latest(p_business_id, null, n.digits, null, 'sms', 'transactional') end))
            from n left join by_number d on d.digits = n.digits)
    into v_people, v_numbers;
  return jsonb_build_object('people', coalesce(v_people, '{}'), 'numbers', coalesce(v_numbers, '{}'));
end $$;

revoke all on function public.zella_contact_choices(uuid,uuid[],text[]) from public, anon, authenticated, service_role;
grant execute on function public.zella_contact_choices(uuid,uuid[],text[]) to authenticated;
do $$ begin
  if md5(pg_get_functiondef('public.zella_contact_choices(uuid,uuid[],text[])'::regprocedure)) <> '97cfe8b87d1180a50101dc2b8f2ebf21' then
    raise exception 'VERSION_MISMATCH: zella_contact_choices is not this file''s version (%)', md5(pg_get_functiondef('public.zella_contact_choices(uuid,uuid[],text[])'::regprocedure));
  end if;
end $$;
commit;
