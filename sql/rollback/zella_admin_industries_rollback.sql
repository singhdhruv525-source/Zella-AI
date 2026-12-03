-- Undoes sql/zella_admin_industries.sql (including the update job zella_industry_updates_due, unscheduled), only if every function is exactly that file's version (otherwise ROLLBACK_DRIFT
-- and nothing changes): zella_industry_key_for goes back to production's version (dd3926fa..., the name match only),
-- the new functions, the key trigger and the audit index are dropped. Data is never deleted (DB-4):
--   - industry_versions, industry_version_evals and business_industry_updates are dropped only while they hold nothing
--     but the version 1 baselines this file made; once a draft, a published version, an evaluation result or an
--     "update available" record exists, all three are kept, with their rows, and a notice says so.
--   - industries.key, launch_state and regulated are dropped only while they hold the values this file backfilled
--     (no owner status change in the audit log, every launch state not_launched, every regulated flag as backfilled
--     from the key, every key equal to today's name mapping); otherwise they are kept.
-- Audit rows are never touched. Safe to run twice. Industry saves then go only through the edge action industry_save.
begin;
set local client_min_messages = warning;
do $$
declare s text; known constant jsonb := '{
  "public.zella_industry_live_config(uuid)": "fecbd69a732445b32b59f5d23d4d385c",
  "public.zella_industry_version_baseline(uuid)": "dea83b2ded8e6d7ad8063e247f0d19bf",
  "public.zella_industry_section_valid(text,jsonb)": "aa0da4ceddbb8ee490ac3e5d43f837be",
  "public.zella_industry_config_diff(jsonb,jsonb)": "e20d2a4aded6f4beca5c76ce27d0985f",
  "public.zella_industry_business_versions(uuid)": "2f8ddd7511c733ade9ba56b1d4e76801",
  "public.zella_industry_draft_open(uuid,integer)": "3a307670b1e8e4965b8d17ad84394d45",
  "public.zella_industry_key_lock()": "2aba15487dc0cebdeecf4e2137792a67",
  "public.zella_admin_industries_page(jsonb)": "8353f56a6427d1f871c21af4ecf065e0",
  "public.zella_admin_industry_draft_diff(uuid)": "ab7c2393d747808ac98dffe97f7c3498",
  "public.zella_admin_industry_draft_save(uuid,jsonb,integer)": "7b4be2dc46ad9a791454cd76f8130dfa",
  "public.zella_admin_industry_safety_lines(uuid)": "fc75025e43ea62c195e5c388be35e2b7",
  "public.zella_admin_industry_safety_lines_save(uuid,text,integer,integer,text,boolean)": "432df617618960f30feccbab9a86f786",
  "public.zella_admin_industry_publish(uuid,integer,text)": "0fa170bfab8e0d7adeb6cb255e032f0c",
  "public.zella_admin_industry_status_set(uuid,text,boolean,text,boolean,text)": "37eb07ec12c1be127cf6c1318fb8d9c0",
  "public.zella_industry_draft_eval_record(uuid,integer,boolean,jsonb)": "0a5d03501204630d351d167d4b44c767",
  "public.zella_business_industry_version(uuid)": "6b69090316ae721482981fb010637ecc",
  "public.zella_industry_effective_config(uuid)": "91dbe96a9cc5a5c169ea0fb901e87529",
  "public.zella_industry_update_apply(uuid,integer,uuid,text,text)": "4c8b055b64ea02ea25e289f4b5f736ab",
  "public.zella_industry_update_undo_apply(uuid,integer,uuid,text,text)": "271a5733010fdc2f3cf858f7465f803b",
  "public.zella_business_industry_update_accept(uuid,integer)": "6bad34308aa27d615ef1d49e326a8524",
  "public.zella_business_industry_update_undo(uuid,integer)": "05c719bac0571f984a8d9a83ed770794",
  "public.zella_admin_industry_update_accept(uuid,integer,text)": "a558296a4fb130f1bd0d24afe222ae26",
  "public.zella_admin_industry_update_undo(uuid,integer,text)": "b433c5cdc8a989cea183e6989cd23d98",
  "public.zella_business_industry(uuid)": "57a89a5375fc604f7535890603007f47",
  "public.zella_admin_industry_safety_apply_all(uuid,text,integer,text,text)": "8d73991928bb5f6f1fe5fc3affa49cef",
  "public.zella_industry_updates_due_batch(integer)": "b77755580ff65bcc57fdbb38124e0ccf",
  "public.zella_industry_key_for(uuid)": "280c2240fd50e89b7a38e025b7c8eaaf"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s
       and not (s = 'public.zella_industry_key_for(uuid)' and md5(pg_get_functiondef(to_regprocedure(s))) = 'dd3926fa5541a9023ba24f9faf58f262') then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
end $$;

-- production's zella_industry_key_for (sql/zella_industry_rule_list.sql), exactly
create or replace function public.zella_industry_key_for(p_business_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_name text; v_key text;
begin
  select regexp_replace(lower(coalesce(ind.name, '')), '[^a-z]', '', 'g') into v_name
    from public.businesses b left join public.industries ind on ind.id = b.industry_id where b.id = p_business_id;
  select k.key into v_key from public.industry_crm_presets k where v_name = any (k.match) order by k.key limit 1;
  return coalesce(v_key, 'other');
end $$;
revoke all on function public.zella_industry_key_for(uuid) from public, anon, authenticated;
grant execute on function public.zella_industry_key_for(uuid) to service_role;

do $$ begin
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_industry_updates_due') then
    perform cron.unschedule('zella_industry_updates_due');
  end if;
end $$;
drop function if exists public.zella_business_industry_version(uuid);
drop function if exists public.zella_industry_effective_config(uuid);
drop function if exists public.zella_industry_update_apply(uuid,integer,uuid,text,text);
drop function if exists public.zella_industry_update_undo_apply(uuid,integer,uuid,text,text);
drop function if exists public.zella_business_industry_update_accept(uuid,integer);
drop function if exists public.zella_business_industry_update_undo(uuid,integer);
drop function if exists public.zella_admin_industry_update_accept(uuid,integer,text);
drop function if exists public.zella_admin_industry_update_undo(uuid,integer,text);
drop function if exists public.zella_business_industry(uuid);
drop function if exists public.zella_admin_industry_safety_apply_all(uuid,text,integer,text,text);
drop function if exists public.zella_industry_updates_due_batch(integer);
drop function if exists public.zella_admin_industries_page(jsonb);
drop function if exists public.zella_admin_industry_draft_diff(uuid);
drop function if exists public.zella_admin_industry_draft_save(uuid, jsonb, integer);
drop function if exists public.zella_admin_industry_safety_lines_save(uuid, text, integer, integer, text, boolean);
drop function if exists public.zella_admin_industry_safety_lines(uuid);
drop function if exists public.zella_admin_industry_publish(uuid, integer, text);
drop function if exists public.zella_admin_industry_status_set(uuid, text, boolean, text, boolean, text);
drop function if exists public.zella_industry_draft_eval_record(uuid, integer, boolean, jsonb);
drop function if exists public.zella_industry_draft_open(uuid, integer);
drop function if exists public.zella_industry_business_versions(uuid);
drop function if exists public.zella_industry_config_diff(jsonb, jsonb);
drop function if exists public.zella_industry_section_valid(text, jsonb);
drop function if exists public.zella_industry_version_baseline(uuid);
drop function if exists public.zella_industry_live_config(uuid);
drop trigger if exists industries_key_set_once on public.industries;
drop function if exists public.zella_industry_key_lock();
drop index if exists public.audit_logs_industry_changes_idx;

do $$
begin
  if to_regclass('public.industry_versions') is not null then
    if exists (select 1 from public.industry_versions where status = 'draft' or version_no > 1)
       or exists (select 1 from public.industry_version_evals) or exists (select 1 from public.business_industry_updates)
       or exists (select 1 from public.industry_safety_applications) then
      raise warning 'the industry version tables hold drafts, versions, updates or safety applications, so they are kept';
    else
      drop table public.business_industry_update_reminders;
      drop table public.industry_safety_applications;
      drop table public.business_industry_updates;
      drop table public.industry_version_evals;
      drop table public.industry_versions;
    end if;
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'key') then
    -- the stored values themselves, not only the audit log (an audit row can be gone by retention): kept unless every
    -- launch state is the default and every regulated flag is the one this file backfilled from the key
    if exists (select 1 from public.audit_logs where action = 'industry.status_changed')
       or exists (select 1 from public.industries i
                   where i.launch_state is distinct from 'not_launched'
                      or i.regulated is distinct from coalesce(i.key in ('healthcare','dental','legal','financial_services','insurance','childcare'), false))
       or exists (select 1 from public.industries i
                   where i.key is distinct from (select k.key from public.industry_crm_presets k
                                                  where regexp_replace(lower(coalesce(i.name, '')), '[^a-z]', '', 'g') = any (k.match) order by k.key limit 1)) then
      raise warning 'industries.key, launch_state and regulated hold values set after this migration, so they are kept';
    else
      alter table public.industries drop constraint if exists industries_key_check;
      alter table public.industries drop constraint if exists industries_launch_state_check;
      alter table public.industries drop column key, drop column launch_state, drop column regulated;
    end if;
  end if;
end $$;
commit;
