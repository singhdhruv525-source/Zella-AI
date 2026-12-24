-- Zella Voice: a task's title never holds a phone number (23 Dec 2026). Rules DB-3, SEC (customer numbers), UX-10,
-- ARCHITECTURE section 18.4b (Tasks).
-- The gap: some titles are written from what a caller said ('Call follow up: ' and their words) or typed by a person. A title is
-- read in lists, and zella_check_overdue_tasks copies it into the overdue notices that go out as email, text and push, which the
-- screens can't clean.
-- Purpose: one trigger on crm_tasks. As a task is written or its title changes, a US or Canadian number in any usual form, or "+"
-- and a country code, becomes "this number" in the title and is kept in the details ("Number: ..."), so nothing is lost. The same
-- rule as web/src/crm/taskTitle.js, with the same spaces between the digits, which covers the titles written before this file: no existing
-- row is changed here.
-- It touches only the row being written, reads nothing and never refuses a task.
-- Version guard (DB-3): the function and the trigger are missing or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/task_title_number/run.sh (isolated database only). Rollback: sql/rollback/zella_task_title_number_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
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
declare mine oid := to_regprocedure('public.zella_task_title_number()'); trg text := (select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.crm_tasks'::regclass and tgname = 'zella_task_title_number');
begin
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_task_title_number') <> (case when mine is null then 0 else 1 end)
     or (mine is not null and md5(pg_get_functiondef(mine)) <> '5c29be8d069afb2649fbdf4a2b21295b')
     or (trg is not null and trg <> 'CREATE TRIGGER zella_task_title_number BEFORE INSERT OR UPDATE OF title ON public.crm_tasks FOR EACH ROW EXECUTE FUNCTION zella_task_title_number()') then
    raise exception 'VERSION_MISMATCH: another zella_task_title_number is there';
  end if;
end $$;

create or replace function public.zella_task_title_number() returns trigger
language plpgsql set search_path = public as $$
declare
  c_number constant text := '(?<![0-9+])(?:\+[0-9](?:[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff().-]*[0-9]){7,14}|(?:1[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*)?(?:\([0-9]{3}\)|[0-9]{3})[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*[0-9]{3}[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*[0-9]{4})(?![0-9])';
  v text;
begin
  if new.title is null or new.title !~ c_number then return new; end if;
  for v in select m[1] from regexp_matches(new.title, '(' || c_number || ')', 'g') m loop
    if position(v in coalesce(new.body, '')) = 0 then new.body := concat_ws(E'\n', nullif(new.body, ''), 'Number: ' || v); end if;
  end loop;
  new.title := regexp_replace(new.title, c_number, 'this number', 'g');
  return new;
end $$;
comment on function public.zella_task_title_number() is
  'A task''s title never holds a phone number: it moves to the details (23 Dec 2026).';
revoke all on function public.zella_task_title_number() from public, anon, authenticated;

do $$ begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.crm_tasks'::regclass and tgname = 'zella_task_title_number') then
    create trigger zella_task_title_number before insert or update of title on public.crm_tasks for each row execute function public.zella_task_title_number();
  end if;
  if md5(pg_get_functiondef('public.zella_task_title_number()'::regprocedure)) <> '5c29be8d069afb2649fbdf4a2b21295b' then
    raise exception 'VERSION_MISMATCH: zella_task_title_number is not this file''s version';
  end if;
end $$;
commit;
