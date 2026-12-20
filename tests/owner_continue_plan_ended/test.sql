-- zella_owner_continue_plan_ended checks on an ISOLATED copy of production (tests/owner_continue_plan_ended/run.sh).
-- Synthetic data only: the Batch 3 fixture (business Alpha with its owner and staff). Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
-- the end date passed an hour ago and the cancellation job hasn't run yet
update public.businesses set cancel_at = now() - interval '1 hour', cancel_requested_at = now() - interval '10 days', cancelled_at = null
 where id = 'b3000000-0000-0000-0000-0000000000a1';
set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');
do $$ begin
  begin
    perform public.zella_owner_continue_plan('b3000000-0000-0000-0000-0000000000a1');
    raise exception 'an ended plan was continued';
  exception when raise_exception then if sqlerrm <> 'PLAN_ENDED' then raise; end if;
  end;
end $$;
reset role;
do $$ begin
  if (select cancel_at from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') is null then
    raise exception 'the cancellation was cleared'; end if;
  if exists (select 1 from public.audit_logs where business_id = 'b3000000-0000-0000-0000-0000000000a1' and action = 'business.continued_by_owner') then
    raise exception 'an audit row was written'; end if;
end $$;
select 'PASS after the end date the owner gets PLAN_ENDED and nothing changes';
-- before the end date it still continues, with one audit row; staff still can't
update public.businesses set cancel_at = now() + interval '5 days' where id = 'b3000000-0000-0000-0000-0000000000a1';
set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000b');
do $$ begin
  begin
    perform public.zella_owner_continue_plan('b3000000-0000-0000-0000-0000000000a1');
    raise exception 'staff continued the plan';
  exception when raise_exception then if sqlerrm <> 'NOT_OWNER' then raise; end if;
  end;
end $$;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');
do $$ begin
  if public.zella_owner_continue_plan('b3000000-0000-0000-0000-0000000000a1') is not true then raise exception 'owner could not continue'; end if;
  if public.zella_owner_continue_plan('b3000000-0000-0000-0000-0000000000a1') is not false then raise exception 'second call should say nothing scheduled'; end if;
end $$;
reset role;
do $$ begin
  if (select cancel_at from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') is not null then raise exception 'not continued'; end if;
  if (select count(*) from public.audit_logs where business_id = 'b3000000-0000-0000-0000-0000000000a1' and action = 'business.continued_by_owner') <> 1 then
    raise exception 'expected one audit row'; end if;
end $$;
select 'PASS before the end date the owner continues (one audit row), a second press says nothing is scheduled, staff get NOT_OWNER';
rollback;
