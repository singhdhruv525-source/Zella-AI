-- Uses synthetic staging calls after running the industry rollback.
begin;
insert into auth.mfa_factors (user_id, status) values (md5('stg-s-plumbing-manager')::uuid, 'verified');
set local role authenticated;
do $$
declare
  member_role text;
  business uuid := md5('stg-s-plumbing')::uuid;
begin
  foreach member_role in array array['staff', 'viewer', 'manager', 'admin', 'owner'] loop
    perform set_config('request.jwt.claims', json_build_object(
      'sub', md5('stg-s-plumbing-' || member_role)::uuid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    assert not has_table_privilege('public.calls', 'SELECT'), member_role || ': no table-wide SELECT';
    assert not has_column_privilege('public.calls', 'transcript', 'SELECT'), member_role || ': no direct transcript';
    assert not has_column_privilege('public.calls', 'recording_url', 'SELECT'), member_role || ': no direct recording link';
    assert (select count(id) from public.calls) = 2, member_role || ': ordinary table access';
    assert (select count(*) from public.calls_view) = 2, member_role || ': sees own business calls only';
    assert not exists (select from public.calls_view where business_id <> business), member_role || ': no other business calls';
    if member_role in ('staff', 'viewer') then
      assert not exists (select from public.calls_view where transcript is not null or recording_url is not null),
        member_role || ': view masks call content';
    else
      assert exists (select from public.calls_view where transcript = 'Caller: synthetic transcript'
                      and recording_url = 'https://recording.example.test/s'), member_role || ': view returns call content';
    end if;
  end loop;
  perform set_config('request.jwt.claims', json_build_object(
    'sub', md5('stg-s-plumbing-manager')::uuid, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  assert not exists (select from public.calls_view), 'view requires MFA when a factor is verified';
end $$;
reset role;
update public.business_modules set enabled = false
 where business_id = md5('stg-s-plumbing')::uuid
   and module_id in (select id from public.industry_modules where slug = 'calls');
set local role authenticated;
select set_config('request.jwt.claims', json_build_object(
  'sub', md5('stg-s-plumbing-manager')::uuid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
do $$ begin
  assert not exists (select from public.calls_view), 'view requires the Calls module';
  assert not has_table_privilege('anon', 'public.calls_view', 'SELECT'), 'anonymous users cannot read the view';
  assert has_column_privilege('service_role', 'public.calls', 'transcript', 'SELECT')
     and has_column_privilege('service_role', 'public.calls', 'recording_url', 'SELECT'),
    'the service role still has base table access';
end $$;
rollback;
