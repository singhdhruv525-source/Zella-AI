-- Undoes sql/zella_number_orders_per_business.sql exactly: zella_number_order_fits goes; the trigger
-- zella_number_orders_reserved on business_phone_numbers and its function go; zella_number_orders_list(actor,
-- limit, business) and zella_number_order_request(..., purpose) go and the old signatures come back from
-- zella_function_archive with their grants as before (the server only); zella_number_order_decide, _claim,
-- zella_addons_request_numbers and zella_location_number_order come back in place (their grants are kept); the
-- number_orders_purpose_check and number_orders_replacement_check constraints and the number_orders.purpose,
-- replacement and replacement_reason columns are dropped (the only data lost is those markers; every order row stays). A function changed or dropped after that file, or an old signature made again
-- meanwhile, or the trigger replaced, switched off or dropped since, is not overwritten (ROLLBACK_DRIFT, nothing
-- undone). Roll the owner-provision-business edge function and the web app back first: the old list doesn't take a
-- business. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; f record;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_number_orders_per_business') then
    -- nothing archived: the file was never applied, or this rollback already ran. Its functions without the archive are drift
    if to_regprocedure('public.zella_number_order_fits(uuid,uuid)') is not null or to_regprocedure('public.zella_number_orders_list(uuid,integer,uuid)') is not null
       or to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)') is not null
       or to_regprocedure('public.zella_number_orders_reserved_trg()') is not null
       or to_regprocedure('public.zella_business_has_main_number(uuid)') is not null
       or exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved') then
      raise exception 'ROLLBACK_DRIFT: zella_number_orders_per_business''s functions exist without their archived originals; nothing was undone';
    end if;
    return;
  end if;
  -- every function must be exactly the file's (a dropped one, md5 null, is drift too), and the old signatures still gone
  for f in select * from (values
      ('public.zella_number_order_fits(uuid,uuid)', 'e94da648b3d0f15ecab65c64d67e2768'),
      ('public.zella_number_orders_reserved_trg()', '0b90face54642d96749099b3e486e95f'),
      ('public.zella_business_has_main_number(uuid)', '6b06ac66f789e1078d7474d53c11cad8'),
      ('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid,text,boolean,text)', '05c4c692b6e6ae69ba6301dc035a81c1'),
      ('public.zella_number_order_decide(uuid,uuid,boolean,text)', '7784037f63b3a3ae4736eec1c6da282e'),
      ('public.zella_number_order_claim(uuid,uuid)', '1a355c2978a83e3568ed600462f9012b'),
      ('public.zella_addons_request_numbers(uuid,uuid,jsonb,text)', 'bdf882e763def918120b1d4ff7b6dc91'),
      ('public.zella_location_number_order(uuid,text,text,uuid)', '603007060db9ac2099c12e9655127600'),
      ('public.zella_number_orders_list(uuid,integer,uuid)', '7ad690bfbdf14f324c7ab877f1d4e060')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) is distinct from f.want then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_number_orders_per_business; nothing was undone', f.sig;
    end if;
  end loop;
  if to_regprocedure('public.zella_number_orders_list(uuid,integer)') is not null
     or to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)') is not null then
    raise exception 'ROLLBACK_DRIFT: an old signature was made again after zella_number_orders_per_business; nothing was undone';
  end if;
  -- the trigger must be exactly the file's: on business_phone_numbers, enabled, calling its function, the same definition
  -- (one replaced, switched off or dropped since is drift; CodeAnt on #832)
  if not exists (select 1 from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_number_orders_reserved'
                   and tgenabled = 'O' and tgfoid = 'public.zella_number_orders_reserved_trg()'::regprocedure
                   and md5(pg_get_triggerdef(oid)) = '84c1045c14b9b2211aab22a1dbead7e0') then
    raise exception 'ROLLBACK_DRIFT: the trigger zella_number_orders_reserved changed after zella_number_orders_per_business; nothing was undone';
  end if;
  -- the new signatures first, so an old one coming back is never ambiguous beside them
  drop function public.zella_number_orders_list(uuid, integer, uuid);
  drop function public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid, text, boolean, text);
  for a in select * from public.zella_function_archive where migration = 'zella_number_orders_per_business' loop
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(a.signature))) is distinct from a.definition_md5 then
      raise exception 'ROLLBACK_DRIFT: the restored % is not the archived one; nothing was undone', a.signature;
    end if;
  end loop;
  revoke all on function public.zella_number_orders_list(uuid, integer) from public, anon, authenticated;
  grant execute on function public.zella_number_orders_list(uuid, integer) to service_role;
  revoke all on function public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid) from public, anon, authenticated;
  grant execute on function public.zella_number_order_request(uuid, text, text, uuid, text, text, uuid) to service_role;
  drop function public.zella_number_order_fits(uuid, uuid);
  -- business_phone_numbers routes every inbound call (AI-12): wait at most 2 seconds for it
  set local lock_timeout = '2s';
  drop trigger zella_number_orders_reserved on public.business_phone_numbers;
  drop function public.zella_number_orders_reserved_trg();
  -- decide and claim (restored above) no longer read it
  drop function public.zella_business_has_main_number(uuid);
  alter table public.number_orders drop constraint if exists number_orders_replacement_check;
  alter table public.number_orders drop column if exists replacement_reason;
  alter table public.number_orders drop column if exists replacement;
  alter table public.number_orders drop constraint if exists number_orders_purpose_check;
  alter table public.number_orders drop column if exists purpose;
  delete from public.zella_function_archive where migration = 'zella_number_orders_per_business';
end $$;
commit;
