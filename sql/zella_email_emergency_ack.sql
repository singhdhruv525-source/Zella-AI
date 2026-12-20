-- Zella Voice: M6, "An emergency call still needs a person", queued when an emergency call is still not acknowledged
-- 15 minutes after it was escalated (owner decision AP9; rules AI-6, COM-5, PRV-3, NN-3, AUT-3).
-- Purpose: the event exists on claude/aiphone-backend (sql/zella_emergency_ack.sql): zella_emergency_ack_check() writes
--   one emergency_ack_alerts row the first time an emergency call passes 15 minutes unacknowledged. This file adds the
--   email to that same transaction:
--   zella_email_emergency_ack_trg (after insert on emergency_ack_alerts): one M6 intent per call (key
--     email:M6:<call>), to the business's active owners (the on call person was already alerted by the source's own
--     zella_notify; on call staff have no account to email, see docs/BUSINESS_EMAILS.md). Facts: when the call came in
--     and how many minutes it has waited, on the business's own clock in American style with the zone named (AA21,
--     AA27). Never the caller's name, number or words (COM-5, PRV-3). The business is the one that owns the call row,
--     re-read from calls, never the one written on the alert (TEN-3); a mismatch queues nothing.
--   Later alerts for the same call (the source raises up to 4) update the row and queue nothing more.
--   zella_claim_platform_emails (replaced, archived first; owner decision AA34): just before the outbox hands emails to
--     the provider (or records them as a dry run), an M6 whose call was acknowledged or resolved meanwhile is withdrawn
--     (status suppressed, "withdrawn: the emergency call was acknowledged"), never sent late (NN-11). Only queued
--     rows: a row already sending may have reached the provider and keeps its key. The claim itself skips a queued M6
--     whose call is acknowledged by then, so an acknowledgement between the two steps is never missed. One more change
--     (owner, 15 Dec 2026, "don't send old ones"): an email still sending from an earlier live period, claimed before
--     email was last switched on, finishes as a dry run and is never handed over again. Everything else in the claim
--     is unchanged.
--   An email that can't be queued never fails the check: it raises a platform alert (zella_email_failed, AUT-4).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then sql/zella_emergency_ack.sql from
--   claude/aiphone-backend (e5720ad8; after sql/zella_platform_approvers.sql there). Absent or a different version:
--   VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. The trigger function is server only (revoked from public,
--   anon and authenticated) and runs as its definer inside the source's own server-only check.
-- Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; zella_claim_platform_emails the live version (archived) or this file's; the new function absent or this
--   file's. Safe to run twice (DB-2).
-- Verify: tests/waiting_emails/run.sh (M6 section).
-- Rollback: sql/rollback/zella_email_emergency_ack_rollback.sql (exact: the claim restored from the archive; queued
--   emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here: the platform outbox holds every
-- email while email_live is off (NN-3, ARC-8).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  needs constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": ["f9d61af903511d6b1ba281d578fde579", "sql/zella_email_must.sql"],
    "public.zella_email_people(uuid,text[],uuid)": ["f9585a8782e2d3c79a52c91cc8171369", "sql/zella_email_must.sql"],
    "public.zella_email_failed(uuid,text)": ["aaf2be8ae5ee650766ba380a3bfd5d1a", "sql/zella_email_must.sql"],
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": ["f0f484ff5d3feca4811281b9ac7a1171", "sql/zella_location_number_billing.sql"],
    "public.zella_emergency_ack_check()": ["b09662f7a71a06afa2b88006c8d01a46", "sql/zella_emergency_ack.sql (claude/aiphone-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_emergency_ack_trg()": "453765ff82231c52215401fa177a8520"
  }';
  claim constant text := 'public.zella_claim_platform_emails(integer)';
  claim_live constant text := 'f05db377b15f10778136364372000f61';
  claim_mine constant text := '58e2d6339135322afd05d1fd04d37f27';
begin
  if to_regprocedure(claim) is null then raise exception 'VERSION_MISMATCH: % is missing (sql/zella_email_delivery.sql)', claim; end if;
  if md5(pg_get_functiondef(claim::regprocedure)) = claim_live then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_email_emergency_ack', claim, pg_get_functiondef(claim::regprocedure), claim_live) on conflict (migration, signature) do nothing;
  elsif md5(pg_get_functiondef(claim::regprocedure)) <> claim_mine then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', claim;
  end if;
  if to_regclass('public.emergency_ack_alerts') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.emergency_ack_alerts') and objsubid = 0 and description like 'Zella Voice emergency calls alerted%') then
    raise exception 'VERSION_MISMATCH: emergency_ack_alerts is missing: apply sql/zella_emergency_ack.sql (claude/aiphone-backend) first';
  end if;
  for s in select jsonb_object_keys(needs) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) <> needs -> s ->> 0 then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against: apply % first', s, needs -> s ->> 1;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- M6: the first alert for an emergency call queues one email to the owners of the business that owns the call
create or replace function public.zella_email_emergency_ack_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare c record;
begin
  begin
    select x.id, x.business_id, x.escalated_at, x.escalation_reason into c from public.calls x where x.id = new.call_id;
    if c.id is null or c.business_id is distinct from new.business_id or c.escalation_reason is distinct from 'emergency' then return null; end if;
    perform public.zella_business_email(c.business_id, 'M6', c.id::text, jsonb_build_object(
      'cameIn', public.zella_business_time_text(c.business_id, c.escalated_at, true),
      'minutes', floor(extract(epoch from new.first_alerted_at - c.escalated_at) / 60)::int),
      public.zella_email_people(c.business_id, array['owner']));
  exception when others then perform public.zella_email_failed(new.business_id, 'M6');
  end;
  return null;
end $$;
revoke all on function public.zella_email_emergency_ack_trg() from public, anon, authenticated;

drop trigger if exists zella_email_emergency_ack on public.emergency_ack_alerts;
create trigger zella_email_emergency_ack after insert on public.emergency_ack_alerts for each row execute function public.zella_email_emergency_ack_trg();

-- AA34: the outbox claim withdraws an M6 whose call was acknowledged meanwhile (everything else as before)
create or replace function public.zella_claim_platform_emails(p_limit integer DEFAULT 20)
 RETURNS SETOF platform_emails
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_live boolean;
        -- the moment email was last switched on (zella_email_live_on_at_trg); null before this file or while never on
        v_on_at timestamptz;
        r record;
begin
  -- the switch's own lock, shared, before the switch and its cutoff are read: a switch change (zella_live_switches
  -- takes it exclusively) waits for this claim, and this read sees one that committed first (CodeAnt on #838)
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:email_live:', 0));
  -- and the switch's row, read with a share lock: a direct switch-off (the service role may write off straight to
  -- platform_settings, without the switch lock) waits for this claim, and one written first is seen here (CodeAnt on #839)
  select value::text = 'true' into v_live from public.platform_settings where key = 'email_live' for share;
  v_live := coalesce(v_live, false);
  v_on_at := (select (value #>> '{}')::timestamptz from public.platform_settings where key = 'email_live_on_at' and jsonb_typeof(value) = 'string');
  -- zella_email_delivery: members. An email for one person who is no longer an active member is cancelled.
  update public.platform_emails e set status = 'suppressed', last_error = 'no longer an active member of the business'
   where e.status in ('queued', 'sending') and e.user_id is not null
     and not exists (select 1 from public.business_members bm where bm.business_id = e.business_id and bm.user_id = e.user_id and bm.status = 'active');
  -- zella_email_emergency_ack (AA34): an M6 whose call was acknowledged or resolved since it was queued is withdrawn just
  -- before it could be sent (dry run included), never sent late (NN-11)
  update public.platform_emails e set status = 'suppressed', last_error = 'withdrawn: the emergency call was acknowledged'
   where e.status = 'queued' and e.code = 'M6'
     and exists (select 1 from public.calls c
                  where c.id::text = substring(e.dedupe_key from '^email:M6:([0-9a-f-]{36})') and c.business_id = e.business_id
                    and (c.escalation_acknowledged_at is not null or c.escalation_resolved_at is not null));
  -- held: a send that kept failing or never answered; a person decides
  for r in update public.platform_emails set status = 'held', last_error = coalesce(last_error, 'no answer from the provider')
            where status in ('queued', 'sending') and attempts >= 5 and next_attempt_at <= now()
            returning id, business_id, code, dedupe_key loop
    perform public.zella_platform_alert('platform_email_held', 'An email to a business is held', 'Email ' || r.code || ' was tried 5 times. Check it before sending it again.',
                                        'warning', r.business_id, 'platform_email_held:' || r.dedupe_key, jsonb_build_object('email_id', r.id));
  end loop;
  -- an acknowledgement committed after the withdrawal above is seen here too: that M6 stays queued and is withdrawn next run
  if not v_live then
    update public.platform_emails q set status = 'dry_run' where q.status = 'queued' and q.next_attempt_at <= now()
       and not (q.code = 'M6' and exists (select 1 from public.calls c
                  where c.id::text = substring(q.dedupe_key from '^email:M6:([0-9a-f-]{36})') and c.business_id = q.business_id
                    and (c.escalation_acknowledged_at is not null or c.escalation_resolved_at is not null)));
    return;
  end if;
  -- owner decision 4 Dec 2026 ("Don't send old ones"): an email queued before email was switched on is never sent; it
  -- finishes as a dry run with a plain reason, like the emails the claim finished while email was off. So does one still
  -- sending from an earlier live period (claimed before this switch on, never answered): owner, 15 Dec 2026
  if v_on_at is not null then
    update public.platform_emails set status = 'dry_run', last_error = 'Queued before email was switched on'
     where status = 'queued' and created_at < v_on_at;
    update public.platform_emails set status = 'dry_run', last_error = 'Sending was not confirmed before email was switched off'
     where status = 'sending' and claimed_at < v_on_at;
  end if;
  return query
    update public.platform_emails e set status = 'sending', attempts = e.attempts + 1, claimed_at = now(), claim_token = gen_random_uuid(),
           next_attempt_at = now() + interval '10 minutes'   -- not answered in 10 minutes: claimed again with the same key
     where e.id in (select q.id from public.platform_emails q
                     where q.status in ('queued', 'sending') and q.next_attempt_at <= now() and q.attempts < 5
                       and not (q.code = 'M6' and q.status = 'queued' and exists (select 1 from public.calls c
                                  where c.id::text = substring(q.dedupe_key from '^email:M6:([0-9a-f-]{36})') and c.business_id = q.business_id
                                    and (c.escalation_acknowledged_at is not null or c.escalation_resolved_at is not null)))
                     order by q.next_attempt_at limit least(greatest(coalesce(p_limit, 20), 1), 100)
                     for update skip locked)
    returning e.*;
end $function$;
revoke all on function public.zella_claim_platform_emails(integer) from public, anon, authenticated;
grant execute on function public.zella_claim_platform_emails(integer) to service_role;

commit;
