-- Undoes sql/zella_number_order_requests_off.sql: the reverse text replacements restore zella_number_order_request and
-- zella_number_order_claim exactly (production's versions). Any other version stops with ROLLBACK_DRIFT and nothing
-- changes. Every order and audit row is kept. Safe to run twice. Afterwards only the edge function checks the switch.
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
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    h := md5(pg_get_functiondef(f.sig::regprocedure));
    continue when h = f.old_md5;
    if h <> f.new_md5 then raise exception 'ROLLBACK_DRIFT: % has changed since this migration', f.sig; end if;
    d := replace(pg_get_functiondef(f.sig::regprocedure), f.n1, f.o1);
    if f.o2 is not null then d := replace(d, f.n2, f.o2); end if;
    execute d;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.old_md5 then raise exception 'ROLLBACK_FAILED: %', f.sig; end if;
  end loop;
end $$;
commit;
