-- Undoes sql/zella_admin_closures.sql: restores production's zella_add_business_closure exactly (from
-- zella_function_archive) and drops zella_admin_closures, zella_admin_closure_add, zella_admin_closure_remove and
-- zella_closure_check, only if each is exactly that file's version (otherwise ROLLBACK_DRIFT and nothing changes).
-- Every closure and every audit row is kept (DB-4). Safe to run twice. The admin's Closed days card then answers that
-- the database update is needed; the business app keeps adding closed days with its earlier checks.
begin;
do $$
declare s text; d text;
  owned constant jsonb := '{
    "public.zella_closure_check(uuid,date,date,time without time zone,time without time zone)": "9ff3fef738f6f700c316040ebf1d1a4d",
    "public.zella_admin_closures(uuid,integer)": "ff620001c1ca84c06292be9fbd97918c",
    "public.zella_admin_closure_add(uuid,date,date,text,time without time zone,time without time zone,text)": "d73256d3137af259a995f9306a4ea2c7",
    "public.zella_admin_closure_remove(uuid,uuid,text)": "a862aa193aee7b406bb2d72e2c2706e6"
  }';
  add_sig constant text := 'public.zella_add_business_closure(uuid,date,date,text,time without time zone,time without time zone)';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  if md5(pg_get_functiondef(add_sig::regprocedure)) = '9c5dc21127829d2d1cd8fd5a6c4b9b7b' then
    select definition into d from public.zella_function_archive where migration = 'zella_admin_closures' and signature = add_sig
       and definition_md5 = 'f11db8217743a29ff1892c6dbf9ea6b9';
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived zella_add_business_closure is missing'; end if;
    execute d;
  elsif md5(pg_get_functiondef(add_sig::regprocedure)) <> 'f11db8217743a29ff1892c6dbf9ea6b9' then
    raise exception 'ROLLBACK_DRIFT: % has changed since this migration', add_sig;
  end if;
  drop function if exists public.zella_admin_closure_remove(uuid, uuid, text);
  drop function if exists public.zella_admin_closure_add(uuid, date, date, text, time, time, text);
  drop function if exists public.zella_admin_closures(uuid, integer);
  drop function if exists public.zella_closure_check(uuid, date, date, time, time);
end $$;
commit;
