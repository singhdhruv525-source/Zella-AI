-- CRM sorted pages (Batch 1b, 12 Dec 2026). Safe to run twice. Adds three functions; changes nothing that exists.
-- Rollback: sql/rollback/zella_crm_sorted_pages_rollback.sql (drops the two functions; no data is touched).
-- Verify: tests/crm_sorted_pages/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
--
-- WHY: the Leads table sorted only the 25 rows on screen (zella_leads_page orders by date added only), and Clients
-- loaded the newest 1,000 customers into the browser and filtered, searched and paged them there, so anyone older was
-- missing from the list and its search (SCL-1, UX-1).
--   zella_leads_page_sorted  the same rules, filters and counts as zella_leads_page (sql/zella_batch3_pagination.sql),
--                            plus a sort over every matching lead: name, date added, last contacted or next follow up,
--                            either direction. zella_leads_page stays as it is until the web app no longer calls it
--                            (expand, then contract: DB-6); tests/crm_sorted_pages proves both return the same leads
--                            in the same order for the default sort.
--   zella_clients_page       the Clients list on the server: every customer of the business, searched by name, company,
--                            phone (digits too) or email, filtered by source, sorted by name, date added or last
--                            contacted, paged by cursor, with the total and the list of sources.
--
-- WHO CAN DO WHAT AFTER: nothing new. Both are SECURITY INVOKER: they run as the signed-in member, so row security on
-- customers applies exactly as it does to the screens' direct reads today, and each refuses a business the caller
-- isn't a member of (NOT_A_MEMBER) instead of returning an empty page. Read only. Execute is granted to authenticated
-- and service_role only (SEC-6).
--
-- PAGING: keyset (cursor) paging, as in Batch 3. Rows are ordered by (sort value is missing, sort value, id); a missing
-- value (never contacted, no follow up, no name) always goes last, whichever the direction. The cursor carries those
-- values, not a row lookup, so a deleted row's cursor still works and, while nothing changes, no row repeats or is skipped (a row whose
-- sort value changes between pages moves in the order for that pass; date added never changes). A malformed cursor
-- is refused (BAD_CURSOR). Page sizes are 1 to 100. Counts cover everything that matches, not the loaded page.
-- A Batch 3 cursor ({"t", "id"}) from zella_leads_page is read as the same position under the default sort.

-- the sort cursor: missing flag, timestamp, text and id; null for the first page
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create or replace function public.zella_sort_cursor(p_after jsonb, out n boolean, out t timestamptz, out x text, out id uuid)
language plpgsql immutable set search_path = public as $$
begin
  if p_after is null or p_after = 'null'::jsonb then return; end if;
  -- an object with a position: every cursor this file writes has n, t, x and id; a Batch 3 one has t and id
  if jsonb_typeof(p_after) <> 'object' or coalesce(jsonb_typeof(p_after -> 't'), 'null') = 'null' and coalesce(jsonb_typeof(p_after -> 'x'), 'null') = 'null'
  then raise exception 'BAD_CURSOR' using errcode = '22023'; end if;
  begin
    n := coalesce((p_after ->> 'n')::boolean, false);
    t := coalesce((p_after ->> 't')::timestamptz, '-infinity'::timestamptz);
    x := coalesce(p_after ->> 'x', '');
    id := (p_after ->> 'id')::uuid;
  exception when others then raise exception 'BAD_CURSOR' using errcode = '22023';
  end;
  if id is null or length(x) > 300 then raise exception 'BAD_CURSOR' using errcode = '22023'; end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- Leads, sorted. The lead rules are zella_leads_page's, word for word (see that function for why they are inline).
create or replace function public.zella_leads_page_sorted(p_business_id uuid, p_filter text default 'all', p_source text default 'all',
  p_assignee text default 'all', p_query text default null, p_view text default 'list', p_sort text default 'added',
  p_dir text default 'desc', p_limit integer default 25, p_after jsonb default null)
returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_like text := public.zella_b3_like(p_query);
  v_desc boolean := coalesce(p_dir, '') = 'desc';
  v_assignee uuid;
  c record;
  v_out jsonb;
begin
  perform public.zella_b3_member(p_business_id);
  if coalesce(p_filter, '') not in ('all', 'follow', 'overdue', 'mine') or coalesce(p_source, '') not in ('all', 'ai_call', 'website', 'referral', 'manual')
     or coalesce(p_view, '') not in ('list', 'pipeline') or coalesce(p_sort, '') not in ('added', 'name', 'last', 'next')
     or coalesce(p_dir, '') not in ('asc', 'desc') then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  if coalesce(p_assignee, '') not in ('all', 'none') then
    begin v_assignee := p_assignee::uuid; exception when others then raise exception 'BAD_FILTER' using errcode = '22023'; end;
  end if;
  select * into c from public.zella_sort_cursor(p_after);

  with base as (
    select p.created_at, p.id,
           case when x.stage in ('qualified', 'quote_sent') then 'qualified' when x.stage = 'won' then 'converted'
                when x.stage in ('lost', 'unqualified') then 'lost' when x.stage = 'contacted' then 'contacted' else 'new' end col, x.overdue,
           (p_filter <> 'follow' or (x.stage not in ('won', 'lost', 'unqualified') and (x.stage = 'new' or p.next_follow_up_at is not null or x.overdue)))
       and (p_filter <> 'overdue' or x.overdue)
       and (p_filter <> 'mine' or p.assigned_to = auth.uid())
       and (p_source = 'all' or p_source = case when lower(coalesce(p.source, '')) ~ '(call|phone|voice|ai|receptionist)' then 'ai_call'
                                                when lower(coalesce(p.source, '')) ~ '(web|form|site|online|chat)' then 'website'
                                                when lower(coalesce(p.source, '')) ~ 'refer' then 'referral' else 'manual' end)
       and (p_assignee = 'all' or (p_assignee = 'none' and p.assigned_to is null) or p.assigned_to = v_assignee)
       and (v_like is null or concat_ws(' ', p.first_name, p.last_name) ilike v_like or p.phone ilike v_like or p.email ilike v_like
            or p.company_name ilike v_like) matches,
           k.n, k.t, k.x
      from public.customers p
     cross join lateral (select coalesce(p.lead_stage, case when p.last_contacted_at is not null then 'contacted' else 'new' end) stage) s
     cross join lateral (select s.stage, s.stage not in ('won', 'lost', 'unqualified')
                           and coalesce(p.next_follow_up_at < now() or (s.stage = 'new' and p.contact_deadline_at < now()), false) overdue) x
     cross join lateral (select case p_sort when 'added' then p.created_at when 'last' then p.last_contacted_at
                                                when 'next' then p.next_follow_up_at end ts,
                                case when p_sort = 'name' then nullif(trim(coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                                                                    p.company_name, '')), '') end txt) v
     cross join lateral (select coalesce(v.ts::text, v.txt) is null n, coalesce(v.ts, '-infinity'::timestamptz) t,
                                coalesce(left(lower(v.txt), 300), '') x) k
     where p.business_id = p_business_id and (p.lead_stage is not null or p.created_at > now() - interval '30 days')
  ), page as (
    select created_at, id, n, t, x from base
     where matches and p_view = 'list'
       and (c.id is null or n > c.n or (n = c.n and case when v_desc then (t, x, id) < (c.t, c.x, c.id) else (t, x, id) > (c.t, c.x, c.id) end))
     order by n, case when v_desc then t end desc, case when v_desc then x end desc, case when v_desc then id end desc,
              t, x, id
     limit v_limit + 1
  ), ranked as (
    select page.*, row_number() over (order by n, case when v_desc then t end desc, case when v_desc then x end desc,
                                      case when v_desc then id end desc, t, x, id) rn from page
  ), board as (
    -- pipeline: the newest of each column, up to the page size, as zella_leads_page; the sort applies to the list
    select created_at, id, rn from (
      select created_at, id, row_number() over (partition by col order by created_at desc, id desc) rn from base where matches and p_view = 'pipeline') q
     where rn <= v_limit
  ), shown as (
    select id, rn from ranked where rn <= v_limit
    union all
    select id, row_number() over (order by created_at desc, id desc) from board
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(to_jsonb(p) order by s.rn), '[]') from shown s join public.customers p on p.id = s.id),
    'next', case when p_view = 'list' and (select count(*) from page) > v_limit
                 then (select jsonb_build_object('n', n, 't', t, 'x', x, 'id', id) from ranked where rn = v_limit) end,
    'total', (select count(*) from base where matches),
    'overdue_total', (select count(*) from base where overdue),
    'columns', (select coalesce(jsonb_object_agg(col, cnt), '{}') from (select col, count(*) cnt from base where matches group by col) q))
  into v_out;
  return v_out;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- Clients: every customer of the business, on the server.
create or replace function public.zella_clients_page(p_business_id uuid, p_query text default null, p_source text default null,
  p_sort text default 'added', p_dir text default 'desc', p_limit integer default 25, p_after jsonb default null)
returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare
  v_limit integer := least(greatest(coalesce(p_limit, 25), 1), 100);
  v_like text := public.zella_b3_like(p_query);
  -- a phone shaped search (digits and the usual separators only, 3 digits or more) also matches phone numbers written any
  -- way: (555) 010 0142, 555-010-0142, +15550100142. The same rule as the browser's phoneMatches (web/src/lib/format.js):
  -- a leading US 1 on either side is ignored, and a name or address with numbers in it never matches phones.
  v_digits text := case when trim(coalesce(p_query, '')) ~ '^[0-9[:space:]+().\-/]+$'
                        then nullif(regexp_replace(left(p_query, 100), '\D', '', 'g'), '') end;
  v_national text;
  v_desc boolean := coalesce(p_dir, '') = 'desc';
  c record;
  v_out jsonb;
begin
  perform public.zella_b3_member(p_business_id);
  if coalesce(p_sort, '') not in ('added', 'name', 'last') or coalesce(p_dir, '') not in ('asc', 'desc')
     or length(p_source) > 1000 then raise exception 'BAD_FILTER' using errcode = '22023'; end if;
  if length(coalesce(v_digits, '')) < 3 then v_digits := null; end if;
  v_national := case when length(v_digits) = 11 and v_digits like '1%' then substr(v_digits, 2) else v_digits end;
  select * into c from public.zella_sort_cursor(p_after);

  with base as (
    select p.id, coalesce(nullif(p.source, ''), 'other') src,
           (v_like is null or concat_ws(' ', p.first_name, p.last_name) ilike v_like or p.company_name ilike v_like
              or p.phone ilike v_like or p.email ilike v_like
              or (v_digits is not null and (d.digits like '%' || v_digits || '%'
                    or (case when length(d.digits) = 11 and d.digits like '1%' then substr(d.digits, 2) else d.digits end) like '%' || v_national || '%'))) hit,
           k.n, k.t, k.x
      from public.customers p
     cross join lateral (select regexp_replace(coalesce(p.phone, ''), '\D', '', 'g') digits) d
     cross join lateral (select case p_sort when 'added' then p.created_at when 'last' then p.last_contacted_at end ts,
                                case when p_sort = 'name' then nullif(trim(coalesce(nullif(trim(concat_ws(' ', p.first_name, p.last_name)), ''),
                                                                                    p.company_name, '')), '') end txt) v
     cross join lateral (select coalesce(v.ts::text, v.txt) is null n, coalesce(v.ts, '-infinity'::timestamptz) t,
                                coalesce(left(lower(v.txt), 300), '') x) k
     where p.business_id = p_business_id
  ), hits as (
    -- null is every source; any text is that exact source (a source named "all" too)
    select * from base where hit and (p_source is null or src = p_source)
  ), page as (
    select id, n, t, x from hits
     where c.id is null or n > c.n or (n = c.n and case when v_desc then (t, x, id) < (c.t, c.x, c.id) else (t, x, id) > (c.t, c.x, c.id) end)
     order by n, case when v_desc then t end desc, case when v_desc then x end desc, case when v_desc then id end desc,
              t, x, id
     limit v_limit + 1
  ), ranked as (
    select page.*, row_number() over (order by n, case when v_desc then t end desc, case when v_desc then x end desc,
                                      case when v_desc then id end desc, t, x, id) rn from page
  )
  select jsonb_build_object(
    'rows', (select coalesce(jsonb_agg(to_jsonb(p) order by r.rn), '[]') from ranked r join public.customers p on p.id = r.id where r.rn <= v_limit),
    'next', case when (select count(*) from page) > v_limit
                 then (select jsonb_build_object('n', n, 't', t, 'x', x, 'id', id) from ranked where rn = v_limit) end,
    'total', (select count(*) from hits),
    'all_total', (select count(*) from base),
    -- every source the business has (for the Source filter), not only this page's
    'sources', (select coalesce(jsonb_agg(src order by src), '[]') from (select distinct src from base where length(src) <= 1000) q))
  into v_out;
  return v_out;
end $$;

revoke all on function public.zella_sort_cursor(jsonb),
  public.zella_leads_page_sorted(uuid, text, text, text, text, text, text, text, integer, jsonb),
  public.zella_clients_page(uuid, text, text, text, text, integer, jsonb)
  from public, anon;
grant execute on function public.zella_sort_cursor(jsonb),
  public.zella_leads_page_sorted(uuid, text, text, text, text, text, text, text, integer, jsonb),
  public.zella_clients_page(uuid, text, text, text, text, integer, jsonb)
  to authenticated, service_role;
commit;
