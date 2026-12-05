-- Exact rollback of sql/zella_support_access_admin_end.sql: zella_support_access_close goes back to the version of
-- sql/zella_support_access.sql (owners of the business and the opener only). Grants, audit rows and closes already
-- made are kept. Refuses (ROLLBACK_DRIFT) a close function neither file made. Safe to run twice.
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
commit;
