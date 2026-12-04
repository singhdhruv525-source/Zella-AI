-- After zella_privacy_retention.sql, include customer_requests.resolution_note in the
-- existing customer and business scoped scrub. Keep workflow state and Vapi deletion intact.
-- This changes future erasures only. Review previously fulfilled erasures separately.
-- Rollback: sql/rollback/zella_erase_customer_resolution_note_rollback.sql.
begin;
do $$
declare
  f constant regprocedure := to_regprocedure('public.zella_erase_customer(uuid,uuid)');
  before_fields constant text := $fields$'resolution','contact_name'$fields$;
  after_fields constant text := $fields$'resolution','resolution_note','contact_name'$fields$;
  d text := pg_get_functiondef(f);
  patched constant text := '389b0421fde19766c8f8223e27aeec5b';
begin
  if md5(d) = patched then return; end if;
  if md5(d) is distinct from 'cb3dea72734a983fefb44551d09f95fe' then
    raise exception 'VERSION_MISMATCH: expected zella_erase_customer from zella_privacy_retention.sql';
  end if;
  d := replace(d, before_fields, after_fields);
  if md5(d) <> patched then
    raise exception 'VERSION_MISMATCH: unexpected patched zella_erase_customer definition';
  end if;
  execute d;
end $$;
commit;
