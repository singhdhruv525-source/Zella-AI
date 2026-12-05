-- Zella Voice: a legal hold always wins over deleting call copies at Vapi (owner decision, 4 Dec 2026; PRV-4; replaces
-- CodeRabbit PR #220).
--
-- WHY: a legal hold keeps everything until counsel releases it (PRV-4). zella_provider_deletions_claim already skips a
-- business on hold, but its queued deletions stayed queued and went out the moment the hold was released, a deletion
-- that may already have gone to Vapi when the hold was placed was never raised to a person, and a deletion queued
-- during the hold waited to be sent afterwards. The owner decided: the hold always wins; placing it cancels the
-- business's waiting deletions at once (the three cases in 2); one that may have been sent is not blocked (it can't be
-- recalled) but a person is alerted and its result is recorded as usual; and an unclear answer from Vapi never stops
-- a hold being placed.
--
-- WHAT:
--   1. provider_deletions.status may also be 'cancelled' (last_error 'legal_hold', done_at set). A cancelled row is
--      never claimed again, also after the hold is released; what happens to those recordings is a person's decision.
--   2. zella_legal_hold_place, after the hold row is written and in the same transaction (under the same advisory lock
--      as before), by status:
--        (a) queued: cancelled;
--        (b) failed: cancelled, even when it carries a dispatch stamp (dispatched_at, item 4);
--        (c) sending: cancelled when it has no dispatch stamp (the dispatch step never answered 'go'); counted as "may
--            have been sent" when it has one (its request can still reach Vapi after the hold, owner decision D-111),
--            including one whose answer was lost.
--      When any row is in (c) with a stamp, it raises one urgent platform alert,
--      provider_deletion_sent_before_hold, naming the business and the count (never a recording or a person). Both
--      counts go into the hold's audit record. A deletion in sending never refuses the hold. The rest of the function
--      is unchanged (archived first in zella_function_archive for the rollback).
--   3. trigger zella_provider_deletion_hold (before insert or update of status on provider_deletions): a deletion
--      queued for a business on hold is stored as cancelled, and so is one sent before the hold whose result comes back
--      failed (it would otherwise be retried after the release), keeping Vapi's error text after "legal_hold: ".
--   zella_provider_deletion_result is not changed: a result for a row in sending is recorded as before (done and
--   not_found as they are; failed as cancelled while the business is on hold).
--   4. A claimed row is not a sent row (review on #232). The worker claims a batch, then sends one request at a time,
--      so the claim alone never proves a request went out. New column provider_deletions.dispatched_at and new
--      server-only zella_provider_deletion_dispatch(id): the worker calls it right before each request. Under the hold
--      lock (the one zella_legal_hold_place takes) it answers 'go' and stamps dispatched_at, 'cancelled' when the
--      business is on hold (the row is cancelled), or 'not_sending'. The worker sends only on 'go'. Placing a hold then
--      treats rows in sending as in 2 (c): no stamp, cancelled; a stamp, "may have been sent" (a request let go just
--      before the hold can still reach Vapi; owner decision D-111, 5 Dec 2026). A row claimed again after a lost
--      answer keeps its stamp (it may have gone out).
--   5. The trigger takes the same hold lock before it reads the hold, in its own statement, so a deletion queued while
--      a hold is being placed (or the other way round) is seen by the other one: never queued under a hold.
--   6. On apply, for a business already on hold: its queued and failed deletions are cancelled now (the trigger only
--      sees later writes), and rows already in sending are stamped: they may have been sent (the earlier worker sent right
--      after its claim).
--   7. The dispatch step can't hold a lock across the request to Vapi, so a hold placed between "go" and the request
--      can't stop it (an unclear answer never blocks a hold, owner decision). A dispatched row therefore counts as "may
--      have been sent": the alert and the audit say that, never "already sent" (NN-11). Its result is still recorded;
--      a failed one is cancelled and never retried after the release.
--   8. zella_provider_deletion_result takes the hold lock before it touches the row (the trigger takes it on a failed
--      result), the same order as placing a hold: the two queue instead of deadlocking. The rest is unchanged
--      (archived first; exact text change, production's md5 aa01a2b3657bb4827a934d2f2e4a7275).
--   9. On apply, legal_holds is locked (share mode) before the reconciliation in 6, so a release in progress is waited
--      for and a business released meanwhile keeps its deletions queued.
--   ISOLATION AND LOCKS: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock, then the hold lock.
--
-- VERSION GUARD (DB-3): zella_legal_hold_place must be production's (md5 36b7984955df89696bdd811d92048c21,
-- sql/zella_data_retention.sql) or this file's; the status check must be production's list or this file's; the
-- trigger function and the dispatch function absent or this file's. Otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2): every step checks what is there first.
-- WHO CAN DO WHAT AFTER: unchanged (placing a hold needs security.manage; the deletion queue is server only).
-- VERIFY: select md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure));  -- see the guard
-- TESTS: tests/legal_hold_deletions/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_legal_hold_deletions_rollback.sql restores the function, the status check
-- and drops the trigger exactly; it refuses while any deletion is cancelled (a person decides about those first).
-- DEPLOY: with the owner's approval (NN-4), and the provider-deletions edge function from this pull request in the same
-- window: before this file the new worker's dispatch call fails, so it sends nothing (fails closed); the old worker
-- with this file still sends a claimed row without the dispatch step. vapi_deletion_live stays as it is.
-- Rules: PRV-4, NN-3, NN-6, ARC-2, ARC-4, AUT-4, OBS-2, DB-1 to DB-4, DB-12, DB-13, QA-3.
begin;

do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the hold lock: no hold is placed, and no deletion queued, while this file runs
select pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));

do $$
declare s constant text := 'public.zella_legal_hold_place(uuid,uuid,text)'; h text; c text;
begin
  if to_regprocedure(s) is null or to_regclass('public.provider_deletions') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h not in ('36b7984955df89696bdd811d92048c21', 'c9d0f07d89c0842e8ee56bb349a697c0') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h;
  end if;
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_status_check';
  if c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text])))'
     and c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text, ''cancelled''::text])))' then
    raise exception 'VERSION_MISMATCH: provider_deletions_status_check is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> 'd7f98bb72117e74f50eb4c44091e8cf4' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_hold_trg() already exists';
  end if;
  if to_regprocedure('public.zella_provider_deletion_dispatch(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_dispatch(uuid)'))) <> '2e8f9d02c5221549e5e29b2517bef40b' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_dispatch(uuid) already exists';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions'
              and column_name = 'dispatched_at' and data_type <> 'timestamp with time zone') then
    raise exception 'VERSION_MISMATCH: provider_deletions.dispatched_at exists with another type';
  end if;
  if h = '36b7984955df89696bdd811d92048c21' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_legal_hold_deletions', s, pg_get_functiondef(s::regprocedure), h) on conflict (migration, signature) do nothing;
  end if;
  if c not like '%cancelled%' then
    alter table public.provider_deletions drop constraint provider_deletions_status_check;
    alter table public.provider_deletions add constraint provider_deletions_status_check
      check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled']));
  end if;
  -- 4. when the dispatch step last answered 'go' for this row (null: it never did)
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'provider_deletions' and column_name = 'dispatched_at') then
    alter table public.provider_deletions add column dispatched_at timestamptz;
    -- 6. the earlier worker sent each claimed row right after its claim: rows in sending now may have gone out
    update public.provider_deletions set dispatched_at = next_attempt_at where status = 'sending';
  end if;
  -- 6. a business already on hold: its queued and failed deletions are cancelled now (the trigger sees later writes only).
  -- 9. a release in progress is waited for first (release updates legal_holds; share mode blocks it until this commits)
  lock table public.legal_holds in share mode;
  update public.provider_deletions d set status = 'cancelled', done_at = now(),
         last_error = left('legal_hold' || coalesce(': ' || d.last_error, ''), 300)
   where d.status in ('queued', 'failed') and d.business_id is not null and public.zella_retention_on_hold(d.business_id);
end $$;

-- 8. the result path takes the hold lock before the row lock (exact text change; production's version archived first)
do $$
declare s constant text := 'public.zella_provider_deletion_result(uuid,text,text)'; d text; h text;
  o constant text := E'begin\n  if p_outcome not in';
  n constant text := E'begin\n  -- zella_legal_hold_deletions: the hold lock before the row lock, as when a hold is placed (no deadlock)\n  perform pg_advisory_xact_lock(hashtextextended(''zella_legal_holds'', 0));\n  if p_outcome not in';
begin
  if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  if h = '42a8d26261dc89337e47387911fef7d2' then return; end if;
  if h <> 'aa01a2b3657bb4827a934d2f2e4a7275' then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h; end if;
  if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', s; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_legal_hold_deletions', s, d, h) on conflict (migration, signature) do nothing;
  execute replace(d, o, n);
end $$;

CREATE OR REPLACE FUNCTION public.zella_legal_hold_place(p_actor uuid, p_business uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_reason text := left(btrim(coalesce(p_reason, '')), 300); h public.legal_holds; v_cancelled integer; v_sent integer;
begin
  if not public.zella_actor_can(p_actor, 'security.manage') then raise exception 'NOT_ALLOWED'; end if;
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  if not exists (select 1 from public.businesses where id = p_business) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  -- the same lock as a purge's removal, so a hold never lands in the middle of one
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  if public.zella_retention_on_hold(p_business) then raise exception 'ALREADY_ON_HOLD'; end if;
  -- refused while a purge run is removing this business's files (sql/zella_retention_purge.sql); once it stops, the
  -- remaining files of a business on hold are never removed
  if to_regclass('public.retention_purge_runs') is not null then
    if (select exists (select 1 from public.retention_purge_runs r join public.business_verification_documents d on d.file_path = any (r.file_paths)
                        where r.status in ('running', 'files_pending') and d.business_id = p_business)) then
      raise exception 'PURGE_IN_PROGRESS';
    end if;
  end if;
  insert into public.legal_holds (business_id, reason, placed_by) values (p_business, v_reason, p_actor) returning * into h;
  -- zella_legal_hold_deletions: the hold wins, by status (the dispatch step takes this same lock):
  --   queued: cancelled;
  --   failed: cancelled, even when it carries a dispatch stamp (dispatched_at);
  --   sending without a stamp (the dispatch step never answered 'go'): cancelled;
  --   sending with a stamp: may have been sent (its request can still reach Vapi after this point, D-111). Not
  --   cancelled: a person is told it may have been sent, and its result is still recorded. It never stops the hold.
  with c as (
    update public.provider_deletions set status = 'cancelled', last_error = 'legal_hold', done_at = now()
     where business_id = p_business and (status in ('queued', 'failed') or (status = 'sending' and dispatched_at is null)) returning 1)
  select count(*) into v_cancelled from c;
  select count(*) into v_sent from public.provider_deletions where business_id = p_business and status = 'sending' and dispatched_at is not null;
  if v_sent > 0 then
    -- let go by the worker before the hold: the request may have reached Vapi, or may not yet (never "already sent", NN-11)
    perform public.zella_platform_alert('provider_deletion_sent_before_hold', 'A call deletion may have been sent when a legal hold was placed',
      v_sent || ' call deletion(s) at Vapi may have been sent for this business when the legal hold was placed. Check each result and tell counsel.',
      'urgent', p_business, 'legal_hold:' || h.id::text, jsonb_build_object('legal_hold_id', h.id, 'may_have_been_sent', v_sent));
  end if;
  perform public.zella_actor_audit(p_actor, 'business.legal_hold_placed', 'legal_hold', h.id, p_business, null,
    jsonb_build_object('reason', v_reason, 'deletions_cancelled', v_cancelled, 'deletions_may_have_been_sent', v_sent));
  return to_jsonb(h);
end $function$;

create or replace function public.zella_provider_deletion_hold_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- a deletion queued, or one sent before the hold that comes back failed, is never tried again while the business
  -- is on hold, nor after: it is cancelled, keeping Vapi's error text
  if new.business_id is null or new.status not in ('queued', 'failed') or (tg_op = 'UPDATE' and old.status is not distinct from new.status) then
    return new;
  end if;
  -- the hold lock first, in its own statement: the hold read below then sees a hold placed by a transaction that
  -- committed while this one waited, and a hold placed after this waits for this row and cancels it
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  if public.zella_retention_on_hold(new.business_id) then
    new.last_error := left('legal_hold' || coalesce(': ' || new.last_error, ''), 300);
    new.status := 'cancelled'; new.done_at := now();
  end if;
  return new;
end $$;
revoke all on function public.zella_provider_deletion_hold_trg() from public, anon, authenticated, service_role;

-- 4. the worker's step right before each request (server key only): 'go' (stamped), 'cancelled' (the business is on
-- hold: the row is cancelled and never sent) or 'not_sending' (not claimed, or cancelled meanwhile)
create or replace function public.zella_provider_deletion_dispatch(p_id uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v public.provider_deletions;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));
  select * into v from public.provider_deletions where id = p_id for update;
  if not found or v.status <> 'sending' then return 'not_sending'; end if;
  if v.business_id is not null and public.zella_retention_on_hold(v.business_id) then
    update public.provider_deletions set status = 'cancelled', last_error = 'legal_hold', done_at = now() where id = p_id;
    return 'cancelled';
  end if;
  update public.provider_deletions set dispatched_at = now() where id = p_id;
  return 'go';
end $$;
revoke all on function public.zella_provider_deletion_dispatch(uuid) from public, anon, authenticated;
grant execute on function public.zella_provider_deletion_dispatch(uuid) to service_role;

drop trigger if exists zella_provider_deletion_hold on public.provider_deletions;
create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row execute function public.zella_provider_deletion_hold_trg();

do $$
begin
  if md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure)) <> 'c9d0f07d89c0842e8ee56bb349a697c0' then
    raise exception 'PATCH_FAILED: zella_legal_hold_place is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_result(uuid,text,text)'::regprocedure)) <> '42a8d26261dc89337e47387911fef7d2' then
    raise exception 'PATCH_FAILED: zella_provider_deletion_result is not this file''s version';
  end if;
  if md5(pg_get_functiondef('public.zella_provider_deletion_hold_trg()'::regprocedure)) <> 'd7f98bb72117e74f50eb4c44091e8cf4'
     or md5(pg_get_functiondef('public.zella_provider_deletion_dispatch(uuid)'::regprocedure)) <> '2e8f9d02c5221549e5e29b2517bef40b' then
    raise exception 'PATCH_FAILED: the trigger or dispatch function is not this file''s version';
  end if;
end $$;

commit;
