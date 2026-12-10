-- Zella Voice: a per-business texting pause for carrier spam flags (owner decision AA33; rules COM-10, NN-3, AUT-4,
-- DB-13, SEC-18). Before: a business's texts could only be stopped by the platform kill switch or per number range (D8).
-- Now:
--   business_texting_pauses: one row per pause (tenant owned, business_id not null). One open pause per business.
--     cause carrier_spam_flag (the only cause decided); a note for Zella Voice staff (never emailed); who paused it and
--     when; who switched texting back on, when and why. Row security on: active members read their own business's
--     rows; nobody writes except the functions below.
--   zella_admin_texting_pause(p_business, p_reason): platform admins with comms.manage and two step sign in pause a
--     business's texts, with a reason; audited (comms.texting_paused). Pausing again while paused changes nothing.
--   zella_admin_texting_unpause(p_pause, p_reason): only the Zella Voice owner or the partner (zella_platform_is_approver,
--     AA33), with two step sign in and a reason; audited (comms.texting_unpaused). Never the person's own pause alone:
--     the rule is who may switch it on, not who paused it.
--   zella_texting_paused(p_business): server only.
--   The dispatch boundary: zella_texting_pause_guard, before insert on sms_messages. A live text to a customer
--     (status queued, outbound, not a text to the business's own team) of a paused business is not logged and not sent:
--     its claimed reminder or follow-up task is held (back to pending in 15 minutes, its attempt given back, reason
--     "held: texting_paused"), and zella_log_outbound_sms answers duplicate, so the worker stops without sending
--     (whichever version of zella_log_outbound_sms is live: production's or claude/fix-texting-sender's). Held texts
--     go once texting is switched back on; a reminder is never sent after its appointment (the claim skips it).
--     Dry runs are never held (nothing is sent).
-- The email (M11) is sql/zella_email_texting_pause.sql.
-- Dependencies, in apply order: sql/zella_texting_registration.sql from claude/fix-texting-sender (00521174), the
--   texting registration this pause belongs to, and sql/zella_platform_approvers.sql. Absent: VERSION_MISMATCH,
--   nothing changes.
-- Who can do what after it: members read their business's pauses; comms.manage admins pause; only the owner or the
--   partner switch texting back on; the server checks the pause at the dispatch boundary.
-- Version guard (DB-3): every function absent or this file's; a different business_texting_pauses refuses. Safe to run
--   twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M11 section). Rollback: sql/rollback/zella_texting_pause_rollback.sql (exact;
--   refused while any pause row exists: it is the record of what was paused).
-- Needs the owner's approval before production (NN-4). Nothing here sends anything.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and sms_messages carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_texting_paused(uuid)": "1542ced84004b637cd754aa76278c55b",
    "public.zella_texting_pause_guard()": "f37304e165cec32fb729056a9e1d6360",
    "public.zella_admin_texting_pause(uuid,text)": "b68a6706a1ec9c027dff5a3631263e17",
    "public.zella_admin_texting_unpause(uuid,text)": "9011f52598529f709ff6ee990fd9fb31"
  }';
begin
  if to_regclass('public.texting_registrations') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.texting_registrations') and objsubid = 0 and description like 'Zella Voice: texting registration (10DLC)%') then
    raise exception 'VERSION_MISMATCH: texting_registrations is missing: apply sql/zella_texting_registration.sql (claude/fix-texting-sender) first';
  end if;
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_admin_require(text)') is null
     or to_regprocedure('public.zella_admin_reason(text)') is null or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_is_member(uuid)') is null or to_regclass('public.sms_messages') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_platform_approvers.sql)';
  end if;
  if to_regclass('public.business_texting_pauses') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.business_texting_pauses') and objsubid = 0 and description like 'Zella Voice: per-business texting pause%') then
    raise exception 'VERSION_MISMATCH: a different business_texting_pauses already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

create table if not exists public.business_texting_pauses (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  status text not null default 'paused' check (status in ('paused', 'lifted')),
  cause text not null default 'carrier_spam_flag' check (cause in ('carrier_spam_flag')),
  note text not null check (length(note) between 3 and 300),
  paused_by uuid,
  paused_at timestamptz not null default now(),
  lifted_by uuid,
  lifted_at timestamptz,
  lift_reason text check (lift_reason is null or length(lift_reason) between 3 and 300),
  constraint business_texting_pauses_lifted check ((status = 'lifted') = (lifted_at is not null and lift_reason is not null))
);
comment on table public.business_texting_pauses is 'Zella Voice: per-business texting pause for carrier spam flags (AA33); lifted only by the owner or the partner. sql/zella_texting_pause.sql';
create unique index if not exists business_texting_pauses_one_open on public.business_texting_pauses (business_id) where status = 'paused';
create index if not exists business_texting_pauses_business_idx on public.business_texting_pauses (business_id, paused_at desc);
alter table public.business_texting_pauses enable row level security;
drop policy if exists business_texting_pauses_member_read on public.business_texting_pauses;
create policy business_texting_pauses_member_read on public.business_texting_pauses for select to authenticated using (public.zella_is_member(business_id));
revoke all on table public.business_texting_pauses from public, anon, authenticated, service_role;
grant select on table public.business_texting_pauses to authenticated;
grant select on table public.business_texting_pauses to service_role;

create or replace function public.zella_texting_paused(p_business uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.business_texting_pauses where business_id = p_business and status = 'paused');
$$;

-- the dispatch boundary: a live customer text of a paused business is held, never logged as sent
create or replace function public.zella_texting_pause_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_uuid constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
begin
  if new.direction is distinct from 'outbound' or new.status is distinct from 'queued'
     or coalesce(new.metadata ->> 'staff_alert', '') = 'true' or coalesce(new.metadata, '{}'::jsonb) ? 'notification_id'
     or coalesce(new.metadata ->> 'dedupe_key', '') like 'notif:%' or coalesce(new.metadata ->> 'dedupe_key', '') like 'staffsms:%'
     or not public.zella_texting_paused(new.business_id) then
    return new;
  end if;
  -- the same hold as zella_text_item_finish (claude/fix-texting-sender) does for a paused number range
  if coalesce(new.metadata ->> 'reminder_id', '') ~ v_uuid then
    update public.appointment_reminders set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0), error = 'held: texting_paused'
     where id = (new.metadata ->> 'reminder_id')::uuid and business_id = new.business_id and status = 'sending';
  elsif coalesce(new.metadata ->> 'task_id', '') ~ v_uuid then
    update public.followup_tasks set status = 'pending', due_at = now() + interval '15 minutes', attempts = greatest(attempts - 1, 0),
           outcome = 'held: texting_paused', claimed_at = null, updated_at = now()
     where id = (new.metadata ->> 'task_id')::uuid and business_id = new.business_id and status = 'in_progress';
  end if;
  return null;
end $$;
drop trigger if exists zella_texting_pause_guard on public.sms_messages;
create trigger zella_texting_pause_guard before insert on public.sms_messages for each row execute function public.zella_texting_pause_guard();

create or replace function public.zella_admin_texting_pause(p_business uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_admin_require('comms.manage'); v_reason text; n public.business_texting_pauses;
begin
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if p_business is null or not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_REQUIRED'; end if;
  perform 1 from public.businesses where id = p_business for update;
  select * into n from public.business_texting_pauses where business_id = p_business and status = 'paused';
  if n.id is not null then return jsonb_build_object('id', n.id, 'status', n.status, 'paused_at', n.paused_at, 'changed', false); end if;
  insert into public.business_texting_pauses (business_id, note, paused_by) values (p_business, v_reason, v_uid) returning * into n;
  perform public.zella_admin_audit('comms.texting_paused', 'business_texting_pause', n.id, p_business, null, to_jsonb(n));
  return jsonb_build_object('id', n.id, 'status', n.status, 'paused_at', n.paused_at, 'changed', true);
end $$;

create or replace function public.zella_admin_texting_unpause(p_pause uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_reason text; o public.business_texting_pauses; n public.business_texting_pauses;
begin
  if v_uid is null or not public.zella_platform_is_approver(v_uid) then raise exception 'APPROVER_REQUIRED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into o from public.business_texting_pauses where id = p_pause for update;
  if o.id is null then raise exception 'NOT_FOUND'; end if;
  if o.status <> 'paused' then raise exception 'NOT_PAUSED'; end if;
  update public.business_texting_pauses set status = 'lifted', lifted_by = v_uid, lifted_at = now(), lift_reason = v_reason where id = o.id returning * into n;
  perform public.zella_admin_audit('comms.texting_unpaused', 'business_texting_pause', n.id, n.business_id, to_jsonb(o), to_jsonb(n));
  return jsonb_build_object('id', n.id, 'status', n.status, 'lifted_at', n.lifted_at);
end $$;

revoke all on function public.zella_texting_paused(uuid), public.zella_texting_pause_guard() from public, anon, authenticated;
grant execute on function public.zella_texting_paused(uuid) to service_role;
revoke all on function public.zella_admin_texting_pause(uuid, text), public.zella_admin_texting_unpause(uuid, text) from public, anon;
grant execute on function public.zella_admin_texting_pause(uuid, text), public.zella_admin_texting_unpause(uuid, text) to authenticated, service_role;

commit;
