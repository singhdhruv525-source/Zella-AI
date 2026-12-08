-- Zella Voice: number orders are approved by the owner or the partner, never the person who asked, and a waiting
-- order reminds both of them again every 48 hours; nothing approves itself (owner decisions AP4, AA1 and AA15,
-- 2 Dec 2026; rules NN-3, Part 3 "money", DEC-1, ARC-5, SCL-2).
-- Before this file a number order was decided, placed, finished and resolved only by an account with the role
-- zella_owner (sql/zella_number_orders.sql); the partner could not, and a waiting order reminded nobody.
--   1. zella_number_order_decide, _claim, _finish, _resolve: "a Zella Voice owner" becomes zella_platform_is_approver
--      (the owner or the partner, sql/zella_platform_approvers.sql). The refusal code stays OWNER_REQUIRED (the rulebook's
--      "owner" covers both). The requester still can't decide (SECOND_PERSON_REQUIRED), and only the person who approved
--      places and finishes the order, as before. zella_number_order_cancel: the requester, the owner or the partner.
--   2. number_orders.reminded_at, and zella_number_orders_remind(): every order still waiting 48 hours after it was asked
--      for (or after its last reminder) raises one urgent platform alert for the owner and the partner
--      (number_order_waiting, meta.for owner_and_partner) and is audited (telephony.number_order_reminded). It never
--      changes an order's status. At most 100 orders a run.
--   3. zella_number_orders_list adds can_decide (the owner or the partner, on an order they didn't ask for),
--      can_resolve (the owner or the partner, on an order that needs a check), waiting_hours and reminded_at.
--   4. The pg_cron job zella_number_orders_remind, hourly, created switched OFF (the owner switches it on with
--      cron.alter_job); a re-run never switches it back off.
-- The five changed functions get only the marked replacements; each is archived first and must be production's
-- version (sql/zella_number_orders.sql, md5 read from the isolated copy of production) or already this file's,
-- otherwise VERSION_MISMATCH. Needs sql/zella_platform_approvers.sql. Verify: tests/aiphone_number_orders/run.sh.
-- Rollback: sql/rollback/zella_number_order_approvers_rollback.sql. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record; d text;
  mine constant jsonb := '{
    "public.zella_number_orders_remind()": "b70260e82721bb76898752b1d63ddb64"
  }';
  replaced constant jsonb := '{
    "public.zella_number_order_decide(uuid,uuid,boolean,text)": ["6bed4bb76fb04d690d6dba0bcf878556", "87881845d2ef72610b9784522a970e9a"],
    "public.zella_number_order_claim(uuid,uuid)": ["5be0217661298653400125c01497dd52", "a1a434572c60e6295af080c577150026"],
    "public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)": ["2f70695a5cb57a24e454d0c19fbc99ed", "6b247b8a912c44e7ae4191c3750cb215"],
    "public.zella_number_order_resolve(uuid,uuid,text,text,text,text)": ["06f3385235c28d535a1bcf5b26d8a379", "48e89ab77ee79521866d80a1379cb8ab"],
    "public.zella_number_order_cancel(uuid,uuid,text)": ["2e3996e7bc6f13664d73e5a476c1abc9", "b5a21f78a6e6ccc6c9d7f8235cc9d9a2"],
    "public.zella_number_orders_list(uuid,integer)": ["2bfd73dc45d808eb281915eef75bf426", "c25a1977dc4dad1a8457a033e24baa96"]
  }';
begin
  if to_regclass('public.number_orders') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_platform_approvers.sql first)';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  for f in select key as sig, value ->> 0 as before, value ->> 1 as after from jsonb_each(replaced) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.after then continue; end if;
    if md5(d) <> f.before then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', f.sig; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_number_order_approvers', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
  end loop;
end $$;

-- 1: one replacement per function (the owner check), applied to the archived production version
do $$
declare f record; d text; n integer;
begin
  for f in select * from (values
      ('public.zella_number_order_decide(uuid,uuid,boolean,text)'), ('public.zella_number_order_claim(uuid,uuid)'),
      ('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)'), ('public.zella_number_order_resolve(uuid,uuid,text,text,text,text)')) x(sig) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if position('zella_number_order_approvers' in d) > 0 then continue; end if;
    n := (length(d) - length(replace(d, $a$if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$a$, '')))
         / length($a$if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$a$);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % has its anchor % times, expected once', f.sig, n; end if;
    execute replace(d, $a$if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;$a$,
      $b$if not public.zella_platform_is_approver(p_actor) then raise exception 'OWNER_REQUIRED'; end if;   /* zella_number_order_approvers: the owner or the partner */$b$);
  end loop;
  d := pg_get_functiondef('public.zella_number_order_cancel(uuid,uuid,text)'::regprocedure);
  if position('zella_number_order_approvers' in d) = 0 then
    n := (length(d) - length(replace(d, $a$o.requested_by <> p_actor and public.zella_actor_role(p_actor) is distinct from 'zella_owner'$a$, '')))
         / length($a$o.requested_by <> p_actor and public.zella_actor_role(p_actor) is distinct from 'zella_owner'$a$);
    if n <> 1 then raise exception 'VERSION_MISMATCH: zella_number_order_cancel has its anchor % times, expected once', n; end if;
    execute replace(d, $a$o.requested_by <> p_actor and public.zella_actor_role(p_actor) is distinct from 'zella_owner'$a$,
      $b$o.requested_by <> p_actor and not public.zella_platform_is_approver(p_actor) /* zella_number_order_approvers */$b$);
  end if;
end $$;

-- 2
alter table public.number_orders add column if not exists reminded_at timestamptz;
create index if not exists number_orders_waiting_idx on public.number_orders (created_at) where status = 'requested';

create or replace function public.zella_number_orders_remind()
returns integer language plpgsql security definer set search_path = public as $$
declare o record; n integer := 0;
begin
  for o in select x.id, x.kind, x.e164, x.business_id, x.created_at from public.number_orders x
            where x.status = 'requested' and x.created_at <= now() - interval '48 hours'
              and (x.reminded_at is null or x.reminded_at <= now() - interval '48 hours')
            order by x.created_at limit 100 for update skip locked loop
    perform public.zella_platform_alert('number_order_waiting',
      'A number order has waited ' || floor(extract(epoch from now() - o.created_at) / 86400)::int || ' days for the owner or the partner',
      'A ' || o.kind || ' of the number ending ' || right(o.e164, 4) || ' is waiting. Nothing is bought or released until one of you decides.',
      'urgent', o.business_id, o.id::text, jsonb_build_object('order', o.id, 'for', 'owner_and_partner'));
    update public.number_orders set reminded_at = now() where id = o.id;
    perform public.zella_actor_audit(null, 'telephony.number_order_reminded', 'number_order', o.id, o.business_id, null,
      jsonb_build_object('waiting_hours', floor(extract(epoch from now() - o.created_at) / 3600)::int));
    n := n + 1;
  end loop;
  return n;
end $$;

-- 3
create or replace function public.zella_number_orders_list(p_actor uuid, p_limit integer default 50)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_platform_is_approver(p_actor);
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'kind', o.kind, 'e164', o.e164, 'business_id', o.business_id,
      'business_name', b.name, 'status', o.status, 'requested_by', o.requested_by, 'requested_by_email', ru.email, 'request_reason', o.request_reason,
      'decided_by_email', du.email, 'decided_at', o.decided_at, 'decision_reason', o.decision_reason, 'provider_order_id', o.provider_order_id,
      'provider_number_id', o.provider_number_id, 'vapi_phone_number_id', o.vapi_phone_number_id, 'error', o.error,
      'created_at', o.created_at, 'updated_at', o.updated_at,
      'can_decide', v_approver and o.status = 'requested' and o.requested_by <> p_actor,
      'can_resolve', v_approver and o.status = 'needs_check',
      'waiting_hours', case when o.status = 'requested' then floor(extract(epoch from now() - o.created_at) / 3600)::int end,
      'reminded_at', o.reminded_at) order by o.created_at desc)
    from (select * from public.number_orders order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) o
    left join public.businesses b on b.id = o.business_id
    left join auth.users ru on ru.id = o.requested_by
    left join auth.users du on du.id = o.decided_by), '[]'::jsonb);
end $$;

revoke all on function public.zella_number_orders_remind() from public, anon, authenticated;
grant execute on function public.zella_number_orders_remind() to service_role;

-- 4
do $$ declare v_id bigint; begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_number_orders_remind') then
      v_id := cron.schedule('zella_number_orders_remind', '17 * * * *', 'select public.zella_number_orders_remind()');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
