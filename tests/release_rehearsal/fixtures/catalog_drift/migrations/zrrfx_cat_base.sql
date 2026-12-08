-- Fixture (release rehearsal): the objects the catalog changes below act on.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create table if not exists public.zrrfx_pk (id int not null) partition by range (id);
do $a$ begin
  if to_regtype('public.zrrfx_mood') is null then create type public.zrrfx_mood as enum ('calm', 'busy'); end if;
  if to_regtype('public.zrrfx_dom') is null then create domain public.zrrfx_dom as text; end if;
  if not exists (select 1 from pg_publication where pubname = 'zrrfx_pub') then create publication zrrfx_pub; end if;
end $a$;
create table if not exists public.zrrfx_ct (id int primary key, note text);
create or replace function public.zrrfx_evt() returns event_trigger language plpgsql as $f$ begin null; end $f$;
do $a$ begin
  if not exists (select 1 from pg_event_trigger where evtname = 'zrrfx_evt') then
    create event trigger zrrfx_evt on ddl_command_end when tag in ('CREATE TABLE') execute function public.zrrfx_evt();
  end if;
end $a$;
commit;
