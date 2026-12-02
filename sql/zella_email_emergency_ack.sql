-- Zella Voice: M6, "An emergency call still needs a person", queued when an emergency call is still not acknowledged
-- 15 minutes after it was escalated (owner decision AP9; rules AI-6, COM-5, PRV-3, NN-3, AUT-3).
-- Purpose: the event exists on claude/aiphone-backend (sql/zella_emergency_ack.sql): zella_emergency_ack_check() writes
--   one emergency_ack_alerts row the first time an emergency call passes 15 minutes unacknowledged. This file adds the
--   email to that same transaction:
--   zella_email_emergency_ack_trg (after insert on emergency_ack_alerts): one M6 intent per call (key
--     email:M6:<call>), to the business's active owners (the on call person was already alerted by the source's own
--     zella_notify; on call staff have no account to email, see docs/BUSINESS_EMAILS.md). Facts: when the call came in
--     and how many minutes it has waited, on the business's own clock in American style with the zone named (AA21,
--     AA27). Never the caller's name, number or words (COM-5, PRV-3). The business is the one that owns the call row,
--     re-read from calls, never the one written on the alert (TEN-3); a mismatch queues nothing.
--   Later alerts for the same call (the source raises up to 4) update the row and queue nothing more.
--   An email that can't be queued never fails the check: it raises a platform alert (zella_email_failed, AUT-4).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then sql/zella_emergency_ack.sql from
--   claude/aiphone-backend (e5720ad8; after sql/zella_platform_approvers.sql there). Absent or a different version:
--   VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. The trigger function is server only (revoked from public,
--   anon and authenticated) and runs as its definer inside the source's own server-only check.
-- Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M6 section).
-- Rollback: sql/rollback/zella_email_emergency_ack_rollback.sql (exact; queued emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here: the platform outbox holds every
-- email while email_live is off (NN-3, ARC-8).
begin;

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_email_people(uuid,text[],uuid)": ["f9585a8782e2d3c79a52c91cc8171369", "sql/zella_email_must.sql"],
    "public.zella_email_failed(uuid,text)": ["4b9f74e48b964acb32c70521abc36b76", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"],
    "public.zella_emergency_ack_check()": ["4512626912c88ab98e5af6c0c9731416", "sql/zella_emergency_ack.sql (claude/aiphone-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_emergency_ack_trg()": "453765ff82231c52215401fa177a8520"
  }';
begin
  if to_regclass('public.emergency_ack_alerts') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.emergency_ack_alerts') and objsubid = 0 and description like 'Zella Voice emergency calls alerted%') then
    raise exception 'VERSION_MISMATCH: emergency_ack_alerts is missing: apply sql/zella_emergency_ack.sql (claude/aiphone-backend) first';
  end if;
  for s in select jsonb_object_keys(needs) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) <> needs -> s ->> 0 then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against: apply % first', s, needs -> s ->> 1;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- M6: the first alert for an emergency call queues one email to the owners of the business that owns the call
create or replace function public.zella_email_emergency_ack_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  begin
    select x.id, x.business_id, x.escalated_at, x.escalation_reason into c from public.calls x where x.id = new.call_id;
    if c.id is null or c.business_id is distinct from new.business_id or c.escalation_reason is distinct from 'emergency' then return null; end if;
    perform public.zella_business_email(c.business_id, 'M6', c.id::text, jsonb_build_object(
      'cameIn', public.zella_business_time_text(c.business_id, c.escalated_at, true),
      'minutes', floor(extract(epoch from new.first_alerted_at - c.escalated_at) / 60)::int),
      public.zella_email_people(c.business_id, array['owner']));
  exception when others then perform public.zella_email_failed(new.business_id, 'M6');
  end;
  return null;
end $$;
revoke all on function public.zella_email_emergency_ack_trg() from public, anon, authenticated;

drop trigger if exists zella_email_emergency_ack on public.emergency_ack_alerts;
create trigger zella_email_emergency_ack after insert on public.emergency_ack_alerts for each row execute function public.zella_email_emergency_ack_trg();

commit;
