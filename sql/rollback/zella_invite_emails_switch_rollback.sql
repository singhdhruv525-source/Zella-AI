-- Undoes sql/zella_invite_emails_switch.sql: drops zella_invite_email_gate, only if it is exactly that file's version
-- (otherwise ROLLBACK_DRIFT and nothing changes). The setting row auth_invite_emails_live and every audit row are kept
-- (DB-4); with the function gone the edge functions answer NOT_INSTALLED and send nothing, so roll them back with it.
-- Safe to run twice.
begin;
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_invite_email_gate(uuid,uuid)": "bfd08deec930f0267091bac2a10f2ac8",
    "public.zella_invite_send_release(uuid,uuid)": "53ce22e46e38dcdc111e9cacd97466d2"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_invite_email_gate(uuid, uuid);
  drop function if exists public.zella_invite_send_release(uuid, uuid);
end $$;
commit;
