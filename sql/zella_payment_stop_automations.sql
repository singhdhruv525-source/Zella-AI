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
-- applied, a later file changes them to record the reason payment_stopped instead of message_only, and makes the log
-- step (zella_log_outbound_sms, zella_log_outbound_email) check the stop again.
-- Not closed here (CodeAnt on #682, the coordinator's option A, 9 Dec 2026): the stop is checked when a text or email is
-- prepared. The n8n senders prepare, log and send in one run, so a message already prepared when the stop starts may
-- still go out, within seconds. The log functions are replaced by five pending chains (texting sender, range guard, stop
-- line, business email send, #727), so this file does not touch them; the follow-up file above closes it.
--   zella_payment_stop_state(business): for the business's active members (and Zella Voice admins), whether its
--     automations are paused for a payment right now, since when and, for its owners and admins only (D-152), why
--     (past_due or paused_nonpayment, for the banner's words, #683), so the CRM can say "Paused: plan payment needed"
--     on items skipped as message_only during the stop (UX-1). Answers paused false while the switch is off.
-- Replaced: zella_message_only (sql/zella_live_switches.sql's version, md5 176ea134ef1067b01619d89c5ff4decd, archived
-- first; or this file's; else VERSION_MISMATCH and nothing changes, DB-3). It becomes plpgsql and volatile, because it
-- now writes the count; its answer for a business in message only is unchanged. Also replaced, each by one exact text
-- (archived first; else VERSION_MISMATCH): the live switch controls zella_live_switch_ask_stop (914507697240…) and
-- zella_live_switch_request_on (b824d2db878752…), sql/zella_platform_approvers.sql's versions, so they ask the stored
-- message only state (business_message_only), never the payment stop (CodeAnt on #682): a business paused only by the
-- stop is not "in message only" for them.
-- Who can do what after it: zella_message_only stays server only; zella_payment_stop_state is for signed in members of
-- that business (NOT_ALLOWED otherwise, TEN-3) and admins.
-- Dependencies: sql/zella_payment_stop.sql (R12a), sql/zella_live_switches.sql and sql/zella_platform_approvers.sql,
-- all applied (sql/MANIFEST). Rebuilt on production's state, 20 Dec 2026: production's zella_message_only,
-- zella_payment_stop, zella_payment_stop_note and the two live switch controls are exactly the versions guarded below
-- (read only), so no guard changed. Read committed only,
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
-- backend review of #682 (P3): an archive row already there is checked, never skipped with "on conflict do nothing" (as
-- #267 and #291 do). The live version is archived only when no row is there, or the row is exactly it (its stored md5 and
-- the md5 of its text both the live version's); this file's version installed is accepted only with its whole archived
-- original, so the rollback can always put it back. Otherwise VERSION_MISMATCH and nothing changes. Answers 'mine'
-- (this file's version), 'live' (archived) or 'other' (the caller refuses). Session only (pg_temp), dropped before commit.
create function pg_temp.zpsa_archive(p_sig text, p_from text, p_to text) returns text
language plpgsql as $fn$
declare v_def text; v_cur text; a_txt text; a_md5 text; v_have boolean;
begin
  v_def := pg_get_functiondef(p_sig::regprocedure); v_cur := md5(v_def);
  select md5(definition), definition_md5 into a_txt, a_md5 from public.zella_function_archive
   where migration = 'zella_payment_stop_automations' and signature = p_sig;
  v_have := found;
  if v_cur = p_to then
    if not v_have or a_txt is distinct from p_from or a_md5 is distinct from p_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or not the version it was made from (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_payment_stop_automations)', p_sig, a_md5, a_txt;
    end if;
    return 'mine';
  elsif v_cur = p_from then
    if v_have and (a_txt is distinct from v_cur or a_md5 is distinct from v_cur) then
      raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (stored md5 %, text md5 %). Ask the owner before clearing it (migration zella_payment_stop_automations)', p_sig, a_md5, a_txt;
    end if;
    if not v_have then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_payment_stop_automations', p_sig, v_def, v_cur);
    end if;
    return 'live';
  end if;
  return 'other';
end $fn$;
do $$
declare s text;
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
  if pg_temp.zpsa_archive('public.zella_message_only(uuid)', '176ea134ef1067b01619d89c5ff4decd', '273deb7f67247660b9fc309cf9191673') = 'other' then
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
     (CodeAnt on #682). zella_prepare_sms and zella_prepare_email are STABLE and the server's database API runs them in a
     read-only transaction, where the count can't be written: there the same check answers, uncounted, never an error
     (CodeAnt nitpick on #682) */
  if current_setting('transaction_read_only') = 'on' then
    v_stop := coalesce((public.zella_payment_stop(p_business) ->> 'enforced')::boolean, false);
  else
    v_stop := coalesce((public.zella_payment_stop_note(p_business, 'automations') ->> 'enforced')::boolean, false);
  end if;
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
-- CodeAnt on #682 (P2): the live switch controls ask the stored message only state (business_message_only), never the
-- payment stop through zella_message_only: a business paused only by the stop isn't in message only, so asking to
-- return it to full service is refused ALREADY_ON (approving would change nothing and report it done, NN-11), and an
-- admin can still ask to put it in message only, which then stays after payment. Each changed by one exact text,
-- archived first (sql/zella_platform_approvers.sql's versions); not counted as automation checks
do $x$
declare d text; c jsonb; v_sig text; v_from text; v_to text;
  changes constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_live_switch_ask_stop(uuid,text,uuid,text)', 'from', '914507697240b38311ce36d79dff7266', 'to', '833e1e35a010cf62a6b51903afbe8752',
      'old', $o$    if public.zella_message_only(p_business) then raise exception 'ALREADY_OFF'; end if;$o$,
      'new', $n$    if exists (select 1 from public.business_message_only where business_id = p_business) then raise exception 'ALREADY_OFF'; end if;   /* zella_payment_stop_automations: the stored state, never the payment stop */$n$),
    jsonb_build_object('sig', 'public.zella_live_switch_request_on(uuid,text,uuid,text)', 'from', 'b824d2db878752c0b21849b62680cb49', 'to', 'aebda242caa1f3614205b7a34aa474ce',
      'old', $o$    if not public.zella_message_only(p_business) then raise exception 'ALREADY_ON'; end if;$o$,
      'new', $n$    if not exists (select 1 from public.business_message_only where business_id = p_business) then raise exception 'ALREADY_ON'; end if;   /* zella_payment_stop_automations: the stored state, never the payment stop */$n$));
begin
  -- every function first: the live version (archived once) or this file's, else nothing changes
  for c in select x from jsonb_array_elements(changes) x loop
    v_sig := c ->> 'sig'; v_from := c ->> 'from'; v_to := c ->> 'to';
    if to_regprocedure(v_sig) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_platform_approvers.sql first)', v_sig; end if;
    if pg_temp.zpsa_archive(v_sig, v_from, v_to) = 'other' then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%)', v_sig, md5(pg_get_functiondef(v_sig::regprocedure));
    end if;
  end loop;
  -- then each exact text change, on the live version only (a repeat finds this file's version and changes nothing)
  for c in select x from jsonb_array_elements(changes) x loop
    v_sig := c ->> 'sig'; v_to := c ->> 'to';
    d := pg_get_functiondef(v_sig::regprocedure);
    continue when md5(d) = v_to;
    if (length(d) - length(replace(d, c ->> 'old', ''))) / length(c ->> 'old') <> 1 then
      raise exception 'VERSION_MISMATCH: the text to change in % is not there exactly once', v_sig;
    end if;
    execute replace(d, c ->> 'old', c ->> 'new');   -- create or replace: language, volatility, owner and grants stay
    if md5(pg_get_functiondef(v_sig::regprocedure)) <> v_to then
      raise exception 'VERSION_MISMATCH: the changed % is not the expected version (%)', v_sig, md5(pg_get_functiondef(v_sig::regprocedure));
    end if;
  end loop;
end $x$;
drop function pg_temp.zpsa_archive(text, text, text);
commit;
