-- Keep private staff notes out of whole business exports. Apply before enabling staff notes.
begin;

do $$
declare
  f regprocedure := to_regprocedure('public.zella_export_tables()');
  d text := pg_get_functiondef(f);
begin
  if md5(d) = '691dbf2a9de58f442eaad6e7c5a7c3b6' then return; end if;
  if md5(d) is distinct from 'aba79deaddde7257e17b778805caa099' then
    raise exception 'VERSION_MISMATCH: unexpected zella_export_tables() definition';
  end if;

  execute replace(d, $t$'business_export_jobs')$t$, $t$'business_export_jobs', 'business_staff_notes')$t$);
  if md5(pg_get_functiondef(f)) <> '691dbf2a9de58f442eaad6e7c5a7c3b6' then
    raise exception 'VERSION_MISMATCH: unexpected zella_export_tables() definition after change';
  end if;
end $$;

commit;
