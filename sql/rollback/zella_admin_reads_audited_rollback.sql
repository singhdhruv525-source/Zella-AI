-- Exact rollback of sql/zella_admin_reads_audited.sql: the seven functions back from zella_function_archive (ROLLBACK_DRIFT when one changed since), the helper
-- dropped. Audit entries already written stay. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare e record; a record; v_live text;
begin
  for e in select * from (values
      ('public.zella_admin_calls(timestamp with time zone,timestamp with time zone,uuid,text,text,text,boolean,text,integer,integer,text)', '225877eacb139d05f7414f64482bff56', 'e4e14782e13c4b79110b5cd3fc840155'),
      ('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)', '635312e6c2838ac061b2db52b80e503a', '3773002b9b48fc2ad82f884c474b263b'),
      ('public.zella_admin_runs(text,uuid,text,timestamp with time zone,timestamp with time zone,integer,integer)', '342c84f42d4e7df997abe5f5f3f0da97', 'f7aa984d820daf5435fa37eb3bdd31b1'),
      ('public.zella_admin_automations(text,text,text,uuid,uuid,integer,integer)', 'f02b02915d6f7ab29390fd83c45ca302', '12808f65cf64146e5e900ab1893454d4'),
      ('public.zella_admin_platform_emails(uuid,text,text,integer,integer)', '83be11c0f0e2935395839f0cb27239d8', 'b6c7961db069c6abad2f6b81a8425607'),
      ('public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)', '748780f7bed91975918f533968009e11', 'fd0d8f36034c9dd2545087a85bfddb2c'),
      ('public.zella_security_log(uuid,integer,timestamp with time zone)', 'ac7e2be9c71daec569586269d39a92d3', 'e4fcfaf76e290c84668320badd06680c')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_admin_reads_audited' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_admin_reads_audited';
end $do$;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_admin_note_read(uuid,text,text)', 'c5e7aa5a32c7f80de024b5c68630a738')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
commit;
