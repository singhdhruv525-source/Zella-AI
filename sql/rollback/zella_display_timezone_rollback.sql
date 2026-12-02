-- Undoes sql/zella_display_timezone.sql: puts back zella_my_profile exactly, drops zella_save_my_display_timezone,
-- the trigger zella_profile_timezone_check and its function. The column profiles.display_timezone is dropped only
-- while nobody has set a zone; once one is stored the column and its values are kept (DB-4). Refuses
-- (ROLLBACK_DRIFT) when a function has changed since. Safe to run twice.
begin;


do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_my_profile()": "8732444b1c4366a9da57f7fd6bd93e79"
}';
  added constant jsonb := '{
    "public.zella_profile_timezone_trg()": "17e87a7d7411647cd98f01a9733444df",
    "public.zella_save_my_display_timezone(text)": "8270fcd96f1410f632b26c9a0ef3c1fa"
}';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    if md5(pg_get_functiondef(to_regprocedure(s))) <> replaced ->> s and md5(pg_get_functiondef(to_regprocedure(s))) <> (select r.before from (values ('public.zella_my_profile()', '07d37ff006e22f8308866bfa86525313')) r(sig, before) where r.sig = s) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
end $$;

-- ---- restored: public.zella_my_profile()
CREATE OR REPLACE FUNCTION public.zella_my_profile()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('first_name', p.first_name, 'last_name', p.last_name, 'phone', p.phone, 'avatar_url', p.avatar_url)
    from public.profiles p where p.id = auth.uid();
$function$;

drop function if exists public.zella_save_my_display_timezone(text);
drop trigger if exists zella_profile_timezone_check on public.profiles;
drop function if exists public.zella_profile_timezone_trg();
do $$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'profiles' and column_name = 'display_timezone') then
    if exists (select 1 from public.profiles where display_timezone is not null) then
      raise notice 'zella_display_timezone rollback: profiles.display_timezone kept (values stored)';
    else
      alter table public.profiles drop column display_timezone;
    end if;
  end if;
end $$;

commit;
