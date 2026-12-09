-- Exact rollback of sql/zella_support_access_admin_end.sql: zella_support_access_close goes back to the version of
-- sql/zella_support_access.sql (owners of the business and the opener only), and zella_support_access_list to that
-- file's version (the 50 newest grants only). Grants, audit rows and closes already made are kept. Refuses
-- (ROLLBACK_DRIFT) a close or list function neither file made; both md5s are checked after the restore. Safe to run
-- twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v text;
begin
  if to_regprocedure('public.zella_support_access_close(uuid,text)') is null then
    raise exception 'ROLLBACK_DRIFT: public.zella_support_access_close(uuid,text) is missing';
  end if;
  v := md5(pg_get_functiondef('public.zella_support_access_close(uuid,text)'::regprocedure));
  if v not in ('1f112ec512d282404da599ea39f82bba', 'ed4631f412fdd4d27f59a1334757fa34') then
    raise exception 'ROLLBACK_DRIFT: public.zella_support_access_close(uuid,text) is not a version this rollback knows (%)', v;
  end if;
  v := md5(pg_get_functiondef(to_regprocedure('public.zella_support_access_list(uuid)')));
  if v is null or v not in ('0197b510efe95e4da168773ecc62603c', '01c23ad6a731d8c30ace7c6def8d4502') then
    raise exception 'ROLLBACK_DRIFT: public.zella_support_access_list(uuid) is missing or not a version this rollback knows (%)', v;
  end if;
end $$;

create or replace function public.zella_support_access_close(p_grant uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); g public.support_access_grants; v_owner boolean;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into g from public.support_access_grants where id = p_grant for update;
  if g.id is null then raise exception 'NOT_FOUND'; end if;
  v_owner := exists (select 1 from public.business_members m where m.business_id = g.business_id and m.user_id = v_uid and m.status = 'active' and m.role = 'owner');
  if not v_owner and not (g.opened_by = v_uid and public.zella_admin_can('support.manage')) then raise exception 'NOT_ALLOWED'; end if;
  if g.closed_at is not null or g.expires_at <= now() then return jsonb_build_object('id', g.id, 'closed', true, 'changed', false); end if;
  update public.support_access_grants set closed_at = now(), closed_by = v_uid, close_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 300)
   where id = g.id returning * into g;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (g.business_id, v_uid, 'support.access_closed', 'support_access_grant', g.id, null,
          jsonb_build_object('by', case when v_owner then 'owner' else 'support' end, 'reason', g.close_reason));
  return jsonb_build_object('id', g.id, 'closed', true, 'changed', true, 'closed_at', g.closed_at);
end $$;

-- zella_support_access_list exactly as sql/zella_support_access.sql made it
create or replace function public.zella_support_access_list(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = auth.uid()
                                          and m.status = 'active' and m.role in ('owner', 'admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', g.id, 'ticket', 'ZV ' || upper(left(replace(g.ticket_id::text, '-', ''), 8)),
      'areas', g.areas, 'reason', g.reason, 'opened_at', g.opened_at, 'expires_at', g.expires_at, 'closed_at', g.closed_at,
      'state', case when g.closed_at is not null then 'closed' when g.expires_at <= now() then 'expired' else 'open' end,
      'views', (select count(*) from public.audit_logs a where a.entity_id = g.id and a.action = 'support.access_viewed')) order by g.opened_at desc)
    from (select * from public.support_access_grants where business_id = p_business order by opened_at desc limit 50) g), '[]'::jsonb);
end $$;
do $$ begin
  if md5(pg_get_functiondef('public.zella_support_access_list(uuid)'::regprocedure)) <> '0197b510efe95e4da168773ecc62603c' then
    raise exception 'ROLLBACK_DRIFT: zella_support_access_list did not come back exactly';
  end if;
  if md5(pg_get_functiondef('public.zella_support_access_close(uuid,text)'::regprocedure)) <> '1f112ec512d282404da599ea39f82bba' then
    raise exception 'ROLLBACK_DRIFT: zella_support_access_close did not come back exactly';
  end if;
end $$;
commit;
