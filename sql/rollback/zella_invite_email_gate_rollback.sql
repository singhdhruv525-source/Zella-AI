-- Zella Voice: undo sql/zella_invite_email_gate.sql exactly (#169 rebuild R6): drops zella_invite_email_gate and removes
-- the live switch auth_invite_emails_live (its catalog row and its setting). The dry run records
-- (invitation.email_dry_run) are kept (DB-4). Deploy the previous staff-invite and owner-provision-business first: the
-- senders refuse to send while the gate can't be asked. Refuses while the switch is on (ROLLBACK_SWITCH_ON: turn it
-- off first), while a request to turn it on waits (ROLLBACK_REQUEST_WAITING) and when the gate isn't this file's version
-- (ROLLBACK_DRIFT); nothing changes then. Safe to run twice. Read committed only, under the zella_schema_change lock and
-- the switch's own lock (zella_live_switch_lock's key), so no request to turn it on slips in while it runs.
-- Send again (zella_resend_invitation) is put back exactly as the file archived it (D-187; its archive row is removed);
-- a Send again changed since refuses (ROLLBACK_DRIFT, nothing changes).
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
-- D-187: Send again back to the version the file replaced, exactly (create or replace keeps its grants)
do $$
declare
  sig constant text := 'public.zella_resend_invitation(uuid)';
  versions constant jsonb := '{"bc0872cbffde6dc83f1bb89943aef9bf":"3df750b8aebdcd4431da8beef356f3af",
                               "a0c7a9e4e89dbbe930f0b1a1aa41781b":"a87bcaa2088bf800227b0d752ebc6656",
                               "9bac27f52a66cdc8211352dfad9d2396":"8ab27dc4c6784dc89735cfa665f010b6",
                               "969860489ef3702d74d58988c103af75":"acd055dec4092b56fe14b341fc6e449c"}';
  a record;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_invite_email_gate' and signature = sig;
  if a.definition is null then return; end if;   -- nothing to put back (never applied, or already rolled back)
  if md5(pg_get_functiondef(to_regprocedure(sig))) is distinct from (versions ->> a.definition_md5) then
    raise exception 'ROLLBACK_DRIFT: zella_resend_invitation is not the version sql/zella_invite_email_gate.sql installed';
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: zella_resend_invitation did not come back exactly';
  end if;
  delete from public.zella_function_archive where migration = 'zella_invite_email_gate' and signature = sig;
end $$;
drop function if exists public.zella_invite_email_gate(uuid, uuid);
do $$ begin
  if to_regclass('public.live_switch_catalog') is not null then
    delete from public.live_switch_catalog where key = 'auth_invite_emails_live';
  end if;
  delete from public.platform_settings where key = 'auth_invite_emails_live';
end $$;
commit;
