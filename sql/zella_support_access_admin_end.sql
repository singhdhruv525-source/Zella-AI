-- Zella Voice: an owner OR an admin of the business ends Zella Voice support access to its account (M14 "End it now",
-- owner decision D-93, 4 Dec 2026; §27 "Support access by Zella Voice"; rules SUP-2, TEN-3, TEN-9, DB-13, SEC-17).
-- Purpose: zella_support_access_close (sql/zella_support_access.sql, AA32) let only an owner of the business (or the
--   support admin who opened the grant) end it. D-93: admins too. This file replaces that function, and
--   zella_support_access_list, which listed only the 50 newest grants: an open grant with 50 newer ones was missing, so
--   it couldn't be ended from the app (SUP-2). The list now also has up to 51 grants still open, open ones first (the
--   page shows 50 and says there are more; each one ended brings the next in), then the newest; who may list is unchanged (owners and admins of the business, two step sign in). Nothing else changes in
--   either function: the business is still the one that owns the grant (never one the caller names), the person must be an
--   active member with the role owner or admin, two step sign in is still required once it is set up, ending twice or
--   ending an expired grant changes nothing, and the audit row now names the role: 'owner', 'admin' or 'support'.
-- Dependencies: sql/zella_support_access.sql (built, not applied). Absent or a different close: VERSION_MISMATCH.
-- Ending applies to every support read that starts after it commits; a read already past its check finishes its one page
--   (owner decision D-133, 5 Dec 2026: no lock is added to zella_support_access_read).
-- Who can do what after it: active owners and admins of the business end its grants; the support admin who opened a
--   grant still can; managers, staff, viewers and every other business get NOT_ALLOWED.
-- Version guard (DB-3): md5(pg_get_functiondef) of zella_support_access_close is 1f112ec512d282404da599ea39f82bba
--   (sql/zella_support_access.sql) or this file's ed4631f412fdd4d27f59a1334757fa34; zella_support_access_list is
--   0197b510efe95e4da168773ecc62603c (sql/zella_support_access.sql) or this file's 01c23ad6a731d8c30ace7c6def8d4502. Safe to run twice (DB-2).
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
  v := md5(pg_get_functiondef(to_regprocedure('public.zella_support_access_list(uuid)')));
  if v is null or v not in ('0197b510efe95e4da168773ecc62603c', '01c23ad6a731d8c30ace7c6def8d4502') then
    raise exception 'VERSION_MISMATCH: public.zella_support_access_list(uuid) is missing or not a version this file was written for (%)', v;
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

-- up to 51 grants still open (the page shows 50, and each one ended brings the next in), then the 50 newest; open ones first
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
      'views', (select count(*) from public.audit_logs a where a.entity_id = g.id and a.action = 'support.access_viewed'))
      order by (g.closed_at is null and g.expires_at > now()) desc, g.opened_at desc)
    from public.support_access_grants g
   where g.business_id = p_business
     -- zella_support_access_admin_end: open grants first, the 51 newest of them (the page shows 50 and says there are
     -- more; each one ended brings the next in, SUP-2), capped so many openings never make one huge answer (CodeAnt on #274)
     and (g.id in (select x.id from public.support_access_grants x where x.business_id = p_business and x.closed_at is null
                    and x.expires_at > now() order by x.opened_at desc limit 51)
          or g.id in (select x.id from public.support_access_grants x where x.business_id = p_business order by x.opened_at desc limit 50))), '[]'::jsonb);
end $$;
commit;
