-- Exact rollback of sql/zella_staff_own_work.sql: the functions back from zella_function_archive (ROLLBACK_DRIFT when one changed
-- since), and its helper, trigger and trigger function dropped. After it staff can assign and close other people's items again (R1-1).
-- No row changes. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $do$
declare e record; a record; v_live text;
begin
  for e in select * from (values ('public.zella_staff_may_work(uuid,uuid,boolean)', '15e4d3bbdf3d6bb36c2aae951c23f105'), ('public.zella_direct_lead_guard_trg()', '1d52a0ebe9108a5cd6dffa6654a2f6bc')) t(sig, mine) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.mine then
      raise exception 'ROLLBACK_DRIFT: % changed since', e.sig;
    end if;
  end loop;
  for e in select * from (values
      ('public.zella_assign_lead(uuid,uuid)', '949a9260cbf5f95ae88d01613c8b5978', '3470871965e0ea99d5872f73ef3bcbb2'),
      ('public.zella_reassign_callback(uuid,uuid)', '11428e212deb216c43129ebafb69a030', '4aa99572cbe9d523cf7235172add910b'),
      ('public.zella_update_callback(uuid,text,text,timestamp with time zone,uuid)', '0e9dff4581a2b252b39ddc99e006a3a5', '1874795c125e8ab7af2ca67b00c22a84'),
      ('public.zella_cancel_callback(uuid,text)', 'c58db24f13ac44582d9e8a64111a2d7f', '9dc375c8f218033d7a8d6c25b6ed39ef'),
      ('public.zella_reschedule_callback(uuid,timestamp with time zone)', 'd8ff0b7680b60164fb79f0c61b12c1c7', '6ae133e00398f30ed2bbf328726726e1'),
      ('public.zella_record_callback_attempt(uuid,text,text,text,text)', '27cd1c73299d6a92ea83394910abcc52', '21b68b0b0a694fb52b3599b98fbe820c'),
      ('public.zella_complete_task(uuid,boolean)', '8058491db270cb103e8309506a7e7219', '4fc8bea9c483d6c7928823ce9b5ae8ad'),
      ('public.zella_staff_create_task(uuid,uuid,text,timestamp with time zone,uuid,text)', 'b550e0111249374709028c1606ef0e62', 'e7bffa9e450471caba89a459fa738611'),
      ('public.zella_set_lead_stage(uuid,text,text,integer)', 'e79ad9299b15b3da4ee4ca7843e4d14c', 'd50314a861fe3ed28bef3085d7471143'),
      ('public.zella_save_record(uuid,text,uuid,text,text,uuid,uuid,timestamp with time zone,jsonb)', '422ff496e39e21b31959082967da6357', 'cdcfee1d5964ea19edd91db901ac92aa'),
      ('public.zella_set_record_status(uuid,text,text)', 'dfb175b08d68f1cddbc0ff1a5e3a981c', '738f90593bdbb0f26ce45b6d2dfda191')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_staff_own_work' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_staff_own_work';
end $do$;
drop trigger if exists aa_zella_direct_lead_guard on public.customers;
drop function if exists public.zella_direct_lead_guard_trg();
drop function if exists public.zella_staff_may_work(uuid, uuid, boolean);
commit;
