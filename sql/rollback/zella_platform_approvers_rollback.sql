-- Refuse to restore the legacy approval rules. The archived functions accept can_approve
-- and can turn on a live switch or restore full business service after one approval.
-- AA1, AA2 and AA13 still apply even when there are no pending requests. Roll forward
-- with a migration that preserves the current approval policy and all recorded decisions.
begin;

do $$
begin
  raise exception 'ROLLBACK_BLOCKED: restoring legacy approval rules would bypass owner and partner approval; roll forward instead';
end $$;

commit;
