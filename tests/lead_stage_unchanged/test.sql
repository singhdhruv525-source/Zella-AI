-- zella_lead_stage_unchanged checks on an ISOLATED copy of production (tests/lead_stage_unchanged/run.sh). Synthetic data
-- only: the Batch 3 fixture (business Alpha with its owner, staff and viewer; business Beta with its owner). Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
insert into public.customers (id, business_id, first_name, last_name, phone, lead_stage, created_at)
values ('b3000000-0000-0000-0000-0000000009aa', 'b3000000-0000-0000-0000-0000000000a1', 'Stage', 'Tester', '+15553330001', 'qualified', now() - interval '2 days');

set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');

-- converting once: a conversion time and an onboarding task, which the team then finishes (a week ago)
select public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'won');
reset role;
update public.customers set converted_at = '2026-12-01 10:00:00+00' where id = 'b3000000-0000-0000-0000-0000000009aa';
update public.crm_tasks set status = 'done', completed_at = '2026-12-02 10:00:00+00' where customer_id = 'b3000000-0000-0000-0000-0000000009aa' and kind = 'onboarding';
set local role authenticated;
-- the same stage again (bulk Move to Converted, or the panel): nothing changes
select public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'won');
do $$ begin
  if (select converted_at from public.customers where id = 'b3000000-0000-0000-0000-0000000009aa') is distinct from '2026-12-01 10:00:00+00'::timestamptz then
    raise exception 'converting again reset the conversion time'; end if;
  if (select count(*) from public.crm_tasks where customer_id = 'b3000000-0000-0000-0000-0000000009aa' and kind = 'onboarding') <> 1 then
    raise exception 'converting again added another onboarding task: %', (select count(*) from public.crm_tasks where customer_id = 'b3000000-0000-0000-0000-0000000009aa' and kind = 'onboarding'); end if;
end $$;
select 'PASS moving a converted lead to Converted again keeps its conversion time and adds no second onboarding task';

-- a real change still does everything it did: Lost needs a reason and records it
do $$ begin
  begin perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost'); raise exception 'lost without a reason accepted';
  exception when others then if sqlerrm <> 'REASON_REQUIRED' then raise; end if; end;
  perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost', 'Chose another salon');
  if (select lost_reason from public.customers where id = 'b3000000-0000-0000-0000-0000000009aa') <> 'Chose another salon' then raise exception 'lost reason'; end if;
  -- already lost: Lost without a reason is still refused (the input checks run before the unchanged check)
  begin perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost'); raise exception 'unchanged lost without a reason accepted';
  exception when others then if sqlerrm <> 'REASON_REQUIRED' then raise; end if; end;
  begin perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'not_a_stage'); raise exception 'bad stage accepted';
  exception when others then if sqlerrm <> 'BAD_STAGE' then raise; end if; end;
end $$;
select 'PASS a real stage change still applies its effects; reasons and stage names are still checked, unchanged or not';

-- permission checks still run first for an unchanged call: a viewer and another business's owner are refused
do $$ begin
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000c');
  begin perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost', 'x'); raise exception 'viewer allowed';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if; end;
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000d');
  begin perform public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost', 'x'); raise exception 'other business allowed';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if; end;
  -- staff of the business may set it (and the unchanged call returns the stage)
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000b');
  if public.zella_set_lead_stage('b3000000-0000-0000-0000-0000000009aa', 'lost', 'x') <> 'lost' then raise exception 'staff unchanged call'; end if;
end $$;
select 'PASS an unchanged call is still refused for a viewer (NOT_ALLOWED) and for another business, and returns the stage for staff';
rollback;
