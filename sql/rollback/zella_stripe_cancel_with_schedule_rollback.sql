-- Zella Voice: undo sql/zella_stripe_cancel_with_schedule.sql exactly. Its seven replaced functions come back from
-- zella_function_archive (the versions it was applied over: production's, and sql/zella_stripe_schedule_phases.sql's), its
-- eight new ones are dropped. No tables or columns. Refuses, changing nothing:
--   ROLLBACK_DRIFT            a function is neither that file's version nor the one before it
--   ROLLBACK_ARCHIVE_MISSING  that file's version is installed but its archived original is gone or changed
--   ROLLBACK_IN_USE           an owner's cancelling is waiting for a schedule's release: without this file nothing would send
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
    "public.zella_stripe_cancel_sync(uuid,integer)": ["95a45270466f1cd39ee5c389b911e56a", "f91c71cdc3a1e41188d4500d1cf10b58"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["637c3441d7fa1f5bfb5ab2e7673915a6", "954e293c18e387d02d63910c9ab0a00a"],
    "public.zella_stripe_failed_schedule_release(billing_outbox)": ["b2a06b9b50eac41d194923ec162cd9bb", "d48ce21e63abe4bfefd8ee4469fbdae2"],
    "public.zella_stripe_failed_schedule(billing_outbox)": ["edd928bf9e15d156bdd42b674dd909c5", "1e3d063ff34bfacd84f099fb8c02f847"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["e85fc90ac99b0466468f90908edf0015", "1bf2d3758a2a53914e1b2029f950609a"],
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": ["8af93a8b3195e5c4e5a018bd1e39d294", "f6274cecd9d0670b8fc3365f27dcbfe3"],
    "public.zella_renewal_change_undo(uuid,text,text,uuid)": ["2912d7f2a80eca1a58ccf0bc0d8c6501", "dcbb00043ce773d94a9484fcdd97e283"]
  }';
  owned constant jsonb := '{
    "public.zella_schedule_release_state(text[])": "557b86d60f05ca64d603303cf5cea194",
    "public.zella_schedule_released_already(billing_outbox)": "baf1e1fa0ab03b5074eaec9f0326855d",
    "public.zella_stripe_schedule_clear(uuid,uuid,boolean)": "628dbae74df35b9e4191b649c605b24e",
    "public.zella_stripe_cancel_resume(uuid)": "ca7e63cc254cf3b16f022ce09859fbf4",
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
