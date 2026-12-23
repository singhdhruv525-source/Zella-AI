-- Zella Voice: one keyed hash for a contact detail kept for a business (owner decision D-249, 7 Dec 2026; PRV-4,
-- PRV-5, SEC-1, SEC-5, SEC-7, ARC-7).
-- WHY: a plain sha256 of the business id and a phone number (or an email) can be reversed by guessing: the business id
--   is not secret and phone numbers are few, so a leaked table or backup would give the numbers back (CodeAnt on #727).
-- WHAT: zella_contact_key(p_business, p_detail) returns the hex HMAC-SHA256 of "<business id>:<detail>", keyed with
--   one secret held only in the vault under the name 'zella_contact_hash_key' (entered once by the owner at deploy,
--   never in a file, a log or a test; docs/admin/DEPLOY_ORDER.md). The caller passes the detail already normalized
--   (for example all the digits of a number). With the secret missing or empty, a missing business, or an empty
--   detail, it returns NULL: it never falls back to an unkeyed hash, and each caller fails safe on NULL.
--   One helper for every caller (ARC-7): sql/zella_sms_stop_line.sql (#727, the stop line's day key) and #726 (the
--   held lead key) carry this file byte for byte, so whichever merges second finds it already there.
-- VERSION GUARD (DB-3): absent, it is created (and recorded as created by this file in zella_function_archive);
--   present, its definition must be exactly this file's (md5 below), else VERSION_MISMATCH and nothing changes.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: nobody but the database owner may run it (execute revoked from public, anon, authenticated
--   and service_role; SEC-7): only other server functions call it. It never returns the secret.
-- VERIFY: tests/sms_stop_line/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_contact_key_rollback.sql (drops it only when this file created it and nothing else
--   calls it; the vault secret is the owner's and is never touched).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$ begin
  if to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_contact_key(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_contact_key(uuid,text)'))) <> '1672d9ff20360aff0a7a7c11d1418cfd' then
    raise exception 'VERSION_MISMATCH: zella_contact_key exists and is not this file''s';
  end if;
  if to_regprocedure('public.zella_contact_key(uuid,text)') is null then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_contact_key', 'created: public.zella_contact_key(uuid,text)', 'created by this migration', md5('created'))
    on conflict (migration, signature) do nothing;
  end if;
end $$;

create or replace function public.zella_contact_key(p_business uuid, p_detail text) returns text
language plpgsql stable security definer set search_path = '' as $f$
declare v_key text;
begin
  if p_business is null or coalesce(p_detail, '') = '' then return null; end if;
  select s.decrypted_secret into v_key from vault.decrypted_secrets s where s.name = 'zella_contact_hash_key' limit 1;
  if coalesce(v_key, '') = '' then return null; end if;   -- no key: no hash at all, never an unkeyed one
  return encode(extensions.hmac(convert_to(p_business::text || ':' || p_detail, 'UTF8'), convert_to(v_key, 'UTF8'), 'sha256'), 'hex');
end $f$;
revoke all on function public.zella_contact_key(uuid, text) from public, anon, authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef('public.zella_contact_key(uuid,text)'::regprocedure)) <> '1672d9ff20360aff0a7a7c11d1418cfd' then
    raise exception 'VERSION_MISMATCH: zella_contact_key did not become this file''s version (%)', md5(pg_get_functiondef('public.zella_contact_key(uuid,text)'::regprocedure));
  end if;
end $$;
commit;
