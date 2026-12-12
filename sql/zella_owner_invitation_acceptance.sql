-- Zella Voice: an invited owner seat becomes active only through a current owner invitation (TEN-3, SEC-19).
-- WHY (CodeRabbit Deep Scan, medium, PR #218): production's zella_accept_my_invitations (sql/zella_invitation_hardening.sql)
-- also activated an invited owner seat when NO owner invitation was bound to that account. An owner invitation can be
-- moved to another person: while it is closed (failed or expired) the admin saves a new owner email, and the resend
-- binds it to the new account. The former recipient's invited seat stays behind with nothing bound to it, so when they
-- signed in from an email link they became an active owner of a business they were no longer invited to.
-- WHAT: the function now walks the caller's open, unexpired owner invitations bound to this account at its current
-- address, locks each one first (the same order as zella_admin_invitation_cancel, so a cancellation and an acceptance
-- wait for each other), checks again once it holds the lock that the invitation has not expired meanwhile (at the time
-- of the check, clock_timestamp, not the transaction's start), activates the matching invited owner seat of an open business, marks that invitation accepted
-- and writes its audit row. Email proof (zella_session_proved_email) and NOT_SIGNED_IN are unchanged. An invited seat
-- with no invitation behind it stays invited; an admin resends the invitation to give access.
-- WHO CAN DO WHAT AFTER: unchanged grants (authenticated, service_role); a signed-in person activates only their own
-- seats, only through their own current owner invitation.
-- NEEDS: zella_invitation_hardening.sql (production). No table, data or grant changes.
-- VERSION GUARD (DB-3): md5(pg_get_functiondef) must be production's (13e7b4a7af6cadb5b897d7bb74ac297b: production holds
-- zella_invitation_hardening.sql's text with its comments removed, checked read-only 12 Dec 2026; or that file's text
-- with its comments, d7649fe0f057b69d8643c4f84ff8dbef) or this file's (c1b954726db8f5d894b93a8901b59f0c);
-- anything else stops with VERSION_MISMATCH. The original is kept in zella_function_archive. Safe to run
-- twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/owner_invitation_acceptance/run.sh on an isolated database; in production
--   select md5(pg_get_functiondef('public.zella_accept_my_invitations()'::regprocedure));  -- this file's md5
-- ROLLBACK: sql/rollback/zella_owner_invitation_acceptance_rollback.sql (restores the archived definition exactly).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- original definitions replaced by a migration, kept for its exact rollback; no tenant data
create table if not exists public.zella_function_archive (
  migration text not null,
  signature text not null,
  definition text not null,
  definition_md5 text not null,
  saved_at timestamptz not null default now(),
  primary key (migration, signature)
);
alter table public.zella_function_archive enable row level security;
revoke all on table public.zella_function_archive from public, anon, authenticated;

do $$
declare s constant text := 'public.zella_accept_my_invitations()'; d text;
begin
  if to_regprocedure(s) is null or to_regprocedure('public.zella_session_proved_email()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = 'c1b954726db8f5d894b93a8901b59f0c' then return; end if;   -- already applied: exactly this file's version
  if md5(d) not in ('13e7b4a7af6cadb5b897d7bb74ac297b', 'd7649fe0f057b69d8643c4f84ff8dbef') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_owner_invitation_acceptance', s, d, md5(d)) on conflict (migration, signature) do nothing;

  execute $fn$
create or replace function public.zella_accept_my_invitations() returns integer
language plpgsql security definer set search_path = public as $body$
declare v_user uuid := auth.uid(); v_email text; v_count integer := 0; i record;
begin
  if v_user is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_session_proved_email() then return 0; end if;   -- reported as needs_email_link by _v2
  select lower(u.email) into v_email from auth.users u where u.id = v_user;

  -- Only an open, unexpired owner invitation bound to this account at its current address activates a seat. It is
  -- locked before the seat changes, in the same order as zella_admin_invitation_cancel, so a cancellation (or a
  -- move to another recipient) and this acceptance never interleave. An invited seat with nothing behind it (for
  -- example the invitation was moved to someone else) stays invited.
  for i in
    select inv.id, inv.business_id, inv.email, inv.expires_at from business_invitations inv
     where inv.auth_user_id = v_user and inv.role = 'owner' and lower(inv.email) = v_email
       and inv.status in ('pending', 'sent') and (inv.expires_at is null or inv.expires_at > now())
     order by inv.id
     for update of inv
  loop
    -- now() is the start of this transaction: an invitation that expired while this waited for its lock opens nothing
    if i.expires_at is not null and i.expires_at <= clock_timestamp() then continue; end if;
    update business_members m set status = 'active'
      from businesses b
     where m.business_id = i.business_id and b.id = m.business_id and b.cancelled_at is null
       and m.user_id = v_user and m.role = 'owner' and m.status = 'invited';
    if not found then continue; end if;
    update business_invitations set status = 'accepted', accepted_at = now(), updated_at = now() where id = i.id;
    insert into audit_logs (user_id, action, business_id, entity_type, new_data)
    values (v_user, 'invitation.accepted', i.business_id, 'business_invitation', jsonb_build_object('email', i.email));
    v_count := v_count + 1;
  end loop;
  return v_count;
end $body$
$fn$;
  if md5(pg_get_functiondef(s::regprocedure)) <> 'c1b954726db8f5d894b93a8901b59f0c' then
    raise exception 'VERSION_MISMATCH: % did not come out as this file''s version', s;
  end if;
end $$;
commit;
