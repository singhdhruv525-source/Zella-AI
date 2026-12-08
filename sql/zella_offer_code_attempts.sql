-- Zella Voice: previews and claims with an offer code share one limit of 10 rejected codes per business in a rolling
-- hour (SEC-12, ARC-7).
-- WHY (CodeRabbit Deep Scan, medium, PR #219): production's preview (zella_offer_check_code) stopped after 10 rejected
-- codes an hour, but a claim with a code (zella_offer_claim) had no limit and recorded nothing when the code was
-- wrong, so an owner could guess offer codes through claims without end. Two previews at once could also both pass
-- the count.
-- WHAT: a new server-only helper, zella_offer_code_attempt_allowed(business), takes a per-business transaction lock and
-- counts the business's rejected codes in the hour before the count runs (clock_timestamp, so a wait for the lock never
-- counts rejections that have left the hour): preview rejections (code_rejected) and claim rejections with
-- a code (code_rejected from a claim, claim_rejected with source 'code'). The preview calls it instead of its own
-- count; a claim with a code calls it before anything else is decided and records a wrong code as code_rejected. The one
-- exception: a retry of a claim this business already made with the same code and idempotency key skips the limit, so a
-- lost answer can be fetched again (zella_offer_redeem_core returns the first result); a new key or a wrong code never does. Claims without a code, the
-- answers' words and every role check are unchanged. Both functions are changed by exact text edits of production's
-- definitions, archived first in zella_function_archive.
-- WHO CAN DO WHAT AFTER: unchanged. Owners and admins preview; only owners claim. The helper is not callable by anyone
-- but the database owner (revoked from public, anon, authenticated and service_role).
-- VERSION GUARD (DB-3): md5(pg_get_functiondef) must be production's (preview f0d8cf10d922fd242839fecf566b05e4, claim
-- a41d5ac3b9f97869574860948e97110d) or this file's (preview d3cffabad4780d807fe8d6fbb12702e8, claim
-- 194a80a25ba0623e5d2b768bb66044f0); the helper absent or this file's (5a6ad3f615e8c4b568fe1d2e791bdd76). Otherwise
-- VERSION_MISMATCH. Safe to run twice (DB-2). Run at read committed under the zella_schema_change lock.
-- VERIFY: tests/offer_code_attempts/run.sh on an isolated database; in production the md5s below.
-- ROLLBACK: sql/rollback/zella_offer_code_attempts_rollback.sql (restores both exactly, drops the helper; the rejection
-- records stay).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

-- original definitions replaced by a migration, kept for its exact rollback; no tenant data
create table if not exists public.zella_function_archive (
  migration text not null,
  signature text not null,
  definition text not null,
  definition_md5 text not null,
  saved_at timestamptz not null default now(),
  primary key (migration, signature)
);
alter table public.zella_function_archive enable row level security;
revoke all on table public.zella_function_archive from public, anon, authenticated;

do $$
declare h regprocedure := to_regprocedure('public.zella_offer_code_attempt_allowed(uuid)');
begin
  if to_regprocedure('public.zella_offer_check_code(uuid,text)') is null or to_regprocedure('public.zella_offer_claim(uuid,uuid,text,text)') is null
     or to_regclass('public.offer_events') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if h is not null and md5(pg_get_functiondef(h)) <> '5a6ad3f615e8c4b568fe1d2e791bdd76' then
    raise exception 'VERSION_MISMATCH: zella_offer_code_attempt_allowed(uuid) is not this file''s version';
  end if;
end $$;

-- The lock is held until the calling request commits its rejection (or its claim), so two requests of one business
-- never both pass the count. Read committed (what every API request runs at) lets the count see what the request it
-- waited for committed.
create or replace function public.zella_offer_code_attempt_allowed(p_business_id uuid) returns boolean
language plpgsql volatile security invoker set search_path = '' as $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_offer_code_attempt:' || p_business_id::text, 0));
  return (select count(*) < 10 from public.offer_events
           where business_id = p_business_id and created_at > clock_timestamp() - interval '1 hour'
             and (kind = 'code_rejected' or (kind = 'claim_rejected' and detail ->> 'source' = 'code')));
end $$;
revoke all on function public.zella_offer_code_attempt_allowed(uuid) from public, anon, authenticated, service_role;

do $$
declare r record; d text; v_new text;
begin
  for r in select * from (values
      ('public.zella_offer_check_code(uuid,text)', 'f0d8cf10d922fd242839fecf566b05e4', 'd3cffabad4780d807fe8d6fbb12702e8',
$o$  select count(*) into v_tries from public.offer_events
  where business_id = p_business_id and kind = 'code_rejected' and created_at > now() - interval '1 hour';
  if v_tries >= 10 then return$o$,
$n$  -- one limit shared with claims made with a code (zella_offer_code_attempt_allowed)
  if not public.zella_offer_code_attempt_allowed(p_business_id) then return$n$),
      ('public.zella_offer_claim(uuid,uuid,text,text)', 'a41d5ac3b9f97869574860948e97110d', '194a80a25ba0623e5d2b768bb66044f0',
$o$  if v_source = 'code' then
    o := public.zella_offer_find_code(left(p_code, 60));
    if o.id is null or (p_offer_id is not null and o.id <> p_offer_id) then
      return$o$,
$n$  if v_source = 'code' then
    o := public.zella_offer_find_code(left(p_code, 60));
    -- one limit shared with the preview: 10 rejected codes per business in a rolling hour. Only a retry of a claim this
    -- business already made with this code and key keeps its first answer (zella_offer_redeem_core) at the limit.
    if not (o.id is not null and (p_offer_id is null or o.id = p_offer_id)
            and exists (select 1 from public.offer_redemptions x where x.idempotency_key = p_idempotency_key
                          and x.offer_id = o.id and x.business_id = p_business_id))
       and not public.zella_offer_code_attempt_allowed(p_business_id) then
      return jsonb_build_object('ok', false, 'reason', 'too_many_attempts', 'message', public.zella_offer_reason_text('too_many_attempts'));
    end if;
    if o.id is null or (p_offer_id is not null and o.id <> p_offer_id) then
      insert into public.offer_events (business_id, kind, actor, detail)
      values (p_business_id, 'code_rejected', auth.uid(), jsonb_build_object('reason', 'not_found', 'source', 'claim'));
      return$n$)
  ) v(sig, live_md5, target_md5, old_text, new_text)
  loop
    d := pg_get_functiondef(r.sig::regprocedure);
    if md5(d) = r.target_md5 then continue; end if;   -- already applied
    if md5(d) <> r.live_md5 then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for', r.sig;
    end if;
    v_new := replace(d, r.old_text, r.new_text);
    if v_new = d or md5(v_new) <> r.target_md5 then
      raise exception 'VERSION_MISMATCH: % did not edit to this file''s version', r.sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_offer_code_attempts', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
commit;
