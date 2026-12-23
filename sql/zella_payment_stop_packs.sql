-- Zella Voice: the failed payment stop: no add-on pack purchase and no auto reload while a business is paused for
-- non-payment (owner decision D-210, 5 Dec 2026, which makes D-206 a server rule; D-123, D-125, D-137; rules BIL-6,
-- NN-6, UX-3, DB-3). Rebuilt from #691 on production's state; the owner asked for it on its own, 20 Dec 2026.
-- Purpose: Zella Voice is prepaid, so while a business is paused the only payment is the way back (the plan, D-216 and
-- D-217, or the renewal checkout, D-218), never a pack. Hiding the Buy button is not enough (UX-3, "hidden is not
-- forbidden"). Until now the server refused a pack only when the subscription was not 'active', which misses the
-- renewal_unpaid stop (sql/zella_payment_stop_renewal.sql, D-137): with automatic payment off the subscription stays
-- 'active' after the renewal moment, so a pack could be bought, and auto reload could buy one, whenever a billing period
-- was open. This file asks the one check, zella_payment_stop, instead. Applied before the renewal stop it changes only
-- the answer for a past_due or paused business (PAYMENT_REQUIRED instead of NO_ACTIVE_PLAN, counted); once the renewal
-- stop is applied it is what keeps an unrenewed business from buying packs:
--   1. zella_owner_pack_buy(business, pack, key) (the purchase itself; the owner reaches it through the five argument
--      version, which calls it, so the add-on agreed with Pay now is covered too): refused with PAYMENT_REQUIRED, before
--      anything is recorded or sent to Stripe, while the stop is enforced, for every reason (renewal_unpaid, past_due,
--      paused_nonpayment). A repeat of a purchase made before the pause still answers with that purchase (one key, one
--      purchase, BIL-3).
--   2. zella_billing_maybe_reload(business, resource): returns null (no purchase) while the stop is enforced.
-- Each check is counted in payment_stop_events (writes for a purchase, automations for a reload); while
-- payment_stop_live is off it is only counted as a dry run and nothing is refused (D-125). A refused purchase raises, so
-- its own count rolls back with it; the record still shows the stop. Each check reads the row's own
-- business only (TEN-3). Paying the plan bill ends the stop, and with it these refusals, at once.
-- Each function changes by one exact text change (archived first). Accepted versions (DB-3), each to its own result:
--   zella_owner_pack_buy(uuid,text,text): sql/zella_stripe_owner_pay.sql's (d10a9c76..., production's on 20 Dec 2026)
--     or sql/zella_stripe_packs.sql's (ce968b09...).
--   zella_billing_maybe_reload(uuid,text): sql/zella_money_dates.sql's (1b77c1b9..., production's on 20 Dec 2026) or
--     sql/zella_stripe_packs.sql's (b6b17e57...).
-- Any other version: VERSION_MISMATCH and nothing changes. An archived copy already there must be the live original, and
-- this file's version needs the archived original it was made from, whole (CodeAnt on #691), otherwise VERSION_MISMATCH.
-- Who can do what after it: unchanged (the three argument
-- purchase and auto reload stay server only; the owner's five argument purchase as before).
-- Order: needs nothing pending; owner-pay and money_dates are applied (sql/MANIFEST), so it can be applied now, before
-- or after sql/zella_payment_stop_renewal.sql.
-- Dependencies: sql/zella_payment_stop.sql (R12a: zella_payment_stop, zella_payment_stop_note) and
-- sql/zella_live_switches.sql (the archive), all applied. Read committed only, under the zella_schema_change lock and then the
-- zella_billing_chain lock. Safe to run twice (DB-2).
-- Verify: tests/payment_stop_packs/run.sh (alone) and tests/payment_stop_renewal/run.sh (with the renewal stop). Rollback: sql/rollback/zella_payment_stop_packs_rollback.sql (exact;
-- refuses while payment_stop_live is on). Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the locks below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $x$
declare d text; c jsonb; v_sig text; v_md5 text; a_txt text; a_md5 text; v_have boolean;
  o_buy constant text := $o$  if s.status is distinct from 'active' then raise exception 'NO_ACTIVE_PLAN'; end if;
$o$;
  n_buy constant text := $n$  -- zella_payment_stop_packs (D-210): while paused for non-payment the only payments are the plan bill or a chosen
  -- plan, never a pack; refused before anything is recorded or sent to Stripe (a dry run while the switch is off)
  if coalesce((public.zella_payment_stop_note(p_business_id, 'writes') ->> 'enforced')::boolean, false) then raise exception 'PAYMENT_REQUIRED'; end if;
  if s.status is distinct from 'active' then raise exception 'NO_ACTIVE_PLAN'; end if;
$n$;
  o_reload constant text := $o$  if (select status from public.subscriptions where business_id = p_business_id) is distinct from 'active' then return null; end if;
$o$;
  n_reload constant text := $n$  if (select status from public.subscriptions where business_id = p_business_id) is distinct from 'active' then return null; end if;
  -- zella_payment_stop_packs (D-210): no auto reload while paused for non-payment, renewal_unpaid included (a dry run
  -- while the switch is off)
  if coalesce((public.zella_payment_stop_note(p_business_id, 'automations') ->> 'enforced')::boolean, false) then return null; end if;
$n$;
  -- each accepted version and this file's result for it
  changes constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_owner_pack_buy(uuid,text,text)', 'from', 'ce968b09b251a2192c48fefd2de0cb52', 'to', '3ed9ee1020dcf3adef6e69428e5e787f', 'old', o_buy, 'new', n_buy),
    jsonb_build_object('sig', 'public.zella_owner_pack_buy(uuid,text,text)', 'from', 'd10a9c769091f776da0989ecff14ccde', 'to', 'a76d8def5379a38527f019160ad30a3e', 'old', o_buy, 'new', n_buy),
    jsonb_build_object('sig', 'public.zella_billing_maybe_reload(uuid,text)', 'from', 'b6b17e578427352f918fb5c324c70448', 'to', 'be5d829ba85ff4a3d941fe8fe0670d69', 'old', o_reload, 'new', n_reload),
    jsonb_build_object('sig', 'public.zella_billing_maybe_reload(uuid,text)', 'from', '1b77c1b99bd84f093c281504688b7977', 'to', 'ad37056b1203609301542ac6284b60d2', 'old', o_reload, 'new', n_reload));
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_payment_stop_note(uuid,text)') is null
     or to_regprocedure('public.zella_payment_stop(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_live_switches.sql and sql/zella_payment_stop.sql first';
  end if;
  -- every function first: an accepted version (archived once) or one of this file's results, else nothing changes
  for v_sig in select distinct x ->> 'sig' from jsonb_array_elements(changes) x loop
    if to_regprocedure(v_sig) is null then raise exception 'VERSION_MISMATCH: % is missing', v_sig; end if;
    d := pg_get_functiondef(v_sig::regprocedure);
    -- the archived original the rollback restores (CodeAnt on #691, as R12d and the sends file): a row already there
    -- must be the live original, and on a re-run this file's version needs the original it was made from, whole (stored
    -- md5 and the md5 of its text); otherwise VERSION_MISMATCH, never ON CONFLICT DO NOTHING over it
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a
     where a.migration = 'zella_payment_stop_packs' and a.signature = v_sig;
    v_have := found;
    if exists (select 1 from jsonb_array_elements(changes) x where x ->> 'sig' = v_sig and x ->> 'from' = md5(d)) then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (stored md5 %, text md5 %). Ask the owner before clearing it (migration zella_payment_stop_packs)', v_sig, a_md5, a_txt;
      end if;
      if not v_have then
        insert into public.zella_function_archive (migration, signature, definition, definition_md5)
        values ('zella_payment_stop_packs', v_sig, d, md5(d));
      end if;
    elsif exists (select 1 from jsonb_array_elements(changes) x where x ->> 'sig' = v_sig and x ->> 'to' = md5(d)) then
      if not v_have or a_txt is distinct from a_md5 or not exists (select 1 from jsonb_array_elements(changes) x
           where x ->> 'sig' = v_sig and x ->> 'to' = md5(d) and x ->> 'from' = a_md5) then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or not the version it was made from (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_payment_stop_packs)', v_sig, a_md5, a_txt;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', v_sig, md5(d);
    end if;
  end loop;
  -- then the exact text change on an accepted version only (a repeat finds this file's result and changes nothing)
  for v_sig in select distinct x ->> 'sig' from jsonb_array_elements(changes) x loop
    d := pg_get_functiondef(v_sig::regprocedure);
    v_md5 := md5(d); c := null;
    select x into c from jsonb_array_elements(changes) x where x ->> 'sig' = v_sig and x ->> 'from' = v_md5;
    continue when c is null;
    if (length(d) - length(replace(d, c ->> 'old', ''))) / length(c ->> 'old') <> 1 then
      raise exception 'VERSION_MISMATCH: the text to change in % is not there exactly once', v_sig;
    end if;
    execute replace(d, c ->> 'old', c ->> 'new');   -- create or replace: language, volatility, owner and grants stay
    if md5(pg_get_functiondef(v_sig::regprocedure)) <> c ->> 'to' then
      raise exception 'VERSION_MISMATCH: the changed % is not the expected version (%)', v_sig, md5(pg_get_functiondef(v_sig::regprocedure));
    end if;
  end loop;
end $x$;
commit;
