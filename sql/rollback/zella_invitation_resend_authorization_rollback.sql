-- Restore the exact resend function archived by zella_invitation_resend_authorization.sql.
-- This reintroduces the authorization gap. Use only to undo the migration on a supported version.
begin;
do $$
declare
  sig constant text := 'public.zella_resend_invitation(uuid)';
  versions constant jsonb := '{"bc0872cbffde6dc83f1bb89943aef9bf":"9bac27f52a66cdc8211352dfad9d2396",
                               "a0c7a9e4e89dbbe930f0b1a1aa41781b":"969860489ef3702d74d58988c103af75"}';
  current_md5 text := md5(pg_get_functiondef(to_regprocedure(sig)));
  prior_def text;
  expected_md5 text;
begin
  select definition into prior_def from public.zella_function_archive
    where migration = 'zella_invitation_resend_authorization' and signature = sig;
  if not found and versions ? current_md5 then return; end if;

  expected_md5 := versions ->> md5(prior_def);
  if expected_md5 is null or current_md5 is distinct from expected_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version installed by this migration', sig;
  end if;

  execute prior_def;
  delete from public.zella_function_archive
    where migration = 'zella_invitation_resend_authorization' and signature = sig;
end $$;
commit;
