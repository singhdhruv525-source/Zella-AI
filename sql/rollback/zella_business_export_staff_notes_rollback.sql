-- Restore the previous export list only when the private notes table is absent.
begin;

do $$
declare
  f regprocedure := to_regprocedure('public.zella_export_tables()');
  d text := pg_get_functiondef(f);
begin
  if md5(d) = 'aba79deaddde7257e17b778805caa099' then return; end if;
  if md5(d) is distinct from '691dbf2a9de58f442eaad6e7c5a7c3b6' then
    raise exception 'ROLLBACK_DRIFT: unexpected zella_export_tables() definition';
  end if;

  -- The staff notes rollback keeps the private table and its rows.
  if to_regclass('public.business_staff_notes') is not null then
    raise exception 'STAFF_NOTES_EXIST: restoring the old export list would expose private notes';
  end if;

  execute replace(d, $t$'business_export_jobs', 'business_staff_notes')$t$, $t$'business_export_jobs')$t$);
  if md5(pg_get_functiondef(f)) <> 'aba79deaddde7257e17b778805caa099' then
    raise exception 'ROLLBACK_DRIFT: unexpected zella_export_tables() definition after change';
  end if;
end $$;

commit;
