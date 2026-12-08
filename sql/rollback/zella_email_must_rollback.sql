-- Rollback of sql/zella_email_must.sql: restores the three replaced functions exactly (from the archive) and the
-- queue's code checks, drops the twelve triggers, the new functions and the hourly privacy sweep.
-- Refuses (ROLLBACK_BLOCKED) once a Must or usage email (M or U code) is in the queue: those rows are the record of what
-- was sent and the older code check can't hold them; roll forward instead. Refuses (ROLLBACK_DRIFT) if a function that
-- file made or replaced has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses, business_members, platform_settings and ai_agent_configs carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  owned constant jsonb := '{
    "public.zella_business_email(uuid,text,text,jsonb,jsonb)": "f9d61af903511d6b1ba281d578fde579",
    "public.zella_email_call_route_trg()": "109088e00f5ee79a96f92d1eba7e9214",
    "public.zella_email_default_voice()": "1e39de956c94c595c33eae826584301a",
    "public.zella_email_default_voice_trg()": "7d94a29cd7f5bdc441a77c13bb04236f",
    "public.zella_email_export_trg()": "5adfddb0f99bc84787294f3e2acc15d2",
    "public.zella_email_failed(uuid,text)": "aaf2be8ae5ee650766ba380a3bfd5d1a",
    "public.zella_email_invitation_trg()": "78f3fd8fa2bcab490a2c287dc0a73e6f",
    "public.zella_email_language_words(text,text[])": "0ca6f8094ddd96d0c9ab781bf20f5643",
    "public.zella_email_languages_trg()": "7e9333ec383952727aab024bc6944c60",
    "public.zella_email_message_only_trg()": "4b6fc4b408c41045500f986abdcebdd9",
    "public.zella_email_number_words(text)": "5497ab89c4f02f7bb38d71870f61678d",
    "public.zella_email_people(uuid,text[],uuid)": "f9585a8782e2d3c79a52c91cc8171369",
    "public.zella_email_person(uuid,uuid)": "1389000654134a53a974a1b178cb5c86",
    "public.zella_email_privacy_due_sweep()": "9a1b28ba0c8783e17ce834c3166e86e3",
    "public.zella_email_reserve_trg()": "72780db58b69622db6d67c1eaaa01103",
    "public.zella_email_role_trg()": "6dee1617ab1a9aaf24ad2062c7f80f31",
    "public.zella_email_suspension_trg()": "b3850e20d65ec7b418300c8a44551d41",
    "public.zella_email_voice_name(text)": "68c0c678f54bf78cfcbc02e20c45f5e7",
    "public.zella_email_voice_trg()": "fa29fa89bb7bd4b9c1691087907916ce"
  }';
  known constant jsonb := '{
    "public.zella_billing_email_claim(integer)": ["35e78a1eb480b1b820a4a96a829fdbb8", "70baac4dfaf5934d691db079e82bcb08"],
    "public.zella_billing_usage_email_trg()": ["e7b79085e5a2c83f7079b4b31757cc0e", "db3070b256f56b76628f714a52f79b95"],
    "public.zella_location_when(timestamp with time zone,text)": ["989aa29e2ea0ef22a37c243d143f20f8", "3d138356ed9eddf2da61cc8caa498171"]
  }';
begin
  if exists (select 1 from public.billing_email_intents where code ~ '^(M[0-9]{1,2}|U[1-4])$') then
    raise exception 'ROLLBACK_BLOCKED: Must or usage emails are in the queue; roll forward instead';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_email_must.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a known version', s; end if;
  end loop;
  if to_regclass('cron.job') is not null then   -- read cron.job only once it is known to exist
    if exists (select 1 from cron.job where jobname = 'zella_email_privacy_due_sweep') then
      perform cron.unschedule('zella_email_privacy_due_sweep');
    end if;
  end if;
  drop trigger if exists zella_email_message_only on public.business_message_only;
  drop trigger if exists zella_email_suspension on public.businesses;
  drop trigger if exists zella_email_role on public.business_members;
  drop trigger if exists zella_email_export on public.business_export_jobs;
  drop trigger if exists zella_email_reserve on public.allowance_buckets;
  drop trigger if exists zella_email_languages on public.business_languages;
  drop trigger if exists zella_email_call_route on public.ai_agent_configs;
  drop trigger if exists zella_email_invitation on public.business_invitations;
  drop trigger if exists zella_email_voice on public.business_voice;
  drop trigger if exists zella_email_default_voice on public.platform_settings;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_email_must' and signature = s);
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null then execute format('drop function %s', s::regprocedure); end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_email_must';
  alter table public.billing_email_intents drop constraint if exists billing_email_intents_code_check;
  alter table public.billing_email_intents add constraint billing_email_intents_code_check check (code ~ '^([A-I][0-9]{1,2}|P[0-9]{1,2}|S7)$');
  alter table public.billing_email_intents drop constraint if exists billing_email_intents_dedupe_key_check;
  alter table public.billing_email_intents add constraint billing_email_intents_dedupe_key_check check (dedupe_key ~ '^email:([A-I][0-9]{1,2}|P[0-9]{1,2}|S7):' and length(dedupe_key) <= 250);
end $$;
commit;
