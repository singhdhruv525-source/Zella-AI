-- Restore exactly the function left by zella_privacy_retention.sql.
-- Previously scrubbed notes cannot be restored.
begin;
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  before_fields constant text := $fields$'resolution','contact_name'$fields$;
  after_fields constant text := $fields$'resolution','resolution_note','contact_name'$fields$;
  d text := pg_get_functiondef(f);
  original constant text := 'cb3dea72734a983fefb44551d09f95fe';
begin
  if md5(d) = original then return; end if;
  if md5(d) is distinct from '389b0421fde19766c8f8223e27aeec5b' then
    raise exception 'ROLLBACK_DRIFT: zella_erase_customer has changed since the resolution note migration';
  end if;
  d := replace(d, after_fields, before_fields);
  if md5(d) <> original then
    raise exception 'ROLLBACK_DRIFT: unexpected restored zella_erase_customer definition';
  end if;
  execute d;
end $$;
commit;
