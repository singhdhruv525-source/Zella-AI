-- Undoes sql/zella_display_timezone.sql: puts back zella_my_profile exactly, drops zella_save_my_display_timezone,
-- the trigger zella_profile_timezone_check and its function. The column profiles.display_timezone is dropped only
-- while nobody has set a zone; once one is stored the column and its values are kept (DB-4). Refuses
-- (ROLLBACK_DRIFT) when a function has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));


do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_my_profile()": "8732444b1c4366a9da57f7fd6bd93e79"
}';
  added constant jsonb := '{
    "public.zella_profile_timezone_trg()": "17e87a7d7411647cd98f01a9733444df",
    "public.zella_save_my_display_timezone(text)": "546f44263c2f897e408613d828e91a6f"
}';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced ->> s then n_after := n_after + 1;
    elsif v = (select r.before from (values ('public.zella_my_profile()', '07d37ff006e22f8308866bfa86525313')) r(sig, before) where r.sig = s) then n_before := n_before + 1;
    else raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state is accepted: this migration applied (every function its own, every helper there), or already
  -- rolled back (every function the earlier one, no helper left); anything in between is refused before any change
  if n_after > 0 and n_before > 0 then
    raise exception 'ROLLBACK_DRIFT: some functions are this migration''s and some are the earlier versions';
  end if;
  if n_before = 1 and n_added > 0 and 1 > 0 then
    raise exception 'ROLLBACK_DRIFT: a helper of this migration is installed but its functions are the earlier versions';
  end if;
  if n_after = 1 and n_added < 2 and 1 > 0 then
    raise exception 'ROLLBACK_DRIFT: this migration is applied but a helper of it is missing';
  end if;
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
  if exists (select 1 from pg_attribute a where a.attrelid = 'public.profiles'::regclass and a.attname = 'display_timezone' and not a.attisdropped
              and coalesce(col_description(a.attrelid, a.attnum), '') like 'Display only (owner decision AA23)%') then   -- only the column this file made
    if exists (select 1 from public.profiles where display_timezone is not null) then
      raise notice 'zella_display_timezone rollback: profiles.display_timezone kept (values stored)';
    else
      alter table public.profiles drop column display_timezone;
    end if;
  end if;
end $$;

commit;
