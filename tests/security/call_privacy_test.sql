-- Call transcripts and recordings (zella_call_content_privacy.sql): staff and viewers can't read them from the table
-- or the view; managers can through the view; the owner may open transcripts to staff except in sensitive industries;
-- other businesses' calls stay invisible.
\set ON_ERROR_STOP on
begin;
\ir lib/fixtures.sql
select pg_temp.open_industry('beauty-salon', 'Beauty & Salon') as salon, pg_temp.open_industry('dental', 'Dental') as dental \gset
insert into auth.users (id, email, email_confirmed_at) values
 ('e2000000-0000-0000-0000-00000000000a', 'mgr@c.test', now()), ('e2000000-0000-0000-0000-00000000000b', 'stf@c.test', now()), ('e2000000-0000-0000-0000-00000000000c', 'own@c.test', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('e2000000-0000-0000-0000-0000000000b1', 'Call Co', 'UTC', true, 'active', :'salon'),
 ('e2000000-0000-0000-0000-0000000000b2', 'Other Co', 'UTC', true, 'active', :'salon');
insert into public.business_members (business_id, user_id, role, status) values
 ('e2000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-00000000000a', 'manager', 'active'),
 ('e2000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-00000000000b', 'staff', 'active'),
 ('e2000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-00000000000c', 'owner', 'active');
-- the calls module on, whichever way this database names the industry's own module
insert into public.industry_modules (industry_id, name, slug)
select i, 'Calls', 'calls' from unnest(array[:'salon', :'dental']::uuid[]) i
 where not exists (select 1 from public.industry_modules m where m.industry_id = i and m.slug = 'calls');
insert into public.business_modules (business_id, module_id, enabled)
select b.id, m.id, true from public.businesses b join public.industry_modules m on m.industry_id = b.industry_id and m.slug = 'calls'
 where b.id in ('e2000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-0000000000b2')
on conflict (business_id, module_id) do update set enabled = true;
select pg_temp.keeps_transcripts(b) from unnest(array['e2000000-0000-0000-0000-0000000000b1', 'e2000000-0000-0000-0000-0000000000b2']::uuid[]) b;
insert into public.calls (business_id, direction, status, transcript, recording_url) values
 ('e2000000-0000-0000-0000-0000000000b1', 'inbound', 'completed', 'private words', 'https://rec/1'),
 ('e2000000-0000-0000-0000-0000000000b2', 'inbound', 'completed', 'other business', 'https://rec/2');
-- the words are really stored, so "staff can't read them" below is a refusal and not an empty row
do $$ begin assert (select count(*) from public.calls where transcript in ('private words', 'other business') and recording_url is not null) = 2, 'both transcripts and recordings are stored'; end $$;
set local role authenticated;

select set_config('request.jwt.claims', '{"sub":"e2000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal1"}', true);
do $$ begin
  begin perform transcript from public.calls limit 1; raise exception 'staff read transcript from the table';
  exception when insufficient_privilege then if sqlerrm not like 'permission denied for table calls' then raise; end if; end;
  assert (select count(*) from public.calls) = 1, 'staff still reads ordinary call columns (own business only)';
  assert (select count(*) from public.calls_view where transcript is not null or recording_url is not null) = 0, 'staff: no content in the view';
  assert (select count(*) from public.calls_view) = 1, 'staff sees own business calls only';
  begin perform public.zella_set_call_content_access('e2000000-0000-0000-0000-0000000000b1', true); raise exception 'staff changed the setting';
  exception when others then if sqlerrm not like '%NOT_ALLOWED%' then raise; end if; end;
end $$;

select set_config('request.jwt.claims', '{"sub":"e2000000-0000-0000-0000-00000000000a","role":"authenticated","aal":"aal1"}', true);
do $$ begin
  assert (select transcript from public.calls_view) = 'private words', 'manager reads the transcript through the view';
end $$;

-- owner opens transcripts to staff (not a sensitive industry)
select set_config('request.jwt.claims', '{"sub":"e2000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal1"}', true);
select public.zella_set_call_content_access('e2000000-0000-0000-0000-0000000000b1', true);
select set_config('request.jwt.claims', '{"sub":"e2000000-0000-0000-0000-00000000000b","role":"authenticated","aal":"aal1"}', true);
do $$ begin assert (select transcript from public.calls_view) = 'private words', 'staff reads once the owner allows it'; end $$;

-- a sensitive industry can't open it
reset role;
update public.businesses set industry_id = :'dental' where id = 'e2000000-0000-0000-0000-0000000000b1';
insert into public.business_modules (business_id, module_id, enabled)
select 'e2000000-0000-0000-0000-0000000000b1', id, true from public.industry_modules where industry_id = :'dental' and slug = 'calls'
on conflict (business_id, module_id) do update set enabled = true;
set local role authenticated;
do $$ begin assert (select transcript from public.calls_view) is null, 'dental: staff never reads transcripts, whatever the setting'; end $$;
select set_config('request.jwt.claims', '{"sub":"e2000000-0000-0000-0000-00000000000c","role":"authenticated","aal":"aal1"}', true);
do $$ begin
  begin perform public.zella_set_call_content_access('e2000000-0000-0000-0000-0000000000b1', true); raise exception 'dental allowed staff transcripts';
  exception when others then if sqlerrm not like '%NOT_FOR_THIS_INDUSTRY%' then raise; end if; end;
end $$;
select 'PASS call transcripts and recordings: table columns closed, view by role, staff opt-in only outside sensitive industries';
rollback;
