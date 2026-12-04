-- Rollback of sql/zella_admin_staff_invite_manage.sql: drops zella_admin_staff_invite_resend,
-- zella_admin_staff_invite_cancel and the index business_invitations_one_open_staff. Every invitation (including those it reopened or revoked) and every audit row stays
-- (DB-4). Refuses (ROLLBACK_DRIFT) if either function isn't exactly that file's version. Roll back the edge actions
-- member_invite_resend and member_invite_cancel first (without the functions they answer NOT_INSTALLED). Safe to run twice.
begin;
do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite_resend(uuid,uuid,text)": "ca186d59d49fcc2983f8847655cfdb53",
    "public.zella_admin_staff_invite_cancel(uuid,uuid,text)": "a29b3a584e079661b2c5a8af746cd649"
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_admin_staff_invite_manage.sql made', s;
    end if;
  end loop;
end $$;
drop function if exists public.zella_admin_staff_invite_resend(uuid, uuid, text);
drop function if exists public.zella_admin_staff_invite_cancel(uuid, uuid, text);
drop index if exists public.business_invitations_one_open_staff;
-- the send claim columns: transient state, no customer data (roll back zella_invite_emails_switch.sql first: its gate
-- uses them)
do $$ begin
  if to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is not null then
    raise exception 'ROLLBACK_ORDER: roll back sql/zella_invite_emails_switch.sql first (its gate uses the send claim)';
  end if;
end $$;
alter table public.business_invitations drop column if exists send_claim;
alter table public.business_invitations drop column if exists send_claim_until;
commit;
