-- zella_hide_inbound_email_token checks on an ISOLATED copy of production (tests/hide_inbound_email_token/run.sh).
-- Synthetic data only: the Batch 3 fixture (business Alpha with its owner, staff, viewer and manager; Beta with its owner).
-- Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
update public.businesses set inbound_email_token = 'abcdefabcdef' where id = 'b3000000-0000-0000-0000-0000000000a1';
set local role authenticated;
-- every role of the business: its own row still reads (name, time zone), the token does not
do $$
declare u text; v_name text;
begin
  foreach u in array array['b3000000-0000-0000-0000-00000000000a', 'b3000000-0000-0000-0000-00000000000b',
                            'b3000000-0000-0000-0000-00000000000c', 'b3000000-0000-0000-0000-00000000000f'] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true);
    select name into v_name from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1';
    if v_name is distinct from 'B3 Alpha' then raise exception 'member % no longer reads its business (%)', u, v_name; end if;
    begin
      perform inbound_email_token from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1';
      raise exception 'member % read the inbound email token', u;
    exception when insufficient_privilege then null;
    end;
    begin
      perform b.* from public.businesses b where id = 'b3000000-0000-0000-0000-0000000000a1';
      raise exception 'member % read every column (select *)', u;
    exception when insufficient_privilege then null;
    end;
  end loop;
end $$;
select 'PASS owner, manager, staff and viewer read their business but not its inbound email token (nor select *)';
-- row security is unchanged: another business's owner sees no Alpha row
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000d');
do $$ begin
  if exists (select 1 from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') then
    raise exception 'Beta''s owner sees Alpha'; end if;
end $$;
select 'PASS another business still sees no row';
reset role;
-- the server still builds the address: the service role and the security definer reply-to path read the token
set local role service_role;
do $$ begin
  if (select inbound_email_token from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') is distinct from 'abcdefabcdef' then
    raise exception 'the service role no longer reads the token'; end if;
end $$;
reset role;
select 'PASS the service role still reads the token (inbound mail routing and reply-to unchanged)';
do $$ begin
  if has_table_privilege('anon', 'public.businesses', 'select') or has_column_privilege('anon', 'public.businesses', 'name', 'select') then
    raise exception 'anon can read businesses'; end if;
  if has_table_privilege('authenticated', 'public.businesses', 'insert') or has_table_privilege('authenticated', 'public.businesses', 'update')
     or has_table_privilege('authenticated', 'public.businesses', 'delete') then raise exception 'app users gained a write'; end if;
end $$;
select 'PASS no anonymous access and no writes for app users';
rollback;
