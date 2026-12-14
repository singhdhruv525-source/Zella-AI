-- Zella Voice: the number order list can be read for one business (owner, 14 Dec 2026; SCL-1, NN-6, UX-3).
-- Before this file zella_number_orders_list(actor, limit) returned only the 50 newest orders of all businesses, so once
-- 50 newer orders existed elsewhere a business's own open purchase dropped out of it and the setup panel (Create
-- Business, Phone and integrations) offered "Pick a free number and ask" again.
--   1. zella_number_orders_list(actor, limit, business) replaces zella_number_orders_list(actor, limit): with a business,
--      only that business's orders, newest first, with the same limit (1 to 200, 50 by default) and the same fields; a
--      business with no orders gives an empty list. Without a business (or a null one) it is exactly as before. Postgres
--      would keep the old signature as a second function beside the new one (and a call with two arguments would then be
--      ambiguous), so the old one is dropped in the same transaction; every existing caller (named or positional, one or
--      two arguments) reaches the new one unchanged. Grants as before: the server only (service_role).
--      The filter is served by the existing index number_orders_biz_id_key (business_id, id).
-- The old list must be production's version (sql/zella_number_order_approvers.sql), or the new one already this
-- file's; otherwise VERSION_MISMATCH and nothing changes. The old one is archived first (zella_function_archive). Safe to
-- run twice. Read committed, under the zella_schema_change lock. No table or row changes. Needs the owner's approval
-- (NN-4); apply it before deploying the owner-provision-business edge function that passes a business. Verify:
-- tests/number_orders_per_business/run.sh. Rollback: sql/rollback/zella_number_orders_per_business_rollback.sql (exact;
-- ROLLBACK_DRIFT if the list changed or was dropped after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare v_old text; v_new text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.number_orders') is null
     or to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  v_old := md5(pg_get_functiondef(to_regprocedure('public.zella_number_orders_list(uuid,integer)')));
  v_new := md5(pg_get_functiondef(to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)')));
  -- first run: production's list and no new one; a second run: only this file's
  if not ((v_old = 'c25a1977dc4dad1a8457a033e24baa96' and v_new is null) or (v_old is null and v_new = 'bfe9ce746fdbb21758d62ba4bfa5bacc')) then
    raise exception 'VERSION_MISMATCH: zella_number_orders_list is not the version this file was written against, or already this file''s';
  end if;
  if v_old is not null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_number_orders_per_business', 'public.zella_number_orders_list(uuid,integer)',
            pg_get_functiondef('public.zella_number_orders_list(uuid,integer)'::regprocedure), v_old)
    on conflict (migration, signature) do nothing;
  end if;
end $$;

drop function if exists public.zella_number_orders_list(uuid, integer);

-- the list, with an optional business
create or replace function public.zella_number_orders_list(p_actor uuid, p_limit integer default 50, p_business uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  -- with a business, only its orders (newest first, the same limit); without one, the newest of all, as before
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'e164', o.e164, 'business_id', o.business_id,
      'business_name', b.name, 'status', o.status, 'requested_by', o.requested_by, 'requested_by_email', ru.email, 'request_reason', o.request_reason,
      'decided_by_email', du.email, 'decided_at', o.decided_at, 'decision_reason', o.decision_reason, 'provider_order_id', o.provider_order_id,
      'provider_number_id', o.provider_number_id, 'vapi_phone_number_id', o.vapi_phone_number_id, 'error', o.error,
      'created_at', o.created_at, 'updated_at', o.updated_at,
      'can_decide', v_approver and o.status = 'requested' and o.requested_by <> p_actor,
      'can_resolve', v_approver and o.status = 'needs_check',
      'waiting_hours', case when o.status = 'requested' then floor(extract(epoch from now() - o.created_at) / 3600)::int end,
      'reminded_at', o.reminded_at) order by o.created_at desc)
    from (select * from public.number_orders x where p_business is null or x.business_id = p_business
           order by x.created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) o
    left join public.businesses b on b.id = o.business_id
    left join auth.users ru on ru.id = o.requested_by
    left join auth.users du on du.id = o.decided_by), '[]'::jsonb);
end $$;

revoke all on function public.zella_number_orders_list(uuid, integer, uuid) from public, anon, authenticated;
grant execute on function public.zella_number_orders_list(uuid, integer, uuid) to service_role;

-- the list is now exactly this file's, and the old signature is gone
do $$ begin
  if to_regprocedure('public.zella_number_orders_list(uuid,integer)') is not null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)'))) is distinct from 'bfe9ce746fdbb21758d62ba4bfa5bacc' then
    raise exception 'VERSION_MISMATCH: zella_number_orders_list is not this file''s version after applying it';
  end if;
end $$;
commit;
