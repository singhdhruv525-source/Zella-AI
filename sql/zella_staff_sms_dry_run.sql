-- Zella Voice: text alerts to a business's own team record a dry run while texting is off, and emergencies are never
-- texted (ARC-8, AUT-4; owner decisions, 4 Dec 2026).
-- Purpose:
--   Before: urgent notifications were marked 'pending' for a text even while the platform switch sms_live was off (or
--   no sender number was set). zella_claim_staff_sms returned nothing in that case and the dispatcher never woke the
--   worker, so the rows stayed pending and quietly expired after 6 hours: no dry run, no reason (breaks ARC-8, AUT-4).
--   Now:
--   1. staff_notifications.sms_status also allows 'dry_run'; a new column sms_reason says why a text alert was not sent
--      (sms_live_off, no_sender, business_inactive, hourly_limit, emergency_not_texted).
--   2. zella_staff_sms_off_reason() (server only): one place for the switch check. sms_live_off when sms_live is not
--      true, no_sender when sms_from_number is empty, otherwise null.
--   3. zella_mark_staff_sms (the insert trigger): an alert that would be marked for a text while the switch is off is
--      recorded at once as dry_run with the reason, so nothing waits for a worker that will not come. An emergency
--      (kind emergency_call) is never marked for a text, whatever zella.notify_via says (owner, 4 Dec 2026: an
--      emergency reaches the business by email from Zella Voice and the in-app pop-up only). Everything else is
--      exactly production's version: who is texted, which alerts, the notify_via choices.
--   4. zella_claim_staff_sms: with the switch off, each due alert (pending, or sending with a lost claim, within the
--      same 6 hours) is recorded as dry_run with the reason, at most p_limit per call, and nothing is handed out. With
--      it on: as today (who, what, the platform number as sender, the 5 per business per hour cap), and a skip now
--      keeps its reason (business_inactive, hourly_limit). An emergency still waiting from before this file is skipped
--      (emergency_not_texted), never texted.
--   Unchanged: the dispatcher (zella_dispatch_n8n) and the n8n Staff Texts workflow; texts still come from the Zella
--   Voice platform number (owner, 4 Dec 2026). Not covered here: push notifications to phones (D-40) and the 15 minute
--   re-alert (sql/zella_emergency_ack.sql, built, not applied) are separate, later work.
-- Dependencies: production's zella_mark_staff_sms (md5 31ec5d253aa8d8c1a4e48daf593a0f22) and zella_claim_staff_sms
--   (md5 05a0f70f62564b8b033fec6d6637fd11), archived first. sql/zella_notify_via.sql and sql/zella_staff_sms.sql
--   (both not in sql/MANIFEST; their content is live through the baseline) must never be re-run after this file:
--   they would put the old trigger and claim back without a guard.
-- Who can do what after it: unchanged. The claim and the reason are server only; members can't call them.
-- Version guard (DB-3): both functions must be production's versions or this file's, and the status check
--   production's or this file's, else VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- Verify: tests/staff_sms_dry_run/run.sh. Rollback: sql/rollback/zella_staff_sms_dry_run_rollback.sql (exact).
-- Needs the owner's approval before production (NN-4). Nothing is sent by this file.
begin;

do $$
declare f record; d text; c text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.staff_notifications') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_mark_staff_sms()', '31ec5d253aa8d8c1a4e48daf593a0f22', '6edb21f836499808bafd4a5917f4d5ee'),
      ('public.zella_claim_staff_sms(integer)', '05a0f70f62564b8b033fec6d6637fd11', 'e1a4e95fbb43045187d99acf7bff1ac4')) t(sig, prod, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(to_regprocedure(f.sig));
    if md5(d) = f.prod then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_staff_sms_dry_run', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig;
    end if;
  end loop;
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.staff_notifications'::regclass and conname = 'staff_notifications_sms_status_check';
  if c is distinct from 'CHECK ((sms_status = ANY (ARRAY[''pending''::text, ''sending''::text, ''done''::text, ''skipped''::text])))'
     and c is distinct from 'CHECK ((sms_status = ANY (ARRAY[''pending''::text, ''sending''::text, ''done''::text, ''skipped''::text, ''dry_run''::text])))' then
    raise exception 'VERSION_MISMATCH: staff_notifications_sms_status_check is not a version this file was written for';
  end if;
  if c not like '%dry_run%' then
    alter table public.staff_notifications drop constraint staff_notifications_sms_status_check;
    alter table public.staff_notifications add constraint staff_notifications_sms_status_check
      check (sms_status in ('pending', 'sending', 'done', 'skipped', 'dry_run'));
  end if;
end $$;

alter table public.staff_notifications add column if not exists sms_reason text;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.staff_notifications'::regclass and conname = 'staff_notifications_sms_reason_check') then
    alter table public.staff_notifications add constraint staff_notifications_sms_reason_check
      check (sms_reason in ('sms_live_off', 'no_sender', 'business_inactive', 'hourly_limit', 'emergency_not_texted'));
  end if;
end $$;
comment on column public.staff_notifications.sms_reason is 'Why a text alert was not sent: sms_live_off, no_sender, business_inactive, hourly_limit, emergency_not_texted (sql/zella_staff_sms_dry_run.sql).';

-- the one switch check for team text alerts: null when texts may go, otherwise the reason they don't
create or replace function public.zella_staff_sms_off_reason() returns text
language sql stable security definer set search_path = public as $$
  select case
    when not coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false) then 'sms_live_off'
    when nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '') is null then 'no_sender'
  end
$$;
revoke all on function public.zella_staff_sms_off_reason() from public, anon, authenticated;
grant execute on function public.zella_staff_sms_off_reason() to service_role;

CREATE OR REPLACE FUNCTION public.zella_mark_staff_sms()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_via text := coalesce(nullif(current_setting('zella.notify_via', true), ''), 'both'); v_ok boolean; v_off text;
begin
  -- an emergency reaches the business by email and the in-app pop-up, never by text (owner, 4 Dec 2026)
  if new.kind = 'emergency_call' then
    new.sms_status := null;
    return new;
  end if;
  select exists (select 1 from public.business_members m where m.business_id = new.business_id and m.status = 'active' and m.sms_alerts
                  and (new.user_id is null and m.role in ('owner', 'admin') or m.user_id = new.user_id)) into v_ok;
  if v_via = 'sms' then
    if v_ok then new.sms_status := 'pending'; new.delivery_status := 'skipped'; end if;
  elsif v_via = 'email' then
    new.sms_status := null;
  elsif (new.severity = 'urgent' or (new.kind = 'on_call_starting' and new.user_id is not null)) and v_ok then -- zella_on_call_text
    new.sms_status := 'pending';
  end if;
  -- texting is off: recorded as a dry run with the reason at once, never left waiting to expire (ARC-8, AUT-4)
  if new.sms_status = 'pending' then
    v_off := public.zella_staff_sms_off_reason();
    if v_off is not null then new.sms_status := 'dry_run'; new.sms_reason := v_off; end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_claim_staff_sms(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_off text := public.zella_staff_sms_off_reason();
  v_from text := nullif(public.zella_setting('sms_from_number', '""'::jsonb) #>> '{}', '');
  n record; m record; v_out jsonb := '[]'::jsonb; v_to text; v_digits text; v_text text; v_msg uuid; v_sent integer; v_bn text;
begin
  if v_off is not null then
    -- texting is off: each due alert is recorded as a dry run with the reason, nothing is handed out (ARC-8, AUT-4)
    update public.staff_notifications s set sms_status = 'dry_run', sms_reason = v_off
     where s.id in (select sn.id from public.staff_notifications sn
                     where (sn.sms_status = 'pending' or (sn.sms_status = 'sending' and sn.sms_claimed_at < now() - interval '15 minutes'))
                       and sn.created_at > now() - interval '6 hours'
                     order by sn.created_at limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked);
    return v_out;
  end if;
  for n in select sn.* from public.staff_notifications sn
            where (sn.sms_status = 'pending' or (sn.sms_status = 'sending' and sn.sms_claimed_at < now() - interval '15 minutes'))
              and sn.created_at > now() - interval '6 hours'
            order by sn.created_at limit greatest(1, least(coalesce(p_limit, 10), 25)) for update skip locked loop
    update public.staff_notifications set sms_status = 'sending', sms_claimed_at = now() where id = n.id;
    -- an emergency marked before sql/zella_staff_sms_dry_run.sql: never texted (owner, 4 Dec 2026)
    if n.kind = 'emergency_call' then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'emergency_not_texted' where id = n.id; continue; end if;
    select b.name into v_bn from public.businesses b where b.id = n.business_id and b.suspended_at is null and b.cancelled_at is null;
    if v_bn is null then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'business_inactive' where id = n.id; continue; end if;
    select count(*) into v_sent from public.sms_messages where business_id = n.business_id and metadata ->> 'staff_alert' = 'true' and created_at > now() - interval '1 hour';
    if v_sent >= 5 then update public.staff_notifications set sms_status = 'skipped', sms_reason = 'hourly_limit' where id = n.id; continue; end if;
    v_text := left(regexp_replace('Zella Voice: ' || n.title || coalesce('. ' || n.body, ''), '\s+', ' ', 'g'), 300);
    for m in select bm.user_id, p.phone from public.business_members bm join public.profiles p on p.id = bm.user_id
              where bm.business_id = n.business_id and bm.status = 'active' and bm.sms_alerts
                and ((n.user_id is null and bm.role in ('owner', 'admin')) or bm.user_id = n.user_id) loop
      v_digits := regexp_replace(coalesce(m.phone, ''), '\D', '', 'g');
      v_to := case when coalesce(m.phone, '') like '+%' and length(v_digits) between 8 and 15 then '+' || v_digits
                   when length(v_digits) = 10 then '+1' || v_digits
                   when length(v_digits) = 11 and left(v_digits, 1) = '1' then '+' || v_digits end;
      continue when v_to is null;
      insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
      values (n.business_id, 'outbound', 'queued', v_from, v_to, v_text, jsonb_build_object('dedupe_key', 'staffsms:' || n.id || ':' || m.user_id, 'staff_alert', 'true'))
      on conflict (business_id, (metadata ->> 'dedupe_key')) where metadata ->> 'dedupe_key' is not null do nothing
      returning id into v_msg;
      continue when v_msg is null;
      v_out := v_out || jsonb_build_array(jsonb_build_object('message_id', v_msg, 'from', v_from, 'to', v_to, 'text', v_text));
    end loop;
    update public.staff_notifications set sms_status = 'done' where id = n.id;
  end loop;
  return v_out;
end $function$;

commit;
