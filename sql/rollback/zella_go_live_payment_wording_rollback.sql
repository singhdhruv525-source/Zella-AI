-- Rollback of sql/zella_go_live_payment_wording.sql: puts zella_activation_checks back exactly as archived.
-- Refuses (ROLLBACK_DRIFT) if it is neither that file's version nor the original. Safe to run twice.
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_activation_checks(uuid)": ["04c12adfc77e83f79483eb4ceb038742", "695095b914c7022f1ce4c965dccd4662"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then continue; end if;
    if md5(d) <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not the version zella_go_live_payment_wording.sql made', s; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_go_live_payment_wording' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_go_live_payment_wording';
end $$;

commit;
