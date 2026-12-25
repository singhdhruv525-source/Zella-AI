-- Zella Voice: what the Integrations tab of Settings asks for itself (D-387; NN-6, TEN-9, PRV-1). It only adds four functions: no table, column, policy,
-- index or existing function is changed. Two of them read, two write through what is there already.
-- Rules DB-2 (safe to run twice), DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights), DB-13 (the audit record).
--   1. zella_integrations_overview(business): leads received in 30 days by the service they came through, the last sync, the newest 10 activity lines and
--      the other CRM the business named. Only what is recorded with a time: accepted lead_submissions by channel, the calendar's own sync times and its
--      queue, reviews, the audit record of connections made and ended. 30 days are today and the 29 days before it on the business's own clock.
--      No customer's name, phone or email, and never a provider's error text: a calendar whose sign in ended is only "calendar_error".
--   2. zella_other_crm_save(business, name): the CRM the business uses today, in businesses.setup_data ("other_crm"), where the review link, the message
--      policy and the call content choice already are. No new column or table: the business's row carries it, so its export has it and its purge takes it.
--      A name of at most 60 characters with no control character; nothing or blank clears it. Refused while the plan is unpaid, as every Settings write
--      to that row (zella_payment_stop_guard, D-124). Written to audit_logs (other_crm_changed).
--   3. zella_integration_request(business, text): a note of 1 to 500 characters that becomes a support ticket through zella_business_request, the one way
--      a business makes one (a feature request, so every rule of it holds: allowed while unpaid, D-132; its audit record), then marked metadata.tag =
--      'integration_request'. No member can write that mark another way. The same person sending the same words again within 10 minutes gets the request
--      already made (the rule for a form sent twice, sql/zella_form_lead_match.sql).
--   4. zella_admin_integration_asks(): for Zella Voice admins, the CRMs named with how many businesses name each (the same name in other capitals is one,
--      shown as most businesses wrote it; a cancelled business is not counted) and the newest 20 integration requests that are still open.
-- Who: 1, 2 and 3 are for the business's owner or Admin, the row "Lead sources, integrations" of ARCHITECTURE section 27 (a manager has no integrations),
-- with the second step when they have one. 4 is for a Zella Voice admin who may see businesses (businesses.view, what Operations, Integrations asks for),
-- with the second step. Everyone else: NOT_ALLOWED.
-- Verify: tests/integrations_page/run.sh (isolated database only). Rollback: sql/rollback/zella_integrations_page_rollback.sql. Needs the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_integrations_overview', 'zella_other_crm_save', 'zella_integration_request', 'zella_admin_integration_asks'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare r record; v_new text := pg_temp.newsum(); v_gone text;
begin
  -- what these are built on: who may (the settings check, the second step, the admin's permission), the business's clock, the one function that makes a
  -- business's support ticket, and the guard that refuses a write to the business's row while the plan is unpaid
  for r in select * from (values
/*deps*/
  ('public.zella_can_change_settings(uuid)', '9d7c49019064ff1dbbcd54cf2e001a66'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_admin_can(text)', '4f83b60873253279ab837f925db615c9'),
  ('public.zella_subject_time_zone(uuid,uuid)', '2807ee58552e0d33dd84c1eab7ed3663'),
  ('public.zella_business_request(uuid,text,text,text,jsonb)', 'd0d536e074398c1f061244ceb38c4ac5'),
  ('public.zella_payment_stop_guard()', '33e468cdca4f107ce88ec5d4a61a73f7')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  -- every column these functions read or write is there (a function body is only checked when it runs)
  select string_agg(x.t || '.' || x.c, ', ') into v_gone
    from (values ('businesses', 'setup_data'), ('businesses', 'cancelled_at'), ('lead_submissions', 'channel'), ('lead_submissions', 'status'), ('lead_submissions', 'created_at'),
                 ('calendar_connections', 'connected_at'), ('calendar_connections', 'last_pushed_at'), ('calendar_connections', 'last_pulled_at'), ('calendar_connections', 'status'),
                 ('calendar_sync_queue', 'completed_at'), ('calendar_sync_queue', 'appointment_id'), ('calendar_sync_queue', 'action'), ('integrations', 'last_synced_at'),
                 ('integrations', 'integration_type'), ('staff_notifications', 'kind'), ('reviews', 'reviewed_at'), ('reviews', 'rating'), ('website_forms', 'created_at'),
                 ('audit_logs', 'old_data'), ('audit_logs', 'new_data'), ('support_tickets', 'metadata'), ('support_tickets', 'description'), ('support_tickets', 'created_by')) x(t, c)
   where not exists (select 1 from pg_attribute a where a.attrelid = to_regclass('public.' || x.t) and a.attname = x.c and not a.attisdropped);
  if v_gone is not null then raise exception 'VERSION_MISMATCH: % is not there', v_gone; end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.businesses'::regclass and tgname = 'zella_payment_stop_guard' and tgenabled = 'O') then
    raise exception 'VERSION_MISMATCH: the payment stop guard is not on public.businesses';
  end if;
  if v_new not like '0 %' and v_new <> '4 d1db8234ee3672e3207998e613750729' then
    raise exception 'VERSION_MISMATCH: a function of this file is there in another version';
  end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 1. The page's own figures. A lead is a submission that was accepted, counted for the service it came through: the website form, the chat box (it uses
-- the form's key), Google Ads lead forms, Facebook and Instagram lead ads. Anything else that makes a customer (a call, a walk in) is not a connection.
-- Activity, newest first, at most 10, of the same 30 days:
--   calendar_synced  one line a day for the calendar connected now: the latest moment it synced that day (an appointment copied or removed, or its busy
--                    times read) and how many appointments were copied to a calendar for the first time (one copied before is a change, not one added)
--   calendar_error   a calendar whose sign in ended and that is still waiting to be connected again, at the moment its owners were told
--   lead             one line a day for each service: how many arrived. No name: who sees a customer's details by role is not decided (D-381)
--   review           one line a day: how many Google reviews were written that day, and the stars when it is one
--   connected, disconnected   from the audit record (calendar, mailbox, domain, Google Business Profile, Google Ads key, store, a removed integration)
--                    and, where nothing writes one, the row's own time (a website form made, a Facebook and Instagram record added)
create or replace function public.zella_integrations_overview(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_from timestamptz; v_out jsonb;
begin
  -- the row "Lead sources, integrations": an owner or Admin of this business (as zella_website_forms), with the second step when they have one
  if auth.uid() is null or not public.zella_can_change_settings(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_tz := public.zella_subject_time_zone(p_business_id);
  v_from := ((now() at time zone v_tz)::date - 29)::timestamp at time zone v_tz;   -- the first moment of the day 29 days ago, there

  with lead as (
    select s.created_at as at, case lower(s.channel) when 'website' then 'website_form' when 'website_chat' then 'website_chat' when 'google_ads' then 'google_ads'
                                 when 'google' then 'google_ads' when 'facebook' then 'facebook_instagram' when 'instagram' then 'facebook_instagram' end as service
      from public.lead_submissions s where s.business_id = p_business_id and s.status = 'accepted' and s.created_at >= v_from),
  cal as (   -- a business has one calendar; one that was disconnected is no connection
    select c.status, c.connected_at, greatest(c.last_pushed_at, c.last_pulled_at) as synced_at,
           case c.provider when 'google' then 'google_calendar' when 'outlook' then 'outlook_calendar' end as service
      from public.calendar_connections c where c.business_id = p_business_id and c.status <> 'disconnected'),
  intg as (   -- as the page reads these records: lead ads on Facebook and Instagram (never messaging, D-39) and the store
    select i.created_at, i.status, i.last_synced_at,
           case when lower(i.provider) like '%whatsapp%' then null when lower(i.provider) ~ '(meta|facebook|instagram)' then 'facebook_instagram'
                when i.integration_type = 'store' or lower(i.provider) like '%shopify%' then 'shopify' end as service
      from public.integrations i where i.business_id = p_business_id),
  ev (at, kind, service, n, detail) as (
    select max(x.at), 'calendar_synced', x.service, sum(x.n)::bigint, null::text
      from (select q.completed_at as at, c.service,
                   case when q.action = 'upsert' and not exists (select 1 from public.calendar_sync_queue e where e.business_id = p_business_id and e.appointment_id = q.appointment_id
                                  and e.action = 'upsert' and e.status = 'done' and (e.completed_at, e.id) < (q.completed_at, q.id)) then 1 else 0 end as n
              from cal c join public.calendar_sync_queue q on q.business_id = p_business_id and q.status = 'done' and q.completed_at >= greatest(c.connected_at, v_from)
            union all
            select c.synced_at, c.service, 0 from cal c where c.synced_at >= v_from) x
     group by x.service, (x.at at time zone v_tz)::date
    union all
    select (select max(s.created_at) from public.staff_notifications s where s.business_id = p_business_id and s.kind = 'calendar_disconnected' and s.created_at >= c.connected_at),
           'calendar_error', c.service, null::bigint, null::text
      from cal c where c.status = 'error'
    union all
    select max(l.at), 'lead', l.service, count(*), null::text from lead l group by l.service, (l.at at time zone v_tz)::date
    union all
    select max(r.reviewed_at), 'review', 'google_business_profile', count(*),
           case when count(*) = 1 and max(r.rating) is not null then max(r.rating) || case when max(r.rating) = 1 then ' star' else ' stars' end end
      from public.reviews r where r.business_id = p_business_id and r.provider = 'google' and r.reviewed_at >= v_from and r.reviewed_at <= now()
     group by (r.reviewed_at at time zone v_tz)::date
    union all
    select a.created_at, x.e[1], x.e[2], null::bigint, null::text
      from public.audit_logs a
     cross join lateral (select case a.action
         when 'calendar_connected' then array['connected', case a.new_data ->> 'provider' when 'google' then 'google_calendar' when 'outlook' then 'outlook_calendar' end]
         when 'calendar_disconnected' then array['disconnected', case a.old_data ->> 'provider' when 'google' then 'google_calendar' when 'outlook' then 'outlook_calendar' end]
         when 'business_email.mailbox_connected' then array['connected', case a.new_data ->> 'mailbox_provider' when 'gmail' then 'gmail' when 'outlook' then 'outlook_mail' end]
         when 'business_email.domain_verified' then array['connected', 'own_domain']
         when 'business_email.disconnected' then array['disconnected', case when a.old_data ->> 'route' = 'domain' then 'own_domain' when a.old_data ->> 'mailbox_provider' = 'gmail' then 'gmail'
                                                                      when a.old_data ->> 'mailbox_provider' = 'outlook' then 'outlook_mail' end]
         when 'google_profile.connected' then array['connected', 'google_business_profile']
         when 'google_profile.disconnected' then array['disconnected', 'google_business_profile']
         when 'google_lead_key_created' then array['connected', case when a.new_data ->> 'replaced_hint' is null then 'google_ads' end]   -- a key replaced is no new connection
         when 'google_lead_key_revoked' then array['disconnected', 'google_ads']
         when 'store_connected' then array['connected', 'shopify']
         when 'store_disconnected' then array['disconnected', 'shopify']
         when 'integration.remove' then array['disconnected', case when lower(a.old_data ->> 'provider') like '%whatsapp%' then null
                                                                   when lower(a.old_data ->> 'provider') ~ '(meta|facebook|instagram)' then 'facebook_instagram'
                                                                   when lower(a.old_data ->> 'provider') like '%shopify%' then 'shopify' end]
       end as e) x
     where a.business_id = p_business_id and a.created_at >= v_from
       and a.action in ('calendar_connected', 'calendar_disconnected', 'business_email.mailbox_connected', 'business_email.domain_verified', 'business_email.disconnected',
                        'google_profile.connected', 'google_profile.disconnected', 'google_lead_key_created', 'google_lead_key_revoked', 'store_connected', 'store_disconnected',
                        'integration.remove')
    union all
    select f.created_at, 'connected', 'website_form', null::bigint, null::text from public.website_forms f where f.business_id = p_business_id and f.created_at >= v_from
    union all
    select i.created_at, 'connected', i.service, null::bigint, null::text from intg i where i.service = 'facebook_instagram' and i.created_at >= v_from)
  select jsonb_build_object(
      'leads_30d', jsonb_build_object('total', (select count(*) from lead l where l.service is not null),
        'by_source', coalesce((select jsonb_agg(jsonb_build_object('source', x.service, 'count', x.n) order by x.n desc, x.service collate "C")
                                 from (select l.service, count(*) as n from lead l where l.service is not null group by 1) x), '[]'::jsonb)),
      'last_sync', (select jsonb_build_object('at', x.at, 'service', x.service)
                      from (select c.synced_at as at, c.service from cal c union all select i.last_synced_at, i.service from intg i where i.status <> 'disconnected') x
                     where x.at is not null and x.service is not null order by x.at desc, x.service collate "C" limit 1),
      'activity', coalesce((select jsonb_agg(jsonb_build_object('at', e.at, 'kind', e.kind, 'service', e.service, 'count', e.n, 'detail', e.detail) order by e.at desc, e.kind collate "C", e.service collate "C")
                              from (select * from ev v where v.service is not null and v.at >= v_from and v.at <= now() order by v.at desc, v.kind collate "C", v.service collate "C" limit 10) e), '[]'::jsonb),
      'other_crm', (select nullif(btrim(b.setup_data ->> 'other_crm'), '') from public.businesses b where b.id = p_business_id))
    into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 2. The CRM the business uses today. One short name, kept with the business's other Settings answers (businesses.setup_data), so nothing new has to be
-- exported, purged or guarded: the row's own rules cover it. The update is the member's own write to that row, so while the plan is unpaid the guard on
-- the row refuses it (PAYMENT_REQUIRED), as it refuses the review link and the message policy. Saving what is already saved writes nothing.
create or replace function public.zella_other_crm_save(p_business_id uuid, p_name text) returns jsonb
language plpgsql security definer set search_path = public as $$
-- characters nobody sees (zero width, direction marks, the byte order mark) are taken out first: the same name with and without them is one CRM
declare v text := nullif(regexp_replace(regexp_replace(coalesce(p_name, ''), '[\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]', '', 'g'), '^\s+|\s+$', '', 'g'), ''); v_old text;
begin
  if auth.uid() is null or not public.zella_can_change_settings(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  -- a name, not a text: one line of at most 60 characters with no control character (a tab or a new line in it is one)
  if v is not null and (length(v) > 60 or v ~ '[\u0001-\u001f\u007f-\u009f]') then raise exception 'BAD_INPUT'; end if;
  select nullif(b.setup_data ->> 'other_crm', '') into v_old from public.businesses b where b.id = p_business_id for update;
  if v is distinct from v_old then
    update public.businesses set setup_data = case when v is null then coalesce(setup_data, '{}'::jsonb) - 'other_crm'
                                                    else jsonb_set(coalesce(setup_data, '{}'::jsonb), '{other_crm}', to_jsonb(v)) end,
           updated_at = now()
     where id = p_business_id;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, auth.uid(), 'other_crm_changed', 'business', p_business_id, jsonb_build_object('other_crm', v_old), jsonb_build_object('other_crm', v));
  end if;
  return jsonb_build_object('other_crm', v);
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 3. A request for a connection Zella Voice doesn't have. It is a support ticket like any other a business sends from Settings, made by the one function
-- that makes them (zella_business_request, a feature request: who may, the subject, the audit record and what the Zella Voice team is told are its own),
-- so it shows in the business's own requests and in Support. The mark is metadata.tag, beside what that function writes: a member can't write to
-- support_tickets and that function puts a caller's details under metadata.details, so only this function sets it.
create or replace function public.zella_integration_request(p_business_id uuid, p_text text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := regexp_replace(coalesce(p_text, ''), '^\s+|\s+$', '', 'g'); v_id uuid;
begin
  if auth.uid() is null or not public.zella_can_change_settings(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  -- 1 to 500 characters; lines and tabs are text, any other control character is not
  if length(v) not between 1 and 500 or v ~ '[\u0001-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f]' then raise exception 'BAD_INPUT'; end if;
  -- the same words from the same person within 10 minutes are the same request (the answer was lost, or the button was pressed twice): two at once wait
  -- here, one business at a time, so the day's count below is exact
  perform pg_advisory_xact_lock(hashtextextended('zella_integration_request:' || p_business_id, 0));
  select t.id into v_id from public.support_tickets t
   where t.business_id = p_business_id and t.created_by = auth.uid() and t.metadata ->> 'tag' = 'integration_request' and t.description = v
     and t.created_at > now() - interval '10 minutes'
   order by t.created_at, t.id limit 1;
  if v_id is not null then return jsonb_build_object('ticket_id', v_id); end if;
  -- at most 10 new requests from one business in 24 hours: each is a ticket somebody reads (the audit sent 30 in a row, 25 Dec 2026). Only here:
  -- zella_business_request keeps its own rules for every other kind of request
  if (select count(*) from public.support_tickets t where t.business_id = p_business_id and t.metadata ->> 'tag' = 'integration_request'
        and t.created_at > now() - interval '24 hours') >= 10 then
    raise exception 'TOO_MANY_REQUESTS';
  end if;
  v_id := public.zella_business_request(p_business_id, 'feature', 'Integration request: ' || left(regexp_replace(v, '\s+', ' ', 'g'), 80), v, '{}'::jsonb);
  update public.support_tickets set metadata = jsonb_set(metadata, '{tag}', '"integration_request"'::jsonb) where id = v_id and business_id = p_business_id;
  if not found then raise exception 'NOT_SAVED'; end if;
  return jsonb_build_object('ticket_id', v_id);
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 4. For the Zella Voice team: which CRMs to build for, and what businesses asked for. A name counts once for each business that is not cancelled; the
-- same name in other capitals is the same CRM, shown the way most businesses wrote it. A request is the business's own note, with its business and the
-- ticket to open in Support: never who sent it. The notes are support tickets, and Support shows a ticket's words only to an admin with
-- support.manage: so does this (CodeAnt on #1021, 25 Dec 2026). An admin who only sees businesses gets the CRM counts and "requests_hidden": true,
-- with no request at all (no words, no business, no ticket), so the screen can say why and never "no requests".
create or replace function public.zella_admin_integration_asks() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_support boolean;
begin
  -- what Operations, Integrations already asks for (businesses.view), and the second step every Zella Voice admin needs
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_support := coalesce(public.zella_admin_can('support.manage'), false);
  return jsonb_build_object(
    'other_crms', coalesce((
      select jsonb_agg(jsonb_build_object('name', g.name, 'businesses', g.n) order by g.n desc, g.k collate "C")
        from (select s.k, sum(s.c)::bigint as n, (array_agg(s.name order by s.c desc, s.name collate "C"))[1] as name
                from (select lower(x.name) as k, x.name, count(*) as c
                        from (select nullif(btrim(b.setup_data ->> 'other_crm'), '') as name from public.businesses b where b.cancelled_at is null and b.setup_data ? 'other_crm') x
                       where x.name is not null group by 1, 2) s
               group by s.k) g), '[]'::jsonb),
    'requests_hidden', not v_support)
    || case when not v_support then '{}'::jsonb else jsonb_build_object(
    'requests', coalesce((
      select jsonb_agg(jsonb_build_object('ticket_id', r.id, 'business_id', r.business_id, 'business_name', r.name, 'text', r.description, 'created_at', r.created_at, 'status', r.status)
                       order by r.created_at desc, r.id)
        from (select t.id, t.business_id, b.name, t.description, t.created_at, t.status
                from public.support_tickets t join public.businesses b on b.id = t.business_id
               where t.metadata ->> 'tag' = 'integration_request' and t.status in ('open', 'in_progress')
               order by t.created_at desc, t.id limit 20) r), '[]'::jsonb)) end;
end $$;

revoke all on function public.zella_integrations_overview(uuid), public.zella_other_crm_save(uuid, text), public.zella_integration_request(uuid, text),
  public.zella_admin_integration_asks() from public, anon, authenticated, service_role;
grant execute on function public.zella_integrations_overview(uuid), public.zella_other_crm_save(uuid, text), public.zella_integration_request(uuid, text),
  public.zella_admin_integration_asks() to authenticated;
commit;
