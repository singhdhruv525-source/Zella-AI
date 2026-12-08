-- Zella Voice: ticket-scoped, time-limited, read only support access to one business, visible to it and audited, with
-- its email M13 (owner decision AA32; C5, C6; rules SUP-1, SUP-2, TEN-5, TEN-6, SEC-17, DB-13, NN-3, AUT-3).
-- Before: support could reveal a business's contact details with a reason only (business_contacts_reveal), with no
-- ticket, no time limit and nothing the business saw. This file does not change that route: the legacy reveal
-- (owner-provision-business, businesses.manage, BIZ-22) stays as it is and still needs the owner's approval to deploy;
-- before it is deployed the owner decides whether it moves onto these grants or is removed.
-- Now:
--   support_access_grants (tenant owned): one row per opening. The ticket must be a support ticket of the same business
--     (composite foreign key, TEN-5), still open; a reason (10 to 300 characters); the areas opened (transcripts,
--     contact_details: C6's list; recordings stay off, P4); who opened it; it lasts exactly 2 hours (expires_at); it
--     can be closed early. Row security on: the business's active owners and admins read their own grants.
--   zella_support_access_open(p_business, p_ticket, p_areas, p_reason): platform admins with support.manage and two step
--     sign in only; no prior approval (AA32). Audited (support.access_opened). Queues M13 to the business's owners in
--     the same transaction (key email:M13:<grant>): the ticket reference, the areas, from and until on the business's
--     own clock (AA21, AA27), and the reason.
--   zella_support_access_read(p_grant, p_area, p_limit, p_offset): read only. Only the admin who opened it, still
--     holding support.manage, two step sign in, while the grant is open and not expired, for an area it covers. Every
--     view is audited first (support.access_viewed: grant, area, page, rows), in the same transaction; at most 50 rows.
--       transcripts      calls with a transcript: when, summary, transcript
--       contact_details  customers: name, phone, email
--   zella_support_access_close(p_grant, p_reason): an active owner of that business (signed in), or the admin who
--     opened it. Audited (support.access_closed). Closing again changes nothing.
--   zella_support_access_list(p_business): the business's owners and admins see every grant of their business
--     (open, closed or expired), newest first, at most 50.
-- Impersonation (M14) stays not built (C5, SUP-2).
-- Dependencies: sql/zella_email_must.sql (this branch). Absent or a different version: VERSION_MISMATCH.
-- Who can do what after it: support.manage admins open and read (their own grants); owners and admins of the business
--   see its grants; owners close them. Nothing else.
-- Version guard (DB-3): the email call point the version this file was written against; every function absent or this
--   file's; a different support_access_grants refuses. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M13 section). Rollback: sql/rollback/zella_support_access_rollback.sql (exact;
--   refused once a grant exists: grants are the audit trail of support access; queued emails are kept).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_email_people(uuid,text[],uuid)": ["f9585a8782e2d3c79a52c91cc8171369", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"]
  }';
  owned constant jsonb := '{
    "public.zella_support_access_open(uuid,uuid,text[],text)": "0f847ad186f4c9a6c67357b0e8c72d6d",
    "public.zella_support_access_read(uuid,text,integer,integer)": "5cbb085c944643888cf14931070fd6c0",
    "public.zella_support_access_close(uuid,text)": "1f112ec512d282404da599ea39f82bba",
    "public.zella_support_access_list(uuid)": "0197b510efe95e4da168773ecc62603c"
  }';
begin
  if to_regclass('public.support_tickets') is null or to_regprocedure('public.zella_admin_require(text)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: support_tickets or the admin helpers are missing';
  end if;
  for s in select jsonb_object_keys(needs) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) <> needs -> s ->> 0 then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against: apply % first', s, needs -> s ->> 1;
    end if;
  end loop;
  if to_regclass('public.support_access_grants') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.support_access_grants') and objsubid = 0 and description like 'Zella Voice: ticket-scoped support access%') then
    raise exception 'VERSION_MISMATCH: a different support_access_grants already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

create unique index if not exists support_tickets_id_business_key on public.support_tickets (id, business_id);

create table if not exists public.support_access_grants (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  ticket_id uuid not null,
  areas text[] not null check (cardinality(areas) between 1 and 2 and areas <@ array['transcripts', 'contact_details']),
  reason text not null check (length(reason) between 10 and 300),
  opened_by uuid not null,
  opened_at timestamptz not null default now(),
  expires_at timestamptz not null,
  closed_at timestamptz,
  closed_by uuid,
  close_reason text check (close_reason is null or length(close_reason) <= 300),
  constraint support_access_grants_two_hours check (expires_at = opened_at + interval '2 hours'),
  constraint support_access_grants_ticket_fk foreign key (ticket_id, business_id) references public.support_tickets (id, business_id) on delete cascade
);
comment on table public.support_access_grants is 'Zella Voice: ticket-scoped support access, read only, 2 hours, visible to the business and audited (AA32). sql/zella_support_access.sql';
create index if not exists support_access_grants_business_idx on public.support_access_grants (business_id, opened_at desc);
create index if not exists support_access_grants_ticket_idx on public.support_access_grants (ticket_id, business_id);
alter table public.support_access_grants enable row level security;
drop policy if exists support_access_grants_owner_read on public.support_access_grants;
create policy support_access_grants_owner_read on public.support_access_grants for select to authenticated using (
  exists (select 1 from public.business_members m where m.business_id = support_access_grants.business_id and m.user_id = auth.uid()
           and m.status = 'active' and m.role in ('owner', 'admin')));
revoke all on table public.support_access_grants from public, anon, authenticated, service_role;
grant select on table public.support_access_grants to authenticated, service_role;

create or replace function public.zella_support_access_open(p_business uuid, p_ticket uuid, p_areas text[], p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_admin_require('support.manage'); v_reason text := btrim(coalesce(p_reason, '')); t public.support_tickets;
  g public.support_access_grants; v_areas text[];
begin
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) not between 10 and 300 then raise exception 'REASON_REQUIRED'; end if;
  select array_agg(distinct a order by a) into v_areas from unnest(coalesce(p_areas, '{}')) a;
  if v_areas is null or not v_areas <@ array['transcripts', 'contact_details'] then raise exception 'INVALID_AREAS'; end if;
  select * into t from public.support_tickets where id = p_ticket and business_id = p_business;
  if t.id is null then raise exception 'TICKET_REQUIRED'; end if;
  if t.resolved_at is not null or t.status in ('closed', 'resolved') then raise exception 'TICKET_CLOSED'; end if;
  insert into public.support_access_grants (business_id, ticket_id, areas, reason, opened_by, opened_at, expires_at)
  values (p_business, t.id, v_areas, v_reason, v_uid, now(), now() + interval '2 hours') returning * into g;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, v_uid, 'support.access_opened', 'support_access_grant', g.id, null,
          jsonb_build_object('ticket', g.ticket_id, 'areas', g.areas, 'reason', g.reason, 'expires_at', g.expires_at));
  perform public.zella_business_email(p_business, 'M13', g.id::text, jsonb_build_object(
    'ticket', 'ZV ' || upper(left(replace(t.id::text, '-', ''), 8)),
    'time', public.zella_business_time_text(p_business, g.opened_at, true), 'until', public.zella_business_time_text(p_business, g.expires_at, true),
    'areas', array_to_string(array(select case a when 'transcripts' then 'Call transcripts' else 'Customer contact details' end from unnest(g.areas) a order by a desc), ' and '),
    'cause', g.reason), public.zella_email_people(p_business, array['owner']));
  return jsonb_build_object('id', g.id, 'areas', g.areas, 'opened_at', g.opened_at, 'expires_at', g.expires_at);
end $$;

create or replace function public.zella_support_access_read(p_grant uuid, p_area text, p_limit integer default 20, p_offset integer default 0) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_admin_require('support.manage'); g public.support_access_grants; v_rows jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 20), 1), 50); v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into g from public.support_access_grants where id = p_grant;
  if g.id is null or g.opened_by <> v_uid then raise exception 'NOT_ALLOWED'; end if;
  if g.closed_at is not null or g.expires_at <= now() then raise exception 'ACCESS_ENDED'; end if;
  if p_area is null or not (p_area = any (g.areas)) then raise exception 'AREA_NOT_OPEN'; end if;
  if p_area = 'transcripts' then
    select coalesce(jsonb_agg(jsonb_build_object('call_id', c.id, 'at', coalesce(c.started_at, c.created_at), 'summary', c.summary, 'transcript', c.transcript)), '[]'::jsonb) into v_rows
      from (select * from public.calls where business_id = g.business_id and transcript is not null order by created_at desc, id limit v_limit offset v_offset) c;
  else
    select coalesce(jsonb_agg(jsonb_build_object('customer_id', c.id, 'name', btrim(coalesce(c.first_name, '') || ' ' || coalesce(c.last_name, '')), 'phone', c.phone, 'email', c.email)), '[]'::jsonb) into v_rows
      from (select * from public.customers where business_id = g.business_id order by created_at desc, id limit v_limit offset v_offset) c;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (g.business_id, v_uid, 'support.access_viewed', 'support_access_grant', g.id, null,
          jsonb_build_object('area', p_area, 'limit', v_limit, 'offset', v_offset, 'rows', jsonb_array_length(v_rows)));
  return jsonb_build_object('grant_id', g.id, 'area', p_area, 'expires_at', g.expires_at, 'rows', v_rows);
end $$;

create or replace function public.zella_support_access_close(p_grant uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); g public.support_access_grants; v_owner boolean;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into g from public.support_access_grants where id = p_grant for update;
  if g.id is null then raise exception 'NOT_FOUND'; end if;
  v_owner := exists (select 1 from public.business_members m where m.business_id = g.business_id and m.user_id = v_uid and m.status = 'active' and m.role = 'owner');
  if not v_owner and not (g.opened_by = v_uid and public.zella_admin_can('support.manage')) then raise exception 'NOT_ALLOWED'; end if;
  if g.closed_at is not null or g.expires_at <= now() then return jsonb_build_object('id', g.id, 'closed', true, 'changed', false); end if;
  update public.support_access_grants set closed_at = now(), closed_by = v_uid, close_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 300)
   where id = g.id returning * into g;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (g.business_id, v_uid, 'support.access_closed', 'support_access_grant', g.id, null,
          jsonb_build_object('by', case when v_owner then 'owner' else 'support' end, 'reason', g.close_reason));
  return jsonb_build_object('id', g.id, 'closed', true, 'changed', true, 'closed_at', g.closed_at);
end $$;

create or replace function public.zella_support_access_list(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = auth.uid()
                                          and m.status = 'active' and m.role in ('owner', 'admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'ticket', 'ZV ' || upper(left(replace(g.ticket_id::text, '-', ''), 8)),
      'areas', g.areas, 'reason', g.reason, 'opened_at', g.opened_at, 'expires_at', g.expires_at, 'closed_at', g.closed_at,
      'state', case when g.closed_at is not null then 'closed' when g.expires_at <= now() then 'expired' else 'open' end,
      'views', (select count(*) from public.audit_logs a where a.entity_id = g.id and a.action = 'support.access_viewed')) order by g.opened_at desc)
    from (select * from public.support_access_grants where business_id = p_business order by opened_at desc limit 50) g), '[]'::jsonb);
end $$;

revoke all on function public.zella_support_access_open(uuid, uuid, text[], text), public.zella_support_access_read(uuid, text, integer, integer),
  public.zella_support_access_close(uuid, text), public.zella_support_access_list(uuid) from public, anon;
grant execute on function public.zella_support_access_open(uuid, uuid, text[], text), public.zella_support_access_read(uuid, text, integer, integer),
  public.zella_support_access_close(uuid, text), public.zella_support_access_list(uuid) to authenticated, service_role;

commit;
