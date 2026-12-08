-- Rollback of sql/zella_location_number_billing.sql: restores the five replaced functions exactly (from the archive),
-- gives the two renamed ones back their names, drops the job, the triggers, the new functions and billing_extra_lines.
-- Exact: refuses (ROLLBACK_DRIFT) if any function that file made or replaced differs from its version, and
-- (ROLLBACK_HAS_DATA) while any extra line exists (billing data: a person decides, DB-4). Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; v_has boolean;
  owned constant jsonb := '{
    "public.zella_business_time_text(uuid,timestamp with time zone,boolean)": "f0f484ff5d3feca4811281b9ac7a1171",
    "public.zella_extra_line_audit(billing_extra_lines,text,text,jsonb)": "bd2c8183cc5c8491cceb920f365fd708",
    "public.zella_extra_line_begin(uuid)": "2f04981582edfc0397c520e6ef19fcb4",
    "public.zella_extra_line_decide(uuid,boolean,text)": "ffa6da0103f9fe1a2d182d48c471f1c3",
    "public.zella_extra_line_end(uuid,text)": "d539c9d572e4e5e1d2494cb4650f71cc",
    "public.zella_extra_line_expire_due()": "1f40db5171934fe4b4ccf2891ffcebdd",
    "public.zella_extra_line_invoice_trg()": "b59ca9cc3b0210275641764de0a9767f",
    "public.zella_extra_line_label(billing_extra_lines)": "313c38ef2bfcec8c10b630b93e9af88f",
    "public.zella_extra_line_location_trg()": "f6d62475c8e30f45fd6a57a128aedc05",
    "public.zella_extra_line_next(uuid)": "e8aa45506360856fb396132c4436a2b5",
    "public.zella_extra_line_refund_late(uuid,jsonb,jsonb,text)": "dea23097fe31b6d521ec5280b4f5a6f1",
    "public.zella_extra_line_withdraw(uuid,text)": "6475850693d122eaab602901ad7b01d8",
    "public.zella_extra_lines_requested(integer)": "ec0de25df83dea33897bf54856d6a082",
    "public.zella_extra_monthly_total(uuid)": "a1d639da6969213f607548555b099e83",
    "public.zella_extra_number_price(uuid)": "d66d7de5787d35982d07f12f3bf590a3",
    "public.zella_extra_number_release(uuid,text)": "24232e55f459eb895e75e22182513e7c",
    "public.zella_extra_number_request(uuid,uuid,text)": "871c7905b0ca9d15d0bd348c58e7b5f8",
    "public.zella_owner_extra_line_cancel(uuid,uuid)": "c3ce3a2ebdcc9e492a6f20af45e95a22",
    "public.zella_owner_extra_line_confirm(uuid,uuid)": "d4c09131013f6e60d687fec1aaf9629b",
    "public.zella_owner_extra_line_refresh(uuid,uuid)": "6954a03643c8493d506cf566add47f4e",
    "public.zella_owner_extra_line_retry(uuid,uuid)": "252e5c3d4f5196d348c44cc37ea25406",
    "public.zella_owner_extra_lines(uuid)": "5874e40d83783f223efe3c3e0c5ce619",
    "public.zella_stripe_after_extra_preview(billing_outbox)": "3587944c06c8b1ecc11980c344499870",
    "public.zella_stripe_after_extra_price(billing_outbox)": "ceb8ffa35473de7463686c6a6930d49e",
    "public.zella_stripe_after_extra_update(billing_outbox)": "8168dc9ccd1c45119e0a342e6418ee3b",
    "public.zella_stripe_after_extra_void(billing_outbox)": "21e2c7371b530b45f94c617ab5c13396",
    "public.zella_stripe_failed_extra_pay(billing_outbox)": "e809d402e93f4c09aede89d6e14719c3",
    "public.zella_stripe_failed_extra_preview(billing_outbox)": "b87220c8cce687a22f1a56288ce071f8",
    "public.zella_stripe_failed_extra_price(billing_outbox)": "5611e6d8ecd54f15e0e0e55b2b0b2151",
    "public.zella_stripe_failed_extra_update(billing_outbox)": "43ee8c40467d82bb8917c9d6abd2088a",
    "public.zella_stripe_grant_extra_line(jsonb,jsonb)": "294fb958ef93bb5177a4947f3a3af74a"
  }';
  known constant jsonb := '{
    "public.zella_location_request_decide(uuid,boolean,text)": ["0adc52db4b28a5386b83f18d55e94f0b", "faa35ef93d86086ccf8f3f3918f2552c"],
    "public.zella_stripe_bind_lines(jsonb,uuid)": ["d20af37d876578dbdd72a9d8e5ed37cf", "aae29e690f5469f1118b9f83cbe47495"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["c9b70ddd6dfdf324e93d3f2aa79d7ab4", "2fb9b5068310359f6e63b2188a26b961"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["cd6b54170113960f975f2a5a9b9a1006", "fb36544d84d2ebdba043712a3d506212"],
    "public.zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)": ["8b29e15953f994f65f949e655af1c7b1", "a20c53a31d29fd9a6c5562e1936f0edf"]
  }';
  renamed constant jsonb := '{
    "zella_stripe_grant_subscription_update(jsonb,jsonb)": ["zella_stripe_grant_plan_change_paid", "84cc70fdbb9213ebb797c61042ebb9e2", "530d6d5e482dad424605ddd0c4eb1dab", "9c569e3284c13cd3c2df0f028e9d57c3"],
    "zella_stripe_on_customer_subscription_pending_update_expired(billing_events,jsonb)": ["zella_stripe_pending_expired_plan_change", "8827b643e7c370b4ca010a0615481cf2", "c2080c292a7512af913201576d601f82", "45c0268b93853667604b964a7cc7e66a"]
  }';
begin
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_location_number_billing.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a known version', s; end if;
    -- the original that will be put back must be the version this file replaced, checked before anything changes (the
    -- archive is kept when it isn't)
    if d = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_location_number_billing' and a.signature = s
                                               and a.definition_md5 = known -> s ->> 0 and md5(a.definition) = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing or not the version zella_location_number_billing.sql replaced', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(renamed) loop
    if to_regprocedure('public.' || (renamed -> s ->> 0) || substring(s from '\(.*\)$')) is not null then
      if md5(pg_get_functiondef(('public.' || (renamed -> s ->> 0) || substring(s from '\(.*\)$'))::regprocedure)) <> renamed -> s ->> 2
         or md5(pg_get_functiondef(('public.' || s)::regprocedure)) <> renamed -> s ->> 3 then
        raise exception 'ROLLBACK_DRIFT: % is not the version zella_location_number_billing.sql made', s;
      end if;
    elsif md5(pg_get_functiondef(('public.' || s)::regprocedure)) <> renamed -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: public.% is not a known version', s;
    end if;
  end loop;
  if to_regclass('public.billing_extra_lines') is not null then
    lock table public.billing_extra_lines in access exclusive mode;   -- held until commit: no row can be added before the drop
    execute 'select exists (select 1 from public.billing_extra_lines)' into v_has;
    if v_has then raise exception 'ROLLBACK_HAS_DATA: extra lines exist; a person decides what to keep'; end if;
  end if;
  if to_regclass('cron.job') is not null then   -- read cron.job only once it is known to exist
    if exists (select 1 from cron.job where jobname = 'zella_extra_line_expire_due') then
      perform cron.unschedule('zella_extra_line_expire_due');
    end if;
  end if;
  drop trigger if exists zella_extra_line_invoice on public.billing_invoices;
  drop trigger if exists zella_extra_line_location on public.locations;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_location_number_billing' and signature = s);
    end if;
  end loop;
  for s in select jsonb_object_keys(renamed) loop
    if to_regprocedure('public.' || (renamed -> s ->> 0) || substring(s from '\(.*\)$')) is not null then
      execute format('drop function public.%s', s);
      execute format('alter function public.%s rename to %I', (renamed -> s ->> 0) || substring(s from '\(.*\)$'), split_part(s, '(', 1));
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_location_number_billing';
end $$;
drop table if exists public.billing_extra_lines;
commit;
