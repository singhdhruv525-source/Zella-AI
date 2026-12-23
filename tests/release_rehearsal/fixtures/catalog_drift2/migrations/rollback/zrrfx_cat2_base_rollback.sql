-- Fixture (release rehearsal): undoes zrrfx_cat2_base.sql and every change below (exact for the base).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop aggregate if exists public.zrrfx_sum(int);
drop foreign table if exists public.zrrfx_ft;
drop server if exists zrrfx_srv;
drop foreign data wrapper if exists zrrfx_fdw;
do $a$ begin
  if exists (select 1 from pg_largeobject_metadata where oid = 4242424) then perform lo_unlink(4242424); end if;
  execute format('comment on database %I is null', current_database());
  execute format('alter database %I is_template false', current_database());
end $a$;
drop table if exists cron.job;
drop schema if exists cron;
drop materialized view if exists public.zrrfx_mv;
drop function if exists public.zrrfx_fn();
drop function if exists public.zrrfx_win();
drop table if exists public.zrrfx_child2;
drop table if exists public.zrrfx_parent2;
revoke execute on function pg_catalog.pg_read_file(text) from anon;
commit;
