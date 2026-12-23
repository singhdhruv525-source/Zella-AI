-- Zella Voice: the failed payment stop: nothing customer-facing goes out while a business is stopped (owner decision
-- D-209 (d), 5 Dec 2026; D-123, D-125, D-132; rules NN-8, NN-11, AUT-4, ARC-4, TEN-3, DB-3).
-- Purpose: while a business is stopped for a failed plan payment (zella_payment_stop) and payment_stop_live is on, the
-- server refuses every customer-facing text, email and social message. Texts and emails are already refused at prepare
-- time (zella_prepare_sms and zella_prepare_email ask zella_message_only, sql/zella_payment_stop_automations.sql), and
-- that covers reminders, follow-ups (waitlist offers among them) and an admin's Send again, which only requeue work that
-- passes prepare. A member's inbox reply, approval of a review reply or retried task is refused PAYMENT_REQUIRED by the
-- members' write guard (sql/zella_payment_stop_writes.sql). Three sends never passed either check; this file closes them,
-- each by one exact text change in its live function (archived first):
--   1. zella_meta_claim_outbox (the Meta Sender: AI replies, comment auto-replies, auto-acknowledgements): a queued reply
--      of a stopped business is cancelled with the reason payment_stopped, never sent; one already 'sending' whose claim
--      timed out may have reached Meta, so it is failed with the reason payment_stopped_unconfirmed for a person, never
--      sent again blind (ARC-4).
--   2. zella_review_claim_posts (public review replies; the owner confirmed they are customer messages): an approved
--      reply of a stopped business is skipped with the reason payment_stopped (post_error), its text kept: it stays
--      skipped after payment and the owner approves it again; one already 'posting' is not claimed again until the
--      business has paid. Fair batches: the 200 oldest postable replies, one stop check per business (SCL-2).
--   3. zella_retry_failed (a member's Send again on a failed task, reminder or social message): refused PAYMENT_REQUIRED
--      while stopped, changing nothing, so the owner is never told "queued" for something that will not go (NN-11).
--      Reminders and social messages are not covered by the members' write guard, so this is the check for them.
-- Every check is counted in payment_stop_events (automations or writes; a dry run while payment_stop_live is off, when
-- nothing changes, D-125). A refused Send again raises PAYMENT_REQUIRED, so its own count rolls back with it, as the
-- members' write guard's refusals do: refused retries are not counted while enforced (CodeAnt on #682); the cancelled
-- and skipped replies are, and they keep their reason on the row. Nothing here touches another business: each check is for the row's own business (TEN-3).
-- Opt-out and consent messages are never refused (NN-8): none of these three paths carries one (STOP confirmations are
-- texts answered outside them). Staff alerts are not customer-facing and are untouched. Support stays open (D-132).
-- Version guard (DB-3): each function is exactly the live version it was written for (archived first) or this file's;
-- else VERSION_MISMATCH and nothing changes. Who can do what after it: unchanged (the two claims server only; Send again
-- for the business's owners, admins and managers).
-- Dependencies: sql/zella_payment_stop.sql (R12a: zella_payment_stop_note), sql/zella_live_switches.sql (the archive),
-- sql/zella_meta.sql and sql/zella_reviews.sql (applied), sql/zella_payment_stop_writes.sql and
-- sql/zella_payment_stop_automations.sql (pending, both before it in docs/admin/deploy-order.d). Production's three
-- functions are exactly the versions guarded below (read only, 20 Dec 2026). Read committed only, under the zella_schema_change lock.
-- Safe to run twice (DB-2).
-- Verify: tests/payment_stop_sends/run.sh. Rollback: sql/rollback/zella_payment_stop_sends_rollback.sql (exact; refuses
-- while payment_stop_live is on). Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- backend review of #682 (P3): an archive row already there is checked, never skipped with "on conflict do nothing" (as
-- #267 and #291 do). The live version is archived only when no row is there, or the row is exactly it (its stored md5 and
-- the md5 of its text both the live version's); this file's version installed is accepted only with its whole archived
-- original, so the rollback can always put it back. Otherwise VERSION_MISMATCH and nothing changes. Answers 'mine'
-- (this file's version), 'live' (archived) or 'other' (the caller refuses). Session only (pg_temp), dropped before commit.
create function pg_temp.zpss_archive(p_sig text, p_from text, p_to text) returns text
language plpgsql as $fn$
declare v_def text; v_cur text; a_txt text; a_md5 text; v_have boolean;
begin
  v_def := pg_get_functiondef(p_sig::regprocedure); v_cur := md5(v_def);
  select md5(definition), definition_md5 into a_txt, a_md5 from public.zella_function_archive
   where migration = 'zella_payment_stop_sends' and signature = p_sig;
  v_have := found;
  if v_cur = p_to then
    if not v_have or a_txt is distinct from p_from or a_md5 is distinct from p_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or not the version it was made from (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_payment_stop_sends)', p_sig, a_md5, a_txt;
    end if;
    return 'mine';
  elsif v_cur = p_from then
    if v_have and (a_txt is distinct from v_cur or a_md5 is distinct from v_cur) then
      raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (stored md5 %, text md5 %). Ask the owner before clearing it (migration zella_payment_stop_sends)', p_sig, a_md5, a_txt;
    end if;
    if not v_have then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_payment_stop_sends', p_sig, v_def, v_cur);
    end if;
    return 'live';
  end if;
  return 'other';
end $fn$;
do $x$
declare d text; c jsonb; v_new text;
  -- each function: [the live version this file was written for, this file's]
  changes constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_meta_claim_outbox(integer)', 'from', 'bcf30b4611a6c8d6ce487d96f44c5105', 'to', 'fdacfd8900136bf224b172d82ee1e97f',
      'old', $o$      update public.meta_outbox set status = 'cancelled', last_error = 'no_connection' where id = o.id; continue;
    end if;
$o$,
      'new', $n$      update public.meta_outbox set status = 'cancelled', last_error = 'no_connection' where id = o.id; continue;
    end if;
    -- zella_payment_stop_sends (D-209 (d)): nothing customer-facing while the business is stopped for a failed payment; a
    -- queued reply is cancelled, one whose send may have happened is failed for a person, never sent again blind
    if coalesce((public.zella_payment_stop_note(o.business_id, 'automations') ->> 'enforced')::boolean, false) then
      update public.meta_outbox set status = case when o.status = 'queued' then 'cancelled' else 'failed' end,
             last_error = case when o.status = 'queued' then 'payment_stopped' else 'payment_stopped_unconfirmed' end where id = o.id;
      continue;
    end if;
$n$),
    jsonb_build_object('sig', 'public.zella_review_claim_posts(integer)', 'from', '80818e861c1ade88bfd03d448946d2bd', 'to', 'cf902679ce839cffc5ea888b39aa769f',
      'old', $o$  with c as (
    update public.reviews r set status = 'posting'$o$,
      'new', $n$  -- zella_payment_stop_sends (D-209 (d)): a stopped business's approved reply is skipped with the reason, its text kept
  -- (it stays skipped after payment; the owner approves it again). Fair batches (SCL-2): the 200 oldest approved replies
  -- the claim could post (an active source, as below), one stop check per business among them, only the stopped ones
  -- skipped; the others are claimed, so a stopped business's replies are always reached
  with cand as (select y.id, y.business_id from public.reviews y
                 where y.provider = 'google' and y.status = 'approved'
                   and exists (select 1 from public.review_sources s where s.business_id = y.business_id and s.status = 'active')
                 order by y.decided_at limit 200),
       stopped as (select d.business_id from (select distinct cand.business_id from cand) d
                    where coalesce((public.zella_payment_stop_note(d.business_id, 'automations') ->> 'enforced')::boolean, false))
  update public.reviews x set status = 'skipped', post_error = 'payment_stopped', updated_at = now()
    from cand where x.id = cand.id and cand.business_id in (select stopped.business_id from stopped);
  with c as (
    update public.reviews r set status = 'posting'$n$),
    jsonb_build_object('sig', 'public.zella_review_claim_posts(integer)', 'from', '80818e861c1ade88bfd03d448946d2bd', 'to', 'cf902679ce839cffc5ea888b39aa769f',
      'old', $o$where x.provider = 'google' and ((x.status = 'approved'$o$,
      'new', $n$where x.provider = 'google' and not coalesce((public.zella_payment_stop(x.business_id) ->> 'enforced')::boolean, false) and ((x.status = 'approved'$n$),
    jsonb_build_object('sig', 'public.zella_retry_failed(uuid,text,uuid)', 'from', '40a628f33e7d8ba50a66170625b6e7fb', 'to', 'c561eae947474b14b90463d3898353ad',
      'old', $o$  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
$o$,
      'new', $n$  if not public.zella_has_role(p_business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  -- zella_payment_stop_sends (D-209 (d)): never told "queued" for something that will not go while stopped (NN-11)
  if coalesce((public.zella_payment_stop_note(p_business_id, 'writes') ->> 'enforced')::boolean, false) then raise exception 'PAYMENT_REQUIRED'; end if;
$n$));
  v_sig text; v_from text; v_to text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_payment_stop_note(uuid,text)') is null
     or to_regprocedure('public.zella_payment_stop(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql and sql/zella_payment_stop.sql first';
  end if;
  -- every function first: the live version (archived once) or this file's, else nothing changes
  for v_sig, v_from, v_to in select distinct x ->> 'sig', x ->> 'from', x ->> 'to' from jsonb_array_elements(changes) x loop
    if to_regprocedure(v_sig) is null then raise exception 'VERSION_MISMATCH: % is missing', v_sig; end if;
    if pg_temp.zpss_archive(v_sig, v_from, v_to) = 'other' then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', v_sig, md5(pg_get_functiondef(v_sig::regprocedure));
    end if;
  end loop;
  -- then each exact text change, on the live version only (a repeat finds this file's version and changes nothing)
  for v_sig, v_to in select distinct x ->> 'sig', x ->> 'to' from jsonb_array_elements(changes) x loop
    d := pg_get_functiondef(v_sig::regprocedure);
    continue when md5(d) = v_to;
    for c in select x from jsonb_array_elements(changes) x where x ->> 'sig' = v_sig loop
      if (length(d) - length(replace(d, c ->> 'old', ''))) / length(c ->> 'old') <> 1 then
        raise exception 'VERSION_MISMATCH: the text to change in % is not there exactly once', v_sig;
      end if;
      d := replace(d, c ->> 'old', c ->> 'new');
    end loop;
    execute d;   -- create or replace: language, volatility, owner and grants stay as they were
    if md5(pg_get_functiondef(v_sig::regprocedure)) <> v_to then
      raise exception 'VERSION_MISMATCH: the changed % is not the expected version (%)', v_sig, md5(pg_get_functiondef(v_sig::regprocedure));
    end if;
  end loop;
end $x$;
drop function pg_temp.zpss_archive(text, text, text);
commit;
