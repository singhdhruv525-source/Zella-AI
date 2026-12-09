-- Zella Voice: a business links its Google Business Profile only by its owner signing in to Google (owner decisions
-- D-87 and D-90, 4 Dec 2026; plan docs/plans/2026-12-04-google-profile-sign-in.md (pull request #265), approved by the owner; replaces the
-- approach of PR #212). Database part only (PR 1 of 4): no Google call, no secret, reviews_live stays off.
--
-- Why: review_sources held Google account and location numbers typed by an owner or admin, checked only for format,
-- and Zella Voice's one Google login read and replied for every business. One business could enter another's location
-- (NN-1, TEN-4, TEN-11). Now:
--   * Who: only the business's active owner, with the two-step sign-in where they set it up, for an active business
--     (D-90.1). Never admins, managers, staff, viewers or Zella Voice staff.
--   * Sign-in state: oauth_states takes a new provider "google_profile" (zella_oauth_state_issue: one exact edit,
--     archived first); the existing once, unexpired, same person, business and provider rule applies.
--   * Token: google_profile_connections (one per business) keeps a hash of Google's account id, the Google email, the
--     state and the name of a Vault secret; the refresh token is only in Vault (SEC-1, SEC-2). It is saved only for the
--     sign-in it came from: a state the same owner used up for the same business, started after the business last
--     disconnected Google, so a sign-in still finishing when the owner disconnects never connects again (STALE_SIGN_IN).
--     Each sign-in gets its own sign_in_id; the worker names it when Google refuses that token, and a refusal for an
--     earlier sign-in's token changes nothing ("stale").
--   * Location list: google_profile_candidates, saved by the server from the owner's own token, 30 minutes; a pick can
--     be linked only when Google verified the profile and the person is its owner or manager in Google (D-90.5).
--   * One business per location: a unique index over verified links; a second business is refused
--     (LOCATION_LINKED_ELSEWHERE, answered, not raised, so its audit row and the team's alert are kept) (TEN-5, TEN-10).
--   * The worker (n8n Review Replies) fetches, posts and gets a token only for a verified link whose connection is
--     connected, and posts a reply only to the location its review came from (reviews.google_location_id) (TEN-13).
--     A fetch's reviews are recorded only under the claim it was made with, for the location it was made for
--     (zella_review_ingest_for; zella_review_ingest no longer records anything): a fetch that finishes after the owner
--     linked another profile changes nothing (CodeAnt nitpick on #267), and only reviews that name the claimed location
--     are kept (tenant review of #270). Each fetch starts from the newest reviews and pages back only until it meets
--     reviews already read (review_sources.fetch_seen_until, the newest update time read; backend review of #270).
--   * Five failed fetches in a row stop the link ("error"): nothing is fetched or posted for it until the owner links a
--     profile again, and its approved replies wait from then, as for a disconnected link (CodeAnt on #267).
--   * Approved replies wait while Google is disconnected or the link is stopped, and post if the same profile is linked
--     again; linking a different profile marks them "other_profile" at once; after google_reply_wait_days (7, owner
--     decision) they are marked "google_disconnected" by the daily job; the approved words stay (D-90.3, AUT-4).
--   * Old Google reviews keep an unknown origin: the old typed-in link can have changed since they came in, so the file
--     never guesses their location. An approved reply on one never posts; after the wait it is marked
--     "google_disconnected" (D-90.3, owner, 5 Dec 2026).
--   * The worker's final check just before it calls Google (zella_review_post_begin, server only, the dispatch
--     boundary, ARC-4): go only while its claim is current and the review's own location is the verified, connected
--     link. Disconnect, and Google refusing the sign-in, void every claim that has not passed that check (back to
--     approved, attempt given back); one already past it may be at Google, keeps its claim and its result is recorded
--     as it is.
--   * Old typed-in links stay, marked unverified and inert, with one audit row and one owner alert each; nothing is
--     deleted. zella_review_source_save no longer takes typed numbers (USE_GOOGLE_SIGN_IN) and signed-in people lose it.
--   * Audit rows never hold a token or a full email (DB-13); disconnect hands the token back once so the edge function
--     can revoke it at Google; a failed revoke is audited and alerted.
-- Changed in place (each archived in zella_function_archive first, and only from production's version, DB-3):
--   zella_oauth_state_issue (production's 26d8f971..., or sql/zella_business_email_mailbox.sql's 3c293bb1..., which is
--   built, not applied), zella_review_claim_fetch, zella_review_claim_posts (production's 80818e86..., or
--   sql/zella_payment_stop_sends.sql's cf902679... (#682, earlier in the order), whose changes are kept), zella_review_work_waiting,
--   zella_reviews_list, zella_review_decide, zella_review_ingest, zella_review_source_save, zella_run_scheduled_job and
--   zella_run_schedule_group (the daily job zella_google_profile_expire_waiting added to both lists).
-- Production md5s: taken from a copy built by tests/lib/build_live.sh, which matched production's fingerprint
-- (sql/live/production.fingerprint, 256 of 256 groups) on 4 Dec 2026; confirm read only on production before applying.
-- Safe to run twice. Runs only at read committed, under the schema change lock.
-- Verify: tests/google_profile/run.sh. Rollback: sql/rollback/zella_google_profile_sign_in_rollback.sql (exact;
-- refuses while reviews_live is on; keeps connections and links once anyone connected).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md): read committed, then the project's schema change lock,
-- before the version checks, so they read what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- then each lock it needs on production's tables is waited for at most 2 seconds: held elsewhere, the file stops with
-- nothing changed and is run again, never a queue of the app's reads behind its waiting lock (reviewer P3 on #267)
set local lock_timeout = '2s';

-- each changed function is either an original it was made from or this file's version paired with it, and its archive
-- row must agree (backend review of #267, as #291): this file's version only with its paired original archived whole
-- (stored md5 and text md5 both that original), so the rollback can put it back; an original only with no archive row,
-- or one that is exactly it. Anything else is refused (VERSION_MISMATCH), never kept by "on conflict do nothing".
-- Returns true when the function is already this file's version; with p_insert it archives an original first.
-- Session only (pg_temp), dropped before commit.
create function pg_temp.zgp_archive(p_sig text, p_base text[], p_mine text[], p_insert boolean) returns boolean
language plpgsql as $fn$
declare v_cur text; v_def text; a_txt text; a_md5 text; v_have boolean; k integer;
begin
  if to_regprocedure(p_sig) is null then raise exception 'VERSION_MISMATCH: % is missing', p_sig; end if;
  v_def := pg_get_functiondef(p_sig::regprocedure); v_cur := md5(v_def);
  select md5(definition), definition_md5 into a_txt, a_md5 from public.zella_function_archive
   where migration = 'zella_google_profile_sign_in' and signature = p_sig;
  v_have := found;
  k := array_position(p_mine, v_cur);
  if k is not null then
    if not v_have or a_txt is distinct from p_base[k] or a_md5 is distinct from p_base[k] then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or not the version it was made from (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_google_profile_sign_in)', p_sig, a_md5, a_txt;
    end if;
    return true;
  end if;
  if array_position(p_base, v_cur) is null then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', p_sig, v_cur;
  end if;
  if v_have and (a_txt is distinct from v_cur or a_md5 is distinct from v_cur) then
    raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its current version (stored md5 %, text md5 %). Ask the owner before clearing it (migration zella_google_profile_sign_in)', p_sig, a_md5, a_txt;
  end if;
  if p_insert and not v_have then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_google_profile_sign_in', p_sig, v_def, v_cur);
  end if;
  return false;
end $fn$;

-- ---------------------------------------------------------------- 0. everything is checked before anything changes
do $$
declare r record; v text;
begin
  if to_regclass('public.review_sources') is null or to_regclass('public.reviews') is null or to_regclass('public.oauth_states') is null
     or to_regclass('public.zella_function_archive') is null or to_regclass('public.zella_migration_values') is null
     or to_regprocedure('vault.create_secret(text,text,text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_can(text)') is null or to_regprocedure('public.zella_can_manage(uuid)') is null
     or to_regprocedure('public.zella_notify_owners(uuid,text,text,text,text,text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_reviews.sql, sql/zella_oauth_states.sql and sql/zella_model_defaults.sql first)';
  end if;
  -- each function, and its archive row, as zgp_archive above: checked here, before anything changes
  for r in select * from (values
      ('public.zella_oauth_state_issue(text,uuid,uuid,text,integer)', array['26d8f9711f20f6cef0b889c5848cac16', '3c293bb1bf7ccf7dcd378e079467d1f0'], array['7e97f7aa8692087f41a58189db1b1801', '9383a831f71d847afa51975aeebde197']),
      ('public.zella_review_claim_fetch(integer)', array['dacc5e7c8b016b864e17ebbb33099704'], array['0c2bc4c3d33e269a256e59d559d0640c']),
      ('public.zella_review_claim_posts(integer)', array['80818e861c1ade88bfd03d448946d2bd', 'cf902679ce839cffc5ea888b39aa769f'], array['2083111e530b35cdefda3edf66b48a2a', '5e45ee97ac2b0990b5be47a3f36a65e0']),
      ('public.zella_review_work_waiting()', array['2324e46734388b42d264c2b15b7d6478'], array['25117bfa52396f0ef0e3e67eebc2de77']),
      ('public.zella_reviews_list(uuid,text)', array['e2786339cb0558569995b908ed0984e8'], array['9ffb157a6e96d5fd06d5764af51ada1f']),
      ('public.zella_review_decide(uuid,text,text)', array['3abc7388988bc67c6cec125d4bee4d86'], array['98977cad95f940dd14dac9499efbff34']),
      ('public.zella_review_ingest(uuid,integer,jsonb)', array['6a30e27a2bca2377eb3964298ae91109'], array['df98a4bf8ecb5bd80561cdf696978667']),
      ('public.zella_review_source_save(uuid,text,text,boolean)', array['66f5340d37049e59141bd049b417f0c9'], array['8f8344fd3be999bef6fc47bcb45424bd']),
      ('public.zella_run_scheduled_job(text)', array['d18b6abe08cff38711d23510e9597434'], array['11f98c25c79c4358e48068d89bb5c64a']),
      ('public.zella_run_schedule_group(text)', array['da0cd70442d60d9879d36205d50c5d96', 'd8d204d694f2626f2ad393affcff3ac7'], array['76930df8564d05d7cbb59d45511629e9', '4e1f925fbc5a1cc791a06dc276b558ed'])) t(sig, base, mine) loop
    perform pg_temp.zgp_archive(r.sig, r.base, r.mine, false);
  end loop;
  foreach v in array array['public.google_profile_connections', 'public.google_profile_candidates'] loop
    if to_regclass(v) is not null and obj_description(to_regclass(v), 'pg_class') is distinct from 'Zella Voice: Google profile sign-in v1 (sql/zella_google_profile_sign_in.sql)' then
      raise exception 'VERSION_MISMATCH: a different % already exists', v;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- 1. sign-in state for "google_profile"
do $$
declare v_def text;
begin
  v_def := (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.oauth_states'::regclass and conname = 'oauth_states_provider_check');
  if v_def is null then raise exception 'VERSION_MISMATCH: oauth_states_provider_check is missing'; end if;
  if v_def like '%google_profile%' then return; end if;
  insert into public.zella_migration_values (migration, key, value) values ('zella_google_profile_sign_in', 'oauth_states_provider_check', to_jsonb(v_def))
    on conflict do nothing;
  alter table public.oauth_states drop constraint oauth_states_provider_check;
  if v_def like '%gmail%' then
    alter table public.oauth_states add constraint oauth_states_provider_check check (provider in ('google', 'outlook', 'gmail', 'outlook_mail', 'google_profile'));
  else
    alter table public.oauth_states add constraint oauth_states_provider_check check (provider in ('google', 'outlook', 'google_profile'));
  end if;
end $$;

do $$
declare d text; n integer; a text; e text;
  sig constant text := 'public.zella_oauth_state_issue(text,uuid,uuid,text,integer)';
begin
  if pg_temp.zgp_archive(sig, array['26d8f9711f20f6cef0b889c5848cac16', '3c293bb1bf7ccf7dcd378e079467d1f0'],
                         array['7e97f7aa8692087f41a58189db1b1801', '9383a831f71d847afa51975aeebde197'], false) then return; end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = '26d8f9711f20f6cef0b889c5848cac16' then
    a := $a$p_provider not in ('google', 'outlook')$a$; e := $w$p_provider not in ('google', 'outlook', 'google_profile')$w$;
  else
    a := $a$p_provider not in ('google', 'outlook', 'gmail', 'outlook_mail')$a$; e := $w$p_provider not in ('google', 'outlook', 'gmail', 'outlook_mail', 'google_profile')$w$;
  end if;
  n := (length(d) - length(replace(d, a, ''))) / length(a);
  if n <> 1 then raise exception 'VERSION_MISMATCH: % anchor found % times', sig, n; end if;
  perform pg_temp.zgp_archive(sig, array['26d8f9711f20f6cef0b889c5848cac16', '3c293bb1bf7ccf7dcd378e079467d1f0'],
                              array['7e97f7aa8692087f41a58189db1b1801', '9383a831f71d847afa51975aeebde197'], true);
  execute replace(d, a, e);
  if md5(pg_get_functiondef(sig::regprocedure)) not in ('7e97f7aa8692087f41a58189db1b1801', '9383a831f71d847afa51975aeebde197') then
    raise exception 'VERSION_MISMATCH: % did not come out as this file''s version (md5 %)', sig, md5(pg_get_functiondef(sig::regprocedure));
  end if;
end $$;
comment on table public.oauth_states is 'Calendar, mailbox and Google profile sign ins started by calendar-connect, business-email and google-profile: single use, short lived, server only';

-- ---------------------------------------------------------------- 2. connections and the location list
create table if not exists public.google_profile_connections (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  google_subject_hash text not null check (google_subject_hash ~ '^[0-9a-f]{64}$'),
  google_email text check (google_email is null or (length(google_email) <= 320 and google_email ~ '^[^@[:space:]]+@[^@[:space:]]+$')),
  vault_secret_name text check (vault_secret_name is null or vault_secret_name ~ '^google_profile_[0-9a-f-]{36}$'),
  scopes text check (scopes is null or length(scopes) <= 1000),
  status text not null default 'connected' check (status in ('connected', 'needs_reconnect', 'disconnected')),
  last_error text check (last_error is null or last_error in ('invalid_grant', 'unauthorized')),
  connected_by uuid,
  connected_at timestamptz not null default now(),
  disconnected_at timestamptz,
  -- when the owner last disconnected; never cleared, so a sign-in started before it never connects (CodeAnt P1 on #267)
  last_disconnected_at timestamptz,
  -- a new value for every sign-in: the worker names it when Google refuses that sign-in's token (CodeAnt on #267)
  sign_in_id uuid not null default gen_random_uuid(),
  -- when the saved sign-in's state was issued: an older sign-in finishing later never replaces it (CodeAnt on #268)
  sign_in_started_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint google_profile_connections_one_per_business unique (business_id),
  constraint google_profile_connections_business_id_key unique (business_id, id)
);
comment on table public.google_profile_connections is 'Zella Voice: Google profile sign-in v1 (sql/zella_google_profile_sign_in.sql)';
alter table public.google_profile_connections add column if not exists last_disconnected_at timestamptz,
  add column if not exists sign_in_id uuid not null default gen_random_uuid(),
  add column if not exists sign_in_started_at timestamptz;
alter table public.google_profile_connections enable row level security;
revoke all on public.google_profile_connections from public, anon, authenticated;
grant all on public.google_profile_connections to service_role;
-- a connection deleted with its business (account deletion and business purge cascade it) takes its Vault refresh
-- token with it: never a token left in Vault with nothing naming it (CodeAnt on #267). Disconnect already deletes it
create or replace function public.zella_google_profile_connection_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.vault_secret_name is not null then delete from vault.secrets where name = old.vault_secret_name; end if;
  return null;
end $$;
revoke all on function public.zella_google_profile_connection_gone() from public, anon, authenticated, service_role;
drop trigger if exists zella_google_profile_connection_gone on public.google_profile_connections;
create trigger zella_google_profile_connection_gone after delete on public.google_profile_connections
  for each row execute function public.zella_google_profile_connection_gone();

create table if not exists public.google_profile_candidates (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  connection_id uuid not null,
  account_id text not null check (account_id ~ '^[0-9]{1,30}$'),
  location_id text not null check (location_id ~ '^[0-9]{1,30}$'),
  title text not null check (length(title) between 1 and 200),
  address_line text check (address_line is null or length(address_line) <= 300),
  google_verified boolean not null,
  google_role text not null check (google_role in ('primary_owner', 'owner', 'manager', 'site_manager', 'other')),
  expires_at timestamptz not null,
  created_at timestamptz not null default now(),
  constraint google_profile_candidates_connection_fkey foreign key (business_id, connection_id)
    references public.google_profile_connections (business_id, id) on delete cascade,
  constraint google_profile_candidates_one_location unique (connection_id, location_id)
);
comment on table public.google_profile_candidates is 'Zella Voice: Google profile sign-in v1 (sql/zella_google_profile_sign_in.sql)';
create index if not exists google_profile_candidates_business_idx on public.google_profile_candidates (business_id, connection_id);
alter table public.google_profile_candidates enable row level security;
revoke all on public.google_profile_candidates from public, anon, authenticated;
grant all on public.google_profile_candidates to service_role;
-- the two-step sign-in policy every table with row security carries (sql/zella_mfa_policy_gap.sql); grants nothing itself
do $$
declare t text;
begin
  foreach t in array array['google_profile_connections', 'google_profile_candidates'] loop
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = t and policyname = 'zella_mfa_required') then
      execute format('create policy zella_mfa_required on public.%I as restrictive for all to authenticated '
                     'using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- 3. links and reviews
alter table public.review_sources
  add column if not exists verification text not null default 'unverified',
  add column if not exists connection_id uuid,
  add column if not exists verified_at timestamptz,
  add column if not exists location_title text,
  add column if not exists waiting_since timestamptz;
alter table public.reviews add column if not exists google_location_id text;
-- when the worker passed the final check for its current claim (zella_review_post_begin): a claim with
-- post_sending_at >= post_claimed_at may already be at Google, so disconnect never voids it (ARC-4)
alter table public.reviews add column if not exists post_sending_at timestamptz;
-- each claim is its own random token, kept only as its hash, so a claim names one row of one business: a worker holding
-- business A's claim can never use it for business B, even when both were claimed in one batch (tenant review of #267,
-- TEN-13). The worker gets the token once, in the claim's answer.
alter table public.reviews add column if not exists post_claim_hash text;
alter table public.review_sources add column if not exists fetch_claim_hash text;
-- the newest update time of a review read for this link: the next fetch pages back only until it meets it, so it never
-- reads the whole history again (backend review of #270). Only from reviews kept, never lowered; cleared by every link
alter table public.review_sources add column if not exists fetch_seen_until timestamptz;
-- a regular fetch that filled its 4 pages before it met the reviews already read (owner P3 on #270): where it stopped
-- (Google's nextPageToken), and the newest update time read in that sweep. fetch_seen_until moves only when the sweep
-- meets what was read, so no review is skipped; the next fetch, due at once, carries on from the token. Cleared by a
-- completed sweep, a failed one and every link
alter table public.review_sources add column if not exists fetch_resume_token text;
alter table public.review_sources add column if not exists fetch_resume_mark timestamptz;
-- when Google last refused the page token a fetch carried on from: once, it starts again from the newest; again before a
-- sweep completes, it counts as a failed fetch, so a token Google keeps refusing never loops uncounted (backend review
-- of #270). Cleared by a completed sweep and every link
alter table public.review_sources add column if not exists fetch_restarted_at timestamptz;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'review_sources_verification_check' and conrelid = 'public.review_sources'::regclass) then
    alter table public.review_sources add constraint review_sources_verification_check check (verification in ('unverified', 'google_sign_in'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'review_sources_verified_connection_check' and conrelid = 'public.review_sources'::regclass) then
    alter table public.review_sources add constraint review_sources_verified_connection_check check (verification <> 'google_sign_in' or connection_id is not null);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'review_sources_location_title_check' and conrelid = 'public.review_sources'::regclass) then
    alter table public.review_sources add constraint review_sources_location_title_check check (location_title is null or length(location_title) <= 200);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'review_sources_connection_fkey' and conrelid = 'public.review_sources'::regclass) then
    alter table public.review_sources add constraint review_sources_connection_fkey foreign key (business_id, connection_id)
      references public.google_profile_connections (business_id, id) on delete set null (connection_id);
  end if;
  if not exists (select 1 from pg_constraint where conname = 'review_sources_fetch_resume_token_check' and conrelid = 'public.review_sources'::regclass) then
    alter table public.review_sources add constraint review_sources_fetch_resume_token_check
      check (fetch_resume_token is null or (length(fetch_resume_token) between 1 and 2048 and fetch_resume_token !~ '[[:cntrl:]]'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'reviews_google_location_id_check' and conrelid = 'public.reviews'::regclass) then
    alter table public.reviews add constraint reviews_google_location_id_check check (google_location_id is null or google_location_id ~ '^[0-9]{1,30}$');
  end if;
end $$;
create unique index if not exists review_sources_google_location_uq on public.review_sources (provider, location_id) where verification = 'google_sign_in';
create index if not exists review_sources_connection_idx on public.review_sources (connection_id) where connection_id is not null;

-- the location each Google review came from: set by zella_review_ingest_for from now on. Existing reviews are never filled
-- from their business's old typed-in link: it can have been changed since they came in, and a review keeps only
-- Google's review id, so their origin is unknown. An approved reply on one is never posted; after the wait it ends
-- "google_disconnected" (D-90.3, owner, 5 Dec 2026).

insert into public.platform_settings (key, value) values ('google_reply_wait_days', '7'::jsonb) on conflict (key) do nothing;

-- ---------------------------------------------------------------- 4. new functions
create or replace function public.zella_google_profile_mask_email(p_email text) returns text
language sql immutable security definer set search_path = public as $fn$
  select case when p_email is null or position('@' in p_email) < 2 then null
              else left(p_email, 1) || '***@' || split_part(p_email, '@', 2) end
$fn$;

-- the business's active owner (D-90.1); server checks pass the person explicitly
create or replace function public.zella_google_profile_owner_ok(p_user_id uuid, p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $fn$
  select p_user_id is not null and p_business_id is not null and exists (select 1 from public.business_members m
    where m.business_id = p_business_id and m.user_id = p_user_id and m.status = 'active' and m.role = 'owner')
$fn$;

-- the location a business may use now: an active, verified link whose connection is connected; null otherwise. A link
-- stopped after five failed fetches in a row ("error") is not usable: nothing is fetched or posted for it until the owner
-- links a profile again, so its approved replies wait and are marked after the wait, like a disconnected link's (CodeAnt
-- on #267, D-90.3)
create or replace function public.zella_google_profile_usable(p_business_id uuid) returns text
language sql stable security definer set search_path = public as $fn$
  select s.location_id from public.review_sources s
    join public.google_profile_connections c on c.business_id = s.business_id and c.id = s.connection_id and c.status = 'connected'
   where s.business_id = p_business_id and s.verification = 'google_sign_in' and s.status = 'active'
$fn$;

create or replace function public.zella_google_profile_can_connect(p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $fn$
  select coalesce(auth.uid() is not null and public.zella_mfa_satisfied()
    and public.zella_google_profile_owner_ok(auth.uid(), p_business_id)
    and exists (select 1 from public.businesses b where b.id = p_business_id and b.suspended_at is null and b.cancelled_at is null), false)
$fn$;

-- why a signed-in person may not connect, for google-profile's answer (CodeAnt on #268): the two-step sign-in is named
-- only to the active owner of an active business, never to someone who can't connect anyway
create or replace function public.zella_google_profile_connect_check(p_business_id uuid) returns text
language sql stable security definer set search_path = public as $fn$
  select case when auth.uid() is null or not public.zella_google_profile_owner_ok(auth.uid(), p_business_id) then 'not_allowed'
              when not exists (select 1 from public.businesses b where b.id = p_business_id and b.suspended_at is null and b.cancelled_at is null)
                then 'business_not_active'
              when not public.zella_mfa_satisfied() then 'two_step_required'
              else 'ok' end
$fn$;

-- server only (google-profile edge function, after zella_oauth_state_consume): store the token in Vault.
-- p_nonce_hash names the sign-in the token came from: its state, used up by this person for this business
create or replace function public.zella_google_profile_connection_save(p_user_id uuid, p_business_id uuid, p_google_subject text,
  p_google_email text, p_scopes text, p_refresh_token text, p_nonce_hash text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare v_name text; v_secret uuid; v_id uuid; v_had boolean; v_started timestamptz;
begin
  if not public.zella_google_profile_owner_ok(p_user_id, p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses b where b.id = p_business_id and b.suspended_at is null and b.cancelled_at is null) then
    raise exception 'BUSINESS_NOT_ACTIVE';
  end if;
  if coalesce(p_google_subject, '') !~ '^[A-Za-z0-9_.-]{1,255}$' or coalesce(length(p_refresh_token), 0) not between 10 and 4096
     or (p_google_email is not null and (length(p_google_email) > 320 or p_google_email !~ '^[^@[:space:]]+@[^@[:space:]]+$')) then
    raise exception 'BAD_REQUEST';
  end if;
  if not ('https://www.googleapis.com/auth/business.manage' = any (regexp_split_to_array(coalesce(p_scopes, ''), '[[:space:]]+'))) then
    raise exception 'SCOPE_MISSING';
  end if;
  perform 1 from public.businesses where id = p_business_id for update;   -- one sign-in at a time per business
  -- only for a sign-in started after the owner last disconnected: one whose state was used up just before a disconnect
  -- (its token exchange still running) never connects again afterwards (CodeAnt P1 on #267)
  select s.created_at into v_started from public.oauth_states s
   where s.nonce_hash = p_nonce_hash and s.user_id = p_user_id and s.business_id = p_business_id and s.provider = 'google_profile'
     and s.used_at is not null;
  -- nor one started before the sign-in saved now: an earlier sign-in whose token exchange finishes after a newer one
  -- saved never replaces it, and a sign-in saves once (CodeAnt on #268); under the business's row lock above
  if v_started is null or v_started <= coalesce((select greatest(c.last_disconnected_at, c.sign_in_started_at) from public.google_profile_connections c
                                                  where c.business_id = p_business_id), '-infinity'::timestamptz) then
    raise exception 'STALE_SIGN_IN';
  end if;
  v_name := 'google_profile_' || p_business_id::text;
  select id into v_secret from vault.secrets where name = v_name;
  if v_secret is null then perform vault.create_secret(p_refresh_token, v_name, 'Google Business Profile refresh token');
  else perform vault.update_secret(v_secret, p_refresh_token); end if;
  v_had := exists (select 1 from public.google_profile_connections where business_id = p_business_id);
  insert into public.google_profile_connections (business_id, google_subject_hash, google_email, vault_secret_name, scopes, status, connected_by, sign_in_started_at)
  values (p_business_id, encode(sha256(convert_to(p_google_subject, 'UTF8')), 'hex'), p_google_email, v_name, left(p_scopes, 1000), 'connected', p_user_id, v_started)
  on conflict (business_id) do update set google_subject_hash = excluded.google_subject_hash, google_email = excluded.google_email,
    vault_secret_name = excluded.vault_secret_name, scopes = excluded.scopes, status = 'connected', last_error = null,
    connected_by = excluded.connected_by, connected_at = now(), disconnected_at = null, sign_in_id = gen_random_uuid(),
    sign_in_started_at = excluded.sign_in_started_at, updated_at = now()
  returning id into v_id;
  -- every sign-in picks the profile again; until then approved replies wait (D-90.3)
  update public.review_sources set verification = 'unverified', connection_id = null, verified_at = null, claimed_at = null,
         waiting_since = coalesce(waiting_since, now()), updated_at = now()
   where business_id = p_business_id and verification = 'google_sign_in';
  delete from public.google_profile_candidates where business_id = p_business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, p_user_id, 'google_profile.connected', 'google_profile_connection', v_id,
          jsonb_build_object('google_email', public.zella_google_profile_mask_email(p_google_email), 'reconnect', v_had));
  return jsonb_build_object('connection_id', v_id);
end $fn$;

-- the location list for the owner's page; the server (no signed-in person) may read it for the edge function's answer
create or replace function public.zella_google_profile_candidates(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
begin
  if auth.uid() is not null then
    if not public.zella_google_profile_owner_ok(auth.uid(), p_business_id) then raise exception 'NOT_ALLOWED'; end if;
    if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  elsif coalesce(auth.jwt() ->> 'role', '') in ('anon', 'authenticated') then
    raise exception 'NOT_ALLOWED';
  end if;
  -- other_place: the profile's address doesn't name the business's city, so the page asks the owner to look before
  -- linking (owner review of #271; never blocks: a business may have moved). Only when both are known. The city is
  -- compared with each part of the address as a whole (google-profile joins Google's address lines, locality, region
  -- and postal code with ", "), ignoring letter case and spacing, never as a substring: York is not New York (CodeAnt
  -- on #271). An address written without commas is asked about, never passed.
  return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'title', x.title, 'address_line', x.address_line,
                     'can_link', x.reason is null, 'reason', x.reason, 'business_place', x.place,
                     'other_place', coalesce(x.city <> '' and x.address_line is not null
                                             and not exists (select 1 from regexp_split_to_table(x.address_line, ',') p
                                                              where lower(regexp_replace(btrim(p), '\s+', ' ', 'g')) = lower(x.city)), false)) order by x.title, x.id)
    from (select c.id, c.title, c.address_line, nullif(regexp_replace(btrim(b.city), '\s+', ' ', 'g'), '') as city,
                 nullif(concat_ws(', ', nullif(btrim(b.city), ''), nullif(btrim(b.state), '')), '') as place,
                 case when not c.google_verified then 'not_verified'
                      when c.google_role not in ('primary_owner', 'owner', 'manager') then 'google_role' end as reason
            from public.google_profile_candidates c
            join public.google_profile_connections k on k.business_id = c.business_id and k.id = c.connection_id and k.status = 'connected'
            join public.businesses b on b.id = c.business_id
           where c.business_id = p_business_id and c.expires_at > now()) x), '[]'::jsonb);
end $fn$;

-- server only: what Google listed for the owner's own token; bad items are dropped, at most 100, kept 30 minutes
-- p_google_subject: the Google account whose token fetched the list. A list from an earlier sign-in, finishing after a
-- newer one with another account, is refused (STALE_SIGN_IN): a location is offered only under the account that listed it.
create or replace function public.zella_google_profile_candidates_save(p_user_id uuid, p_business_id uuid, p_items jsonb, p_google_subject text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare v_conn uuid; v_subject text;
begin
  if not public.zella_google_profile_owner_ok(p_user_id, p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  select id, google_subject_hash into v_conn, v_subject from public.google_profile_connections where business_id = p_business_id and status = 'connected' for update;
  if v_conn is null then raise exception 'NOT_CONNECTED'; end if;
  if v_subject is distinct from encode(sha256(convert_to(coalesce(p_google_subject, ''), 'UTF8')), 'hex') then raise exception 'STALE_SIGN_IN'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' then raise exception 'BAD_REQUEST'; end if;
  delete from public.google_profile_candidates where business_id = p_business_id;
  insert into public.google_profile_candidates (business_id, connection_id, account_id, location_id, title, address_line, google_verified, google_role, expires_at)
  select p_business_id, v_conn, e ->> 'account_id', e ->> 'location_id', trim(e ->> 'title'), nullif(left(trim(coalesce(e ->> 'address_line', '')), 300), ''),
         (e ->> 'google_verified')::boolean,
         case upper(coalesce(e ->> 'google_role', '')) when 'PRIMARY_OWNER' then 'primary_owner' when 'OWNER' then 'owner'
              when 'MANAGER' then 'manager' when 'SITE_MANAGER' then 'site_manager' else 'other' end,
         now() + interval '30 minutes'
    from (select e from jsonb_array_elements(p_items) with ordinality as t(e, i) where jsonb_typeof(e) = 'object' order by i limit 100) x
   where coalesce(e ->> 'account_id', '') ~ '^[0-9]{1,30}$' and coalesce(e ->> 'location_id', '') ~ '^[0-9]{1,30}$'
     and length(trim(coalesce(e ->> 'title', ''))) between 1 and 200 and jsonb_typeof(e -> 'google_verified') = 'boolean'
  on conflict (connection_id, location_id) do nothing;
  return public.zella_google_profile_candidates(p_business_id);
end $fn$;

-- the owner picks one; answered (not raised) when the location is linked elsewhere so the audit row and alert stay
create or replace function public.zella_google_profile_link(p_candidate_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare c public.google_profile_candidates; v_uid uuid := auth.uid(); v_conn public.google_profile_connections; v_other uuid; v_n integer;
begin
  select * into c from public.google_profile_candidates where id = p_candidate_id;
  if v_uid is null or c.id is null or not public.zella_google_profile_owner_ok(v_uid, c.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  perform 1 from public.businesses b where b.id = c.business_id and b.suspended_at is null and b.cancelled_at is null for update;
  if not found then raise exception 'BUSINESS_NOT_ACTIVE'; end if;
  -- for update: the worker's final check (zella_review_post_begin) shares this row, so a relink and that check run one
  -- after the other, never together (CodeAnt P1 on #267, D-90.3)
  select * into v_conn from public.google_profile_connections where business_id = c.business_id for update;
  -- the pick read again under the locks: a newer sign-in (another Google account, the same connection row) may have
  -- replaced the list while this waited, and its pick is then gone (CodeAnt P2 on #267)
  select * into c from public.google_profile_candidates x where x.id = p_candidate_id and x.business_id = c.business_id;
  if c.id is null or c.expires_at <= now() or v_conn.id is distinct from c.connection_id or v_conn.status <> 'connected' then raise exception 'CANDIDATE_EXPIRED'; end if;
  if not c.google_verified then raise exception 'PROFILE_NOT_VERIFIED'; end if;
  if c.google_role not in ('primary_owner', 'owner', 'manager') then raise exception 'GOOGLE_ROLE_NOT_ALLOWED'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_google_location:' || c.location_id, 0));
  select business_id into v_other from public.review_sources
   where provider = 'google' and location_id = c.location_id and verification = 'google_sign_in' and business_id <> c.business_id;
  if v_other is not null then
    perform public.zella_platform_alert('google_profile_linked_elsewhere', 'A Google profile is already linked to another business',
      'Business ' || c.business_id || ' tried to link Google location ' || c.location_id || ', which business ' || v_other
        || ' has linked. Check who owns it before changing either link.', 'warning', c.business_id, 'google_location:' || c.location_id,
      jsonb_build_object('location_id', c.location_id, 'linked_business_id', v_other));
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (c.business_id, v_uid, 'google_profile.link_refused', 'google_profile_connection', v_conn.id,
            jsonb_build_object('reason', 'linked_elsewhere', 'location_id', c.location_id));
    return jsonb_build_object('linked', false, 'code', 'LOCATION_LINKED_ELSEWHERE');
  end if;
  begin
    insert into public.review_sources (business_id, provider, account_id, location_id, status, created_by, verification, connection_id,
                                       verified_at, location_title, waiting_since, next_fetch_at)
    values (c.business_id, 'google', c.account_id, c.location_id, 'active', v_uid, 'google_sign_in', v_conn.id, now(), c.title, null, now())
    on conflict (business_id) do update set provider = 'google', account_id = excluded.account_id, location_id = excluded.location_id, status = 'active',
      verification = 'google_sign_in', connection_id = excluded.connection_id, verified_at = now(), location_title = excluded.location_title,
      waiting_since = null, last_error = null, consecutive_failures = 0, claimed_at = null, fetch_seen_until = null, fetch_resume_token = null, fetch_resume_mark = null, fetch_restarted_at = null, next_fetch_at = now(), updated_at = now();
  exception when unique_violation then
    raise exception 'LOCATION_LINKED_ELSEWHERE';
  end;
  -- a post claimed for another profile but not yet past its final check can never be claimed again: it ends with the
  -- replies approved for that profile, its attempt given back (CodeAnt on #267); one past the check keeps its claim
  update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where business_id = c.business_id and provider = 'google' and status = 'posting' and google_location_id is not null
     and google_location_id <> c.location_id
     and (post_sending_at is null or post_claimed_at is null or post_sending_at < post_claimed_at);
  -- replies approved for another profile never go to this one (D-90.3)
  update public.reviews set status = 'failed', post_error = 'other_profile', updated_at = now()
   where business_id = c.business_id and provider = 'google' and status = 'approved' and google_location_id is not null
     and google_location_id <> c.location_id;
  get diagnostics v_n = row_count;
  delete from public.google_profile_candidates where business_id = c.business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, v_uid, 'google_profile.linked', 'google_profile_connection', v_conn.id,
          jsonb_build_object('account_id', c.account_id, 'location_id', c.location_id, 'title', c.title, 'google_role', c.google_role, 'not_posted', v_n));
  return jsonb_build_object('linked', true, 'location_title', c.title, 'not_posted', v_n);
end $fn$;

-- server only: the owner disconnects; the token is handed back once so google-profile can revoke it at Google
create or replace function public.zella_google_profile_disconnect(p_user_id uuid, p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare v_conn public.google_profile_connections; v_token text;
begin
  if not public.zella_google_profile_owner_ok(p_user_id, p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- the business row first, as zella_google_profile_connection_save takes it, so the two never wait on each other
  perform 1 from public.businesses where id = p_business_id for update;
  select * into v_conn from public.google_profile_connections where business_id = p_business_id for update;
  if v_conn.id is null then return jsonb_build_object('disconnected', true, 'token', null); end if;
  -- a sign-in started before the disconnect can't finish after it and connect again: its state is used up (kept), and
  -- one already used up (its token exchange still running) is refused when it saves (CodeAnt P1 on #267)
  update public.oauth_states set used_at = now() where business_id = p_business_id and provider = 'google_profile' and used_at is null;
  update public.google_profile_connections set last_disconnected_at = now() where id = v_conn.id;
  if v_conn.status = 'disconnected' then return jsonb_build_object('disconnected', true, 'token', null); end if;
  if v_conn.vault_secret_name is not null then
    select d.decrypted_secret into v_token from vault.decrypted_secrets d where d.name = v_conn.vault_secret_name limit 1;
    delete from vault.secrets where name = v_conn.vault_secret_name;
  end if;
  update public.google_profile_connections set status = 'disconnected', disconnected_at = now(), vault_secret_name = null, last_error = null,
         updated_at = now() where id = v_conn.id;
  update public.review_sources set verification = 'unverified', connection_id = null, verified_at = null, claimed_at = null,
         waiting_since = coalesce(waiting_since, now()), updated_at = now() where business_id = p_business_id;
  delete from public.google_profile_candidates where business_id = p_business_id;
  -- a post a worker claimed but has not yet sent (no final check for this claim) goes back to wait, its attempt given
  -- back; the worker's final check then refuses it (zella_review_post_begin). One already past that check may be at
  -- Google: it keeps its claim and its result is recorded as it is (ARC-4, D-90.3)
  update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where business_id = p_business_id and provider = 'google' and status = 'posting'
     and (post_sending_at is null or post_claimed_at is null or post_sending_at < post_claimed_at);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, p_user_id, 'google_profile.disconnected', 'google_profile_connection', v_conn.id,
          jsonb_build_object('google_email', public.zella_google_profile_mask_email(v_conn.google_email)));
  return jsonb_build_object('disconnected', true, 'token', v_token);
end $fn$;

-- server only: Google's answer to the revoke
create or replace function public.zella_google_profile_revoke_result(p_business_id uuid, p_ok boolean) returns text
language plpgsql security definer set search_path = public as $fn$
begin
  if p_business_id is null then raise exception 'BAD_REQUEST'; end if;
  if not coalesce(p_ok, false) then
    perform public.zella_platform_alert('google_profile_revoke_failed', 'Google did not confirm removing access',
      'A business disconnected Google, and Google did not confirm the token was revoked. Zella Voice deleted its copy. Ask the owner to remove Zella Voice in their Google account settings.',
      'warning', p_business_id, 'google_revoke:' || p_business_id, '{}'::jsonb);
    insert into public.audit_logs (business_id, action, entity_type, new_data)
    values (p_business_id, 'google_profile.revoke_failed', 'google_profile_connection', '{}'::jsonb);
  end if;
  return 'recorded';
end $fn$;

-- server only (n8n Review Replies): the token, only to the worker holding the claim it names (CodeAnt P2 on #267): the
-- fetch claim of the business's link (zella_review_claim_fetch's "claim", only for the location it was made for) or the
-- post claim of one of its replies
-- (zella_review_claim_posts' "claim"), still current; with the sign-in it is from (the worker names it if Google refuses
-- the token)
create or replace function public.zella_google_profile_credentials(p_business_id uuid, p_claim uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
declare v_name text; v_token text; v_sign_in uuid;
begin
  if not coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then raise exception 'NOT_ALLOWED'; end if;
  select c.vault_secret_name, c.sign_in_id into v_name, v_sign_in from public.review_sources s
    join public.google_profile_connections c on c.business_id = s.business_id and c.id = s.connection_id and c.status = 'connected'
   where p_claim is not null and s.business_id = p_business_id and s.verification = 'google_sign_in' and s.status = 'active'
     and ((s.fetch_claim_hash = encode(sha256(convert_to(p_claim::text || ':' || s.location_id, 'UTF8')), 'hex') and s.claimed_at > now() - interval '10 minutes')
          or exists (select 1 from public.reviews r where r.business_id = s.business_id and r.provider = 'google' and r.status = 'posting'
                       and r.post_claim_hash = encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex') and r.post_claimed_at > now() - interval '15 minutes' and r.google_location_id = s.location_id));
  if v_name is not null then select d.decrypted_secret into v_token from vault.decrypted_secrets d where d.name = v_name limit 1; end if;
  if v_token is null then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('refresh_token', v_token, 'sign_in', v_sign_in);
end $fn$;

-- server only (n8n Review Replies): the final check just before the worker calls Google, the dispatch boundary
-- (ARC-4). It takes the connection row first, the row disconnect locks, then the review, so the two never deadlock and
-- a disconnect either comes first (the claim is void: no go) or waits for this answer (the request may then be sent;
-- its result is recorded as it is). Go only while the claim is current and the review's own location is the verified,
-- connected link (D-90.3, TEN-13). A claim that can no longer go goes back to approved, its attempt given back.
-- p_claim: the claim the worker holds (zella_review_claim_posts' "claim"), so a worker whose claim timed out and was
-- taken again never goes (CodeAnt on #267)
-- p_sign_in: the sign-in the worker's access token is from (zella_google_profile_credentials' "sign_in"); a token from
-- a sign-in the owner has since replaced (reconnected and relinked while the worker exchanged it) never posts: it is
-- compared with the connection's sign-in under the same lock (CodeAnt P2 on #270), and the claim is given back
create or replace function public.zella_review_post_begin(p_review_id uuid, p_claim uuid, p_sign_in uuid) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare v_biz uuid; v_conn public.google_profile_connections; v_rev public.reviews;
begin
  if p_review_id is null or p_claim is null or p_sign_in is null then raise exception 'BAD_REQUEST'; end if;
  select x.business_id into v_biz from public.reviews x where x.id = p_review_id;
  if v_biz is null then return jsonb_build_object('go', false, 'reason', 'not_claimed'); end if;
  select * into v_conn from public.google_profile_connections where business_id = v_biz for share;
  select * into v_rev from public.reviews r where r.id = p_review_id for update;
  if v_rev.provider is distinct from 'google' or v_rev.status is distinct from 'posting' or v_rev.post_claimed_at is null
     or v_rev.post_claim_hash is distinct from encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex') or v_rev.post_claimed_at <= now() - interval '15 minutes' then
    return jsonb_build_object('go', false, 'reason', 'not_claimed');
  end if;
  if not (coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false)
          and v_conn.id is not null and v_conn.status = 'connected'
          and exists (select 1 from public.review_sources s where s.business_id = v_biz and s.status = 'active' and s.verification = 'google_sign_in'
                        and s.connection_id = v_conn.id and s.location_id = v_rev.google_location_id)) then
    update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
     where id = v_rev.id;
    return jsonb_build_object('go', false, 'reason', 'not_linked');
  end if;
  if v_conn.sign_in_id is distinct from p_sign_in then
    update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
     where id = v_rev.id;
    return jsonb_build_object('go', false, 'reason', 'stale_sign_in');
  end if;
  update public.reviews set post_sending_at = now(), updated_at = now() where id = v_rev.id;
  return jsonb_build_object('go', true);
end $fn$;

-- server only (n8n Review Replies): a worker that stops before its final check gives its claim back, the attempt
-- returned (a stale sign-in refusal changes nothing else, CodeAnt on #270); one past the final check may be at Google and
-- keeps its claim (ARC-4)
create or replace function public.zella_review_post_release(p_review_id uuid, p_claim uuid) returns text
language plpgsql security definer set search_path = public as $fn$
declare r public.reviews;
begin
  if p_review_id is null or p_claim is null then raise exception 'BAD_REQUEST'; end if;
  select * into r from public.reviews where id = p_review_id for update;
  if r.id is null or r.status is distinct from 'posting' or r.post_claim_hash is distinct from encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex') then return 'not_claimed'; end if;
  if r.post_sending_at is not null and r.post_sending_at >= r.post_claimed_at then return 'sent'; end if;
  update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where id = r.id;
  return 'released';
end $fn$;

-- server only (n8n Review Replies): the worker sent nothing for its claim because the database would not give it the key
-- (p_stage 'key': a missing Vault secret, an error each time) or Google's token endpoint would not give it an access
-- token (p_stage 'token'; not a refused sign-in, which is reported and released) or could not read the review again on
-- Google just before posting (p_stage 'review', owner P3 on #270). Only for its own claim, not past the
-- final check: the attempt counts, as zella_review_post_result records a failed post (approved for a retry, or failed
-- after 5 with the owners told), so the reply never stays in "posting" or is given back to be claimed again every
-- minute, and a failure that lasts ends (CodeAnt and backend review on #270). The reply's post_error says which step
-- failed, in the owner's words. One past the final check may be at Google: 'sent', nothing changes.
create or replace function public.zella_review_post_not_sent(p_review_id uuid, p_claim uuid, p_stage text, p_status_code integer) returns text
language plpgsql security definer set search_path = public as $fn$
declare r public.reviews; v text;
begin
  if p_review_id is null or p_claim is null or p_stage is null or p_stage not in ('key', 'token', 'review') then raise exception 'BAD_REQUEST'; end if;
  select * into r from public.reviews where id = p_review_id for update;
  if r.id is null or r.status is distinct from 'posting' or r.post_claim_hash is distinct from encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex') then return 'not_claimed'; end if;
  if r.post_sending_at is not null and r.post_sending_at >= r.post_claimed_at then return 'sent'; end if;
  -- never a success: nothing reached Google
  v := public.zella_review_post_result(p_review_id, case when p_status_code between 200 and 299 then null else p_status_code end);
  update public.reviews set post_error = case p_stage
           when 'key' then 'Zella Voice couldn''t use this business''s Google sign-in to post it.'
           when 'review' then 'Zella Voice couldn''t check the review on Google before posting (it answered ' || coalesce(p_status_code::text, 'nothing') || ').'
           else 'Google didn''t give Zella Voice access to post it (it answered ' || coalesce(p_status_code::text, 'nothing') || ').' end
   where id = p_review_id;
  return v;
end $fn$;

-- server only (n8n Review Replies): just before posting, the worker read the review again on Google and it already has a
-- reply (owner P3 on #270), so the review is not posted. Only for the worker's own claim, before the final check.
-- The reply Google shows is ours (the approved words, from an earlier try whose answer was lost): recorded as posted.
-- Anyone else's (the owner answered on Google): replied_elsewhere, with their words kept, as the fetch records it.
-- One past the final check may be at Google from this try: 'sent', nothing changes.
-- p_name: Google's name of the review it answered with. It must be this review of its own location
-- ("accounts/<the link's account>/locations/<the review's google_location_id>/reviews/<its external id>"), as
-- zella_review_ingest_for checks: otherwise the answer may be another review's (item pairing gone wrong), and nothing
-- is written ('wrong_review'; tenant review of #270, TEN-13).
create or replace function public.zella_review_post_found_reply(p_review_id uuid, p_claim uuid, p_name text, p_existing_reply text) returns text
language plpgsql security definer set search_path = public as $fn$
declare r public.reviews; v text := nullif(left(btrim(coalesce(p_existing_reply, ''), e' \t\r\n'), 4096), ''); v_account text;
begin
  if p_review_id is null or p_claim is null or v is null then raise exception 'BAD_REQUEST'; end if;
  select * into r from public.reviews where id = p_review_id for update;
  if r.id is null or r.status is distinct from 'posting' or r.post_claim_hash is distinct from encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex') then return 'not_claimed'; end if;
  if r.post_sending_at is not null and r.post_sending_at >= r.post_claimed_at then return 'sent'; end if;
  select s.account_id into v_account from public.review_sources s where s.business_id = r.business_id;
  if v_account is null or r.google_location_id is null
     or p_name is distinct from ('accounts/' || v_account || '/locations/' || r.google_location_id || '/reviews/' || r.external_id) then
    return 'wrong_review';
  end if;
  -- ours when the words match with line endings and runs of spaces made one space on both sides (Google may give our
  -- reply back with other line endings or spacing), so our own lost post is never taken for the owner's
  if regexp_replace(v, '\s+', ' ', 'g') = btrim(regexp_replace(coalesce(r.reply, ''), '\s+', ' ', 'g')) then
    update public.reviews set status = 'posted', posted_at = now(), post_error = null, existing_reply = r.reply, post_claimed_at = null, updated_at = now() where id = r.id;
    return 'posted';
  end if;
  update public.reviews set status = 'replied_elsewhere', existing_reply = v, post_claimed_at = null, updated_at = now() where id = r.id;
  return 'replied_elsewhere';
end $fn$;

-- server only: fetch this business's linked location now. For the handler of Google's review notifications (owner: new
-- reviews are picked up when they arrive; Google's NEW_REVIEW / UPDATED_REVIEW push is decided, not built); the hourly
-- poll stays as the safety net. Only a verified, connected, active link: 'due'; otherwise 'not_linked', nothing changes.
-- The handler must find the business from the verified link's unique (provider, location_id)
-- (review_sources_google_location_uq), never from anything in the notification's payload (tenant review of #270)
create or replace function public.zella_review_fetch_now(p_business_id uuid) returns text
language plpgsql security definer set search_path = public as $fn$
begin
  if p_business_id is null then raise exception 'BAD_REQUEST'; end if;
  if public.zella_google_profile_usable(p_business_id) is null then return 'not_linked'; end if;
  update public.review_sources set next_fetch_at = least(next_fetch_at, now()), updated_at = now() where business_id = p_business_id;
  return 'due';
end $fn$;

-- server only (n8n Review Replies): Google's answer for a reply, recorded only for the claim that passed the final check
-- (CodeAnt P2 on #267): a worker whose claim was lost (taken again, or failed with no answer) changes nothing. Then
-- zella_review_post_result records it as before (posted, or approved for a retry, or failed after 5 attempts).
create or replace function public.zella_review_post_result_for(p_review_id uuid, p_claim uuid, p_status_code integer) returns text
language plpgsql security definer set search_path = public as $fn$
declare r public.reviews;
begin
  if p_review_id is null or p_claim is null then raise exception 'BAD_REQUEST'; end if;
  select * into r from public.reviews where id = p_review_id for update;
  if r.id is null or r.status is distinct from 'posting' or r.post_claim_hash is distinct from encode(sha256(convert_to(p_claim::text, 'UTF8')), 'hex')
     or r.post_sending_at is null or r.post_sending_at < r.post_claimed_at then
    return 'not_claimed';
  end if;
  return public.zella_review_post_result(p_review_id, p_status_code);
end $fn$;

-- server only (n8n Review Replies): a fetch's result, recorded only for the fetch claim it was made under
-- (zella_review_claim_fetch's "claim"), still current and for the location linked now: the claim is kept as a hash of
-- the claim and the location it was made for, so a fetch started for one profile and finishing after the owner linked
-- another (or whose claim timed out and was taken again) changes nothing (not_claimed), and its reviews are never filed
-- under the new location, where replies would go (CodeAnt nitpick on #267, TEN-13). The relink holds the link's row, so
-- a late result waits for it and then sees the new location. Five failed fetches in a row stop the link ("error") and
-- start the wait for its approved replies (D-90.3). zella_review_ingest, which names no claim, no longer records anything.
-- Each review must name the claimed location exactly (Google's "accounts/<account>/locations/<location>/reviews/<id>",
-- its id the review's own): one with no name, another location's or another review's is dropped and counted
-- (wrong_location), never filed here, so a page of another business's location can never come in under this claim
-- (tenant review of #270, TEN-13). fetch_seen_until keeps the newest update time of the reviews kept, never lowered:
-- the next fetch pages back only until it meets it (backend review of #270).
-- p_next_page: the worker filled its 4 pages before it met the reviews already read (Google's nextPageToken where it
-- stopped; null when it met them or read the last page). On a regular fetch (fetch_seen_until known) nothing is skipped:
-- fetch_seen_until stays, the token and the newest update time read are kept (fetch_resume_token, fetch_resume_mark),
-- and the fetch is due again at once, carrying on from the token (zella_review_claim_fetch's resume_token); when the
-- sweep meets what was read, fetch_seen_until becomes the newest of the whole sweep (owner P3 on #270). A first link's
-- backfill ends at its 4 pages. A review Google lists late with an older update time can still be missed: accepted.
-- A 4xx while carrying on (Google's token expired) starts again from the newest, not counted as a failure; a second one
-- before a sweep completes is a failure. With Google's offset-style page tokens, a review deleted in the part already
-- read while a sweep is under way can shift one unread review past the token; it is read when next updated. The poll is
-- hourly, the safety net under Google's push notifications (decided, not built): a fetch is due again within the hour.
create or replace function public.zella_review_ingest_for(p_business_id uuid, p_claim uuid, p_status_code integer, p_items jsonb, p_next_page text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare s public.review_sources; it jsonb; v_new integer := 0; v_seen integer := 0; v_rating integer; v_ext text; v_ins boolean;
  v_wrong integer := 0; v_upd timestamptz; v_newest timestamptz;
  v_next text := case when length(p_next_page) between 1 and 2048 and p_next_page !~ '[[:cntrl:]]' then p_next_page end;
begin
  if p_business_id is null or p_claim is null then raise exception 'BAD_REQUEST'; end if;
  select * into s from public.review_sources where business_id = p_business_id for update;
  if s.business_id is null then return jsonb_build_object('ok', false, 'reason', 'no_source'); end if;
  -- the claim this worker holds, unexpired, made for the location linked now; otherwise nothing changes (another
  -- worker's claim stays as it is)
  if s.claimed_at is null or s.claimed_at <= now() - interval '10 minutes'
     or s.fetch_claim_hash is distinct from encode(sha256(convert_to(p_claim::text || ':' || s.location_id, 'UTF8')), 'hex') then
    return jsonb_build_object('ok', false, 'reason', 'not_claimed');
  end if;
  -- only a verified, connected, active link brings reviews in (D-87)
  if public.zella_google_profile_usable(p_business_id) is distinct from s.location_id then
    update public.review_sources set claimed_at = null, updated_at = now() where business_id = p_business_id;
    return jsonb_build_object('ok', false, 'reason', 'not_verified');
  end if;
  if s.fetch_resume_token is not null and coalesce(p_status_code, 0) between 400 and 499 and s.fetch_restarted_at is null then
    -- the page token it carried on from has expired: start again from the newest at once, not a failure. A second
    -- refusal before a sweep completes goes on below as a failure (fetch_restarted_at)
    update public.review_sources set claimed_at = null, fetch_resume_token = null, fetch_resume_mark = null, fetch_restarted_at = now(),
           next_fetch_at = now(), updated_at = now()
     where business_id = p_business_id;
    return jsonb_build_object('ok', false, 'reason', 'restart');
  end if;
  if coalesce(p_status_code, 0) not between 200 and 299 or jsonb_typeof(p_items) is distinct from 'array' then
    -- the fifth failure in a row stops the link: approved replies wait from now, as for a disconnected link (D-90.3)
    update public.review_sources set claimed_at = null, consecutive_failures = consecutive_failures + 1,
           last_error = left('Google answered ' || coalesce(p_status_code::text, 'nothing'), 200),
           status = case when consecutive_failures + 1 >= 5 then 'error' else status end,
           waiting_since = case when consecutive_failures + 1 >= 5 then coalesce(waiting_since, now()) else waiting_since end,
           fetch_resume_token = null, fetch_resume_mark = null,
           next_fetch_at = now() + least(interval '1 hour', interval '15 minutes' * power(2, least(consecutive_failures, 4))), updated_at = now()
     where business_id = p_business_id;
    if s.consecutive_failures + 1 = 5 then
      begin
        perform public.zella_notify_owners(p_business_id, 'reviews_disconnected', 'Google reviews stopped syncing',
          'Zella Voice could not read your Google reviews 5 times in a row, so it stopped checking them. Open Reviews and connect Google again. Approved replies wait until then.', 'warning', 'reviews');
      exception when others then null; end;
    end if;
    return jsonb_build_object('ok', false, 'reason', 'fetch_failed');
  end if;
  for it in select * from jsonb_array_elements(p_items) limit 200 loop
    v_ext := left(nullif(trim(coalesce(it ->> 'external_id', '')), ''), 300);
    v_rating := case when (it ->> 'rating') ~ '^[1-5]$' then (it ->> 'rating')::integer end;
    continue when v_ext is null or v_rating is null;
    if (it ->> 'name') is distinct from ('accounts/' || s.account_id || '/locations/' || s.location_id || '/reviews/' || v_ext) then
      v_wrong := v_wrong + 1;
      continue;
    end if;
    v_seen := v_seen + 1;
    v_upd := null;
    if (it ->> 'update_time') ~ '^\d{4}-\d{2}-\d{2}T' then
      begin v_upd := (it ->> 'update_time')::timestamptz; exception when others then v_upd := null; end;
    end if;
    v_newest := greatest(v_newest, v_upd);
    insert into public.reviews (business_id, provider, external_id, site, author_name, rating, body, reviewed_at, existing_reply, status, google_location_id)
    values (p_business_id, 'google', v_ext, 'Google', nullif(left(trim(coalesce(it ->> 'author_name', '')), 120), ''), v_rating,
            nullif(left(trim(coalesce(it ->> 'body', '')), 5000), ''),
            coalesce(case when (it ->> 'reviewed_at') ~ '^\d{4}-\d{2}-\d{2}T' then (it ->> 'reviewed_at')::timestamptz end, now()),
            nullif(left(trim(coalesce(it ->> 'existing_reply', '')), 4096), ''),
            case when nullif(trim(coalesce(it ->> 'existing_reply', '')), '') is not null then 'replied_elsewhere' else 'drafted' end,
            s.location_id)
    on conflict (business_id, provider, external_id) do update
       set body = excluded.body, rating = excluded.rating, author_name = excluded.author_name, existing_reply = excluded.existing_reply,
           status = case when excluded.existing_reply is not null and public.reviews.status in ('drafted', 'failed') then 'replied_elsewhere' else public.reviews.status end,
           updated_at = now()
     where public.reviews.body is distinct from excluded.body or public.reviews.rating is distinct from excluded.rating
        or public.reviews.existing_reply is distinct from excluded.existing_reply
    returning (xmax = 0) into v_ins;
    if coalesce(v_ins, false) then v_new := v_new + 1; end if;
    v_ins := null;
  end loop;
  if v_next is not null and s.fetch_seen_until is not null then
    -- a regular sweep that stopped before it met what was read: carry on at once from where it stopped. The failure
    -- count and last error stay: only a completed sweep resets them, so a resume Google keeps refusing under a backlog
    -- that never completes still reaches the 5-failure stop (backend review of #270)
    update public.review_sources set claimed_at = null, last_fetched_at = now(),
           fetch_resume_token = v_next, fetch_resume_mark = greatest(fetch_resume_mark, v_newest), next_fetch_at = now(),
           updated_at = now() where business_id = p_business_id;
  else
    update public.review_sources set claimed_at = null, consecutive_failures = 0, last_error = null, status = 'active', last_fetched_at = now(),
           fetch_seen_until = greatest(fetch_seen_until, fetch_resume_mark, v_newest), fetch_resume_token = null, fetch_resume_mark = null,
           fetch_restarted_at = null,
           next_fetch_at = now() + interval '1 hour', updated_at = now() where business_id = p_business_id;
  end if;
  return jsonb_build_object('ok', true, 'seen', v_seen, 'new', v_new, 'wrong_location', v_wrong);
end $fn$;

-- server only: Google refused the token, or the profile is gone or no longer verified. p_sign_in: the sign-in whose
-- token the worker used (zella_google_profile_credentials)
create or replace function public.zella_google_profile_refused(p_business_id uuid, p_reason text, p_sign_in uuid) returns text
language plpgsql security definer set search_path = public as $fn$
declare v_conn public.google_profile_connections;
begin
  if p_reason is null or p_reason not in ('invalid_grant', 'unauthorized', 'profile_missing', 'not_verified') or p_sign_in is null then
    raise exception 'BAD_REQUEST';
  end if;
  select * into v_conn from public.google_profile_connections where business_id = p_business_id for update;
  if v_conn.id is null then return 'no_connection'; end if;
  -- an answer about an earlier sign-in's token, arriving after the owner connected again, says nothing about the new
  -- one: it changes nothing (CodeAnt on #267)
  if v_conn.sign_in_id is distinct from p_sign_in then return 'stale'; end if;
  if p_reason in ('invalid_grant', 'unauthorized') then
    if v_conn.status <> 'connected' then return v_conn.status; end if;
    update public.google_profile_connections set status = 'needs_reconnect', last_error = p_reason, updated_at = now() where id = v_conn.id;
    update public.review_sources set claimed_at = null, waiting_since = coalesce(waiting_since, now()), updated_at = now() where business_id = p_business_id;
    -- a reply claimed for posting when Google refused goes back to approved with its attempt given back: a refused
    -- sign-in never counts toward the 5 tries, so it waits for the owner to connect again (D-90.3)
    -- one already past the worker's final check for its claim may be at Google: it keeps its claim and its result is
    -- recorded as it is, as on disconnect (ARC-4)
    update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
     where business_id = p_business_id and provider = 'google' and status = 'posting'
       and (post_sending_at is null or post_claimed_at is null or post_sending_at < post_claimed_at);
    insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
    values (p_business_id, 'google_profile.token_refused', 'google_profile_connection', v_conn.id, jsonb_build_object('reason', p_reason));
    begin
      perform public.zella_notify_owners(p_business_id, 'google_profile_needs_reconnect', 'Connect Google again',
        'Google stopped accepting Zella Voice''s sign-in for your Business Profile. Open Reviews and connect Google again. Approved replies wait until then.',
        'warning', 'reviews');
    exception when others then null; end;
    return 'needs_reconnect';
  end if;
  update public.review_sources set verification = 'unverified', connection_id = null, verified_at = null, claimed_at = null,
         waiting_since = coalesce(waiting_since, now()), updated_at = now()
   where business_id = p_business_id and verification = 'google_sign_in';
  if not found then return 'not_linked'; end if;
  -- a post claimed but not yet past its final check can't be claimed again once the link is gone: it goes back to wait,
  -- its attempt given back, as on disconnect; one past the check keeps its claim (ARC-4; CodeAnt on #267)
  update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where business_id = p_business_id and provider = 'google' and status = 'posting'
     and (post_sending_at is null or post_claimed_at is null or post_sending_at < post_claimed_at);
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (p_business_id, 'google_profile.unlinked', 'google_profile_connection', v_conn.id, jsonb_build_object('reason', p_reason));
  begin
    perform public.zella_notify_owners(p_business_id, 'google_profile_unlinked', 'Choose your Google profile again',
      'Google no longer lists your linked Business Profile as yours and verified. Open Reviews and connect Google again.', 'warning', 'reviews');
  exception when others then null; end;
  return 'unlinked';
end $fn$;

-- daily (zella_run_schedule_group('daily')): approved replies that can't post (D-90.3)
create or replace function public.zella_google_profile_expire_waiting() returns integer
language plpgsql security definer set search_path = public as $fn$
declare v_days integer; v_other integer; v_old integer; b record;
begin
  v_days := (select case when jsonb_typeof(v) = 'number' then least(greatest((v #>> '{}')::numeric, 1), 90)::integer end
               from (select public.zella_setting('google_reply_wait_days', '7'::jsonb) as v) x);
  v_days := coalesce(v_days, 7);
  create temporary table if not exists zella_gp_marked (business_id uuid, kind text) on commit drop;
  -- a post claim no worker can take again (its link gone, stopped or another profile's, and the claim's 15 minutes over)
  -- that never passed its final check goes back to wait, its attempt given back, never left in posting; one past the
  -- check is the claim's own 15 minute rule's (it may be at Google) (CodeAnt on #267)
  update public.reviews r set status = 'approved', post_attempts = greatest(r.post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where r.provider = 'google' and r.status = 'posting' and r.post_claimed_at < now() - interval '15 minutes'
     and (r.post_sending_at is null or r.post_sending_at < r.post_claimed_at)
     and (r.google_location_id is null or r.google_location_id is distinct from public.zella_google_profile_usable(r.business_id));
  -- another profile is linked and usable: the reply was for the old one
  with m as (
    update public.reviews r set status = 'failed', post_error = 'other_profile', updated_at = now()
      from public.review_sources s join public.google_profile_connections c on c.business_id = s.business_id and c.id = s.connection_id and c.status = 'connected'
     where s.business_id = r.business_id and s.verification = 'google_sign_in' and r.provider = 'google' and r.status = 'approved'
       and r.google_location_id is not null and r.google_location_id <> s.location_id
    returning r.business_id)
  insert into zella_gp_marked select business_id, 'other_profile' from m;
  get diagnostics v_other = row_count;
  -- nothing usable for longer than the wait; or a reply of unknown origin (a review from before the sign-in, D-90.3),
  -- which never posts, approved longer ago than the wait
  with m as (
    update public.reviews r set status = 'failed', post_error = 'google_disconnected', updated_at = now()
     where r.provider = 'google' and r.status = 'approved'
       -- the wait runs from the later of the disconnect and the approval: a reply approved long after the disconnect
       -- waits its own days, never the older timer (CodeAnt on #267)
       and ((public.zella_google_profile_usable(r.business_id) is null
             and coalesce(greatest((select s.waiting_since from public.review_sources s where s.business_id = r.business_id), r.decided_at), r.updated_at)
                 <= now() - make_interval(days => v_days))
         or (r.google_location_id is null and coalesce(r.decided_at, r.updated_at) <= now() - make_interval(days => v_days)))
    returning r.business_id)
  insert into zella_gp_marked select business_id, 'google_disconnected' from m;
  get diagnostics v_old = row_count;
  for b in select business_id, count(*) as n from zella_gp_marked group by business_id loop
    begin
      perform public.zella_notify_owners(b.business_id, 'google_reply_not_posted', 'Replies not posted on Google',
        b.n || case when b.n = 1 then ' approved reply was' else ' approved replies were' end
          || ' not posted because Google was disconnected or a different profile was connected. Open Reviews to see them.', 'warning', 'reviews');
    exception when others then null; end;
  end loop;
  delete from zella_gp_marked;
  return v_other + v_old;
end $fn$;

-- the Reviews page: the connection and link, never a token (owner, admin, manager)
create or replace function public.zella_google_profile_status(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $fn$
declare c public.google_profile_connections; s public.review_sources;
begin
  if auth.uid() is null or not public.zella_can_manage(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.google_profile_connections where business_id = p_business_id;
  select * into s from public.review_sources where business_id = p_business_id;
  return jsonb_build_object(
    'status', coalesce(c.status, 'not_connected'),
    'google_email', public.zella_google_profile_mask_email(c.google_email),
    'connected_at', c.connected_at, 'last_error', c.last_error,
    'link', case when s.business_id is null then null else jsonb_build_object('title', s.location_title, 'verification', s.verification,
              'verified_at', s.verified_at, 'waiting_since', s.waiting_since) end,
    'waiting', (select count(*) from public.reviews r where r.business_id = p_business_id and r.provider = 'google' and r.status = 'approved'
                  -- a reply of unknown origin (no location) never posts, so it is waiting whatever is linked
                  and (r.google_location_id is null or r.google_location_id is distinct from public.zella_google_profile_usable(p_business_id))),
    'can_connect', public.zella_google_profile_can_connect(p_business_id),
    'live', coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false));
end $fn$;

-- the Zella Voice team, for a location linked to the wrong business (TEN-6): audited, with a reason
create or replace function public.zella_admin_google_profile_unlink(p_business_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $fn$
declare v_loc text; v_reason text := trim(coalesce(p_reason, ''));
begin
  if auth.uid() is null or not public.zella_admin_can('integrations.manage') then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if length(v_reason) not between 3 and 500 then raise exception 'REASON_REQUIRED'; end if;
  -- the connection row first, as linking does, so the worker's final check never runs together with an unlink
  perform 1 from public.google_profile_connections where business_id = p_business_id for update;
  update public.review_sources set verification = 'unverified', connection_id = null, verified_at = null, claimed_at = null,
         waiting_since = coalesce(waiting_since, now()), updated_at = now()
   where business_id = p_business_id and verification = 'google_sign_in'
  returning location_id into v_loc;
  if v_loc is null then return jsonb_build_object('unlinked', false); end if;
  -- a post claimed but not yet past its final check goes back to wait, its attempt given back, as on disconnect (CodeAnt
  -- on #267)
  update public.reviews set status = 'approved', post_attempts = greatest(post_attempts - 1, 0), post_claimed_at = null, updated_at = now()
   where business_id = p_business_id and provider = 'google' and status = 'posting'
     and (post_sending_at is null or post_claimed_at is null or post_sending_at < post_claimed_at);
  insert into public.audit_logs (business_id, user_id, action, entity_type, old_data, new_data)
  values (p_business_id, auth.uid(), 'google_profile.admin_unlinked', 'review_source', jsonb_build_object('location_id', v_loc),
          jsonb_build_object('reason', v_reason));
  begin
    perform public.zella_notify_owners(p_business_id, 'google_profile_unlinked', 'Your Google profile was unlinked',
      'The Zella Voice team unlinked your Google profile. Contact Zella Voice support for details, then connect Google again from Reviews.', 'warning', 'reviews');
  exception when others then null; end;
  return jsonb_build_object('unlinked', true);
end $fn$;

revoke all on function public.zella_google_profile_mask_email(text), public.zella_google_profile_owner_ok(uuid, uuid),
  public.zella_google_profile_usable(uuid), public.zella_google_profile_can_connect(uuid),
  public.zella_google_profile_connection_save(uuid, uuid, text, text, text, text, text), public.zella_google_profile_candidates(uuid),
  public.zella_google_profile_candidates_save(uuid, uuid, jsonb, text), public.zella_google_profile_link(uuid),
  public.zella_google_profile_disconnect(uuid, uuid), public.zella_google_profile_revoke_result(uuid, boolean),
  public.zella_google_profile_credentials(uuid, uuid), public.zella_google_profile_refused(uuid, text, uuid),
  public.zella_google_profile_expire_waiting(), public.zella_google_profile_status(uuid),
  public.zella_admin_google_profile_unlink(uuid, text), public.zella_review_post_begin(uuid, uuid, uuid),
  public.zella_google_profile_connect_check(uuid), public.zella_review_post_release(uuid, uuid),
  public.zella_review_post_result_for(uuid, uuid, integer), public.zella_review_ingest_for(uuid, uuid, integer, jsonb, text),
  public.zella_review_post_not_sent(uuid, uuid, text, integer),
  public.zella_review_post_found_reply(uuid, uuid, text, text), public.zella_review_fetch_now(uuid) from public, anon, authenticated;
grant execute on function public.zella_google_profile_can_connect(uuid), public.zella_google_profile_connect_check(uuid), public.zella_google_profile_candidates(uuid),
  public.zella_google_profile_link(uuid), public.zella_google_profile_status(uuid), public.zella_admin_google_profile_unlink(uuid, text) to authenticated;
grant execute on function public.zella_google_profile_connection_save(uuid, uuid, text, text, text, text, text), public.zella_google_profile_candidates(uuid),
  public.zella_google_profile_candidates_save(uuid, uuid, jsonb, text), public.zella_google_profile_disconnect(uuid, uuid),
  public.zella_google_profile_revoke_result(uuid, boolean), public.zella_google_profile_credentials(uuid, uuid),
  public.zella_google_profile_refused(uuid, text, uuid), public.zella_google_profile_expire_waiting(), public.zella_review_post_begin(uuid, uuid, uuid),
  public.zella_review_post_release(uuid, uuid), public.zella_review_post_result_for(uuid, uuid, integer),
  public.zella_review_ingest_for(uuid, uuid, integer, jsonb, text), public.zella_review_post_not_sent(uuid, uuid, text, integer),
  public.zella_review_post_found_reply(uuid, uuid, text, text), public.zella_review_fetch_now(uuid) to service_role;

-- ---------------------------------------------------------------- 5. the review functions (archived, then replaced)
do $m$
declare r record; d text; v_sig text; v_bases text[]; v_mines text[];
begin
  -- each starting version of a function with the version this file makes of it (two for zella_review_claim_posts:
  -- production's, and #682's)
  create temporary table zgp_defs (sig text, base text, mine text, def text) on commit drop;
  insert into zgp_defs select * from (values
  ('public.zella_review_claim_fetch(integer)', 'dacc5e7c8b016b864e17ebbb33099704', '0c2bc4c3d33e269a256e59d559d0640c', $d$
CREATE OR REPLACE FUNCTION public.zella_review_claim_fetch(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  if not coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then return '[]'::jsonb; end if;
  -- only a link the owner verified by signing in to Google, with its connection still connected (D-87)
  with p as (select x.business_id, gen_random_uuid() as tok from public.review_sources x join public.businesses b on b.id = x.business_id
                              join public.google_profile_connections g on g.business_id = x.business_id and g.id = x.connection_id and g.status = 'connected'
                              where x.status = 'active' and x.verification = 'google_sign_in' and x.next_fetch_at <= now()
                                and (x.claimed_at is null or x.claimed_at < now() - interval '10 minutes')
                                and b.suspended_at is null and b.cancelled_at is null
                              order by x.next_fetch_at limit least(greatest(coalesce(p_limit, 10), 1), 25) for update of x skip locked),
  c as (
    update public.review_sources s set claimed_at = now(), fetch_claim_hash = encode(sha256(convert_to(p.tok::text || ':' || s.location_id, 'UTF8')), 'hex')
      from p where s.business_id = p.business_id
    returning s.business_id, s.account_id, s.location_id, s.fetch_seen_until, s.fetch_resume_token, p.tok)
  select coalesce(jsonb_agg(jsonb_build_object('business_id', business_id, 'account_id', account_id, 'location_id', location_id, 'claim', tok,
                                               'seen_until', fetch_seen_until, 'resume_token', fetch_resume_token)), '[]'::jsonb) into v from c;
  return v;
end $function$
$d$),
  ('public.zella_review_claim_posts(integer)', '80818e861c1ade88bfd03d448946d2bd', '2083111e530b35cdefda3edf66b48a2a', $d$
CREATE OR REPLACE FUNCTION public.zella_review_claim_posts(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  if not coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then return '[]'::jsonb; end if;
  -- a reply past its final check whose answer never came back may be on Google: it is never claimed again (no second
  -- public reply, ARC-4); after 15 minutes it is failed for the owner to check on Google (CodeAnt P2 on #267)
  update public.reviews set status = 'failed', post_claimed_at = null, updated_at = now(),
         post_error = 'No answer came back from Google. Check the reply on Google before you try again.'
   where provider = 'google' and status = 'posting' and post_sending_at is not null and post_sending_at >= post_claimed_at
     and post_claimed_at < now() - interval '15 minutes';
  -- a reply goes only to the verified, connected location its review came from (D-87, D-90.3)
  with p as (select x.id, gen_random_uuid() as tok from public.reviews x
                     join public.review_sources s on s.business_id = x.business_id and s.status = 'active' and s.verification = 'google_sign_in'
                                                  and s.location_id = x.google_location_id
                     join public.google_profile_connections g on g.business_id = s.business_id and g.id = s.connection_id and g.status = 'connected'
                     where x.provider = 'google' and ((x.status = 'approved' and x.post_attempts < 5) or (x.status = 'posting' and x.post_claimed_at < now() - interval '15 minutes'
                                                                                                  and (x.post_sending_at is null or x.post_sending_at < x.post_claimed_at)))
                     order by x.decided_at limit least(greatest(coalesce(p_limit, 10), 1), 25) for update of x skip locked),
  c as (
    update public.reviews r set status = 'posting', post_claimed_at = now(), post_claim_hash = encode(sha256(convert_to(p.tok::text, 'UTF8')), 'hex'), post_attempts = post_attempts + 1, updated_at = now()
      from p where r.id = p.id
    returning r.id, r.business_id, r.external_id, r.reply, p.tok)
  select coalesce(jsonb_agg(jsonb_build_object('review_id', c.id, 'business_id', c.business_id, 'account_id', s.account_id, 'location_id', s.location_id, 'external_id', c.external_id, 'reply', c.reply, 'claim', c.tok)), '[]'::jsonb) into v
    from c join public.review_sources s on s.business_id = c.business_id;
  return v;
end $function$
$d$),
  -- #682's version (sql/zella_payment_stop_sends.sql, before this file in docs/admin/deploy-order.txt): the same, with
  -- #682's two changes kept exactly (a stopped business's approved replies skipped, its claims refused)
  ('public.zella_review_claim_posts(integer)', 'cf902679ce839cffc5ea888b39aa769f', '5e45ee97ac2b0990b5be47a3f36a65e0', $d$
CREATE OR REPLACE FUNCTION public.zella_review_claim_posts(p_limit integer DEFAULT 10)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  if not coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then return '[]'::jsonb; end if;
  -- a reply past its final check whose answer never came back may be on Google: it is never claimed again (no second
  -- public reply, ARC-4); after 15 minutes it is failed for the owner to check on Google (CodeAnt P2 on #267)
  update public.reviews set status = 'failed', post_claimed_at = null, updated_at = now(),
         post_error = 'No answer came back from Google. Check the reply on Google before you try again.'
   where provider = 'google' and status = 'posting' and post_sending_at is not null and post_sending_at >= post_claimed_at
     and post_claimed_at < now() - interval '15 minutes';
  -- zella_payment_stop_sends (D-209 (d)): a stopped business's approved reply is skipped with the reason, its text kept
  -- (it stays skipped after payment; the owner approves it again). Fair batches (SCL-2): the 200 oldest approved replies
  -- the claim could post (an active source, as below), one stop check per business among them, only the stopped ones
  -- skipped; the others are claimed, so a stopped business's replies are always reached
  with cand as (select y.id, y.business_id from public.reviews y
                 where y.provider = 'google' and y.status = 'approved'
                   and exists (select 1 from public.review_sources s where s.business_id = y.business_id and s.status = 'active')
                 order by y.decided_at limit 200),
       stopped as (select d.business_id from (select distinct cand.business_id from cand) d
                    where coalesce((public.zella_payment_stop_note(d.business_id, 'automations') ->> 'enforced')::boolean, false))
  update public.reviews x set status = 'skipped', post_error = 'payment_stopped', updated_at = now()
    from cand where x.id = cand.id and cand.business_id in (select stopped.business_id from stopped);
  -- a reply goes only to the verified, connected location its review came from (D-87, D-90.3)
  with p as (select x.id, gen_random_uuid() as tok from public.reviews x
                     join public.review_sources s on s.business_id = x.business_id and s.status = 'active' and s.verification = 'google_sign_in'
                                                  and s.location_id = x.google_location_id
                     join public.google_profile_connections g on g.business_id = s.business_id and g.id = s.connection_id and g.status = 'connected'
                     where x.provider = 'google' and not coalesce((public.zella_payment_stop(x.business_id) ->> 'enforced')::boolean, false) and ((x.status = 'approved' and x.post_attempts < 5) or (x.status = 'posting' and x.post_claimed_at < now() - interval '15 minutes'
                                                                                                  and (x.post_sending_at is null or x.post_sending_at < x.post_claimed_at)))
                     order by x.decided_at limit least(greatest(coalesce(p_limit, 10), 1), 25) for update of x skip locked),
  c as (
    update public.reviews r set status = 'posting', post_claimed_at = now(), post_claim_hash = encode(sha256(convert_to(p.tok::text, 'UTF8')), 'hex'), post_attempts = post_attempts + 1, updated_at = now()
      from p where r.id = p.id
    returning r.id, r.business_id, r.external_id, r.reply, p.tok)
  select coalesce(jsonb_agg(jsonb_build_object('review_id', c.id, 'business_id', c.business_id, 'account_id', s.account_id, 'location_id', s.location_id, 'external_id', c.external_id, 'reply', c.reply, 'claim', c.tok)), '[]'::jsonb) into v
    from c join public.review_sources s on s.business_id = c.business_id;
  return v;
end $function$
$d$),
  ('public.zella_review_work_waiting()', '2324e46734388b42d264c2b15b7d6478', '25117bfa52396f0ef0e3e67eebc2de77', $d$
CREATE OR REPLACE FUNCTION public.zella_review_work_waiting()
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select (case when coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) then
            (select count(*) from public.review_sources x
               join public.google_profile_connections g on g.business_id = x.business_id and g.id = x.connection_id and g.status = 'connected'
              where x.status = 'active' and x.verification = 'google_sign_in' and x.next_fetch_at <= now() and (x.claimed_at is null or x.claimed_at < now() - interval '10 minutes'))
          + (select count(*) from public.reviews r
               join public.review_sources s on s.business_id = r.business_id and s.status = 'active' and s.verification = 'google_sign_in' and s.location_id = r.google_location_id
               join public.google_profile_connections g on g.business_id = s.business_id and g.id = s.connection_id and g.status = 'connected'
              where r.provider = 'google' and ((r.status = 'approved' and r.post_attempts < 5) or (r.status = 'posting' and r.post_claimed_at < now() - interval '15 minutes')))
          else 0 end
        + case when coalesce(public.zella_setting('review_ai_live', 'false'::jsonb) = 'true'::jsonb, false) then
            (select count(*) from public.reviews where status = 'drafted' and ai_status = 'pending' and ai_attempts < 3 and (ai_claimed_at is null or ai_claimed_at < now() - interval '10 minutes'))
          else 0 end)::integer;
$function$
$d$),
  ('public.zella_reviews_list(uuid,text)', 'e2786339cb0558569995b908ed0984e8', '9ffb157a6e96d5fd06d5764af51ada1f', $d$
CREATE OR REPLACE FUNCTION public.zella_reviews_list(p_business_id uuid, p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_usable text;
begin
  if auth.uid() is null or not public.zella_can_manage(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- origin_linked: the review came from the profile linked and connected now, so an approved reply can post to it;
  -- origin_other_profile: another profile is linked and connected now, so it never posts (D-90.3)
  v_usable := public.zella_google_profile_usable(p_business_id);
  return jsonb_build_object(
    'source', (select jsonb_build_object('provider', s.provider, 'account_id', s.account_id, 'location_id', s.location_id, 'status', s.status, 'last_fetched_at', s.last_fetched_at, 'last_error', s.last_error,
                 'verification', s.verification, 'location_title', s.location_title, 'verified_at', s.verified_at)
                 from public.review_sources s where s.business_id = p_business_id),
    'live', coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false),
    'ai_live', coalesce(public.zella_setting('review_ai_live', 'false'::jsonb) = 'true'::jsonb, false),
    'counts', (select jsonb_build_object('to_reply', count(*) filter (where status = 'drafted'), 'total', count(*),
                 'average', round(avg(rating)::numeric, 1)) from public.reviews where business_id = p_business_id),
    'reviews', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'provider', r.provider, 'site', r.site, 'author_name', r.author_name, 'rating', r.rating,
                   'body', r.body, 'reviewed_at', r.reviewed_at, 'status', r.status, 'draft', r.draft, 'draft_source', r.draft_source,
                   'ai_status', r.ai_status, 'reply', r.reply, 'existing_reply', r.existing_reply, 'decided_at', r.decided_at, 'posted_at', r.posted_at,
                   'post_error', r.post_error, 'origin_known', r.provider <> 'google' or r.google_location_id is not null,
                   'origin_linked', r.provider = 'google' and r.google_location_id is not null and r.google_location_id = v_usable,
                   'origin_other_profile', r.provider = 'google' and r.google_location_id is not null and v_usable is not null
                                           and r.google_location_id <> v_usable) order by (r.status = 'drafted') desc, r.reviewed_at desc)
                  from (select * from public.reviews where business_id = p_business_id and (p_status is null or status = p_status)
                         order by (status = 'drafted') desc, reviewed_at desc limit 200) r), '[]'::jsonb));
end $function$
$d$),
  ('public.zella_review_decide(uuid,text,text)', '3abc7388988bc67c6cec125d4bee4d86', '98977cad95f940dd14dac9499efbff34', $d$
CREATE OR REPLACE FUNCTION public.zella_review_decide(p_review_id uuid, p_action text, p_reply text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.reviews; v_reply text;
begin
  select * into r from public.reviews where id = p_review_id for update;
  if r.id is null or auth.uid() is null or not public.zella_can_manage(r.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if p_action = 'approve' then
    if r.status not in ('drafted', 'failed') then raise exception 'ALREADY_DECIDED'; end if;
    v_reply := trim(regexp_replace(coalesce(p_reply, ''), '[\x01-\x09\x0B-\x1F\x7F]', '', 'g'));
    if length(v_reply) < 2 or length(v_reply) > 4000 then raise exception 'REPLY_LENGTH'; end if;
    if v_reply ~ '<[a-zA-Z/!]' then raise exception 'REPLY_TEXT'; end if;
    update public.reviews set status = 'approved', reply = v_reply, decided_by = auth.uid(), decided_at = now(), post_error = null,
           post_attempts = 0, updated_at = now() where id = r.id;
    return case when r.provider = 'manual' then 'copy_and_post' when coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false)
                 and exists (select 1 from public.review_sources s where s.business_id = r.business_id and s.status = 'active')
                 and public.zella_google_profile_usable(r.business_id) = r.google_location_id then 'will_post' else 'waiting_for_google' end;
  elsif p_action = 'skip' then
    if r.status not in ('drafted', 'failed', 'approved') then raise exception 'ALREADY_DECIDED'; end if;
    update public.reviews set status = 'skipped', decided_by = auth.uid(), decided_at = now(), updated_at = now() where id = r.id;
    return 'skipped';
  elsif p_action = 'reopen' then
    if r.status not in ('skipped', 'approved', 'failed') then raise exception 'ALREADY_DECIDED'; end if;
    update public.reviews set status = 'drafted', reply = null, decided_by = null, decided_at = null, updated_at = now() where id = r.id;
    return 'reopened';
  end if;
  raise exception 'INVALID_ACTION';
end $function$
$d$),
  ('public.zella_review_ingest(uuid,integer,jsonb)', '6a30e27a2bca2377eb3964298ae91109', 'df98a4bf8ecb5bd80561cdf696978667', $d$
CREATE OR REPLACE FUNCTION public.zella_review_ingest(p_business_id uuid, p_status_code integer, p_items jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- a fetch's reviews come in only with the claim it was made under, for the location linked now:
  -- zella_review_ingest_for (CodeAnt nitpick on #267)
  return jsonb_build_object('ok', false, 'reason', 'claim_required');
end $function$
$d$),
  ('public.zella_review_source_save(uuid,text,text,boolean)', '66f5340d37049e59141bd049b417f0c9', '8f8344fd3be999bef6fc47bcb45424bd', $d$
CREATE OR REPLACE FUNCTION public.zella_review_source_save(p_business_id uuid, p_account_id text, p_location_id text, p_active boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- typed Google numbers are no longer accepted: the owner links a profile by signing in to Google (D-87)
  raise exception 'USE_GOOGLE_SIGN_IN';
end $function$
$d$)
  ) t(sig, base, mine, def);
  for v_sig in select distinct sig from zgp_defs order by sig loop
    select array_agg(base order by base), array_agg(mine order by base) into v_bases, v_mines from zgp_defs where sig = v_sig;
    if pg_temp.zgp_archive(v_sig, v_bases, v_mines, true) then continue; end if;
    select * into r from zgp_defs where sig = v_sig and base = md5(pg_get_functiondef(v_sig::regprocedure));
    execute r.def;
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.mine then
      raise exception 'VERSION_MISMATCH: % did not come out as this file''s version (md5 %)', r.sig, md5(pg_get_functiondef(r.sig::regprocedure));
    end if;
  end loop;
  drop table zgp_defs;
end $m$;
revoke execute on function public.zella_review_source_save(uuid, text, text, boolean) from authenticated;

-- ---------------------------------------------------------------- 6. the daily job (ARC-5)
do $$
declare r record; d text; n integer; k integer;
begin
  -- each function from one of the versions it may be found in, paired with what this file makes of it: production's, or
  -- for the schedule group also sql/zella_business_clock.sql's (pending, earlier in docs/admin/deploy-order.txt), which
  -- keeps the anchor
  for r in select * from (values
    ('public.zella_run_scheduled_job(text)', array['d18b6abe08cff38711d23510e9597434'], array['11f98c25c79c4358e48068d89bb5c64a'],
     $a$'zella_retention_auto_run', 'zella_business_deletion_purge_due', $a$,
     $e$'zella_retention_auto_run', 'zella_business_deletion_purge_due', 'zella_google_profile_expire_waiting', $e$),
    ('public.zella_run_schedule_group(text)', array['da0cd70442d60d9879d36205d50c5d96', 'd8d204d694f2626f2ad393affcff3ac7'], array['76930df8564d05d7cbb59d45511629e9', '4e1f925fbc5a1cc791a06dc276b558ed'],
     $a$'zella_retention_auto_run', 'zella_business_deletion_purge_due']$a$,
     $e$'zella_retention_auto_run', 'zella_business_deletion_purge_due', 'zella_google_profile_expire_waiting']$e$)) t(sig, base, mine, anchor, entry) loop
    if pg_temp.zgp_archive(r.sig, r.base, r.mine, false) then continue; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    k := array_position(r.base, md5(d));
    if k is null then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', r.sig; end if;
    n := (length(d) - length(replace(d, r.anchor, ''))) / length(r.anchor);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % anchor found % times', r.sig, n; end if;
    perform pg_temp.zgp_archive(r.sig, r.base, r.mine, true);
    execute replace(d, r.anchor, r.entry);
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.mine[k] then
      raise exception 'VERSION_MISMATCH: % did not come out as this file''s version (md5 %)', r.sig, md5(pg_get_functiondef(r.sig::regprocedure));
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- 7. old typed-in links: unverified and inert, owners told once
do $$
declare s record; v_told boolean;
begin
  for s in select x.business_id, x.location_id from public.review_sources x
            where x.verification = 'unverified' and x.connection_id is null
              and not exists (select 1 from public.google_profile_connections c where c.business_id = x.business_id)
              and not exists (select 1 from public.audit_logs a where a.business_id = x.business_id and a.action = 'google_profile.legacy_unverified'
                                and a.new_data ->> 'owner_told' is distinct from 'false') loop
    update public.review_sources set waiting_since = coalesce(waiting_since, now()), claimed_at = null where business_id = s.business_id;
    -- the audit row says whether the owners were told: one whose alert failed is told again by a re-run of this file,
    -- never lost behind its audit row (CodeAnt on #267)
    v_told := true;
    begin
      perform public.zella_notify_owners(s.business_id, 'google_profile_unverified', 'Confirm your Google profile',
        'Zella Voice now links a Google profile only after its owner signs in to Google. Open Reviews and connect Google to keep receiving reviews.',
        'warning', 'reviews');
    exception when others then v_told := false; end;
    insert into public.audit_logs (business_id, action, entity_type, new_data)
    values (s.business_id, 'google_profile.legacy_unverified', 'review_source', jsonb_build_object('location_id', s.location_id, 'owner_told', v_told));
  end loop;
end $$;

drop function pg_temp.zgp_archive(text, text[], text[], boolean);
commit;
