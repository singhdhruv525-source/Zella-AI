-- Zella Voice: texting registration (US 10DLC brand and campaign) recorded per business (owner decision D1,
-- 1 Dec 2026; docs/admin/ADMIN_GAPS.md #2 and #17; COM-10, COM-11). Record only: nothing here calls a provider.
-- Before: nothing stored whether a business's texting registration was submitted or approved.
-- Now:
--   - texting_registrations: one row per business (business_id is the key; no row means "not started"), with its
--     status (not_started, submitted, approved, rejected), the date of each step, the rejection reason, a provider
--     reference (brand or campaign id, text only) and who changed it last. Row security on: active members of the
--     business may read their own row; nobody writes it except the audited admin function below and the server.
--   - zella_admin_texting_registrations(p_status, p_business, p_limit, p_offset): admins with businesses.view read,
--     a page at a time (at most 200), every business with its own Zella Voice number, its registration and whether it
--     may text its customers (and why not: no_own_number, texting_registration_not_approved).
--   - zella_admin_set_texting_registration(p_business, p_status, p_reason, p_provider_reference, p_rejection_reason):
--     admins with comms.manage record a step, with a reason (and a rejection reason for rejected); audited
--     (comms.texting_registration) with the values before and after. A submission date is recorded only when a
--     submission is: an approval or rejection recorded without one leaves it empty.
-- Who can do what after it: members read their own business's row; platform admins read and record as above; the
-- server (service_role) reads it for the send path (sql/zella_texting_sender.sql).
-- Nothing existing is replaced. Each function must be absent or exactly this file's version, otherwise
-- VERSION_MISMATCH and nothing changes. Safe to run twice. Needs the owner's approval before it is applied.
-- Verify: select count(*) from public.texting_registrations; (0 after the first apply)
-- Rollback: sql/rollback/zella_texting_registration_rollback.sql. Tests: tests/texting_sender/run.sh.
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
declare f record;
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_admin_reason(text)') is null
     or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null or to_regprocedure('public.zella_is_member(uuid)') is null
     or to_regclass('public.business_phone_numbers') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_admin_texting_registrations(text,uuid,integer,integer)', '85d6da93f03560fb24b89218bbf35ea4'),
      ('public.zella_admin_set_texting_registration(uuid,text,text,text,text)', 'cced591ac6007dddb26ec1ca02f9e0b2')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig;
    end if;
  end loop;
end $$;

create table if not exists public.texting_registrations (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  status text not null default 'not_started' check (status in ('not_started', 'submitted', 'approved', 'rejected')),
  provider_reference text check (provider_reference is null or length(provider_reference) <= 100),
  submitted_at timestamptz,
  approved_at timestamptz,
  rejected_at timestamptz,
  rejection_reason text check (rejection_reason is null or length(rejection_reason) <= 300),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint texting_registrations_steps check (
    (status <> 'submitted' or submitted_at is not null)
    and (status <> 'approved' or approved_at is not null)
    and (status <> 'rejected' or (rejected_at is not null and rejection_reason is not null)))
);
comment on table public.texting_registrations is
  'Zella Voice: texting registration (10DLC) per business, record only. No row = not started. sql/zella_texting_registration.sql';
alter table public.texting_registrations enable row level security;
drop policy if exists texting_registrations_member_read on public.texting_registrations;
create policy texting_registrations_member_read on public.texting_registrations for select to authenticated
  using (public.zella_is_member(business_id));
revoke all on table public.texting_registrations from public, anon, authenticated;
grant select on table public.texting_registrations to authenticated;
grant select, insert, update, delete on table public.texting_registrations to service_role;

create or replace function public.zella_admin_texting_registrations(p_status text default null, p_business uuid default null,
  p_limit integer default 50, p_offset integer default 0) returns jsonb
language plpgsql stable security definer set search_path to 'public' as $function$
declare v_limit integer := greatest(1, least(coalesce(p_limit, 50), 200)); v_offset integer := greatest(0, coalesce(p_offset, 0)); v_out jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if p_status is not null and p_status not in ('not_started', 'submitted', 'approved', 'rejected') then raise exception 'INVALID_STATUS'; end if;
  with rows as (
    select b.id, b.name, n.e164, coalesce(r.status, 'not_started') as status, r.submitted_at, r.approved_at, r.rejected_at,
           r.rejection_reason, r.provider_reference, r.updated_at,
           case when n.e164 is null then 'no_own_number'
                when coalesce(r.status, 'not_started') <> 'approved' then 'texting_registration_not_approved' end as blocked_reason
      from businesses b
      left join lateral (select x.e164 from business_phone_numbers x where x.business_id = b.id and x.status = 'active'
                          order by x.created_at, x.id limit 1) n on true
      left join texting_registrations r on r.business_id = b.id
     where (p_business is null or b.id = p_business)
       and (p_status is null or coalesce(r.status, 'not_started') = p_status))
  select jsonb_build_object('total', (select count(*) from rows), 'limit', v_limit, 'offset', v_offset,
    'items', coalesce((select jsonb_agg(jsonb_build_object('business_id', p.id, 'business_name', p.name, 'own_number', p.e164,
        'status', p.status, 'submitted_at', p.submitted_at, 'approved_at', p.approved_at, 'rejected_at', p.rejected_at,
        'rejection_reason', p.rejection_reason, 'provider_reference', p.provider_reference, 'updated_at', p.updated_at,
        'can_text_customers', p.blocked_reason is null, 'blocked_reason', p.blocked_reason) order by p.name, p.id)
      from (select * from rows order by name, id limit v_limit offset v_offset) p), '[]'::jsonb))
    into v_out;
  return v_out;
end $function$;

create or replace function public.zella_admin_set_texting_registration(p_business uuid, p_status text, p_reason text,
  p_provider_reference text default null, p_rejection_reason text default null) returns jsonb
language plpgsql security definer set search_path to 'public' as $function$
declare
  v_uid uuid := public.zella_admin_require('comms.manage');
  v_reason text := public.zella_admin_reason(p_reason);
  v_ref text := nullif(left(trim(coalesce(p_provider_reference, '')), 100), '');
  v_rej text := nullif(left(trim(coalesce(p_rejection_reason, '')), 300), '');
  o public.texting_registrations; n public.texting_registrations;
begin
  if p_status is null or p_status not in ('not_started', 'submitted', 'approved', 'rejected') then raise exception 'INVALID_STATUS'; end if;
  if p_business is null or not exists (select 1 from businesses where id = p_business) then raise exception 'BUSINESS_REQUIRED'; end if;
  if p_status = 'rejected' and v_rej is null then raise exception 'REJECTION_REASON_REQUIRED'; end if;
  insert into texting_registrations (business_id) values (p_business) on conflict (business_id) do nothing;
  select * into o from texting_registrations where business_id = p_business for update;
  update texting_registrations set
      status = p_status,
      provider_reference = case when p_status = 'not_started' then null else coalesce(v_ref, o.provider_reference) end,
      submitted_at = case when p_status = 'not_started' then null when p_status = 'submitted' then now() else o.submitted_at end,
      approved_at = case when p_status = 'approved' then coalesce(case when o.status = 'approved' then o.approved_at end, now()) end,
      rejected_at = case when p_status = 'rejected' then now() end,
      rejection_reason = case when p_status = 'rejected' then v_rej end,
      updated_by = v_uid, updated_at = now()
   where business_id = p_business returning * into n;
  perform public.zella_admin_audit('comms.texting_registration', 'texting_registration', p_business, p_business,
    to_jsonb(o) - 'created_at', to_jsonb(n) - 'created_at' || jsonb_build_object('reason', v_reason));
  return jsonb_build_object('business_id', n.business_id, 'status', n.status, 'submitted_at', n.submitted_at, 'approved_at', n.approved_at,
    'rejected_at', n.rejected_at, 'rejection_reason', n.rejection_reason, 'provider_reference', n.provider_reference, 'updated_at', n.updated_at);
end $function$;

revoke all on function public.zella_admin_texting_registrations(text, uuid, integer, integer) from public, anon;
revoke all on function public.zella_admin_set_texting_registration(uuid, text, text, text, text) from public, anon;
grant execute on function public.zella_admin_texting_registrations(text, uuid, integer, integer) to authenticated, service_role;
grant execute on function public.zella_admin_set_texting_registration(uuid, text, text, text, text) to authenticated, service_role;

commit;
