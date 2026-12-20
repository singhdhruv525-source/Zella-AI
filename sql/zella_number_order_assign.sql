-- Zella Voice: a number bought for a business is assigned to it at once (owner, 14 Dec 2026: "everything should be
-- approved from the admin dashboard", no step done by hand; COM-11, ARC-2, NN-6, DB-13).
-- Before this file a finished purchase (zella_number_order_finish, or zella_number_order_resolve after a check) left the
-- number unassigned: an admin had to add it to the business on Numbers by hand.
--   1. number_orders gains assigned_number_id (the business_phone_numbers row it made) and assign_error (why it
--      couldn't). Expand only.
--   2. zella_number_order_assign_bought(actor, order) (server only, no grants): for a completed purchase with a business
--      and nothing assigned yet, assigns the number through zella_admin_number_assign (the one rule for assigning:
--      telephony.manage, the plan limit, a closed or suspended business refused, audited telephony.number_assigned),
--      as the owner who placed the order, with the Vapi id the order recorded. A refusal never undoes the purchase
--      (it is bought at Telnyx): the order keeps completed, records the code in assign_error and raises one platform
--      alert (number_assign_failed, per order). Anything else assigns nothing.
--   3. zella_number_order_finish (production's 6b247b8a) and zella_number_order_resolve (48e89ab7): one exact text
--      change each, archived: before answering they call step 2 and answer the order as it is after it.
-- Read committed, under the zella_schema_change lock; 3 second lock wait. Version guard: each function production's or
-- this file's, the new one absent or this file's, otherwise VERSION_MISMATCH. Safe to run twice. Needs the owner's
-- approval (NN-4). Verify: tests/number_order_assign/run.sh. Rollback: sql/rollback/zella_number_order_assign_rollback.sql
-- (exact; keeps the two columns and what they recorded, DB-4).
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
declare f record; d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.number_orders') is null
     or to_regprocedure('public.zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)') is not null then
    if md5(pg_get_functiondef(to_regprocedure('public.zella_number_order_assign_bought(uuid,uuid)'))) <> '09bcedd7e094c3cf1fc4b2cc6851bb0f' then
      raise exception 'VERSION_MISMATCH: zella_number_order_assign_bought exists and is not this file''s version';
    end if;
  end if;
  for f in select * from (values
      ('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', '6b247b8a912c44e7ae4191c3750cb215', '7e1281c8031f1d540d83137c96779e81'),
      ('public.zella_number_order_resolve(uuid,uuid,text,text,text,text)', '48e89ab77ee79521866d80a1379cb8ab', '301ec23960f2f75382b496e650526b02')) v(sig, base, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.base then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_number_order_assign', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is neither the version this file builds on (%) nor this file''s', f.sig, f.base;
    end if;
  end loop;
end $$;

alter table public.number_orders add column if not exists assigned_number_id uuid;
alter table public.number_orders add column if not exists assign_error text;
comment on column public.number_orders.assigned_number_id is 'The business_phone_numbers row this purchase was assigned as (sql/zella_number_order_assign.sql)';
comment on column public.number_orders.assign_error is 'Why a completed purchase could not be assigned to its business (a database code); a person assigns it';

CREATE OR REPLACE FUNCTION public.zella_number_order_assign_bought(p_actor uuid, p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare o public.number_orders; v jsonb; v_code text;
begin
  select * into o from public.number_orders where id = p_id for update;
  if o.id is null or o.kind <> 'purchase' or o.status <> 'completed' or o.business_id is null or o.assigned_number_id is not null then
    return;
  end if;
  begin
    v := public.zella_admin_number_assign(p_actor, o.business_id, o.e164, o.vapi_phone_number_id, null, null,
           'Bought through number order ' || o.id::text, null, null);
    update public.number_orders set assigned_number_id = (v ->> 'id')::uuid, assign_error = null, updated_at = now() where id = o.id;
  exception when others then
    -- bought at Telnyx all the same: the purchase stands, a person assigns it (one alert per order)
    v_code := left(sqlerrm, 100);
    update public.number_orders set assign_error = v_code, updated_at = now() where id = o.id;
    perform public.zella_platform_alert('number_assign_failed', 'A bought number could not be assigned to its business',
      'The number was bought, but the business could not take it (' || v_code || '). Assign it on Numbers, or release it.',
      'warning', o.business_id, 'number_order:' || o.id::text, jsonb_build_object('order_id', o.id, 'code', v_code));
  end;
end $function$;
revoke all on function public.zella_number_order_assign_bought(uuid, uuid) from public, anon, authenticated;

do $$
declare d text; n text; f record;
begin
  for f in select * from (values
      ('public.zella_number_order_finish(uuid,uuid,text,text,text,text,text)', '6b247b8a912c44e7ae4191c3750cb215', '7e1281c8031f1d540d83137c96779e81'),
      ('public.zella_number_order_resolve(uuid,uuid,text,text,text,text)', '48e89ab77ee79521866d80a1379cb8ab', '301ec23960f2f75382b496e650526b02')) v(sig, base, mine) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.base then
      if (length(d) - length(replace(d, '  return to_jsonb(o);', ''))) <> length('  return to_jsonb(o);') then
        raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', f.sig;
      end if;
      n := replace(d, '  return to_jsonb(o);', '  perform public.zella_number_order_assign_bought(p_actor, o.id);   /* zella_number_order_assign */
  select * into o from public.number_orders where id = o.id;
  return to_jsonb(o);');
      if md5(n) <> f.mine then raise exception 'VERSION_MISMATCH: % would not be this file''s version', f.sig; end if;
      execute n;
    end if;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.mine then raise exception 'VERSION_MISMATCH: % is not this file''s version', f.sig; end if;
  end loop;
end $$;

commit;
