-- Zella Voice: a Stripe command with no clear answer is held for a person, never guessed at (audit S2, 22 Dec 2026;
-- docs/PAYMENTS_ARCHITECTURE.md §8). Stripe saves its answer to a POST with a key, a 500 included, and gives the same one to every
-- resend (Idempotent-Replayed: true); Stripe-Should-Retry says whether sending again can help. The worker reads both
-- (web/supabase/functions/_shared/stripe.ts) and holds such a command. This file makes the hold safe:
--   1. zella_billing_outbox_result: with no definite refusal, the "it was refused" step is not run for a command that may have moved money
--      (upgrade, extras, refund, the sign-up's charge and subscription). Before, a charge with no clear answer was called
--      a lapsed hold and the customer told so, and a refund was called failed, so it could have been sent a second time.
--      The one alert says there was no clear answer, not that Stripe refused.
--   2. zella_stripe_cancel_check and zella_stripe_cancel_resume: while a cancelling is held, it is never sent again under
--      a new key by itself (the automatic payment check already works so). The owner's next choice is a new command.
-- No table changes, no new functions. Needs sql/zella_stripe_cancel_with_schedule.sql (before this). Read committed only, under
-- the zella_schema_change and zella_billing_chain locks. Safe to run twice. Rollback:
-- sql/rollback/zella_stripe_retry_hold_rollback.sql. Tests: tests/stripe_retry_hold/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

-- the version before this file first, this file's second; anything else is refused
do $$
declare s text; d text; a_txt text; a_md5 text; v_have boolean; m constant text := 'zella_stripe_retry_hold';
  known constant jsonb := '{
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["ad2e878111212bb6b6cb344d98aea900", "d4f0058bd7d79070309a254d47420a46"],
    "public.zella_stripe_cancel_check(billing_events,jsonb)": ["4bf22a3f909ae2514a9969057d8fd1f4", "a4a52b8a54cabb9c9194bf9d109a7d81"],
    "public.zella_stripe_cancel_resume(uuid)": ["6fe83167a97c7e0495a7f1a5f86e58ad", "f5ade67ff3b50d4bc0385c9def3cab40"]
  }';
begin
  if to_regprocedure('public.zella_stripe_cancel_resume(uuid)') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_cancel_with_schedule.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = m and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (migration %)', s, m;
      end if;
      if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values (m, s, d, md5(d)); end if;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed', s;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
    end if;
  end loop;
end $$;
set local lock_timeout = '2s';

create or replace function pg_temp.zella_patch(p_sig text, p_from text, variadic p_edits text[]) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure); n int := 1;
begin
  if md5(d) <> p_from then return; end if;   -- this file's version already (the guard above accepted nothing else)
  while n < array_length(p_edits, 1) loop
    if (length(d) - length(replace(d, p_edits[n], ''))) / length(p_edits[n]) <> 1 then
      raise exception 'VERSION_MISMATCH: % does not have the expected text once (edit %)', p_sig, (n + 1) / 2;
    end if;
    d := replace(d, p_edits[n], p_edits[n + 1]); n := n + 2;
  end loop;
  execute d;
end $$;

select pg_temp.zella_patch('public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)', 'ad2e878111212bb6b6cb344d98aea900',
  $a$  v_fn := 'zella_stripe_failed_' || r.kind;
  if to_regprocedure$a$,
  $b$  v_fn := 'zella_stripe_failed_' || r.kind;
  -- not a definite refusal: the money may have moved, so nothing is called failed; a person checks it in Stripe
  if (public.zella_stripe_refused(r) or r.kind not in ('upgrade', 'extra_update', 'extra_pay', 'refund', 'signup_capture', 'signup_subscription'))
     and to_regprocedure$b$,
  $a$other values' else 'A Stripe command was refused' end$a$,
  $b$other values'
                                      when public.zella_stripe_refused(r) then 'A Stripe command was refused'
                                      else 'A Stripe command had no clear answer: check it in Stripe before anything is sent again' end$b$);
-- a held command of the same choice needs a person: never a new key by itself
select pg_temp.zella_patch('public.zella_stripe_cancel_check(billing_events,jsonb)', '4bf22a3f909ae2514a9969057d8fd1f4',
  $a$status in ('pending', 'retry_wait', 'sending')) then$a$,
  $b$(status in ('pending', 'retry_wait', 'sending')
            or (status = 'held' and starts_with(idempotency_key, 'cancel:' || s.external_subscription_id || ':' || s.cancel_version || ':')))) then$b$);
select pg_temp.zella_patch('public.zella_stripe_cancel_resume(uuid)', '6fe83167a97c7e0495a7f1a5f86e58ad',
  $a$status in ('pending', 'retry_wait', 'sending')) then$a$,
  $b$(status in ('pending', 'retry_wait', 'sending')
            or (status = 'held' and starts_with(idempotency_key, 'cancel:' || s.external_subscription_id || ':' || s.cancel_version || ':')))) then$b$);
drop function pg_temp.zella_patch(text, text, text[]);

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": "d4f0058bd7d79070309a254d47420a46",
    "public.zella_stripe_cancel_check(billing_events,jsonb)": "a4a52b8a54cabb9c9194bf9d109a7d81",
    "public.zella_stripe_cancel_resume(uuid)": "f5ade67ff3b50d4bc0385c9def3cab40"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: % (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
