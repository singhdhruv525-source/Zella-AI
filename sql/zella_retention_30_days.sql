-- Zella Voice: a canceled business's data is deleted 30 days after cancellation, and call recordings are kept 30 days
-- (owner decisions of 13 Dec 2026, D-291; ZELLA_VOICE_RULES.md PRV-4). Transcripts stay 90 days (PRV-4).
-- Safe to run twice. Never production without the owner's approval (NN-4). Rollback:
-- sql/rollback/zella_retention_30_days_rollback.sql. Tests: tests/retention_30_days/run.sh (ISOLATED copy only).
--
-- WHAT CHANGES (DB-1)
--   Canceled business (D-291, first decision):
--   1. platform_settings retention_days: 30 (was 90, or no row, which meant 90). It sets retention_until when a business
--      is canceled from now on.
--   2. zella_business_before_trigger: with no retention_days row, retention_until is cancelled_at + 30 days (was 90).
--   3. zella_business_lifecycle_trigger: the "Your records are kept until <date>" notice falls back to now() + 30 days
--      (was 90). Accepts production's version and sql/zella_money_dates.sql's (built, not applied).
--   4. data_retention_policies cancelled_business: the note says "retention_days, 30 today" (the period is already 30).
--   Call recordings (D-291, second decision):
--   5. data_retention_policies call_recordings: 30 days (was 90 since sql/zella_privacy_retention.sql, 18 Nov 2026), with
--      a note saying so. zella_retention_auto_run reads this period, so its recordings window becomes 30 days; the
--      function itself is unchanged. call_transcripts stays 90.
--   Both:
--   6. legal_documents: a new privacy draft 0.2, the 0.1 draft with two lines changed: "a. Call recordings: 30 days ...
--      Call transcripts: 90 days ..." and "e. When a business cancels, its records are kept for 30 days and then
--      removed." 0.1 stays as it is (owners may have accepted it). zella_legal_current('privacy') gives the newest draft,
--      so 0.2 is shown from now on. Still a draft for owner and legal review.
--
-- WHAT DOES NOT CHANGE
--   - Businesses already canceled keep their retention_until (no row of businesses is written). The owner decides
--     whether those are shortened.
--   - No recording, transcript, message, audit row, document or legal hold is changed or deleted. The legal status of
--     every period stays as it is, and so does retention_purge_enabled: automatic deletion stays off until legal review.
--     This file refuses (DELETION_WOULD_START) if the recordings period is legally approved while the purge switch is
--     on, since shortening it would then delete recordings 30 to 90 days old on the next run.
--   - Transcripts (90 days), message bodies (2 years), audit and security logs (7 years), verification documents.
--   - No grant, policy, table or column changes.
--
-- WHO CAN DO WHAT AFTER IT: unchanged. Only a Zella Voice owner changes a retention period (zella_retention_policy_set)
-- or the purge switch; admins with the settings permission change retention_days, as before.
--
-- VERSION GUARD (DB-3): each item must be production's version (sql/MANIFEST, checked on tests/lib/build_live.sh's
-- copy on 13 Dec 2026) or this file's, otherwise VERSION_MISMATCH and nothing changes:
--   zella_business_before_trigger      md5(prosrc) 8ac378f4d85d8680cd85714ec2745bad -> 5df7e35909ad084ea7cb73ba95984c08
--   zella_business_lifecycle_trigger   md5(prosrc) 3047795f461cf060dd97483f35419d61 -> ed716323bbc442ac77b735ca6ef0e2f5
--                       (zella_money_dates's)       346a04d1efad11eae8d362f9e7483789 -> 128d6cc30d2786b057fc54f3da860bbc
--   retention_days     no row, 90 or 30 (any other value: the owner set it; this file refuses)
--   the two policy rows and the privacy drafts: exactly the values below.
-- The values replaced are kept once in zella_migration_values (sql/zella_privacy_retention.sql's table), so the rollback
-- puts back exactly what was there.
--
-- VERIFY: select value from platform_settings where key = 'retention_days';  -- 30
--   select data_class, days, note from data_retention_policies where data_class in ('cancelled_business', 'call_recordings', 'call_transcripts');
--   select zella_legal_current('privacy') ->> 'version';  -- 0.2
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  c_cb_old constant text := 'The whole business, after a final export offer. Never earlier than its retention date (retention_days, 90 today).';
  c_cb_new constant text := 'The whole business, after a final export offer. Never earlier than its retention date (retention_days, 30 today).';
  c_rec_old constant text := 'Owner decision 18 Nov 2026: 90 days, deleted automatically (zella_retention_auto_run). D-13, D-27. Recording is off until legal review, so there are none yet.';
  c_rec_new constant text := 'Owner decision 13 Dec 2026: 30 days, as PRV-4 says (was 90 from 18 Nov 2026), deleted automatically (zella_retention_auto_run). D-13, D-27. Recording is off until legal review, so there are none yet.';
  c_a_old constant text := 'a. Call recordings and transcripts: 90 days after the call, then deleted automatically.';
  c_a_new constant text := 'a. Call recordings: 30 days after the call, then deleted automatically. Call transcripts: 90 days after the call, then deleted automatically.';
  c_e_old constant text := 'e. When a business cancels, its records are kept for 90 days and then removed.';
  c_e_new constant text := 'e. When a business cancels, its records are kept for 30 days and then removed.';
  c_priv_01 constant text := '92241f234e02ac6f01bd205cbcbe2062';
  c_priv_02 constant text := 'b0248ada9cb3ffb5364335763a8a99c0';
  -- function: [source hash, target hash, source text, target text] pairs
  fns constant jsonb := jsonb_build_array(
    jsonb_build_array('public.zella_business_before_trigger()', '8ac378f4d85d8680cd85714ec2745bad', '5df7e35909ad084ea7cb73ba95984c08',
      $s$where key = 'retention_days'), 90);$s$, $t$where key = 'retention_days'), 30);$t$),
    jsonb_build_array('public.zella_business_lifecycle_trigger()', '3047795f461cf060dd97483f35419d61', 'ed716323bbc442ac77b735ca6ef0e2f5',
      $s$coalesce(new.retention_until, now() + interval '90 days')$s$, $t$coalesce(new.retention_until, now() + interval '30 days')$t$),
    jsonb_build_array('public.zella_business_lifecycle_trigger()', '346a04d1efad11eae8d362f9e7483789', '128d6cc30d2786b057fc54f3da860bbc',
      $s$coalesce(new.retention_until, now() + interval '90 days')$s$, $t$coalesce(new.retention_until, now() + interval '30 days')$t$));
  f jsonb; sig text; v_src text; v_ok boolean;
  s public.platform_settings; cb public.data_retention_policies; rec public.data_retention_policies; d01 public.legal_documents; d02 public.legal_documents;
begin
  if to_regclass('public.zella_migration_values') is null or to_regclass('public.data_retention_policies') is null
     or to_regclass('public.legal_documents') is null or to_regprocedure('public.zella_legal_current(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_data_retention.sql and sql/zella_privacy_retention.sql first)';
  end if;

  -- ---- check everything first (nothing changes on a mismatch)
  foreach sig in array array['public.zella_business_before_trigger()', 'public.zella_business_lifecycle_trigger()'] loop
    select prosrc into v_src from pg_proc where oid = to_regprocedure(sig);
    if v_src is null then raise exception 'VERSION_MISMATCH: % is missing', sig; end if;
    select bool_or(md5(v_src) in (x ->> 1, x ->> 2)) into v_ok from jsonb_array_elements(fns) x where x ->> 0 = sig;
    if not v_ok then raise exception 'VERSION_MISMATCH: % is not the version this file was written against', sig; end if;
  end loop;
  -- the rows this file reads and writes, and the purge switch, are locked first (FOR UPDATE), so none of them can change
  -- between the checks below and the writes (CodeAnt on #813): the switch can't go on, nor the recordings period be
  -- approved, after the DELETION_WOULD_START check
  perform 1 from public.platform_settings where key in ('retention_days', 'retention_purge_enabled') order by key for update;
  perform 1 from public.data_retention_policies where data_class in ('call_recordings', 'cancelled_business') order by data_class for update;
  perform 1 from public.legal_documents where kind = 'privacy' order by version for update;
  select * into s from public.platform_settings where key = 'retention_days';
  if s.key is not null and s.value not in ('90'::jsonb, '30'::jsonb) then
    raise exception 'VERSION_MISMATCH: retention_days is % (not 90 or 30): someone set it; ask the owner', s.value;
  end if;
  select * into cb from public.data_retention_policies where data_class = 'cancelled_business';
  if cb.data_class is null or cb.days <> 30 or coalesce(cb.note, '') not in (c_cb_old, c_cb_new) then
    raise exception 'VERSION_MISMATCH: the cancelled_business period is not 30 days with the note this file knows';
  end if;
  select * into rec from public.data_retention_policies where data_class = 'call_recordings';
  if rec.data_class is null or not ((rec.days = 90 and rec.note = c_rec_old) or (rec.days = 30 and rec.note = c_rec_new)) then
    raise exception 'VERSION_MISMATCH: the call_recordings period is not the one this file knows (90 days, note of 18 Nov 2026)';
  end if;
  if rec.days = 90 and rec.legal_status = 'approved'
     and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'retention_purge_enabled'), false) then
    raise exception 'DELETION_WOULD_START: recordings are legally approved and the purge switch is on; shortening the period would delete recordings 30 to 90 days old. Ask the owner';
  end if;
  if (select count(*) from public.legal_documents where kind = 'privacy' and version not in ('0.1', '0.2')) > 0
     or exists (select 1 from public.legal_documents where kind = 'privacy' and status = 'published') then
    raise exception 'VERSION_MISMATCH: there is a privacy policy version this file does not know (or a published one)';
  end if;
  select * into d01 from public.legal_documents where kind = 'privacy' and version = '0.1';
  if d01.id is null or md5(d01.body) <> c_priv_01 or d01.status <> 'draft' then
    raise exception 'VERSION_MISMATCH: the privacy draft 0.1 is not the text this file was written against';
  end if;
  if md5(replace(replace(d01.body, c_a_old, c_a_new), c_e_old, c_e_new)) <> c_priv_02 then
    raise exception 'VERSION_MISMATCH: the privacy draft 0.1 lines this file changes are not there';
  end if;
  select * into d02 from public.legal_documents where kind = 'privacy' and version = '0.2';
  if d02.id is not null and (md5(d02.body) <> c_priv_02 or d02.status not in ('draft', 'retired')) then
    raise exception 'VERSION_MISMATCH: a different privacy draft 0.2 already exists';
  end if;

  -- ---- what was there, kept once (a second run finds the rows already there and keeps the first values)
  insert into public.zella_migration_values (migration, key, value) values
    ('zella_retention_30_days', 'setting:retention_days', case when s.key is null then '{"absent": true}'::jsonb else to_jsonb(s) - 'key' end),
    ('zella_retention_30_days', 'policy:cancelled_business', to_jsonb(cb)),
    ('zella_retention_30_days', 'policy:call_recordings', to_jsonb(rec))
  on conflict (migration, key) do nothing;

  -- ---- 1. the setting
  insert into public.platform_settings (key, value, updated_at) values ('retention_days', '30'::jsonb, now())
  on conflict (key) do update set value = '30'::jsonb, updated_at = now() where public.platform_settings.value is distinct from '30'::jsonb;

  -- ---- 2, 3. the two triggers' fallbacks
  for f in select x from jsonb_array_elements(fns) x loop
    sig := f ->> 0;
    select prosrc into v_src from pg_proc where oid = to_regprocedure(sig);
    if md5(v_src) = f ->> 1 then
      if md5(replace(v_src, f ->> 3, f ->> 4)) <> f ->> 2 then raise exception 'VERSION_MISMATCH: %', sig; end if;
      execute replace(pg_get_functiondef(to_regprocedure(sig)), f ->> 3, f ->> 4);
    end if;
  end loop;

  -- ---- 4, 5. the periods
  update public.data_retention_policies set note = c_cb_new, updated_at = now() where data_class = 'cancelled_business' and note = c_cb_old;
  update public.data_retention_policies set days = 30, note = c_rec_new, updated_at = now() where data_class = 'call_recordings' and days = 90;

  -- ---- 6. the privacy draft 0.2
  if d02.id is null then
    insert into public.legal_documents (kind, version, title, body, status, requires_acceptance)
    values ('privacy', '0.2', d01.title, replace(replace(d01.body, c_a_old, c_a_new), c_e_old, c_e_new), 'draft', d01.requires_acceptance);
  elsif d02.status = 'retired' then
    update public.legal_documents set status = 'draft', updated_at = now() where id = d02.id;
  end if;
end $$;
commit;
