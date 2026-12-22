-- Zella Voice: a provider event that maps to no business, or to more than one, is kept and alerted, never dropped
-- (tenant isolation audit F-11; TEN-12, REQ-COM-ISO-01, AUT-4, NN-8).
-- WHY: an email to an address no business owns was answered no_business and forgotten; a call to an unknown number was
--   refused with no trace; a text to an unknown number raised an alert, but the sender of a STOP was not kept anywhere.
-- WHAT IT ADDS: public.quarantined_events (server only: row security, no grants, the two step sign in policy) and
--   zella_quarantine_event(), the one writer: one row per provider event (a repeat is counted), one grouped alert
--   'event_quarantined' that never holds a number; a STOP nobody could record has its own urgent alert. Never the message text
--   (PRV-7). The sender is masked, except for such a STOP, whose number is needed to honour it. More than 500 events an hour from one provider are counted by
--   the alert and not stored; a STOP always is.
-- WHAT IT CHANGES (one block each, nothing else in them):
--   zella_receive_inbound_email   the no_business answer first keeps the event (unknown_address, or business_inactive for a
--                                 suspended or closed business)
--   zella_record_inbound_call     the unknown_business answer first keeps it (unknown_number, two_businesses); a paused
--                                 number or a suspended or closed business is refused as before
--   zella_receive_inbound_sms     its two quarantined answers also keep a row
--   zella_erase_customer          also clears the person's number from kept events that name the business (PRV-5), after
--                                 recording a waiting STOP as an opt out there (zella_quarantine_erase, new)
--   Every answer to the caller is the same as before.
-- HOW LONG: zella_quarantine_sweep (new, pg_cron, daily at 4:29) deletes a kept event 90 days after it last came in, unless its
--   business is on a legal hold. The table is in no export: it has no business_id and nobody but the database reads it.
-- VERSION GUARD (DB-3): each function is production's or this file's, the new ones absent or this file's. Originals in
--   zella_function_archive. Read committed, zella_schema_change lock, safe to run twice (DB-2).
-- TESTS: tests/tenant_isolation_fixes/run.sh, tests/tenant_isolation/run.sh (F-11). Isolated Postgres only.
-- ROLLBACK: sql/rollback/zella_quarantined_events_rollback.sql (exact; refuses while the table holds events: they may be opt outs).
-- DEPLOY: with the owner's approval (NN-4). Database only.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$ begin
  if to_regclass('public.quarantined_events') is not null and (select string_agg(attname, ',' order by attnum) from pg_attribute
       where attrelid = to_regclass('public.quarantined_events') and attnum > 0 and not attisdropped)
     <> 'id,provider,event_type,raw_ref,reason,claimed_business_id,mapped_business_id,recipient,sender,stop_keyword,status,occurrences,first_seen_at,last_seen_at' then
    raise exception 'VERSION_MISMATCH: a different quarantined_events table already exists';
  end if;
end $do$;
-- the new functions: absent, or exactly this file's
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_quarantine_event(text,text,text,text,text,text,text,uuid,uuid,boolean)', '2b91b899a6a073d4a27f3cbd95dbd1e2'),
      ('public.zella_quarantine_erase(uuid,uuid)', '7f494405ddebaae4fb5568073263b013'),
      ('public.zella_quarantine_sweep()', 'be78289fbbe6a1b1e7f0d526efb29707')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', e.sig;
    end if;
  end loop;
end $do$;
create table if not exists public.quarantined_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider ~ '^[a-z0-9_]{1,30}$'),
  event_type text not null check (event_type ~ '^[a-z_]+\.[a-z_]+$'),
  raw_ref text not null check (length(raw_ref) between 1 and 300),
  reason text not null check (reason ~ '^[a-z][a-z0-9_]{0,60}$'),
  claimed_business_id uuid,
  mapped_business_id uuid,
  recipient text check (length(recipient) <= 320),
  sender text check (length(sender) <= 320),
  stop_keyword text check (stop_keyword ~ '^[A-Z]{1,20}$'),
  status text not null default 'open' check (status in ('open', 'resolved')),
  occurrences integer not null default 1,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  constraint quarantined_events_once unique (provider, event_type, raw_ref)
);
alter table public.quarantined_events enable row level security;
revoke all on public.quarantined_events from public, anon, authenticated, service_role;
do $do$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'quarantined_events' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.quarantined_events as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $do$;
create index if not exists quarantined_events_open_idx on public.quarantined_events (last_seen_at desc) where status = 'open';
comment on table public.quarantined_events is 'Zella Voice: provider events that map to no business, or to more than one (TEN-12): kept for a person, never assigned by guesswork. Server only; no message text, and a full sender only for a STOP.';
create or replace function public.zella_quarantine_event(p_provider text, p_event_type text, p_raw_ref text, p_reason text,
  p_recipient text default null, p_sender text default null, p_stop_keyword text default null,
  p_claimed uuid default null, p_mapped uuid default null, p_alert boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare
  v_id uuid; v_new boolean := false; v_ref text; v_stop text := public.zella_sms_stop_keyword(p_stop_keyword);
  v_sender text := left(nullif(trim(coalesce(p_sender, '')), ''), 320);
begin
  -- with no reference of the provider's own, the same event is told by what it carried
  v_ref := left(coalesce(nullif(trim(coalesce(p_raw_ref, '')), ''),
                'none:' || md5(concat_ws('|', p_recipient, p_sender, p_stop_keyword, date_trunc('minute', now())))), 300);
  update public.quarantined_events set occurrences = occurrences + 1, last_seen_at = now()
   where provider = p_provider and event_type = p_event_type and raw_ref = v_ref returning id into v_id;
  -- a flood is counted by the alert, not stored row by row; a STOP is always stored (NN-8)
  if v_id is null and (v_stop is not null or public.zella_rate_limit('quarantine:' || p_provider, 500, 3600)) then
    insert into public.quarantined_events (provider, event_type, raw_ref, reason, claimed_business_id, mapped_business_id, recipient, sender, stop_keyword)
    values (p_provider, p_event_type, v_ref, p_reason, p_claimed, p_mapped, left(nullif(trim(coalesce(p_recipient, '')), ''), 320),
            -- the whole number only while a person still has to act on a STOP with it
            case when v_stop is not null and p_alert then v_sender else public.zella_admin_mask(v_sender) end, v_stop)
    on conflict on constraint quarantined_events_once do update set occurrences = quarantined_events.occurrences + 1, last_seen_at = now()
    returning id, occurrences = 1 into v_id, v_new;
  end if;
  if p_alert then
    perform public.zella_platform_alert('event_quarantined',
      case when v_stop is not null then 'A STOP could not be tied to a business' else 'A message or call could not be tied to a business' end,
      case when v_stop is not null then 'Someone asked to stop texts and no opt out was recorded for a business from it. Find who texted them and record it.'
           else 'It is kept and was not given to any business. Check the number or address it was sent to.' end,
      case when v_stop is not null then 'urgent' when p_reason = 'business_inactive' then 'info' else 'warning' end, null,
      case when v_stop is not null then 'stop:' || coalesce(v_id::text, v_ref) else p_provider || ':' || p_reason end,
      jsonb_strip_nulls(jsonb_build_object('quarantine_id', v_id, 'provider', p_provider, 'reason', p_reason)));
  end if;
  return jsonb_build_object('id', v_id, 'new', v_new);
end $function$;
create or replace function public.zella_quarantine_erase(p_business_id uuid, p_customer_id uuid) returns integer
language plpgsql security definer set search_path to 'public' as $function$
declare v_phone text; v_email text; q record; n integer := 0;
begin
  -- PRV-5: called by zella_erase_customer before it clears the customer: this person's number in a kept event that names
  -- this business. A STOP still waiting is first recorded as an opt out here, so erasing never undoes it (NN-8)
  select public.zella_digits(c.phone), lower(nullif(trim(c.email), '')) into v_phone, v_email from public.customers c where c.id = p_customer_id and c.business_id = p_business_id;
  for q in select * from public.quarantined_events e where p_business_id in (e.claimed_business_id, e.mapped_business_id)
              and ((length(v_phone) >= 10 and public.zella_digits(e.sender) = v_phone)
                   or e.sender in (public.zella_admin_mask(v_phone), public.zella_admin_mask(v_email))) for update loop
    if q.stop_keyword is not null and q.status = 'open' and public.zella_digits(q.sender) = v_phone then
      -- written here, not through zella_record_consent: that refuses a signed in person a customer's own keyword
      insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, keyword, evidence)
      select p_business_id, p_customer_id, v_phone, 'sms', u, 'opted_out', 'inbound_sms_keyword', q.stop_keyword, jsonb_build_object('quarantine_id', q.id)
        from unnest(array['marketing', 'transactional']) u;
    end if;
    update public.quarantined_events set sender = null where id = q.id;
    n := n + 1;
  end loop;
  return n;
end $function$;
create or replace function public.zella_quarantine_sweep() returns integer
language plpgsql security definer set search_path to 'public' as $function$
declare n integer;
begin
  -- a kept event is deleted 90 days after it last came in (PRV-4), the window in which a STOP reaches everyone who texted
  -- the person; not while its business is on a legal hold
  delete from public.quarantined_events e where e.last_seen_at < now() - interval '90 days'
     and not (e.mapped_business_id is not null and coalesce(public.zella_retention_on_hold(e.mapped_business_id), false))
     and not (e.claimed_business_id is not null and coalesce(public.zella_retention_on_hold(e.claimed_business_id), false));
  get diagnostics n = row_count;
  return n;
end $function$;
revoke all on function public.zella_quarantine_event(text,text,text,text,text,text,text,uuid,uuid,boolean), public.zella_quarantine_erase(uuid,uuid), public.zella_quarantine_sweep() from public, anon, authenticated, service_role;
do $do$
declare e record; d text; v_live text; v_skip boolean := false;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
    (1, 'public.zella_receive_inbound_email(text,jsonb)', 'd9ab498e48124d06b0f899c1959e1459', '0cd356b322b3e8e9b4aa9c84812a0408', true, true,
     $o$  if v_biz is null then return jsonb_build_object('result', 'no_business'); end if;$o$,
     $n$  if v_biz is null then
    -- zella_quarantined_events (TEN-12): kept for a person and alerted, never dropped or guessed
    v_to := case when jsonb_typeof(m -> 'to') = 'array' then m -> 'to' ->> 0 when jsonb_typeof(m -> 'to') = 'string' then m ->> 'to' end;
    select b.id into v_biz from public.businesses b where b.inbound_email_token = substring(lower(v_to) from '(?:^|[<[:space:]])([a-z0-9]{12}|[a-f0-9]{32})@');
    perform public.zella_quarantine_event('resend', 'email.received', v_mid,
      case when v_biz is null then 'unknown_address' else 'business_inactive' end, v_to, v_from, null, null, v_biz);
    return jsonb_build_object('result', 'no_business');
  end if;$n$),
    (2, 'public.zella_record_inbound_call(text,text,text,text,timestamp with time zone,timestamp with time zone,integer,text,text,text,text,boolean)', '0433ab15543896cf928ce57e09803140', 'd470d7f1e5fd1311b75c641a6d3a7242', true, true,
     $o$  if v_biz is null then return 'unknown_business'; end if;$o$,
     $n$  if v_biz is null then
    -- zella_quarantined_events (TEN-12): a number no business has, or one two businesses have; a known number that is
    -- paused, or whose business is suspended or closed, is refused as before
    if (select count(distinct n.business_id) from public.business_phone_numbers n
         where n.e164 = public.zella_normalize_e164(p_called_number) or n.vapi_phone_number_id = nullif(p_vapi_phone_number_id, '')) <> 1 then
      perform public.zella_quarantine_event('vapi', 'call.ended', p_provider_call_id,
        case when exists (select 1 from public.business_phone_numbers n where n.e164 = public.zella_normalize_e164(p_called_number)) then 'two_businesses' else 'unknown_number' end,
        p_called_number, v_phone);
    end if;
    return 'unknown_business';
  end if;$n$),
    (3, 'public.zella_receive_inbound_sms(text,text,text,text)', 'bebfccdb3557921a25fd7c8b78aa89f1', '1fc7b9ecb9a0e4789d55f7a5fd8f93a4', true, false,
     $o$    perform public.zella_platform_alert('inbound_text_shared_number',$o$,
     $n$    perform public.zella_quarantine_event('telnyx', 'message.received', p_provider_message_id, 'shared_number', v_e164, coalesce(v_from, p_from), null, null, null, false);
    perform public.zella_platform_alert('inbound_text_shared_number',$n$),
    (4, 'public.zella_receive_inbound_sms(text,text,text,text)', 'bebfccdb3557921a25fd7c8b78aa89f1', '1fc7b9ecb9a0e4789d55f7a5fd8f93a4', false, true,
     $o$    perform public.zella_platform_alert('inbound_text_unmapped',$o$,
     $n$    -- zella_quarantined_events: kept too, and a STOP raises its own urgent alert with the sender kept (NN-8)
    perform public.zella_quarantine_event('telnyx', 'message.received', p_provider_message_id, 'unknown_number', v_e164, coalesce(v_from, p_from), k, null, null, k is not null);
    perform public.zella_platform_alert('inbound_text_unmapped',$n$),
    (5, 'public.zella_erase_customer(uuid,uuid)', '972a3f6cad165091985dcca399d6e217', '25fc9e8fe9a4ccd6db286d193dc1769d', true, true,
     $o$  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
$o$,
     $n$  perform public.zella_erase_customer_records(p_business_id, p_customer_id);
  perform public.zella_quarantine_erase(p_business_id, p_customer_id);   -- zella_quarantined_events: a kept text or call of theirs
$n$)) v(n, sig, base, want, first, last, o, w) order by n loop
    if e.first then
      if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
      d := pg_get_functiondef(e.sig::regprocedure);
      v_live := md5(d);
      v_skip := v_live = e.want;   -- already this file's
      if not v_skip then
        if v_live <> e.base then raise exception 'VERSION_MISMATCH: % is not production''s version (md5 %)', e.sig, v_live; end if;
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_quarantined_events', e.sig, d, v_live)
        on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
      end if;
    end if;
    continue when v_skip;
    if (length(d) - length(replace(d, e.o, ''))) / length(e.o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', e.sig; end if;
    d := replace(d, e.o, e.w);
    if e.last then
      execute d;
      if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'PATCH_FAILED: %', e.sig; end if;
    end if;
  end loop;
end $do$;
do $do$ begin
  if to_regnamespace('cron') is null then return; end if;
  if not exists (select 1 from cron.job where jobname = 'zella_quarantine_sweep') then
    perform cron.schedule('zella_quarantine_sweep', '29 4 * * *', 'select public.zella_quarantine_sweep()');
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_quarantined_events', 'created: cron zella_quarantine_sweep', 'created by this migration', md5('created')) on conflict (migration, signature) do nothing;
  end if;
end $do$;
commit;
