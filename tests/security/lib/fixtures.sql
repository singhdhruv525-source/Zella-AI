-- Shared fixture helpers for tests/security/*_test.sql (\ir lib/fixtures.sql). Test data only, in the isolated database.
-- They make the state production requires of real people and businesses, so a test reaches the check it was written for.
-- They never switch a rule off: every guard stays on and still applies to the rows made here.
-- Each works on both databases the suite runs on: sql/baseline plus the MIGRATIONS list, and production's state.

-- An account whose email address the auth provider verified: what zella_platform_admin_email_check and
-- zella_session_proved_email look for. A confirmed date on auth.users alone is not proof (sql/zella_review_sql_fixes.sql).
create or replace function pg_temp.verified_email(p_user uuid) returns void language sql as $$
  insert into auth.identities (user_id, provider, email, identity_data)
  select u.id, 'email', u.email, jsonb_build_object('sub', u.id, 'email', u.email, 'email_verified', true)
    from auth.users u where u.id = p_user;
$$;

-- The claims of a real signed in session: a stored session of that person, their address, and how they signed in.
create or replace function pg_temp.session_claims(p_user uuid, p_method text, p_aal text default 'aal1') returns jsonb language sql as $$
  with s as (insert into auth.sessions (user_id) values (p_user) returning id)
  select jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal, 'session_id', s.id,
           'email', (select email from auth.users where id = p_user),
           'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', extract(epoch from now())::bigint))) from s;
$$;

-- The industry with this slug, open to businesses. Production has its own rows (a new one would clash), and a business can
-- only be in a launched industry (zella_business_industry_gate); healthcare and dental are closed there, so the test opens
-- them in its own copy. Returns the industry's real id.
create or replace function pg_temp.open_industry(p_slug text, p_name text) returns uuid language plpgsql as $$
declare v uuid;
begin
  select id into v from public.industries where slug = p_slug;
  if v is null then insert into public.industries (name, slug) values (p_name, p_slug) returning id into v; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then
    execute 'update public.industries set launch_state = ''launched'' where id = $1' using v;
  end if;
  return v;
end $$;

-- A plan for a business, where this database has plans.
create or replace function pg_temp.on_plan(p_business uuid, p_tier text) returns void language plpgsql as $$
begin
  if to_regclass('public.business_plans') is null then return; end if;
  execute 'insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
           select $1, 1, $2, ''monthly'', 109900, 0, 1750, 1750, 5000, 10, 3, 3, array[''en''], ''zsec-plan-'' || $1, ''x'', (select version from public.pricing_catalog_versions where is_current)'
    using p_business, p_tier;
end $$;

-- Call recordings and transcripts kept for a business, where this database has that rule (zella_recording_effective,
-- D-294, D-304): counsel's approval and wording saved, Vapi's copies deleted on time, and a plan that includes them.
-- Without this a transcript is never stored, so nothing about who may read one would be tested.
create or replace function pg_temp.keeps_transcripts(p_business uuid) returns void language plpgsql as $$
begin
  if to_regprocedure('public.zella_recording_effective(uuid)') is null then return; end if;
  perform set_config('zella.recording_legal', 'on', true);
  insert into public.platform_settings (key, value) values ('recording_legal_approved', 'true'), ('vapi_deletion_live', 'true'), ('recording_disclosure_text', '"This call is recorded."')
    on conflict (key) do update set value = excluded.value;
  perform pg_temp.on_plan(p_business, 'apex');
  execute 'insert into public.business_recording_policies (business_id, recording_on, reason) values ($1, true, ''security test'') on conflict (business_id) do update set recording_on = true' using p_business;
end $$;
