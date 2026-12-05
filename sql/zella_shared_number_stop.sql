-- Zella Voice: a STOP sent to the shared platform texting number opts the sender out of texts from EVERY business that
-- texted them from it, at once (owner decision, 5 Dec 2026, brought forward from sql/zella_texting_inbound.sql;
-- NN-8, REQ-COM-ISO-03, REQ-COM-ISO-07, TEN-3).
-- WHY: until each business texts from its own number (REQ-COM-ISO-06), every business texts from one shared number.
-- Today a text to it reaches the database only through the n8n Event Router (message.received), which handles it for
-- the one business the event names. A STOP meant for another business that texted the person was not recorded.
-- WHAT IT ADDS (new objects only; nothing existing changes):
--   1. zella_sms_stop_keyword(body): the one list of STOP words (STOP, STOPALL, UNSUBSCRIBE, CANCEL, END, QUIT; the same
--      words as zella_handle_inbound_sms_keyword), the body's keyword when it is one, else null.
--   2. zella_sms_e164(text): a number as +E.164 (10 digits = +1), else null. zella_shared_sms_number(): the shared
--      platform number (setting sms_from_number) in that form, else null.
--   3. zella_shared_number_stop(p_from, p_keyword, p_provider_message_id): the rule, moved from
--      sql/zella_texting_inbound.sql (that file now calls it; one copy, ARC-7). Every business that sent this person a
--      text FROM the shared number in the last 90 days (outbound, not a dry run or blocked, not a team alert, matched
--      on the whole +E.164 number, never only its last 10 digits; a text with no sender recorded counts as sent from
--      the shared number, so the opt-out never misses one, NN-8; a text sent only from the business's own number does
--      not count) gets the sender opted out of TEXTS only (channel sms; service and
--      marketing). Never email or calls; do-not-contact stays a separate action. No switch, module, capability, plan or
--      business status is checked: a suspended or cancelled business still records it. One alert per sender
--      (inbound_stop_shared_number; urgent when no business matched), with only the last 4 digits (PRV-7).
--   4. inbound_sms_routes (server only, one row per routed event) and zella_route_inbound_sms_event(p_event_id): the
--      Event Router's handler for message.received texts, called with the stored event id only. It checks the event is
--      an inbound text and runs it once: a second call for the same event returns the first result (repeated: true,
--      AUT-3). It runs today's handling unchanged (zella_handle_inbound_sms_keyword with the event's own business, the
--      same result), and when the text went to the shared number and is a STOP word, also the rule above.
--   FAIL SAFE NOTE (until tenant isolation finding F-07 is fixed): the event's "to" number still comes from the n8n
--   gateway's request body behind the shared gateway secret. For a STOP that can only add opt-outs, never remove one;
--   F-07 binds "to" from the provider mapping.
-- Only the server (service_role) runs the functions and reads the table. Each object must be absent or exactly this
-- file's version (VERSION_MISMATCH). Read committed only, schema change lock. Safe to run twice.
-- Apply before sql/zella_texting_inbound.sql (it needs zella_shared_number_stop) and before the n8n Event Router that
-- calls zella_route_inbound_sms_event (docs/admin/DEPLOY_ORDER.md).
-- VERIFY: select to_regprocedure('public.zella_route_inbound_sms_event(uuid)');
-- TESTS: tests/shared_number_stop/run.sh, tests/texting_sender/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_shared_number_stop_rollback.sql (refuses while another function calls the rule).
-- Rules: NN-8, TEN-3, TEN-1, ARC-7, AUT-3, AUT-4, PRV-7, DB-1 to DB-4, DB-8, SEC-5 to SEC-7.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record; cols text;
begin
  if to_regprocedure('public.zella_handle_inbound_sms_keyword(uuid,text,text)') is null
     or to_regprocedure('public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_digits(text)') is null or to_regprocedure('public.zella_setting(text,jsonb)') is null
     or to_regclass('public.automation_events') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_sms_stop_keyword(text)', '0276cafa78919152e37bccd086becb50'),
      ('public.zella_sms_e164(text)', 'fef9a91ba4db8e2acfdefb966ac3dbba'),
      ('public.zella_shared_sms_number()', '32b4edd2b9b586db9722c364afcf2e71'),
      ('public.zella_shared_number_stop(text,text,text)', '8ae0ce002081119c1c7b5542bd6d7ef8'),
      ('public.zella_route_inbound_sms_event(uuid)', 'cc0ecaaf3a1296da38b363011a47f442')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig;
    end if;
  end loop;
  if to_regclass('public.inbound_sms_routes') is not null then
    select string_agg(column_name || ':' || data_type, ',' order by ordinal_position) into cols
      from information_schema.columns where table_schema = 'public' and table_name = 'inbound_sms_routes';
    if cols is distinct from 'event_id:uuid,business_id:uuid,result:jsonb,routed_at:timestamp with time zone' then
      raise exception 'VERSION_MISMATCH: a different inbound_sms_routes table already exists';
    end if;
  end if;
end $$;

create or replace function public.zella_sms_stop_keyword(p_body text)
returns text language sql immutable set search_path = '' as $$
  select k from (select upper(regexp_replace(trim(coalesce(p_body, '')), '[^A-Za-z]', '', 'g')) k) x
   where k in ('STOP', 'STOPALL', 'UNSUBSCRIBE', 'CANCEL', 'END', 'QUIT');
$$;

create or replace function public.zella_sms_e164(p text)
returns text language plpgsql immutable set search_path = '' as $$
declare d text := regexp_replace(coalesce(p, ''), '\D', '', 'g'); v text;
begin
  v := case when ltrim(coalesce(p, '')) like '+%' then '+' || d when length(d) = 10 then '+1' || d
            when length(d) = 11 and left(d, 1) = '1' then '+' || d end;
  return case when v ~ '^\+[1-9][0-9]{7,14}$' then v end;
end $$;

create or replace function public.zella_shared_sms_number()
returns text language plpgsql stable security definer set search_path = public as $$
declare v text := regexp_replace(coalesce(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', ''), '\D', '', 'g');
begin
  return case when v = '' then null when length(v) = 10 then '+1' || v else '+' || v end;
end $$;

-- The rule (moved from sql/zella_texting_inbound.sql; only texts sent from the shared number count). p_keyword must be a STOP word; anything else is
-- refused (INVALID_INPUT) so the rule can never opt anyone out for another word.
create or replace function public.zella_shared_number_stop(p_from text, p_keyword text, p_provider_message_id text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  k text := public.zella_sms_stop_keyword(p_keyword); v_digits text := public.zella_digits(p_from);
  v_from text := public.zella_sms_e164(p_from); v_shared text := public.zella_shared_sms_number();
  v_mask text; v_ids uuid[] := '{}'; b record; v_ev jsonb;
begin
  if k is null or v_digits is null or length(v_digits) < 10 then raise exception 'INVALID_INPUT'; end if;
  v_mask := '…' || right(v_digits, 4);
  v_ev := jsonb_build_object('via', 'shared_number', 'provider_message_id', left(p_provider_message_id, 200));
  for b in select distinct m.business_id from sms_messages m
            where v_from is not null and m.direction = 'outbound' and m.created_at > now() - interval '90 days'
              and m.status not in ('dry_run', 'blocked') and coalesce(m.metadata ->> 'staff_alert', '') <> 'true'
              and public.zella_sms_e164(m.to_number) = v_from
              -- sent FROM the shared number; a text with no sender recorded counts as the shared number, and so does
              -- every text when no shared number is set, so the opt-out never misses a business (NN-8)
              and (m.from_number is null or v_shared is null or public.zella_sms_e164(m.from_number) = v_shared) loop
    perform public.zella_record_consent(b.business_id, 'sms', 'opted_out', 'inbound_sms_keyword', null, p_from, null, 'marketing', k, v_ev);
    perform public.zella_record_consent(b.business_id, 'sms', 'opted_out', 'inbound_sms_keyword', null, p_from, null, 'transactional', k, v_ev);
    v_ids := v_ids || b.business_id;
  end loop;
  perform public.zella_platform_alert('inbound_stop_shared_number', 'A STOP reached the shared texting number',
    case when cardinality(v_ids) = 0 then 'From ' || v_mask || '. No business texted this number in the last 90 days, so no opt-out could be tied to one. Check who texted them.'
         else 'From ' || v_mask || '. Opted out of texts from the ' || cardinality(v_ids) || ' business(es) that texted this number in the last 90 days.' end,
    case when cardinality(v_ids) = 0 then 'urgent' else 'warning' end, null, 'stop:' || md5(coalesce(v_from, v_digits)),
    jsonb_build_object('from', v_mask, 'business_ids', to_jsonb(v_ids), 'keyword', k));
  return jsonb_build_object('action', 'opted_out', 'scope', 'shared_number', 'businesses', cardinality(v_ids));
end $$;

-- One row per routed event: the event is handled once (AUT-3). Server only; the business is the event's own.
create table if not exists public.inbound_sms_routes (
  event_id uuid primary key references public.automation_events (id) on delete cascade,
  business_id uuid not null references public.businesses (id) on delete cascade,
  result jsonb,
  routed_at timestamptz not null default now()
);
create index if not exists inbound_sms_routes_business_idx on public.inbound_sms_routes (business_id, routed_at desc);
alter table public.inbound_sms_routes enable row level security;
revoke all on table public.inbound_sms_routes from public, anon, authenticated, service_role;
grant select on table public.inbound_sms_routes to service_role;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'inbound_sms_routes' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.inbound_sms_routes as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;

-- The Event Router's handler for an inbound text: the stored event id only; the business is the event's own.
create or replace function public.zella_route_inbound_sms_event(p_event_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare e public.automation_events; v_prev jsonb; v_res jsonb; v_from text; v_body text; k text; v_shared text;
begin
  select * into e from public.automation_events where id = p_event_id;
  if not found then raise exception 'EVENT_NOT_FOUND'; end if;
  if e.event_type <> 'message.received' or coalesce(e.payload ->> 'channel', '') <> 'sms' then raise exception 'NOT_INBOUND_SMS'; end if;
  v_from := left(trim(coalesce(e.payload ->> 'from', '')), 40); v_body := left(trim(coalesce(e.payload ->> 'body', '')), 1600);
  if v_from = '' or v_body = '' then raise exception 'INVALID_INPUT'; end if;
  insert into public.inbound_sms_routes (event_id, business_id) values (e.id, e.business_id) on conflict (event_id) do nothing;
  if not found then
    select r.result into v_prev from public.inbound_sms_routes r where r.event_id = e.id;
    return coalesce(v_prev, '{}'::jsonb) || jsonb_build_object('repeated', true);
  end if;
  -- today's handling, unchanged
  v_res := public.zella_handle_inbound_sms_keyword(e.business_id, v_from, v_body);
  -- to the shared platform number, a STOP word: also every business that texted this person (NN-8)
  k := public.zella_sms_stop_keyword(v_body); v_shared := public.zella_shared_sms_number();
  if k is not null and v_shared is not null and public.zella_sms_e164(e.payload ->> 'to') = v_shared then
    v_res := v_res || jsonb_build_object('shared_number', public.zella_shared_number_stop(v_from, k, e.provider_event_id));
  end if;
  update public.inbound_sms_routes set result = v_res where event_id = e.id;
  return v_res;
end $$;

do $$ declare s text; begin
  foreach s in array array['public.zella_sms_stop_keyword(text)', 'public.zella_sms_e164(text)', 'public.zella_shared_sms_number()',
                           'public.zella_shared_number_stop(text,text,text)', 'public.zella_route_inbound_sms_event(uuid)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', s);
    execute format('grant execute on function %s to service_role', s);
  end loop;
end $$;

commit;
