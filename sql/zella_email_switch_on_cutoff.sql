-- Emails queued before email was switched on are never sent (owner decision, 4 Dec 2026, option A: "Don't send
-- old ones"; review of PR #188, NN-3, P4).
--
-- Why: while email_live is off, only a run of the claim finishes due outbox rows as dry_run. A row the claim never
-- processed (the worker wasn't running, or its next try wasn't due yet) was still queued when email_live was turned on,
-- and the first claim after the switch sent it, however old (checked on an isolated copy, 4 Dec 2026).
--
-- What it does:
--   1. zella_email_live_on_at_trg, an AFTER trigger on platform_settings for the email_live row: when email_live
--      becomes true (inserted true, or changed from anything else to true) it records the moment as the setting
--      email_live_on_at, in the same transaction as the write that switched it on (the audited switch function,
--      zella_live_switch_decide, or any other path), read from the clock (clock_timestamp()), so an email queued earlier
--      in that same transaction (created_at = now(), the transaction's start) is before it. Set to true while already
--      true: the moment stays.
--   2. zella_claim_platform_emails (sql/zella_email_delivery.sql, applied; replaced, archived first): as before, and,
--      while email_live is on, a row still queued that was created at or before email_live_on_at (at: a moment seeded
--      from a switch-on made in the same transaction as the queueing, before this file, equals that row's created_at;
--      CodeAnt on #288, thread 4834876328) finishes as dry_run with
--      the reason "Queued before email was switched on" and is never handed out. Rows created after the moment are
--      claimed as before. Before this file, or while email was never switched on, nothing changes.
--   3. Installed while email_live is already true: the moment is seeded so that emails queued before the switch-on are
--      never sent (CodeAnt P2s on #288; coordinator's rulings on #288):
--        - when an audited write that changed email_live's value is recorded (audit_logs, written by
--          zella_audit_privileged, baseline trigger zella_audit_privileged_trg, on every write to platform_settings: an
--          insert, or an update with "value" among its changed fields), the LATER of the newest such write and the
--          email_live row's updated_at; each only moves the cutoff later (the safe direction, NN-3);
--        - with none recorded, the install itself: updated_at alone may be stale (a writer may leave it behind), which
--          would put the cutoff too early.
--      Emails queued between the real switch-on and that moment finish as dry runs ("Queued before email was switched
--      on") and are never sent: intended (never an old email, NN-3, P4), recorded on each row, not a fault.
--      Limits: the audit rows name the setting and the changed fields, not the values, so a record can't show which
--      way a change went; the newest one is taken as the switch-on because the setting is true now. A switch-on made
--      with triggers bypassed (a superuser disabling them, or replica mode) leaves no record, and the moment could then
--      be too early; that is outside what this cutoff can handle, since its own trigger (step 1) relies on the same
--      triggers firing.
-- Takes the zella_schema_change lock before its version check (it shares zella_claim_platform_emails with
--   sql/zella_email_emergency_ack.sql, which takes it too).
-- Who can do what after it: unchanged. The claim and the trigger are server only; signed in people can't write
--   platform_settings (row security) or call the claim.
-- Dependencies: sql/zella_email_delivery.sql (applied).
-- With sql/zella_email_emergency_ack.sql (before this file in docs/admin/deploy-order.txt; owner decision D-110,
--   5 Dec 2026): the claim is changed by two exact edits (the moment email was switched on, and the cutoff step just
--   before the claim), on the applied version (37785b05... to d8d56fab..., the same claim this file wrote in full) or on
--   that file's version (7d8b8b82... to 560018e2...). That file's withdrawal runs first, so an emergency email (M6)
--   queued while email was off whose call was acknowledged afterwards ends withdrawn ("the emergency call was
--   acknowledged") once email is switched on: never a stale alert, never a dry run. On that file's claim the cutoff
--   also leaves queued an M6 whose call was acknowledged after the withdrawal step read it (as that file's own dry run
--   step does), so the next run withdraws it. Every other queued email from before the switch still finishes as a dry
--   run.
-- Version guard (DB-3): the claim must be one of those two versions or this file's; the trigger function absent or
--   this file's.
-- Safe to run twice (DB-2). Verify: tests/email_system/switch_on.sh.
-- Rollback: sql/rollback/zella_email_switch_on_cutoff_rollback.sql (exact: the claim comes back from the archive, the
--   trigger, its function and the email_live_on_at setting go; rows already finished stay finished).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
-- read committed only, checked before the lock (CodeAnt P2 on #288): under repeatable read the snapshot would be taken
-- before the lock wait, and the version check below would read a state from before another session's change
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
-- one schema change at a time: sql/zella_email_switch_on_cutoff.sql and sql/zella_email_emergency_ack.sql both replace
-- zella_claim_platform_emails, so each of them and each rollback takes the shared schema change lock before its version
-- check (CodeAnt P2 on #288)
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings is read on the voice path (zella_vapi_authenticate, zella_assistant_for_call, zella_call_config;
-- SCL-4, REL-3; the backend specialist on #288, as sql/zella_live_switches.sql does): every lock below waits at most 5
-- seconds; when the table is busy the file stops, changing nothing, and is run again when quiet. Its trigger is
-- replaced in place (create or replace trigger, no drop), so an open reader never makes it wait
set local lock_timeout = '5s';

do $$
declare d text;
begin
  if to_regprocedure('public.zella_claim_platform_emails(integer)') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_email_delivery.sql first';
  end if;
  d := pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure);
  if ('{"37785b054c46bffc72ff418e90846f39": "d8d56fab80f111a35e8df362c1535d74", "7d8b8b82c46c970be4c654fcb7903d3b": "560018e20d1f11729ecfd80217e098bc"}'::jsonb) ? md5(d) then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_email_switch_on_cutoff', 'public.zella_claim_platform_emails(integer)', d, md5(d)) on conflict (migration, signature) do nothing;
  elsif not exists (select 1 from jsonb_each_text('{"37785b054c46bffc72ff418e90846f39": "d8d56fab80f111a35e8df362c1535d74", "7d8b8b82c46c970be4c654fcb7903d3b": "560018e20d1f11729ecfd80217e098bc"}'::jsonb) b where b.value = md5(d)) then
    raise exception 'VERSION_MISMATCH: public.zella_claim_platform_emails(integer) is not a version this file was written for';
  end if;
  if to_regprocedure('public.zella_email_live_on_at_trg()') is not null then   -- nested: the definition is read only once it exists
    if md5(pg_get_functiondef(to_regprocedure('public.zella_email_live_on_at_trg()'))) <> '86b8aa537b466dc02cc50163d4d5c50f' then
      raise exception 'VERSION_MISMATCH: public.zella_email_live_on_at_trg() is not the version this file makes';
    end if;
  end if;
end $$;

-- 1. the moment email is switched on
create or replace function public.zella_email_live_on_at_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.key <> 'email_live' or new.value is distinct from 'true'::jsonb then return null; end if;
  if tg_op = 'UPDATE' and old.value is not distinct from 'true'::jsonb then return null; end if;   -- already on: the moment stays
  -- the clock, not now(): an email queued earlier in the same transaction has created_at = now(), and must come out
  -- before the moment (CodeAnt on #288; NN-3)
  insert into public.platform_settings (key, value, updated_at) values ('email_live_on_at', to_jsonb(clock_timestamp()), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return null;
end $$;
revoke all on function public.zella_email_live_on_at_trg() from public, anon, authenticated;
create or replace trigger zella_email_live_on_at after insert or update of value on public.platform_settings
  for each row when (new.key = 'email_live') execute function public.zella_email_live_on_at_trg();
-- installed while email is already on (CodeAnt P2s on #288; NN-3, P4): no trigger saw that switch, so the moment is seeded
-- as the later of the newest audited write that changed email_live's value and the row's updated_at, when such a write
-- is recorded; with none recorded, the install itself (updated_at alone may be stale; coordinator's ruling on #288),
-- read as clock_timestamp() here, after the schema change lock was taken: now() is the transaction's start, before the
-- lock wait, so an email queued during the wait would come out newer than the moment and be sent (CodeAnt on #288).
-- Each input only moves the cutoff later. Without a moment the claim
-- would skip the cutoff and send emails queued before the switch. Only when absent: a second run, or a moment the
-- trigger recorded, stays as it is
insert into public.platform_settings (key, value, updated_at)
select 'email_live_on_at',
       to_jsonb(coalesce((select greatest(max(l.created_at), s.updated_at) from public.audit_logs l
                           where l.entity_type = 'platform_settings' and l.new_data ->> 'name' = 'email_live'
                             and (l.action = 'privileged_insert'
                                  or (l.action = 'privileged_update' and coalesce(l.new_data -> 'changed_fields', '[]'::jsonb) ? 'value'))
                          having count(*) > 0),
                         clock_timestamp())),
       clock_timestamp()
  from public.platform_settings s where s.key = 'email_live' and s.value = 'true'::jsonb
on conflict (key) do nothing;

-- 2. the claim: as sql/zella_email_delivery.sql made it, and nothing queued before the switch-on is handed out
-- 2. the claim: two exact edits, nothing else in it changes
do $$
declare
  d text; n integer; e record; v_mine text; v_base text;
  sig constant text := 'public.zella_claim_platform_emails(integer)';
  bases constant jsonb := '{"37785b054c46bffc72ff418e90846f39": "d8d56fab80f111a35e8df362c1535d74", "7d8b8b82c46c970be4c654fcb7903d3b": "560018e20d1f11729ecfd80217e098bc"}';
begin
  d := pg_get_functiondef(sig::regprocedure);
  if exists (select 1 from jsonb_each_text(bases) b where b.value = md5(d)) then return; end if;   -- already this file's version
  v_mine := bases ->> md5(d);   -- checked above: a version this file was written for
  v_base := md5(d);
  for e in select * from (values
      ($a$declare v_live boolean := coalesce((select value::text = 'true' from public.platform_settings where key = 'email_live'), false);
$a$, $b$declare v_live boolean := coalesce((select value::text = 'true' from public.platform_settings where key = 'email_live'), false);
        -- the moment email was last switched on (zella_email_live_on_at_trg); null before this file or while never on
        v_on_at timestamptz := (select (value #>> '{}')::timestamptz from public.platform_settings where key = 'email_live_on_at' and jsonb_typeof(value) = 'string');
$b$),
      ($a$  return query
$a$, $b$  -- owner decision 4 Dec 2026 ("Don't send old ones"): an email queued before email was switched on, or at that very
  -- moment (in the switch-on's own transaction), is never sent; it finishes as a dry run with a plain reason, like the
  -- emails the claim finished while email was off
  if v_on_at is not null then
    update public.platform_emails set status = 'dry_run', last_error = 'Queued before email was switched on'
     where status = 'queued' and created_at <= v_on_at;
  end if;
  return query
$b$)) x(anchor, edit) loop
    n := (length(d) - length(replace(d, e.anchor, ''))) / length(e.anchor);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % has an anchor % times, expected once', sig, n; end if;
    d := replace(d, e.anchor, e.edit);
  end loop;
  -- on sql/zella_email_emergency_ack.sql's claim (D-110): like that file's own dry run step, the cutoff leaves queued an
  -- M6 whose call was acknowledged after its withdrawal step read it, so the next run withdraws it, never a dry run
  if v_base = '7d8b8b82c46c970be4c654fcb7903d3b' then
    n := (length(d) - length(replace(d, $a$     where status = 'queued' and created_at <= v_on_at;
$a$, ''))) / length($a$     where status = 'queued' and created_at <= v_on_at;
$a$);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % has the cutoff % times, expected once', sig, n; end if;
    d := replace(d, $a$     where status = 'queued' and created_at <= v_on_at;
$a$, $b$     where status = 'queued' and created_at <= v_on_at
       and not (code = 'M6' and exists (select 1 from public.calls c
                  where c.id::text = substring(dedupe_key from '^email:M6:([0-9a-f-]{36})') and c.business_id = platform_emails.business_id
                    and (c.escalation_acknowledged_at is not null or c.escalation_resolved_at is not null)));
$b$);
  end if;
  execute d;
  if md5(pg_get_functiondef(sig::regprocedure)) <> v_mine then
    raise exception 'VERSION_MISMATCH: % did not come out as this file''s version (%)', sig, md5(pg_get_functiondef(sig::regprocedure));
  end if;
end $$;
revoke all on function public.zella_claim_platform_emails(integer) from public, anon, authenticated;
grant execute on function public.zella_claim_platform_emails(integer) to service_role;

commit;
