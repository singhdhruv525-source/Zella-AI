-- Zella Voice: undo sql/zella_stripe_cancel_with_schedule.sql exactly. Its eleven replaced functions come back from
-- zella_function_archive (the versions it was applied over: production's, and sql/zella_stripe_schedule_phases.sql's), its
-- nine new ones are dropped. No tables or columns. Refuses, changing nothing:
--   ROLLBACK_DRIFT            a function is neither that file's version nor the one before it
--   ROLLBACK_ARCHIVE_MISSING  that file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           an owner's cancelling is held (a schedule's release, or a paid period still ahead): without this file nothing would send
--                             it afterwards, so a person decides first
-- Run it before sql/rollback/zella_stripe_schedule_phases_rollback.sql. Read committed only, under the zella_schema_change
-- and zella_billing_chain locks. Safe to run twice. Verify: tests/stripe_cancel_with_schedule/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
set local lock_timeout = '2s';
do $$
declare s text; v_live text; a record; m constant text := 'zella_stripe_cancel_with_schedule';
  known constant jsonb := '{
    "public.zella_stripe_cancel_sync(uuid,integer)": ["95a45270466f1cd39ee5c389b911e56a", "7101a686a9458f780ca39a21f76aea47"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["637c3441d7fa1f5bfb5ab2e7673915a6", "954e293c18e387d02d63910c9ab0a00a"],
    "public.zella_stripe_failed_schedule_release(billing_outbox)": ["b2a06b9b50eac41d194923ec162cd9bb", "d48ce21e63abe4bfefd8ee4469fbdae2"],
    "public.zella_stripe_failed_schedule(billing_outbox)": ["edd928bf9e15d156bdd42b674dd909c5", "1e3d063ff34bfacd84f099fb8c02f847"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["e85fc90ac99b0466468f90908edf0015", "ad2e878111212bb6b6cb344d98aea900"],
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": ["8af93a8b3195e5c4e5a018bd1e39d294", "f6274cecd9d0670b8fc3365f27dcbfe3"],
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": ["2912d7f2a80eca1a58ccf0bc0d8c6501", "154be01ffa69e3ee5263f051e8ce1670"],
    "public.zella_billing_renewal_paid(billing_events,jsonb,billing_stripe_links)": ["6fc892e4238e92710977b16e5684b42e", "0fba9bd8a94f0f0703e707a2b9d441f3"],
    "public.zella_stripe_after_cancel(billing_outbox)": ["7c65d1baa034eced5c2803761f21139c", "5b99799750d4b3c27396c2670a57dbb3"],
    "public.zella_stripe_cancel_check(billing_events,jsonb)": ["fbfb923606af688cbaf3ff1582901a51", "4bf22a3f909ae2514a9969057d8fd1f4"],
    "public.zella_continue_plan_link(uuid,timestamp with time zone,boolean,text)": ["d9bd68a917c02741e2084ef21ccb5b6f", "ebd819cadfc9a1ddb8e1b832702c3539"]
  }';
  owned constant jsonb := '{
    "public.zella_schedule_release_state(text[])": "557b86d60f05ca64d603303cf5cea194",
    "public.zella_schedule_released_already(billing_outbox)": "baf1e1fa0ab03b5074eaec9f0326855d",
    "public.zella_stripe_schedule_clear(uuid,uuid,boolean)": "628dbae74df35b9e4191b649c605b24e",
    "public.zella_stripe_cancel_resume(uuid)": "6fe83167a97c7e0495a7f1a5f86e58ad",
    "public.zella_stripe_cancel_hold(uuid)": "8c98db24d20613b33064d965ddf7ef7d",
    "public.zella_stripe_after_schedule_done(billing_outbox)": "16594ddea2583c0382d632ac1c9320c4",
    "public.zella_stripe_after_renewal_release(billing_outbox)": "3015778055b9939c891e7704dd8c9548",
    "public.zella_stripe_failed_schedule_done(billing_outbox)": "1f793f93a3cb8d437b2800beeff0a132",
    "public.zella_stripe_failed_renewal_release(billing_outbox)": "3c309da424a09c8004fd4d53d174f2a0"
  }';
begin
  -- everything is checked first, so a refusal changes nothing
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v_live := md5(pg_get_functiondef(s::regprocedure));
    if v_live = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      if not found or a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing or changed', s;
      end if;
    elsif v_live <> known -> s ->> 0 then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v_live;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then raise exception 'ROLLBACK_DRIFT: % changed since', s; end if;
  end loop;
  if to_regprocedure('public.zella_stripe_cancel_resume(uuid)') is not null and exists (
       select 1 from public.subscriptions s2 where s2.provider = 'stripe' and s2.desired_cancel_at_period_end and s2.status not in ('cancelled', 'expired', 'pending_payment')
          and not coalesce((s2.metadata ->> 'cancel_at_period_end')::boolean, false)
          and not exists (select 1 from public.billing_outbox b where b.kind = 'cancel' and b.local_id = s2.id and b.status in ('pending', 'sending', 'retry_wait'))) then
    raise exception 'ROLLBACK_IN_USE: a cancelling waits for a schedule''s release; a person decides first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      select definition, definition_md5 into a from public.zella_function_archive where migration = m and signature = s;
      execute a.definition;
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop execute format('drop function if exists %s', s); end loop;
  delete from public.zella_function_archive where migration = m;
end $$;
commit;
