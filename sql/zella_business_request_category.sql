-- Zella Voice: help requests from the CRM's Settings are stored with a category of the fixed list (22 Dec 2026).
-- Rules DB-3 (version guards), TEN-2 (who may send is unchanged), D-132 (a paused business can still ask for help).
-- The fault: sql/zella_support_ticket_categories.sql (applied 21 Dec 2026) lets support_tickets.category be only calls,
-- texts_email, calendar, billing, setup, account or other, but zella_business_request still wrote general, technical,
-- feature_request and feedback, so all four kinds of request (question, problem, feature, feedback) were refused by the
-- check. Plan change and cancellation requests write billing and worked.
-- Purpose: zella_business_request(uuid,text,text,text,jsonb), replaced: those four kinds are stored as 'other'. What was
-- asked stays in metadata.kind, as before; the screens show it (web/src/supportLabels.js). Everything else is as it was:
-- who may send, the refusals, the priorities, the metadata, the audit entry, the signature and the grants.
-- No row is changed, and the check stays as it is.
-- Replaces (archived in zella_function_archive): the version of sql/zella_settings_system.sql, md5 a97c44632f067fdd219abcc3fa5ba5a7
-- (production, read only, 22 Dec 2026).
-- Version guard (DB-3): the function is that version or this file's (md5 ce376822f4c6e37db38e0df02f3f62de, with its archive), with
-- its grants, and the category check is the fixed list; otherwise VERSION_MISMATCH and nothing changes. Read committed
-- only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_support_ticket_categories.sql (it is).
-- Verify: tests/business_request_category/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_business_request_category_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare fn oid := to_regprocedure('public.zella_business_request(uuid,text,text,text,jsonb)'); d text;
  old_md5 constant text := 'a97c44632f067fdd219abcc3fa5ba5a7';
  new_md5 constant text := 'ce376822f4c6e37db38e0df02f3f62de';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if fn is null then raise exception 'VERSION_MISMATCH: zella_business_request is missing'; end if;
  -- the grants are part of the version: signed in people and the server, nobody else
  if (select array_agg(distinct a.grantee::regrole::text order by a.grantee::regrole::text) from pg_proc p, aclexplode(p.proacl) a
        where p.oid = fn and a.privilege_type = 'EXECUTE' and a.grantee <> 0) is distinct from array['authenticated', 'postgres', 'service_role']
     or exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = fn and a.grantee = 0) then
    raise exception 'VERSION_MISMATCH: zella_business_request can be run by other roles than expected';
  end if;
  select pg_get_constraintdef(c.oid) into d from pg_constraint c
   where c.conrelid = to_regclass('public.support_tickets') and c.conname = 'support_tickets_category_check' and c.convalidated;
  if d is distinct from 'CHECK (((category IS NULL) OR (category = ANY (ARRAY[''calls''::text, ''texts_email''::text, ''calendar''::text, ''billing''::text, ''setup''::text, ''account''::text, ''other''::text]))))' then
    raise exception 'VERSION_MISMATCH: support_tickets_category_check is not the fixed list (apply sql/zella_support_ticket_categories.sql first)';
  end if;
  if md5(pg_get_functiondef(fn)) not in (old_md5, new_md5) then
    raise exception 'VERSION_MISMATCH: zella_business_request is not the version this file replaces (md5 %)', md5(pg_get_functiondef(fn));
  end if;
  if md5(pg_get_functiondef(fn)) = new_md5 and not exists (select 1 from public.zella_function_archive z
       where z.migration = 'zella_business_request_category' and z.signature = 'public.zella_business_request(uuid,text,text,text,jsonb)' and z.definition_md5 = old_md5) then
    raise exception 'VERSION_MISMATCH: zella_business_request is this file''s version, but its archived original is missing';
  end if;
  -- 0. the replaced function, kept as it was
  if md5(pg_get_functiondef(fn)) = old_md5 then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_business_request_category', 'public.zella_business_request(uuid,text,text,text,jsonb)', pg_get_functiondef(fn), old_md5);
  end if;
end $$;

-- 1. the same function, with a listed category for every kind
CREATE OR REPLACE FUNCTION public.zella_business_request(p_business_id uuid, p_kind text, p_subject text, p_description text, p_details jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_cat text; v_pri text := 'normal';
begin
  if auth.uid() is null or not public.zella_is_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if p_kind in ('plan_change', 'cancellation') and not public.zella_has_role(p_business_id, array['owner']) then raise exception 'OWNER_ONLY'; end if;
  -- the category is one of the fixed list (support_tickets_category_check); what was asked stays in metadata.kind
  v_cat := case when p_kind in ('plan_change', 'cancellation') then 'billing'
                when p_kind in ('support', 'issue', 'feature', 'feedback') then 'other' else null end;
  if v_cat is null then raise exception 'BAD_INPUT'; end if;
  if length(trim(coalesce(p_subject, ''))) < 3 then raise exception 'SUBJECT_REQUIRED'; end if;
  if p_kind = 'cancellation' then v_pri := 'high'; end if;
  if p_kind = 'issue' and coalesce(p_details ->> 'urgent', 'false') = 'true' then v_pri := 'urgent'; end if;
  insert into public.support_tickets (business_id, created_by, subject, description, status, priority, category, metadata)
  values (p_business_id, auth.uid(), left(trim(p_subject), 200), left(coalesce(p_description, ''), 5000), 'open', v_pri, v_cat,
          jsonb_build_object('kind', p_kind, 'details', coalesce(p_details, '{}'::jsonb) - 'urgent', 'source', 'business_settings'))
  returning id into v_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'business.request_' || p_kind, 'support_ticket', v_id, jsonb_build_object('subject', left(p_subject, 200)));
  return v_id;
end $function$;

do $$ begin
  if md5(pg_get_functiondef('public.zella_business_request(uuid,text,text,text,jsonb)'::regprocedure)) <> 'ce376822f4c6e37db38e0df02f3f62de' then
    raise exception 'VERSION_MISMATCH: zella_business_request did not come out as written';
  end if;
end $$;
commit;
