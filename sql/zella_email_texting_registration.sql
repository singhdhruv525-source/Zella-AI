-- Zella Voice: M9, "Texting is approved for {business}", and M10, "Your texting registration needs a change", queued
-- when a business's texting registration is recorded as approved or rejected (owner decisions D1, LO12 and AA33;
-- rules COM-10, COM-11, NN-3, NN-11, AUT-3).
-- Purpose: the event is main's sql/zella_texting_registration.sql (from claude/fix-texting-sender, PR #174): the audited
--   admin function zella_admin_set_texting_registration (comms.manage, a reason) records each registration step in
--   texting_registrations, one row per business covering every number (LO12). This file adds the email to the same
--   transaction:
--   zella_email_texting_registration_trg (after insert or update of status on texting_registrations): when the status
--     becomes approved, one M9 intent per approval (key email:M9:<business>:<approved_at in microseconds>; a registration
--     approved again after being reset is a new approval), to the business's active owners and admins. Facts: the
--     approval date on the business's own clock in American style (AA21, AA27) and how many of the business's own
--     active numbers it covers.
--   A business with no active number of its own can't text its customers yet (D1), so the email, which says it can,
--     is not queued (NN-11); a platform alert asks a person to follow up.
--   When the status becomes rejected, one M10 intent per rejection (key email:M10:<business>:<rejected_at in
--     microseconds>) to the active owners, with what the carriers said as the admin recorded it. No fix-by date: the
--     carriers give none (owner decision AA33), and the wording says none.
--   M11 (texts paused) is sql/zella_email_texting_pause.sql, on the pause of sql/zella_texting_pause.sql.
-- Dependencies, in apply order: sql/zella_email_must.sql, then main's sql/zella_texting_registration.sql, whose
--   zella_admin_set_texting_registration (cced591a...) records no submission date for an approval or a rejection recorded
--   without a submission. The older version that filled that date with now() (b82b84cf..., claude/fix-texting-sender
--   before its review fixes) is refused. Absent or a different version: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. Only admins with comms.manage record a registration step
--   (the source's rule, unchanged); the trigger function is server only.
-- Runs only at read committed, under the zella_schema_change lock. Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/texting_registration_email/run.sh, tests/waiting_emails/run.sh (M9 and M10 sections).
-- Rollback: sql/rollback/zella_email_texting_registration_rollback.sql (exact; queued emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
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
    "public.zella_admin_set_texting_registration(uuid,text,text,text,text)": ["cced591ac6007dddb26ec1ca02f9e0b2", "sql/zella_texting_registration.sql"]
  }';
  owned constant jsonb := '{
    "public.zella_email_texting_registration_trg()": "9cd23b7d0fcc537338e124f34f1ab274"
  }';
begin
  if to_regclass('public.texting_registrations') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.texting_registrations') and objsubid = 0 and description like 'Zella Voice: texting registration (10DLC)%') then
    raise exception 'VERSION_MISMATCH: texting_registrations is missing: apply sql/zella_texting_registration.sql first';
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

-- M9: the registration becomes approved. M10: it is rejected (AA33: the carriers give no fix-by date)
create or replace function public.zella_email_texting_registration_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_numbers integer;
begin
  if new.status = 'rejected' and new.rejected_at is not null and (tg_op = 'INSERT' or old.status is distinct from 'rejected') then
    begin
      perform public.zella_business_email(new.business_id, 'M10', new.business_id::text || ':' || (extract(epoch from new.rejected_at) * 1000000)::bigint,
        jsonb_build_object('carrierSaid', new.rejection_reason), public.zella_email_people(new.business_id, array['owner']));
    exception when others then perform public.zella_email_failed(new.business_id, 'M10');
    end;
    return null;
  end if;
  if new.status is distinct from 'approved' or new.approved_at is null or (tg_op = 'UPDATE' and old.status = 'approved') then return null; end if;
  begin
    select count(*) into v_numbers from public.business_phone_numbers n where n.business_id = new.business_id and n.status = 'active';
    if v_numbers = 0 then
      perform public.zella_platform_alert('business_email_held', 'A texting approved email was not sent',
        'M9: the business has no active number of its own, so it can''t text its customers yet (D1). Email it once a number is active.',
        'warning', new.business_id, 'm9:' || new.business_id::text || ':' || (extract(epoch from new.approved_at) * 1000000)::bigint, '{}'::jsonb);
      return null;
    end if;
    perform public.zella_business_email(new.business_id, 'M9', new.business_id::text || ':' || (extract(epoch from new.approved_at) * 1000000)::bigint,
      jsonb_build_object('date', public.zella_business_time_text(new.business_id, new.approved_at, false), 'numbers', v_numbers),
      public.zella_email_people(new.business_id, array['owner', 'admin']));
  exception when others then perform public.zella_email_failed(new.business_id, 'M9');
  end;
  return null;
end $$;
revoke all on function public.zella_email_texting_registration_trg() from public, anon, authenticated;

drop trigger if exists zella_email_texting_registration on public.texting_registrations;
create trigger zella_email_texting_registration after insert or update of status on public.texting_registrations
  for each row execute function public.zella_email_texting_registration_trg();

commit;
