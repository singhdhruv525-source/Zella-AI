-- Fixture (release rehearsal): the objects the catalog changes below act on (all inside this database; nothing server wide).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_parent2 (id int primary key);
create table if not exists public.zrrfx_child2 (id int primary key, parent_id int references public.zrrfx_parent2 (id), note text);
alter table public.zrrfx_child2 enable row level security;
do $a$ begin
  if not exists (select 1 from pg_policies where tablename = 'zrrfx_child2' and policyname = 'zrrfx_own') then
    create policy zrrfx_own on public.zrrfx_child2 for select to authenticated using (id = 1);
  end if;
end $a$;
create or replace function public.zrrfx_fn() returns int language sql as $f$ select 1 $f$;
revoke all on function public.zrrfx_fn() from public;
create materialized view if not exists public.zrrfx_mv as select 1 as x with no data;
create schema if not exists cron;
create table if not exists cron.job (jobid bigint primary key, schedule text, command text, nodename text default 'localhost',
  nodeport int default 5432, database text, username text, active boolean default true, jobname text);
insert into cron.job (jobid, schedule, command, database, username, jobname) values (1, '0 * * * *', 'select 1', 'zrrdb', 'postgres', null)
  on conflict (jobid) do nothing;
insert into cron.job (jobid, schedule, command, database, username, jobname) values (2, '0 * * * *', 'select 2', 'zrrdb', 'postgres', 'zrrfx_named')
  on conflict (jobid) do nothing;
create or replace function public.zrrfx_win() returns bigint language internal window immutable as 'window_row_number';
do $a$ begin
  if not exists (select 1 from pg_largeobject_metadata where oid = 4242424) then perform lo_create(4242424); end if;
  if not exists (select 1 from pg_foreign_data_wrapper where fdwname = 'zrrfx_fdw') then create foreign data wrapper zrrfx_fdw; end if;
  if not exists (select 1 from pg_foreign_server where srvname = 'zrrfx_srv') then create server zrrfx_srv foreign data wrapper zrrfx_fdw; end if;
end $a$;
create foreign table if not exists public.zrrfx_ft (id int) server zrrfx_srv;
commit;
