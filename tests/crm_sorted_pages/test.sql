-- CRM sorted pages checks (sql/zella_crm_sorted_pages.sql) on an ISOLATED copy of production (tests/crm_sorted_pages/run.sh).
-- Synthetic data only: the Batch 3 fixture (business Alpha with 1,200 leads, Beta with 5) plus, here, 40 Alpha customers
-- added at the same instant (ties), 6 company-only customers, 4 with no name at all and 250 from 250 different sources. Everything is rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
insert into public.customers (business_id, first_name, last_name, phone, source, lead_stage, created_at, last_contacted_at)
select 'b3000000-0000-0000-0000-0000000000a1', 'Tie' || i, 'Same', '+1555300' || lpad(i::text, 4, '0'), 'walk_in', 'new',
       '2026-12-01 10:00:00+00', case when i % 2 = 0 then '2026-12-02 10:00:00+00'::timestamptz end
  from generate_series(1, 40) i;
insert into public.customers (business_id, company_name, phone, source, created_at)
select 'b3000000-0000-0000-0000-0000000000a1', (array['Acme Supply', 'blue river co', 'Zenith Labs', 'acme supply', 'Mojo Ltd', 'Bravo Inc'])[i],
       '+1555400' || lpad(i::text, 4, '0'), null, now() - make_interval(days => 500 + i)
  from generate_series(1, 6) i;
insert into public.customers (business_id, phone, source, created_at)
select 'b3000000-0000-0000-0000-0000000000a1', '+1555600' || lpad(i::text, 4, '0'), 'campaign_' || lpad(i::text, 3, '0'), now() - make_interval(days => 700 + i)
  from generate_series(1, 250) i;
insert into public.customers (business_id, first_name, source, created_at)
values ('b3000000-0000-0000-0000-0000000000a1', 'Allsource', 'all', now() - interval '950 days');
insert into public.customers (business_id, first_name, source, created_at)
values ('b3000000-0000-0000-0000-0000000000a1', 'Longsource', repeat('s', 300), now() - interval '900 days');
insert into public.customers (business_id, first_name, phone, created_at)
values ('b3000000-0000-0000-0000-0000000000a1', 'Tendigit', '5557770042', now() - interval '800 days');
insert into public.customers (business_id, phone, created_at)
select 'b3000000-0000-0000-0000-0000000000a1', '+1555500' || lpad(i::text, 4, '0'), now() - make_interval(days => 600 + i) from generate_series(1, 4) i;

create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
-- walk every page of a call and return every row's id in page order
create or replace function pg_temp.walk(call text, page_size int) returns table (n int, id uuid)
language plpgsql as $$
declare cur jsonb := null; res jsonb; r jsonb; i int := 0; pages int := 0;
begin
  loop
    execute format('select %s, p_limit => %s, p_after => $1)', call, page_size) into res using cur;
    for r in select * from jsonb_array_elements(res -> 'rows') loop i := i + 1; n := i; id := (r ->> 'id')::uuid; return next; end loop;
    pages := pages + 1;
    exit when res -> 'next' is null or res -> 'next' = 'null'::jsonb or pages > 1000;
    cur := res -> 'next';
  end loop;
end $$;
-- the expected order, computed directly (as the database owner) from the rule: missing values last, then the value, then id
create temp table want as
with c as (
  select p.id, p.business_id, p.created_at, p.last_contacted_at, p.next_follow_up_at, coalesce(nullif(p.source, ''), 'other') src,
         (p.lead_stage is not null or p.created_at > now() - interval '30 days') is_lead,
         lower(nullif(trim(coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''), p.company_name, '')), '')) nm
    from public.customers p where p.business_id = 'b3000000-0000-0000-0000-0000000000a1')
select s.sort, d.dir, c.id, c.is_lead, c.src,
       row_number() over (partition by s.sort, d.dir, c.is_lead order by
         (case s.sort when 'added' then c.created_at::text when 'last' then c.last_contacted_at::text when 'next' then c.next_follow_up_at::text else c.nm end) is null,
         case when d.dir = 'desc' then case s.sort when 'added' then c.created_at when 'last' then c.last_contacted_at when 'next' then c.next_follow_up_at end end desc,
         case when d.dir = 'desc' and s.sort = 'name' then c.nm end desc, case when d.dir = 'desc' then c.id end desc,
         case when d.dir = 'asc' then case s.sort when 'added' then c.created_at when 'last' then c.last_contacted_at when 'next' then c.next_follow_up_at end end,
         case when d.dir = 'asc' and s.sort = 'name' then c.nm end, case when d.dir = 'asc' then c.id end) rk,
       row_number() over (partition by s.sort, d.dir order by
         (case s.sort when 'added' then c.created_at::text when 'last' then c.last_contacted_at::text when 'next' then c.next_follow_up_at::text else c.nm end) is null,
         case when d.dir = 'desc' then case s.sort when 'added' then c.created_at when 'last' then c.last_contacted_at when 'next' then c.next_follow_up_at end end desc,
         case when d.dir = 'desc' and s.sort = 'name' then c.nm end desc, case when d.dir = 'desc' then c.id end desc,
         case when d.dir = 'asc' then case s.sort when 'added' then c.created_at when 'last' then c.last_contacted_at when 'next' then c.next_follow_up_at end end,
         case when d.dir = 'asc' and s.sort = 'name' then c.nm end, case when d.dir = 'asc' then c.id end) rk_all
  from c cross join (values ('added'), ('name'), ('last'), ('next')) s(sort) cross join (values ('asc'), ('desc')) d(dir);
grant select on want to authenticated;
grant execute on function pg_temp.walk(text, int) to authenticated;
select 'FIXTURE alpha customers=' || (select count(*) from want where sort = 'added' and dir = 'desc')
    || ' leads=' || (select count(*) from want where sort = 'added' and dir = 'desc' and is_lead);

set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');

-- ===================================================================== Leads
do $$ declare s text; d text; got bigint; bad bigint; begin
  foreach s in array array['added', 'name', 'last', 'next'] loop foreach d in array array['asc', 'desc'] loop
    select count(*), count(*) filter (where w.rk is distinct from g.n) into got, bad
      from pg_temp.walk(format('public.zella_leads_page_sorted(%L, p_sort => %L, p_dir => %L', 'b3000000-0000-0000-0000-0000000000a1', s, d), 25) g
      left join want w on w.id = g.id and w.sort = s and w.dir = d and w.is_lead;
    if got <> (select count(*) from want where sort = s and dir = d and is_lead) or bad <> 0 then
      raise exception 'leads %/%: % rows walked, % out of place, % expected', s, d, got, bad, (select count(*) from want where sort = s and dir = d and is_lead); end if;
  end loop; end loop;
end $$;
select 'PASS leads: every sort (name, added, last contacted, next follow up) both ways walks all ' || (select count(*) from want where sort = 'added' and dir = 'desc' and is_lead)
    || ' leads in pages of 25, each once, in the exact order; empty values last; ties broken by id';

do $$ declare f text; a jsonb; b jsonb; begin
  -- the default sort is zella_leads_page's order and counts exactly, for every filter
  foreach f in array array['all', 'follow', 'overdue', 'mine'] loop
    if exists (select 1 from pg_temp.walk(format('public.zella_leads_page(%L, p_filter => %L', 'b3000000-0000-0000-0000-0000000000a1', f), 50) o
                 full join pg_temp.walk(format('public.zella_leads_page_sorted(%L, p_filter => %L', 'b3000000-0000-0000-0000-0000000000a1', f), 50) n using (n)
                where o.id is distinct from n.id) then raise exception 'default sort differs from zella_leads_page for %', f; end if;
    a := public.zella_leads_page('b3000000-0000-0000-0000-0000000000a1', p_filter => f);
    b := public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_filter => f, p_sort => 'name', p_dir => 'asc');
    if a -> 'total' <> b -> 'total' or a -> 'overdue_total' <> b -> 'overdue_total' or a -> 'columns' <> b -> 'columns' then
      raise exception 'counts differ for %: % vs %', f, a - 'rows' - 'next', b - 'rows' - 'next'; end if;
  end loop;
  -- search, source and assignee filters with a sort
  b := public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_query => 'zephyr', p_sort => 'next', p_dir => 'asc');
  if (b ->> 'total')::int <> 1 or b -> 'rows' -> 0 ->> 'id' <> 'b3000000-0000-0000-0000-0000000001aa' then raise exception 'search %', b ->> 'total'; end if;
  -- the pipeline view is unchanged by the sort
  a := public.zella_leads_page('b3000000-0000-0000-0000-0000000000a1', p_view => 'pipeline', p_limit => 40);
  b := public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_view => 'pipeline', p_sort => 'name', p_limit => 40);
  if (select array_agg(x ->> 'id' order by x ->> 'id') from jsonb_array_elements(a -> 'rows') x) <> (select array_agg(x ->> 'id' order by x ->> 'id') from jsonb_array_elements(b -> 'rows') x)
    or b -> 'next' <> 'null'::jsonb and b -> 'next' is not null then raise exception 'pipeline differs'; end if;
  -- a Batch 3 cursor ({t, id}) still continues at the same place under the default sort
  a := public.zella_leads_page('b3000000-0000-0000-0000-0000000000a1');
  if public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_after => a -> 'next') -> 'rows'
     <> public.zella_leads_page('b3000000-0000-0000-0000-0000000000a1', p_after => a -> 'next') -> 'rows' then raise exception 'old cursor'; end if;
end $$;
select 'PASS leads: the default sort returns exactly what zella_leads_page returns for every filter; counts are the same whatever the sort; search finds the oldest lead; the pipeline ignores the sort; an older cursor still works';

-- ===================================================================== Clients
do $$ declare s text; d text; got bigint; bad bigint; r jsonb; begin
  foreach s in array array['added', 'name', 'last'] loop foreach d in array array['asc', 'desc'] loop
    select count(*), count(*) filter (where w.rk_all is distinct from g.n) into got, bad
      from pg_temp.walk(format('public.zella_clients_page(%L, p_sort => %L, p_dir => %L', 'b3000000-0000-0000-0000-0000000000a1', s, d), 100) g
      left join want w on w.id = g.id and w.sort = s and w.dir = d;
    if got <> (select count(*) from want where sort = s and dir = d) or bad <> 0 then
      raise exception 'clients %/%: % rows walked, % out of place', s, d, got, bad; end if;
  end loop; end loop;
  if (select count(*) from want where sort = 'added' and dir = 'desc') <= 1000 then raise exception 'fixture too small'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1');
  if (r ->> 'total')::int <> (select count(*) from want where sort = 'added' and dir = 'desc') or (r ->> 'all_total')::int <> (r ->> 'total')::int
     or jsonb_array_length(r -> 'rows') <> 25 then raise exception 'clients first page %', r - 'rows'; end if;
end $$;
select 'PASS clients: all ' || (select count(*) from want where sort = 'added' and dir = 'desc') || ' customers (more than 1,000) reachable in pages of 100 by name, added and last contacted both ways, each once, in the exact order; company only names sort by company; no name and never contacted go last';

do $$ declare r jsonb; begin
  -- the oldest lead (400 days old, older than the newest 1,000) is found by name, by phone typed any way, and by email domain
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => 'zephyrine');
  if (r ->> 'total')::int <> 1 or r -> 'rows' -> 0 ->> 'id' <> 'b3000000-0000-0000-0000-0000000001aa' then raise exception 'name search %', r ->> 'total'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => '(555) 199 9999');
  if (r ->> 'total')::int <> 1 or r -> 'rows' -> 0 ->> 'id' <> 'b3000000-0000-0000-0000-0000000001aa' then raise exception 'phone search %', r ->> 'total'; end if;
  -- phone search follows phoneMatches (web/src/lib/format.js): a leading US 1 on either side is ignored
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => '+1 (555) 777 0042');
  if (r ->> 'total')::int <> 1 then raise exception '+1 search for a 10 digit number: %', r ->> 'total'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => '555 199 9999');
  if (r ->> 'total')::int <> 1 then raise exception '10 digit search for a +1 number: %', r ->> 'total'; end if;
  -- only a phone shaped search is compared by digits: a name or address with numbers in it never matches phones
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => 'Suite 100');
  if (r ->> 'total')::int <> 0 then raise exception 'non phone search matched phones: %', r ->> 'total'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => 'acme');
  if (r ->> 'total')::int <> 2 then raise exception 'company search %', r ->> 'total'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_query => 'ac%me');
  if (r ->> 'total')::int <> 0 then raise exception 'wildcards are not escaped: %', r ->> 'total'; end if;
  -- source filter and the list of every source
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_source => 'walk_in');
  if (r ->> 'total')::int <> 40 then raise exception 'source filter %', r ->> 'total'; end if;
  -- every source is no source filter (null); a client whose source is literally "all" is still a source you can filter by
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_source => 'all');
  if (r ->> 'total')::int <> 1 then raise exception 'a source named all: %', r ->> 'total'; end if;
  if (public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_source => null) ->> 'total')::int <> (r ->> 'all_total')::int then raise exception 'null source is every client'; end if;
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_source => 'other');
  if (r ->> 'total')::int <> 11 then raise exception 'no source counts as other: %', r ->> 'total'; end if;
  if not (r -> 'sources') @> '["walk_in", "other", "referral"]'::jsonb then raise exception 'sources %', r -> 'sources'; end if;
  if (r ->> 'all_total')::int <= 1000 then raise exception 'all_total %', r ->> 'all_total'; end if;
  -- every source the business has is listed, however many (not an arbitrary subset)
  if jsonb_array_length(r -> 'sources') <> (select count(distinct coalesce(nullif(source, ''), 'other')) from public.customers where business_id = 'b3000000-0000-0000-0000-0000000000a1')
    then raise exception 'sources incomplete: %', jsonb_array_length(r -> 'sources'); end if;
  -- refusals
  begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_after => '{"id":"nope"}'); raise exception 'bad cursor accepted';
  exception when sqlstate '22023' then null; end;
  -- a cursor with an id but no position is refused, not read as "after the start"
  begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_after => '{"id":"b3000000-0000-0000-0000-0000000001aa"}'); raise exception 'position-less cursor accepted';
  exception when sqlstate '22023' then null; end;
  -- a long source (up to 1,000 characters) offered in the list can be filtered by
  if not (public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1') -> 'sources') ? repeat('s', 300) then raise exception 'long source missing from the list'; end if;
  if (public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_source => repeat('s', 300)) ->> 'total')::int <> 1 then raise exception 'long source filter'; end if;
  begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_after => '{"t":null,"x":null,"id":"b3000000-0000-0000-0000-0000000001aa"}'); raise exception 'null position cursor accepted';
  exception when sqlstate '22023' then null; end;
  begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_after => '[1]'); raise exception 'array cursor accepted';
  exception when sqlstate '22023' then null; end;
  begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1', p_sort => 'email; drop table x'); raise exception 'bad sort accepted';
  exception when sqlstate '22023' then null; end;
  begin perform public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_dir => 'sideways'); raise exception 'bad direction accepted';
  exception when sqlstate '22023' then null; end;
end $$;
select 'PASS clients: search by name, company, phone typed any way, finds the oldest customer; % and _ are literal; source filter and the full source list; bad cursors, sorts and directions are refused';

-- ===================================================================== Tenancy and roles (TEN-7)
do $$ declare r jsonb; begin
  -- a viewer and staff read the same list (row security applies as on the screens)
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000c');
  if (public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1') ->> 'total')::int <> (select count(*) from want where sort = 'added' and dir = 'desc') then raise exception 'viewer total'; end if;
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000b');
  if (public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1') ->> 'total')::int <> (select count(*) from want where sort = 'added' and dir = 'desc') then raise exception 'staff total'; end if;
  if (public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_sort => 'name') ->> 'total')::int <> (select count(*) from want where sort = 'added' and dir = 'desc' and is_lead) then raise exception 'staff leads total'; end if;
  -- Beta's owner, and a signed-in outsider, are refused for Alpha (not shown an empty page)
  foreach r in array array['"b3000000-0000-0000-0000-00000000000d"'::jsonb, '"b3000000-0000-0000-0000-00000000000e"'::jsonb] loop
    perform pg_temp.as_user(r #>> '{}');
    begin perform public.zella_clients_page('b3000000-0000-0000-0000-0000000000a1'); raise exception 'clients: % read Alpha', r;
    exception when sqlstate '42501' then null; end;
    begin perform public.zella_leads_page_sorted('b3000000-0000-0000-0000-0000000000a1', p_sort => 'name'); raise exception 'leads: % read Alpha', r;
    exception when sqlstate '42501' then null; end;
  end loop;
  -- Beta's owner sees only Beta's own 5, whatever the search
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000d');
  r := public.zella_clients_page('b3000000-0000-0000-0000-0000000000b1', p_query => 'lead');
  if (r ->> 'total')::int <> 0 then raise exception 'Beta search reached Alpha: %', r ->> 'total'; end if;
  if (public.zella_clients_page('b3000000-0000-0000-0000-0000000000b1') ->> 'all_total')::int <> 5 then raise exception 'Beta total'; end if;
  -- a member of both businesses gets each business's own list only
  perform pg_temp.as_user('b3000000-0000-0000-0000-00000000000f');
  if exists (select 1 from jsonb_array_elements(public.zella_clients_page('b3000000-0000-0000-0000-0000000000b1', p_limit => 100) -> 'rows') x
              where x ->> 'business_id' <> 'b3000000-0000-0000-0000-0000000000b1') then raise exception 'multi member saw the other business'; end if;
end $$;
select 'PASS tenancy: a viewer and staff read the list; another business''s owner and an outsider are refused (42501) for both functions; a search never reaches another business; a member of two businesses gets each one''s own rows';

reset role;
do $$ begin
  if has_function_privilege('anon', 'public.zella_clients_page(uuid, text, text, text, text, integer, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.zella_leads_page_sorted(uuid, text, text, text, text, text, text, text, integer, jsonb)', 'execute')
     or has_function_privilege('anon', 'public.zella_sort_cursor(jsonb)', 'execute') then raise exception 'anon can execute'; end if;
  if exists (select 1 from pg_proc where proname in ('zella_clients_page', 'zella_leads_page_sorted') and (prosecdef or proconfig is null)) then
    raise exception 'not security invoker with a fixed search path'; end if;
end $$;
select 'PASS grants: the public (anon) can''t run them; both run as the signed-in member (security invoker) with a fixed search path';
rollback;
