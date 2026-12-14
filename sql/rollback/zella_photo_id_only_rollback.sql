-- Undoes sql/zella_photo_id_only.sql exactly: the four replaced functions come back from zella_function_archive, so the
-- business registration is required again for the owner's identity, for finishing Create Business and in Verification's
-- Missing list. A function changed after that file is not overwritten (ROLLBACK_DRIFT, nothing undone). No data is
-- touched. Safe to run twice.
begin;
set local client_min_messages = warning;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_now text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_photo_id_only' loop
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    if v_now is distinct from a.definition_md5 and v_now not in ('033898c435ded84e430e3eef873c3538', '41fd4136bb0612d68e977c131d6d86cf',
                                                                 '3bf3a840a35c59faa585dc0cf428f12f', '48aecc481f0595098d257a987e28c5b0') then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_photo_id_only; nothing was undone', a.signature;
    end if;
  end loop;
  for a in select * from public.zella_function_archive where migration = 'zella_photo_id_only' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_photo_id_only';
end $$;
commit;
