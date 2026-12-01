-- Undoes sql/zella_admin_businesses_page.sql: drops its one read only function, only if it is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). Nothing else is touched; no data is changed. Safe to run twice.
-- The Businesses list then reads through the edge action businesses_list again (the web app falls back on its own).
begin;
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_businesses_page(jsonb)": "25c6c28f5bd22906379c25a2fa1089da"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_businesses_page(jsonb);
end $$;
commit;
