-- Zella Voice: the business stops a move of its own number (M8 "Stop the move", owner decision D-93, 4 Dec 2026; §27 "A
-- move of the business's own number"; rules TEN-3, TEN-8, TEN-9, SEC-17, SEC-18, DB-13, AA14).
-- Purpose: in sql/zella_number_moves.sql only Zella Voice (the person who prepared it, the owner or the partner) could
--   cancel a move; the business whose number it is had no way to see or stop it, although M8 tells it to. Now:
--   1. number_moves gets stopped_at and stopped_by (both empty unless the business stopped the move; a stopped move is
--      always cancelled: check number_moves_stopped).
--   2. zella_business_number_moves(p_business): every open move (prepared or approved) of this business's own numbers
--      (one per number at most, so none is cut off), for its active owners and admins (two step sign in once set up):
--      the number, the state, when the hold ends and whether it is still on by the server's clock (on_hold),
--      when consent was recorded and the consent note. Never the receiving business: not its name, not its id (TEN-8);
--      a consent note that names it is left out (null), with the M8 email's rule made wider ("&" as "and", case,
--      spacing and punctuation ignored).
--   3. zella_business_number_move_stop(p_move, p_reason): the business is the one the move takes the number FROM (read
--      from the move, never named by the caller, TEN-3); an active owner or admin of it; any time until Zella Voice
--      completes the move (prepared or approved, during or after the 24 hour hold; D-93). The move becomes cancelled
--      with stopped_at and stopped_by. Audited on both businesses (telephony.number_move_stopped): the losing business's
--      row names the person and the role; the receiving business's row names no person, business or reason (TEN-8). A
--      platform alert (number_move_stopped) asks Zella Voice to follow up. Stopping twice changes nothing
--      (changed false); a completed, rejected or cancelled move: NOT_STOPPABLE. An unknown move answers NOT_ALLOWED,
--      the same as another business's move, so the answer never tells whether a move exists (SEC-14).
--   4. zella_number_move_prepare: a new version that refuses consent not given after the number's last stop by its
--      business (CONSENT_BEFORE_STOP): the admin form records minutes, so the consent's minute must come after the
--      stop's own minute (D-234), and is not ahead of now (CONSENT_IN_FUTURE; elsewhere up to 5 minutes ahead is
--      still allowed); trying again needs the business's new consent (D-93). Its audit rows on the two businesses name no other business (TEN-8, SEC-14; tenant isolation
--      review, PR #275): the losing business's row keeps the consent note and the reason only when
--      zella_number_move_note_names_receiver clears them of the receiving business's name, the receiving business's
--      row keeps the reason only when it doesn't name the losing business, and the full record (both businesses, the
--      whole note and reason) is a platform audit row with no business_id. Nothing else changes.
-- Dependencies: sql/zella_number_moves.sql (built, not applied). Absent or a different version: VERSION_MISMATCH.
--   When sql/zella_email_number_moves.sql (M8) is applied, its trigger function's consent note check becomes the helper
--   below (CodeAnt on #275, TEN-8); apply that file first (applied after this one it refuses).
-- Who can do what after it: owners and admins of the business that holds the number see and stop its open moves;
--   managers, staff, viewers, the receiving business and everyone else get NOT_ALLOWED. Zella Voice's own rights are
--   unchanged.
-- Version guard (DB-3): zella_number_move_prepare is de7d699899131b925a2e059fb3d79085 (sql/zella_number_moves.sql) or
--   this file's 4d7f021fdbd1f47066300e8941098dfb; the new functions absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/business_number_moves/run.sh. Rollback: sql/rollback/zella_business_number_moves_rollback.sql (exact;
--   refused once a stop is recorded: stops are the business's record; roll forward).
-- Needs the owner's approval before production (NN-4). Nothing calls a provider; nothing is sent.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; v text;
begin
  if to_regclass('public.number_moves') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.number_moves') and objsubid = 0 and description like 'Zella Voice number moves%') then
    raise exception 'VERSION_MISMATCH: number_moves is missing: apply sql/zella_number_moves.sql first';
  end if;
  v := md5(pg_get_functiondef('public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)'::regprocedure));
  if v not in ('de7d699899131b925a2e059fb3d79085', '4d7f021fdbd1f47066300e8941098dfb') then
    raise exception 'VERSION_MISMATCH: public.zella_number_move_prepare is not a version this file was written for (%)', v;
  end if;
  for f in select * from (values
      ('public.zella_number_move_note_names_receiver(text,uuid)', '30123cb3387850102ea049224412fb17'),
      ('public.zella_business_number_moves(uuid)', '91dc7c28da10467d8925f7785054c317'),
      ('public.zella_business_number_move_stop(uuid,text)', 'f8b6547f36145bd37373088e20e4941c')) x(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

alter table public.number_moves add column if not exists stopped_at timestamptz;
alter table public.number_moves add column if not exists stopped_by uuid;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.number_moves'::regclass and conname = 'number_moves_stopped') then
    alter table public.number_moves add constraint number_moves_stopped
      check ((stopped_at is null and stopped_by is null) or (stopped_at is not null and stopped_by is not null and status = 'cancelled'));
  end if;
end $$;
comment on column public.number_moves.stopped_at is 'When the business whose number it is stopped this move (D-93); null unless it did';
comment on column public.number_moves.stopped_by is 'The owner or admin of that business who stopped it (D-93); null unless the business did';

-- the receiving business's name in a consent note (the M8 email's rule, sql/zella_email_number_moves.sql, made wider):
-- anywhere in the note as typed (a name of 3 characters or more), or as whole words once both are plain words: "&" read
-- as "and", case ignored, every run of other characters one space, so "A&B" is caught in "A and B agreed" and
-- "Birchwood Diner" in "BIRCHWOOD  DINER." (CodeAnt, PR #275). Its id as well, with or without dashes, in any case. A name under 3 characters only as a whole word, so "AB"
-- is caught in "Approved move to AB" but not in "about"; an empty name never matches
create or replace function public.zella_number_move_note_names_receiver(p_note text, p_to uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_to text; v_word text; v_note text := lower(coalesce(p_note, ''));
begin
  select lower(btrim(b.name)) into v_to from public.businesses b where b.id = p_to;
  v_word := btrim(regexp_replace(replace(coalesce(v_to, ''), '&', ' and '), '[^[:alnum:]]+', ' ', 'g'));
  -- the business's id too, with or without dashes, in any case (CodeAnt, PR #275; TEN-8)
  if p_to is not null and strpos(regexp_replace(v_note, '[^0-9a-f]', '', 'g'), replace(p_to::text, '-', '')) > 0 then return true; end if;
  return coalesce(v_to, '') <> '' and (
       ((length(v_to) >= 3 or v_word = '') and strpos(v_note, v_to) > 0)
    or (v_word <> '' and strpos(' ' || btrim(regexp_replace(replace(v_note, '&', ' and '), '[^[:alnum:]]+', ' ', 'g')) || ' ', ' ' || v_word || ' ') > 0));
end $$;

create or replace function public.zella_business_number_moves(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = auth.uid()
                                          and m.status = 'active' and m.role in ('owner', 'admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  -- every open move: one per number at most (MOVE_OPEN), so the list is bounded by the business's numbers; on_hold is
  -- the server's clock, never the device's
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'number', m.e164, 'status', m.status, 'hold_until', m.hold_until,
      'on_hold', m.status = 'approved' and m.hold_until is not null and m.hold_until > now(), 'consent_at', m.consent_at,
      'consent_note', case when public.zella_number_move_note_names_receiver(m.consent_note, m.to_business) then null else m.consent_note end,
      'created_at', m.created_at) order by m.created_at desc)
    from public.number_moves m where m.from_business = p_business and m.status in ('prepared', 'approved')), '[]'::jsonb);
end $$;

create or replace function public.zella_business_number_move_stop(p_move uuid, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); m public.number_moves; v_role text; v_reason text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  -- the business the number is moving FROM, read from the move (TEN-3); owners and admins (D-93, TEN-9). An unknown
  -- move answers NOT_ALLOWED too, so the answer never tells a caller whether a move exists (SEC-14); the row is locked
  -- only once the caller is allowed (from_business never changes)
  select b.role into v_role from public.number_moves x join public.business_members b on b.business_id = x.from_business
   where x.id = p_move and b.user_id = v_uid and b.status = 'active' and b.role in ('owner', 'admin')
   order by b.role = 'owner' desc limit 1;
  if v_role is null then raise exception 'NOT_ALLOWED'; end if;
  select * into m from public.number_moves where id = p_move for update;
  if m.status = 'cancelled' and m.stopped_at is not null then
    return jsonb_build_object('id', m.id, 'status', m.status, 'changed', false);
  end if;
  if m.status not in ('prepared', 'approved') then raise exception 'NOT_STOPPABLE'; end if;
  update public.number_moves set status = 'cancelled', hold_until = null, stopped_at = now(), stopped_by = v_uid,
         decided_by = coalesce(decided_by, v_uid), decided_at = coalesce(decided_at, now()),
         decision_reason = left('Stopped by the business' || coalesce(': ' || v_reason, ''), 300)
   where id = m.id returning * into m;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (m.from_business, v_uid, 'telephony.number_move_stopped', 'number_move', m.id, null,
          jsonb_build_object('number', '…' || right(m.e164, 4), 'by', v_role, 'reason', v_reason)),
         (m.to_business, null, 'telephony.number_move_stopped', 'number_move', m.id, null,
          jsonb_build_object('number', '…' || right(m.e164, 4), 'by', 'the business that holds the number'));
  perform public.zella_platform_alert('number_move_stopped', 'A business stopped a number move',
    'The business whose number it is stopped the move. Contact its owner before preparing it again: a new move needs its new consent.',
    'warning', m.from_business, 'number_move_stopped:' || m.id::text, jsonb_build_object('move', m.id));
  return jsonb_build_object('id', m.id, 'status', m.status, 'changed', true, 'stopped_at', m.stopped_at);
end $$;

revoke all on function public.zella_number_move_note_names_receiver(text, uuid) from public, anon, authenticated;

-- M8, the losing business's "move approved" email (sql/zella_email_number_moves.sql): its consent note check becomes
-- the helper above, so the email and the business page hide the same notes (CodeAnt on #275, TEN-8). Changed only
-- when that file is applied and its function is main's version (b44d9626); the version replaced is archived for the
-- rollback. Not applied yet: nothing here, and that file then refuses until it is rebuilt on this rule
-- (docs/admin/DEPLOY_ORDER.md).
do $do$
declare sig constant text := 'public.zella_email_number_move_trg()'; cur text;
begin
  if to_regprocedure(sig) is null then return; end if;
  cur := md5(pg_get_functiondef(sig::regprocedure));
  -- a re-run: the function is this file's, so its archived original must be the paired one, whole (its stored md5 and
  -- the md5 of its definition both sql/zella_email_number_moves.sql's b44d9626), or the rollback could not put it back
  if cur = '15bad7b4802312397485e53d1ae23b36' then
    if to_regclass('public.zella_function_archive') is null or not exists (select 1 from public.zella_function_archive
         where migration = 'zella_business_number_moves' and signature = sig and definition_md5 = 'b44d9626b5121b205e43232d6f5b4a0a'
           and md5(definition) = 'b44d9626b5121b205e43232d6f5b4a0a') then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its archived original (b44d9626) is missing or changed', sig;
    end if;
    return;
  end if;
  if cur <> 'b44d9626b5121b205e43232d6f5b4a0a' then
    raise exception 'VERSION_MISMATCH: % is not the version sql/zella_email_number_moves.sql makes (md5 %)', sig, cur;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_business_number_moves', sig, pg_get_functiondef(sig::regprocedure), cur) on conflict (migration, signature) do nothing;
  -- an archive row left from before is kept only when it is the same original, whole
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_business_number_moves' and signature = sig
                   and definition_md5 = cur and md5(definition) = cur) then
    raise exception 'VERSION_MISMATCH: the archive already holds a different version of %', sig;
  end if;
  execute $m8$create or replace function public.zella_email_number_move_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from 'approved' or old.status is distinct from 'prepared' then return null; end if;
  begin
    -- the receiving business named in the note, by the one rule the business page uses (zella_number_move_note_names_receiver:
    -- "&" as "and", spacing, case and punctuation ignored, its id too; CodeAnt on #275, TEN-8)
    if public.zella_number_move_note_names_receiver(new.consent_note, new.to_business) then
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
end $$;$m8$;
end $do$;
grant execute on function public.zella_number_move_note_names_receiver(text, uuid) to service_role;
revoke all on function public.zella_business_number_moves(uuid), public.zella_business_number_move_stop(uuid, text) from public, anon;
grant execute on function public.zella_business_number_moves(uuid), public.zella_business_number_move_stop(uuid, text) to authenticated, service_role;

create or replace function public.zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamptz, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n public.business_phone_numbers; t public.businesses; v_reason text; v_consent text := left(btrim(coalesce(p_consent_note, '')), 300); m public.number_moves;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if length(v_consent) < 3 or p_consent_at is null then raise exception 'CONSENT_REQUIRED'; end if;
  if p_consent_at > now() + interval '5 minutes' then raise exception 'CONSENT_IN_FUTURE'; end if;
  select * into n from public.business_phone_numbers where id = p_number for update;
  if n.id is null then raise exception 'NUMBER_NOT_FOUND'; end if;
  select * into t from public.businesses where id = p_to;
  if t.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if t.id = n.business_id then raise exception 'SAME_BUSINESS'; end if;
  if t.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  if exists (select 1 from public.number_moves where phone_number_id = n.id and status in ('prepared', 'approved')) then raise exception 'MOVE_OPEN'; end if;
  -- a move the business stopped needs its new consent, given after the stop (D-93, D-234): the admin form records
  -- consent to the minute, so only a minute after the stop's own minute counts (consent typed for the stop's minute
  -- may predate the stop)
  if exists (select 1 from public.number_moves s where s.phone_number_id = n.id and s.from_business = n.business_id
               and s.stopped_at is not null and date_trunc('minute', s.stopped_at) + interval '1 minute' > p_consent_at) then raise exception 'CONSENT_BEFORE_STOP'; end if;
  -- and a consent time ahead of now is refused once the business has stopped a move of this number: "the next minute"
  -- typed right after the stop would otherwise pass the check above with no new consent (backend review of #273)
  if p_consent_at > now() and exists (select 1 from public.number_moves s where s.phone_number_id = n.id and s.from_business = n.business_id
               and s.stopped_at is not null) then raise exception 'CONSENT_IN_FUTURE'; end if;
  if exists (select 1 from public.number_orders where e164 = n.e164 and status in ('requested', 'approved', 'placing', 'needs_check')) then raise exception 'ORDER_OPEN'; end if;
  insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by)
  values (n.id, n.e164, n.business_id, t.id, v_reason, v_consent, p_consent_at, p_actor) returning * into m;
  -- each business's row names no other business (TEN-8): every member, viewers too, can read it. The consent note and
  -- the reason go in only once the note check clears them of the other business's name; the full record is a platform
  -- audit row with no business, which no business member can read (audit_logs shows members only their business's rows)
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.from_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4),
      'consent', case when public.zella_number_move_note_names_receiver(v_consent, m.to_business) then null else v_consent end,
      'consent_at', p_consent_at,
      'reason', case when public.zella_number_move_note_names_receiver(v_reason, m.to_business) then null else v_reason end));
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.to_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4),
      'reason', case when public.zella_number_move_note_names_receiver(v_reason, m.from_business) then null else v_reason end));
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, null, null,
    jsonb_build_object('number', '…' || right(m.e164, 4), 'from_business', m.from_business, 'to_business', m.to_business,
      'consent', v_consent, 'consent_at', p_consent_at, 'reason', v_reason));
  return jsonb_build_object('id', m.id, 'status', m.status);
end $$;

commit;
