-- Zella Voice: a viewer can't send a request to Zella Voice, and none is stored twice (22 Dec 2026). Rules ARCHITECTURE's role table ("Viewer: read
-- only; any write" refused), TEN-2, DB-3 (version guards).
-- The gap: the CRM's Settings tell a viewer "Viewers can't send requests" (and nobody signed in may insert into
-- support_tickets themselves), but zella_business_request accepted a question, problem, feature request or feedback from
-- a viewer who called it directly. No screen, edge function or workflow sends one for a viewer.
-- The second gap: the CRM looks a request up when its answer was lost, but one that arrives after that look would be
-- stored again by Try again.
-- Purpose: zella_business_request(uuid,text,text,text,jsonb), replaced:
--   1. a viewer is refused NOT_ALLOWED (a plan change or cancellation still answers them OWNER_ONLY, as before);
--   2. the same person sending the same reference (p_details.ref, a uuid the CRM makes) for the same business gets the id
--      of the request they already made, and nothing is stored, told or logged again; two at once wait for each other
--      (an advisory lock on business, person and reference). Another person or business with that reference, a request
--      without one, or one that isn't a uuid is stored as before.
-- Everyone else's answers, what is stored, the signature and the grants are unchanged. No row is changed.
-- Replaces (archived in zella_function_archive): the version of sql/zella_business_request_category.sql, md5
-- ce376822f4c6e37db38e0df02f3f62de.
-- Version guard (DB-3): the function is that version or this file's (md5 d0d536e074398c1f061244ceb38c4ac5, with its archive), with
-- its grants, and the category check is the fixed list; otherwise VERSION_MISMATCH and nothing changes. Read committed
-- only, under the zella_schema_change lock. Safe to run twice.
-- Needs, applied first: sql/zella_business_request_category.sql.
-- Verify: tests/business_request_viewer/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_business_request_viewer_rollback.sql (run it before zella_business_request_category's).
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
  old_md5 constant text := 'ce376822f4c6e37db38e0df02f3f62de';
  new_md5 constant text := 'd0d536e074398c1f061244ceb38c4ac5';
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
       where z.migration = 'zella_business_request_viewer' and z.signature = 'public.zella_business_request(uuid,text,text,text,jsonb)' and z.definition_md5 = old_md5) then
    raise exception 'VERSION_MISMATCH: zella_business_request is this file''s version, but its archived original is missing';
  end if;
  -- 0. the replaced function, kept as it was
  if md5(pg_get_functiondef(fn)) = old_md5 then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_business_request_viewer', 'public.zella_business_request(uuid,text,text,text,jsonb)', pg_get_functiondef(fn), old_md5);
  end if;
end $$;

-- 1. the same function, refusing a viewer and answering a repeated reference with the request already made
CREATE OR REPLACE FUNCTION public.zella_business_request(p_business_id uuid, p_kind text, p_subject text, p_description text, p_details jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_cat text; v_pri text := 'normal'; v_ref text := p_details ->> 'ref';
begin
  if auth.uid() is null or not public.zella_is_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if p_kind in ('plan_change', 'cancellation') and not public.zella_has_role(p_business_id, array['owner']) then raise exception 'OWNER_ONLY'; end if;
  -- a viewer only reads, as the CRM's form says
  if public.zella_has_role(p_business_id, array['viewer']) then raise exception 'NOT_ALLOWED'; end if;
  -- the category is one of the fixed list (support_tickets_category_check); what was asked stays in metadata.kind
  v_cat := case when p_kind in ('plan_change', 'cancellation') then 'billing'
                when p_kind in ('support', 'issue', 'feature', 'feedback') then 'other' else null end;
  if v_cat is null then raise exception 'BAD_INPUT'; end if;
  if length(trim(coalesce(p_subject, ''))) < 3 then raise exception 'SUBJECT_REQUIRED'; end if;
  -- the same person sending the same reference again (Try again after a lost answer) gets the request they already made;
  -- two at once wait for each other here. Without a reference (a uuid) nothing is looked up
  if v_ref ~ '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' then
    perform pg_advisory_xact_lock(hashtextextended('zella_business_request:' || p_business_id || ':' || auth.uid() || ':' || v_ref, 0));
    select t.id into v_id from public.support_tickets t
     where t.business_id = p_business_id and t.created_by = auth.uid() and t.metadata -> 'details' ->> 'ref' = v_ref
     order by t.created_at limit 1;
    if v_id is not null then return v_id; end if;
  end if;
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
  if md5(pg_get_functiondef('public.zella_business_request(uuid,text,text,text,jsonb)'::regprocedure)) <> 'd0d536e074398c1f061244ceb38c4ac5' then
    raise exception 'VERSION_MISMATCH: zella_business_request did not come out as written';
  end if;
end $$;
commit;
