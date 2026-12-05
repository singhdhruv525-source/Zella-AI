-- Zella Voice: undo sql/zella_invite_email_gate.sql exactly (#169 rebuild R6): drops zella_invite_email_gate and removes
-- the live switch auth_invite_emails_live (its catalog row and its setting). The dry run records
-- (invitation.email_dry_run) are kept (DB-4). Deploy the previous staff-invite and owner-provision-business first: the
-- senders refuse to send while the gate can't be asked. Refuses while the switch is on (ROLLBACK_SWITCH_ON: turn it
-- off first), while a request to turn it on waits (ROLLBACK_REQUEST_WAITING) and when the gate isn't this file's version
-- (ROLLBACK_DRIFT); nothing changes then. Safe to run twice. Read committed only, under the zella_schema_change lock and
-- the switch's own lock (zella_live_switch_lock's key), so no request to turn it on slips in while it runs.
-- Verify: tests/invite_emails_switch/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the switch's own lock, the one zella_live_switch_request_on and zella_live_switch_decide take before they write: a
-- request to turn it on can't be made between the checks below and the removal (CodeAnt on #704)
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
do $$ begin
  if to_regprocedure('public.zella_invite_email_gate(uuid,uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_invite_email_gate(uuid,uuid)'))) <> '7bb7a7f7e9a2262a75e0f43209b30f37' then
    raise exception 'ROLLBACK_DRIFT: zella_invite_email_gate is not the version sql/zella_invite_email_gate.sql installed';
  end if;
  if exists (select 1 from public.platform_settings where key = 'auth_invite_emails_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: auth_invite_emails_live is on; turn it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       where switch_key = 'auth_invite_emails_live' and status = 'requested' and expires_at > now()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn auth_invite_emails_live on is waiting; cancel it first';
  end if;
end $$;
drop function if exists public.zella_invite_email_gate(uuid, uuid);
do $$ begin
  if to_regclass('public.live_switch_catalog') is not null then
    delete from public.live_switch_catalog where key = 'auth_invite_emails_live';
  end if;
  delete from public.platform_settings where key = 'auth_invite_emails_live';
end $$;
commit;
