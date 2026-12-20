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
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_my_profile()": [
        "07d37ff006e22f8308866bfa86525313",
        "8732444b1c4366a9da57f7fd6bd93e79"
    ]
}';
  added constant jsonb := '{
    "public.zella_profile_timezone_trg()": "17e87a7d7411647cd98f01a9733444df",
    "public.zella_save_my_display_timezone(text)": "546f44263c2f897e408613d828e91a6f"
}';
begin

  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if 1 > 0 and n_before = 1 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 1 > 0 and n_after = 1 and n_added < 2 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;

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

-- ---- replaced: public.zella_my_profile()
CREATE OR REPLACE FUNCTION public.zella_my_profile()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name, 'phone', p.phone, 'avatar_url', p.avatar_url, 'display_timezone', p.display_timezone)
    from public.profiles p where p.id = auth.uid();
$function$;

revoke all on function public.zella_profile_timezone_trg() from public, anon, authenticated;
revoke all on function public.zella_save_my_display_timezone(text) from public, anon;
grant execute on function public.zella_save_my_display_timezone(text) to authenticated;

commit;
