-- Undoes sql/zella_admin_members.sql: drops zella_admin_member_set_role, zella_admin_staff_invite and
-- zella_admin_staff_invite_finalize, only if each is exactly that file's version (otherwise ROLLBACK_DRIFT and nothing
-- changes). Members, invitations (open ones stay open and can still be accepted) and audit rows are kept (DB-4). Safe to
-- run twice. The edge actions member_role_set and member_invite then answer NOT_INSTALLED.
begin;
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_member_set_role(uuid,uuid,text,text,text)": "79b039016d804c1378242431124df535",
    "public.zella_admin_staff_invite(uuid,text,text,text,text)": "5a41a85b0400cd1c97d08f7c3889426f",
    "public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)": "2c2f7cc71622bf2bd2e159c8d2685633"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean);
  drop function if exists public.zella_admin_staff_invite(uuid, text, text, text, text);
  drop function if exists public.zella_admin_member_set_role(uuid, uuid, text, text, text);
end $$;
commit;
