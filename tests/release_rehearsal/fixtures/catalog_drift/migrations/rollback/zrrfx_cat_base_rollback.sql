-- Fixture (release rehearsal): undoes zrrfx_cat_base.sql and every change below (exact for the base).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
drop event trigger if exists zrrfx_evt;
drop function if exists public.zrrfx_evt();
drop publication if exists zrrfx_pub;
drop statistics if exists public.zrrfx_stat;
drop collation if exists public.zrrfx_coll;
drop table if exists public.zrrfx_ct;
drop table if exists public.zrrfx_pk;
drop domain if exists public.zrrfx_dom;
drop type if exists public.zrrfx_mood;
do $a$ begin execute format('alter database %I reset work_mem', current_database()); end $a$;
commit;
