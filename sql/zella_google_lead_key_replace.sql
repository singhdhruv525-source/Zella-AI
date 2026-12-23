-- Zella Voice: a business's Google leads key is replaced only on purpose (23 Dec 2026). Rules DB-3 (version guards), SEC-4,
-- ARCHITECTURE section 27 (lead sources: owner and Admin). Follows CodeAnt on #976.
-- The gap: zella_google_lead_key_create overwrote whatever key the business had, at once and without a word. A page left
-- open since before the key was made, or two people pressing Set up at the same time, killed a live key: every lead form
-- using it stops sending until the new key is pasted.
-- Purpose:
--   1. zella_google_lead_key_create(uuid), replaced: makes the first key only. A business that has one, on or stopped, is
--      refused KEY_EXISTS and nothing changes. Two at once: the second waits, then is refused, so the first one's key lives.
--   2. zella_google_lead_key_replace(uuid, timestamptz), new: replaces exactly the key the caller names by its created_at, as
--      zella_google_lead_status shows it. Any other key there now, none, or no name: KEY_CHANGED and nothing changes. Two at
--      once naming the same key: one wins, the other is refused.
-- Both, as before: owner and Admin only (NOT_ALLOWED), the key is answered once, only its hash and last 4 letters are kept, and
-- the audit entry holds the last 4 letters, never the key (a replacement also says so). No row or table is changed.
-- Replaces (archived in zella_function_archive): the version of sql/zella_google_leads.sql, md5 4a00fb22feb103ac21a171069940118c.
-- Version guard (DB-3): create is that version, or this file's (md5 23ea085684b860e2c147de0beb61eb2e) with its archive and the
-- replace function (md5 67451425a6223fc19a203ab54e9a9ae3); each with its grants; otherwise VERSION_MISMATCH and nothing changes.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Web: works with the page before and after its deployment; the web first is better (docs/admin/deploy-steps/202612231100-google-lead-key-replace.md).
-- Verify: tests/google_lead_key_replace/run.sh (isolated database only).
-- Rollback: sql/rollback/zella_google_lead_key_replace_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare fn oid := to_regprocedure('public.zella_google_lead_key_create(uuid)'); f text;
  rep oid := to_regprocedure('public.zella_google_lead_key_replace(uuid,timestamp with time zone)');
  old_md5 constant text := '4a00fb22feb103ac21a171069940118c';
  new_md5 constant text := '23ea085684b860e2c147de0beb61eb2e';
  rep_md5 constant text := '67451425a6223fc19a203ab54e9a9ae3';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if fn is null then raise exception 'VERSION_MISMATCH: zella_google_lead_key_create is missing'; end if;
  -- the grants are part of the version: signed in people and the server, nobody else
  foreach f in array array['public.zella_google_lead_key_create(uuid)', 'public.zella_google_lead_key_replace(uuid,timestamp with time zone)'] loop
    continue when to_regprocedure(f) is null;
    if (select array_agg(a.grantee::regrole::text order by a.grantee::regrole::text) from pg_proc p, aclexplode(p.proacl) a
          where p.oid = to_regprocedure(f) and a.privilege_type = 'EXECUTE' and a.grantee <> 0) is distinct from array['authenticated', 'postgres', 'service_role']
       or exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = to_regprocedure(f) and a.grantee = 0) then
      raise exception 'VERSION_MISMATCH: % can be run by other roles than expected', f;
    end if;
  end loop;
  if (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_google_lead_key_replace') <> (case when rep is null then 0 else 1 end) then
    raise exception 'VERSION_MISMATCH: another zella_google_lead_key_replace is there';
  end if;
  if md5(pg_get_functiondef(fn)) = old_md5 then
    if rep is not null then raise exception 'VERSION_MISMATCH: zella_google_lead_key_replace is there without this file''s zella_google_lead_key_create'; end if;
    -- 0. the replaced function, kept as it was
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_google_lead_key_replace', 'public.zella_google_lead_key_create(uuid)', pg_get_functiondef(fn), old_md5);
  elsif md5(pg_get_functiondef(fn)) = new_md5 then
    if rep is null or md5(pg_get_functiondef(rep)) <> rep_md5 then raise exception 'VERSION_MISMATCH: zella_google_lead_key_replace is not this file''s version'; end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_google_lead_key_replace'
         and z.signature = 'public.zella_google_lead_key_create(uuid)' and z.definition_md5 = old_md5) then
      raise exception 'VERSION_MISMATCH: zella_google_lead_key_create is this file''s version, but its archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: zella_google_lead_key_create is not the version this file replaces (md5 %)', md5(pg_get_functiondef(fn));
  end if;
end $$;

-- 1. the first key only
create or replace function public.zella_google_lead_key_create(p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_key text := 'zg_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  -- two at once: the second waits here for the first, then finds its key
  insert into public.google_lead_keys (business_id, key_hash, key_hint, enabled, created_by, created_at)
  values (p_business_id, encode(sha256(convert_to(v_key, 'UTF8')), 'hex'), right(v_key, 4), true, auth.uid(), clock_timestamp())
  on conflict (business_id) do nothing;
  if not found then raise exception 'KEY_EXISTS'; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'google_lead_key_created', 'business', p_business_id, jsonb_build_object('hint', right(v_key, 4)));
  return jsonb_build_object('key', v_key, 'hint', right(v_key, 4));
end $$;

-- 2. a new key in place of the one the caller saw. p_created_at: that key's created_at, as zella_google_lead_status gives it
create or replace function public.zella_google_lead_key_replace(p_business_id uuid, p_created_at timestamptz) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_key text := 'zg_' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''); v_old text;
begin
  if not public.zella_has_role(p_business_id, array['owner', 'admin']) then raise exception 'NOT_ALLOWED'; end if;
  select k.key_hint into v_old from public.google_lead_keys k where k.business_id = p_business_id and k.created_at = p_created_at for update;
  if not found then raise exception 'KEY_CHANGED'; end if;
  -- clock_timestamp(), not now(): each key has a created_at of its own, so it names this key and no other
  update public.google_lead_keys set key_hash = encode(sha256(convert_to(v_key, 'UTF8')), 'hex'), key_hint = right(v_key, 4), enabled = true,
    created_by = auth.uid(), created_at = clock_timestamp(), test_received_at = null
   where business_id = p_business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, auth.uid(), 'google_lead_key_created', 'business', p_business_id, jsonb_build_object('hint', right(v_key, 4), 'replaced_hint', v_old));
  return jsonb_build_object('key', v_key, 'hint', right(v_key, 4));
end $$;
revoke execute on function public.zella_google_lead_key_replace(uuid, timestamptz) from public, anon;
grant execute on function public.zella_google_lead_key_replace(uuid, timestamptz) to authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_google_lead_key_create(uuid)'::regprocedure)) <> '23ea085684b860e2c147de0beb61eb2e'
     or md5(pg_get_functiondef('public.zella_google_lead_key_replace(uuid,timestamptz)'::regprocedure)) <> '67451425a6223fc19a203ab54e9a9ae3' then
    raise exception 'VERSION_MISMATCH: the Google leads key functions did not come out as written';
  end if;
end $$;
commit;
