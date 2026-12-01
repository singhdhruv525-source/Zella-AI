-- Undoes sql/zella_admin_billing_state.sql: drops zella_admin_billing_state and zella_admin_plan_change_request, only if
-- each is exactly that file's version (otherwise ROLLBACK_DRIFT and nothing changes). zella_admin_plan_change_start, every
-- plan change and every audit row (dry runs included) are kept (DB-4). Safe to run twice. The edge actions billing_state
-- and plan_change_start then answer NOT_INSTALLED.
begin;
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_billing_state(uuid)": "b88ab66e62bf805e6c30109f66136917",
    "public.zella_admin_plan_change_request(uuid,uuid,text,uuid)": "a34fdc43f60a7e901a816578cf44e354"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_plan_change_request(uuid, uuid, text, uuid);
  drop function if exists public.zella_admin_billing_state(uuid);
end $$;
commit;
