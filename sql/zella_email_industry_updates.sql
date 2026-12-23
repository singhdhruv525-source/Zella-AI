-- Zella Voice: M22, "An update to how your AI receptionist works": when an industry update becomes available to a
-- business, at each reminder, and when it applies by itself after 90 days (owner decisions E3, I1, I3; rules BIZ-4,
-- NN-3, NN-11, AUT-3).
-- Purpose: the events exist on claude/industries-backend (sql/zella_admin_industries.sql):
--   - publishing a version writes one business_industry_updates row (status available, due_at 90 days on) per business
--     of the industry;
--   - zella_industry_updates_due_batch writes business_industry_update_reminders at 30, 14 and 3 days left, then
--     accepts overdue updates itself (decided_via automatic), keeping the business's own changes; the owner can undo
--     for 30 days.
--   This file adds the email to each of those transactions, to the business's active owners (I1: the owner accepts):
--   zella_email_industry_update_trg (after insert, and after update of status, on business_industry_updates):
--     available    key email:M22:<update>:available   accept by and applies by itself on (the due day)
--     applied      key email:M22:<update>:applied     only when it applied by itself (automatic); when, and undo until
--   zella_email_industry_reminder_trg (after insert on business_industry_update_reminders):
--     reminder     key email:M22:<update>:d<days>     the same facts as available, while the update still waits
--   What changes, in plain words, comes from the version documents themselves (zella_email_industry_change_words: the
--   sections that differ between the business's version and the new one), never an admin's free text. Days on the
--   business's own clock in American style (AA21, AA27). Accepting by the owner or by an admin, declining and a newer
--   version replacing it queue nothing.
--   An email that can't be queued never fails the publish, the reminder or the automatic apply: it raises a platform
--   alert (zella_email_failed, AUT-4).
-- Template: M22 gains an "applied" stage in _shared/businessEmails.js (new wording, for the owner's review with the
--   others before email_live is switched on, COM-9).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then from claude/industries-backend (6a39a09d):
--   sql/zella_industry_identity.sql, sql/zella_industry_rule_list.sql, sql/zella_admin_industries.sql. Absent or a
--   different version: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. The trigger functions and the words helper are server
--   only (revoked from public, anon and authenticated).
-- Version guard (DB-3): the source functions and the email call point must be the versions this file was written
--   against; the new functions absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M22 section).
-- Rollback: sql/rollback/zella_email_industry_updates_rollback.sql (exact; queued emails are kept as the record).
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
    "public.zella_industry_config_diff(jsonb,jsonb)": ["e20d2a4aded6f4beca5c76ce27d0985f", "sql/zella_admin_industries.sql (claude/industries-backend)"],
    "public.zella_industry_updates_due_batch(integer)": ["b77755580ff65bcc57fdbb38124e0ccf", "sql/zella_admin_industries.sql (claude/industries-backend)"],
    "public.zella_industry_update_apply(uuid,integer,uuid,text,text)": ["4c8b055b64ea02ea25e289f4b5f736ab", "sql/zella_admin_industries.sql (claude/industries-backend)"],
    "public.zella_admin_industry_publish(uuid,integer,text)": ["cf5acba48cdf0b6ddf53300403362f28", "sql/zella_admin_industries.sql (claude/industries-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_industry_change_words(uuid)": "311ad42b2dd570df549ef31ffd52931f",
    "public.zella_email_industry_update_trg()": "69649c0d9579f1488441c2e4357100a2",
    "public.zella_email_industry_reminder_trg()": "bebf4c84f721cc17751880e6399d7467"
  }';
begin
  if to_regclass('public.business_industry_updates') is null or to_regclass('public.business_industry_update_reminders') is null
     or to_regclass('public.industry_versions') is null then
    raise exception 'VERSION_MISMATCH: industry versions are missing: apply sql/zella_admin_industries.sql (claude/industries-backend) first';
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

-- what an update changes, in plain words, from the two version documents (never free text): "Updated: the words your
-- AI receptionist uses, safety wording."
create or replace function public.zella_email_industry_change_words(p_update uuid) returns text
language sql stable security definer set search_path = public as $$
  select 'Updated: ' || string_agg(case x ->> 'section'
           when 'details' then 'the industry description and how bookings work'
           when 'terminology' then 'the words your AI receptionist uses'
           when 'automation_defaults' then 'the automation defaults'
           when 'modules' then 'which features are included'
           when 'safety_rules' then 'the safety wording' end, ', ' order by o) || '.'
    from public.business_industry_updates u
    join public.industry_versions nv on nv.id = u.version_id
    left join public.industry_versions ov on ov.industry_id = u.industry_id and ov.version_no = u.from_version and ov.status = 'published'
    cross join lateral jsonb_array_elements(public.zella_industry_config_diff(coalesce(ov.config, '{}'::jsonb), nv.config)) with ordinality d(x, o)
   where u.id = p_update and (x ->> 'changed')::boolean;
$$;
revoke all on function public.zella_email_industry_change_words(uuid) from public, anon, authenticated;

create or replace function public.zella_email_industry_update_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    if tg_op = 'INSERT' and new.status = 'available' then
      perform public.zella_business_email(new.business_id, 'M22', new.id || ':available', jsonb_build_object('stage', 'available',
        'acceptBy', public.zella_business_time_text(new.business_id, new.due_at, false), 'autoApply', public.zella_business_time_text(new.business_id, new.due_at, false),
        'change', public.zella_email_industry_change_words(new.id)), public.zella_email_people(new.business_id, array['owner']));
    elsif tg_op = 'UPDATE' and new.status = 'accepted' and old.status = 'available' and new.decided_via = 'automatic' then
      perform public.zella_business_email(new.business_id, 'M22', new.id || ':applied', jsonb_build_object('stage', 'applied',
        'time', public.zella_business_time_text(new.business_id, coalesce(new.decided_at, now()), true),
        'undoUntil', public.zella_business_time_text(new.business_id, new.undo_until, false),
        'change', public.zella_email_industry_change_words(new.id)), public.zella_email_people(new.business_id, array['owner']));
    end if;
  exception when others then perform public.zella_email_failed(new.business_id, 'M22');
  end;
  return null;
end $$;
revoke all on function public.zella_email_industry_update_trg() from public, anon, authenticated;

create or replace function public.zella_email_industry_reminder_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare u public.business_industry_updates;
begin
  begin
    select * into u from public.business_industry_updates where id = new.update_id;
    if u.id is null or u.status <> 'available' or u.business_id is distinct from new.business_id then return null; end if;
    perform public.zella_business_email(u.business_id, 'M22', u.id || ':d' || new.days_left, jsonb_build_object('stage', 'reminder',
      'acceptBy', public.zella_business_time_text(u.business_id, u.due_at, false), 'autoApply', public.zella_business_time_text(u.business_id, u.due_at, false),
      'change', public.zella_email_industry_change_words(u.id)), public.zella_email_people(u.business_id, array['owner']));
  exception when others then perform public.zella_email_failed(new.business_id, 'M22');
  end;
  return null;
end $$;
revoke all on function public.zella_email_industry_reminder_trg() from public, anon, authenticated;

drop trigger if exists zella_email_industry_update on public.business_industry_updates;
create trigger zella_email_industry_update after insert or update of status on public.business_industry_updates
  for each row execute function public.zella_email_industry_update_trg();
drop trigger if exists zella_email_industry_reminder on public.business_industry_update_reminders;
create trigger zella_email_industry_reminder after insert on public.business_industry_update_reminders
  for each row execute function public.zella_email_industry_reminder_trg();

commit;
