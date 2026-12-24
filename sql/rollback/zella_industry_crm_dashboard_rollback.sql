-- Rollback of sql/zella_industry_crm_dashboard.sql (exact): zella_workspace_navigation goes back to production's version
-- from zella_function_archive, the four new functions and the column crm_dashboard go away, and the industries' starting
-- records get their earlier labels back.
-- What stays, on purpose: a preset an admin saved after the change keeps that save (a notice names it); the parts of the
-- CRM an admin switched since keep their setting (industry_configurations.features, which was there before). Every
-- dashboard chosen is in Audit logs with before and after (industry.crm_dashboard_set), so dropping the column loses no record.
-- Refuses with ROLLBACK_DRIFT when something changed since, and ROLLBACK_ARCHIVE when the archived original is missing or
-- altered. Safe to run twice. Deploy the earlier owner-provision-business first or after: it says "not installed yet".
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
set local lock_timeout = '3s';
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $do$
declare
  v_nav constant text := 'public.zella_workspace_navigation(uuid)'; v_base constant text := 'bd91ba9c832b5ac91080d8d63010149e';
  v_live text := md5(pg_get_functiondef(to_regprocedure('public.zella_workspace_navigation(uuid)'))); a record; f record; r record;
  mine constant jsonb := '{
    "public.zella_admin_industry_part_counts(uuid,jsonb)": "9a65e933214d4668286846f5fd9cb72d",
    "public.zella_admin_industry_crm(uuid,uuid)": "947afada3ac04ac44a350ec386630fc0",
    "public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text)": "814b2e75f5040d0d2c8f3610b42d20b9",
    "public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text)": "dd67583c2c96fe2896881b6455c5f5ef"
  }';
begin
  if v_live is null then raise exception 'ROLLBACK_DRIFT: % is missing', v_nav; end if;
  if v_live not in (v_base, 'd62b6e6527b9920c98d4928d3aea04e4') then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', v_nav, v_live; end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
  if v_live <> v_base then
    select * into a from public.zella_function_archive where migration = 'zella_industry_crm_dashboard' and signature = v_nav;
    if not found or a.definition_md5 <> v_base or md5(a.definition) <> v_base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', v_nav;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(v_nav::regprocedure)) <> v_base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', v_nav; end if;
  end if;
  lock table public.industry_crm_presets in share row exclusive mode;
  for r in select o.row_key, o.old_value, n.old_value as after_value, p.config
             from public.zella_text_archive o
             join public.zella_text_archive n on n.migration = o.migration and n.tbl = o.tbl and n.row_key = o.row_key and n.col = 'config_after'
             join public.industry_crm_presets p on p.key = o.row_key
            where o.migration = 'zella_industry_crm_dashboard' and o.tbl = 'industry_crm_presets' and o.col = 'config' loop
    if r.config = r.after_value::jsonb then
      update public.industry_crm_presets set config = r.old_value::jsonb, updated_at = clock_timestamp() where key = r.row_key;
    else
      raise notice 'The starting records of % were saved since and stay as they are', r.row_key;
    end if;
  end loop;
  delete from public.zella_text_archive where migration = 'zella_industry_crm_dashboard';
  delete from public.zella_function_archive where migration = 'zella_industry_crm_dashboard';
end $do$;
drop function if exists public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text);
drop function if exists public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text);
drop function if exists public.zella_admin_industry_crm(uuid,uuid);
drop function if exists public.zella_admin_industry_part_counts(uuid,jsonb);
alter table public.industry_configurations drop column if exists crm_dashboard;
commit;
