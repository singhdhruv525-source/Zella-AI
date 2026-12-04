-- Zella Voice: a legal hold always wins over deleting call copies at Vapi (owner decision, 4 Dec 2026; PRV-4; replaces
-- CodeRabbit PR #220).
--
-- WHY: a legal hold keeps everything until counsel releases it (PRV-4). zella_provider_deletions_claim already skips a
-- business on hold, but its queued deletions stayed queued and went out the moment the hold was released, a deletion
-- already sent to Vapi when the hold was placed was never raised to a person, and a deletion queued during the hold
-- waited to be sent afterwards. The owner decided: the hold always wins; placing it cancels the business's queued
-- deletions at once; one already sent is not blocked (it can't be recalled) but a person is alerted and its result is
-- recorded as usual; and an unclear answer from Vapi never stops a hold being placed.
--
-- WHAT:
--   1. provider_deletions.status may also be 'cancelled' (last_error 'legal_hold', done_at set). A cancelled row is
--      never claimed again, also after the hold is released; what happens to those recordings is a person's decision.
--   2. zella_legal_hold_place, after the hold row is written and in the same transaction (under the same advisory lock
--      as before): cancels the business's queued and failed deletions, counts its deletions already sent (status
--      sending, including one whose answer was lost), and when there are any raises one urgent platform alert,
--      provider_deletion_sent_before_hold, naming the business and the count (never a recording or a person). Both
--      counts go into the hold's audit record. A deletion in sending never refuses the hold. The rest of the function
--      is unchanged (archived first in zella_function_archive for the rollback).
--   3. trigger zella_provider_deletion_hold (before insert or update of status on provider_deletions): a deletion
--      queued for a business on hold is stored as cancelled, and so is one sent before the hold whose result comes back
--      failed (it would otherwise be retried after the release), keeping Vapi's error text after "legal_hold: ".
--   zella_provider_deletion_result is not changed: a result for a row in sending is recorded as before (done and
--   not_found as they are; failed as cancelled while the business is on hold).
--
-- VERSION GUARD (DB-3): zella_legal_hold_place must be production's (md5 36b7984955df89696bdd811d92048c21,
-- sql/zella_data_retention.sql) or this file's; the status check must be production's list or this file's; the
-- trigger function absent or this file's. Otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2): every step checks what is there first.
-- WHO CAN DO WHAT AFTER: unchanged (placing a hold needs security.manage; the deletion queue is server only).
-- VERIFY: select md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure));  -- see the guard
-- TESTS: tests/legal_hold_deletions/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_legal_hold_deletions_rollback.sql restores the function, the status check
-- and drops the trigger exactly; it refuses while any deletion is cancelled (a person decides about those first).
-- DEPLOY: database only, with the owner's approval (NN-4). vapi_deletion_live stays as it is.
-- Rules: PRV-4, NN-3, NN-6, ARC-2, ARC-4, AUT-4, OBS-2, DB-1 to DB-4, DB-12, DB-13, QA-3.
begin;

do $$
declare s constant text := 'public.zella_legal_hold_place(uuid,uuid,text)'; h text; c text;
begin
  if to_regprocedure(s) is null or to_regclass('public.provider_deletions') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  h := md5(pg_get_functiondef(s::regprocedure));
  if h not in ('36b7984955df89696bdd811d92048c21', '8107baea50eff8d34e6047185ae0dbe5') then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', s, h;
  end if;
  select pg_get_constraintdef(oid) into c from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_status_check';
  if c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text])))'
     and c is distinct from 'CHECK ((status = ANY (ARRAY[''queued''::text, ''sending''::text, ''done''::text, ''failed''::text, ''not_found''::text, ''cancelled''::text])))' then
    raise exception 'VERSION_MISMATCH: provider_deletions_status_check is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_provider_deletion_hold_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_provider_deletion_hold_trg()'))) <> '6234b1f89aca389812fb2d605c069ea4' then
    raise exception 'VERSION_MISMATCH: a different zella_provider_deletion_hold_trg() already exists';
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
  -- zella_legal_hold_deletions: the hold wins. Deletions not yet sent to Vapi are cancelled now; one already sent can't
  -- be recalled, so a person is told (its result is still recorded); it never stops the hold.
  with c as (
    update public.provider_deletions set status = 'cancelled', last_error = 'legal_hold', done_at = now()
     where business_id = p_business and status in ('queued', 'failed') returning 1)
  select count(*) into v_cancelled from c;
  select count(*) into v_sent from public.provider_deletions where business_id = p_business and status = 'sending';
  if v_sent > 0 then
    perform public.zella_platform_alert('provider_deletion_sent_before_hold', 'A call deletion was already sent when a legal hold was placed',
      v_sent || ' call deletion(s) at Vapi were already sent for this business when the legal hold was placed. Check each result and tell counsel.',
      'urgent', p_business, 'legal_hold:' || h.id::text, jsonb_build_object('legal_hold_id', h.id, 'sent', v_sent));
  end if;
  perform public.zella_actor_audit(p_actor, 'business.legal_hold_placed', 'legal_hold', h.id, p_business, null,
    jsonb_build_object('reason', v_reason, 'deletions_cancelled', v_cancelled, 'deletions_already_sent', v_sent));
  return to_jsonb(h);
end $function$;

create or replace function public.zella_provider_deletion_hold_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- a deletion queued, or one sent before the hold that comes back failed, is never tried again while the business
  -- is on hold, nor after: it is cancelled, keeping Vapi's error text
  if new.business_id is not null and new.status in ('queued', 'failed')
     and (tg_op = 'INSERT' or old.status is distinct from new.status)
     and public.zella_retention_on_hold(new.business_id) then
    new.last_error := left('legal_hold' || coalesce(': ' || new.last_error, ''), 300);
    new.status := 'cancelled'; new.done_at := now();
  end if;
  return new;
end $$;
revoke all on function public.zella_provider_deletion_hold_trg() from public, anon, authenticated, service_role;

drop trigger if exists zella_provider_deletion_hold on public.provider_deletions;
create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row execute function public.zella_provider_deletion_hold_trg();

do $$
begin
  if md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure)) <> '8107baea50eff8d34e6047185ae0dbe5' then
    raise exception 'PATCH_FAILED: zella_legal_hold_place is not this file''s version';
  end if;
end $$;

commit;
