-- Zella Voice: the database enforces the fallback number (owner decisions D-126 and D-131 of 5 Dec 2026, option A, and
-- D-228 of 6 Dec 2026, option A, relayed by the main session; REQ-BIL-34; rules NN-6, ARC-2, ARC-7, P1).
-- Purpose: every live business has a valid fallback number, the number its callers are forwarded to when the AI
-- receptionist can't take a call (usage limits, a failed payment, D-76). Before this file only the edge function's
-- Finish setup checked it, and nothing stopped a later write from clearing it. Now, for every writer (the edge, admin
-- call routing, the setup sync, the server key), checked on write only:
--   1. the owner invitation (business_invitations, role owner) can't be sent while the business has no valid fallback
--      number (D-228, owner, 6 Dec 2026, option A): written as sent (Finish setup's claim, before the email), reopened
--      from sent for a resend (a send lease, before the email), or written or reactivated on a live business. The
--      wizard's draft (the Owner step saves it pending before Phone & integrations) is allowed during setup. Creation
--      can't finish without one;
--   2. a business can't become live (onboarding_status 'active', inserted or changed to it) without one, nor a live
--      business be restored (its suspension or cancellation lifted) without one (CodeAnt Majors on #681), except lifting
--      an account deletion's freeze in zella_business_deletion_cancel (replaced here: a transaction-local flag naming the
--      request it cancels; reviewer P1 ruling, 9 Dec 2026: it restores the state from before the freeze). The freeze is
--      recognised by its own marker, business_deletion_requests.froze_suspended_at (added here, set by the trigger
--      zella_deletion_freeze_mark), never by the suspension's words (reviewer P3). "Keep my account" never fails: over a
--      fallback clash saved before D-273 the business stays paused and the admins get a platform alert;
--   3. on a live business, the default receptionist's fallback number can be replaced by another valid number but never
--      cleared or made invalid, that receptionist's settings can't be deleted while it holds the number, and a first
--      settings row can't bring an invalid one;
--   4. on a live business, the default receptionist can't be switched, unset or deleted so that the default left has no
--      valid number (checked when the change commits, so swapping the default in two updates works; review of #681);
--   5. what makes the number valid can't change under a live business either (CodeAnt on #681): its forwarding line
--      (setup_data integrations.phone.forward_from) can't become its fallback number, and no business's active Zella
--      Voice number (business_phone_numbers, paused too, inserted, re-numbered or switched on) can be a live business's
--      fallback number; and a live business's default receptionist's settings can't be moved to another receptionist.
--   6. D-273 (owner, 9 Dec 2026, "Same number cant use"): on every receptionist of every business, in setup too, a
--      fallback number saved, changed or moved is never a Zella Voice number of any business, whatever that business's
--      state (suspended, canceled or frozen for deletion) or the number's (paused): refused FALLBACK_LOOPS. The guard and
--      zella_fallback_number read business_phone_numbers directly (zella_business_for_number skips those numbers).
-- The first five refuse with FALLBACK_NUMBER_REQUIRED. Every check takes a per business transaction lock first, and a per
-- number lock where a number is the input, so two writes that each pass alone (going live while the number is cleared
-- or registered as a Zella Voice number, a fallback set to a number being registered, settings moved onto a live
-- default receptionist while their number is registered) can't both commit: the second waits and checks what the first
-- committed. The order is always the business's lock, then the number's, then the number read again. A routing save that writes an empty fallback where none was saved is not a
-- change. "Valid" is the call gate's rule (sql/zella_call_limits.sql): the receptionist's
-- escalation_rules.fallback_number in E.164 (zella_strict_e164), never a Zella Voice number and never the business line
-- that forwards to Zella Voice (the call would loop). Existing rows are never checked: a live business that has no
-- number today keeps working and its other settings still save; there is no constraint that would fail on it.
-- DEPLOY_ORDER has the read only query that lists those businesses, run before the apply (with the owner's approval) so
-- each gets a number.
-- A business can't be inserted live: its receptionist (and so its number) is added after the business row, so a live
-- business is created in setup and then switched to live, which is checked (CodeAnt on #681).
--   zella_fallback_number(business, value)   the business's valid fallback number, or null (server only)
--   zella_fallback_number_guard()            trigger function for the six checks (five triggers)
--   zella_owner_invitation_give_back(id, lease, at)   gives Resend's claim back as sent at its old time, only while
--                                            the lease is the invitation's (server only; backend review of #681)
--   zella_deletion_freeze_mark()             trigger function: the deletion freeze's marker (froze_suspended_at)
-- Who can do what after it: no grant changes; the new functions are server only (SEC-7).
-- Dependencies: sql/zella_call_limits.sql (applied: zella_strict_e164) and sql/zella_account_deletion.sql (applied).
-- Version guard (DB-3): the functions, the six triggers and the froze_suspended_at column absent or exactly this file's
-- version, otherwise VERSION_MISMATCH and nothing changes. Replaced: zella_business_deletion_cancel only (production's
-- version or this file's). Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/fallback_number_required/run.sh. Rollback: sql/rollback/zella_fallback_number_required_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_fallback_number(uuid,text)": "2a6a5a660dde0e3347a6be53efd3ce16",
    "public.zella_fallback_number_guard()": "b4b7d2661ee45d0aa7f9adc4793f3ea2",
    "public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)": "5ef531c015fbe104674062ed1e430f1d",
    "public.zella_deletion_freeze_mark()": "29e76000605aace39df40a44e1a004e3"
  }';
begin
  if to_regprocedure('public.zella_strict_e164(text)') is null or to_regprocedure('public.zella_business_for_number(text,text,uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_call_limits.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- the number a value would forward to, by the call gate's rule (ARC-7), or null
create or replace function public.zella_fallback_number(p_business uuid, p_raw text default null) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_raw text := p_raw; v_number text;
begin
  if p_raw is null then
    select cfg.escalation_rules ->> 'fallback_number' into v_raw
      from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
     where ag.business_id = p_business and ag.is_default limit 1;
  end if;
  v_number := public.zella_strict_e164(v_raw);
  -- D-273 (owner, 9 Dec 2026, "Same number cant use"): any business's Zella Voice number, whatever the business's state
  -- (suspended or frozen for deletion too) or the number's (paused too), read here directly: the call gate's
  -- zella_business_for_number skips suspended and cancelled businesses and paused numbers
  if v_number is not null and (exists (select 1 from public.business_phone_numbers n
                                        where n.e164 = v_number or public.zella_strict_e164(n.e164) = v_number)
      or exists (select 1 from public.businesses b where b.id = p_business
                  and public.zella_strict_e164(b.setup_data #>> '{integrations,phone,forward_from}') = v_number)) then
    return null;
  end if;
  return v_number;
end $$;
revoke all on function public.zella_fallback_number(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_fallback_number(uuid, text) to service_role;

create or replace function public.zella_fallback_number_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_business uuid; v_default boolean; v_number text; v_new text; v_moved boolean; v_giveback boolean := false;
begin
  -- every check takes a per business lock first (and, where a number is the input, a per number lock), so two writes
  -- that each pass alone can't both commit: the second waits and then checks what the first committed (CodeAnt on #681)
  if tg_table_name = 'business_invitations' then
    -- D-228 (owner, 6 Dec 2026, option A): checked when the owner invitation is about to reach the owner, never on the
    -- wizard's draft (the Owner step saves a pending owner invitation before Phone & integrations): written as sent
    -- (Finish setup's claim, before the email); reopened from sent with a send lease (Resend, before the email; a claim
    -- given back keeps its old time and isn't checked); or written or reactivated, pending or sent, on a live business.
    -- An invitation moved to another business is checked as if written there (CodeAnt on #681): the destination is the
    -- business it reaches.
    v_moved := tg_op = 'INSERT' or old.business_id is distinct from new.business_id;
    -- Resend's claim given back (backend review of #681): an invitation that was sent, reopened by Resend (pending, with a
    -- send lease) and not emailed goes back to sent at its old time. Only through zella_owner_invitation_give_back,
    -- which marks this one row for this one statement, and only when nothing about the send changes: it emails nothing.
    -- Only an invitation that really went out before (invited_at and the owner's account set; tenant review of #681), so
    -- a never-sent one can't become sent this way. The marker is a setting: a direct SQL session (a database role, never
    -- the app's API) could set it, and then still only gives an already sent invitation, under an open lease, its sent
    -- status back without emailing anyone; it never lets a first send or any other write past the check
    v_giveback := tg_op = 'UPDATE' and not v_moved and old.role = 'owner' and new.role = 'owner'
      and old.invited_at is not null and old.auth_user_id is not null
      and old.status = 'pending' and new.status = 'sent' and old.updated_at > now() and new.updated_at < old.updated_at
      and new.invited_at is not distinct from old.invited_at and new.auth_user_id is not distinct from old.auth_user_id
      and new.expires_at is not distinct from old.expires_at
      and coalesce(current_setting('zella.owner_invitation_give_back', true), '') = new.id::text;
    if new.role = 'owner' and not v_giveback and (
         (new.status = 'sent' and (v_moved or old.status is distinct from 'sent' or old.role is distinct from 'owner'))
      or (tg_op = 'UPDATE' and old.status = 'sent' and new.status = 'pending' and new.updated_at > now())
      or (new.status in ('pending', 'sent')
          and (v_moved or old.status not in ('pending', 'sent') or old.role is distinct from 'owner')
          and exists (select 1 from public.businesses b where b.id = new.business_id and b.onboarding_status = 'active'))) then
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || new.business_id, 0));
      -- the number's lock too, then read again (CodeAnt on #681): a registration of that number as an active Zella Voice
      -- number, which takes the same lock, is waited for and seen, so the invitation never passes on a number that the
      -- registration makes invalid before it commits
      v_number := public.zella_fallback_number(new.business_id);
      if v_number is not null then
        perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_number, 0));
        v_number := public.zella_fallback_number(new.business_id);
      end if;
      if v_number is null then
        raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'Save a valid fallback number before the owner invitation is sent.';
      end if;
    end if;
    return new;
  end if;
  if tg_table_name = 'business_phone_numbers' then
    -- a Zella Voice number never doubles as a live business's fallback number (the call gate would refuse it): paused
    -- too (D-273: a paused number is still a Zella Voice number), checked when a number is added, re-numbered or
    -- switched on (pausing one never is)
    v_new := public.zella_strict_e164(new.e164);
    if v_new is not null and (tg_op = 'INSERT' or new.e164 is distinct from old.e164
                              or (new.status = 'active' and old.status is distinct from 'active')) then
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0));
      if exists (select 1 from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                   join public.businesses b on b.id = ag.business_id
                  where ag.is_default and b.onboarding_status = 'active'
                    and public.zella_strict_e164(cfg.escalation_rules ->> 'fallback_number') = v_new) then
        raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'This number is a live business''s fallback number.';
      end if;
    end if;
    return new;
  end if;
  if tg_table_name = 'ai_agents' then
    -- checked when the change commits (two updates usually swap the default): a live business whose default
    -- receptionist changed must still have a valid number; status alone doesn't move it (the call gate reads the default)
    if coalesce(old.is_default, false) or coalesce(new.is_default, false) then
      for v_business in select distinct b from unnest(array[old.business_id, new.business_id]) b where b is not null order by 1 loop
        perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0));
        if exists (select 1 from public.businesses x where x.id = v_business and x.onboarding_status = 'active') then
          -- the new default's number is locked and read again, so a Zella Voice number being registered with it
          -- meanwhile is waited for and seen (CodeAnt on #681)
          v_number := public.zella_fallback_number(v_business);
          if v_number is not null then
            perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_number, 0));
            v_number := public.zella_fallback_number(v_business);
          end if;
          if v_number is null then
            raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s default receptionist must have a valid fallback number.';
          end if;
        end if;
      end loop;
    end if;
    return null;
  end if;
  if tg_table_name = 'businesses' then
    if tg_op = 'UPDATE' then perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || new.id, 0)); end if;
    -- the number by the saved receptionist, and the forwarding line this write leaves (a changed line can make it loop).
    -- Going live also holds that number's lock and reads it again, so a Zella Voice number being registered with the same
    -- number meanwhile is waited for and seen (CodeAnt on #681)
    v_number := case when tg_op = 'UPDATE' then public.zella_fallback_number(new.id) end;
    -- a live business restored (no longer suspended or cancelled) goes live again, so it needs a valid fallback number
    -- as going live does (CodeAnt Majors on #681): a legacy one without one is refused, never resumed unforwardable
    if v_number is not null and new.onboarding_status = 'active'
       and (old.onboarding_status is distinct from 'active'
            or ((old.suspended_at is not null or old.cancelled_at is not null) and new.suspended_at is null and new.cancelled_at is null)) then
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_number, 0));
      v_number := public.zella_fallback_number(new.id);
    end if;
    if v_number is not null and public.zella_strict_e164(new.setup_data #>> '{integrations,phone,forward_from}') = v_number then
      v_number := null;
    end if;
    if new.onboarding_status = 'active' and (tg_op = 'INSERT' or old.onboarding_status is distinct from 'active')
       and v_number is null then
      raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A business goes live only with a valid fallback number.';
    end if;
    -- except lifting an account deletion's freeze (reviewer P1 on #681, ruling 9 Dec 2026: it restores the exact state from
    -- before the freeze, no worse): only inside zella_business_deletion_cancel, whose transaction-local flag names the
    -- request this very transaction cancelled (cancelled_at = now()), only the suspension that freeze set, never a
    -- cancellation. A flag set by hand names no request cancelled in this transaction, so it lifts nothing
    if tg_op = 'UPDATE' and new.onboarding_status = 'active' and old.onboarding_status = 'active'
       and (old.suspended_at is not null or old.cancelled_at is not null) and new.suspended_at is null and new.cancelled_at is null
       and v_number is null
       and not (old.cancelled_at is null
                and coalesce(current_setting('zella.deletion_cancel', true), '') <> ''
                and exists (select 1 from public.business_deletion_requests d
                             where d.id::text = current_setting('zella.deletion_cancel', true) and d.business_id = new.id
                               and d.status = 'cancelled' and d.cancelled_at = now() and d.froze_business
                               -- the freeze by its own marker (reviewer P3 on #681), never the suspension's words
                               and d.froze_suspended_at is not null and old.suspended_at = d.froze_suspended_at)) then
      raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business is restored only with a valid fallback number.';
    end if;
    -- a live business's forwarding line can't become its fallback number (only a change that breaks a valid number)
    if tg_op = 'UPDATE' and new.onboarding_status = 'active' and old.onboarding_status = 'active' and v_number is null
       and (new.setup_data #>> '{integrations,phone,forward_from}') is distinct from (old.setup_data #>> '{integrations,phone,forward_from}')
       and public.zella_fallback_number(new.id) is not null then
      raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s forwarding line can''t be its fallback number.';
    end if;
    -- restored (no longer suspended or cancelled; CodeAnt nitpick on #681): the call gate sees this business's active
    -- numbers again, so none may be a live business's fallback number, which was valid while this one was suspended or
    -- cancelled. Each number's lock is taken and the fallbacks read again, as a registration does
    if tg_op = 'UPDATE' and (old.suspended_at is not null or old.cancelled_at is not null)
       and new.suspended_at is null and new.cancelled_at is null then
      for v_new in select distinct public.zella_strict_e164(n.e164) from public.business_phone_numbers n
                    where n.business_id = new.id and n.status = 'active' and public.zella_strict_e164(n.e164) is not null order by 1 loop
        perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0));
        if exists (select 1 from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                     join public.businesses b on b.id = ag.business_id
                    where ag.is_default and b.onboarding_status = 'active' and b.id <> new.id
                      and public.zella_strict_e164(cfg.escalation_rules ->> 'fallback_number') = v_new) then
          raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'One of this business''s numbers is a live business''s fallback number.';
        end if;
      end loop;
    end if;
    return new;
  end if;
  -- D-273 (owner, 9 Dec 2026, "Same number cant use"): on every receptionist of every business (in setup too), a
  -- fallback number saved, changed or moved with its settings is never a Zella Voice number, of any business in any
  -- state, paused numbers too (read directly, as zella_fallback_number does). One saved before the ruling and left
  -- unchanged never blocks other edits. The business's lock, then the number's, as everywhere here
  if tg_op <> 'DELETE' then
    v_new := public.zella_strict_e164(new.escalation_rules ->> 'fallback_number');
    if v_new is not null and (tg_op = 'INSERT' or new.agent_id is distinct from old.agent_id
                              or v_new is distinct from public.zella_strict_e164(old.escalation_rules ->> 'fallback_number')) then
      select ag.business_id into v_business from public.ai_agents ag where ag.id = new.agent_id;
      if v_business is not null then perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0)); end if;
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0));
      if exists (select 1 from public.business_phone_numbers n where n.e164 = v_new or public.zella_strict_e164(n.e164) = v_new) then
        raise exception 'FALLBACK_LOOPS' using detail = 'That number is a Zella Voice number, so calls sent there would come straight back. Use a phone a person answers.';
      end if;
    end if;
  end if;
  -- ai_agent_configs: only the default receptionist of a live business. Settings moved to another receptionist
  -- (agent_id changed) count as removed from the old one and saved on the new one (CodeAnt on #681)
  -- A first settings row (INSERT; CodeAnt on #681, adc4005b): as an update from no number, a number it brings must be
  -- valid; one without a number (its other settings) is saved, as a missing number never blocks other edits
  if tg_op = 'INSERT' then
    select ag.business_id, ag.is_default into v_business, v_default from public.ai_agents ag where ag.id = new.agent_id;
    if not coalesce(v_default, false) or coalesce(new.escalation_rules ->> 'fallback_number', '') = '' then return new; end if;
    perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0));
    if exists (select 1 from public.businesses b where b.id = v_business and b.onboarding_status = 'active') then
      v_new := public.zella_strict_e164(new.escalation_rules ->> 'fallback_number');
      if v_new is not null then perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0)); end if;
      if public.zella_fallback_number(v_business, new.escalation_rules ->> 'fallback_number') is null then
        raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s fallback number must be valid.';
      end if;
    end if;
    return new;
  end if;
  if tg_op = 'UPDATE' and new.agent_id is distinct from old.agent_id then
    select ag.business_id, ag.is_default into v_business, v_default from public.ai_agents ag where ag.id = new.agent_id;
    if coalesce(v_default, false) then
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0));
      if exists (select 1 from public.businesses b where b.id = v_business and b.onboarding_status = 'active') then
        -- the number's lock too, after the business's, then read again (CodeAnt on #681): a registration of that number
        -- as an active Zella Voice number, which takes the same lock, is waited for and seen
        v_new := public.zella_strict_e164(new.escalation_rules ->> 'fallback_number');
        if v_new is not null then perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0)); end if;
        if public.zella_fallback_number(v_business, coalesce(new.escalation_rules ->> 'fallback_number', '')) is null then
          raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s default receptionist must have a valid fallback number.';
        end if;
      end if;
    end if;
    select ag.business_id, ag.is_default into v_business, v_default from public.ai_agents ag where ag.id = old.agent_id;
    if coalesce(v_default, false) then
      perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0));
      if exists (select 1 from public.businesses b where b.id = v_business and b.onboarding_status = 'active')
         and public.zella_fallback_number(v_business, coalesce(old.escalation_rules ->> 'fallback_number', '')) is not null then
        raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s receptionist settings keep its fallback number.';
      end if;
    end if;
    return new;
  end if;
  select ag.business_id, ag.is_default into v_business, v_default from public.ai_agents ag where ag.id = old.agent_id;
  if not coalesce(v_default, false) then return coalesce(new, old); end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_fallback:' || v_business, 0));
  if not exists (select 1 from public.businesses b where b.id = v_business and b.onboarding_status = 'active') then
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then
    if public.zella_fallback_number(v_business, coalesce(old.escalation_rules ->> 'fallback_number', '')) is not null then
      raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s receptionist settings keep its fallback number.';
    end if;
    return old;
  end if;
  -- a changed number must be valid; an unchanged one (even a missing one today, saved again as empty) never blocks
  -- other edits
  if coalesce(new.escalation_rules ->> 'fallback_number', '') is distinct from coalesce(old.escalation_rules ->> 'fallback_number', '') then
    v_new := public.zella_strict_e164(new.escalation_rules ->> 'fallback_number');
    if v_new is not null then perform pg_advisory_xact_lock(hashtextextended('zella_fallback_number:' || v_new, 0)); end if;
    if public.zella_fallback_number(v_business, coalesce(new.escalation_rules ->> 'fallback_number', '')) is null then
      raise exception 'FALLBACK_NUMBER_REQUIRED' using detail = 'A live business''s fallback number can be replaced, never cleared.';
    end if;
  end if;
  return new;
end $$;
revoke all on function public.zella_fallback_number_guard() from public, anon, authenticated, service_role;

-- Resend's claim given back as sent (backend review of #681): server only. Restores the invitation Resend reopened
-- (pending, with the send lease p_lease) to sent at p_updated_at, its time before the claim, only while that lease is
-- still the invitation's; the marker the guard reads covers this one row for this one statement and is cleared at once.
-- True when it was given back; false when the lease isn't the invitation's any more (another request, or a cancel).
create or replace function public.zella_owner_invitation_give_back(p_invitation uuid, p_lease timestamptz, p_updated_at timestamptz)
returns boolean language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if p_updated_at is null or p_lease is null or p_updated_at >= p_lease then raise exception 'BAD_GIVE_BACK'; end if;
  perform set_config('zella.owner_invitation_give_back', p_invitation::text, true);
  update public.business_invitations set status = 'sent', updated_at = p_updated_at
   where id = p_invitation and role = 'owner' and status = 'pending' and updated_at = p_lease
     and invited_at is not null and auth_user_id is not null;   -- only one that really went out before
  get diagnostics n = row_count;
  perform set_config('zella.owner_invitation_give_back', '', true);
  return n > 0;
end $$;
revoke all on function public.zella_owner_invitation_give_back(uuid, timestamptz, timestamptz) from public, anon, authenticated;
grant execute on function public.zella_owner_invitation_give_back(uuid, timestamptz, timestamptz) to service_role;

-- The deletion freeze's own marker (reviewer P3 on #681): business_deletion_requests.froze_suspended_at, the exact
-- suspended_at the freeze set, so the freeze is recognised by it and never by the suspension's words (an admin's own
-- suspension may carry the same text). Written only by zella_deletion_freeze_mark, when froze_business turns on (the
-- confirm sets suspended_at, then froze_business, in one transaction), set once and never changed after; cleared with it.
-- Requests frozen before this file get it once, below, from their business's suspension as it is now, only while that
-- suspension still carries the freeze's note (the one time the words are read). The column absent, or exactly this
-- type, otherwise VERSION_MISMATCH; the function and trigger absent or exactly this file's (pinned above and below)
do $$ begin
  if to_regclass('public.business_deletion_requests') is null then
    raise exception 'VERSION_MISMATCH: business_deletion_requests is missing (sql/zella_account_deletion.sql)';
  end if;
  if exists (select 1 from pg_attribute where attrelid = 'public.business_deletion_requests'::regclass and attname = 'froze_suspended_at'
               and not attisdropped and (format_type(atttypid, atttypmod) <> 'timestamp with time zone' or attnotnull or atthasdef)) then
    raise exception 'VERSION_MISMATCH: business_deletion_requests.froze_suspended_at exists and is not this file''s column';
  end if;
  if exists (select 1 from pg_trigger g where g.tgrelid = 'public.business_deletion_requests'::regclass and g.tgname = 'zella_deletion_freeze_mark'
               and (md5(pg_get_triggerdef(g.oid)) <> '570dfbd1409ad09e74f79227fc85a354' or g.tgenabled <> 'O')) then
    raise exception 'VERSION_MISMATCH: the zella_deletion_freeze_mark trigger exists and is not this file''s';
  end if;
end $$;
alter table public.business_deletion_requests add column if not exists froze_suspended_at timestamptz;
comment on column public.business_deletion_requests.froze_suspended_at is
  'The suspended_at the deletion freeze set (froze_business): how Keep my account recognises its own freeze';
create or replace function public.zella_deletion_freeze_mark() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not new.froze_business then
    new.froze_suspended_at := null;
  elsif tg_op = 'INSERT' or not old.froze_business then
    select b.suspended_at into new.froze_suspended_at from public.businesses b where b.id = new.business_id;
  else
    new.froze_suspended_at := coalesce(old.froze_suspended_at, new.froze_suspended_at);   -- set once, never changed after
  end if;
  return new;
end $$;
revoke all on function public.zella_deletion_freeze_mark() from public, anon, authenticated, service_role;
update public.business_deletion_requests r set froze_suspended_at = b.suspended_at
  from public.businesses b
 where b.id = r.business_id and r.froze_business and r.froze_suspended_at is null and r.status in ('requested', 'confirmed', 'blocked')
   and b.suspended_at is not null and b.suspension_reason = public.zella_business_deletion_freeze_note();
create or replace trigger zella_deletion_freeze_mark before insert or update of froze_business, froze_suspended_at on public.business_deletion_requests
  for each row execute function public.zella_deletion_freeze_mark();

-- the five triggers: absent, or exactly this file's (CodeAnt on #681): a trigger of the same name that was changed
-- since (another event set or function) is never replaced silently
do $$
declare t record;
  trg constant jsonb := '{
    "business_invitations": "321f413387152192cd748d2f9d229d23",
    "businesses": "512d54e54907b5e2a1033efa320f5e3d",
    "business_phone_numbers": "2ab1ea446c19aa7d9df81b426502ee67",
    "ai_agents": "255b4be89e7cf83f50ad24e3a40b3eb8",
    "ai_agent_configs": "6a670d1dc02700c4da30cfce0d61629e"
  }';
begin
  for t in select key as tbl, value #>> '{}' as want from jsonb_each(trg) loop
    if exists (select 1 from pg_trigger g where g.tgrelid = to_regclass('public.' || t.tbl) and g.tgname = 'zella_fallback_number_guard'
                 and (md5(pg_get_triggerdef(g.oid)) <> t.want or g.tgenabled <> 'O')) then
      -- tgenabled too: pg_get_triggerdef doesn't show a trigger disabled, replica only or always (CodeAnt round 3)
      raise exception 'VERSION_MISMATCH: the zella_fallback_number_guard trigger on public.% exists and is not this file''s', t.tbl;
    end if;
  end loop;
end $$;

-- AI-12: business_phone_numbers and ai_agent_configs (and the other three) are read on the call path, so the trigger DDL
-- never queues behind a long transaction: it waits at most 2 seconds for each table's lock, then the file stops and
-- nothing changes (run it again). CREATE OR REPLACE where PostgreSQL allows it; a constraint trigger can't be replaced
-- (ai_agents', last)
set local lock_timeout = '2s';
create or replace trigger zella_fallback_number_guard before insert or update of status, role, business_id on public.business_invitations
  for each row execute function public.zella_fallback_number_guard();
create or replace trigger zella_fallback_number_guard before insert or update of onboarding_status, setup_data, suspended_at, cancelled_at on public.businesses
  for each row execute function public.zella_fallback_number_guard();
create or replace trigger zella_fallback_number_guard before insert or update of e164, status on public.business_phone_numbers
  for each row execute function public.zella_fallback_number_guard();
create or replace trigger zella_fallback_number_guard before insert or update of escalation_rules, agent_id or delete on public.ai_agent_configs
  for each row execute function public.zella_fallback_number_guard();
-- last (backend review of #681): a constraint trigger can't be replaced, so it is dropped and made again, which takes
-- ai_agents' exclusive lock; done after every other table's lock is held, it holds that lock only for this moment
drop trigger if exists zella_fallback_number_guard on public.ai_agents;
create constraint trigger zella_fallback_number_guard after insert or update of is_default, business_id or delete on public.ai_agents
  deferrable initially deferred for each row execute function public.zella_fallback_number_guard();
-- zella_business_deletion_cancel (sql/zella_account_deletion.sql, applied; reviewer P1 on #681, D-273): "Keep my
-- account" never fails. It lifts the freeze by its marker (only the suspension the freeze set), with the transaction-
-- local flag the fallback number guard lets through (it restores the state from before the freeze). When the lift would
-- make another live business's fallback number ring back into Zella Voice (a clash saved before D-273), the request is
-- still cancelled, the business stays paused, and a platform alert tells the admins; kept_paused says so.
-- Production's version (f3e11179817eb9477d4dabcee45c3344) or this file's, otherwise VERSION_MISMATCH.
do $zdo$
declare v text;
begin
  if to_regprocedure('public.zella_business_deletion_cancel(uuid)') is null or to_regprocedure('public.zella_business_deletion_freeze_note()') is null then
    raise exception 'VERSION_MISMATCH: zella_business_deletion_cancel or its freeze note is missing (sql/zella_account_deletion.sql)';
  end if;
  v := md5(pg_get_functiondef('public.zella_business_deletion_cancel(uuid)'::regprocedure));
  if v not in ('f3e11179817eb9477d4dabcee45c3344', 'fc7ae93611f6542d32e6e16162c25062') then
    raise exception 'VERSION_MISMATCH: zella_business_deletion_cancel is not a version this file was written for (%)', v;
  end if;
end $zdo$;
create or replace function public.zella_business_deletion_cancel(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.business_deletion_requests; v_kept_paused boolean := false;
begin
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner']) or public.zella_admin_can('businesses.manage')) then raise exception 'NOT_ALLOWED'; end if;
  update public.business_deletion_requests set status = 'cancelled', cancelled_by = auth.uid(), cancelled_at = now()
   where business_id = p_business_id and status in ('requested', 'confirmed', 'blocked') returning * into r;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- lift only the freeze this flow put on, by its marker (an admin's own suspension stays, whatever its words)
  if r.froze_business and r.froze_suspended_at is not null then
    -- the fallback number guard lets exactly this lift through (sql/zella_fallback_number_required.sql, reviewer P1 on
    -- #681): it restores the state from before the freeze. The flag names this request, only for this statement
    perform set_config('zella.deletion_cancel', r.id::text, true);
    begin
      update public.businesses set suspended_at = null, suspension_reason = null, updated_at = now()
       where id = p_business_id and suspended_at = r.froze_suspended_at;
    exception when raise_exception then
      -- D-273: one of its Zella Voice numbers is another live business's fallback number (saved before the ruling);
      -- the account is kept, the business stays paused, and the admins are told
      if sqlerrm <> 'FALLBACK_NUMBER_REQUIRED' then raise; end if;
      v_kept_paused := true;
    end;
    perform set_config('zella.deletion_cancel', '', true);
    if v_kept_paused then
      perform public.zella_platform_alert('business_deletion_kept_paused', 'A kept account is still paused',
        r.business_name || ': the owner kept the account, but it stays paused because one of its Zella Voice numbers is another business''s fallback number. Change that business''s fallback number, then reactivate this one.',
        'warning', p_business_id, r.id::text);
    end if;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id) values (p_business_id, auth.uid(), 'business.deletion_cancelled', 'business_deletion_request', r.id);
  perform public.zella_resolve_platform_alerts('business_deletion_requested', p_business_id, null, 'Cancelled');
  return jsonb_build_object('id', r.id, 'status', r.status, 'kept_paused', v_kept_paused);
end $function$;
do $zdo$ begin
  if md5(pg_get_functiondef('public.zella_business_deletion_cancel(uuid)'::regprocedure)) <> 'fc7ae93611f6542d32e6e16162c25062' then
    raise exception 'VERSION_MISMATCH: the stored zella_business_deletion_cancel differs after the change';
  end if;
end $zdo$;

commit;
