-- Undoes sql/zella_billing_read_only.sql: drops the zella_read_only_guard triggers on the eight tables and the functions
-- zella_read_only_guard, zella_billing_read_only and zella_billing_read_only_at, only if each is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). No data is touched; businesses write as before. Safe to run
-- twice. Roll back sql/zella_admin_billing_state.sql first if it is applied (it reads zella_billing_read_only_at).
begin;
do $$
declare s text; t text;
  owned constant jsonb := '{
    "public.zella_billing_read_only_at(uuid)": "b4fbf0ac5f88e89113a1d31f005c2e65",
    "public.zella_billing_read_only(uuid)": "bbc760b4b1f2b69463e48b625b5546a5",
    "public.zella_read_only_guard()": "7095db7d0be07632ec9105f48723375c"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  foreach t in array array['customers', 'appointments', 'crm_records', 'crm_tasks', 'callbacks', 'quotes', 'blocked_times', 'knowledge_items'] loop
    execute format('drop trigger if exists zella_read_only_guard on public.%I', t);
  end loop;
  drop function if exists public.zella_read_only_guard();
  drop function if exists public.zella_billing_read_only(uuid);
  drop function if exists public.zella_billing_read_only_at(uuid);
end $$;
commit;
