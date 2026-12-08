-- Zella Voice: M11, "Texts from {business} are paused", queued when Zella Voice pauses a business's texts for carrier
-- spam flags (owner decision AA33; rules COM-10, INC-3, NN-3, AUT-3).
-- Purpose: the pause is sql/zella_texting_pause.sql (built on claude/fix-texting-sender's texting registration). This
--   file adds the email to the same transaction:
--   zella_email_texting_pause_trg (after insert on business_texting_pauses): one M11 intent per pause (key
--     email:M11:<pause>) to the business's active owners. Facts: since when, on the business's own clock in American
--     style with the zone named (AA21, AA27), and why in fixed plain words (the carriers flagged its texts as possible
--     spam). The staff note is never emailed (it is free text). Switching texting back on queues nothing.
--   An email that can't be queued never fails the pause: it raises a platform alert (zella_email_failed, AUT-4).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch); sql/zella_texting_registration.sql from
--   claude/fix-texting-sender (00521174); sql/zella_texting_pause.sql (this branch). Absent or a different version:
--   VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users; the trigger function is server only.
-- Version guard (DB-3): the pause function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M11 section).
-- Rollback: sql/rollback/zella_email_texting_pause_rollback.sql (exact; queued emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_email_people(uuid,text[],uuid)": ["f9585a8782e2d3c79a52c91cc8171369", "sql/zella_email_must.sql"],
    "public.zella_email_failed(uuid,text)": ["aaf2be8ae5ee650766ba380a3bfd5d1a", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"],
    "public.zella_admin_texting_pause(uuid,text)": ["b68a6706a1ec9c027dff5a3631263e17", "sql/zella_texting_pause.sql"]
  }';
  owned constant jsonb := '{
    "public.zella_email_texting_pause_trg()": "06507ed3425cf736bdb6c28430622d34"
  }';
begin
  if to_regclass('public.business_texting_pauses') is null then
    raise exception 'VERSION_MISMATCH: business_texting_pauses is missing: apply sql/zella_texting_pause.sql first';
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

create or replace function public.zella_email_texting_pause_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from 'paused' then return null; end if;
  begin
    perform public.zella_business_email(new.business_id, 'M11', new.id::text, jsonb_build_object(
      'since', public.zella_business_time_text(new.business_id, new.paused_at, true),
      'cause', 'The phone carriers flagged texts from this business as possible spam.'),
      public.zella_email_people(new.business_id, array['owner']));
  exception when others then perform public.zella_email_failed(new.business_id, 'M11');
  end;
  return null;
end $$;
revoke all on function public.zella_email_texting_pause_trg() from public, anon, authenticated;

drop trigger if exists zella_email_texting_pause on public.business_texting_pauses;
create trigger zella_email_texting_pause after insert on public.business_texting_pauses for each row execute function public.zella_email_texting_pause_trg();

commit;
