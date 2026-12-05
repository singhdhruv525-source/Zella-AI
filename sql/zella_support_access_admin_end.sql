-- Zella Voice: an owner OR an admin of the business ends Zella Voice support access to its account (M14 "End it now",
-- owner decision D-93, 4 Dec 2026; §27 "Support access by Zella Voice"; rules SUP-2, TEN-3, TEN-9, DB-13, SEC-17).
-- Purpose: zella_support_access_close (sql/zella_support_access.sql, AA32) let only an owner of the business (or the
--   support admin who opened the grant) end it. D-93: admins too. This file replaces that one function. Nothing else
--   changes: the business is still the one that owns the grant (never one the caller names), the person must be an
--   active member with the role owner or admin, two step sign in is still required once it is set up, ending twice or
--   ending an expired grant changes nothing, and the audit row now names the role: 'owner', 'admin' or 'support'.
-- Dependencies: sql/zella_support_access.sql (built, not applied). Absent or a different close: VERSION_MISMATCH.
-- Who can do what after it: active owners and admins of the business end its grants; the support admin who opened a
--   grant still can; managers, staff, viewers and every other business get NOT_ALLOWED.
-- Version guard (DB-3): md5(pg_get_functiondef) of zella_support_access_close is 1f112ec512d282404da599ea39f82bba
--   (sql/zella_support_access.sql) or this file's ed4631f412fdd4d27f59a1334757fa34. Safe to run twice (DB-2).
-- Verify: tests/support_access_end/run.sh. Rollback: sql/rollback/zella_support_access_admin_end_rollback.sql (exact).
-- No data, grant or table changes. Needs the owner's approval before production (NN-4).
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
  if to_regclass('public.support_access_grants') is null or to_regprocedure('public.zella_support_access_close(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: support access is missing: apply sql/zella_support_access.sql first';
  end if;
  v := md5(pg_get_functiondef('public.zella_support_access_close(uuid,text)'::regprocedure));
  if v not in ('1f112ec512d282404da599ea39f82bba', 'ed4631f412fdd4d27f59a1334757fa34') then
    raise exception 'VERSION_MISMATCH: public.zella_support_access_close(uuid,text) is not a version this file was written for (%)', v;
  end if;
end $$;

create or replace function public.zella_support_access_close(p_grant uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); g public.support_access_grants; v_role text;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into g from public.support_access_grants where id = p_grant for update;
  if g.id is null then raise exception 'NOT_FOUND'; end if;
  -- the business that owns the grant, never one the caller names (TEN-3); owners and admins (D-93, TEN-9)
  select m.role into v_role from public.business_members m
   where m.business_id = g.business_id and m.user_id = v_uid and m.status = 'active' and m.role in ('owner', 'admin')
   order by m.role = 'owner' desc limit 1;
  if v_role is null and not (g.opened_by = v_uid and public.zella_admin_can('support.manage')) then raise exception 'NOT_ALLOWED'; end if;
  if g.closed_at is not null or g.expires_at <= now() then return jsonb_build_object('id', g.id, 'closed', true, 'changed', false); end if;
  update public.support_access_grants set closed_at = now(), closed_by = v_uid, close_reason = left(nullif(btrim(coalesce(p_reason, '')), ''), 300)
   where id = g.id returning * into g;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (g.business_id, v_uid, 'support.access_closed', 'support_access_grant', g.id, null,
          jsonb_build_object('by', coalesce(v_role, 'support'), 'reason', g.close_reason));
  return jsonb_build_object('id', g.id, 'closed', true, 'changed', true, 'closed_at', g.closed_at);
end $$;
commit;
