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
--      zella_live_switch_decide, or any other path). Set to true while already true: the moment stays.
--   2. zella_claim_platform_emails (sql/zella_email_delivery.sql, applied; replaced, archived first): as before, and,
--      while email_live is on, a row still queued that was created before email_live_on_at finishes as dry_run with
--      the reason "Queued before email was switched on" and is never handed out. Rows created after the moment are
--      claimed as before. Before this file, or while email was never switched on, nothing changes.
-- Who can do what after it: unchanged. The claim and the trigger are server only; signed in people can't write
--   platform_settings (row security) or call the claim.
-- Dependencies: sql/zella_email_delivery.sql (applied).
-- Version guard (DB-3): the claim must be the applied version or this file's; the trigger function absent or this file's.
-- Safe to run twice (DB-2). Verify: tests/email_system/switch_on.sh.
-- Rollback: sql/rollback/zella_email_switch_on_cutoff_rollback.sql (exact: the claim comes back from the archive, the
--   trigger, its function and the email_live_on_at setting go; rows already finished stay finished).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;

do $$
declare d text;
begin
  if to_regprocedure('public.zella_claim_platform_emails(integer)') is null or to_regclass('public.platform_settings') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_email_delivery.sql first';
  end if;
  d := pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure);
  if md5(d) = '37785b054c46bffc72ff418e90846f39' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_email_switch_on_cutoff', 'public.zella_claim_platform_emails(integer)', d, md5(d)) on conflict (migration, signature) do nothing;
  elsif md5(d) <> 'f05db377b15f10778136364372000f61' then
    raise exception 'VERSION_MISMATCH: public.zella_claim_platform_emails(integer) is not a version this file was written for';
  end if;
  if to_regprocedure('public.zella_email_live_on_at_trg()') is not null then   -- nested: the definition is read only once it exists
    if md5(pg_get_functiondef(to_regprocedure('public.zella_email_live_on_at_trg()'))) <> '573c960c2147879174eb95d73ea3e8d2' then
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
  insert into public.platform_settings (key, value, updated_at) values ('email_live_on_at', to_jsonb(now()), now())
  on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
  return null;
end $$;
revoke all on function public.zella_email_live_on_at_trg() from public, anon, authenticated;
drop trigger if exists zella_email_live_on_at on public.platform_settings;
create trigger zella_email_live_on_at after insert or update of value on public.platform_settings
  for each row when (new.key = 'email_live') execute function public.zella_email_live_on_at_trg();

-- 2. the claim: as sql/zella_email_delivery.sql made it, and nothing queued before the switch-on is handed out
create or replace function public.zella_claim_platform_emails(p_limit integer default 20)
returns setof public.platform_emails language plpgsql security definer set search_path = public as $$
declare v_live boolean := coalesce((select value::text = 'true' from public.platform_settings where key = 'email_live'), false);
        -- the moment email was last switched on (zella_email_live_on_at_trg); null before this file or while never on
        v_on_at timestamptz := (select (value #>> '{}')::timestamptz from public.platform_settings where key = 'email_live_on_at' and jsonb_typeof(value) = 'string');
        r record;
begin
  -- zella_email_delivery: members. An email for one person who is no longer an active member is cancelled.
  update public.platform_emails e set status = 'suppressed', last_error = 'no longer an active member of the business'
   where e.status in ('queued', 'sending') and e.user_id is not null
     and not exists (select 1 from public.business_members bm where bm.business_id = e.business_id and bm.user_id = e.user_id and bm.status = 'active');
  -- held: a send that kept failing or never answered; a person decides
  for r in update public.platform_emails set status = 'held', last_error = coalesce(last_error, 'no answer from the provider')
            where status in ('queued', 'sending') and attempts >= 5 and next_attempt_at <= now()
            returning id, business_id, code, dedupe_key loop
    perform public.zella_platform_alert('platform_email_held', 'An email to a business is held', 'Email ' || r.code || ' was tried 5 times. Check it before sending it again.',
                                        'warning', r.business_id, 'platform_email_held:' || r.dedupe_key, jsonb_build_object('email_id', r.id));
  end loop;
  if not v_live then
    update public.platform_emails set status = 'dry_run' where status = 'queued' and next_attempt_at <= now();
    return;
  end if;
  -- owner decision 4 Dec 2026 ("Don't send old ones"): an email queued before email was switched on is never sent; it
  -- finishes as a dry run with a plain reason, like the emails the claim finished while email was off
  if v_on_at is not null then
    update public.platform_emails set status = 'dry_run', last_error = 'Queued before email was switched on'
     where status = 'queued' and created_at < v_on_at;
  end if;
  return query
    update public.platform_emails e set status = 'sending', attempts = e.attempts + 1, claimed_at = now(), claim_token = gen_random_uuid(),
           next_attempt_at = now() + interval '10 minutes'   -- not answered in 10 minutes: claimed again with the same key
     where e.id in (select id from public.platform_emails
                     where status in ('queued', 'sending') and next_attempt_at <= now() and attempts < 5
                     order by next_attempt_at limit least(greatest(coalesce(p_limit, 20), 1), 100)
                     for update skip locked)
    returning e.*;
end $$;
revoke all on function public.zella_claim_platform_emails(integer) from public, anon, authenticated;
grant execute on function public.zella_claim_platform_emails(integer) to service_role;

commit;
