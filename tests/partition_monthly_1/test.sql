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
    if has_table_privilege('anon', 'public.' || r.relname, 'select') or has_table_privilege('authenticated', 'public.' || r.relname, 'select')
       or has_table_privilege('authenticated', 'public.' || r.relname, 'insert') then raise exception 'API role can reach %', r.relname; end if;
    if exists (select 1 from pg_policies where schemaname = 'public' and tablename = r.relname) then raise exception 'policy on %', r.relname; end if;
  end loop;
  if has_table_privilege('authenticated', 'public.audit_logs_pre_partition', 'select') then raise exception 'backup readable'; end if;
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
  n := public.zella_partitions_extend(30);
  if n <> 18 then raise exception 'expected 18 new months (6 per table), got %', n; end if;
  if has_table_privilege('authenticated', 'public.audit_logs_y' || to_char(now() + interval '30 months', 'YYYY"m"MM'), 'select') then raise exception 'new month readable'; end if;
  insert into public.notifications (business_id, type, title, created_at) values ('b3000000-0000-0000-0000-0000000000a1', 'far', 'Far', now() + interval '40 months');
  begin
    perform public.zella_partitions_extend(45);
    raise exception 'a month with rows in the default partition was created';
  exception when raise_exception then if sqlerrm not like 'DEFAULT_HAS_ROWS%' then raise; end if;
  end;
end $$;
select 'PASS extending adds the missing months closed like the rest, and refuses a month whose rows sit in the default partition';
rollback;
