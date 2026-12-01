-- Zella Voice: number requests while ordering is off (owner decision A4, 1 Dec 2026; recorded in
-- docs/admin/OWNER_DECISIONS.md). A request is recorded whether or not number ordering is on: the requested row and
-- its audit row, as before. It never buys anything. Purchases stay refused while the switch is off (ARC-8), now in the
-- database too.
--   zella_number_order_request: the answer adds ordering_enabled (number_orders_enabled), so the admin is told
--     ordering is off. Nothing else changes.
--   zella_number_order_claim (the step before the provider is called): refuses ORDERS_OFF while number_orders_enabled
--     isn't true, before anything is changed. Before this, only the edge function checked the switch.
-- Who: unchanged (server only; the functions check the admin id the edge passes).
-- Version guard (DB-3, DB-7): each function must be production's version (md5 of pg_get_functiondef, from
-- sql/zella_number_orders.sql) or this file's; one exact text replacement each, checked after it is made; otherwise
-- VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Rollback: sql/rollback/zella_number_order_requests_off_rollback.sql (the reverse replacements; restores both exactly).
-- Roll this back before sql/rollback/zella_number_orders_rollback.sql, which refuses changed functions.
-- Verify: tests/number_orders_off/run.sh. Needs the owner's approval before it is applied to production.
begin;
do $$
declare f record; h text; d text;
begin
  for f in select * from (values
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)', '6b077df156b56b6b2f12e89b926ff295', '7eeb98fcab1d72c99222738cb3273031',
       $o$jsonb_build_object('repeated', true);$o$,
       $n$jsonb_build_object('repeated', true, 'ordering_enabled', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false));$n$,
       $o$jsonb_build_object('repeated', false);$o$,
       $n$jsonb_build_object('repeated', false, 'ordering_enabled', coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false));$n$),
      ('public.zella_number_order_claim(uuid,uuid)', '5be0217661298653400125c01497dd52', 'e9726cb9b1a846523ca1dab3d6e83207',
       $o$  select * into o from public.number_orders where id = p_id;$o$,
       $n$  -- owner decision A4: nothing is placed while number ordering is off (ARC-8)
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'number_orders_enabled'), false) is not true then
    raise exception 'ORDERS_OFF';
  end if;
  select * into o from public.number_orders where id = p_id;$n$,
       null, null)) v(sig, old_md5, new_md5, o1, n1, o2, n2) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    continue when h = f.new_md5;
    if h <> f.old_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', f.sig; end if;
    d := replace(pg_get_functiondef(f.sig::regprocedure), f.o1, f.n1);
    if f.o2 is not null then d := replace(d, f.o2, f.n2); end if;
    execute d;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.new_md5 then raise exception 'PATCH_FAILED: %', f.sig; end if;
  end loop;
end $$;
commit;
