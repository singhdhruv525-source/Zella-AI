-- Undoes sql/zella_setup_actor.sql: puts the five functions back exactly as they were and drops zella_request_actor.
-- Refuses (ROLLBACK_DRIFT) if a function isn't the migration's version (or already the original), changing nothing.
-- Roll back sql/zella_setup_saves.sql first (its saves need zella_request_actor). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare k record; v text;
begin
  -- the helper first: absent (a second rollback) or exactly the migration's, else nothing is changed
  if to_regprocedure('public.zella_request_actor()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_request_actor()'))) <> '83f00cffa7f7a3814f67b32920b950a8' then
    raise exception 'ROLLBACK_DRIFT: public.zella_request_actor() changed since; nothing was changed';
  end if;
  for k in select * from (values ('public.zella_audit_privileged()', '93bd66862ff786ba2eaabacd140cfb6b', '8f2909322446a24d4880c17a0bab98b9'), ('public.zella_set_report_schedule(uuid,text,jsonb)', '4906a3dbe92efb074828881db02f4841', '43a4babf6d6ba8c9648f38b7e530d59d'), ('public.zella_knowledge_version_log()', '5f0b61b142cef58aef60221c46e3bd04', '113af52946f5fd1b95c7bcb1e09d80b3'), ('public.zella_knowledge_guard()', 'e02314fb8882a951c154f16f57fb9396', 'c14d02095780cb04f150f165fbed9405'), ('public.zella_setup_language_apply(uuid,text,text)', '9f651a862f1dddb07030c9f039a58138', '3ff63339ea34147dcbe4eb1ba775f8ac')) x(sig, after_md5, before_md5) loop
    if to_regprocedure(k.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing; nothing was changed', k.sig; end if;
    v := md5(pg_get_functiondef(to_regprocedure(k.sig)));
    if v <> k.after_md5 and v <> k.before_md5 then raise exception 'ROLLBACK_DRIFT: % changed since; nothing was changed', k.sig; end if;
  end loop;
  if to_regprocedure('public.zella_setup_save_spam(uuid,uuid,jsonb,jsonb)') is not null then
    raise exception 'ROLLBACK_DRIFT: roll back sql/zella_setup_saves.sql first; nothing was changed';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_audit_privileged()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_biz uuid; v_id uuid; v_old jsonb := '{}'::jsonb; v_new jsonb := '{}'::jsonb; v_changed text[] := '{}'; k text; o jsonb; n jsonb;
begin
  o := case when TG_OP = 'INSERT' then '{}'::jsonb else to_jsonb(OLD) end;
  n := case when TG_OP = 'DELETE' then '{}'::jsonb else to_jsonb(NEW) end;
  v_biz := nullif(coalesce(n ->> 'business_id', o ->> 'business_id', case when TG_TABLE_NAME = 'businesses' then coalesce(n ->> 'id', o ->> 'id') end), '')::uuid;
  v_id := nullif(coalesce(n ->> 'id', o ->> 'id'), '')::uuid;
  if TG_TABLE_NAME in ('business_members', 'platform_admins') then
    v_old := jsonb_build_object('role', o ->> 'role', 'status', o ->> 'status', 'user_id', o ->> 'user_id');
    v_new := jsonb_build_object('role', n ->> 'role', 'status', n ->> 'status', 'user_id', n ->> 'user_id');
    if TG_OP = 'UPDATE' and v_old = v_new then return NEW; end if;
  elsif TG_TABLE_NAME = 'businesses' then
    foreach k in array array['suspended_at', 'cancelled_at', 'cancel_at', 'is_active', 'onboarding_status'] loop
      if o -> k is distinct from n -> k then v_changed := array_append(v_changed, k); v_old := v_old || jsonb_build_object(k, o -> k); v_new := v_new || jsonb_build_object(k, n -> k); end if;
    end loop;
    if cardinality(v_changed) = 0 then return NEW; end if;
  else
    select coalesce(array_agg(key order by key), '{}') into v_changed from jsonb_each(n) e(key, value)
     where key not in ('updated_at', 'last_run_at', 'last_assigned_at') and o -> key is distinct from n -> key;
    if TG_OP = 'UPDATE' and cardinality(v_changed) = 0 then return NEW; end if;
    v_new := jsonb_build_object('changed_fields', to_jsonb(v_changed), 'name', coalesce(n ->> 'name', n ->> 'key', o ->> 'name', o ->> 'key'));
  end if;
  -- zella_draft_delete: the business is being deleted in this statement, so the row can't point at it
  if TG_OP = 'DELETE' and v_biz is not null and not exists (select 1 from public.businesses where id = v_biz) then
    v_new := v_new || jsonb_build_object('deleted_business_id', v_biz);
    v_biz := null;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (v_biz, auth.uid(), 'privileged_' || lower(TG_OP), TG_TABLE_NAME, v_id, nullif(v_old, '{}'::jsonb), v_new);
  return coalesce(NEW, OLD);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_set_report_schedule(p_business_id uuid, p_kind text, p_patch jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if auth.uid() is not null and not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  if p_kind <> 'daily_summary' or jsonb_typeof(p_patch) <> 'object' then raise exception 'BAD_INPUT'; end if;
  if p_patch ? 'local_hour' and not (jsonb_typeof(p_patch -> 'local_hour') = 'number' and (p_patch ->> 'local_hour') ~ '^\d{1,2}$' and (p_patch ->> 'local_hour')::int between 0 and 23) then raise exception 'BAD_HOUR'; end if;
  if p_patch ? 'period' and p_patch ->> 'period' not in ('yesterday', 'last_24_hours') then raise exception 'BAD_PERIOD'; end if;
  if p_patch ? 'recipient_roles' and (jsonb_typeof(p_patch -> 'recipient_roles') <> 'array' or jsonb_array_length(p_patch -> 'recipient_roles') = 0
       or exists (select 1 from jsonb_array_elements_text(p_patch -> 'recipient_roles') x where x not in ('owner', 'admin', 'manager'))) then raise exception 'BAD_RECIPIENTS'; end if;
  if p_patch ? 'enabled' and jsonb_typeof(p_patch -> 'enabled') <> 'boolean' then raise exception 'BAD_INPUT'; end if;
  select to_jsonb(s) - 'id' - 'business_id' into v_old from business_report_schedules s where s.business_id = p_business_id and s.kind = p_kind;
  if not exists (select 1 from business_report_schedules where business_id = p_business_id and kind = p_kind) then
    if not p_patch ? 'local_hour' then raise exception 'HOUR_REQUIRED' using hint = 'Choose when the report is sent.'; end if;
    insert into business_report_schedules (business_id, kind, local_hour) values (p_business_id, p_kind, (p_patch ->> 'local_hour')::int);
  end if;
  update business_report_schedules set
      enabled = coalesce((p_patch ->> 'enabled')::boolean, enabled),
      local_hour = coalesce((p_patch ->> 'local_hour')::int, local_hour),
      period = coalesce(p_patch ->> 'period', period),
      recipient_roles = case when p_patch ? 'recipient_roles' then array(select distinct jsonb_array_elements_text(p_patch -> 'recipient_roles')) else recipient_roles end,
      updated_by = auth.uid(), updated_at = now()
   where business_id = p_business_id and kind = p_kind;
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, auth.uid(), 'report_schedule_changed', 'business', p_business_id, v_old, p_patch);
  return public.zella_report_schedules(p_business_id);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_knowledge_version_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' or (new.title, new.question, new.answer, new.status, new.version) is distinct from (old.title, old.question, old.answer, old.status, old.version) then
    insert into public.knowledge_versions (item_id, business_id, version, title, question, answer, status, changed_by)
    values (new.id, new.business_id, new.version, new.title, new.question, new.answer, new.status, auth.uid());
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_knowledge_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_service boolean := coalesce(auth.role(), 'service_role') = 'service_role' and auth.uid() is null;
begin
  if tg_op = 'INSERT' then
    if not v_service then
      new.approved_by := null; new.approved_at := null;   -- only this guard sets them
      new.status := case when new.status = 'draft' then 'draft' else 'processing' end;
      new.version := 1; new.error := null; new.ready_at := null;
      new.created_by := auth.uid();
      if new.status = 'processing' then new.approved_by := auth.uid(); new.approved_at := now(); end if;
    end if;
    return new;
  end if;

  if not v_service then
    -- members may change content, archive, or send a draft for processing; nothing else
    if new.status not in ('draft', 'processing', 'archived') then
      new.status := old.status;
    end if;
    if new.status = 'ready' or (old.status = 'ready' and new.status = 'ready') then new.status := old.status; end if;
    new.ready_at := old.ready_at; new.error := old.error; new.version := old.version;
    new.business_id := old.business_id; new.created_by := old.created_by; new.gap_id := old.gap_id;
    new.approved_by := old.approved_by; new.approved_at := old.approved_at;   -- changed below only when it is approved now
    if (new.title, new.question, new.answer, new.kind) is distinct from (old.title, old.question, old.answer, old.kind)
       and new.status <> 'archived' then
      -- changed content is never live until it has been processed again
      new.status := case when old.status = 'draft' and new.status = 'draft' then 'draft' else 'processing' end;
      new.version := old.version + 1; new.error := null; new.ready_at := null;
      if new.status = 'processing' then new.approved_by := auth.uid(); new.approved_at := now(); end if;
    elsif old.status = 'draft' and new.status = 'processing' then
      new.approved_by := auth.uid(); new.approved_at := now(); new.version := old.version + 1;
    end if;
  end if;
  new.updated_at := now();
  return new;
end $function$;


CREATE OR REPLACE FUNCTION public.zella_setup_language_apply(p_business_id uuid, p_language text, p_greeting text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_primary text; v_extras text[] := '{}'; v_greeting text; v_old public.business_languages;
begin
  -- the wizard's choices: en-US, es-US, en-US+es-US (catalog codes: en-US, es)
  case coalesce(p_language, 'en-US')
    when 'en-US' then v_primary := 'en-US';
    when 'es-US' then v_primary := 'es';
    when 'en-US+es-US' then v_primary := 'en-US'; v_extras := array['es'];
    else return jsonb_build_object('ok', false, 'reason', 'UNKNOWN_LANGUAGE');
  end case;
  -- zella_admin_languages: the plan decides, as in zella_business_language_save (owner-provision-business checks the
  -- admin's businesses.manage before it calls this server only function)
  if public.zella_language_plan_refusal(p_business_id, v_primary, v_extras) is not null then
    return jsonb_build_object('ok', false, 'reason', 'PLAN_LANGUAGES', 'plan', public.zella_language_plan_info(p_business_id));
  end if;
  v_greeting := nullif(trim(regexp_replace(coalesce(p_greeting, ''), '\s+', ' ', 'g')), '');
  if v_greeting is not null and (length(v_greeting) not between 5 and 200 or v_greeting ~ '(https?://|www\.|[<>\[\]`]|\{(?!name\}))') then
    return jsonb_build_object('ok', false, 'reason', 'GREETING_TEXT');
  end if;
  select * into v_old from business_languages where business_id = p_business_id for update;
  if v_old.business_id is not null and v_old.primary_language = v_primary and v_old.extra_languages = v_extras
     and v_old.greeting is not distinct from v_greeting then
    return jsonb_build_object('ok', true, 'primary', v_primary, 'extras', to_jsonb(v_extras), 'changed', false);
  end if;
  insert into business_languages (business_id, primary_language, extra_languages, greeting, updated_by, updated_at)
  values (p_business_id, v_primary, v_extras, v_greeting, null, now())
  on conflict (business_id) do update set primary_language = excluded.primary_language, extra_languages = excluded.extra_languages,
    greeting = excluded.greeting, updated_by = null, updated_at = now();
  insert into audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, null, 'receptionist.languages_changed', 'business', p_business_id,
          case when v_old.business_id is not null then jsonb_build_object('primary', v_old.primary_language, 'extras', to_jsonb(v_old.extra_languages), 'greeting', v_old.greeting) end,
          jsonb_build_object('primary', v_primary, 'extras', to_jsonb(v_extras), 'greeting', v_greeting, 'by_platform_admin', true, 'source', 'setup_wizard'));
  return jsonb_build_object('ok', true, 'primary', v_primary, 'extras', to_jsonb(v_extras), 'changed', true);
end $function$;

drop function if exists public.zella_request_actor();

commit;
