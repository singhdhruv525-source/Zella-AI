-- zella_continue_plan_link checks on an ISOLATED copy of production (tests/continue_plan_link/run.sh). Synthetic data
-- only: the Batch 3 fixture (business Alpha, business Beta). Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
-- the end date is always 30 days ahead (now() is the same all through this one transaction), so the test never expires
update public.businesses set cancel_at = date_trunc('second', now()) + interval '30 days', cancel_requested_at = now(), cancellation_reason = 'test',
       timezone = 'America/Chicago' where id = 'b3000000-0000-0000-0000-0000000000a1';
update public.businesses set cancelled_at = now() where id = 'b3000000-0000-0000-0000-0000000000b1';
set local role service_role;
do $$
declare r jsonb; a constant uuid := 'b3000000-0000-0000-0000-0000000000a1'; c constant timestamptz := date_trunc('second', now()) + interval '30 days';
begin
  r := public.zella_continue_plan_link(a, c, false, null);
  if r->>'status' <> 'scheduled' or r->>'businessName' <> 'B3 Alpha' or r->>'timeZone' <> 'America/Chicago'
     or (r->>'cancelAt')::timestamptz <> c then raise exception 'preview: %', r; end if;
  if (select cancel_at from public.businesses where id = a) is null then raise exception 'preview changed the business'; end if;
  r := public.zella_continue_plan_link(a, c - interval '31 days', true, null);
  if r->>'status' <> 'outdated' then raise exception 'older link: %', r; end if;
  if (select cancel_at from public.businesses where id = a) is null then raise exception 'an outdated link continued the plan'; end if;
  r := public.zella_continue_plan_link(a, c, true, repeat('x', 500));
  if r->>'status' <> 'continued' then raise exception 'continue: %', r; end if;
  if exists (select 1 from public.businesses where id = a and (cancel_at is not null or cancel_requested_at is not null or cancellation_reason is not null)) then
    raise exception 'the cancellation is still there'; end if;
  if (select count(*) from public.audit_logs where business_id = a and action = 'business.continued_by_owner'
        and old_data->>'cancel_at' is not null and new_data->>'via' = 'continue-plan email link' and length(user_agent) = 300) <> 1 then
    raise exception 'no single audit row for the change'; end if;
  r := public.zella_continue_plan_link(a, c, true, null);
  if r->>'status' <> 'already_continued' then raise exception 'second continue: %', r; end if;
  if (select count(*) from public.audit_logs where business_id = a and action = 'business.continued_by_owner') <> 1 then
    raise exception 'a second continue wrote another audit row'; end if;
  r := public.zella_continue_plan_link('b3000000-0000-0000-0000-0000000000b1', c, true, null);
  if r->>'status' <> 'ended' then raise exception 'cancelled business: %', r; end if;
  r := public.zella_continue_plan_link('b3000000-0000-0000-0000-00000000ffff', c, false, null);
  if r->>'status' <> 'invalid' then raise exception 'unknown business: %', r; end if;
  begin
    perform public.zella_continue_plan_link(null, c, true, null);
    raise exception 'null business accepted';
  exception when raise_exception then if sqlerrm <> 'BAD_INPUT' then raise; end if;
  end;
end $$;
reset role;
select 'PASS preview, outdated, continued with one audit row in the same step, already continued, ended, invalid, bad input';
-- a link used after its cancellation date, before the cancellation job has run: the plan has ended, nothing changes
update public.businesses set cancel_at = now() - interval '1 hour', cancelled_at = null where id = 'b3000000-0000-0000-0000-0000000000a1';
set local role service_role;
do $$
declare r jsonb; v timestamptz;
begin
  select cancel_at into v from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1';
  foreach r in array array[public.zella_continue_plan_link('b3000000-0000-0000-0000-0000000000a1', v, false, null),
                           public.zella_continue_plan_link('b3000000-0000-0000-0000-0000000000a1', v, true, null)] loop
    if r->>'status' <> 'ended' then raise exception 'past cancellation date: %', r; end if;
  end loop;
  if (select cancel_at from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') is distinct from v then
    raise exception 'a link after the date cleared the cancellation'; end if;
end $$;
reset role;
select 'PASS a link used after the cancellation date answers ended and changes nothing';
do $$ begin
  if has_function_privilege('authenticated', 'public.zella_continue_plan_link(uuid,timestamptz,boolean,text)', 'execute')
     or has_function_privilege('anon', 'public.zella_continue_plan_link(uuid,timestamptz,boolean,text)', 'execute') then
    raise exception 'callable by app users or the public'; end if;
end $$;
select 'PASS only the service role can call it';
rollback;
