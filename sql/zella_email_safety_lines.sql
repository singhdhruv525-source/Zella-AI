-- Zella Voice: M23, "We updated your AI receptionist's safety wording", queued for every business of an industry when
-- the owner applies a version's safety lines to all of them at once (owner decisions I2 and E5; rules AI-4, NN-3,
-- AUT-3, TEN-8).
-- Purpose: the event exists on claude/industries-backend (sql/zella_admin_industries.sql):
--   zella_admin_industry_safety_apply_all (the Zella Voice owner only, two step sign in, a reason, the typed words
--   APPLY TO ALL; audited) writes the live safety lines and one industry_safety_applications row. This file adds the
--   emails to that same transaction:
--   zella_email_safety_lines_trg (after insert on industry_safety_applications): for each business of that industry
--     that isn't cancelled, one M23 intent (key email:M23:<application>:<business>) to its active owners. Facts: when
--     it was applied, on that business's own clock in American style with the zone named (AA21, AA27), and the new
--     safety wording itself, which is the same for every business of the industry (no other business's data, TEN-8).
--     The owner's reason is not emailed: it is free text written for the audit and could name a business.
--   One business's email that can't be queued never fails the others or the apply: it raises a platform alert
--   (zella_email_failed, AUT-4).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then from claude/industries-backend (6a39a09d):
--   sql/zella_industry_identity.sql, sql/zella_industry_rule_list.sql, sql/zella_admin_industries.sql. Absent or a
--   different version: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. Only the Zella Voice owner applies safety lines to all
--   (the source's rule, unchanged); the trigger function is server only.
-- Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M23 section).
-- Rollback: sql/rollback/zella_email_safety_lines_rollback.sql (exact; queued emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $zlock$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $zlock$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_email_people(uuid,text[],uuid)": ["f9585a8782e2d3c79a52c91cc8171369", "sql/zella_email_must.sql"],
    "public.zella_email_failed(uuid,text)": ["aaf2be8ae5ee650766ba380a3bfd5d1a", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"],
    "public.zella_admin_industry_safety_apply_all(uuid,text,integer,text,text)": ["8d73991928bb5f6f1fe5fc3affa49cef", "sql/zella_admin_industries.sql (claude/industries-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_safety_lines_trg()": "93ba6eeea745ab5b1a1bcb850c9c1074"
  }';
begin
  if to_regclass('public.industry_safety_applications') is null then
    raise exception 'VERSION_MISMATCH: industry_safety_applications is missing: apply sql/zella_admin_industries.sql (claude/industries-backend) first';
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

create or replace function public.zella_email_safety_lines_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare b record;
begin
  for b in select x.id from public.businesses x where x.industry_id = new.industry_id and x.cancelled_at is null order by x.id loop
    begin
      perform public.zella_business_email(b.id, 'M23', new.id || ':' || b.id, jsonb_build_object(
        'time', public.zella_business_time_text(b.id, new.applied_at, true), 'change', nullif(btrim(coalesce(new.after_lines, '')), '')),
        public.zella_email_people(b.id, array['owner']));
    exception when others then perform public.zella_email_failed(b.id, 'M23');
    end;
  end loop;
  return null;
end $$;
revoke all on function public.zella_email_safety_lines_trg() from public, anon, authenticated;

drop trigger if exists zella_email_safety_lines on public.industry_safety_applications;
create trigger zella_email_safety_lines after insert on public.industry_safety_applications
  for each row execute function public.zella_email_safety_lines_trg();

commit;
