-- Zella Voice: undo sql/zella_signup_drafts.sql exactly (D-348, sign-up drafts in the admin dashboard): the cron job it
-- made, its trigger, its functions and its columns go. Refuses, changing nothing:
--   ROLLBACK_DRIFT    one of this file's functions is not this file's version (someone changed it since)
--   ROLLBACK_IN_USE   an open application still has steps the team filled in and the business hasn't confirmed: without
--                     the marks, Submit would no longer wait for the business to check them
-- The staff notes go with their table (signup_staff_notes). The activity clock, the reminder and finish link markers and
-- the removal record go with their columns; drafts removed
-- before stay abandoned. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/signup_drafts/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_signup_draft_activity_trg()": "d9c4085f2fb49322fedac1f2c9dd09d5",
    "public.zella_signup_draft_step(public.signup_applications)": "a8fc8cebc3f60d0eac334232826c3fd7",
    "public.zella_signup_is_draft(public.signup_applications)": "dc73a8249bf9b50f4c88100bc51ea58b",
    "public.zella_admin_signup_draft_row(public.signup_applications)": "a508afe7f00630f04a301a77df1db599",
    "public.zella_admin_signup_drafts(text,text,integer)": "32564cd55f7e68133ae85a194e694166",
    "public.zella_admin_signup_draft_get(uuid)": "30c885dafc9c53e31aeeea3bcac61722",
    "public.zella_admin_signup_draft_contact(uuid)": "abc539581480e339a662c73364064bb9",
    "public.zella_admin_signup_draft_save(uuid,text,jsonb,timestamp with time zone)": "cb07cee11d44d6adf2ea3396610196ed",
    "public.zella_admin_signup_draft_finish_link(uuid)": "4251dd2f70cc94d65edff0fe7004ec9a",
    "public.zella_admin_signup_draft_remove(uuid,text,timestamp with time zone)": "60e3808c7fcb56f3dc481a9ec59c681a",
    "public.zella_signup_draft_purge(uuid,text,uuid)": "5e701fca08fcf15ae76cfe4823b25df7",
    "public.zella_signup_draft_notice(uuid,text)": "8163283a08408e56bc5e7ae15615e421",
    "public.zella_signup_draft_sweep()": "b6ed7c527ceedc709d04b15c7d322a83",
    "public.zella_signup_draft_marks()": "7e2ba99e4cfd5ad58c7468125e3fc712",
    "public.zella_signup_draft_confirm(text)": "d5f5f342fa41d70c989616a1bf1099a6",
    "public.zella_signup_bucket(public.signup_applications)": "bcec524c560481f12ff34d939c28310e",
    "public.zella_admin_signups(text,text,integer,integer)": "cb93b588f698006dc263a9b9aa824333",
    "public.zella_signup_staff_notes_append_only()": "3b2752288f88b3ce2c03723562a23299",
    "public.zella_admin_signup_notes(uuid)": "cf324026f44273699cb53b234b727ba6",
    "public.zella_admin_signup_note_add(uuid,text)": "a8b608ca77b7569c3b524d6a510719cf"
  }';
begin
  for f in select key, value from jsonb_each_text(owned) loop
    if to_regprocedure(f.key) is not null and md5(pg_get_functiondef(f.key::regprocedure)) <> f.value then
      raise exception 'ROLLBACK_DRIFT: % is not this file''s version (md5 %)', f.key, md5(pg_get_functiondef(f.key::regprocedure));
    end if;
  end loop;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'signup_applications' and column_name = 'staff_marks') then
    execute $q$select exists (select 1 from public.signup_applications where staff_marks <> '{}'::jsonb
                 and status in ('started', 'consented', 'business_saved', 'teach_saved', 'receptionist_saved', 'plan_chosen', 'reviewed',
                                'paid', 'held', 'hold_released', 'checklist_done', 'submitted', 'changes_requested'))$q$ into f;
    if f.exists then raise exception 'ROLLBACK_IN_USE: an open signup has steps the team filled in that the business has not confirmed'; end if;
  end if;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from public.zella_function_archive
       where migration = 'zella_signup_drafts' and signature = 'created: cron zella_signup_draft_sweep') then
    perform cron.unschedule('zella_signup_draft_sweep');
  end if;
end $$;
delete from public.zella_function_archive where migration = 'zella_signup_drafts';
drop table if exists public.signup_staff_notes;
drop function if exists public.zella_admin_signup_note_add(uuid,text);
drop function if exists public.zella_admin_signup_notes(uuid);
drop function if exists public.zella_signup_staff_notes_append_only();
drop trigger if exists zella_signup_draft_activity on public.signup_applications;
drop function if exists public.zella_signup_draft_confirm(text);
drop function if exists public.zella_signup_draft_marks();
drop function if exists public.zella_signup_draft_sweep();
drop function if exists public.zella_admin_signup_draft_remove(uuid,text,timestamp with time zone);
drop function if exists public.zella_signup_draft_purge(uuid,text,uuid);
drop function if exists public.zella_admin_signup_draft_finish_link(uuid);
drop function if exists public.zella_signup_draft_notice(uuid,text);
drop function if exists public.zella_admin_signup_draft_save(uuid,text,jsonb,timestamp with time zone);
drop function if exists public.zella_admin_signup_draft_contact(uuid);
drop function if exists public.zella_admin_signup_draft_get(uuid);
drop function if exists public.zella_admin_signups(text,text,integer,integer);
drop function if exists public.zella_admin_signup_drafts(text,text,integer);
drop function if exists public.zella_admin_signup_draft_row(public.signup_applications);
drop function if exists public.zella_signup_bucket(public.signup_applications);
drop function if exists public.zella_signup_draft_step(public.signup_applications);
drop function if exists public.zella_signup_is_draft(public.signup_applications);
drop function if exists public.zella_signup_draft_activity_trg();
drop index if exists public.signup_applications_drafts;
alter table public.signup_applications
  drop column if exists active_at, drop column if exists last_edit_by, drop column if exists staff_marks,
  drop column if exists draft_reminded_1_at, drop column if exists draft_reminded_2_at,
  drop column if exists finish_link_sent_at, drop column if exists finish_link_sent_by,
  drop column if exists removed_at, drop column if exists removed_reason, drop column if exists removed_by;
commit;
