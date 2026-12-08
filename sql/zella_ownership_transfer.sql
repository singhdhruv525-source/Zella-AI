-- Zella Voice: ownership transfer with a code sent to the owner's email, the new owner's acceptance and a 48 hour wait,
-- with its email M12 at every step (owner decisions AA31, AA35 and B5; rules SEC-18, TEN-9, DB-13, NN-3, NN-11, AUT-3).
-- Before: ownership could only change by hand; nothing confirmed, waited, notified or recorded it.
-- Now:
--   ownership_transfers (tenant owned): one row per transfer; at most one open per business. States:
--     awaiting_code        the owner asked; a 6 digit code was emailed to them (valid 15 minutes, 5 tries; only its
--                          SHA-256 hash is kept, and it is erased once used)
--     awaiting_acceptance  the owner entered the code (the second confirmation, SEC-18)
--     waiting              the new owner accepted; completes 48 hours later (hold_until) unless canceled
--     completed            the new owner is an owner; the old owner stays as an admin (AA31)
--     cancelled            by the current owner, the Zella Voice owner or the partner, or because it no longer fits
--     expired              nobody accepted it within 7 days of the request (AA35); both people are told (stage expired)
--   Row security on: the business's active owners, and the new owner while still an active member, read it (never the
--     code hash: column grants).
--   zella_ownership_transfer_request(p_business, p_new_owner): an active owner of that business (two step sign in
--     when the business requires it; zella_onboarding_authorize). The new owner must be an active member of the same
--     business who isn't an owner yet (TEN-5), never the owner themselves. Emails the code to that owner only (M12
--     stage code, key email:M12:<transfer>:code<n>).
--   zella_ownership_transfer_new_code(p_transfer): the same owner, a fresh code, at most 5 per transfer, one a minute.
--   zella_ownership_transfer_confirm(p_transfer, p_code): the same owner; a wrong code counts a try (CODE_WRONG, with
--     the tries left, kept); expired: CODE_EXPIRED; 5 wrong: CODE_LOCKED. Right: emails the owners and the new owner
--     (stage requested).
--   zella_ownership_transfer_accept(p_transfer): the new owner, signed in, still an active member. Starts the 48 hour
--     wait; emails both (stage accepted, with when it completes).
--   zella_ownership_transfer_cancel(p_transfer, p_reason): an active owner of the business, or the Zella Voice owner or
--     the partner (zella_platform_is_approver, two step sign in, a reason). Emails both (stage cancelled), except while
--     the code was never confirmed (only the owner knew of it).
--   zella_ownership_transfer_complete_due(p_limit): server only, the pg_cron job (also expires requests older than
--     7 days that nobody accepted, AA35; accepting one is refused with TRANSFER_EXPIRED) zella_ownership_transfer_complete_due
--     every 15 minutes, at most 100 a run. After the wait: the new owner becomes owner and the old owner admin, in one
--     transaction, with the business and both people's rows locked first; emails both, the old owner now an admin
--     (stage completed). If either person is no longer what they were (removed, the old owner
--     no longer an owner) or the business is canceled, it is canceled instead and both are told.
--   Every step writes an audit row (business.ownership_transfer_*), without the code.
-- Dates and times on the business's own clock in American style with the zone named (AA21, AA27); the new owner's email
-- masked (jo***@example.com).
-- Template: M12 gains the stages code, accepted and cancelled, and its requested wording now waits for the new owner
--   (new wording, for the owner's review with the others before email_live, COM-9).
-- Dependencies: sql/zella_email_must.sql (this branch), sql/zella_platform_approvers.sql. Absent or a different
--   version: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: as above; nothing else changes for anyone.
-- Version guard (DB-3): the email call point the version this file was written against; every function absent or this
--   file's; a different ownership_transfers refuses. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M12 section). Rollback: sql/rollback/zella_ownership_transfer_rollback.sql
--   (exact; refused once a transfer exists: it is the record of who asked and who accepted).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3): with email_live
-- off the code never reaches the owner, so no transfer can be confirmed until email goes live.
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
    "public.zella_email_person(uuid,uuid)": ["1389000654134a53a974a1b178cb5c86", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"]
  }';
  owned constant jsonb := '{
    "public.zella_ownership_transfer_mask(text)": "096de83f7d53ef38582dc0b95306b214",
    "public.zella_ownership_transfer_email(public.ownership_transfers,text,text,jsonb)": "430d8aa8633a1213b7fa78e47dd4fea6",
    "public.zella_ownership_transfer_new_code(uuid)": "06f0e94aec9f2bc43ece0c5a91d09286",
    "public.zella_ownership_transfer_request(uuid,uuid)": "f50e2ffa85973c803ffdf4479d59fc2b",
    "public.zella_ownership_transfer_confirm(uuid,text)": "ce061758090e24524b9f427aba570c2c",
    "public.zella_ownership_transfer_accept(uuid)": "e52d414647d725be08c0a999533fbb82",
    "public.zella_ownership_transfer_cancel(uuid,text)": "9ea38701e776264a5d9d481447137858",
    "public.zella_ownership_transfer_complete_due(integer)": "d048fd66f55575fbe49b928dab5c9c47"
  }';
begin
  if to_regprocedure('public.zella_onboarding_authorize(uuid,boolean,boolean)') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_platform_approvers.sql)';
  end if;
  for s in select jsonb_object_keys(needs) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) <> needs -> s ->> 0 then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against: apply % first', s, needs -> s ->> 1;
    end if;
  end loop;
  if to_regclass('public.ownership_transfers') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.ownership_transfers') and objsubid = 0 and description like 'Zella Voice: ownership transfers%') then
    raise exception 'VERSION_MISMATCH: a different ownership_transfers already exists';
  end if;
  if to_regclass('public.ownership_transfers') is not null then
    for s in select jsonb_object_keys(owned) loop
      if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
        raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
      end if;
    end loop;
  end if;
end $$;

create table if not exists public.ownership_transfers (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  from_user uuid not null,
  to_user uuid not null,
  status text not null default 'awaiting_code' check (status in ('awaiting_code', 'awaiting_acceptance', 'waiting', 'completed', 'cancelled', 'expired')),
  expired_at timestamptz,
  code_hash text,
  code_expires_at timestamptz,
  code_tries smallint not null default 0 check (code_tries between 0 and 5),
  codes_sent smallint not null default 1 check (codes_sent between 1 and 5),
  code_sent_at timestamptz,
  requested_at timestamptz not null default now(),
  confirmed_at timestamptz,
  accepted_at timestamptz,
  hold_until timestamptz,
  completed_at timestamptz,
  cancelled_at timestamptz,
  cancelled_by uuid,
  cancel_reason text check (cancel_reason is null or length(cancel_reason) <= 300),
  constraint ownership_transfers_two_people check (from_user <> to_user),
  constraint ownership_transfers_wait check ((status in ('waiting', 'completed')) = (hold_until is not null and accepted_at is not null)),
  constraint ownership_transfers_no_code_after check (status = 'awaiting_code' or code_hash is null)
);
comment on table public.ownership_transfers is 'Zella Voice: ownership transfers: code to the owner, the new owner accepts, 48 hour wait (AA31). sql/zella_ownership_transfer.sql';
create unique index if not exists ownership_transfers_one_open on public.ownership_transfers (business_id) where status in ('awaiting_code', 'awaiting_acceptance', 'waiting');
create index if not exists ownership_transfers_due_idx on public.ownership_transfers (hold_until) where status = 'waiting';
create index if not exists ownership_transfers_business_idx on public.ownership_transfers (business_id, requested_at desc);
alter table public.ownership_transfers enable row level security;
drop policy if exists ownership_transfers_people_read on public.ownership_transfers;
create policy ownership_transfers_people_read on public.ownership_transfers for select to authenticated using (
  exists (select 1 from public.business_members m where m.business_id = ownership_transfers.business_id and m.user_id = auth.uid() and m.status = 'active'
            and (m.role = 'owner' or m.user_id = ownership_transfers.to_user)));
revoke all on table public.ownership_transfers from public, anon, authenticated;
grant select (id, business_id, from_user, to_user, status, code_expires_at, code_tries, codes_sent, requested_at, confirmed_at, accepted_at,
              hold_until, completed_at, cancelled_at, cancel_reason) on public.ownership_transfers to authenticated;
grant select on table public.ownership_transfers to service_role;

-- an email address with its local part masked: "jo***@example.com"
create or replace function public.zella_ownership_transfer_mask(p_email text) returns text
language sql immutable set search_path = '' as $$
  select case when p_email ~ '^[^@]+@[^@]+$' then left(split_part(p_email, '@', 1), 2) || '***@' || split_part(p_email, '@', 2) end;
$$;

-- one M12 email for one stage of a transfer: the facts every stage shows, plus the stage's own
create or replace function public.zella_ownership_transfer_email(t public.ownership_transfers, p_stage text, p_event text, p_more jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_business_email(t.business_id, 'M12', t.id || ':' || p_event, jsonb_build_object('stage', p_stage,
      'changedBy', public.zella_email_person(t.business_id, t.from_user),
      'newOwner', public.zella_ownership_transfer_mask((select u.email from auth.users u where u.id = t.to_user)),
      'newOwnerName', public.zella_email_person(t.business_id, t.to_user),
      'time', public.zella_business_time_text(t.business_id, now(), true)) || coalesce(p_more, '{}'::jsonb),
    case when p_stage = 'code' then jsonb_build_array(jsonb_build_object('user_id', t.from_user))
         -- completed: the old owner is an admin by now and is told too
         when p_stage = 'completed' then (select jsonb_agg(p order by p ->> 'user_id') from (select distinct p from jsonb_array_elements(
           public.zella_email_people(t.business_id, array['owner'], t.to_user) || jsonb_build_array(jsonb_build_object('user_id', t.from_user))) p) x)
         else public.zella_email_people(t.business_id, array['owner'], t.to_user) end);
end $$;

-- a fresh code for the owner who asked (the first one comes with the request): 6 digits from the strong random source
create or replace function public.zella_ownership_transfer_new_code(p_transfer uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers; v_code text; v_first boolean;
begin
  select * into t from public.ownership_transfers where id = p_transfer for update;
  if t.id is null then raise exception 'NOT_FOUND'; end if;
  perform public.zella_onboarding_authorize(t.business_id, true, false);
  if auth.uid() <> t.from_user then raise exception 'NOT_ALLOWED'; end if;
  if t.status <> 'awaiting_code' then raise exception 'NOT_WAITING_FOR_CODE'; end if;
  v_first := t.code_sent_at is null;
  if not v_first and (t.codes_sent >= 5 or t.code_sent_at > now() - interval '1 minute') then raise exception 'TOO_MANY_CODES'; end if;
  v_code := lpad((('x' || substr(md5(gen_random_uuid()::text), 1, 8))::bit(32)::bigint % 1000000)::text, 6, '0');
  update public.ownership_transfers set code_hash = encode(sha256(convert_to(t.id::text || ':' || v_code, 'UTF8')), 'hex'),
         code_expires_at = now() + interval '15 minutes', code_tries = 0, code_sent_at = now(),
         codes_sent = case when v_first then 1 else codes_sent + 1 end
   where id = t.id returning * into t;
  perform public.zella_ownership_transfer_email(t, 'code', 'code' || t.codes_sent, jsonb_build_object('code', v_code,
    'until', public.zella_business_time_text(t.business_id, t.code_expires_at, true)));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, auth.uid(), 'business.ownership_transfer_code_sent', 'ownership_transfer', t.id, null,
          jsonb_build_object('codes_sent', t.codes_sent, 'expires_at', t.code_expires_at));
  return jsonb_build_object('id', t.id, 'status', t.status, 'code_expires_at', t.code_expires_at, 'codes_sent', t.codes_sent);
end $$;

create or replace function public.zella_ownership_transfer_request(p_business uuid, p_new_owner uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers;
begin
  perform public.zella_onboarding_authorize(p_business, true, false);
  if p_new_owner is null or p_new_owner = auth.uid() then raise exception 'NEW_OWNER_REQUIRED'; end if;
  if not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = p_new_owner and m.status = 'active' and m.role <> 'owner') then
    raise exception 'NEW_OWNER_NOT_MEMBER';
  end if;
  perform 1 from public.businesses where id = p_business for update;
  if exists (select 1 from public.ownership_transfers where business_id = p_business and status in ('awaiting_code', 'awaiting_acceptance', 'waiting')) then
    raise exception 'TRANSFER_OPEN';
  end if;
  insert into public.ownership_transfers (business_id, from_user, to_user) values (p_business, auth.uid(), p_new_owner) returning * into t;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, auth.uid(), 'business.ownership_transfer_requested', 'ownership_transfer', t.id, null, jsonb_build_object('to_user', p_new_owner));
  return public.zella_ownership_transfer_new_code(t.id);
end $$;

create or replace function public.zella_ownership_transfer_confirm(p_transfer uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers;
begin
  select * into t from public.ownership_transfers where id = p_transfer for update;
  if t.id is null then raise exception 'NOT_FOUND'; end if;
  perform public.zella_onboarding_authorize(t.business_id, true, false);
  if auth.uid() <> t.from_user then raise exception 'NOT_ALLOWED'; end if;
  if t.status <> 'awaiting_code' then raise exception 'NOT_WAITING_FOR_CODE'; end if;
  if t.code_tries >= 5 then raise exception 'CODE_LOCKED'; end if;
  if t.code_expires_at is null or t.code_expires_at <= now() then raise exception 'CODE_EXPIRED'; end if;
  if p_code is null or encode(sha256(convert_to(t.id::text || ':' || btrim(p_code), 'UTF8')), 'hex') <> t.code_hash then
    update public.ownership_transfers set code_tries = code_tries + 1 where id = t.id returning * into t;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (t.business_id, auth.uid(), 'business.ownership_transfer_code_wrong', 'ownership_transfer', t.id, null, jsonb_build_object('tries', t.code_tries));
    return jsonb_build_object('id', t.id, 'ok', false, 'code', case when t.code_tries >= 5 then 'CODE_LOCKED' else 'CODE_WRONG' end, 'tries_left', 5 - t.code_tries);
  end if;
  update public.ownership_transfers set status = 'awaiting_acceptance', confirmed_at = now(), code_hash = null where id = t.id returning * into t;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, auth.uid(), 'business.ownership_transfer_confirmed', 'ownership_transfer', t.id, jsonb_build_object('status', 'awaiting_code'), jsonb_build_object('status', t.status));
  perform public.zella_ownership_transfer_email(t, 'requested', 'requested', '{}'::jsonb);
  return jsonb_build_object('id', t.id, 'ok', true, 'status', t.status);
end $$;

create or replace function public.zella_ownership_transfer_accept(p_transfer uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers;
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into t from public.ownership_transfers where id = p_transfer for update;
  if t.id is null or t.to_user <> auth.uid() then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if not exists (select 1 from public.business_members m where m.business_id = t.business_id and m.user_id = t.to_user and m.status = 'active') then raise exception 'NOT_ALLOWED'; end if;
  if t.status <> 'awaiting_acceptance' then raise exception 'NOT_WAITING_FOR_ACCEPTANCE'; end if;
  if t.requested_at <= now() - interval '7 days' then raise exception 'TRANSFER_EXPIRED'; end if;
  update public.ownership_transfers set status = 'waiting', accepted_at = now(), hold_until = now() + interval '48 hours' where id = t.id returning * into t;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, auth.uid(), 'business.ownership_transfer_accepted', 'ownership_transfer', t.id, jsonb_build_object('status', 'awaiting_acceptance'),
          jsonb_build_object('status', t.status, 'hold_until', t.hold_until));
  perform public.zella_ownership_transfer_email(t, 'accepted', 'accepted', jsonb_build_object('until', public.zella_business_time_text(t.business_id, t.hold_until, true)));
  return jsonb_build_object('id', t.id, 'status', t.status, 'hold_until', t.hold_until);
end $$;

create or replace function public.zella_ownership_transfer_cancel(p_transfer uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers; v_uid uuid := auth.uid(); v_owner boolean; v_reason text; v_was text;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  select * into t from public.ownership_transfers where id = p_transfer for update;
  if t.id is null then raise exception 'NOT_FOUND'; end if;
  v_owner := exists (select 1 from public.business_members m where m.business_id = t.business_id and m.user_id = v_uid and m.status = 'active' and m.role = 'owner');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if v_owner then
    v_reason := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  elsif public.zella_platform_is_approver(v_uid) then
    v_reason := public.zella_admin_reason(p_reason);
  else
    raise exception 'NOT_ALLOWED';
  end if;
  if t.status not in ('awaiting_code', 'awaiting_acceptance', 'waiting') then raise exception 'NOT_OPEN'; end if;
  v_was := t.status;
  update public.ownership_transfers set status = 'cancelled', cancelled_at = now(), cancelled_by = v_uid, cancel_reason = v_reason, code_hash = null, hold_until = null
   where id = t.id returning * into t;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, v_uid, 'business.ownership_transfer_cancelled', 'ownership_transfer', t.id, jsonb_build_object('status', v_was),
          jsonb_build_object('status', t.status, 'by', case when v_owner then 'owner' else 'zella_voice' end, 'reason', v_reason));
  if v_was <> 'awaiting_code' then
    perform public.zella_ownership_transfer_email(t, 'cancelled', 'cancelled', jsonb_build_object('cancelledBy',
      case when v_owner then public.zella_email_person(t.business_id, v_uid) else 'Zella Voice' end));
  end if;
  return jsonb_build_object('id', t.id, 'status', t.status);
end $$;

-- after the 48 hours: the new owner becomes an owner, the old owner an admin (AA31), in one transaction
create or replace function public.zella_ownership_transfer_complete_due(p_limit integer default 100) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.ownership_transfers; v_done integer := 0; v_cancelled integer := 0; v_expired integer := 0; v_from text; v_to text; v_was text; v_role text;
begin
  -- AA35: a request nobody accepted within 7 days expires; both people are told once (never while only the owner knew)
  for t in select * from public.ownership_transfers where status in ('awaiting_code', 'awaiting_acceptance') and requested_at <= now() - interval '7 days'
            order by requested_at, id limit least(greatest(coalesce(p_limit, 100), 1), 100) for update skip locked loop
    v_was := t.status;
    update public.ownership_transfers set status = 'expired', expired_at = now(), code_hash = null where id = t.id returning * into t;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (t.business_id, null, 'business.ownership_transfer_expired', 'ownership_transfer', t.id, jsonb_build_object('status', v_was), jsonb_build_object('status', 'expired'));
    if v_was = 'awaiting_acceptance' then perform public.zella_ownership_transfer_email(t, 'expired', 'expired', '{}'::jsonb); end if;
    v_expired := v_expired + 1;
  end loop;
  for t in select * from public.ownership_transfers where status = 'waiting' and hold_until <= now()
            order by hold_until, id limit least(greatest(coalesce(p_limit, 100), 1), 100) for update skip locked loop
    -- the business, then both people's rows (the order member changes lock in): a suspension or removal waits for this
    perform 1 from public.businesses where id = t.business_id for update;
    perform 1 from public.business_members where business_id = t.business_id and user_id in (t.from_user, t.to_user) order by user_id for update;
    select m.role into v_role from public.business_members m where m.business_id = t.business_id and m.user_id = t.to_user;
    if exists (select 1 from public.businesses b where b.id = t.business_id and b.cancelled_at is null)
       and exists (select 1 from public.business_members m where m.business_id = t.business_id and m.user_id = t.from_user and m.status = 'active' and m.role = 'owner')
       and exists (select 1 from public.business_members m where m.business_id = t.business_id and m.user_id = t.to_user and m.status = 'active') then
      v_from := public.zella_email_person(t.business_id, t.from_user); v_to := public.zella_email_person(t.business_id, t.to_user);
      update public.business_members set role = 'owner' where business_id = t.business_id and user_id = t.to_user;
      update public.business_members set role = 'admin' where business_id = t.business_id and user_id = t.from_user;
      update public.ownership_transfers set status = 'completed', completed_at = now() where id = t.id returning * into t;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (t.business_id, null, 'business.ownership_transferred', 'ownership_transfer', t.id,
              jsonb_build_object('owner', t.from_user, 'new_owner_role_before', v_role), jsonb_build_object('owner', t.to_user, 'previous_owner_role', 'admin'));
      perform public.zella_ownership_transfer_email(t, 'completed', 'completed', jsonb_build_object('changedBy', v_from, 'newOwnerName', v_to));
      v_done := v_done + 1;
    else
      update public.ownership_transfers set status = 'cancelled', cancelled_at = now(), cancel_reason = 'No longer valid: a person or the business changed during the wait.',
             hold_until = null where id = t.id returning * into t;
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (t.business_id, null, 'business.ownership_transfer_cancelled', 'ownership_transfer', t.id, jsonb_build_object('status', 'waiting'),
              jsonb_build_object('status', 'cancelled', 'by', 'zella_voice', 'reason', t.cancel_reason));
      perform public.zella_ownership_transfer_email(t, 'cancelled', 'cancelled', jsonb_build_object('cancelledBy', 'Zella Voice'));
      v_cancelled := v_cancelled + 1;
    end if;
  end loop;
  return jsonb_build_object('completed', v_done, 'cancelled', v_cancelled, 'expired', v_expired);
end $$;

revoke all on function public.zella_ownership_transfer_mask(text), public.zella_ownership_transfer_email(public.ownership_transfers, text, text, jsonb),
  public.zella_ownership_transfer_complete_due(integer) from public, anon, authenticated;
grant execute on function public.zella_ownership_transfer_complete_due(integer) to service_role;
revoke all on function public.zella_ownership_transfer_new_code(uuid), public.zella_ownership_transfer_request(uuid, uuid), public.zella_ownership_transfer_confirm(uuid, text),
  public.zella_ownership_transfer_accept(uuid), public.zella_ownership_transfer_cancel(uuid, text) from public, anon;
grant execute on function public.zella_ownership_transfer_new_code(uuid), public.zella_ownership_transfer_request(uuid, uuid), public.zella_ownership_transfer_confirm(uuid, text),
  public.zella_ownership_transfer_accept(uuid), public.zella_ownership_transfer_cancel(uuid, text) to authenticated, service_role;

do $$ begin
  if exists (select 1 from pg_namespace where nspname = 'cron') and not exists (select 1 from cron.job where jobname = 'zella_ownership_transfer_complete_due') then
    perform cron.schedule('zella_ownership_transfer_complete_due', '*/15 * * * *', 'select public.zella_ownership_transfer_complete_due(100)');
  end if;
end $$;

commit;
