NAME = 'zella_display_timezone'
HEADER = r"""
-- Zella Voice: a person's own time zone, for display only (owner decision AA23, 2 Dec 2026; date and time zone review
-- §5.1; DB-10, PRV-1). Purpose (PRV-1): to show "your time" next to a business's time when the two differ ("9:00 AM ET,
-- 6:00 AM your time"), and the times in the Zella Voice admin, which has no business clock, in the person's zone,
-- labelled. It NEVER decides "today", day or month totals, what a picked date means or opening hours: those stay on
-- the business's (or location's) clock (AA20, AA21). Nothing in the database reads it for a rule.
--
--   profiles.display_timezone   text, nullable; null = follow the device. A real IANA zone (checked by the trigger
--                               zella_profile_timezone_check: BAD_TIMEZONE; blank is stored as null). Row security and
--                               grants are the table's: each person reads and changes only their own row.
--   zella_my_profile()          also returns display_timezone
--   zella_save_my_display_timezone(p_zone)   the signed-in person sets or clears their own (NOT_SIGNED_IN, BAD_TIMEZONE)
-- Replaced (must be exactly production's version, or this file's; else VERSION_MISMATCH and nothing changes, DB-3):
-- zella_my_profile. Who: signed-in people for their own row only (TEN-4: identity from the session, never an argument).
-- Additive; no row rewritten (DB-5, DB-6). Safe to run twice; a reapply stops (VERSION_MISMATCH) and changes nothing
-- when profiles.display_timezone is there but not a nullable text column without a default, or when a trigger named
-- zella_profile_timezone_check is there with another definition: it never takes over what it didn't make. Verify: select public.zella_my_profile() as a person.
-- Needs the owner's approval before it is applied to production (NN-4). Until it is, the web app follows the device's
-- zone and says so. Rollback: sql/rollback/zella_display_timezone_rollback.sql (keeps the column, with its values,
-- once anyone has set a zone; DB-4). Tests: tests/datetime/run.sh.
"""
ADDED_SIGS = ['public.zella_profile_timezone_trg()', 'public.zella_save_my_display_timezone(text)']
ADDED = r"""
-- a column or trigger of these names that this file didn't make is never taken over
do $$
begin
  if exists (select 1 from pg_attribute a where a.attrelid = 'public.profiles'::regclass and a.attname = 'display_timezone' and not a.attisdropped
              and (a.atttypid <> 'text'::regtype or a.attnotnull or a.atthasdef)) then
    raise exception 'VERSION_MISMATCH: profiles.display_timezone already exists and is not a nullable text column without a default';
  end if;
  -- the column is this file's only when it carries this file's comment (set below; a rollback that keeps the column
  -- because a zone was saved keeps the comment too): one made by anything else is never adopted, so the rollback can't
  -- drop it
  if exists (select 1 from pg_attribute a where a.attrelid = 'public.profiles'::regclass and a.attname = 'display_timezone' and not a.attisdropped
              and coalesce(col_description(a.attrelid, a.attnum), '') not like 'Display only (owner decision AA23)%') then
    raise exception 'VERSION_MISMATCH: profiles.display_timezone already exists and was not made by this file';
  end if;
  if exists (select 1 from pg_trigger t where t.tgrelid = 'public.profiles'::regclass and t.tgname = 'zella_profile_timezone_check'
              and (t.tgenabled <> 'O' or pg_get_triggerdef(t.oid) !~ '^CREATE TRIGGER zella_profile_timezone_check BEFORE INSERT OR UPDATE OF display_timezone ON public\.profiles FOR EACH ROW EXECUTE FUNCTION (public\.)?zella_profile_timezone_trg\(\)$')) then
    raise exception 'VERSION_MISMATCH: a different trigger zella_profile_timezone_check already exists';
  end if;
end $$;
alter table public.profiles add column if not exists display_timezone text;
comment on column public.profiles.display_timezone is
  'Display only (owner decision AA23): "your time" beside a business time, and admin times. Never decides a day, a total, a picked date or opening hours.';

create or replace function public.zella_profile_timezone_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  new.display_timezone := nullif(trim(coalesce(new.display_timezone, '')), '');
  if new.display_timezone is not null and not exists (select 1 from pg_timezone_names where name = new.display_timezone) then
    raise exception 'BAD_TIMEZONE';
  end if;
  return new;
end $$;
drop trigger if exists zella_profile_timezone_check on public.profiles;
create trigger zella_profile_timezone_check before insert or update of display_timezone on public.profiles
  for each row execute function public.zella_profile_timezone_trg();

create or replace function public.zella_save_my_display_timezone(p_zone text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v text := nullif(trim(coalesce(p_zone, '')), '');
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  if v is not null and (length(v) > 64 or not exists (select 1 from pg_timezone_names where name = v)) then raise exception 'BAD_TIMEZONE'; end if;
  -- one statement: two first saves at once (no profile row yet) can't both insert
  insert into public.profiles (id, display_timezone) values (auth.uid(), v)
  on conflict (id) do update set display_timezone = excluded.display_timezone, updated_at = now();
  return jsonb_build_object('display_timezone', v);
end $$;
"""
REPLACED = [
    ('public.zella_my_profile()', [
        ("'avatar_url', p.avatar_url)", "'avatar_url', p.avatar_url, 'display_timezone', p.display_timezone)"),
    ]),
]
AFTER = r"""
revoke all on function public.zella_profile_timezone_trg() from public, anon, authenticated;
revoke all on function public.zella_save_my_display_timezone(text) from public, anon;
grant execute on function public.zella_save_my_display_timezone(text) to authenticated;
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_display_timezone.sql: puts back zella_my_profile exactly, drops zella_save_my_display_timezone,
-- the trigger zella_profile_timezone_check and its function. The column profiles.display_timezone is dropped only
-- while nobody has set a zone; once one is stored the column and its values are kept (DB-4). Refuses
-- (ROLLBACK_DRIFT) when a function has changed since. Safe to run twice.
"""
ROLLBACK = r"""
drop function if exists public.zella_save_my_display_timezone(text);
drop trigger if exists zella_profile_timezone_check on public.profiles;
drop function if exists public.zella_profile_timezone_trg();
do $$
begin
  if exists (select 1 from pg_attribute a where a.attrelid = 'public.profiles'::regclass and a.attname = 'display_timezone' and not a.attisdropped
              and coalesce(col_description(a.attrelid, a.attnum), '') like 'Display only (owner decision AA23)%') then   -- only the column this file made
    if exists (select 1 from public.profiles where display_timezone is not null) then
      raise notice 'zella_display_timezone rollback: profiles.display_timezone kept (values stored)';
    else
      alter table public.profiles drop column display_timezone;
    end if;
  end if;
end $$;
"""
