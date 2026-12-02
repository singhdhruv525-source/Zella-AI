-- Rollback of sql/zella_industry_launch_gate.sql: removes the gate trigger and zella_admin_business_pilot_set, puts
-- zella_create_business_draft back exactly as archived (production's version), and removes the columns this file
-- added, only while they hold nothing a person chose:
--   businesses.industry_pilot          removed when no business is marked as a pilot, kept otherwise (NOTICE);
--   industries.launch_state, regulated removed only when this file added them (column comment), and launch_state is
--                                      still not_launched everywhere and regulated is still exactly the BIZ-8 slugs;
--                                      kept otherwise, and always kept when claude/admin-industries-page's
--                                      zella_admin_industry_status_set exists (that file owns them then).
-- Refuses (ROLLBACK_DRIFT) if zella_create_business_draft is neither this file's version nor production's. Deletes no
-- customer data; audit rows stay. Safe to run twice.
begin;
set local client_min_messages = warning;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_create_business_draft(jsonb)": ["83a944fdfe10d614387fafbaaaf395cb", "2cfb4fc3c14c138946e0b9be015e9df3"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then continue; end if;
    if md5(d) <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not the version zella_industry_launch_gate.sql made', s; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_industry_launch_gate' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_industry_launch_gate';
end $$;

drop trigger if exists zella_business_industry_gate_trg on public.businesses;
drop function if exists public.zella_business_industry_gate();
drop function if exists public.zella_admin_business_pilot_set(uuid, boolean, text);

do $$
declare v_owned boolean := to_regprocedure('public.zella_admin_industry_status_set(uuid,text,boolean,text,boolean,text)') is null;
        v_used boolean;
  marked constant text := 'select col_description(''public.industries''::regclass, a.attnum) = ''zella_industry_launch_gate'' from pg_attribute a
                            where a.attrelid = ''public.industries''::regclass and a.attname = $1 and not a.attisdropped';
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'industry_pilot') then
    execute 'select exists (select 1 from public.businesses where industry_pilot)' into v_used;
    if v_used then
      raise notice 'businesses.industry_pilot kept: businesses are marked as pilots';
    else
      alter table public.businesses drop column industry_pilot;
    end if;
  end if;
  execute marked into v_used using 'launch_state';
  if v_owned and v_used then
    execute 'select exists (select 1 from public.industries where launch_state <> ''not_launched'')' into v_used;
    if not v_used then alter table public.industries drop column launch_state; end if;   -- its check constraint goes with it
  end if;
  execute marked into v_used using 'regulated';
  if v_owned and v_used then
    execute 'select exists (select 1 from public.industries where regulated <> (slug in (''healthcare'',''dental'',''legal'',''financial-services'',''insurance'',''childcare'')))' into v_used;
    if not v_used then alter table public.industries drop column regulated; end if;
  end if;
end $$;

commit;
