-- Retired: the archived predicate would allow active platform admins without a verified factor to use the database at AAL1.
-- Keep the AAL2 requirement (REQ-LC-04) and the archive intact. Fix issues with a forward migration that preserves MFA.
begin;
do $$
begin
  raise exception 'ROLLBACK_REFUSED: active platform admins must use AAL2'
    using hint = 'Keep sql/zella_admin_mfa.sql in place and use a forward fix that preserves administrator MFA.';
end $$;
commit;
