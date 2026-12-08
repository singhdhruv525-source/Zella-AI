-- Zella Voice: M8, "A move of {phone} was approved: it moves on {date}", queued for the losing business when the owner
-- or the partner approves a move of its number (owner decisions R4 and AA14; rules SEC-18, TEN-8, NN-3, AUT-3).
-- Purpose: the event exists on claude/aiphone-backend (sql/zella_number_moves.sql): zella_number_move_decide() moves a
--   number_moves row from prepared to approved and starts the 24 hour hold. This file adds the email to that same
--   transaction:
--   zella_email_number_move_trg (after update of status on number_moves): one M8 intent per approved move (key
--     email:M8:<move>), to the active owners of the losing business (from_business) only. Facts: the number (the
--     losing business's own), when the hold ends (it can't move before then), the consent as recorded and when, on
--     the business's own clock in American style with the zone named (AA21, AA27). Never the receiving business:
--     not its name, not its id (TEN-8). The consent note is words a Zella Voice admin typed; when it contains the
--     receiving business's name (a name under 3 characters as a whole word) the email is not queued and a platform
--     alert asks a person to handle it.
--   A rejected, cancelled or completed move queues nothing; the same approval again (the source refuses it) neither.
--   An email that can't be queued never fails the approval: it raises a platform alert (zella_email_failed, AUT-4).
-- Dependencies, in apply order: sql/zella_email_must.sql (this branch), then sql/zella_number_moves.sql from
--   claude/aiphone-backend (e5720ad8; after sql/zella_platform_approvers.sql). Absent or a different version:
--   VERSION_MISMATCH, nothing changes.
-- Who can do what after it: nothing new for signed in users. Only the owner or the partner can approve a move (the
--   source's rule, unchanged); the trigger function is server only.
-- Version guard (DB-3): the source function and the email call point must be the versions this file was written
--   against; the new function absent or this file's. Safe to run twice (DB-2) until sql/zella_business_number_moves.sql
--   (PR #275) is applied; after it this file refuses (VERSION_MISMATCH, nothing changes) and needs no re-run.
-- Verify: tests/waiting_emails/run.sh (M8 section).
-- Rollback: sql/rollback/zella_email_number_moves_rollback.sql (exact; queued emails are kept as the record).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here (email_live, NN-3).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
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
    "public.zella_location_phone_text(text)": ["11f559b73bea301b06671526107f802f", "sql/zella_location_emails.sql"],
    "public.zella_number_move_decide(uuid,uuid,boolean,text)": ["f0b58a53785cc40253ac91bd7f623bea", "sql/zella_number_moves.sql (claude/aiphone-backend)"]
  }';
  owned constant jsonb := '{
    "public.zella_email_number_move_trg()": "b44d9626b5121b205e43232d6f5b4a0a"
  }';
begin
  -- sql/zella_business_number_moves.sql (PR #275) changes this file's consent note check to its wider rule when this
  -- file is applied first; applied after it, this file would bring back the narrower check, so it refuses
  -- (CodeAnt on #275, TEN-8). Once that file has changed this file's function, a re-run of this file refuses too (the
  -- owned check below wants this file's version): this file needs no re-run then.
  if to_regprocedure('public.zella_number_move_note_names_receiver(text,uuid)') is not null
     and to_regprocedure('public.zella_email_number_move_trg()') is null then
    raise exception 'VERSION_MISMATCH: apply this file before sql/zella_business_number_moves.sql (its note rule replaces this one)';
  end if;
  if to_regclass('public.number_moves') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.number_moves') and objsubid = 0 and description like 'Zella Voice number moves%') then
    raise exception 'VERSION_MISMATCH: number_moves is missing: apply sql/zella_number_moves.sql (claude/aiphone-backend) first';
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

-- M8: an approved move queues one email to the owners of the losing business
create or replace function public.zella_email_number_move_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_to text; v_word text;
begin
  if new.status is distinct from 'approved' or old.status is distinct from 'prepared' then return null; end if;
  begin
    select lower(btrim(b.name)) into v_to from public.businesses b where b.id = new.to_business;
    -- the receiving business's name anywhere in the note; a name under 3 characters only as a whole word, so "AB" is
    -- caught in "Approved move to AB" but not in "about"; an empty name never matches
    v_word := btrim(regexp_replace(coalesce(v_to, ''), '[^[:alnum:]]+', ' ', 'g'));
    if coalesce(v_to, '') <> '' and strpos(lower(new.consent_note), v_to) > 0
       and (length(v_to) >= 3 or v_word = ''
            or strpos(' ' || btrim(regexp_replace(lower(new.consent_note), '[^[:alnum:]]+', ' ', 'g')) || ' ', ' ' || v_word || ' ') > 0) then
      perform public.zella_platform_alert('business_email_held', 'A number move email was not sent',
        'M8: the recorded consent names the receiving business, so the losing business was not emailed. Tell its owner in another way.',
        'warning', new.from_business, 'm8:' || new.id::text, jsonb_build_object('move', new.id));
      return null;
    end if;
    perform public.zella_business_email(new.from_business, 'M8', new.id::text, jsonb_build_object(
      'phone', public.zella_location_phone_text(new.e164),
      'moveAt', public.zella_business_time_text(new.from_business, new.hold_until, true),
      'consentBy', new.consent_note,
      'consentAt', public.zella_business_time_text(new.from_business, new.consent_at, true)),
      public.zella_email_people(new.from_business, array['owner']));
  exception when others then perform public.zella_email_failed(new.from_business, 'M8');
  end;
  return null;
end $$;
revoke all on function public.zella_email_number_move_trg() from public, anon, authenticated;

drop trigger if exists zella_email_number_move on public.number_moves;
create trigger zella_email_number_move after update of status on public.number_moves for each row execute function public.zella_email_number_move_trg();

commit;
