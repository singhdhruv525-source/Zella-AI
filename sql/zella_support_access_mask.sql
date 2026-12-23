-- Zella Voice: inside support access, a customer's phone number shows only its last 4 digits (owner, 20 Dec 2026:
-- "Mask numbers there too"; the standing rule: no customer phone numbers on the admin dashboard).
-- What changes: zella_support_access_read's contact_details rows return the phone through public.zella_admin_mask, the
-- mask the rest of the admin uses ("+15550100123" -> "…0123"). Names and emails are returned as recorded; call
-- transcripts are unchanged. Nothing else changes: the checks (support.manage, two step sign in, the admin who opened
-- the grant, open and not expired, an area it covers), the 50 row limit and the audit of every view are the same.
-- Version guard: the function must be production's (md5 5cbb085c944643888cf14931070fd6c0, read only 20 Dec 2026,
-- sql/zella_support_access.sql) or this file's own (VERSION_MISMATCH otherwise). The replaced definition is archived
-- first (zella_function_archive). Safe to run twice. Read committed, under the zella_schema_change lock.
-- Grants: unchanged (CREATE OR REPLACE keeps them). Apply after sql/zella_support_ticket_categories.sql (deploy order).
-- Verify: select md5(pg_get_functiondef('public.zella_support_access_read(uuid,text,integer,integer)'::regprocedure));
--   -> 779b9cf0be6dae75f560882d8bbfe276
-- Tests: tests/support_access_mask/run.sh. Rollback: sql/rollback/zella_support_access_mask_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_admin_mask(text)') is null then raise exception 'VERSION_MISMATCH: zella_admin_mask is missing'; end if;
  if to_regprocedure('public.zella_support_access_read(uuid,text,integer,integer)') is null
     or md5(pg_get_functiondef('public.zella_support_access_read(uuid,text,integer,integer)'::regprocedure)) not in ('5cbb085c944643888cf14931070fd6c0', '779b9cf0be6dae75f560882d8bbfe276') then
    raise exception 'VERSION_MISMATCH: zella_support_access_read is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced function (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_support_access_mask', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_support_access_read(uuid,text,integer,integer)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = '5cbb085c944643888cf14931070fd6c0'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_support_access_read(p_grant uuid, p_area text, p_limit integer DEFAULT 20, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_uid uuid := public.zella_admin_require('support.manage'); g public.support_access_grants; v_rows jsonb;
  v_limit integer := least(greatest(coalesce(p_limit, 20), 1), 50); v_offset integer := greatest(coalesce(p_offset, 0), 0);
begin
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into g from public.support_access_grants where id = p_grant;
  if g.id is null or g.opened_by <> v_uid then raise exception 'NOT_ALLOWED'; end if;
  if g.closed_at is not null or g.expires_at <= now() then raise exception 'ACCESS_ENDED'; end if;
  if p_area is null or not (p_area = any (g.areas)) then raise exception 'AREA_NOT_OPEN'; end if;
  if p_area = 'transcripts' then
    select coalesce(jsonb_agg(jsonb_build_object('call_id', c.id, 'at', coalesce(c.started_at, c.created_at), 'summary', c.summary, 'transcript', c.transcript)), '[]'::jsonb) into v_rows
      from (select * from public.calls where business_id = g.business_id and transcript is not null order by created_at desc, id limit v_limit offset v_offset) c;
  else
    select coalesce(jsonb_agg(jsonb_build_object('customer_id', c.id, 'name', btrim(coalesce(c.first_name, '') || ' ' || coalesce(c.last_name, '')), 'phone', public.zella_admin_mask(c.phone), 'email', c.email)), '[]'::jsonb) into v_rows
      from (select * from public.customers where business_id = g.business_id order by created_at desc, id limit v_limit offset v_offset) c;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (g.business_id, v_uid, 'support.access_viewed', 'support_access_grant', g.id, null,
          jsonb_build_object('area', p_area, 'limit', v_limit, 'offset', v_offset, 'rows', jsonb_array_length(v_rows)));
  return jsonb_build_object('grant_id', g.id, 'area', p_area, 'expires_at', g.expires_at, 'rows', v_rows);
end $function$
;

do $$ begin
  if md5(pg_get_functiondef('public.zella_support_access_read(uuid,text,integer,integer)'::regprocedure)) <> '779b9cf0be6dae75f560882d8bbfe276' then
    raise exception 'VERSION_MISMATCH: zella_support_access_read is not this file''s version after applying';
  end if;
  if (select count(*) from public.zella_function_archive where migration = 'zella_support_access_mask') <> 1 then
    raise exception 'VERSION_MISMATCH: the replaced zella_support_access_read was not archived';
  end if;
end $$;
commit;
