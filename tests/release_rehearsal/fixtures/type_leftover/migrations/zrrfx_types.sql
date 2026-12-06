-- Fixture (release rehearsal): user-defined types of three kinds.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$ begin
  if to_regtype('public.zrrfx_dom') is null then create domain public.zrrfx_dom as text not null default 'x' check (value <> ''); end if;
  if to_regtype('public.zrrfx_pair') is null then create type public.zrrfx_pair as (a int, b text); end if;
  if to_regtype('public.zrrfx_rng') is null then create type public.zrrfx_rng as range (subtype = int4); end if;
end $$;
commit;
