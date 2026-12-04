-- Undoes sql/zella_admin_setup_state.sql: drops zella_admin_setup_state(uuid), only if it is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). The function only reads, so no data is touched. Safe to run
-- twice. The Setup builder then reads through the edge action setup_load again.
begin;
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_setup_state(uuid)": "79b7543c6844aa81db97abb6d56bad5e"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_setup_state(uuid);
end $$;
commit;
