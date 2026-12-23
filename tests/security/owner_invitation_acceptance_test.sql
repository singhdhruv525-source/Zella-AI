-- zella_accept_my_invitations: an invited owner seat becomes active only through an open, unexpired owner invitation
-- that is bound to this account and its current address (TEN-3, SEC-19). Run on an ISOLATED database only, through
-- tests/security/run.sh (with the migration) or tests/owner_invitation_acceptance/run.sh (before, after and after the
-- rollback). Everything is rolled back at the end. Prints one PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('0a000000-0000-0000-0000-000000000001', 'former@oia.test', now()),    -- the owner invitation was moved away from them
  ('0a000000-0000-0000-0000-000000000002', 'new@oia.test', now()),       -- the invitation's current recipient
  ('0a000000-0000-0000-0000-000000000003', 'expired@oia.test', now()),
  ('0a000000-0000-0000-0000-000000000004', 'changed@oia.test', now()),   -- the account's address no longer matches
  ('0a000000-0000-0000-0000-000000000005', 'two@oia.test', now()),       -- one valid invitation, one moved away
  ('0a000000-0000-0000-0000-000000000006', 'closed@oia.test', now()),    -- the business was cancelled
  ('0a000000-0000-0000-0000-000000000007', 'admin@oia.test', now());     -- the Zella Voice admin who sent them
insert into public.profiles (id) select id from auth.users where email like '%@oia.test' on conflict do nothing;
-- email proof as production checks it (zella_session_proved_email): a session of this account, a verified email identity
insert into auth.identities (user_id, provider, email, identity_data)
  select id, 'email', email, jsonb_build_object('email', email, 'email_verified', true) from auth.users where email like '%@oia.test';
insert into auth.sessions (id, user_id) select id, id from auth.users where email like '%@oia.test';   -- session id = user id here
insert into public.businesses (id, name, timezone, is_active, onboarding_status, cancelled_at) values
  ('0a000000-0000-0000-0000-0000000000a1', 'Acceptance A', 'UTC', true, 'active', null),
  ('0a000000-0000-0000-0000-0000000000a2', 'Acceptance B', 'UTC', true, 'active', null),
  ('0a000000-0000-0000-0000-0000000000a3', 'Acceptance C', 'UTC', true, 'active', null),
  ('0a000000-0000-0000-0000-0000000000a4', 'Acceptance D', 'UTC', true, 'active', null),
  ('0a000000-0000-0000-0000-0000000000a5', 'Acceptance E', 'UTC', true, 'active', null),
  ('0a000000-0000-0000-0000-0000000000a6', 'Acceptance F', 'UTC', false, 'active', now());
-- each has a receptionist with a made-up fallback number: a sent owner invitation and going live need one (D-131, D-228)
with a as (insert into public.ai_agents (business_id, name, agent_type, is_default) select id, 'Receptionist', 'receptionist', true from public.businesses
            where name like 'Acceptance _' returning id, business_id)
  insert into public.ai_agent_configs (agent_id, escalation_rules) select id, '{"fallback_number": "+15125550190"}' from a;   -- its business_id, where the column exists, is filled by its trigger
insert into public.business_members (business_id, user_id, role, status) values
  ('0a000000-0000-0000-0000-0000000000a1', '0a000000-0000-0000-0000-000000000001', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a1', '0a000000-0000-0000-0000-000000000002', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a2', '0a000000-0000-0000-0000-000000000003', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a3', '0a000000-0000-0000-0000-000000000004', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a4', '0a000000-0000-0000-0000-000000000005', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a5', '0a000000-0000-0000-0000-000000000005', 'owner', 'invited'),
  ('0a000000-0000-0000-0000-0000000000a6', '0a000000-0000-0000-0000-000000000006', 'owner', 'invited');
insert into public.business_invitations (id, business_id, email, owner_name, invited_by, status, auth_user_id, expires_at, role) values
  -- A: the email was changed while the invitation was closed, then resent: now bound to the new recipient
  ('0a000000-0000-0000-0000-0000000000b1', '0a000000-0000-0000-0000-0000000000a1', 'new@oia.test', 'New', '0a000000-0000-0000-0000-000000000007', 'sent', '0a000000-0000-0000-0000-000000000002', now() + interval '7 days', 'owner'),
  ('0a000000-0000-0000-0000-0000000000b2', '0a000000-0000-0000-0000-0000000000a2', 'expired@oia.test', 'Exp', '0a000000-0000-0000-0000-000000000007', 'sent', '0a000000-0000-0000-0000-000000000003', now() - interval '1 day', 'owner'),
  ('0a000000-0000-0000-0000-0000000000b3', '0a000000-0000-0000-0000-0000000000a3', 'old-address@oia.test', 'Chg', '0a000000-0000-0000-0000-000000000007', 'sent', '0a000000-0000-0000-0000-000000000004', now() + interval '7 days', 'owner'),
  ('0a000000-0000-0000-0000-0000000000b4', '0a000000-0000-0000-0000-0000000000a4', 'two@oia.test', 'Two', '0a000000-0000-0000-0000-000000000007', 'sent', '0a000000-0000-0000-0000-000000000005', now() + interval '7 days', 'owner'),
  -- E: the invitation for user 5 was moved to someone else (user 2), so user 5's seat there has nothing behind it
  ('0a000000-0000-0000-0000-0000000000b5', '0a000000-0000-0000-0000-0000000000a5', 'new@oia.test', 'New', '0a000000-0000-0000-0000-000000000007', 'pending', null, null, 'owner'),
  ('0a000000-0000-0000-0000-0000000000b6', '0a000000-0000-0000-0000-0000000000a6', 'closed@oia.test', 'Closed', '0a000000-0000-0000-0000-000000000007', 'sent', '0a000000-0000-0000-0000-000000000006', now() + interval '7 days', 'owner');

create function pg_temp.as_user(p_user text, p_method text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal1',
    'session_id', p_user, 'email', (array['former', 'new', 'expired', 'changed', 'two', 'closed'])[right(p_user, 1)::int] || '@oia.test',
    'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', 1)))::text, true);
$$;
create function pg_temp.seat(p_business text, p_user text) returns text language sql as $$
  select status from public.business_members where business_id = p_business::uuid and user_id = p_user::uuid;
$$;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;

set local role authenticated;

-- 1. the former recipient of a moved owner invitation gets no access (the finding)
select pg_temp.as_user('0a000000-0000-0000-0000-000000000001', 'otp');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'former recipient activates nothing');
select pg_temp.check(pg_temp.seat('0a000000-0000-0000-0000-0000000000a1', '0a000000-0000-0000-0000-000000000001') = 'invited', 'former recipient seat stays invited');

-- 2. a password-only session proves nothing (unchanged)
select pg_temp.as_user('0a000000-0000-0000-0000-000000000002', 'password');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'password session activates nothing');

-- 3. the current recipient accepts once; the invitation is accepted and audited
select pg_temp.as_user('0a000000-0000-0000-0000-000000000002', 'magiclink');
select pg_temp.check(public.zella_accept_my_invitations() = 1, 'current recipient activates one seat');
select pg_temp.check(pg_temp.seat('0a000000-0000-0000-0000-0000000000a1', '0a000000-0000-0000-0000-000000000002') = 'active', 'current recipient seat is active');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'a second acceptance activates nothing');

-- 4. an expired invitation activates nothing (unchanged)
select pg_temp.as_user('0a000000-0000-0000-0000-000000000003', 'otp');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'expired invitation activates nothing');

-- 5. the account's address must still be the invited address (unchanged)
select pg_temp.as_user('0a000000-0000-0000-0000-000000000004', 'otp');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'invitation for another address activates nothing');

-- 6. one valid invitation activates only its own business, not a second seat whose invitation was moved away
select pg_temp.as_user('0a000000-0000-0000-0000-000000000005', 'otp');
select pg_temp.check(public.zella_accept_my_invitations() = 1, 'only the business with a valid invitation is activated');
select pg_temp.check(pg_temp.seat('0a000000-0000-0000-0000-0000000000a4', '0a000000-0000-0000-0000-000000000005') = 'active', 'seat with its invitation is active');
select pg_temp.check(pg_temp.seat('0a000000-0000-0000-0000-0000000000a5', '0a000000-0000-0000-0000-000000000005') = 'invited', 'seat whose invitation moved stays invited');

-- 7. a cancelled business is never joined (unchanged)
select pg_temp.as_user('0a000000-0000-0000-0000-000000000006', 'otp');
select pg_temp.check(public.zella_accept_my_invitations() = 0, 'cancelled business activates nothing');

-- 8. no signed-in user is refused (unchanged)
select set_config('request.jwt.claims', '{"role":"authenticated"}', true);
do $$ begin
  perform public.zella_accept_my_invitations();
  raise exception 'FAILED: no user was not refused';
exception when raise_exception then
  if sqlerrm <> 'NOT_SIGNED_IN' then raise; end if;
end $$;
select 'PASS no signed-in user is refused';

reset role;
select pg_temp.check((select status = 'accepted' and accepted_at is not null from public.business_invitations where id = '0a000000-0000-0000-0000-0000000000b1'), 'current recipient invitation is accepted');
select pg_temp.check((select status = 'sent' from public.business_invitations where id = '0a000000-0000-0000-0000-0000000000b3'), 'mismatched invitation stays open');
select pg_temp.check((select status = 'pending' from public.business_invitations where id = '0a000000-0000-0000-0000-0000000000b5'), 'moved invitation stays open for its new recipient');
select pg_temp.check((select count(*) = 2 from public.audit_logs where action = 'invitation.accepted'
                        and business_id in ('0a000000-0000-0000-0000-0000000000a1', '0a000000-0000-0000-0000-0000000000a4')), 'two acceptances audited');
select pg_temp.check((select count(*) = 0 from public.audit_logs where action = 'invitation.accepted'
                        and business_id in ('0a000000-0000-0000-0000-0000000000a2', '0a000000-0000-0000-0000-0000000000a3',
                                            '0a000000-0000-0000-0000-0000000000a5', '0a000000-0000-0000-0000-0000000000a6')), 'no audit for refused seats');
rollback;
