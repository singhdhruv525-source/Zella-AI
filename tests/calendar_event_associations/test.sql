begin;
insert into auth.users (id, email, email_confirmed_at)
values ('0cb00000-0000-0000-0000-000000000001', 'calendar-staff@example.test', now());
insert into public.profiles (id) values ('0cb00000-0000-0000-0000-000000000001') on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status)
values ('0cb00000-0000-0000-0000-000000000002', 'Calendar test', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status)
values ('0cb00000-0000-0000-0000-000000000002', '0cb00000-0000-0000-0000-000000000001', 'staff', 'active');
insert into public.calendar_connections (business_id, provider, status, calendar_id, vault_secret_name)
values ('0cb00000-0000-0000-0000-000000000002', 'google', 'active', 'primary', 'synthetic-calendar-secret');

set local role authenticated;
set local request.jwt.claims = '{"sub":"0cb00000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}';
insert into public.appointments (business_id, title, status, start_time, end_time)
values ('0cb00000-0000-0000-0000-000000000002', 'Calendar appointment', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour')
returning id as appointment_id \gset
update public.appointments set title = 'Calendar appointment edited' where id = :'appointment_id' returning id \gset
do $$
declare stmt text;
begin
  foreach stmt in array array[
    $q$insert into public.appointments (business_id, title, start_time, end_time, external_event_id)
       values ('0cb00000-0000-0000-0000-000000000002', 'Other', now(), now() + interval '1 hour', 'unrelated')$q$,
    $q$update public.appointments set external_event_id = 'unrelated', status = 'cancelled' where title = 'Calendar appointment edited'$q$,
    $q$update public.appointments set id = gen_random_uuid() where title = 'Calendar appointment edited'$q$,
    $q$update public.appointments set business_id = business_id where title = 'Calendar appointment edited'$q$,
    $q$insert into public.appointments (id, business_id, title, start_time, end_time)
       values (gen_random_uuid(), '0cb00000-0000-0000-0000-000000000002', 'Other', now(), now() + interval '1 hour')$q$,
    $q$select public.zella_finish_calendar_sync(gen_random_uuid(), true, 'unrelated', null)$q$
  ] loop
    begin
      execute stmt;
      raise exception 'Protected write was allowed: %', stmt;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;

reset role;
update public.calendar_sync_queue set status = 'in_progress'
where appointment_id = :'appointment_id' returning id as queue_id \gset
set local role service_role;
set local request.jwt.claims = '{"role":"service_role"}';
select public.zella_finish_calendar_sync(:'queue_id', true, 'verified-event', null) as sync_result \gset
do $$ begin
  if not exists (select 1 from public.appointments where title = 'Calendar appointment edited' and external_event_id = 'verified-event') then
    raise exception 'Trusted sync did not save the association';
  end if;
end $$;
rollback;
