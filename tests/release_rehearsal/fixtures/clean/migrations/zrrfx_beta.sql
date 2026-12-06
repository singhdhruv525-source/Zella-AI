-- Fixture (release rehearsal): replaces alpha's function, md5 guarded against alpha's version (or its own).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $g$
declare v_src text := (select prosrc from pg_proc where oid = to_regprocedure('public.zrrfx_item_label(int)'));
begin
  if v_src is null or md5(v_src) not in (md5($b$ select name from public.zrrfx_items where id = p_id $b$),
                                         md5($b$ select coalesce(name, 'Unnamed') from public.zrrfx_items where id = p_id $b$)) then
    raise exception 'VERSION_MISMATCH: apply zrrfx_alpha.sql first';
  end if;
end $g$;
create or replace function public.zrrfx_item_label(p_id int) returns text language sql stable as $b$ select coalesce(name, 'Unnamed') from public.zrrfx_items where id = p_id $b$;
commit;
