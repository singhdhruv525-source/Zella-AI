-- zella_partition_monthly_1 behaviour on an ISOLATED copy (tests/partition_monthly_1/run.sh), after seed.sql. Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
do $$ begin
  if (select relkind from pg_class where oid = 'public.audit_logs'::regclass) <> 'p' then raise exception 'audit_logs is not partitioned'; end if;
end $$;
-- every partition: row security on, no policies, no grants to the API roles
do $$ declare r record; begin
  for r in select c.relname, c.relrowsecurity from pg_inherits i join pg_class c on c.oid = i.inhrelid
            where i.inhparent in ('public.audit_logs'::regclass, 'public.notifications'::regclass, 'public.automation_runs'::regclass) loop
    if not r.relrowsecurity then raise exception 'row security off on %', r.relname; end if;
    -- no grant of any kind to anon, authenticated or public
    if exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = ('public.' || r.relname)::regclass
                and (a.grantee = 0 or a.grantee in (select oid from pg_roles where rolname in ('anon', 'authenticated')))) then
      raise exception 'API role has a grant on %', r.relname; end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = r.relname) then raise exception 'policy on %', r.relname; end if;
  end loop;
  if exists (select 1 from pg_class c, aclexplode(c.relacl) a
              where c.oid in ('public.audit_logs_pre_partition'::regclass, 'public.notifications_pre_partition'::regclass, 'public.automation_runs_pre_partition'::regclass)
                and (a.grantee = 0 or a.grantee in (select oid from pg_roles where rolname in ('anon', 'authenticated')))) then
    raise exception 'a backup has a grant for anon, authenticated or public'; end if;
end $$;
select 'PASS every partition and the backup are closed to anon and signed-in users (row security on, no grants, no policies)';
-- the parent's rules still decide: Alpha's owner reads Alpha's notifications, Beta's owner none of them
set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');
do $$ begin
  if (select count(*) from public.notifications where business_id = 'b3000000-0000-0000-0000-0000000000a1') = 0 then raise exception 'owner reads none'; end if;
end $$;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000d');
do $$ begin
  if exists (select 1 from public.notifications where business_id = 'b3000000-0000-0000-0000-0000000000a1') then raise exception 'another business reads Alpha'; end if;
  if exists (select 1 from public.automation_runs where business_id = 'b3000000-0000-0000-0000-0000000000a1') then raise exception 'another business reads Alpha runs'; end if;
end $$;
reset role;
select 'PASS row security on the parent: a business reads its own rows, another business none';
-- new rows land in the right month, and the tenant link trigger still runs on automation_runs
insert into public.audit_logs (business_id, action, entity_type) values ('b3000000-0000-0000-0000-0000000000a1', 'test.now', 'test');
do $$ begin
  if not exists (select 1 from only public.audit_logs_default where action = 'test.now') and
     not exists (select 1 from pg_inherits i join pg_class c on c.oid = i.inhrelid where i.inhparent = 'public.audit_logs'::regclass
                  and c.relname = 'audit_logs_y' || to_char(now(), 'YYYY"m"MM')) then raise exception 'no partition for this month'; end if;
  if exists (select 1 from public.audit_logs_default where action = 'test.now') then raise exception 'a current row fell into the default partition'; end if;
end $$;
do $$ begin
  begin
    -- the trigger guards the customer link (customer_id:customer): Beta's run naming one of Alpha's customers
    insert into public.automation_runs (automation_id, business_id, customer_id, status)
    values ('b3000000-0000-0000-0000-0000000a0101', 'b3000000-0000-0000-0000-0000000000b1',
            (select id from public.customers where business_id = 'b3000000-0000-0000-0000-0000000000a1' limit 1), 'queued');
    raise exception 'a run linked to another business''s customer was accepted';
  exception when others then if sqlerrm not like 'TENANT_MISMATCH%' then raise; end if;
  end;
end $$;
select 'PASS a new row lands in its month (not the default), and the same-business trigger still refuses a cross-business run';
-- extending: missing months are added, closed like the rest; a month whose rows sit in the default is refused
do $$ declare n int; begin
  -- the months missing up to now + 30 (in UTC), counted from what exists rather than assumed
  select count(*) * 3 into n from generate_series(date_trunc('month', now() at time zone 'UTC')::date,
                                                  (date_trunc('month', now() at time zone 'UTC') + interval '30 months')::date, interval '1 month') g
   where to_regclass('public.audit_logs_y' || to_char(g, 'YYYY"m"MM')) is null;
  if public.zella_partitions_extend(30) <> n then raise exception 'expected % new months', n; end if;
  if has_table_privilege('authenticated', 'public.audit_logs_y' || to_char(now() + interval '30 months', 'YYYY"m"MM'), 'select') then raise exception 'new month readable'; end if;
  insert into public.notifications (business_id, type, title, created_at) values ('b3000000-0000-0000-0000-0000000000a1', 'far', 'Far', now() + interval '40 months');
  begin
    perform public.zella_partitions_extend(45);
    raise exception 'a month with rows in the default partition was created';
  exception when raise_exception then if sqlerrm not like 'DEFAULT_HAS_ROWS%' then raise; end if;
  end;
end $$;
select 'PASS extending adds the missing months closed like the rest, and refuses a month whose rows sit in the default partition';
-- an id stays unique across months, and can't be changed
do $$ declare v uuid; begin
  select id into v from public.audit_logs limit 1;
  begin
    insert into public.audit_logs (id, business_id, action, created_at) values (v, 'b3000000-0000-0000-0000-0000000000a1', 'dup', now() - interval '200 days');
    raise exception 'a duplicate id in another month was accepted';
  exception when unique_violation then if sqlerrm not like 'DUPLICATE_ID%' then raise; end if;
  end;
  begin
    update public.audit_logs set id = gen_random_uuid() where id = v;
    raise exception 'an id was changed';
  exception when unique_violation then if sqlerrm <> 'ID_IMMUTABLE' then raise; end if;
  end;
end $$;
select 'PASS an id stays unique across months (DUPLICATE_ID) and can''t be changed (ID_IMMUTABLE)';
-- month bounds are UTC months whatever the session's time zone: months added from a UTC+14 session still start at
-- 00:00 UTC, so a row at that instant lands in its own month
set local timezone = 'Pacific/Kiritimati';
do $$ declare m timestamptz := (date_trunc('month', now() at time zone 'UTC') + interval '32 months') at time zone 'UTC'; part text; begin
  perform public.zella_partitions_extend(33);
  insert into public.notifications (business_id, type, title, created_at) values ('b3000000-0000-0000-0000-0000000000a1', 'tz', 'TZ', m);
  select c.relname into part from public.notifications n join pg_class c on c.oid = n.tableoid where n.type = 'tz';
  if part <> 'notifications_y' || to_char(m at time zone 'UTC', 'YYYY"m"MM') then raise exception 'a row at % UTC landed in %', m at time zone 'UTC', part; end if;
end $$;
reset timezone;
select 'PASS months are UTC months whatever the session''s time zone';

rollback;
