-- Zella Voice: the failed payment stop, part R12d: automations paused (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md
-- section 5; owner decisions D-63, D-112, D-123, D-125 of 4 and 5 Dec 2026; option C from the main session, 5 Dec
-- 2026, an engineering order; rules BIL-6, ARC-7, AUT-4, NN-8, NN-11, TEN-3).
-- Purpose: while a business is stopped for a failed plan payment (zella_payment_stop) and payment_stop_live is on, no
-- text, email, callback or follow-up call goes out for it. One hook, so no other chain is touched: zella_message_only
-- (sql/zella_live_switches.sql's one check, asked by zella_prepare_sms, zella_prepare_email, zella_claim_callbacks,
-- zella_claim_followup_calls and zella_setup_disabled_tools) also answers yes while the stop is enforced. Each item is
-- then refused or skipped by those functions exactly as for message only, never dropped (AUT-4): texts and emails are
-- refused with reason message_only, callbacks go to a person (needs_review, outcome message_only), follow-up calls are
-- skipped (outcome message_only). Every check for a stopped business is counted in payment_stop_events (area
-- automations; a dry run while the switch is off, when nothing changes, D-125). Opt-outs are never affected (NN-8).
-- Required follow-up (logged in SCHEMA_STATUS and DEPLOY_ORDER): once the chains that replace those five functions are
-- applied, a later file changes them to record the reason payment_stopped instead of message_only.
--   zella_payment_stop_state(business): for the business's active members (and Zella Voice admins), whether its
--     automations are paused for a payment right now, since when and, for its owners and admins only (D-152), why
--     (past_due or paused_nonpayment, for the banner's words, #683), so the CRM can say "Paused: plan payment needed"
--     on items skipped as message_only during the stop (UX-1). Answers paused false while the switch is off.
-- Replaced: zella_message_only (sql/zella_live_switches.sql's version, md5 176ea134ef1067b01619d89c5ff4decd, archived
-- first; or this file's; else VERSION_MISMATCH and nothing changes, DB-3). It becomes plpgsql and volatile, because it
-- now writes the count; its answer for a business in message only is unchanged.
-- Who can do what after it: zella_message_only stays server only; zella_payment_stop_state is for signed in members of
-- that business (NOT_ALLOWED otherwise, TEN-3) and admins.
-- Dependencies: sql/zella_payment_stop.sql (R12a), sql/zella_live_switches.sql (built, not applied). Read committed only,
-- under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/payment_stop_automations/run.sh. Rollback: sql/rollback/zella_payment_stop_automations_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; d text;
  r12a constant jsonb := '{"public.zella_payment_stop(uuid)": "adab91fd1a350efda09b86933f21437d",
                           "public.zella_payment_stop_note(uuid,text)": "72b0acfbc261b987e0bea44ff338b020"}';
begin
  for s in select jsonb_object_keys(r12a) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(to_regprocedure(s))) <> r12a ->> s then
      raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop.sql first (% is missing or another version)', s;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_message_only(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql first';
  end if;
  d := pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure);
  if md5(d) = '176ea134ef1067b01619d89c5ff4decd' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_payment_stop_automations', 'public.zella_message_only(uuid)', d, md5(d)) on conflict (migration, signature) do nothing;
  elsif md5(d) <> '77e1311e44c7ddda984c0480a48880f7' then
    raise exception 'VERSION_MISMATCH: public.zella_message_only(uuid) is not sql/zella_live_switches.sql''s version or this file''s';
  end if;
  if to_regprocedure('public.zella_payment_stop_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_state(uuid)'))) <> 'c4312b3fd449bd6b1407155d0d26083d' then
    raise exception 'VERSION_MISMATCH: public.zella_payment_stop_state(uuid) exists and is not this file''s version';
  end if;
end $$;

create or replace function public.zella_message_only(p_business uuid)
returns boolean language plpgsql volatile security definer set search_path = public as $$
declare v_stop boolean;
begin
  /* zella_payment_stop_automations: stopped for a failed payment pauses the same automations (D-123); counted, a dry
     run while payment_stop_live is off (D-125); every check is counted, also for a business already in message only
     (CodeAnt on #682) */
  v_stop := coalesce((public.zella_payment_stop_note(p_business, 'automations') ->> 'enforced')::boolean, false);
  return exists (select 1 from public.business_message_only where business_id = p_business) or v_stop;
end $$;

create or replace function public.zella_payment_stop_state(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if auth.uid() is null or not (public.zella_is_member(p_business)
       or exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active)) then
    raise exception 'NOT_ALLOWED';
  end if;
  v := public.zella_payment_stop(p_business);
  return jsonb_build_object('paused', coalesce((v ->> 'enforced')::boolean, false),
                            'since', case when (v ->> 'enforced')::boolean then v -> 'since' end,
                            -- the stop's reason from the one check (past_due or paused_nonpayment), while paused, for the
                            -- banner's words (#683): billing information, so only the business's owners and admins and Zella
                            -- Voice admins get it; staff, managers and viewers see the pause, never why (D-152)
                            'reason', case when (v ->> 'enforced')::boolean
                                            and (exists (select 1 from public.business_members m where m.business_id = p_business
                                                           and m.user_id = auth.uid() and m.status = 'active' and m.role in ('owner', 'admin'))
                                                 or exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active))
                                       then v -> 'reason' end);
end $$;
revoke all on function public.zella_payment_stop_state(uuid) from public, anon;
grant execute on function public.zella_payment_stop_state(uuid) to authenticated, service_role;
commit;
