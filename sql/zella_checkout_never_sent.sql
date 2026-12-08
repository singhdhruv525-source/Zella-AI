-- Zella Voice: a Stripe Checkout that never reached Stripe no longer holds the business's plan (owner decision D-121,
-- 5 Dec 2026; BIL-6, NN-6, ARC-4, ARC-5, SEC-7, DB-13, SCL-2).
-- Purpose: billing_checkouts reserves a checkout as "preparing" before billing-api checks the owner's agreement against
-- the server's figures. When billing-api refuses then (CONSENT_MISMATCH) or the request stops, nothing has gone to
-- Stripe, yet the row stays "preparing" and counts as a checkout in flight (one per business,
-- billing_checkouts_one_open_uidx; the plan step's CHECKOUT_IN_PROGRESS hold in sql/zella_plan_step_guard.sql).
--   1. zella_billing_checkout_release(checkout, reason): server only. Under the business row lock (the lock a checkout
--      start takes), then its commands' locks, then the checkout's (the order an outbox result and its after-send step
--      use, so the two never deadlock), a "preparing" checkout with no Stripe session (no stripe_session_id, and no
--      checkout_session or checkout_expire command that was tried: sending, sent, held, an attempt or a first send) and
--      no setup command still in flight (tried and not finished: sending, or waiting to retry) becomes "failed". Every
--      command of it that was never sent is cancelled with its key retired (Stripe never saw it), so the business's next
--      checkout queues its own setup commands under the same keys and is continued by them; sent setup commands stay as
--      they are (they bill no one; the next checkout uses what Stripe made). A billing.checkout_released audit row keeps
--      the reason (consent_mismatch, interrupted or stale). Answers released, kept or not_found.
--   2. zella_billing_checkout_sweep_preparing(limit): server only. Releases (reason stale) "preparing" checkouts
--      untouched for over an hour (no command queued within the hour either; the release checks both again under its
--      locks) that the release would free, oldest first, at most the batch (1 to 200, default 50);
--      older ones that keep their hold never fill the batch. The billing worker runs it
--      each time (web/supabase/functions/_shared/billingWorker.ts), so the database-scheduled worker job does it (ARC-5).
--   3. Request holds (CodeAnt P2 on #604): the start hands the same preparing checkout to concurrent requests of a
--      business, so billing-api takes zella_billing_checkout_hold(business) before each start (a random token; only its
--      sha256 is kept in billing_checkout_holds, for 15 minutes) and zella_billing_checkout_unhold(token) when the
--      request ends; once the start answers, zella_billing_checkout_hold_bind(token, checkout) names the checkout. The
--      release (now with the request's hold: release(checkout, reason, hold)) drops its own hold and keeps the checkout
--      while a live hold is bound to it, or a hold of the business not bound yet is in its first minute; a hold bound to
--      another checkout keeps nothing, so a retrying owner never keeps an abandoned checkout alive. The sweep skips
--      the same checkouts, purges ended holds, and runs each release on its own: one that fails is undone alone with
--      one urgent platform alert naming the checkout (billing_checkout_release_failed), and the batch goes on. Server only; the table has
--      row security on, no grant, and only the restrictive two step sign in policy. A hold names its checkout through a
--      composite key with business_id (TEN-5; a unique index on billing_checkouts (business_id, id) is added for it,
--      marked as this file's, and dropped by the rollback only with that mark: the same index made before this file is
--      used and kept). billing-api asks the owner to try again when the hold or the bind fails (fails closed).
--   Anything that may have reached Stripe keeps the hold (fails closed, SEC-9).
-- Dependencies: billing_checkouts and billing_outbox (sql/zella_stripe_pipeline.sql, sql/zella_stripe_checkout.sql;
-- applied). Independent of the owner-pay chain; takes the billing chain lock.
-- Who can do what after it: nobody new; the two functions are for service_role only (billing-api, the billing worker).
-- Version guard (DB-3): changes no existing function. Each function it makes must be absent or exactly this file's
-- version (md5), and billing_checkout_holds absent or exactly this file's (one md5 over its definition), otherwise
-- VERSION_MISMATCH and nothing changes; an earlier draft's two argument release is refused (OLD_RELEASE_SIGNATURE).
-- Safe to run twice (DB-2). Runs only at read committed (ISOLATION_REQUIRED) and takes the billing chain lock
-- (zella_billing_chain) before the version check.
-- Verify: tests/checkout_never_sent/run.sh. Rollback: sql/rollback/zella_checkout_never_sent_rollback.sql (drops the four
-- functions and the holds table; keeps every checkout, command and audit row as it is, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- one apply or rollback of the billing chain at a time

do $$
declare s text;
  owned constant jsonb := '{"public.zella_billing_checkout_release(uuid,text,text)": "2e97c894bac4608a804f61b5f730f1e1",
                            "public.zella_billing_checkout_sweep_preparing(integer)": "75828eb907c5da09d752668f063e75fd",
                            "public.zella_billing_checkout_hold(uuid)": "afe01b4c1869ddb4912e9fb9beed62fc",
                            "public.zella_billing_checkout_unhold(text)": "a8e876a67d887a0ae51aeee6235c0116",
                            "public.zella_billing_checkout_hold_bind(text,uuid)": "adb009e0002b473410fdd68b3a4c4dd7"}';
  t regclass := to_regclass('public.billing_checkout_holds'); v_path text := current_setting('search_path');
begin
  if to_regclass('public.billing_checkouts') is null or to_regclass('public.billing_outbox') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: billing_checkouts, billing_outbox and zella_platform_alert are needed (sql/zella_stripe_checkout.sql)';
  end if;
  -- an earlier draft of this file had a two argument release (before the holds): never left beside the new one
  if to_regprocedure('public.zella_billing_checkout_release(uuid,text)') is not null then
    raise exception 'OLD_RELEASE_SIGNATURE: zella_billing_checkout_release(uuid,text) from an earlier draft exists; roll it back first';
  end if;
  -- the holds table, when there, must be exactly this file's (columns, defaults, constraints, indexes, no trigger,
  -- row security on, only the restrictive two step sign in policy); names read with search_path public, then restored
  perform set_config('search_path', 'public', true);
  -- the index the holds' composite key uses: when one by that name is there, it must be exactly this file's (so the
  -- rollback only ever drops this file's index, DB-4)
  if to_regclass('public.billing_checkouts_business_id_id_key') is not null
     and (select pg_get_indexdef(to_regclass('public.billing_checkouts_business_id_id_key')))
         <> 'CREATE UNIQUE INDEX billing_checkouts_business_id_id_key ON public.billing_checkouts USING btree (business_id, id)' then
    raise exception 'VERSION_MISMATCH: a different billing_checkouts_business_id_id_key already exists';
  end if;
  if t is not null and (
       (select md5(string_agg(x, ',' order by x)) from (
          select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
            from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
           where a.attrelid = t and a.attnum > 0 and not a.attisdropped
          union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
          union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
          union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) z) is distinct from 'ec880ad6798cb07822c568542133762d'
       or not (select relrowsecurity from pg_class where oid = t)
       or exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'billing_checkout_holds'
                    and not (policyname = 'zella_mfa_required' and permissive = 'RESTRICTIVE'))) then
    raise exception 'VERSION_MISMATCH: a different billing_checkout_holds already exists';
  end if;
  perform set_config('search_path', v_path, true);
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- Holds (CodeAnt P2 on #604): the start returns the same preparing checkout to concurrent requests of a business, so
-- a release by one request must not fail a checkout another request is continuing. Each billing-api checkout start
-- takes a hold on its business first (before the start), and its release drops it; a release keeps the checkout while
-- another hold of that business is live. A hold ends by itself after 15 minutes (a request that stopped without
-- releasing; billing-api answers in far less). Only the token's sha256 is stored. Server only: no grant to anyone,
-- row security on with only the restrictive two step sign in policy.
-- the key the holds' composite link needs (TEN-5); id is unique already, so this never refuses a row. Made only when
-- absent, and then marked as this file's in the same transaction: the rollback drops it only with that mark, so the
-- same index made before this file is used as it is and kept (CodeAnt P3 on #604, DB-4)
do $$ begin
  if to_regclass('public.billing_checkouts_business_id_id_key') is null then
    create unique index billing_checkouts_business_id_id_key on public.billing_checkouts (business_id, id);
    comment on index public.billing_checkouts_business_id_id_key is 'made by sql/zella_checkout_never_sent.sql';
  end if;
end $$;
create table if not exists public.billing_checkout_holds (
  token_hash text not null primary key check (token_hash ~ '^[0-9a-f]{64}$'),
  business_id uuid not null references public.businesses (id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  -- the checkout the request's start answered (zella_billing_checkout_hold_bind); null until then. Linked with its
  -- business (TEN-5): a hold can only name a checkout of its own business, whoever writes it
  checkout_id uuid,
  foreign key (business_id, checkout_id) references public.billing_checkouts (business_id, id) on delete cascade
);
create index if not exists billing_checkout_holds_business_idx on public.billing_checkout_holds (business_id, expires_at);
alter table public.billing_checkout_holds enable row level security;
revoke all on table public.billing_checkout_holds from public, anon, authenticated, service_role;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'billing_checkout_holds' and policyname = 'zella_mfa_required') then
    execute 'create policy zella_mfa_required on public.billing_checkout_holds as restrictive for all to authenticated using (public.zella_mfa_satisfied()) with check (public.zella_mfa_satisfied())';
  end if;
end $$;

create or replace function public.zella_billing_checkout_hold(p_business_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v_token text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  delete from public.billing_checkout_holds where business_id = p_business_id and expires_at < now();   -- ended ones (SCL-3)
  insert into public.billing_checkout_holds (token_hash, business_id, expires_at)
  values (encode(sha256(convert_to(v_token, 'UTF8')), 'hex'), p_business_id, now() + interval '15 minutes');
  return v_token;
end $$;

-- once the start answers, the request's hold names that checkout, so it keeps only the checkout this request uses (a
-- checkout of the hold's own business only, TEN-3; anything else changes nothing)
create or replace function public.zella_billing_checkout_hold_bind(p_hold text, p_checkout_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  update public.billing_checkout_holds h set checkout_id = p_checkout_id
   where p_hold is not null and h.token_hash = encode(sha256(convert_to(p_hold, 'UTF8')), 'hex')
     and h.business_id = (select k.business_id from public.billing_checkouts k where k.id = p_checkout_id);
  return found;   -- true only when the request's own hold now names that checkout
end $$;

-- the request's end (billing-api, whatever its answer): its hold is dropped. Only the holder knows the token.
create or replace function public.zella_billing_checkout_unhold(p_hold text) returns void
language sql security definer set search_path = public as $$
  delete from public.billing_checkout_holds where p_hold is not null and token_hash = encode(sha256(convert_to(p_hold, 'UTF8')), 'hex');
$$;

create or replace function public.zella_billing_checkout_release(p_checkout_id uuid, p_reason text, p_hold text default null) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; v_biz uuid; v_all integer; v_locked integer;
begin
  if p_checkout_id is null or p_reason is null or p_reason not in ('consent_mismatch', 'interrupted', 'stale') then raise exception 'INVALID_INPUT'; end if;
  select business_id into v_biz from public.billing_checkouts where id = p_checkout_id;
  if v_biz is null then return 'not_found'; end if;
  -- this request's own hold ends now, whatever follows (only a hold of the checkout's own business, TEN-3)
  if p_hold is not null then
    delete from public.billing_checkout_holds where business_id = v_biz and token_hash = encode(sha256(convert_to(p_hold, 'UTF8')), 'hex');
  end if;
  -- lock order: the business row (a checkout start takes it), then the checkout's commands, then the checkout. An
  -- outbox result locks its command first and its after-send step the checkout next, so both go the same way and never
  -- deadlock (CodeAnt on #604). A worker's claim (FOR UPDATE SKIP LOCKED) either finished first, and is seen below, or
  -- skips the commands until this commits; never a command sent after the check.
  -- the business row as no key update: it still waits for a checkout start (which takes it for update), but never blocks
  -- a command being added for this business (that takes key share for its foreign key), so a continuation holding the
  -- checkout can finish instead of deadlocking with this release (CodeAnt P1 on #604)
  perform 1 from public.businesses where id = v_biz for no key update;
  perform 1 from public.billing_outbox where local_kind = 'checkout' and local_id = p_checkout_id order by id for update;
  select * into c from public.billing_checkouts where id = p_checkout_id for update;
  if c.status <> 'preparing' or c.stripe_session_id is not null then return 'kept'; end if;
  -- another request of this business may be continuing this checkout (the start hands it to every concurrent request):
  -- kept while a live hold is bound to it, or a hold of the business not bound yet is in its first minute (a request
  -- between its hold and its start); a hold bound to another checkout keeps nothing here (CodeAnt P2 and senior
  -- review on #604)
  if exists (select 1 from public.billing_checkout_holds h where h.business_id = c.business_id and h.expires_at > now()
               and (h.checkout_id = c.id or (h.checkout_id is null and h.created_at > now() - interval '1 minute'))) then
    return 'kept';
  end if;
  -- a command queued while this waited for the checkout (a continuation holds the checkout while it adds one) is locked
  -- now too; one a worker or a result already holds is in flight, so the hold stays. With the checkout locked no new
  -- command can be added, and the commands are taken without waiting, so this never deadlocks (CodeAnt P1 on #604)
  select count(*) into v_all from public.billing_outbox where local_kind = 'checkout' and local_id = c.id;
  select count(*) into v_locked from (select 1 from public.billing_outbox where local_kind = 'checkout' and local_id = c.id
                                        for update skip locked) x;
  if v_locked <> v_all then return 'kept'; end if;
  -- the sweep picked it as over an hour old before these locks: checked again, and a checkout whose request queued a
  -- command within the hour (the owner resumed it) is still in use and kept (CodeAnt on #604)
  if p_reason = 'stale' and (c.updated_at >= now() - interval '1 hour' or exists (select 1 from public.billing_outbox o
       where o.local_kind = 'checkout' and o.local_id = c.id and o.created_at >= now() - interval '1 hour')) then
    return 'kept';
  end if;
  -- a session command that was tried may have made a session at Stripe, and a setup command tried and not finished
  -- (sending, or waiting to retry) may still be answered and continue this checkout: the hold stays (fails closed)
  if exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = c.id
               and ((o.kind in ('checkout_session', 'checkout_expire')
                     and (o.status in ('sending', 'sent', 'held') or o.attempts > 0 or o.first_sent_at is not null))
                 or (o.status in ('sending', 'pending', 'retry_wait') and (o.status = 'sending' or o.attempts > 0 or o.first_sent_at is not null)))) then
    return 'kept';
  end if;
  -- every command of this checkout that was never sent is cancelled. Its key is retired (Stripe never saw it), so the
  -- business's next checkout queues its own setup command under the same key (customer:<business>, ...) and is
  -- continued by it; left pending under this checkout, the next one got this row back and never moved (CodeAnt on #604)
  update public.billing_outbox set status = 'cancelled', idempotency_key = left(idempotency_key, 200) || ':released:' || c.id, updated_at = now()
   where local_kind = 'checkout' and local_id = c.id and status in ('pending', 'retry_wait') and attempts = 0 and first_sent_at is null;
  update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, null, 'billing.checkout_released', 'billing_checkout', c.id, jsonb_build_object('status', 'preparing'),
          jsonb_build_object('status', 'failed', 'reason', p_reason));
  return 'released';
end $$;

-- only checkouts the release would free are picked, so old ones that keep their hold never fill the batch (CodeAnt on
-- #604); the release checks again under its locks
create or replace function public.zella_billing_checkout_sweep_preparing(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  -- holds that ended, also of a business that never comes back (SCL-3)
  delete from public.billing_checkout_holds where expires_at < now();
  for r in select k.id, k.business_id from public.billing_checkouts k
            where k.status = 'preparing' and k.stripe_session_id is null and k.updated_at < now() - interval '1 hour'
              and not exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = k.id
                                and o.created_at >= now() - interval '1 hour')
              and not exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = k.id
                                and (o.status in ('sending', 'sent', 'held') or o.attempts > 0 or o.first_sent_at is not null)
                                and (o.kind in ('checkout_session', 'checkout_expire') or o.status in ('sending', 'pending', 'retry_wait')))
              -- a business a live request holds keeps its checkout (the release says kept): never a candidate, so held
              -- checkouts never fill the batch (CodeAnt P3 on #604)
              and not exists (select 1 from public.billing_checkout_holds h where h.business_id = k.business_id and h.expires_at > now()
                                and (h.checkout_id = k.id or (h.checkout_id is null and h.created_at > now() - interval '1 minute')))
            order by k.updated_at, k.id limit least(greatest(coalesce(p_limit, 50), 1), 200) loop
    -- one checkout whose release fails never stops the sweep (AUT-4, AUT-5): that release alone is undone, one urgent
    -- platform alert names the checkout (deduplicated per checkout), and the rest of the batch goes on
    begin
      if public.zella_billing_checkout_release(r.id, 'stale') = 'released' then n := n + 1; end if;
    exception when others then
      perform public.zella_platform_alert('billing_checkout_release_failed', 'A preparing checkout could not be released',
        'The hourly sweep could not release it (error ' || sqlstate || '); it keeps holding the plan until this is fixed.', 'urgent',
        r.business_id, 'checkout_release_failed:' || r.id, jsonb_build_object('checkout_id', r.id, 'sqlstate', sqlstate));
    end;
  end loop;
  return n;
end $$;

revoke all on function public.zella_billing_checkout_release(uuid, text, text) from public, anon, authenticated;
revoke all on function public.zella_billing_checkout_sweep_preparing(integer) from public, anon, authenticated;
revoke all on function public.zella_billing_checkout_hold(uuid) from public, anon, authenticated;
revoke all on function public.zella_billing_checkout_unhold(text) from public, anon, authenticated;
revoke all on function public.zella_billing_checkout_hold_bind(text, uuid) from public, anon, authenticated;
grant execute on function public.zella_billing_checkout_release(uuid, text, text) to service_role;
grant execute on function public.zella_billing_checkout_hold(uuid) to service_role;
grant execute on function public.zella_billing_checkout_unhold(text) to service_role;
grant execute on function public.zella_billing_checkout_hold_bind(text, uuid) to service_role;
grant execute on function public.zella_billing_checkout_sweep_preparing(integer) to service_role;

do $$
declare s text;
  made constant jsonb := '{"public.zella_billing_checkout_release(uuid,text,text)": "2e97c894bac4608a804f61b5f730f1e1",
                           "public.zella_billing_checkout_sweep_preparing(integer)": "75828eb907c5da09d752668f063e75fd",
                           "public.zella_billing_checkout_hold(uuid)": "afe01b4c1869ddb4912e9fb9beed62fc",
                           "public.zella_billing_checkout_unhold(text)": "a8e876a67d887a0ae51aeee6235c0116",
                            "public.zella_billing_checkout_hold_bind(text,uuid)": "adb009e0002b473410fdd68b3a4c4dd7"}';
begin
  for s in select jsonb_object_keys(made) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> made ->> s then raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
