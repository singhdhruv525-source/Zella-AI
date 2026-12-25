-- Zella Voice: a website form that takes submissions always names its websites (NN-6). Audit of #1013, 24 Dec 2026.
-- WHY: a form with no allowed website takes submissions from any website. The Settings page asks for at least one, but the database did not: zella_create_website_form kept whatever
--   it was given, unchecked, and zella_website_form_save accepted an empty list, so an owner or admin calling them directly could still make an open form.
-- WHAT: both clean the list with zella_clean_origins and refuse one that is empty or wrong with BAD_ORIGIN. Saving with no website stays possible only while turning the form off.
--   Who may call them, the names, the answers and the audit record stay as they are. Two step sign in is checked for every request already (zella_pre_request, zella_admin_mfa.sql).
-- WHAT IS THERE: no row changes. Production had no website form on 24 Dec 2026 (read only count).
-- VERSION GUARD (DB-3): each function is production's version (kept in zella_function_archive) or this file's; otherwise VERSION_MISMATCH and nothing changes.
-- Safe to run twice (DB-2). TESTS: tests/website_form_sites/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_website_form_sites_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4), after the web app of #1013: the page before it made a form with no website first, which this refuses.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare r record; v text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_clean_origins(text[])') is null then raise exception 'VERSION_MISMATCH: zella_function_archive or zella_clean_origins is missing'; end if;
  for r in select * from (values ('public.zella_create_website_form(uuid,text,text[])', 'f4849922035d05998787b07c0d36dd8f', 'ebea1d6148b9cc0c6e9192993a850744'), ('public.zella_website_form_save(uuid,text,text[],boolean)', '7232ae3c2bada7e92d9cbfde81c22db5', '9f1bc478c1ce364e48b9bd6c82c8b9ef')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and not exists (select 1 from public.zella_function_archive where migration = 'zella_website_form_sites' and signature = r.sig and definition_md5 = r.old) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original is missing', r.sig; end if;
    if v = r.old then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_website_form_sites', r.sig, pg_get_functiondef(to_regprocedure(r.sig)), v) on conflict do nothing;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_website_form_sites' and signature = r.sig and definition_md5 = r.old) then raise exception 'VERSION_MISMATCH: the archive holds another original of %', r.sig; end if;
    end if;
  end loop;
end $do$;

create or replace function public.zella_create_website_form(p_business_id uuid, p_name text default 'Website', p_allowed_origins text[] default '{}')
returns text language plpgsql security definer set search_path = 'public' as $function$
declare v_key text; v_origins text[];
begin
  if auth.uid() is not null and not exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active' and m.role in ('owner','admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  v_origins := public.zella_clean_origins(p_allowed_origins);
  if cardinality(v_origins) = 0 then raise exception 'BAD_ORIGIN'; end if;   -- zella_website_form_sites: no website would mean any website
  insert into public.website_forms (business_id, name, allowed_origins) values (p_business_id, left(coalesce(nullif(trim(p_name), ''), 'Website'), 80), v_origins)
  returning public_key into v_key;
  return v_key;
end $function$;

create or replace function public.zella_website_form_save(p_form_id uuid, p_name text, p_allowed_origins text[], p_enabled boolean)
returns jsonb language plpgsql security definer set search_path = 'public' as $function$
declare f public.website_forms; v_origins text[];
begin
  select * into f from public.website_forms where id = p_form_id for update;
  if not found or auth.uid() is null or not public.zella_has_role(f.business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  v_origins := public.zella_clean_origins(p_allowed_origins);   -- after the role check: who isn't allowed learns nothing about the list, not even that it is wrong
  if cardinality(v_origins) = 0 and coalesce(p_enabled, f.enabled) then raise exception 'BAD_ORIGIN'; end if;   -- zella_website_form_sites: only a form that is off may have no website
  update public.website_forms set name = left(coalesce(nullif(trim(p_name), ''), name), 80), allowed_origins = v_origins, enabled = coalesce(p_enabled, enabled)
   where id = f.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (f.business_id, auth.uid(), 'website_form.updated', 'website_form', f.id,
          jsonb_build_object('name', f.name, 'allowed_origins', to_jsonb(f.allowed_origins), 'enabled', f.enabled),
          jsonb_build_object('name', left(coalesce(nullif(trim(p_name), ''), f.name), 80), 'allowed_origins', to_jsonb(v_origins), 'enabled', coalesce(p_enabled, f.enabled)));
  return jsonb_build_object('id', f.id, 'allowed_origins', to_jsonb(v_origins));
end $function$;

do $do$ declare r record; begin
  for r in select * from (values ('public.zella_create_website_form(uuid,text,text[])', 'f4849922035d05998787b07c0d36dd8f', 'ebea1d6148b9cc0c6e9192993a850744'), ('public.zella_website_form_save(uuid,text,text[],boolean)', '7232ae3c2bada7e92d9cbfde81c22db5', '9f1bc478c1ce364e48b9bd6c82c8b9ef')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.new then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
  end loop;
end $do$;
commit;
