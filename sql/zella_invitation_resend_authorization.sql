-- Enforce the staff invitation role policy when renewing an invitation (REQ-LC-06).
-- Needs zella_invitation_limits.sql; also supports its replacement in zella_date_cosmetics.sql.
-- If deploying both together, apply date cosmetics first. If this fix lands first, update the
-- pending date cosmetics migration and its rollback to preserve this guard before applying it.
-- Only owners may renew admin invitations; owner invitations use the platform owner flow.
-- Grants, rate limits and cooldown are unchanged. Verify with tests/security_fixes/invitation_resend_authorization.sh.
-- Rollback: sql/rollback/zella_invitation_resend_authorization_rollback.sql.
begin;
do $$
declare
  sig constant text := 'public.zella_resend_invitation(uuid)';
  versions constant jsonb := '{"bc0872cbffde6dc83f1bb89943aef9bf":"9bac27f52a66cdc8211352dfad9d2396",
                               "a0c7a9e4e89dbbe930f0b1a1aa41781b":"969860489ef3702d74d58988c103af75"}';
  anchor constant text := $line$  if i.status not in ('pending', 'sent', 'failed', 'expired')$line$;
  guard constant text := $guard$  if i.role = 'owner' then raise exception 'NOT_ALLOWED'; end if;
  if i.role = 'admin' and not public.zella_has_role(i.business_id, array['owner']) then raise exception 'ONLY_OWNER_CAN_INVITE_ADMIN'; end if;
$guard$;
  current_def text := pg_get_functiondef(to_regprocedure(sig));
  current_md5 text := md5(current_def);
  archived_md5 text;
  new_def text;
begin
  select md5(definition) into archived_md5 from public.zella_function_archive
    where migration = 'zella_invitation_resend_authorization' and signature = sig;
  if versions ->> archived_md5 = current_md5 then return; end if;

  new_def := replace(current_def, anchor, guard || anchor);
  if archived_md5 is not null or versions ->> current_md5 is null
     or md5(new_def) is distinct from (versions ->> current_md5) then
    raise exception 'VERSION_MISMATCH: % is not a supported version', sig;
  end if;

  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_invitation_resend_authorization', sig, current_def, current_md5);
  execute new_def;
end $$;
commit;
